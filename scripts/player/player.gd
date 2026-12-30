class_name Player
extends CharacterBody3D
## Jugador de Pickle Pro Tour basado en CharacterBody3D.
## Implementa maquina de estados (esperar, posicionarse, golpear, recuperar),
## aceleracion, frenada, paso lateral, salto corto, estirada (lunge), resistencia,
## buffer de entrada de 150 ms y asistencias configurables.

enum State {
	WAIT = 0,
	POSITIONING = 1,
	STRIKING = 2,
	RECOVERING = 3,
}

const INPUT_BUFFER_MAX_SEC: float = 0.150
const SHOT_COOLDOWN_SEC: float = 0.30
const STRIKE_ACTIVE_SEC: float = 0.16
const FOOT_RADIUS_M: float = 0.20

@export var player_id: int = 0
@export var side_sign: float = 1.0 # +1.0 campo Sur (z > 0), -1.0 campo Norte (z < 0)
@export var stats: PlayerStats
@export var court_config: CourtConfig
@export var left_handed: bool = false:
	set(value):
		left_handed = value
		_update_handedness_layout()

@export_group("Asistencias configurables")
@export var assist_auto_move: bool = false
@export var assist_position_magnet: bool = true
@export var assist_kitchen_warning: bool = true

@onready var _model_root: Node3D = $CharacterModelPlaceholder
@onready var _leg_left: Node3D = $CharacterModelPlaceholder/LegLeft
@onready var _leg_right: Node3D = $CharacterModelPlaceholder/LegRight
@onready var _off_arm_pivot: Node3D = $CharacterModelPlaceholder/OffArmPivot
@onready var _shoulder_pivot: Node3D = $CharacterModelPlaceholder/ShoulderPivot
@onready var _paddle_mesh: MeshInstance3D = $CharacterModelPlaceholder/ShoulderPivot/PaddleMesh
@onready var _paddle_edge_mesh: MeshInstance3D = $CharacterModelPlaceholder/ShoulderPivot/PaddleMesh/PaddleEdgeMesh
@onready var _foot_ring: MeshInstance3D = $FootRingMesh
@onready var _aim_reticle: Node3D = $AimReticle
@onready var _feedback_label: Label3D = $ShotFeedbackLabel

var _state: State = State.WAIT
var _ball: Ball
var _paddle_surface: BallPhysics.PaddleSurface = BallPhysics.PaddleSurface.new()
var _last_shot_result: ShotSystem.ShotResult = ShotSystem.ShotResult.new()

var _move_input: Vector2 = Vector2.ZERO
var _sprint_requested: bool = false
var _jump_requested: bool = false
var _aim_world_target: Vector3 = Vector3(0.0, 0.0, -4.2)

var _buffered_intent: ShotSystem.ShotIntent = ShotSystem.ShotIntent.NONE
var _buffered_power_ratio: float = 0.75
var _buffer_timer: float = 0.0

var _shot_cooldown_timer: float = 0.0
var _state_timer: float = 0.0
var _lunge_timer: float = 0.0
var _lunge_velocity: Vector3 = Vector3.ZERO
var _is_lunging: bool = false

var _stamina_current: float = 100.0
var _in_kitchen: bool = false
var _bounces_on_my_side: int = 0
var _shot_counter: int = 0
var _feedback_timer: float = 0.0
var _idle_anim_phase: float = 0.0
var _stride_phase: float = 0.0

var _foot_ring_mat: StandardMaterial3D
var _reticle_mat: StandardMaterial3D


func _ready() -> void:
	if stats == null:
		var loaded_stats: Resource = load("res://resources/default_player_stats.tres")
		stats = loaded_stats as PlayerStats if loaded_stats is PlayerStats else PlayerStats.new()

	if court_config == null:
		if GameState != null and GameState.court_config != null:
			court_config = GameState.court_config
		else:
			var loaded_court: Resource = load("res://resources/court_config.tres")
			court_config = loaded_court as CourtConfig if loaded_court is CourtConfig else CourtConfig.new()

	_aim_world_target = Vector3(0.0, 0.0, -side_sign * 4.2)
	_build_rounded_paddle_meshes()
	_configure_visual_materials()
	_update_handedness_layout()

	_paddle_surface.owner_id = player_id
	_paddle_surface.half_width = 0.105
	_paddle_surface.half_height = 0.14
	_paddle_surface.half_thickness = 0.010
	_paddle_surface.enabled = false

	if EventBus != null:
		EventBus.ball_launched.connect(_on_ball_launched)
		EventBus.ball_bounced.connect(_on_ball_bounced)
		if player_id == 0:
			EventBus.assist_auto_move_toggled.connect(func(v: bool) -> void: assist_auto_move = v)
			EventBus.assist_magnet_toggled.connect(func(v: bool) -> void: assist_position_magnet = v)
			EventBus.assist_kitchen_warning_toggled.connect(func(v: bool) -> void: assist_kitchen_warning = v)
			EventBus.left_handed_toggled.connect(func(v: bool) -> void: left_handed = v)


func bind_ball(ball: Ball) -> void:
	_ball = ball


func set_aim_reticle_visible(enabled: bool) -> void:
	if _aim_reticle != null:
		_aim_reticle.visible = enabled


func apply_movement_command(move_vec: Vector2, sprint: bool, jump_just_pressed: bool) -> void:
	_move_input = move_vec.limit_length(1.0)
	_sprint_requested = sprint
	if jump_just_pressed:
		_jump_requested = true


func set_aim_target(world_target: Vector3) -> void:
	var hw: float = court_config.get_half_width()
	var hl: float = court_config.get_half_length()
	var opp_sign: float = -side_sign
	var clamped_x: float = clampf(world_target.x, -hw - 0.35, hw + 0.35)
	var depth: float = clampf(absf(world_target.z), 0.55, hl + 0.25)
	_aim_world_target = Vector3(clamped_x, 0.0, opp_sign * depth)


func get_aim_target() -> Vector3:
	return _aim_world_target


func queue_shot_intent(intent: ShotSystem.ShotIntent, power_ratio: float = 0.78) -> void:
	if intent == ShotSystem.ShotIntent.NONE:
		return
	_buffered_intent = intent
	_buffered_power_ratio = clampf(power_ratio, 0.0, 1.0)
	_buffer_timer = INPUT_BUFFER_MAX_SEC


func get_state() -> State:
	return _state


func get_state_label() -> String:
	match _state:
		State.WAIT:
			return "Esperar"
		State.POSITIONING:
			return "Posicionarse"
		State.STRIKING:
			return "Golpear"
		State.RECOVERING:
			return "Recuperar"
		_:
			return "Esperar"


func get_stamina_pct() -> float:
	return _stamina_current


func is_touching_kitchen() -> bool:
	return _in_kitchen


func get_last_shot_result() -> ShotSystem.ShotResult:
	return _last_shot_result


func reset_to_home_position() -> void:
	var home_z: float = side_sign * (court_config.get_half_length() - 0.55)
	global_position = Vector3(0.0, 0.0, home_z)
	velocity = Vector3.ZERO
	_stamina_current = 100.0
	_buffered_intent = ShotSystem.ShotIntent.NONE
	_buffer_timer = 0.0
	_is_lunging = false
	_lunge_timer = 0.0
	_transition_to_state(State.WAIT)


func _physics_process(delta: float) -> void:
	if _shot_cooldown_timer > 0.0:
		_shot_cooldown_timer = maxf(_shot_cooldown_timer - delta, 0.0)

	if _buffer_timer > 0.0:
		_buffer_timer = maxf(_buffer_timer - delta, 0.0)
		if _buffer_timer <= 0.0:
			_buffered_intent = ShotSystem.ShotIntent.NONE

	_update_locomotion(delta)
	_evaluate_buffered_strike()
	_update_state_machine(delta)
	_update_kitchen_status()


func _process(delta: float) -> void:
	_idle_anim_phase += delta * 5.5
	_update_visual_presentation(delta)


func _update_locomotion(delta: float) -> void:
	var effective_input: Vector2 = _compute_effective_move_input()
	var is_sprinting: bool = _sprint_requested and _stamina_current > 5.0 and effective_input.length_squared() > 0.04

	# Consumo y recuperacion de resistencia.
	if is_sprinting:
		var drain: float = stats.sprint_stamina_drain_per_sec * stats.get_stamina_drain_scale() * delta
		_stamina_current = maxf(_stamina_current - drain, 0.0)
	elif not _is_lunging:
		_stamina_current = minf(_stamina_current + stats.stamina_regen_per_sec * delta, 100.0)

	var desired_vel_xz: Vector3 = Vector3.ZERO
	if _is_lunging:
		_lunge_timer -= delta
		if _lunge_timer <= 0.0:
			_is_lunging = false
		else:
			desired_vel_xz = _lunge_velocity * (_lunge_timer / maxf(stats.lunge_duration_sec, 0.05))
	elif _state == State.RECOVERING:
		# En recuperacion post-golpe la velocidad maxima queda amortiguada brevemente.
		var rec_speed: float = stats.get_max_run_speed() * 0.58
		desired_vel_xz = Vector3(effective_input.x, 0.0, effective_input.y) * rec_speed
	else:
		var max_spd: float = stats.get_max_run_speed()
		if is_sprinting:
			max_spd *= stats.sprint_multiplier
		elif _stamina_current < 15.0:
			max_spd *= 0.82

		# Paso lateral (strafe) cuando se desplaza predominantemente en X mirando a la red.
		var is_strafing: bool = absf(effective_input.x) > absf(effective_input.y) * 0.90
		var lateral_scale: float = stats.strafe_multiplier if (is_strafing and not is_sprinting) else 1.0
		desired_vel_xz = Vector3(effective_input.x * lateral_scale, 0.0, effective_input.y) * max_spd

		# Iman suave de posicionamiento cuando la pelota viene hacia este lado.
		if assist_position_magnet and effective_input.length_squared() < 0.75:
			desired_vel_xz += _compute_magnet_assist_velocity()

	var current_xz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var accel_rate: float = stats.acceleration_mps2 if desired_vel_xz.length_squared() > current_xz.length_squared() else stats.braking_mps2
	var next_xz: Vector3 = current_xz.move_toward(desired_vel_xz, accel_rate * delta)

	velocity.x = next_xz.x
	velocity.z = next_xz.z

	# Salto corto y gravedad vertical.
	if is_on_floor():
		if _jump_requested and not _is_lunging:
			velocity.y = stats.jump_velocity_mps
		else:
			velocity.y = 0.0
	else:
		velocity.y -= stats.gravity_mps2 * delta
	_jump_requested = false

	move_and_slide()
	_clamp_position_to_play_area()


func _compute_effective_move_input() -> Vector2:
	if not assist_auto_move or _move_input.length_squared() > 0.06:
		return _move_input
	if _ball == null or not _ball.get_sim_state().is_active:
		# Vuelve suavemente a posicion base centrada tras la cocina o fondo.
		var ready_z: float = side_sign * (court_config.get_half_length() - 0.85)
		var to_home: Vector2 = Vector2(-global_position.x, ready_z - global_position.z)
		if to_home.length() < 0.18:
			return Vector2.ZERO
		return (to_home / 1.2).limit_length(0.65)

	var intercept: Vector3 = _compute_desired_intercept_point()
	var diff: Vector2 = Vector2(intercept.x - global_position.x, intercept.z - global_position.z)
	var dist: float = diff.length()
	if dist < 0.12:
		return Vector2.ZERO
	return (diff / maxf(dist, 0.001)) * clampf(dist * 1.4, 0.25, 1.0)


func _compute_desired_intercept_point() -> Vector3:
	var pred: BallPhysics.TrajectoryResult = _ball.get_cached_prediction()
	var ball_state: BallPhysics.SimState = _ball.get_sim_state()

	# Solo persigue si la pelota viene hacia este campo o ya esta en este campo.
	var heading_here: bool = (ball_state.velocity.z * side_sign > 0.15) or (ball_state.position.z * side_sign > 0.0)
	if not heading_here:
		return Vector3(0.0, 0.0, side_sign * maxf(absf(global_position.z), court_config.kitchen_depth + 0.35))

	var target_pt: Vector3 = ball_state.position
	if pred.has_first_bounce and (pred.first_bounce_position.z * side_sign > 0.0):
		# Se coloca ligeramente detras del primer bote y desplazado al lado de golpeo.
		var lateral_offset: float = -0.38 if not left_handed else 0.38
		if ball_state.position.x < -0.25:
			lateral_offset = 0.38
		elif ball_state.position.x > 0.25:
			lateral_offset = -0.38
		var post_bounce_depth: float = minf(
			absf(pred.first_bounce_position.z) + 0.65,
			court_config.surround_length * 0.46
		)
		target_pt = Vector3(pred.first_bounce_position.x + lateral_offset, 0.0, side_sign * post_bounce_depth)
	return target_pt


func _compute_magnet_assist_velocity() -> Vector3:
	if _ball == null:
		return Vector3.ZERO
	var b_state: BallPhysics.SimState = _ball.get_sim_state()
	if not b_state.is_active:
		return Vector3.ZERO

	var on_my_half: bool = (b_state.position.z * side_sign > -0.8) and (b_state.velocity.z * side_sign >= -0.5)
	if not on_my_half:
		return Vector3.ZERO

	var to_ball_xz: Vector2 = Vector2(b_state.position.x - global_position.x, b_state.position.z - global_position.z)
	var dist: float = to_ball_xz.length()
	if dist > 2.35 or dist < 0.42:
		return Vector3.ZERO

	# Atrae suavemente hacia una distancia lateral comoda (0.52 m) para evitar quedarse clavado o encima de la pelota.
	var dir_to_ball: Vector2 = to_ball_xz / dist
	var pull: Vector2 = dir_to_ball * clampf((dist - 0.54) * 1.85, -1.2, 1.8)
	return Vector3(pull.x, 0.0, pull.y)


func _evaluate_buffered_strike() -> void:
	if _buffered_intent == ShotSystem.ShotIntent.NONE or _buffer_timer <= 0.0:
		return
	if _shot_cooldown_timer > 0.0 or _ball == null:
		return

	var b_state: BallPhysics.SimState = _ball.get_sim_state()
	if not b_state.is_active:
		return
	if _bounces_on_my_side >= 2:
		return

	var b_pos: Vector3 = b_state.position
	# No permite golpear invadiendo profundamente el campo rival.
	if (b_pos.z * side_sign) < -0.18:
		return

	var rel_xz: Vector2 = Vector2(b_pos.x - global_position.x, b_pos.z - global_position.z)
	var horiz_dist: float = rel_xz.length()
	var max_reach: float = stats.get_max_lunge_reach()
	if horiz_dist > max_reach:
		return

	var max_height: float = global_position.y + 2.42
	if b_pos.y > max_height or b_pos.y < 0.03:
		return

	# Si el jugador pulso dentro del buffer de 150 ms ligeramente antes y la pelota se acerca
	# directamente a la zona dulce frontal, espera unos ticks hasta el punto optimo de impacto.
	var forward_dir: Vector3 = Vector3(0.0, 0.0, -side_sign)
	var ideal_spot: Vector3 = global_position + forward_dir * 0.40
	var to_ideal: Vector3 = b_pos - ideal_spot
	var approaching_sweet_spot: bool = to_ideal.dot(b_state.velocity) < -1.0
	var horiz_to_ideal: float = Vector2(to_ideal.x, to_ideal.z).length()

	if approaching_sweet_spot and horiz_to_ideal > 0.34 and _buffer_timer > 0.022:
		return

	_execute_strike(_buffered_intent, _buffered_power_ratio)


func _execute_strike(intent: ShotSystem.ShotIntent, power_ratio: float) -> void:
	var b_state: BallPhysics.SimState = _ball.get_sim_state()
	var b_pos: Vector3 = b_state.position
	var rel_xz: Vector2 = Vector2(b_pos.x - global_position.x, b_pos.z - global_position.z)
	var horiz_dist: float = rel_xz.length()

	# Activa estirada (lunge) si la pelota esta fuera del radio comodo.
	var triggered_lunge: bool = false
	if horiz_dist > stats.comfort_strike_radius and horiz_dist > 0.01:
		triggered_lunge = true
		_is_lunging = true
		_lunge_timer = stats.lunge_duration_sec
		var lunge_dir: Vector2 = rel_xz / horiz_dist
		_lunge_velocity = Vector3(lunge_dir.x, 0.0, lunge_dir.y) * stats.lunge_burst_speed
		_stamina_current = maxf(_stamina_current - stats.lunge_stamina_cost * stats.get_stamina_drain_scale(), 0.0)

	# Pequeño salto atletico automatico en Smash si la pelota viene muy alta.
	if b_pos.y >= 1.62 and is_on_floor():
		velocity.y = stats.jump_velocity_mps * 0.72

	_shot_counter += 1
	var seed_val: int = b_state.step_index * 31 + _shot_counter * 97 + player_id * 13
	var stamina_ratio: float = _stamina_current / 100.0

	ShotSystem.build_shot(
		intent,
		global_position,
		velocity,
		side_sign,
		is_on_floor(),
		triggered_lunge or _is_lunging,
		stamina_ratio,
		b_pos,
		_aim_world_target,
		_bounces_on_my_side,
		power_ratio,
		seed_val,
		stats,
		_ball.ball_config,
		court_config,
		_last_shot_result
	)

	var shot_name: String = ShotSystem.get_shot_name(_last_shot_result.shot_type)
	var timing_str: String = ShotSystem.get_timing_label(_last_shot_result.timing_grade)
	var quality_pct: int = int(round(_last_shot_result.total_quality * 100.0))

	# Si voleo pisando la cocina, muestra aviso pedagogico (la falta formal entra en RulesEngine Fase 4).
	var nvz_volley_warn: String = ""
	if _bounces_on_my_side == 0 and _in_kitchen and assist_kitchen_warning:
		nvz_volley_warn = " [¡COCINA!]"

	_ball.launch(
		b_pos,
		_last_shot_result.launch_velocity,
		_last_shot_result.launch_spin,
		"%s (%s)" % [shot_name, timing_str]
	)

	_buffered_intent = ShotSystem.ShotIntent.NONE
	_buffer_timer = 0.0
	_shot_cooldown_timer = SHOT_COOLDOWN_SEC
	_bounces_on_my_side = 0

	_show_shot_feedback("%s · %s%s" % [shot_name, timing_str, nvz_volley_warn], _last_shot_result.timing_grade)
	_transition_to_state(State.STRIKING)

	if EventBus != null:
		EventBus.player_shot_executed.emit(
			player_id,
			shot_name,
			timing_str,
			quality_pct,
			_last_shot_result.final_target
		)


func _update_state_machine(delta: float) -> void:
	match _state:
		State.STRIKING:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_transition_to_state(State.RECOVERING)
		State.RECOVERING:
			_state_timer -= delta
			if _state_timer <= 0.0:
				var moving: bool = Vector2(velocity.x, velocity.z).length_squared() > 0.06
				_transition_to_state(State.POSITIONING if moving else State.WAIT)
		State.WAIT:
			if Vector2(velocity.x, velocity.z).length_squared() > 0.08:
				_transition_to_state(State.POSITIONING)
		State.POSITIONING:
			if Vector2(velocity.x, velocity.z).length_squared() <= 0.04:
				_transition_to_state(State.WAIT)


func _transition_to_state(next_state: State) -> void:
	if _state == next_state and next_state != State.STRIKING:
		return
	_state = next_state
	match _state:
		State.STRIKING:
			_state_timer = STRIKE_ACTIVE_SEC
		State.RECOVERING:
			var extra_lunge: float = 0.09 if _is_lunging else 0.0
			_state_timer = stats.get_recovery_duration() + extra_lunge
		_:
			_state_timer = 0.0

	if EventBus != null:
		EventBus.player_state_changed.emit(player_id, get_state_label())


func _clamp_position_to_play_area() -> void:
	var max_x: float = court_config.surround_width * 0.5 - 0.45
	var max_z: float = court_config.surround_length * 0.5 - 0.45
	var min_net_dist: float = 0.28

	global_position.x = clampf(global_position.x, -max_x, max_x)
	if side_sign > 0.0:
		global_position.z = clampf(global_position.z, min_net_dist, max_z)
	else:
		global_position.z = clampf(global_position.z, -max_z, -min_net_dist)


func _update_kitchen_status() -> void:
	var now_in_kitchen: bool = court_config.is_footprint_touching_kitchen(global_position, FOOT_RADIUS_M)
	if now_in_kitchen != _in_kitchen:
		_in_kitchen = now_in_kitchen
		if EventBus != null:
			EventBus.player_kitchen_state_changed.emit(player_id, _in_kitchen)


func _update_visual_presentation(delta: float) -> void:
	# Orientacion del modelo: mira hacia la red (-side_sign en Z), con ligera inclinacion al correr.
	var forward_z: float = -side_sign
	var look_dir: Vector3 = Vector3(velocity.x * 0.08, 0.0, forward_z).normalized()
	var target_basis: Basis = Basis.looking_at(look_dir, Vector3.UP)
	var cur_q: Quaternion = _model_root.basis.get_rotation_quaternion()
	var dst_q: Quaternion = target_basis.get_rotation_quaternion()
	_model_root.basis = Basis(cur_q.slerp(dst_q, clampf(14.0 * delta, 0.0, 1.0)))

	# Animacion procedural de zancada en piernas y brazo libre.
	var horiz_spd: float = Vector2(velocity.x, velocity.z).length()
	var bob_amp: float = 0.025 if horiz_spd > 0.3 else 0.010
	_model_root.position.y = absf(sin(_idle_anim_phase * (1.7 if horiz_spd > 0.3 else 0.9))) * bob_amp

	if horiz_spd > 0.25:
		_stride_phase += delta * clampf(horiz_spd * 3.1, 4.0, 14.0)
	var stride_amp: float = clampf(horiz_spd / 5.5, 0.0, 1.0) * 0.58
	var leg_angle: float = sin(_stride_phase) * stride_amp
	if _leg_left != null:
		_leg_left.rotation.x = lerpf(_leg_left.rotation.x, leg_angle, clampf(14.0 * delta, 0.0, 1.0))
	if _leg_right != null:
		_leg_right.rotation.x = lerpf(_leg_right.rotation.x, -leg_angle, clampf(14.0 * delta, 0.0, 1.0))
	if _off_arm_pivot != null:
		_off_arm_pivot.rotation.x = lerpf(_off_arm_pivot.rotation.x, -leg_angle * 0.65, clampf(12.0 * delta, 0.0, 1.0))

	# Animacion procedural limpia del brazo/pala durante el swing y retorno a guardia.
	if _state == State.STRIKING:
		var swing_progress: float = 1.0 - clampf(_state_timer / STRIKE_ACTIVE_SEC, 0.0, 1.0)
		var hand_sign: float = -1.0 if left_handed else 1.0
		var pitch_angle: float = lerpf(deg_to_rad(32.0), deg_to_rad(-58.0), swing_progress)
		var yaw_angle: float = lerpf(deg_to_rad(-38.0 * hand_sign), deg_to_rad(42.0 * hand_sign), swing_progress)
		_shoulder_pivot.rotation = Vector3(pitch_angle, yaw_angle, 0.0)
	else:
		_shoulder_pivot.rotation = _shoulder_pivot.rotation.lerp(Vector3(deg_to_rad(12.0), 0.0, 0.0), clampf(12.0 * delta, 0.0, 1.0))

	# Aro a los pies: aviso de cocina (ambar/rojo) vs listo en pista (cian/verde).
	if _foot_ring_mat != null:
		if _in_kitchen and assist_kitchen_warning:
			_foot_ring_mat.albedo_color = Color(1.0, 0.36, 0.14, 0.86)
		elif _buffer_timer > 0.0:
			_foot_ring_mat.albedo_color = Color(0.95, 1.0, 0.25, 0.82)
		else:
			_foot_ring_mat.albedo_color = Color(0.20, 0.88, 1.0, 0.52)

	# Reticula de apuntado en campo contrario.
	if _aim_reticle != null:
		_aim_reticle.global_position = Vector3(_aim_world_target.x, 0.006, _aim_world_target.z)

	# Desvanecimiento del cartel 3D de calidad de golpe.
	if _feedback_timer > 0.0:
		_feedback_timer -= delta
		if _feedback_timer <= 0.0:
			_feedback_label.visible = false


func _show_shot_feedback(text: String, grade: ShotSystem.TimingGrade) -> void:
	_feedback_label.text = text
	match grade:
		ShotSystem.TimingGrade.PERFECT:
			_feedback_label.modulate = Color(0.32, 1.0, 0.52, 1.0)
		ShotSystem.TimingGrade.GOOD:
			_feedback_label.modulate = Color(0.92, 0.98, 0.35, 1.0)
		ShotSystem.TimingGrade.EARLY:
			_feedback_label.modulate = Color(1.0, 0.65, 0.22, 1.0)
		ShotSystem.TimingGrade.LATE:
			_feedback_label.modulate = Color(1.0, 0.42, 0.32, 1.0)
	_feedback_label.visible = true
	_feedback_timer = 1.25


func _configure_visual_materials() -> void:
	_foot_ring_mat = StandardMaterial3D.new()
	_foot_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_foot_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_foot_ring_mat.albedo_color = Color(0.20, 0.88, 1.0, 0.52)
	_foot_ring.material_override = _foot_ring_mat

	_reticle_mat = StandardMaterial3D.new()
	_reticle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reticle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reticle_mat.albedo_color = Color(1.0, 0.52, 0.16, 0.85)
	var reticle_mesh: MeshInstance3D = _aim_reticle.get_node_or_null("ReticleRing") as MeshInstance3D
	if reticle_mesh != null:
		reticle_mesh.material_override = _reticle_mat


func _build_rounded_paddle_meshes() -> void:
	if _paddle_mesh != null:
		_paddle_mesh.mesh = _create_rounded_prism_mesh(0.20, 0.27, 0.068, 0.015, 7)
	if _paddle_edge_mesh != null:
		_paddle_edge_mesh.mesh = _create_rounded_prism_mesh(0.212, 0.282, 0.074, 0.011, 7)


func _create_rounded_prism_mesh(
	width: float,
	height: float,
	corner_radius: float,
	thickness: float,
	corner_steps: int
) -> ArrayMesh:
	var hw: float = width * 0.5
	var hh: float = height * 0.5
	var r: float = clampf(corner_radius, 0.005, minf(hw, hh) - 0.002)
	var hz: float = thickness * 0.5

	var centers: Array[Vector2] = [
		Vector2(hw - r, hh - r),
		Vector2(-hw + r, hh - r),
		Vector2(-hw + r, -hh + r),
		Vector2(hw - r, -hh + r),
	]
	var start_angles: Array[float] = [0.0, PI * 0.5, PI, PI * 1.5]
	var ring: PackedVector2Array = PackedVector2Array()

	for c_idx: int in range(4):
		var c: Vector2 = centers[c_idx]
		var a0: float = start_angles[c_idx]
		for s: int in range(corner_steps + 1):
			var ang: float = a0 + (PI * 0.5) * (float(s) / float(corner_steps))
			ring.append(Vector2(c.x + cos(ang) * r, c.y + sin(ang) * r))

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n_pts: int = ring.size()
	var front_center: Vector3 = Vector3(0.0, 0.0, hz)
	var back_center: Vector3 = Vector3(0.0, 0.0, -hz)

	for i: int in range(n_pts):
		var next_i: int = (i + 1) % n_pts
		var p0: Vector2 = ring[i]
		var p1: Vector2 = ring[next_i]

		# Cara frontal (+Z)
		st.set_normal(Vector3(0.0, 0.0, 1.0))
		st.add_vertex(front_center)
		st.add_vertex(Vector3(p0.x, p0.y, hz))
		st.add_vertex(Vector3(p1.x, p1.y, hz))

		# Cara trasera (-Z)
		st.set_normal(Vector3(0.0, 0.0, -1.0))
		st.add_vertex(back_center)
		st.add_vertex(Vector3(p1.x, p1.y, -hz))
		st.add_vertex(Vector3(p0.x, p0.y, -hz))

		# Canto lateral redondeado
		var edge_dir: Vector2 = (p1 - p0).normalized()
		var side_n: Vector3 = Vector3(edge_dir.y, -edge_dir.x, 0.0)
		var f0: Vector3 = Vector3(p0.x, p0.y, hz)
		var f1: Vector3 = Vector3(p1.x, p1.y, hz)
		var b0: Vector3 = Vector3(p0.x, p0.y, -hz)
		var b1: Vector3 = Vector3(p1.x, p1.y, -hz)

		st.set_normal(side_n)
		st.add_vertex(f0)
		st.add_vertex(b0)
		st.add_vertex(b1)

		st.set_normal(side_n)
		st.add_vertex(f0)
		st.add_vertex(b1)
		st.add_vertex(f1)

	return st.commit()


func _update_handedness_layout() -> void:
	if _shoulder_pivot == null:
		return
	var hand_x: float = -0.25 if left_handed else 0.25
	_shoulder_pivot.position = Vector3(hand_x, 1.26, -0.02)
	if _off_arm_pivot != null:
		_off_arm_pivot.position = Vector3(-hand_x, 1.26, -0.02)
	if _paddle_mesh != null:
		_paddle_mesh.position.x = -0.08 if left_handed else 0.08


func _on_ball_launched(_pos: Vector3, vel: Vector3, _spin: Vector3, _label: String) -> void:
	# Si la pelota acaba de ser lanzada hacia este campo desde el otro lado, reinicia contador de botes propios.
	if vel.z * side_sign > 0.0:
		_bounces_on_my_side = 0


func _on_ball_bounced(ground_pos: Vector3, _total_bounces: int, _zone: StringName, _vy: float) -> void:
	if ground_pos.z * side_sign > 0.0:
		_bounces_on_my_side += 1
