class_name ShotSystem
extends RefCounted
## Sistema de golpes de Pickle Pro Tour:
## 1) Resolucion contextual del tipo de golpe (Drive, Drop, Dink, Volea, Globo, Smash, Cortado, Erne, ATP, Saque).
## 2) Evaluacion de calidad por 3 factores (timing, posicion respecto a la pelota y equilibrio) + dispersion.
## 3) Solucionador balistico iterativo RK2 a 120 Hz compensando gravedad, arrastre cuadratico y efecto Magnus.

enum ShotType {
	SERVE = 0,
	DRIVE = 1,
	DROP = 2,
	DINK = 3,
	VOLLEY = 4,
	LOB = 5,
	SMASH = 6,
	SLICE = 7,
	ERNE = 8,
	ATP = 9,
}

enum ShotIntent {
	NONE = 0,
	DRIVE = 1,
	SOFT = 2,
	LOB = 3,
	SLICE = 4,
	SMASH = 5,
	SERVE = 6,
}

enum TimingGrade {
	PERFECT = 0,
	GOOD = 1,
	EARLY = 2,
	LATE = 3,
}


class ShotResult extends RefCounted:
	var shot_type: ShotType = ShotType.DRIVE
	var timing_grade: TimingGrade = TimingGrade.GOOD
	var timing_score: float = 0.85
	var positioning_score: float = 0.85
	var balance_score: float = 0.85
	var total_quality: float = 0.85
	var intended_target: Vector3 = Vector3.ZERO
	var final_target: Vector3 = Vector3.ZERO
	var launch_velocity: Vector3 = Vector3.ZERO
	var launch_spin: Vector3 = Vector3.ZERO
	var flight_time_sec: float = 0.7


static func get_shot_name(shot_type: ShotType) -> String:
	match shot_type:
		ShotType.SERVE:
			return "Saque"
		ShotType.DRIVE:
			return "Drive"
		ShotType.DROP:
			return "Drop (3er golpe)"
		ShotType.DINK:
			return "Dink"
		ShotType.VOLLEY:
			return "Volea"
		ShotType.LOB:
			return "Globo"
		ShotType.SMASH:
			return "Smash"
		ShotType.SLICE:
			return "Cortado"
		ShotType.ERNE:
			return "Erne"
		ShotType.ATP:
			return "ATP"
		_:
			return "Drive"


static func get_timing_label(grade: TimingGrade) -> String:
	match grade:
		TimingGrade.PERFECT:
			return "PERFECTO"
		TimingGrade.GOOD:
			return "BUENO"
		TimingGrade.EARLY:
			return "PRONTO"
		TimingGrade.LATE:
			return "TARDE"
		_:
			return "BUENO"


static func resolve_contextual_shot(
	intent: ShotIntent,
	player_pos: Vector3,
	ball_pos: Vector3,
	aim_target: Vector3,
	bounces_on_side: int,
	court_cfg: CourtConfig,
	ball_cfg: BallConfig
) -> ShotType:
	if intent == ShotIntent.SERVE:
		return ShotType.SERVE

	var hw: float = court_cfg.get_half_width()
	var post_x: float = court_cfg.get_post_half_span()
	var r: float = ball_cfg.get_radius()

	# 1. ATP (Around The Post): pelota muy abierta y baja cuya linea hacia el objetivo pasa por fuera del poste.
	if (intent == ShotIntent.DRIVE or intent == ShotIntent.SLICE) and absf(ball_pos.x) >= hw - 0.14:
		if ball_pos.y <= court_cfg.net_height_posts + 0.16 and absf(aim_target.z - ball_pos.z) > 0.25:
			var t_net: float = clampf(-ball_pos.z / (aim_target.z - ball_pos.z), 0.0, 1.0)
			var x_at_net: float = lerpf(ball_pos.x, aim_target.x, t_net)
			if signf(x_at_net) == signf(ball_pos.x) and absf(x_at_net) > (post_x + r + 0.02):
				return ShotType.ATP

	# 2. Erne: volea agresiva junto a la cocina saltando o posicionado fuera de la linea lateral.
	if bounces_on_side == 0 and absf(player_pos.x) > hw + 0.02 and absf(player_pos.z) <= court_cfg.kitchen_depth + 0.60:
		if intent == ShotIntent.DRIVE or intent == ShotIntent.SMASH or intent == ShotIntent.SOFT:
			return ShotType.ERNE

	# 3. Golpes especificos y contextuales.
	match intent:
		ShotIntent.SMASH:
			if ball_pos.y >= 1.35:
				return ShotType.SMASH
			return ShotType.VOLLEY if (bounces_on_side == 0 and absf(player_pos.z) <= 3.6) else ShotType.DRIVE
		ShotIntent.LOB:
			return ShotType.LOB
		ShotIntent.SLICE:
			return ShotType.SLICE
		ShotIntent.SOFT:
			if absf(player_pos.z) <= court_cfg.kitchen_depth + 1.25:
				return ShotType.DINK
			return ShotType.DROP
		ShotIntent.DRIVE, _:
			if ball_pos.y >= 1.56:
				return ShotType.SMASH
			if bounces_on_side == 0 and absf(player_pos.z) <= court_cfg.kitchen_depth + 1.50:
				return ShotType.VOLLEY
			return ShotType.DRIVE


static func build_shot(
	intent: ShotIntent,
	player_pos: Vector3,
	player_velocity: Vector3,
	player_side_sign: float,
	is_on_floor_flag: bool,
	is_lunging: bool,
	stamina_ratio: float,
	ball_pos: Vector3,
	raw_aim_target: Vector3,
	bounces_on_side: int,
	power_ratio: float,
	deterministic_seed: int,
	stats: PlayerStats,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig,
	out_result: ShotResult = null
) -> ShotResult:
	var res: ShotResult = out_result if out_result != null else ShotResult.new()

	var shot_type: ShotType = resolve_contextual_shot(
		intent,
		player_pos,
		ball_pos,
		raw_aim_target,
		bounces_on_side,
		court_cfg,
		ball_cfg
	)
	res.shot_type = shot_type

	# Ajusta el destino tactico segun el golpe elegido.
	var shaped_target: Vector3 = _shape_target_for_shot(
		shot_type,
		raw_aim_target,
		player_side_sign,
		power_ratio,
		court_cfg
	)
	res.intended_target = shaped_target

	# Evalua calidad por 3 factores: timing, posicion respecto a la pelota y equilibrio.
	_evaluate_quality(
		res,
		shot_type,
		player_pos,
		player_velocity,
		player_side_sign,
		is_on_floor_flag,
		is_lunging,
		stamina_ratio,
		ball_pos,
		stats
	)

	# Aplica el error como dispersion determinista sobre el punto de destino.
	res.final_target = _apply_target_dispersion(
		shaped_target,
		shot_type,
		res.timing_grade,
		res.total_quality,
		player_side_sign,
		deterministic_seed,
		stats
	)

	# Calcula giro y velocidad inicial compensando iterativamente gravedad, arrastre y Magnus.
	var spin_vec: Vector3 = _compute_shot_spin(
		shot_type,
		ball_pos,
		res.final_target,
		res.total_quality,
		stats
	)
	res.launch_spin = spin_vec

	var solved: Vector4 = solve_launch_velocity(
		ball_pos,
		res.final_target,
		spin_vec,
		shot_type,
		power_ratio,
		stats,
		ball_cfg,
		court_cfg
	)
	res.launch_velocity = Vector3(solved.x, solved.y, solved.z)
	res.flight_time_sec = solved.w
	return res


static func solve_launch_velocity(
	start_pos: Vector3,
	target_ground: Vector3,
	spin_vec: Vector3,
	shot_type: ShotType,
	power_ratio: float,
	stats: PlayerStats,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig
) -> Vector4:
	var radius: float = ball_cfg.get_radius()
	var target: Vector3 = Vector3(target_ground.x, radius, target_ground.z)
	var delta_xz: Vector2 = Vector2(target.x - start_pos.x, target.z - start_pos.z)
	var horiz_dist: float = maxf(delta_xz.length(), 0.35)
	var power_scale: float = stats.get_power_scale()

	var desired_time: float = _desired_flight_time(shot_type, horiz_dist, power_ratio, power_scale)

	# Garantiza altura fisica minima para salvar la red (salvo ATP que bordea el poste).
	var crosses_net: bool = (start_pos.z > 0.0 and target.z < 0.0) or (start_pos.z < 0.0 and target.z > 0.0)
	if crosses_net and shot_type != ShotType.ATP:
		var u_net: float = clampf(absf(start_pos.z) / maxf(absf(target.z - start_pos.z), 0.1), 0.06, 0.94)
		var x_net: float = lerpf(start_pos.x, target.x, u_net)
		var h_net: float = court_cfg.get_net_height_at_x(x_net)
		var margin: float = _net_margin_for_shot(shot_type)
		var h_barrier: float = h_net + radius + margin
		var y_chord: float = lerpf(start_pos.y, target.y, u_net)
		if h_barrier > y_chord:
			# Incluye aproximacion del empuje vertical Magnus en g_effective.
			var approx_dir: Vector3 = (target - start_pos).normalized()
			var approx_magnus_y: float = -ball_cfg.magnus_km * spin_vec.cross(approx_dir * (horiz_dist / desired_time)).y
			var g_eff: float = maxf(ball_cfg.gravity + approx_magnus_y * 0.65, 4.0)
			var min_t_sq: float = (2.0 * (h_barrier - y_chord)) / maxf(g_eff * u_net * (1.0 - u_net), 0.04)
			desired_time = maxf(desired_time, sqrt(maxf(min_t_sq, 0.04)))

	var dt: float = ball_cfg.get_fixed_dt()
	var v_solved: Vector3 = _shoot_rk2_for_fixed_time(start_pos, target, spin_vec, desired_time, dt, ball_cfg, 8)

	# Si por arrastre + topspin fuerte el cruce en z = 0 aun queda justo sobre la cinta, eleva arco una vez.
	if crosses_net and shot_type != ShotType.ATP:
		var z0_y: float = _simulate_height_at_z0(start_pos, v_solved, spin_vec, desired_time, dt, ball_cfg)
		var u_check: float = clampf(absf(start_pos.z) / maxf(absf(target.z - start_pos.z), 0.1), 0.05, 0.95)
		var h_req: float = court_cfg.get_net_height_at_x(lerpf(start_pos.x, target.x, u_check)) + radius + _net_margin_for_shot(shot_type) * 0.75
		if z0_y > 0.0 and z0_y < h_req:
			desired_time *= 1.15
			v_solved = _shoot_rk2_for_fixed_time(start_pos, target, spin_vec, desired_time, dt, ball_cfg, 6)

	if v_solved.length() > ball_cfg.max_speed:
		v_solved = v_solved.normalized() * ball_cfg.max_speed

	return Vector4(v_solved.x, v_solved.y, v_solved.z, desired_time)


static func _shoot_rk2_for_fixed_time(
	start_pos: Vector3,
	target_pos: Vector3,
	spin_vec: Vector3,
	duration_sec: float,
	dt: float,
	ball_cfg: BallConfig,
	iterations: int
) -> Vector3:
	var steps: int = maxi(int(round(duration_sec / dt)), 4)
	var sim_t: float = float(steps) * dt
	var displacement: Vector3 = target_pos - start_pos
	var v_guess: Vector3 = displacement / sim_t + Vector3(0.0, 0.5 * ball_cfg.gravity * sim_t, 0.0)
	var half_decay: float = exp(-0.5 * ball_cfg.spin_decay_air * dt)
	var full_decay: float = half_decay * half_decay

	for _iter: int in range(iterations):
		var p: Vector3 = start_pos
		var v: Vector3 = v_guess
		var w: Vector3 = spin_vec

		for _s: int in range(steps):
			var a1: Vector3 = BallPhysics.compute_air_acceleration(v, w, ball_cfg)
			var v_mid: Vector3 = v + (0.5 * dt) * a1
			var w_mid: Vector3 = w * half_decay
			var a2: Vector3 = BallPhysics.compute_air_acceleration(v_mid, w_mid, ball_cfg)
			p += dt * v_mid
			v += dt * a2
			w *= full_decay

		var err: Vector3 = target_pos - p
		if err.length_squared() < 0.000016:
			break

		var drag_comp: float = 1.0 + 0.82 * ball_cfg.drag_k * v_guess.length() * sim_t
		v_guess += (err / sim_t) * clampf(drag_comp, 1.0, 2.6)

	return v_guess


static func _simulate_height_at_z0(
	start_pos: Vector3,
	v0: Vector3,
	spin_vec: Vector3,
	duration_sec: float,
	dt: float,
	ball_cfg: BallConfig
) -> float:
	var steps: int = maxi(int(round(duration_sec / dt)), 4)
	var p: Vector3 = start_pos
	var v: Vector3 = v0
	var w: Vector3 = spin_vec
	var half_decay: float = exp(-0.5 * ball_cfg.spin_decay_air * dt)
	var full_decay: float = half_decay * half_decay

	for _s: int in range(steps):
		var prev_p: Vector3 = p
		var a1: Vector3 = BallPhysics.compute_air_acceleration(v, w, ball_cfg)
		var v_mid: Vector3 = v + (0.5 * dt) * a1
		var w_mid: Vector3 = w * half_decay
		var a2: Vector3 = BallPhysics.compute_air_acceleration(v_mid, w_mid, ball_cfg)
		p += dt * v_mid
		v += dt * a2
		w *= full_decay
		if (prev_p.z > 0.0 and p.z <= 0.0) or (prev_p.z < 0.0 and p.z >= 0.0):
			var t: float = clampf(-prev_p.z / (p.z - prev_p.z), 0.0, 1.0)
			return lerpf(prev_p.y, p.y, t)
	return -1.0


static func _shape_target_for_shot(
	shot_type: ShotType,
	raw_target: Vector3,
	player_side_sign: float,
	power_ratio: float,
	court_cfg: CourtConfig
) -> Vector3:
	var opp_sign: float = -player_side_sign
	var hw: float = court_cfg.get_half_width()
	var hl: float = court_cfg.get_half_length()
	var kd: float = court_cfg.kitchen_depth

	var tx: float = clampf(raw_target.x, -hw + 0.18, hw - 0.18)
	var depth: float = absf(raw_target.z)
	if signf(raw_target.z) != opp_sign:
		depth = 4.2

	match shot_type:
		ShotType.DINK:
			tx = clampf(raw_target.x, -hw + 0.22, hw - 0.22)
			depth = clampf(depth, 0.75, kd - 0.18)
		ShotType.DROP:
			depth = clampf(depth, 0.95, kd + 0.15)
		ShotType.LOB:
			depth = clampf(maxf(depth, 5.15), 4.60, hl - 0.32)
		ShotType.SMASH:
			depth = clampf(depth, 2.35, hl - 0.40)
		ShotType.SERVE:
			var p_clamped: float = clampf(power_ratio, 0.0, 1.0)
			depth = lerpf(kd + 0.55, hl - 0.35, p_clamped)
		ShotType.ATP:
			tx = clampf(raw_target.x, -hw + 0.20, hw - 0.20)
			depth = clampf(depth, 2.10, hl - 0.45)
		ShotType.ERNE:
			depth = clampf(depth, 1.80, hl - 0.50)
		_:
			depth = clampf(depth, 1.60, hl - 0.28)

	return Vector3(tx, 0.0, opp_sign * depth)


static func _evaluate_quality(
	res: ShotResult,
	shot_type: ShotType,
	player_pos: Vector3,
	player_vel: Vector3,
	player_side_sign: float,
	is_on_floor_flag: bool,
	is_lunging: bool,
	stamina_ratio: float,
	ball_pos: Vector3,
	stats: PlayerStats
) -> void:
	var forward_dir: Vector3 = Vector3(0.0, 0.0, -player_side_sign)
	var rel: Vector3 = ball_pos - player_pos
	var front_offset: float = rel.dot(forward_dir)
	var ideal_front: float = 0.40
	var timing_delta: float = front_offset - ideal_front

	# Ventana de tiempo estricta para Erne y ATP (Seccion 5).
	var strict_mult: float = 0.52 if (shot_type == ShotType.ERNE or shot_type == ShotType.ATP) else 1.0
	var perfect_win: float = 0.20 * strict_mult
	var good_win: float = 0.46 * strict_mult

	if absf(timing_delta) <= perfect_win:
		res.timing_grade = TimingGrade.PERFECT
		res.timing_score = 1.0
	elif absf(timing_delta) <= good_win:
		res.timing_grade = TimingGrade.GOOD
		res.timing_score = 0.84
	elif timing_delta > 0.0:
		res.timing_grade = TimingGrade.EARLY
		res.timing_score = 0.34 if strict_mult < 1.0 else 0.52
	else:
		res.timing_grade = TimingGrade.LATE
		res.timing_score = 0.32 if strict_mult < 1.0 else 0.48

	# Posicion respecto a la pelota (distancia horizontal respecto a la zona dulce lateral).
	var horiz_dist: float = Vector2(rel.x, rel.z).length()
	var comfort_r: float = stats.comfort_strike_radius
	var max_r: float = stats.get_max_lunge_reach()
	if horiz_dist < 0.16:
		# Pelota demasiado encima del cuerpo ("jammed").
		res.positioning_score = 0.58
	elif horiz_dist <= comfort_r:
		var sweet_diff: float = absf(horiz_dist - 0.58)
		res.positioning_score = clampf(1.0 - sweet_diff * 0.28, 0.74, 1.0)
	else:
		var stretch_t: float = clampf((horiz_dist - comfort_r) / maxf(max_r - comfort_r, 0.1), 0.0, 1.0)
		res.positioning_score = lerpf(0.74, 0.38, stretch_t)

	# Equilibrio del jugador (velocidad actual, estirada, salto y fatiga).
	var speed_horiz: float = Vector2(player_vel.x, player_vel.z).length()
	var max_spd: float = maxf(stats.get_max_run_speed() * stats.sprint_multiplier, 1.0)
	var move_penalty: float = clampf(speed_horiz / max_spd, 0.0, 1.0) * 0.28
	var lunge_penalty: float = 0.24 if is_lunging else 0.0
	var air_penalty: float = 0.12 if (not is_on_floor_flag and shot_type != ShotType.SMASH and shot_type != ShotType.ERNE) else 0.0
	var fatigue_penalty: float = 0.16 if stamina_ratio < 0.20 else 0.0
	res.balance_score = clampf(1.0 - move_penalty - lunge_penalty - air_penalty - fatigue_penalty, 0.30, 1.0)

	res.total_quality = clampf(
		0.45 * res.timing_score + 0.30 * res.positioning_score + 0.25 * res.balance_score,
		0.15,
		1.0
	)


static func _apply_target_dispersion(
	target: Vector3,
	shot_type: ShotType,
	grade: TimingGrade,
	quality: float,
	player_side_sign: float,
	seed_val: int,
	stats: PlayerStats
) -> Vector3:
	var base_scatter: float = 0.68
	match shot_type:
		ShotType.DINK:
			base_scatter = 0.32
		ShotType.DROP:
			base_scatter = 0.46
		ShotType.DRIVE, ShotType.VOLLEY, ShotType.SLICE:
			base_scatter = 0.65
		ShotType.LOB:
			base_scatter = 0.60
		ShotType.SMASH:
			base_scatter = 0.72
		ShotType.ERNE, ShotType.ATP:
			base_scatter = 0.95
		ShotType.SERVE:
			base_scatter = 0.48

	var err_radius: float = (1.0 - quality) * base_scatter * stats.get_dispersion_scale()
	if err_radius <= 0.005:
		return target

	# Angulo pseudoaleatorio determinista a partir de la semilla del golpe.
	var hash_n: int = absi((seed_val * 1103515245 + 12345) % 65536)
	var angle: float = (float(hash_n) / 65536.0) * TAU
	var offset_x: float = cos(angle) * err_radius
	var offset_z: float = sin(angle) * err_radius

	# Sesgo fisico segun pronto (tira largo/cruzado) o tarde (abre ancho/corto).
	var opp_sign: float = -player_side_sign
	if grade == TimingGrade.EARLY:
		offset_z += opp_sign * (err_radius * 0.35)
	elif grade == TimingGrade.LATE:
		offset_x += (1.0 if target.x >= 0.0 else -1.0) * (err_radius * 0.40)

	return Vector3(target.x + offset_x, 0.0, target.z + offset_z)


static func _compute_shot_spin(
	shot_type: ShotType,
	start_pos: Vector3,
	target_pos: Vector3,
	quality: float,
	stats: PlayerStats
) -> Vector3:
	var horiz: Vector3 = Vector3(target_pos.x - start_pos.x, 0.0, target_pos.z - start_pos.z)
	if horiz.length_squared() < 0.0001:
		return Vector3.ZERO
	var dir: Vector3 = horiz.normalized()
	var topspin_axis: Vector3 = Vector3.UP.cross(dir)
	var scale: float = stats.get_spin_scale() * lerpf(0.72, 1.0, quality)

	match shot_type:
		ShotType.DRIVE:
			return topspin_axis * (155.0 * scale)
		ShotType.SERVE:
			return topspin_axis * (110.0 * scale)
		ShotType.DROP:
			return topspin_axis * (48.0 * scale)
		ShotType.DINK:
			return topspin_axis * (24.0 * scale)
		ShotType.VOLLEY:
			return topspin_axis * (36.0 * scale)
		ShotType.LOB:
			return topspin_axis * (40.0 * scale)
		ShotType.SMASH:
			return topspin_axis * (92.0 * scale)
		ShotType.SLICE:
			return topspin_axis * (-150.0 * scale)
		ShotType.ERNE:
			return topspin_axis * (75.0 * scale)
		ShotType.ATP:
			# Efecto lateral hacia dentro de la pista para curvar alrededor del poste.
			var inward_sign: float = 1.0 if start_pos.x > 0.0 else -1.0
			var side_spin: Vector3 = Vector3(0.0, inward_sign * 95.0 * scale, 0.0)
			return topspin_axis * (85.0 * scale) + side_spin
		_:
			return topspin_axis * (80.0 * scale)


static func _desired_flight_time(
	shot_type: ShotType,
	horiz_dist: float,
	power_ratio: float,
	power_scale: float
) -> float:
	match shot_type:
		ShotType.SMASH:
			return clampf(horiz_dist / (23.0 * power_scale), 0.22, 0.54)
		ShotType.DRIVE:
			return clampf(horiz_dist / (16.0 * power_scale), 0.44, 0.80)
		ShotType.VOLLEY:
			return clampf(horiz_dist / (15.2 * power_scale), 0.30, 0.64)
		ShotType.ERNE:
			return clampf(horiz_dist / (16.5 * power_scale), 0.28, 0.60)
		ShotType.ATP:
			return clampf(horiz_dist / (14.5 * power_scale), 0.40, 0.78)
		ShotType.SERVE:
			var serve_spd: float = lerpf(11.2, 15.8, clampf(power_ratio, 0.0, 1.0)) * power_scale
			return clampf(horiz_dist / serve_spd, 0.58, 0.98)
		ShotType.SLICE:
			return clampf(horiz_dist / (12.4 * power_scale), 0.56, 0.98)
		ShotType.DROP:
			return clampf(0.82 + horiz_dist * 0.032, 0.84, 1.22)
		ShotType.DINK:
			return clampf(0.60 + horiz_dist * 0.045, 0.62, 0.92)
		ShotType.LOB:
			return clampf(1.46 + horiz_dist * 0.025, 1.46, 1.86)
		_:
			return clampf(horiz_dist / (15.0 * power_scale), 0.45, 0.85)


static func _net_margin_for_shot(shot_type: ShotType) -> float:
	match shot_type:
		ShotType.DRIVE, ShotType.VOLLEY, ShotType.ERNE:
			return 0.14
		ShotType.SLICE:
			return 0.12
		ShotType.DINK:
			return 0.18
		ShotType.DROP:
			return 0.28
		ShotType.SERVE:
			return 0.24
		ShotType.LOB:
			return 1.35
		ShotType.SMASH:
			return 0.09
		_:
			return 0.16
