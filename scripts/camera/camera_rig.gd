class_name CameraRig
extends Node3D
## Controlador de camara con vistas trasera, lateral y cenital.
## Garantiza matematicamente que la cocina, la pista y el objetivo seguido permanezcan
## dentro del encuadre tanto en vertical (movil) como en horizontal (PC/movil).

@export var court_config: CourtConfig
@export_range(0.65, 0.96, 0.01) var framing_margin: float = 0.88
@export_range(20.0, 65.0, 1.0) var rear_elevation_deg: float = 36.0
@export_range(30.0, 65.0, 1.0) var rear_fov_deg: float = 44.0
@export_range(15.0, 55.0, 1.0) var side_elevation_deg: float = 30.0
@export_range(30.0, 65.0, 1.0) var side_fov_deg: float = 42.0
@export_range(30.0, 65.0, 1.0) var top_down_fov_deg: float = 42.0
@export_range(0.5, 10.0, 0.2) var follow_smoothing: float = 2.0
@export_range(1.0, 20.0, 0.5) var transition_smoothing: float = 5.5

@onready var _camera: Camera3D = $CameraPivot/Camera3D

var _view_mode: GameState.CameraView = GameState.CameraView.REAR
var _mandatory_points: Array[Vector3] = []
var _kitchen_points: Array[Vector3] = []
var _has_tracked_target: bool = false
var _tracked_target_world: Vector3 = Vector3.ZERO
var _has_secondary_target: bool = false
var _secondary_target_world: Vector3 = Vector3.ZERO
var _smoothed_focus: Vector3 = Vector3.ZERO
var _desired_cam_pos: Vector3 = Vector3.ZERO
var _desired_cam_basis: Basis = Basis.IDENTITY
var _desired_fov: float = 44.0
var _current_distance: float = 15.0


func _ready() -> void:
	if court_config == null:
		if GameState != null and GameState.court_config != null:
			court_config = GameState.court_config
		else:
			court_config = CourtConfig.new()

	_mandatory_points = court_config.get_framing_anchor_points()
	_kitchen_points = court_config.get_kitchen_corner_points()
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.current = true

	var viewport: Viewport = get_viewport()
	if viewport != null:
		viewport.size_changed.connect(_on_viewport_size_changed)

	if EventBus != null:
		EventBus.camera_view_changed.connect(_on_camera_view_changed)
	if GameState != null:
		_view_mode = GameState.current_camera_view

	_smoothed_focus = _get_base_focus_for_view(_view_mode)
	_recompute_desired_transform()
	_apply_transform_instant()


func _process(delta: float) -> void:
	var target_focus: Vector3 = _compute_target_focus()
	var focus_weight: float = 1.0 - exp(-follow_smoothing * delta)
	_smoothed_focus = _smoothed_focus.lerp(target_focus, focus_weight)

	_recompute_desired_transform()

	var cam_weight: float = 1.0 - exp(-transition_smoothing * delta)
	_camera.global_position = _camera.global_position.lerp(_desired_cam_pos, cam_weight)

	var current_quat: Quaternion = _camera.global_basis.get_rotation_quaternion()
	var target_quat: Quaternion = _desired_cam_basis.get_rotation_quaternion()
	_camera.global_basis = Basis(current_quat.slerp(target_quat, cam_weight))
	_camera.fov = lerpf(_camera.fov, _desired_fov, cam_weight)


func set_view_mode(view: GameState.CameraView, instant: bool = false) -> void:
	_view_mode = view
	if instant:
		_smoothed_focus = _compute_target_focus()
		_recompute_desired_transform()
		_apply_transform_instant()


func set_tracked_position(world_pos: Vector3) -> void:
	_has_tracked_target = true
	_tracked_target_world = world_pos


func clear_tracked_position() -> void:
	_has_tracked_target = false
	_tracked_target_world = Vector3.ZERO


func set_secondary_tracked_position(world_pos: Vector3) -> void:
	_has_secondary_target = true
	_secondary_target_world = world_pos


func clear_secondary_tracked_position() -> void:
	_has_secondary_target = false
	_secondary_target_world = Vector3.ZERO


func get_camera() -> Camera3D:
	return _camera


func get_current_distance() -> float:
	return _current_distance


func is_world_point_visible(world_point: Vector3) -> bool:
	var viewport: Viewport = get_viewport()
	if viewport == null or _camera == null:
		return false
	var rect_size: Vector2 = viewport.get_visible_rect().size
	if rect_size.x <= 0.0 or rect_size.y <= 0.0:
		return false

	var local_pos: Vector3 = _camera.global_transform.affine_inverse() * world_point
	var depth: float = -local_pos.z
	if depth <= _camera.near or depth >= _camera.far:
		return false

	var tan_v: float = tan(deg_to_rad(_camera.fov * 0.5))
	var aspect: float = rect_size.x / rect_size.y
	var tan_h: float = tan_v * aspect
	return absf(local_pos.x) <= depth * tan_h and absf(local_pos.y) <= depth * tan_v


func is_kitchen_fully_visible() -> bool:
	for corner: Vector3 in _kitchen_points:
		if not is_world_point_visible(corner):
			return false
	return true


func _on_camera_view_changed(view_mode_int: int) -> void:
	set_view_mode(view_mode_int as GameState.CameraView, false)


func _on_viewport_size_changed() -> void:
	_recompute_desired_transform()


func _apply_transform_instant() -> void:
	_camera.global_position = _desired_cam_pos
	_camera.global_basis = _desired_cam_basis
	_camera.fov = _desired_fov


func _get_base_focus_for_view(view: GameState.CameraView) -> Vector3:
	match view:
		GameState.CameraView.REAR:
			return Vector3(0.0, 0.0, 0.35)
		GameState.CameraView.SIDE:
			return Vector3(0.0, 0.2, 0.0)
		GameState.CameraView.TOP_DOWN:
			return Vector3(0.0, 0.0, 0.0)
		_:
			return Vector3.ZERO


func _compute_target_focus() -> Vector3:
	var base_focus: Vector3 = _get_base_focus_for_view(_view_mode)
	if not _has_tracked_target:
		return base_focus

	# Seguimiento muy sutil para mantener la pista estable sin marear al jugador.
	var influence: Vector3 = Vector3.ZERO
	match _view_mode:
		GameState.CameraView.REAR:
			influence = Vector3(0.055, 0.0, 0.025)
		GameState.CameraView.SIDE:
			influence = Vector3(0.0, 0.0, 0.05)
		GameState.CameraView.TOP_DOWN:
			influence = Vector3.ZERO

	var hw: float = court_config.get_half_width()
	var hl: float = court_config.get_half_length()
	var offset_x: float = clampf(_tracked_target_world.x * influence.x, -hw * 0.12, hw * 0.12)
	var offset_z: float = clampf(_tracked_target_world.z * influence.z, -hl * 0.06, hl * 0.06)
	return base_focus + Vector3(offset_x, 0.0, offset_z)


func _recompute_desired_transform() -> void:
	var viewport: Viewport = get_viewport()
	var aspect: float = 16.0 / 9.0
	if viewport != null:
		var rect_size: Vector2 = viewport.get_visible_rect().size
		if rect_size.x > 0.0 and rect_size.y > 0.0:
			aspect = rect_size.x / rect_size.y

	var cam_back: Vector3
	var up_axis: Vector3 = Vector3.UP

	match _view_mode:
		GameState.CameraView.REAR:
			var elev: float = deg_to_rad(rear_elevation_deg)
			cam_back = Vector3(0.0, sin(elev), cos(elev)).normalized()
			_desired_fov = rear_fov_deg
		GameState.CameraView.SIDE:
			var elev: float = deg_to_rad(side_elevation_deg)
			cam_back = Vector3(cos(elev), sin(elev), 0.0).normalized()
			_desired_fov = side_fov_deg
		GameState.CameraView.TOP_DOWN:
			cam_back = Vector3(0.0, 1.0, 0.0)
			up_axis = Vector3(0.0, 0.0, -1.0)
			_desired_fov = top_down_fov_deg

	_desired_cam_basis = Basis.looking_at(-cam_back, up_axis)
	_current_distance = _compute_required_distance(_smoothed_focus, _desired_cam_basis, _desired_fov, aspect)
	_desired_cam_pos = _smoothed_focus + _desired_cam_basis.z * _current_distance


func _compute_required_distance(
	look_target: Vector3,
	cam_basis: Basis,
	fov_deg: float,
	aspect: float
) -> float:
	var tan_v: float = tan(deg_to_rad(fov_deg * 0.5)) * framing_margin
	var tan_h: float = tan_v * aspect
	var right_axis: Vector3 = cam_basis.x
	var up_axis: Vector3 = cam_basis.y
	var back_axis: Vector3 = cam_basis.z

	var required_d: float = 4.0
	for point: Vector3 in _mandatory_points:
		required_d = maxf(
			required_d,
			_distance_for_point(point, look_target, right_axis, up_axis, back_axis, tan_h, tan_v)
		)

	# Incluye altura fija en fondos para garantizar que cabeza del jugador y globos quepan sin hacer zoom reactivo.
	var hl: float = court_config.get_half_length()
	var hw: float = court_config.get_half_width()
	var headroom_points: Array[Vector3] = [
		Vector3(-hw, 1.95, hl + 0.4),
		Vector3(hw, 1.95, hl + 0.4),
		Vector3(-hw, 1.95, -hl - 0.4),
		Vector3(hw, 1.95, -hl - 0.4),
	]
	for hp: Vector3 in headroom_points:
		required_d = maxf(
			required_d,
			_distance_for_point(hp, look_target, right_axis, up_axis, back_axis, tan_h, tan_v)
		)

	return required_d


func _distance_for_point(
	world_point: Vector3,
	look_target: Vector3,
	right_axis: Vector3,
	up_axis: Vector3,
	back_axis: Vector3,
	tan_h: float,
	tan_v: float
) -> float:
	var rel: Vector3 = world_point - look_target
	var proj_back: float = rel.dot(back_axis)
	var proj_x: float = absf(rel.dot(right_axis))
	var proj_y: float = absf(rel.dot(up_axis))
	var d_x: float = proj_back + proj_x / maxf(tan_h, 0.01)
	var d_y: float = proj_back + proj_y / maxf(tan_v, 0.01)
	return maxf(maxf(d_x, d_y), proj_back + 1.0)
