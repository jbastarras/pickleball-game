class_name CameraScaleOverlay
extends CanvasLayer
## Panel de verificacion de Fase 1: cambio de camara, cotas de pista, simulacion de
## objetivo seguido y comprobacion en vivo de encuadre PC/movil (horizontal y vertical).

signal desktop_aspect_toggle_requested

@onready var _btn_rear: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsFlow/BtnRear
@onready var _btn_side: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsFlow/BtnSide
@onready var _btn_top: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsFlow/BtnTop
@onready var _btn_guides: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsFlow/BtnGuides
@onready var _btn_target: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsFlow/BtnTarget
@onready var _btn_aspect: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsFlow/BtnDesktopAspect
@onready var _telemetry_label: Label = $SafeMargin/RootVBox/TelemetryPanel/TelemetryLabel

const TELEMETRY_INTERVAL_SEC: float = 0.1

var _camera_rig: CameraRig
var _guides_enabled: bool = false
var _target_enabled: bool = false
var _telemetry_accum: float = 0.0


func _ready() -> void:
	_btn_rear.pressed.connect(_on_rear_pressed)
	_btn_side.pressed.connect(_on_side_pressed)
	_btn_top.pressed.connect(_on_top_pressed)
	_btn_guides.pressed.connect(_on_guides_pressed)
	_btn_target.pressed.connect(_on_target_pressed)
	_btn_aspect.pressed.connect(_on_aspect_pressed)

	var is_mobile_or_web: bool = OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web")
	_btn_aspect.visible = not is_mobile_or_web

	EventBus.camera_view_changed.connect(_on_camera_view_changed)
	EventBus.viewport_layout_changed.connect(_on_viewport_layout_changed)
	EventBus.debug_scale_guides_toggled.connect(_on_guides_state_changed)
	EventBus.debug_test_target_toggled.connect(_on_target_state_changed)

	_refresh_button_states()
	_update_telemetry()


func bind_camera_rig(rig: CameraRig) -> void:
	_camera_rig = rig
	_update_telemetry()


func _process(delta: float) -> void:
	_telemetry_accum += delta
	if _telemetry_accum >= TELEMETRY_INTERVAL_SEC:
		_telemetry_accum = 0.0
		_update_telemetry()


func _update_telemetry() -> void:
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var rect_size: Vector2 = viewport.get_visible_rect().size
	var aspect: float = rect_size.x / maxf(rect_size.y, 1.0)
	var orientation_str: String = "Vertical" if rect_size.y > rect_size.x else "Horizontal"
	var view_str: String = GameState.get_camera_view_label(GameState.current_camera_view)
	var cfg: CourtConfig = GameState.court_config
	if cfg == null:
		return

	var cam_dist: float = 0.0
	var cam_fov: float = 0.0
	var kitchen_ok: String = "N/A"
	if _camera_rig != null and _camera_rig.get_camera() != null:
		cam_dist = _camera_rig.get_current_distance()
		cam_fov = _camera_rig.get_camera().fov
		kitchen_ok = "SI" if _camera_rig.is_kitchen_fully_visible() else "NO"

	_telemetry_label.text = (
		"Fase 1 · Pickle Pro Tour | Camara: %s (d=%.1f m, FOV=%.0f°) | Viewport: %dx%d (%s, %.2f)\n"
		+ "Pista: %.2f x %.2f m | Cocina: %.2f m | Red: %.3f m / %.3f m | Cocina visible: %s"
	) % [
		view_str,
		cam_dist,
		cam_fov,
		int(rect_size.x),
		int(rect_size.y),
		orientation_str,
		aspect,
		cfg.court_width,
		cfg.court_length,
		cfg.kitchen_depth,
		cfg.net_height_posts,
		cfg.net_height_center,
		kitchen_ok,
	]


func _refresh_button_states() -> void:
	var current: GameState.CameraView = GameState.current_camera_view
	_btn_rear.disabled = (current == GameState.CameraView.REAR)
	_btn_side.disabled = (current == GameState.CameraView.SIDE)
	_btn_top.disabled = (current == GameState.CameraView.TOP_DOWN)
	_btn_guides.text = "Cotas: ON (G)" if _guides_enabled else "Cotas: OFF (G)"
	_btn_target.text = "Objetivo: ON (T)" if _target_enabled else "Objetivo: OFF (T)"


func _on_rear_pressed() -> void:
	GameState.set_camera_view(GameState.CameraView.REAR)


func _on_side_pressed() -> void:
	GameState.set_camera_view(GameState.CameraView.SIDE)


func _on_top_pressed() -> void:
	GameState.set_camera_view(GameState.CameraView.TOP_DOWN)


func _on_guides_pressed() -> void:
	EventBus.debug_scale_guides_toggled.emit(not _guides_enabled)


func _on_target_pressed() -> void:
	EventBus.debug_test_target_toggled.emit(not _target_enabled)


func _on_aspect_pressed() -> void:
	desktop_aspect_toggle_requested.emit()


func _on_camera_view_changed(_view_mode: int) -> void:
	_refresh_button_states()
	_update_telemetry()


func _on_viewport_layout_changed(_viewport_size: Vector2, _is_portrait: bool) -> void:
	_update_telemetry()


func _on_guides_state_changed(enabled: bool) -> void:
	_guides_enabled = enabled
	_refresh_button_states()


func _on_target_state_changed(enabled: bool) -> void:
	_target_enabled = enabled
	_refresh_button_states()
