class_name Ball
extends Node3D
## Nodo 3D de la pelota de pickleball con integracion determinista propia a 120 Hz (sin RigidBody3D).
## Incluye rotacion visual perforada, sombra proyectada en suelo, estela segun velocidad y predict_trajectory().

const TRAIL_CAPACITY: int = 22

@export var ball_config: BallConfig
@export var court_config: CourtConfig

@onready var _ball_mesh: MeshInstance3D = $BallMesh
@onready var _shadow_mesh: MeshInstance3D = $ShadowMesh
@onready var _trail_mesh_instance: MeshInstance3D = $TrailMesh

var _state: BallPhysics.SimState = BallPhysics.SimState.new()
var _step_events: BallPhysics.StepEvents = BallPhysics.StepEvents.new()
var _paddles: Array[BallPhysics.PaddleSurface] = []
var _cached_prediction: BallPhysics.TrajectoryResult = BallPhysics.TrajectoryResult.new()

var _prev_sim_pos: Vector3 = Vector3(0.0, 0.037, 0.0)
var _physics_accumulator: float = 0.0
var _max_prediction_error_m: float = 0.0
var _first_bounce_prediction_error_m: float = 0.0
var _last_shot_label: String = "Reposo"
var _last_bounce_zone: StringName = &""
var _last_net_event: int = BallPhysics.NetEvent.NONE

var _shadow_material: StandardMaterial3D
var _trail_immediate: ImmediateMesh
var _trail_material: StandardMaterial3D
var _trail_positions: PackedVector3Array = PackedVector3Array()
var _trail_speeds: PackedFloat32Array = PackedFloat32Array()
var _trail_head: int = 0
var _trail_count: int = 0


func _ready() -> void:
	if ball_config == null:
		if GameState != null and GameState.ball_config != null:
			ball_config = GameState.ball_config
		else:
			var loaded_ball: Resource = load("res://resources/BallConfig.tres")
			ball_config = loaded_ball as BallConfig if loaded_ball is BallConfig else BallConfig.new()

	if court_config == null:
		if GameState != null and GameState.court_config != null:
			court_config = GameState.court_config
		else:
			var loaded_court: Resource = load("res://resources/court_config.tres")
			court_config = loaded_court as CourtConfig if loaded_court is CourtConfig else CourtConfig.new()

	_trail_positions.resize(TRAIL_CAPACITY)
	_trail_speeds.resize(TRAIL_CAPACITY)

	_configure_ball_visuals()
	_configure_shadow_visuals()
	_configure_trail_visuals()

	var initial_pos: Vector3 = Vector3(0.0, ball_config.get_radius(), 0.0)
	if global_position.length_squared() > 0.0001:
		initial_pos = global_position
	place_at(initial_pos)


func _physics_process(delta: float) -> void:
	if not _state.is_active:
		return

	var fixed_dt: float = ball_config.get_fixed_dt()
	if is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(delta, fixed_dt):
		_prev_sim_pos = _state.position
		_execute_single_fixed_step(fixed_dt)
		_physics_accumulator = 0.0
	else:
		_physics_accumulator += delta
		var substeps: int = 0
		while (_physics_accumulator + 0.000001) >= fixed_dt and substeps < 8:
			_prev_sim_pos = _state.position
			_execute_single_fixed_step(fixed_dt)
			_physics_accumulator = maxf(_physics_accumulator - fixed_dt, 0.0)
			substeps += 1
			if not _state.is_active:
				_physics_accumulator = 0.0
				break


func _process(delta: float) -> void:
	var fixed_dt: float = ball_config.get_fixed_dt()
	var display_pos: Vector3 = _state.position
	if _state.is_active and not is_equal_approx(Engine.time_scale, 1.0):
		var alpha: float = clampf(_physics_accumulator / maxf(fixed_dt, 0.0001), 0.0, 1.0)
		display_pos = _prev_sim_pos.lerp(_state.position, alpha)

	global_position = display_pos

	# Rotacion visual de la esfera perforada segun la velocidad angular omega (rad/s).
	var spin_mag: float = _state.angular_velocity.length()
	if spin_mag > 0.01 and _state.is_active:
		var spin_axis: Vector3 = _state.angular_velocity / spin_mag
		_ball_mesh.global_basis = _ball_mesh.global_basis.rotated(spin_axis, spin_mag * delta).orthonormalized()

	_update_shadow(display_pos)
	_draw_trail()


func place_at(world_pos: Vector3) -> void:
	_state.reset(world_pos, Vector3.ZERO, Vector3.ZERO, false)
	_prev_sim_pos = world_pos
	_physics_accumulator = 0.0
	_max_prediction_error_m = 0.0
	_first_bounce_prediction_error_m = 0.0
	_last_bounce_zone = &""
	_last_net_event = BallPhysics.NetEvent.NONE
	_cached_prediction.clear()
	_clear_trail()
	global_position = world_pos
	_update_shadow(world_pos)
	_draw_trail()


func launch(
	start_pos: Vector3,
	initial_velocity: Vector3,
	initial_spin: Vector3 = Vector3.ZERO,
	shot_label: String = "Lanzamiento"
) -> BallPhysics.TrajectoryResult:
	_state.reset(start_pos, initial_velocity, initial_spin, true)
	_prev_sim_pos = start_pos
	_physics_accumulator = 0.0
	_max_prediction_error_m = 0.0
	_first_bounce_prediction_error_m = 0.0
	_last_shot_label = shot_label
	_last_bounce_zone = &""
	_last_net_event = BallPhysics.NetEvent.NONE

	_clear_trail()
	_push_trail_sample(start_pos, initial_velocity.length())
	global_position = start_pos
	_update_shadow(start_pos)

	predict_trajectory(ball_config.default_prediction_duration, _cached_prediction)

	if EventBus != null:
		EventBus.ball_launched.emit(start_pos, initial_velocity, initial_spin, shot_label)

	return _cached_prediction


func predict_trajectory(
	duration_sec: float = -1.0,
	out_result: BallPhysics.TrajectoryResult = null,
	max_bounces: int = 3
) -> BallPhysics.TrajectoryResult:
	var horizon: float = duration_sec if duration_sec > 0.0 else ball_config.default_prediction_duration
	return BallPhysics.predict_trajectory(
		_state,
		horizon,
		ball_config,
		court_config,
		_paddles,
		out_result,
		max_bounces
	)


func predict_from_parameters(
	start_pos: Vector3,
	initial_velocity: Vector3,
	initial_spin: Vector3 = Vector3.ZERO,
	duration_sec: float = -1.0,
	out_result: BallPhysics.TrajectoryResult = null,
	max_bounces: int = 3
) -> BallPhysics.TrajectoryResult:
	var temp_state: BallPhysics.SimState = BallPhysics.SimState.new()
	temp_state.reset(start_pos, initial_velocity, initial_spin, true)
	var horizon: float = duration_sec if duration_sec > 0.0 else ball_config.default_prediction_duration
	return BallPhysics.predict_trajectory(
		temp_state,
		horizon,
		ball_config,
		court_config,
		_paddles,
		out_result,
		max_bounces
	)


func register_paddle(paddle: BallPhysics.PaddleSurface) -> void:
	if paddle != null and not _paddles.has(paddle):
		_paddles.append(paddle)


func unregister_paddle(paddle: BallPhysics.PaddleSurface) -> void:
	_paddles.erase(paddle)


func clear_paddles() -> void:
	_paddles.clear()


func get_sim_state() -> BallPhysics.SimState:
	return _state


func get_cached_prediction() -> BallPhysics.TrajectoryResult:
	return _cached_prediction


func get_velocity() -> Vector3:
	return _state.velocity


func get_angular_velocity() -> Vector3:
	return _state.angular_velocity


func get_speed_mps() -> float:
	return _state.velocity.length()


func get_spin_rpm() -> float:
	return _state.angular_velocity.length() * 60.0 / TAU


func get_max_prediction_error_m() -> float:
	return _max_prediction_error_m


func get_first_bounce_prediction_error_m() -> float:
	return _first_bounce_prediction_error_m


func get_last_shot_label() -> String:
	return _last_shot_label


func get_last_bounce_zone() -> StringName:
	return _last_bounce_zone


func get_last_net_event() -> int:
	return _last_net_event


func _execute_single_fixed_step(fixed_dt: float) -> void:
	BallPhysics.step_state(_state, fixed_dt, ball_config, court_config, _paddles, _step_events)
	_push_trail_sample(_state.position, _state.velocity.length())

	# Verificacion en tiempo real de coincidencia exacta con predict_trajectory().
	if _state.step_index < _cached_prediction.points.size():
		var predicted_pos: Vector3 = _cached_prediction.points[_state.step_index]
		var step_error: float = _state.position.distance_to(predicted_pos)
		if step_error > _max_prediction_error_m:
			_max_prediction_error_m = step_error

	if _step_events.paddle_hit:
		if EventBus != null:
			EventBus.ball_paddle_contact.emit(_step_events.paddle_contact_position, _step_events.paddle_owner_id)

	if _step_events.net_event != BallPhysics.NetEvent.NONE:
		_last_net_event = _step_events.net_event
		if EventBus != null:
			EventBus.ball_net_contact.emit(_step_events.net_contact_position, _step_events.net_event)

	if _step_events.bounced:
		var zone: StringName = court_config.classify_bounce_zone(
			_step_events.bounce_position,
			ball_config.contact_footprint_radius
		)
		_last_bounce_zone = zone
		if _step_events.bounce_number == 1 and _cached_prediction.has_first_bounce:
			_first_bounce_prediction_error_m = _step_events.bounce_position.distance_to(
				_cached_prediction.first_bounce_position
			)
		if EventBus != null:
			EventBus.ball_bounced.emit(
				_step_events.bounce_position,
				_step_events.bounce_number,
				zone,
				_step_events.bounce_impact_speed_y
			)

	if _step_events.stopped:
		if EventBus != null:
			EventBus.ball_stopped.emit(_state.position)


func _configure_ball_visuals() -> void:
	var radius: float = ball_config.get_radius()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = radius
	sphere.height = ball_config.diameter
	sphere.radial_segments = 24
	sphere.rings = 16
	_ball_mesh.mesh = sphere

	var shader: Shader = Shader.new()
	shader.code = """
shader_type spatial;

uniform vec4 ball_color : source_color = vec4(0.88, 0.98, 0.16, 1.0);
uniform vec4 hole_color : source_color = vec4(0.24, 0.28, 0.06, 1.0);

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 n = normalize(v_local_pos);
	// 26 direcciones simetricas de pelota reglamentaria sin bucles ni texturas.
	vec3 q = sign(n) * step(vec3(0.38), abs(n));
	float align = dot(n, normalize(q));
	float hole_mask = smoothstep(0.985, 0.989, align);
	ALBEDO = mix(ball_color.rgb, hole_color.rgb, hole_mask);
	ROUGHNESS = mix(0.36, 0.88, hole_mask);
}
"""
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("ball_color", ball_config.ball_color)
	mat.set_shader_parameter("hole_color", ball_config.hole_color)
	_ball_mesh.material_override = mat


func _configure_shadow_visuals() -> void:
	_shadow_mesh.top_level = true
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = ball_config.get_radius() * 1.15
	disc.bottom_radius = ball_config.get_radius() * 1.15
	disc.height = 0.002
	disc.radial_segments = 16
	_shadow_mesh.mesh = disc
	_shadow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_shadow_material = StandardMaterial3D.new()
	_shadow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_material.albedo_color = Color(0.03, 0.05, 0.08, 0.46)
	_shadow_mesh.material_override = _shadow_material


func _configure_trail_visuals() -> void:
	_trail_mesh_instance.top_level = true
	_trail_mesh_instance.global_transform = Transform3D.IDENTITY
	_trail_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_trail_immediate = ImmediateMesh.new()
	_trail_mesh_instance.mesh = _trail_immediate

	_trail_material = StandardMaterial3D.new()
	_trail_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_material.vertex_color_use_as_albedo = true
	_trail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_mesh_instance.material_override = _trail_material


func _update_shadow(display_pos: Vector3) -> void:
	if _shadow_mesh == null or _shadow_material == null:
		return
	var radius: float = ball_config.get_radius()
	_shadow_mesh.global_position = Vector3(display_pos.x, 0.0035, display_pos.z)
	var h_ratio: float = clampf((display_pos.y - radius) / maxf(ball_config.shadow_max_height, 0.5), 0.0, 1.0)
	var s_scale: float = lerpf(1.0, 2.25, h_ratio)
	_shadow_mesh.scale = Vector3(s_scale, 1.0, s_scale)
	_shadow_material.albedo_color = Color(0.03, 0.05, 0.08, lerpf(0.48, 0.11, h_ratio))


func _clear_trail() -> void:
	_trail_head = 0
	_trail_count = 0
	if _trail_immediate != null:
		_trail_immediate.clear_surfaces()


func _push_trail_sample(pos: Vector3, speed: float) -> void:
	_trail_positions[_trail_head] = pos
	_trail_speeds[_trail_head] = speed
	_trail_head = (_trail_head + 1) % TRAIL_CAPACITY
	if _trail_count < TRAIL_CAPACITY:
		_trail_count += 1


func _draw_trail() -> void:
	if _trail_immediate == null:
		return
	_trail_immediate.clear_surfaces()
	if not _state.is_active or _trail_count < 2:
		return

	var current_speed: float = _state.velocity.length()
	if current_speed < ball_config.trail_min_speed:
		return

	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var cam: Camera3D = viewport.get_camera_3d()
	var cam_pos: Vector3 = cam.global_position if cam != null else Vector3(0.0, 8.0, 14.0)

	var base_width: float = ball_config.get_radius() * 0.85
	var base_col: Color = ball_config.trail_color
	var speed_span: float = maxf(ball_config.trail_max_speed - ball_config.trail_min_speed, 1.0)

	var emitted: int = 0

	for i: int in range(_trail_count):
		# Orden desde la muestra mas reciente (junto a la pelota) hasta la cola mas antigua.
		var buf_idx: int = (_trail_head - 1 - i + TRAIL_CAPACITY) % TRAIL_CAPACITY
		var p: Vector3 = _trail_positions[buf_idx]
		var spd: float = _trail_speeds[buf_idx]

		var prev_idx: int = (_trail_head - 1 - maxi(i - 1, 0) + TRAIL_CAPACITY) % TRAIL_CAPACITY
		var next_idx: int = (_trail_head - 1 - mini(i + 1, _trail_count - 1) + TRAIL_CAPACITY) % TRAIL_CAPACITY
		var tangent: Vector3 = _trail_positions[prev_idx] - _trail_positions[next_idx]
		if tangent.length_squared() < 0.000001:
			continue

		if emitted == 0:
			_trail_immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)

		var to_cam: Vector3 = cam_pos - p
		var side: Vector3 = tangent.cross(to_cam)
		if side.length_squared() < 0.000001:
			side = Vector3.RIGHT
		else:
			side = side.normalized()

		var age_factor: float = 1.0 - (float(i) / float(maxi(_trail_count - 1, 1)))
		var speed_factor: float = clampf((spd - ball_config.trail_min_speed) / speed_span, 0.0, 1.0)
		var half_w: float = base_width * age_factor * (0.45 + 0.55 * speed_factor)
		var alpha: float = base_col.a * age_factor * age_factor * speed_factor

		var v_col: Color = Color(base_col.r, base_col.g, base_col.b, alpha)
		_trail_immediate.surface_set_color(v_col)
		_trail_immediate.surface_add_vertex(p + side * half_w)
		_trail_immediate.surface_set_color(v_col)
		_trail_immediate.surface_add_vertex(p - side * half_w)
		emitted += 2

	if emitted > 0:
		_trail_immediate.surface_end()
