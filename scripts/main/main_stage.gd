class_name MainStage
extends Node3D
## Escena principal de Fase 1: une la pista a escala, la camara adaptable y los controles
## de verificacion (vistas, cotas, objetivo movil de prueba y cambio de aspecto en PC).

const DESKTOP_LANDSCAPE_SIZE: Vector2i = Vector2i(1280, 720)
const DESKTOP_PORTRAIT_SIZE: Vector2i = Vector2i(450, 800)

@onready var _camera_rig: CameraRig = $CameraRig
@onready var _overlay: CameraScaleOverlay = $CameraScaleOverlay
@onready var _test_target_root: Node3D = $TestTargetMarker
@onready var _test_ball_mesh: MeshInstance3D = $TestTargetMarker/BallPreviewMesh

var _guides_enabled: bool = false
var _test_target_enabled: bool = false
var _test_phase: float = 0.0
var _desktop_portrait_preview: bool = false


func _ready() -> void:
	_overlay.bind_camera_rig(_camera_rig)
	_overlay.desktop_aspect_toggle_requested.connect(_toggle_desktop_aspect)

	EventBus.debug_scale_guides_toggled.connect(_on_guides_toggled)
	EventBus.debug_test_target_toggled.connect(_on_test_target_toggled)

	_test_target_root.visible = false


func _process(delta: float) -> void:
	if not _test_target_enabled:
		return
	_test_phase += delta * 0.9
	var cfg: CourtConfig = GameState.court_config
	var x: float = sin(_test_phase * 1.15) * (cfg.get_half_width() * 0.92)
	var z: float = cos(_test_phase * 0.72) * (cfg.get_half_length() * 0.92)
	var y: float = 0.037 + absf(sin(_test_phase * 2.4)) * 1.65

	_test_target_root.position = Vector3(x, 0.0, z)
	_test_ball_mesh.position = Vector3(0.0, y, 0.0)
	_camera_rig.set_tracked_position(Vector3(x, y, z))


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
		KEY_G:
			EventBus.debug_scale_guides_toggled.emit(not _guides_enabled)
		KEY_T:
			EventBus.debug_test_target_toggled.emit(not _test_target_enabled)
		KEY_P:
			_toggle_desktop_aspect()


func _on_guides_toggled(enabled: bool) -> void:
	_guides_enabled = enabled


func _on_test_target_toggled(enabled: bool) -> void:
	_test_target_enabled = enabled
	_test_target_root.visible = enabled
	if not enabled:
		_camera_rig.clear_tracked_position()


func _toggle_desktop_aspect() -> void:
	if OS.has_feature("android") or OS.has_feature("ios"):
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
