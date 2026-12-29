class_name BallMachine
extends Node3D
## Lanzapelotas de entrenamiento y peloteo continuo para Fase 3.
## Alimenta pelotas al jugador y, cuando el jugador devuelve dentro del campo Norte,
## se desplaza suavemente para interceptar tras el bote y mantener vivo el peloteo.

enum DrillMode {
	RALLY_ALL_COURT = 0,
	KITCHEN_DINKS = 1,
	THIRD_SHOT_DROP = 2,
	LOB_AND_SMASH = 3,
}

const TURRET_GLIDE_SPEED: float = 11.5
const RETURN_DELAY_AFTER_BOUNCE_SEC: float = 0.14

@export var court_config: CourtConfig
@export var enabled: bool = true

@onready var _barrel_pivot: Node3D = $BarrelPivot

var _ball: Ball
var _machine_stats: PlayerStats = PlayerStats.new()
var _drill_mode: DrillMode = DrillMode.RALLY_ALL_COURT

var _current_streak: int = 0
var _best_streak: int = 0
var _feed_counter: int = 0

var _awaiting_self_launch: bool = false
var _last_hitter_is_player: bool = false
var _rally_ended_waiting_feed: bool = false
var _north_valid_bounces: int = 0
var _south_bounces: int = 0
var _post_north_bounce_timer: float = 0.0
var _feed_cooldown_timer: float = 0.75
var _target_turret_pos: Vector3 = Vector3(0.0, 0.0, -5.8)


func _ready() -> void:
	if court_config == null:
		if GameState != null and GameState.court_config != null:
			court_config = GameState.court_config
		else:
			var loaded_court: Resource = load("res://resources/court_config.tres")
			court_config = loaded_court as CourtConfig if loaded_court is CourtConfig else CourtConfig.new()

	_machine_stats.power = 74
	_machine_stats.control = 95
	_machine_stats.spin = 72

	_target_turret_pos = _get_home_position_for_drill(_drill_mode)
	global_position = _target_turret_pos

	if EventBus != null:
		EventBus.player_shot_executed.connect(_on_player_shot_executed)
		EventBus.ball_bounced.connect(_on_ball_bounced)
		EventBus.ball_net_contact.connect(_on_ball_net_contact)
		EventBus.ball_stopped.connect(_on_ball_stopped)
		EventBus.drill_mode_changed.connect(_on_drill_mode_changed)


func bind_ball(ball: Ball) -> void:
	_ball = ball


func set_drill_mode(mode: DrillMode) -> void:
	_drill_mode = mode
	_target_turret_pos = _get_home_position_for_drill(_drill_mode)
	_current_streak = 0
	_schedule_feed(0.55, "Modo: %s" % get_drill_mode_label(_drill_mode))


func cycle_drill_mode() -> void:
	var next_idx: int = (int(_drill_mode) + 1) % DrillMode.size()
	if EventBus != null:
		EventBus.drill_mode_changed.emit(next_idx)
	else:
		set_drill_mode(next_idx as DrillMode)


func get_drill_mode() -> DrillMode:
	return _drill_mode


static func get_drill_mode_label(mode: DrillMode) -> String:
	match mode:
		DrillMode.RALLY_ALL_COURT:
			return "Peloteo Libre"
		DrillMode.KITCHEN_DINKS:
			return "Duelo Cocina"
		DrillMode.THIRD_SHOT_DROP:
			return "3er Golpe Drop"
		DrillMode.LOB_AND_SMASH:
			return "Globos / Smash"
		_:
			return "Peloteo Libre"


func get_current_streak() -> int:
	return _current_streak


func get_best_streak() -> int:
	return _best_streak


func force_immediate_feed() -> void:
	_current_streak = 0
	_feed_new_ball("Nuevo envio")


func _physics_process(delta: float) -> void:
	if not enabled or _ball == null:
		return

	# Desplazamiento suave del carro lanzapelotas hacia el punto de intercepcion o base.
	global_position = global_position.move_toward(_target_turret_pos, TURRET_GLIDE_SPEED * delta)

	if _rally_ended_waiting_feed or _feed_cooldown_timer > 0.0:
		_feed_cooldown_timer -= delta
		if _feed_cooldown_timer <= 0.0:
			_rally_ended_waiting_feed = false
			_feed_new_ball("Peloteo iniciado")
		return

	var b_state: BallPhysics.SimState = _ball.get_sim_state()

	# Devolucion continua cuando el tiro del jugador ya boto valido en el campo Norte.
	if _last_hitter_is_player and _north_valid_bounces == 1 and b_state.is_active:
		_post_north_bounce_timer += delta
		if _post_north_bounce_timer >= RETURN_DELAY_AFTER_BOUNCE_SEC or b_state.position.y <= 0.14:
			_return_player_ball()
			return

	# Salvaguarda contra bloqueos si una pelota se detiene o supera tiempo maximo de vuelo.
	if not b_state.is_active or b_state.elapsed_time > 6.2:
		_end_rally_and_schedule("Nuevo envio", 0.65)


func _process(delta: float) -> void:
	if _barrel_pivot == null or _ball == null:
		return
	# Orienta suavemente el canon hacia la pelota o hacia el centro de la pista Sur.
	var look_pt: Vector3 = _ball.global_position if _ball.get_sim_state().is_active else Vector3(0.0, 0.9, 4.5)
	var dir: Vector3 = look_pt - _barrel_pivot.global_position
	dir.y = clampf(dir.y, -0.4, 1.2)
	if dir.length_squared() > 0.04:
		var target_basis: Basis = Basis.looking_at(dir.normalized(), Vector3.UP)
		var q_cur: Quaternion = _barrel_pivot.global_basis.get_rotation_quaternion()
		var q_dst: Quaternion = target_basis.get_rotation_quaternion()
		_barrel_pivot.global_basis = Basis(q_cur.slerp(q_dst, clampf(10.0 * delta, 0.0, 1.0)))


func _feed_new_ball(status_msg: String) -> void:
	if _ball == null:
		return
	_feed_counter += 1
	var home_pos: Vector3 = _get_home_position_for_drill(_drill_mode)
	_target_turret_pos = home_pos
	var muzzle_pos: Vector3 = Vector3(global_position.x, 0.92, minf(global_position.z + 0.22, -1.85))
	_launch_machine_shot(muzzle_pos, status_msg, false)


func _return_player_ball() -> void:
	if _ball == null:
		return
	_current_streak += 1
	if _current_streak > _best_streak:
		_best_streak = _current_streak

	_feed_counter += 1
	var b_pos: Vector3 = _ball.get_sim_state().position
	var strike_origin: Vector3 = Vector3(
		b_pos.x,
		clampf(b_pos.y, 0.36, 1.35),
		minf(b_pos.z, -0.45)
	)
	_launch_machine_shot(strike_origin, "Peloteo: %d" % _current_streak, true)
	_target_turret_pos = _get_home_position_for_drill(_drill_mode)


func _launch_machine_shot(origin: Vector3, status_msg: String, is_return: bool) -> void:
	var shot_type: ShotSystem.ShotType = ShotSystem.ShotType.DRIVE
	var target: Vector3 = _pick_south_target_for_drill(_drill_mode, _feed_counter)
	var power_ratio: float = 0.72

	match _drill_mode:
		DrillMode.RALLY_ALL_COURT:
			if is_return and (_feed_counter % 4 == 0):
				shot_type = ShotSystem.ShotType.DROP
			elif is_return and (_feed_counter % 5 == 0):
				shot_type = ShotSystem.ShotType.SLICE
			else:
				shot_type = ShotSystem.ShotType.DRIVE
		DrillMode.KITCHEN_DINKS:
			shot_type = ShotSystem.ShotType.DINK
			power_ratio = 0.55
		DrillMode.THIRD_SHOT_DROP:
			shot_type = ShotSystem.ShotType.DRIVE
			power_ratio = 0.80
		DrillMode.LOB_AND_SMASH:
			shot_type = ShotSystem.ShotType.LOB
			# Acorta ligeramente profundidad para que el jugador pueda rematar (Smash) dentro de pista.
			target.z = clampf(target.z, 2.25, 3.85)

	var spin_vec: Vector3 = Vector3.ZERO
	var horiz_dir: Vector3 = Vector3(target.x - origin.x, 0.0, target.z - origin.z)
	if horiz_dir.length_squared() > 0.01:
		var topspin_axis: Vector3 = Vector3.UP.cross(horiz_dir.normalized())
		if shot_type == ShotSystem.ShotType.SLICE:
			spin_vec = topspin_axis * -110.0
		elif shot_type == ShotSystem.ShotType.DINK or shot_type == ShotSystem.ShotType.DROP:
			spin_vec = topspin_axis * 28.0
		else:
			spin_vec = topspin_axis * 85.0

	var solved: Vector4 = ShotSystem.solve_launch_velocity(
		origin,
		target,
		spin_vec,
		shot_type,
		power_ratio,
		_machine_stats,
		_ball.ball_config,
		court_config
	)
	var launch_vel: Vector3 = Vector3(solved.x, solved.y, solved.z)

	_awaiting_self_launch = true
	_last_hitter_is_player = false
	_rally_ended_waiting_feed = false
	_north_valid_bounces = 0
	_south_bounces = 0
	_post_north_bounce_timer = 0.0
	_feed_cooldown_timer = 0.0

	var label_prefix: String = "Devolucion" if is_return else "Lanzapelotas"
	_ball.launch(origin, launch_vel, spin_vec, "%s (%s)" % [label_prefix, ShotSystem.get_shot_name(shot_type)])
	_awaiting_self_launch = false

	if EventBus != null:
		EventBus.rally_updated.emit(_current_streak, _best_streak, status_msg)


func _pick_south_target_for_drill(mode: DrillMode, index: int) -> Vector3:
	var hw: float = court_config.get_half_width()
	var hl: float = court_config.get_half_length()
	var kd: float = court_config.kitchen_depth

	# Patron determinista variado izquierda / centro / derecha.
	var lanes: Array[float] = [-0.58, 0.52, -0.18, 0.62, -0.45, 0.15]
	var lane_x: float = lanes[index % lanes.size()] * hw

	match mode:
		DrillMode.KITCHEN_DINKS:
			var dink_z: float = lerpf(0.95, kd - 0.22, float((index * 37) % 100) / 100.0)
			return Vector3(lane_x * 0.85, 0.0, dink_z)
		DrillMode.THIRD_SHOT_DROP:
			var deep_z: float = lerpf(hl - 1.85, hl - 0.65, float((index * 53) % 100) / 100.0)
			return Vector3(lane_x * 0.78, 0.0, deep_z)
		DrillMode.LOB_AND_SMASH:
			var smash_z: float = lerpf(kd + 0.25, kd + 1.55, float((index * 41) % 100) / 100.0)
			return Vector3(lane_x * 0.75, 0.0, smash_z)
		DrillMode.RALLY_ALL_COURT, _:
			if index % 4 == 0:
				return Vector3(lane_x * 0.80, 0.0, kd - 0.20)
			var mid_deep_z: float = lerpf(kd + 1.35, hl - 1.05, float((index * 29) % 100) / 100.0)
			return Vector3(lane_x * 0.82, 0.0, mid_deep_z)


func _get_home_position_for_drill(mode: DrillMode) -> Vector3:
	match mode:
		DrillMode.KITCHEN_DINKS, DrillMode.THIRD_SHOT_DROP:
			return Vector3(0.0, 0.0, -(court_config.kitchen_depth + 0.35))
		DrillMode.LOB_AND_SMASH:
			return Vector3(0.0, 0.0, -4.4)
		DrillMode.RALLY_ALL_COURT, _:
			return Vector3(0.0, 0.0, -(court_config.get_half_length() - 0.75))


func _end_rally_and_schedule(reason: String, delay_sec: float) -> void:
	if _rally_ended_waiting_feed:
		return
	var finished_streak: int = _current_streak
	_current_streak = 0
	var msg: String = "%s (racha: %d)" % [reason, finished_streak] if finished_streak > 0 else reason
	_schedule_feed(delay_sec, msg)


func _schedule_feed(delay_sec: float, status_msg: String) -> void:
	_rally_ended_waiting_feed = true
	_feed_cooldown_timer = delay_sec
	_north_valid_bounces = 0
	_post_north_bounce_timer = 0.0
	if EventBus != null:
		EventBus.rally_updated.emit(_current_streak, _best_streak, status_msg)


func _on_player_shot_executed(_pid: int, _shot_name: String, _timing: String, _qual: int, _target: Vector3) -> void:
	if _awaiting_self_launch or _ball == null:
		return
	_last_hitter_is_player = true
	_rally_ended_waiting_feed = false
	_feed_cooldown_timer = 0.0
	_north_valid_bounces = 0
	_south_bounces = 0
	_post_north_bounce_timer = 0.0

	# Anticipa punto de bote con predict_trajectory() para mover el carro lanzapelotas.
	var pred: BallPhysics.TrajectoryResult = _ball.get_cached_prediction()
	if pred.has_first_bounce and pred.first_bounce_position.z < 0.0 and pred.first_bounce_zone != &"out":
		var hw: float = court_config.get_half_width()
		var hl: float = court_config.get_half_length()
		_target_turret_pos = Vector3(
			clampf(pred.first_bounce_position.x, -hw - 0.6, hw + 0.6),
			0.0,
			clampf(pred.first_bounce_position.z - 0.55, -(hl + 1.2), -0.95)
		)


func _on_ball_bounced(ground_pos: Vector3, bounce_count: int, zone: StringName, _vy: float) -> void:
	if _rally_ended_waiting_feed:
		return

	if _last_hitter_is_player:
		if bounce_count == 1:
			if ground_pos.z >= 0.0:
				_end_rally_and_schedule("¡Bote en campo propio!", 1.05)
			elif zone == &"out":
				_end_rally_and_schedule("¡Fuera!", 1.15)
			else:
				_north_valid_bounces = 1
				_post_north_bounce_timer = 0.0
		elif bounce_count >= 2 and _north_valid_bounces == 0:
			_end_rally_and_schedule("Pelota perdida", 1.0)
	else:
		if ground_pos.z > 0.0:
			_south_bounces += 1
			if _south_bounces >= 2:
				_end_rally_and_schedule("Doble bote", 1.05)
		elif bounce_count == 1 and ground_pos.z <= 0.0:
			_schedule_feed(0.95, "Reenvio lanzapelotas")


func _on_ball_net_contact(_pos: Vector3, net_event: int) -> void:
	if _rally_ended_waiting_feed:
		return
	# La cinta amortiguada (TAPE_PASS) sigue en juego segun las reglas oficiales.
	if net_event == BallPhysics.NetEvent.TAPE_PASS:
		return
	if _last_hitter_is_player:
		_end_rally_and_schedule("¡Red!", 1.10)
	else:
		_schedule_feed(0.95, "Reenvio lanzapelotas")


func _on_ball_stopped(_final_pos: Vector3) -> void:
	if not _rally_ended_waiting_feed:
		_end_rally_and_schedule("Pelota detenida", 0.85)


func _on_drill_mode_changed(mode_int: int) -> void:
	set_drill_mode(mode_int as DrillMode)
