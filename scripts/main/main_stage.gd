class_name MainStage
extends Node3D
## Escena principal de Fase 3: une pista reglamentaria, CameraRig, pelota determinista a 120 Hz,
## Player (CharacterBody3D), HumanController y BallMachine para mantener peloteos continuos.

const DESKTOP_LANDSCAPE_SIZE: Vector2i = Vector2i(1280, 720)
const DESKTOP_PORTRAIT_SIZE: Vector2i = Vector2i(450, 800)

@onready var _camera_rig: CameraRig = $CameraRig
@onready var _ball: Ball = $Ball
@onready var _visual_aids: BallVisualAids = $BallVisualAids
@onready var _player: Player = $Player
@onready var _human_controller: HumanController = $HumanController
@onready var _ball_machine: BallMachine = $BallMachine
@onready var _overlay: CameraScaleOverlay = $CameraScaleOverlay

var _guides_enabled: bool = false
var _trajectory_enabled: bool = true
var _slow_mo_enabled: bool = false
var _auto_move_enabled: bool = false
var _magnet_enabled: bool = true
var _left_handed: bool = false
var _desktop_portrait_preview: bool = false


func _ready() -> void:
	_player.reset_to_home_position()
	_player.bind_ball(_ball)
	_human_controller.bind(_player, _camera_rig)
	_ball_machine.bind_ball(_ball)
	_visual_aids.bind_ball(_ball)

	_overlay.bind_phase3_nodes(_camera_rig, _ball, _player, _ball_machine)
	_overlay.hud_shot_requested.connect(_on_hud_shot_requested)
	_overlay.feed_ball_requested.connect(func() -> void: _ball_machine.force_immediate_feed())
	_overlay.cycle_drill_requested.connect(func() -> void: _ball_machine.cycle_drill_mode())

	EventBus.debug_scale_guides_toggled.connect(func(v: bool) -> void: _guides_enabled = v)
	EventBus.debug_trajectory_toggled.connect(func(v: bool) -> void: _trajectory_enabled = v)
	EventBus.debug_slow_motion_toggled.connect(_on_slow_motion_toggled)
	EventBus.assist_auto_move_toggled.connect(func(v: bool) -> void: _auto_move_enabled = v)
	EventBus.assist_magnet_toggled.connect(func(v: bool) -> void: _magnet_enabled = v)
	EventBus.left_handed_toggled.connect(func(v: bool) -> void: _left_handed = v)


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _process(_delta: float) -> void:
	# Sigue suavemente la posicion del jugador con una fraccion minima hacia la pelota,
	# evitando desplazamientos bruscos de camara en cada golpe.
	var focus_pt: Vector3 = _player.global_position
	if _ball.get_sim_state().is_active:
		focus_pt = _player.global_position.lerp(_ball.global_position, 0.20)
	_camera_rig.set_tracked_position(focus_pt)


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
		KEY_4:
			EventBus.assist_auto_move_toggled.emit(not _auto_move_enabled)
		KEY_5:
			EventBus.assist_magnet_toggled.emit(not _magnet_enabled)
		KEY_H:
			EventBus.left_handed_toggled.emit(not _left_handed)
		KEY_F:
			_ball_machine.force_immediate_feed()
		KEY_M:
			_ball_machine.cycle_drill_mode()
		KEY_R:
			EventBus.debug_trajectory_toggled.emit(not _trajectory_enabled)
		KEY_Z:
			EventBus.debug_slow_motion_toggled.emit(not _slow_mo_enabled)
		KEY_G:
			EventBus.debug_scale_guides_toggled.emit(not _guides_enabled)
		KEY_P:
			_toggle_desktop_aspect()


func _on_hud_shot_requested(intent_int: int) -> void:
	_human_controller.trigger_hud_shot(intent_int as ShotSystem.ShotIntent)


func _on_slow_motion_toggled(enabled: bool) -> void:
	_slow_mo_enabled = enabled
	Engine.time_scale = 0.25 if enabled else 1.0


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
