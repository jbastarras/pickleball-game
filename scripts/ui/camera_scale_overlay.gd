class_name CameraScaleOverlay
extends CanvasLayer
## HUD interactivo de Fase 3: marcador de racha de peloteo contra lanzapelotas,
## estado y resistencia del jugador, calidad del ultimo golpe, selector de ejercicio,
## botones tactiles de golpeo, vistas de camara y asistencias configurables.

signal hud_shot_requested(intent: int)
signal feed_ball_requested
signal cycle_drill_requested

const TELEMETRY_INTERVAL_SEC: float = 0.08

@onready var _telemetry_label: Label = $SafeMargin/RootVBox/TelemetryPanel/TelemetryLabel

@onready var _btn_drive: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnShotDrive
@onready var _btn_soft: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnShotSoft
@onready var _btn_lob: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnShotLob
@onready var _btn_slice: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnShotSlice
@onready var _btn_smash: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnShotSmash
@onready var _btn_feed: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnFeedNow
@onready var _btn_drill: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/ActionsFlow/BtnDrillMode

@onready var _btn_rear: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnRear
@onready var _btn_side: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnSide
@onready var _btn_top: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnTop
@onready var _btn_auto_move: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnAutoMove
@onready var _btn_magnet: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnMagnet
@onready var _btn_left_hand: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnLeftHand
@onready var _btn_trajectory: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnTrajectory
@onready var _btn_slow_mo: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnSlowMo
@onready var _btn_guides: Button = $SafeMargin/RootVBox/ControlsPanel/ControlsVBox/OptionsFlow/BtnGuides

var _camera_rig: CameraRig
var _ball: Ball
var _player: Player
var _machine: BallMachine

var _auto_move_enabled: bool = false
var _magnet_enabled: bool = true
var _left_handed: bool = false
var _trajectory_enabled: bool = true
var _slow_mo_enabled: bool = false
var _guides_enabled: bool = false

var _rally_streak: int = 0
var _best_streak: int = 0
var _rally_status: String = "Preparado"
var _last_shot_summary: String = "—"
var _telemetry_accum: float = 0.0


func _ready() -> void:
	_btn_drive.pressed.connect(func() -> void: hud_shot_requested.emit(int(ShotSystem.ShotIntent.DRIVE)))
	_btn_soft.pressed.connect(func() -> void: hud_shot_requested.emit(int(ShotSystem.ShotIntent.SOFT)))
	_btn_lob.pressed.connect(func() -> void: hud_shot_requested.emit(int(ShotSystem.ShotIntent.LOB)))
	_btn_slice.pressed.connect(func() -> void: hud_shot_requested.emit(int(ShotSystem.ShotIntent.SLICE)))
	_btn_smash.pressed.connect(func() -> void: hud_shot_requested.emit(int(ShotSystem.ShotIntent.SMASH)))
	_btn_feed.pressed.connect(func() -> void: feed_ball_requested.emit())
	_btn_drill.pressed.connect(func() -> void: cycle_drill_requested.emit())

	_btn_rear.pressed.connect(func() -> void: GameState.set_camera_view(GameState.CameraView.REAR))
	_btn_side.pressed.connect(func() -> void: GameState.set_camera_view(GameState.CameraView.SIDE))
	_btn_top.pressed.connect(func() -> void: GameState.set_camera_view(GameState.CameraView.TOP_DOWN))
	_btn_auto_move.pressed.connect(func() -> void: EventBus.assist_auto_move_toggled.emit(not _auto_move_enabled))
	_btn_magnet.pressed.connect(func() -> void: EventBus.assist_magnet_toggled.emit(not _magnet_enabled))
	_btn_left_hand.pressed.connect(func() -> void: EventBus.left_handed_toggled.emit(not _left_handed))
	_btn_trajectory.pressed.connect(func() -> void: EventBus.debug_trajectory_toggled.emit(not _trajectory_enabled))
	_btn_slow_mo.pressed.connect(func() -> void: EventBus.debug_slow_motion_toggled.emit(not _slow_mo_enabled))
	_btn_guides.pressed.connect(func() -> void: EventBus.debug_scale_guides_toggled.emit(not _guides_enabled))

	EventBus.camera_view_changed.connect(func(_v: int) -> void: _refresh_buttons(); _update_telemetry())
	EventBus.viewport_layout_changed.connect(func(_s: Vector2, _p: bool) -> void: _update_telemetry())
	EventBus.assist_auto_move_toggled.connect(func(v: bool) -> void: _auto_move_enabled = v; _refresh_buttons())
	EventBus.assist_magnet_toggled.connect(func(v: bool) -> void: _magnet_enabled = v; _refresh_buttons())
	EventBus.left_handed_toggled.connect(func(v: bool) -> void: _left_handed = v; _refresh_buttons())
	EventBus.debug_trajectory_toggled.connect(func(v: bool) -> void: _trajectory_enabled = v; _refresh_buttons())
	EventBus.debug_slow_motion_toggled.connect(func(v: bool) -> void: _slow_mo_enabled = v; _refresh_buttons())
	EventBus.debug_scale_guides_toggled.connect(func(v: bool) -> void: _guides_enabled = v; _refresh_buttons())
	EventBus.drill_mode_changed.connect(func(_m: int) -> void: _refresh_buttons(); _update_telemetry())
	EventBus.rally_updated.connect(_on_rally_updated)
	EventBus.player_shot_executed.connect(_on_player_shot_executed)

	_refresh_buttons()
	_update_telemetry()


func bind_phase3_nodes(rig: CameraRig, ball: Ball, player: Player, machine: BallMachine) -> void:
	_camera_rig = rig
	_ball = ball
	_player = player
	_machine = machine
	if _player != null:
		_auto_move_enabled = _player.assist_auto_move
		_magnet_enabled = _player.assist_position_magnet
		_left_handed = _player.left_handed
	_refresh_buttons()
	_update_telemetry()


func _process(delta: float) -> void:
	_telemetry_accum += delta
	if _telemetry_accum >= TELEMETRY_INTERVAL_SEC:
		_telemetry_accum = 0.0
		_update_telemetry()


func _update_telemetry() -> void:
	var p_state: String = _player.get_state_label() if _player != null else "—"
	var stamina: float = _player.get_stamina_pct() if _player != null else 100.0
	var in_nvz: String = "PISANDO COCINA" if (_player != null and _player.is_touching_kitchen()) else "Fuera cocina"
	var ball_spd: float = _ball.get_speed_mps() if _ball != null else 0.0
	var drill_name: String = (
		BallMachine.get_drill_mode_label(_machine.get_drill_mode())
		if _machine != null
		else "Peloteo Libre"
	)

	_telemetry_label.text = (
		"Fase 3 · Peloteo: %d (Mejor: %d) [%s] | Modo: %s | Ult. golpe: %s\n"
		+ "Estado: %s | Resistencia: %.0f%% | %s | Bola: %.1f m/s | Mover: WASD/Tactil · Apuntar: Raton · Golpes: J/Clic, K, L, U/Der, I"
	) % [
		_rally_streak,
		_best_streak,
		_rally_status,
		drill_name,
		_last_shot_summary,
		p_state,
		stamina,
		in_nvz,
		ball_spd,
	]


func _refresh_buttons() -> void:
	var current_cam: GameState.CameraView = GameState.current_camera_view
	_btn_rear.disabled = (current_cam == GameState.CameraView.REAR)
	_btn_side.disabled = (current_cam == GameState.CameraView.SIDE)
	_btn_top.disabled = (current_cam == GameState.CameraView.TOP_DOWN)

	var drill_label: String = (
		BallMachine.get_drill_mode_label(_machine.get_drill_mode())
		if _machine != null
		else "Peloteo Libre"
	)
	_btn_drill.text = "Modo: %s (M)" % drill_label
	_btn_auto_move.text = "Auto-Mov: ON (4)" if _auto_move_enabled else "Auto-Mov: OFF (4)"
	_btn_magnet.text = "Iman: ON (5)" if _magnet_enabled else "Iman: OFF (5)"
	_btn_left_hand.text = "Zurdo: ON (H)" if _left_handed else "Zurdo: OFF (H)"
	_btn_trajectory.text = "Trayect.: ON (R)" if _trajectory_enabled else "Trayect.: OFF (R)"
	_btn_slow_mo.text = "Lenta: ON (Z)" if _slow_mo_enabled else "Lenta: OFF (Z)"
	_btn_guides.text = "Cotas: ON (G)" if _guides_enabled else "Cotas: OFF (G)"


func _on_rally_updated(streak: int, best: int, status_msg: String) -> void:
	_rally_streak = streak
	_best_streak = best
	_rally_status = status_msg
	_update_telemetry()


func _on_player_shot_executed(_pid: int, shot_name: String, timing_label: String, quality_pct: int, _target: Vector3) -> void:
	_last_shot_summary = "%s · %s (%d%%)" % [shot_name, timing_label, quality_pct]
	_update_telemetry()
