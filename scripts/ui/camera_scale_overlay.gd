class_name CameraScaleOverlay
extends CanvasLayer
## Panel interactivo de verificacion de Fase 1 + Fase 2:
## Lanzador de 8 tiros de prueba, vistas de camara, trayectoria prevista, camara lenta
## y telemetria en vivo del error entre predict_trajectory() y la simulacion real a 120 Hz.

signal shot_preset_requested(preset_id: int)
signal desktop_aspect_toggle_requested

const TELEMETRY_INTERVAL_SEC: float = 0.08

@onready var _telemetry_label: Label = $SafeMargin/RootVBox/TelemetryPanel/TelemetryLabel

@onready var _btn_drive: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnDrive
@onready var _btn_slice: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnSlice
@onready var _btn_dink: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnDink
@onready var _btn_lob: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnLob
@onready var _btn_net_tape: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnNetTape
@onready var _btn_net_fault: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnNetFault
@onready var _btn_sidespin: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnSidespin
@onready var _btn_paddle_ccd: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ShotsFlow/BtnPaddleCCD

@onready var _btn_rear: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnRear
@onready var _btn_side: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnSide
@onready var _btn_top: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnTop
@onready var _btn_trajectory: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnTrajectory
@onready var _btn_slow_mo: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnSlowMo
@onready var _btn_auto: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnAuto
@onready var _btn_guides: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnGuides
@onready var _btn_aspect: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ControlsFlow/BtnDesktopAspect

var _camera_rig: CameraRig
var _ball: Ball
var _guides_enabled: bool = false
var _trajectory_enabled: bool = true
var _slow_mo_enabled: bool = false
var _auto_enabled: bool = true
var _telemetry_accum: float = 0.0


func _ready() -> void:
	_btn_drive.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.DRIVE_TOPSPIN)))
	_btn_slice.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.SLICE_BACKSPIN)))
	_btn_dink.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.DINK_KITCHEN)))
	_btn_lob.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.HIGH_LOB)))
	_btn_net_tape.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.NET_TAPE_LET)))
	_btn_net_fault.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.NET_MESH_HIT)))
	_btn_sidespin.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.MAGNUS_SIDESPIN)))
	_btn_paddle_ccd.pressed.connect(func() -> void: shot_preset_requested.emit(int(BallLauncher.Preset.PADDLE_CCD_SMASH)))

	_btn_rear.pressed.connect(func() -> void: GameState.set_camera_view(GameState.CameraView.REAR))
	_btn_side.pressed.connect(func() -> void: GameState.set_camera_view(GameState.CameraView.SIDE))
	_btn_top.pressed.connect(func() -> void: GameState.set_camera_view(GameState.CameraView.TOP_DOWN))
	_btn_trajectory.pressed.connect(func() -> void: EventBus.debug_trajectory_toggled.emit(not _trajectory_enabled))
	_btn_slow_mo.pressed.connect(func() -> void: EventBus.debug_slow_motion_toggled.emit(not _slow_mo_enabled))
	_btn_auto.pressed.connect(func() -> void: EventBus.debug_auto_launcher_toggled.emit(not _auto_enabled))
	_btn_guides.pressed.connect(func() -> void: EventBus.debug_scale_guides_toggled.emit(not _guides_enabled))
	_btn_aspect.pressed.connect(func() -> void: desktop_aspect_toggle_requested.emit())

	var is_mobile_or_web: bool = OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web")
	_btn_aspect.visible = not is_mobile_or_web

	EventBus.camera_view_changed.connect(_on_camera_view_changed)
	EventBus.viewport_layout_changed.connect(_on_viewport_layout_changed)
	EventBus.debug_scale_guides_toggled.connect(_on_guides_state_changed)
	EventBus.debug_trajectory_toggled.connect(_on_trajectory_state_changed)
	EventBus.debug_slow_motion_toggled.connect(_on_slow_mo_state_changed)
	EventBus.debug_auto_launcher_toggled.connect(_on_auto_state_changed)
	EventBus.ball_launched.connect(_on_ball_event_refresh)
	EventBus.ball_bounced.connect(_on_ball_bounce_refresh)

	_refresh_button_states()
	_update_telemetry()


func bind_stage_nodes(rig: CameraRig, ball: Ball) -> void:
	_camera_rig = rig
	_ball = ball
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
	var cfg: CourtConfig = GameState.court_config
	if cfg == null:
		return

	var rect_size: Vector2 = viewport.get_visible_rect().size
	var orientation_str: String = "Vert" if rect_size.y > rect_size.x else "Horiz"
	var view_str: String = GameState.get_camera_view_label(GameState.current_camera_view)
	var kitchen_ok: String = "SI" if (_camera_rig != null and _camera_rig.is_kitchen_fully_visible()) else "N/A"

	if _ball == null:
		_telemetry_label.text = "Fase 2 · Pickle Pro Tour | Camara: %s | Viewport: %dx%d (%s)" % [
			view_str,
			int(rect_size.x),
			int(rect_size.y),
			orientation_str,
		]
		return

	var shot_name: String = _ball.get_last_shot_label()
	var spd: float = _ball.get_speed_mps()
	var rpm: float = _ball.get_spin_rpm()
	var max_err: float = _ball.get_max_prediction_error_m()
	var bounce_err: float = _ball.get_first_bounce_prediction_error_m()
	var bounces: int = _ball.get_sim_state().bounce_count
	var zone_str: String = _format_zone(_ball.get_last_bounce_zone())
	var net_str: String = _format_net_event(_ball.get_last_net_event())

	_telemetry_label.text = (
		"Fase 2 · Tiro: %s | Vel: %.1f m/s | Giro: %.0f rpm | Red: %s | Botes: %d (%s)\n"
		+ "Error Prediccion vs Real: max=%.5f m (1er bote=%.5f m) | Cam: %s (Cocina: %s, %dx%d %s)"
	) % [
		shot_name,
		spd,
		rpm,
		net_str,
		bounces,
		zone_str,
		max_err,
		bounce_err,
		view_str,
		kitchen_ok,
		int(rect_size.x),
		int(rect_size.y),
		orientation_str,
	]


func _format_zone(zone: StringName) -> String:
	match zone:
		&"":
			return "en vuelo"
		&"in_court":
			return "buena"
		&"boundary_line":
			return "linea buena"
		&"center_line":
			return "linea central"
		&"kitchen":
			return "cocina"
		&"kitchen_line":
			return "linea cocina"
		&"out":
			return "FUERA"
		_:
			return String(zone)


func _format_net_event(net_ev: int) -> String:
	match net_ev:
		BallPhysics.NetEvent.TAPE_PASS:
			return "Cinta amortiguada"
		BallPhysics.NetEvent.REBOUND_TAPE:
			return "Rebote cinta"
		BallPhysics.NetEvent.REBOUND_MESH:
			return "Malla red"
		BallPhysics.NetEvent.REBOUND_POST:
			return "Poste"
		_:
			return "Limpia"


func _refresh_button_states() -> void:
	var current: GameState.CameraView = GameState.current_camera_view
	_btn_rear.disabled = (current == GameState.CameraView.REAR)
	_btn_side.disabled = (current == GameState.CameraView.SIDE)
	_btn_top.disabled = (current == GameState.CameraView.TOP_DOWN)
	_btn_trajectory.text = "Prediccion: ON (R)" if _trajectory_enabled else "Prediccion: OFF (R)"
	_btn_slow_mo.text = "Lenta 0.25x: ON (Z)" if _slow_mo_enabled else "Lenta 0.25x: OFF (Z)"
	_btn_auto.text = "Auto: ON (A)" if _auto_enabled else "Auto: OFF (A)"
	_btn_guides.text = "Cotas: ON (G)" if _guides_enabled else "Cotas: OFF (G)"


func _on_camera_view_changed(_view_mode: int) -> void:
	_refresh_button_states()
	_update_telemetry()


func _on_viewport_layout_changed(_viewport_size: Vector2, _is_portrait: bool) -> void:
	_update_telemetry()


func _on_guides_state_changed(enabled: bool) -> void:
	_guides_enabled = enabled
	_refresh_button_states()


func _on_trajectory_state_changed(enabled: bool) -> void:
	_trajectory_enabled = enabled
	_refresh_button_states()


func _on_slow_mo_state_changed(enabled: bool) -> void:
	_slow_mo_enabled = enabled
	_refresh_button_states()


func _on_auto_state_changed(enabled: bool) -> void:
	_auto_enabled = enabled
	_refresh_button_states()


func _on_ball_event_refresh(_p: Vector3, _v: Vector3, _s: Vector3, _l: String) -> void:
	_update_telemetry()


func _on_ball_bounce_refresh(_p: Vector3, _c: int, _z: StringName, _vy: float) -> void:
	_update_telemetry()
