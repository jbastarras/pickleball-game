class_name BallVisualAids
extends Node3D
## Ayudas visuales reutilizables sin asignaciones por fotograma:
## 1) Pool fijo de marcas de bote en suelo.
## 2) Indicador anticipado de primer bote (usando predict_trajectory).
## 3) Arco 3D de trayectoria prevista para depuracion y entrenamiento.

const BOUNCE_POOL_SIZE: int = 10
const BOUNCE_MARK_LIFETIME: float = 3.2

@export var show_predicted_arc: bool = true
@export var show_bounce_indicator: bool = true

@onready var _arc_mesh_instance: MeshInstance3D = $PredictedArcMesh
@onready var _bounce_indicator: Node3D = $PredictedBounceIndicator
@onready var _indicator_outer_ring: MeshInstance3D = $PredictedBounceIndicator/OuterRing
@onready var _indicator_inner_disc: MeshInstance3D = $PredictedBounceIndicator/InnerDisc
@onready var _marks_container: Node3D = $BounceMarksPool

var _ball: Ball
var _arc_immediate: ImmediateMesh
var _arc_material: StandardMaterial3D
var _indicator_outer_mat: StandardMaterial3D
var _indicator_inner_mat: StandardMaterial3D
var _pulse_time: float = 0.0
var _awaiting_first_bounce: bool = false

var _mark_meshes: Array[MeshInstance3D] = []
var _mark_materials: Array[StandardMaterial3D] = []
var _mark_ages: PackedFloat32Array = PackedFloat32Array()
var _mark_base_alphas: PackedFloat32Array = PackedFloat32Array()
var _next_mark_index: int = 0


func _ready() -> void:
	_setup_arc_visual()
	_setup_bounce_indicator()
	_setup_bounce_mark_pool()

	if EventBus != null:
		EventBus.ball_launched.connect(_on_ball_launched)
		EventBus.ball_bounced.connect(_on_ball_bounced)
		EventBus.ball_stopped.connect(_on_ball_stopped)
		EventBus.debug_trajectory_toggled.connect(set_trajectory_visible)


func bind_ball(ball: Ball) -> void:
	_ball = ball
	_rebuild_predicted_arc()


func set_trajectory_visible(enabled: bool) -> void:
	show_predicted_arc = enabled
	show_bounce_indicator = enabled
	_arc_mesh_instance.visible = enabled
	if not enabled:
		_bounce_indicator.visible = false
	elif _awaiting_first_bounce and _ball != null and _ball.get_cached_prediction().has_first_bounce:
		_bounce_indicator.visible = true


func _process(delta: float) -> void:
	_pulse_time += delta * 5.0
	if _bounce_indicator.visible:
		var pulse_scale: float = 1.0 + 0.08 * sin(_pulse_time)
		_bounce_indicator.scale = Vector3(pulse_scale, 1.0, pulse_scale)

	# Actualiza desvanecimiento del pool fijo de marcas de bote sin crear objetos.
	for i: int in range(BOUNCE_POOL_SIZE):
		var age: float = _mark_ages[i]
		if age < 0.0:
			continue
		age += delta
		if age >= BOUNCE_MARK_LIFETIME:
			_mark_ages[i] = -1.0
			_mark_meshes[i].visible = false
		else:
			_mark_ages[i] = age
			var remain: float = 1.0 - (age / BOUNCE_MARK_LIFETIME)
			var col: Color = _mark_materials[i].albedo_color
			col.a = _mark_base_alphas[i] * remain
			_mark_materials[i].albedo_color = col


func _setup_arc_visual() -> void:
	_arc_immediate = ImmediateMesh.new()
	_arc_mesh_instance.mesh = _arc_immediate
	_arc_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_arc_material = StandardMaterial3D.new()
	_arc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc_material.vertex_color_use_as_albedo = true
	_arc_mesh_instance.material_override = _arc_material


func _setup_bounce_indicator() -> void:
	var outer_torus: TorusMesh = TorusMesh.new()
	outer_torus.inner_radius = 0.14
	outer_torus.outer_radius = 0.19
	outer_torus.rings = 24
	outer_torus.ring_segments = 8
	_indicator_outer_ring.mesh = outer_torus
	_indicator_outer_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_indicator_outer_mat = StandardMaterial3D.new()
	_indicator_outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_indicator_outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_indicator_outer_mat.albedo_color = Color(0.20, 0.98, 0.55, 0.88)
	_indicator_outer_ring.material_override = _indicator_outer_mat

	var inner_cyl: CylinderMesh = CylinderMesh.new()
	inner_cyl.top_radius = 0.032
	inner_cyl.bottom_radius = 0.032
	inner_cyl.height = 0.002
	inner_cyl.radial_segments = 16
	_indicator_inner_disc.mesh = inner_cyl
	_indicator_inner_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_indicator_inner_mat = StandardMaterial3D.new()
	_indicator_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_indicator_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_indicator_inner_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.92)
	_indicator_inner_disc.material_override = _indicator_inner_mat

	_bounce_indicator.visible = false


func _setup_bounce_mark_pool() -> void:
	_mark_ages.resize(BOUNCE_POOL_SIZE)
	_mark_base_alphas.resize(BOUNCE_POOL_SIZE)

	var footprint_r: float = 0.028
	if GameState != null and GameState.ball_config != null:
		footprint_r = maxf(GameState.ball_config.contact_footprint_radius * 1.25, 0.026)

	var shared_disc: CylinderMesh = CylinderMesh.new()
	shared_disc.top_radius = footprint_r
	shared_disc.bottom_radius = footprint_r
	shared_disc.height = 0.0018
	shared_disc.radial_segments = 16

	for i: int in range(BOUNCE_POOL_SIZE):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "BounceMark_%d" % i
		mi.mesh = shared_disc
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false

		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.95, 1.0, 0.30, 0.85)
		mi.material_override = mat

		_marks_container.add_child(mi)
		_mark_meshes.append(mi)
		_mark_materials.append(mat)
		_mark_ages[i] = -1.0
		_mark_base_alphas[i] = 0.85


func _on_ball_launched(_pos: Vector3, _vel: Vector3, _spin: Vector3, _label: String) -> void:
	_awaiting_first_bounce = true
	_rebuild_predicted_arc()


func _on_ball_bounced(ground_pos: Vector3, bounce_count: int, zone: StringName, _impact_vy: float) -> void:
	_spawn_pooled_bounce_mark(ground_pos, zone)
	if bounce_count >= 1:
		_awaiting_first_bounce = false
		_bounce_indicator.visible = false


func _on_ball_stopped(_final_pos: Vector3) -> void:
	_awaiting_first_bounce = false
	_bounce_indicator.visible = false


func _spawn_pooled_bounce_mark(ground_pos: Vector3, zone: StringName) -> void:
	var idx: int = _next_mark_index
	_next_mark_index = (_next_mark_index + 1) % BOUNCE_POOL_SIZE

	var col: Color = _color_for_zone(zone)
	_mark_materials[idx].albedo_color = col
	_mark_base_alphas[idx] = col.a
	_mark_ages[idx] = 0.0
	_mark_meshes[idx].position = Vector3(ground_pos.x, 0.0028, ground_pos.z)
	_mark_meshes[idx].visible = true


func _rebuild_predicted_arc() -> void:
	if _arc_immediate == null:
		return
	_arc_immediate.clear_surfaces()
	if _ball == null:
		_bounce_indicator.visible = false
		return

	var pred: BallPhysics.TrajectoryResult = _ball.get_cached_prediction()
	var count: int = pred.points.size()
	if count < 2:
		_bounce_indicator.visible = false
		return

	if pred.has_first_bounce and show_bounce_indicator:
		var zone_col: Color = _color_for_zone(pred.first_bounce_zone)
		_indicator_outer_mat.albedo_color = Color(zone_col.r, zone_col.g, zone_col.b, 0.90)
		_bounce_indicator.position = Vector3(
			pred.first_bounce_position.x,
			0.0045,
			pred.first_bounce_position.z
		)
		_bounce_indicator.visible = true
	else:
		_bounce_indicator.visible = false

	_arc_mesh_instance.visible = show_predicted_arc
	var first_b_step: int = pred.first_bounce_step if pred.has_first_bounce else count + 1
	var second_b_step: int = pred.second_bounce_step if pred.has_second_bounce else count + 1

	_arc_immediate.surface_begin(Mesh.PRIMITIVE_LINES)
	var emitted: int = 0
	# Dibujamos segmentos discontinuos cada 2 pasos de 120 Hz para nitidez visual en movil y PC.
	var stride: int = 2
	var idx: int = 0
	while idx + stride < count:
		var p_a: Vector3 = pred.points[idx]
		var p_b: Vector3 = pred.points[idx + stride]
		var seg_col: Color
		if idx < first_b_step:
			seg_col = Color(0.18, 0.95, 1.0, 0.85)
		elif idx < second_b_step:
			seg_col = Color(1.0, 0.82, 0.22, 0.72)
		else:
			seg_col = Color(1.0, 0.45, 0.25, 0.50)

		_arc_immediate.surface_set_color(seg_col)
		_arc_immediate.surface_add_vertex(p_a)
		_arc_immediate.surface_set_color(seg_col)
		_arc_immediate.surface_add_vertex(p_b)
		emitted += 2
		idx += stride * 2

	if emitted == 0:
		_arc_immediate.surface_set_color(Color(0.18, 0.95, 1.0, 0.85))
		_arc_immediate.surface_add_vertex(pred.points[0])
		_arc_immediate.surface_set_color(Color(0.18, 0.95, 1.0, 0.85))
		_arc_immediate.surface_add_vertex(pred.points[count - 1])

	_arc_immediate.surface_end()


func _color_for_zone(zone: StringName) -> Color:
	match zone:
		&"out":
			return Color(1.0, 0.26, 0.24, 0.90)
		&"kitchen", &"kitchen_line":
			return Color(0.15, 0.95, 0.88, 0.88)
		&"boundary_line", &"center_line":
			return Color(0.35, 1.0, 0.38, 0.92)
		_:
			return Color(0.75, 1.0, 0.32, 0.86)
