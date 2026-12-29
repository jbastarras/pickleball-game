class_name MainStage
extends Node3D
## Escena principal de Fase 2: integra la pista reglamentaria, la camara adaptable,
## la pelota determinista a 120 Hz, ayudas visuales reutilizables, pala de prueba CCD
## y el lanzador interactivo de verificacion fisica.

const DESKTOP_LANDSCAPE_SIZE: Vector2i = Vector2i(1280, 720)
const DESKTOP_PORTRAIT_SIZE: Vector2i = Vector2i(450, 800)
const AUTO_SHOT_CYCLE_SIM_SEC: float = 3.1
const TEST_PADDLE_ORIGIN: Vector3 = Vector3(0.0, 1.06, -2.45)

@onready var _camera_rig: CameraRig = $CameraRig
@onready var _ball: Ball = $Ball
@onready var _visual_aids: BallVisualAids = $BallVisualAids
@onready var _test_paddle_node: Node3D = $TestPaddleMarker
@onready var _overlay: CameraScaleOverlay = $CameraScaleOverlay

var _test_paddle_surface: BallPhysics.PaddleSurface = BallPhysics.PaddleSurface.new()
var _guides_enabled: bool = false
var _trajectory_enabled: bool = true
var _slow_mo_enabled: bool = false
var _auto_launcher_enabled: bool = true
var _desktop_portrait_preview: bool = false
var _auto_preset_index: int = 0
var _post_stop_wait_sec: float = 0.0


func _ready() -> void:
	_configure_test_paddle()
	_visual_aids.bind_ball(_ball)
	_overlay.bind_stage_nodes(_camera_rig, _ball)
	_overlay.shot_preset_requested.connect(_on_shot_preset_requested)
	_overlay.desktop_aspect_toggle_requested.connect(_toggle_desktop_aspect)

	EventBus.debug_scale_guides_toggled.connect(_on_guides_toggled)
	EventBus.debug_trajectory_toggled.connect(_on_trajectory_toggled)
	EventBus.debug_slow_motion_toggled.connect(_on_slow_motion_toggled)
	EventBus.debug_auto_launcher_toggled.connect(_on_auto_launcher_toggled)

	fire_preset(BallLauncher.Preset.DRIVE_TOPSPIN)


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _process(delta: float) -> void:
	var state: BallPhysics.SimState = _ball.get_sim_state()
	if state.is_active:
		_camera_rig.set_tracked_position(_ball.global_position)
		_post_stop_wait_sec = 0.0
	else:
		_post_stop_wait_sec += delta

	if _auto_launcher_enabled:
		var sim_time_exceeded: bool = state.elapsed_time >= AUTO_SHOT_CYCLE_SIM_SEC
		var settled_after_stop: bool = (not state.is_active) and _post_stop_wait_sec >= 0.75
		if sim_time_exceeded or settled_after_stop:
			_auto_preset_index = (_auto_preset_index + 1) % BallLauncher.Preset.size()
			fire_preset(_auto_preset_index as BallLauncher.Preset)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event: InputEventKey = event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return

	match key_event.keycode:
		KEY_1:
			GameState.set_camera_view(GameState.CameraView.REAR)
		KEY_2:
			GameState.set_camera_view(GameState.CameraView.SIDE)
		KEY_3:
			GameState.set_camera_view(GameState.CameraView.TOP_DOWN)
		KEY_C:
			GameState.cycle_camera_view()
		KEY_SPACE:
			_manual_fire(BallLauncher.Preset.DRIVE_TOPSPIN)
		KEY_V:
			_manual_fire(BallLauncher.Preset.SLICE_BACKSPIN)
		KEY_D:
			_manual_fire(BallLauncher.Preset.DINK_KITCHEN)
		KEY_L:
			_manual_fire(BallLauncher.Preset.HIGH_LOB)
		KEY_N:
			_manual_fire(BallLauncher.Preset.NET_TAPE_LET)
		KEY_M:
			_manual_fire(BallLauncher.Preset.NET_MESH_HIT)
		KEY_B:
			_manual_fire(BallLauncher.Preset.MAGNUS_SIDESPIN)
		KEY_K:
			_manual_fire(BallLauncher.Preset.PADDLE_CCD_SMASH)
		KEY_R:
			EventBus.debug_trajectory_toggled.emit(not _trajectory_enabled)
		KEY_Z:
			EventBus.debug_slow_motion_toggled.emit(not _slow_mo_enabled)
		KEY_A:
			EventBus.debug_auto_launcher_toggled.emit(not _auto_launcher_enabled)
		KEY_G:
			EventBus.debug_scale_guides_toggled.emit(not _guides_enabled)
		KEY_P:
			_toggle_desktop_aspect()


func fire_preset(preset: BallLauncher.Preset) -> void:
	var spec: BallLauncher.LaunchSpec = BallLauncher.build_preset(
		preset,
		_ball.ball_config,
		_ball.court_config
	)
	_set_test_paddle_active(spec.requires_test_paddle)
	_post_stop_wait_sec = 0.0
	_ball.launch(spec.start_position, spec.initial_velocity, spec.initial_spin, spec.label)
	_camera_rig.set_tracked_position(spec.start_position)


func _manual_fire(preset: BallLauncher.Preset) -> void:
	_auto_preset_index = int(preset)
	fire_preset(preset)


func _on_shot_preset_requested(preset_id: int) -> void:
	_manual_fire(preset_id as BallLauncher.Preset)


func _configure_test_paddle() -> void:
	# Pala reglamentaria inclinada ligeramente hacia arriba (+10 grados) en la linea de cocina norte.
	var paddle_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(10.0), 0.0, 0.0))
	var paddle_xform: Transform3D = Transform3D(paddle_basis, TEST_PADDLE_ORIGIN)
	_test_paddle_node.global_transform = paddle_xform
	_test_paddle_node.visible = false

	_test_paddle_surface.owner_id = 99
	_test_paddle_surface.half_width = 0.10
	_test_paddle_surface.half_height = 0.135
	_test_paddle_surface.half_thickness = 0.008
	_test_paddle_surface.restitution = 0.76
	_test_paddle_surface.set_static_transform(paddle_xform)
	_test_paddle_surface.enabled = false
	_ball.register_paddle(_test_paddle_surface)


func _set_test_paddle_active(enabled: bool) -> void:
	_test_paddle_surface.enabled = enabled
	_test_paddle_node.visible = enabled
	EventBus.debug_test_paddle_toggled.emit(enabled)


func _on_guides_toggled(enabled: bool) -> void:
	_guides_enabled = enabled


func _on_trajectory_toggled(enabled: bool) -> void:
	_trajectory_enabled = enabled


func _on_slow_motion_toggled(enabled: bool) -> void:
	_slow_mo_enabled = enabled
	Engine.time_scale = 0.25 if enabled else 1.0


func _on_auto_launcher_toggled(enabled: bool) -> void:
	_auto_launcher_enabled = enabled


func _toggle_desktop_aspect() -> void:
	if OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web"):
		return
	var window: Window = get_window()
	if window == null:
		return
	if window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		window.mode = Window.MODE_WINDOWED

	_desktop_portrait_preview = not _desktop_portrait_preview
	var target_size: Vector2i = DESKTOP_PORTRAIT_SIZE if _desktop_portrait_preview else DESKTOP_LANDSCAPE_SIZE
	window.size = target_size
	window.move_to_center()
