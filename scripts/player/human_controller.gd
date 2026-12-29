class_name HumanController
extends Node
## Controlador de entrada humana desacoplado de la simulacion del Player.
## Soporta teclado + raton, mando (sticks + botones) y gestos tactiles (joystick virtual + swipe).

const DEFAULT_INPUT_ACTIONS: Dictionary = {
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"sprint": [KEY_SHIFT],
	"jump": [KEY_SPACE],
	"shot_drive": [KEY_J],
	"shot_soft": [KEY_K],
	"shot_lob": [KEY_L],
	"shot_smash": [KEY_I],
	"shot_slice": [KEY_U],
}

@export var stick_deadzone: float = 0.18
@export var right_stick_aim_speed: float = 9.5
@export var enable_mouse_aim: bool = true
@export var enable_mouse_click_shots: bool = true

var _player: Player
var _camera_rig: CameraRig

var _using_mouse_aim: bool = false
var _cursor_aim_target: Vector3 = Vector3(0.0, 0.0, -4.2)
var _jump_queued: bool = false

# Estado tactil (joystick virtual izquierdo + deslizar derecho para apuntar y golpear).
var _move_touch_index: int = -1
var _move_touch_origin: Vector2 = Vector2.ZERO
var _touch_move_vec: Vector2 = Vector2.ZERO

var _swipe_touch_index: int = -1
var _swipe_origin: Vector2 = Vector2.ZERO


func _ready() -> void:
	_register_default_input_map()


func bind(player: Player, camera_rig: CameraRig) -> void:
	_player = player
	_camera_rig = camera_rig
	if _player != null:
		_cursor_aim_target = Vector3(0.0, 0.0, -_player.side_sign * 4.2)
		_player.set_aim_target(_cursor_aim_target)


func trigger_hud_shot(intent: ShotSystem.ShotIntent) -> void:
	if _player != null:
		_player.queue_shot_intent(intent, 0.80)


func _physics_process(delta: float) -> void:
	if _player == null:
		return

	var raw_2d: Vector2 = _read_movement_2d()
	var world_move: Vector2 = _map_input_to_camera_xz(raw_2d)
	var sprinting: bool = _read_sprint_held()

	_player.apply_movement_command(world_move, sprinting, _jump_queued)
	_jump_queued = false

	_update_aim_target(delta, world_move)
	_player.set_aim_target(_cursor_aim_target)


func _unhandled_input(event: InputEvent) -> void:
	if _player == null:
		return

	# 1. Teclado (acciones registradas en InputMap).
	if event.is_action_pressed("jump", false):
		_jump_queued = true
		return
	if event.is_action_pressed("shot_drive", false):
		_player.queue_shot_intent(ShotSystem.ShotIntent.DRIVE, 0.82)
		return
	if event.is_action_pressed("shot_soft", false):
		_player.queue_shot_intent(ShotSystem.ShotIntent.SOFT, 0.65)
		return
	if event.is_action_pressed("shot_lob", false):
		_player.queue_shot_intent(ShotSystem.ShotIntent.LOB, 0.85)
		return
	if event.is_action_pressed("shot_smash", false):
		_player.queue_shot_intent(ShotSystem.ShotIntent.SMASH, 0.96)
		return
	if event.is_action_pressed("shot_slice", false):
		_player.queue_shot_intent(ShotSystem.ShotIntent.SLICE, 0.76)
		return

	# 2. Mando (A=Drive, X=Dink/Drop, Y=Globo, B=Cortado, LB=Salto).
	if event is InputEventJoypadButton:
		var joy_btn: InputEventJoypadButton = event as InputEventJoypadButton
		if joy_btn.pressed:
			match joy_btn.button_index:
				JOY_BUTTON_A:
					_player.queue_shot_intent(ShotSystem.ShotIntent.DRIVE, 0.82)
				JOY_BUTTON_X:
					_player.queue_shot_intent(ShotSystem.ShotIntent.SOFT, 0.65)
				JOY_BUTTON_Y:
					_player.queue_shot_intent(ShotSystem.ShotIntent.LOB, 0.85)
				JOY_BUTTON_B:
					_player.queue_shot_intent(ShotSystem.ShotIntent.SLICE, 0.76)
				JOY_BUTTON_LEFT_SHOULDER:
					_jump_queued = true
		return

	# 3. Raton: movimiento para apuntar y clics en pista para golpear (sin bloquear UI).
	if event is InputEventMouseMotion and enable_mouse_aim:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		if motion.relative.length_squared() > 1.5:
			_project_screen_point_to_aim(motion.position)
		return

	if event is InputEventMouseButton and enable_mouse_click_shots:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			_project_screen_point_to_aim(mb.position)
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_player.queue_shot_intent(ShotSystem.ShotIntent.DRIVE, 0.82)
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_player.queue_shot_intent(ShotSystem.ShotIntent.SLICE, 0.76)
		return

	# 4. Tactil: mitad izquierda = joystick virtual; mitad derecha = deslizar para apuntar y golpear.
	if event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch)
		return

	if event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag)
		return


func _read_movement_2d() -> Vector2:
	# Prioriza joystick tactil si esta activo.
	if _move_touch_index != -1:
		return _touch_move_vec

	var kb_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if kb_vec.length_squared() > 0.01:
		return kb_vec

	# Lectura del stick izquierdo del primer mando conectado.
	var pads: Array[int] = Input.get_connected_joypads()
	if not pads.is_empty():
		var dev: int = pads[0]
		var jx: float = Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
		var jy: float = Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
		var j_vec: Vector2 = Vector2(jx, jy)
		if j_vec.length() > stick_deadzone:
			return j_vec.limit_length(1.0)

	return Vector2.ZERO


func _read_sprint_held() -> bool:
	if Input.is_action_pressed("sprint"):
		return true
	var pads: Array[int] = Input.get_connected_joypads()
	if not pads.is_empty():
		var dev: int = pads[0]
		if Input.is_joy_button_pressed(dev, JOY_BUTTON_RIGHT_SHOULDER):
			return true
		if Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT) > 0.35:
			return true
		if Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT) > 0.35:
			return true
	return false


func _map_input_to_camera_xz(input_2d: Vector2) -> Vector2:
	if input_2d.length_squared() < 0.0001:
		return Vector2.ZERO
	if _camera_rig == null or _camera_rig.get_camera() == null:
		return input_2d

	var cam: Camera3D = _camera_rig.get_camera()
	var right_3d: Vector3 = cam.global_basis.x
	var right_xz: Vector2 = Vector2(right_3d.x, right_3d.z)
	if right_xz.length_squared() < 0.001:
		right_xz = Vector2(1.0, 0.0)
	else:
		right_xz = right_xz.normalized()

	var fwd_3d: Vector3 = -cam.global_basis.z
	var fwd_xz: Vector2 = Vector2(fwd_3d.x, fwd_3d.z)
	if fwd_xz.length_squared() < 0.01:
		# En vista cenital pura (-Y), el eje arriba de pantalla es global_basis.y.
		var up_3d: Vector3 = cam.global_basis.y
		fwd_xz = Vector2(up_3d.x, up_3d.z)
	if fwd_xz.length_squared() < 0.001:
		fwd_xz = Vector2(0.0, -1.0)
	else:
		fwd_xz = fwd_xz.normalized()

	# input_2d.y es negativo al pulsar W / Arriba.
	var mapped: Vector2 = right_xz * input_2d.x + fwd_xz * (-input_2d.y)
	return mapped.limit_length(1.0)


func _update_aim_target(delta: float, world_move: Vector2) -> void:
	var cfg: CourtConfig = _player.court_config
	var hw: float = cfg.get_half_width()
	var hl: float = cfg.get_half_length()
	var opp_sign: float = -_player.side_sign

	# Stick derecho del mando mueve la reticula directamente.
	var pads: Array[int] = Input.get_connected_joypads()
	if not pads.is_empty():
		var dev: int = pads[0]
		var rx: float = Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X)
		var ry: float = Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y)
		var r_vec: Vector2 = Vector2(rx, ry)
		if r_vec.length() > stick_deadzone:
			_using_mouse_aim = false
			var world_aim_delta: Vector2 = _map_input_to_camera_xz(r_vec) * (right_stick_aim_speed * delta)
			_cursor_aim_target.x = clampf(_cursor_aim_target.x + world_aim_delta.x, -hw + 0.15, hw - 0.15)
			_cursor_aim_target.z += world_aim_delta.y
			var clamped_depth: float = clampf(absf(_cursor_aim_target.z), 0.75, hl - 0.25)
			_cursor_aim_target.z = opp_sign * clamped_depth
			return

	# Si no se usa raton, permite guiar suavemente la direccion con WASD al golpear.
	if not _using_mouse_aim and world_move.length_squared() > 0.04:
		var desired_x: float = clampf(world_move.x * (hw * 0.80), -hw + 0.22, hw - 0.22)
		var base_depth: float = 4.35 + clampf(-world_move.y * opp_sign, -1.6, 1.6)
		_cursor_aim_target.x = lerpf(_cursor_aim_target.x, desired_x, clampf(6.5 * delta, 0.0, 1.0))
		_cursor_aim_target.z = lerpf(_cursor_aim_target.z, opp_sign * base_depth, clampf(5.0 * delta, 0.0, 1.0))


func _project_screen_point_to_aim(screen_pos: Vector2) -> void:
	if _camera_rig == null or _camera_rig.get_camera() == null or _player == null:
		return
	var cam: Camera3D = _camera_rig.get_camera()
	var ray_origin: Vector3 = cam.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = cam.project_ray_normal(screen_pos)
	if absf(ray_dir.y) < 0.0001:
		return
	var t: float = -ray_origin.y / ray_dir.y
	if t <= 0.0:
		return
	var hit: Vector3 = ray_origin + ray_dir * t
	var opp_sign: float = -_player.side_sign
	# Solo fija apuntado por raton si el cursor cae en la mitad rival o cerca de la red.
	if hit.z * opp_sign >= -0.8:
		var cfg: CourtConfig = _player.court_config
		var hw: float = cfg.get_half_width()
		var hl: float = cfg.get_half_length()
		_using_mouse_aim = true
		_cursor_aim_target = Vector3(
			clampf(hit.x, -hw - 0.20, hw + 0.20),
			0.0,
			opp_sign * clampf(maxf(hit.z * opp_sign, 0.65), 0.65, hl + 0.15)
		)


func _handle_screen_touch(touch: InputEventScreenTouch) -> void:
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var vp_size: Vector2 = viewport.get_visible_rect().size
	var is_left_half: bool = touch.position.x < (vp_size.x * 0.5)

	if touch.pressed:
		if is_left_half and _move_touch_index == -1:
			_move_touch_index = touch.index
			_move_touch_origin = touch.position
			_touch_move_vec = Vector2.ZERO
		elif not is_left_half and _swipe_touch_index == -1:
			_swipe_touch_index = touch.index
			_swipe_origin = touch.position
	else:
		if touch.index == _move_touch_index:
			_move_touch_index = -1
			_touch_move_vec = Vector2.ZERO
		elif touch.index == _swipe_touch_index:
			_finish_right_swipe(touch.position, vp_size)
			_swipe_touch_index = -1


func _handle_screen_drag(drag: InputEventScreenDrag) -> void:
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var vp_size: Vector2 = viewport.get_visible_rect().size
	var joy_radius: float = maxf(minf(vp_size.x, vp_size.y) * 0.11, 44.0)

	if drag.index == _move_touch_index:
		var delta_pos: Vector2 = drag.position - _move_touch_origin
		_touch_move_vec = (delta_pos / joy_radius).limit_length(1.0)
	elif drag.index == _swipe_touch_index:
		_preview_right_swipe(drag.position, vp_size)


func _preview_right_swipe(current_pos: Vector2, vp_size: Vector2) -> void:
	var swipe_vec: Vector2 = current_pos - _swipe_origin
	var max_swipe: float = maxf(vp_size.y * 0.28, 90.0)
	if swipe_vec.length() < 12.0 or _player == null:
		return
	var cfg: CourtConfig = _player.court_config
	var opp_sign: float = -_player.side_sign
	var norm_x: float = clampf(swipe_vec.x / (max_swipe * 0.75), -1.0, 1.0)
	var length_ratio: float = clampf(swipe_vec.length() / max_swipe, 0.15, 1.0)
	_using_mouse_aim = true
	_cursor_aim_target = Vector3(
		norm_x * (cfg.get_half_width() - 0.25),
		0.0,
		opp_sign * lerpf(1.1, cfg.get_half_length() - 0.35, length_ratio)
	)


func _finish_right_swipe(end_pos: Vector2, vp_size: Vector2) -> void:
	_preview_right_swipe(end_pos, vp_size)
	if _player == null:
		return
	var swipe_len: float = (end_pos - _swipe_origin).length()
	var max_swipe: float = maxf(vp_size.y * 0.28, 90.0)
	var power_r: float = clampf(swipe_len / max_swipe, 0.35, 1.0)
	# Un toque corto ejecuta golpe suave (Dink/Drop), un deslizamiento ejecuta Drive/Volea/Smash.
	if swipe_len < 22.0:
		_player.queue_shot_intent(ShotSystem.ShotIntent.SOFT, 0.65)
	else:
		_player.queue_shot_intent(ShotSystem.ShotIntent.DRIVE, power_r)


func _register_default_input_map() -> void:
	for action_name: String in DEFAULT_INPUT_ACTIONS.keys():
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)
		var existing_events: Array[InputEvent] = InputMap.action_get_events(action_name)
		if existing_events.is_empty():
			var key_list: Array = DEFAULT_INPUT_ACTIONS[action_name]
			for key_code_variant: Variant in key_list:
				var ev: InputEventKey = InputEventKey.new()
				ev.keycode = int(key_code_variant) as Key
				InputMap.action_add_event(action_name, ev)
