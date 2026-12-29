class_name BallPhysics
extends RefCounted
## Motor fisico determinista a 120 Hz para la pelota de pickleball (sin RigidBody3D).
## Compartido exactamente entre Ball._physics_process y predict_trajectory() para garantizar
## coincidencia identica entre la trayectoria prevista y la real.

enum NetEvent {
	NONE = 0,
	REBOUND_MESH = 1,
	REBOUND_TAPE = 2,
	TAPE_PASS = 3,
	REBOUND_POST = 4,
}


class SimState extends RefCounted:
	var position: Vector3 = Vector3(0.0, 0.037, 0.0)
	var velocity: Vector3 = Vector3.ZERO
	var angular_velocity: Vector3 = Vector3.ZERO
	var is_active: bool = false
	var is_grounded: bool = false
	var bounce_count: int = 0
	var elapsed_time: float = 0.0
	var step_index: int = 0
	var paddle_ignore_steps: int = 0

	func reset(pos: Vector3, vel: Vector3 = Vector3.ZERO, spin: Vector3 = Vector3.ZERO, active: bool = false) -> void:
		position = pos
		velocity = vel
		angular_velocity = spin
		is_active = active
		is_grounded = false
		bounce_count = 0
		elapsed_time = 0.0
		step_index = 0
		paddle_ignore_steps = 0

	func copy_from(other: SimState) -> void:
		position = other.position
		velocity = other.velocity
		angular_velocity = other.angular_velocity
		is_active = other.is_active
		is_grounded = other.is_grounded
		bounce_count = other.bounce_count
		elapsed_time = other.elapsed_time
		step_index = other.step_index
		paddle_ignore_steps = other.paddle_ignore_steps

	func duplicate_state() -> SimState:
		var copy: SimState = SimState.new()
		copy.copy_from(self)
		return copy


class PaddleSurface extends RefCounted:
	var owner_id: int = -1
	var enabled: bool = false
	var prev_transform: Transform3D = Transform3D.IDENTITY
	var curr_transform: Transform3D = Transform3D.IDENTITY
	var half_width: float = 0.10
	var half_height: float = 0.135
	var half_thickness: float = 0.008
	var linear_velocity: Vector3 = Vector3.ZERO
	var restitution: float = 0.78

	func set_static_transform(xform: Transform3D) -> void:
		prev_transform = xform
		curr_transform = xform
		linear_velocity = Vector3.ZERO


class StepEvents extends RefCounted:
	var bounced: bool = false
	var bounce_position: Vector3 = Vector3.ZERO
	var bounce_impact_speed_y: float = 0.0
	var bounce_number: int = 0
	var net_event: int = NetEvent.NONE
	var net_contact_position: Vector3 = Vector3.ZERO
	var crossed_net_clean: bool = false
	var net_clearance_m: float = 0.0
	var paddle_hit: bool = false
	var paddle_owner_id: int = -1
	var paddle_contact_position: Vector3 = Vector3.ZERO
	var stopped: bool = false

	func reset() -> void:
		bounced = false
		bounce_position = Vector3.ZERO
		bounce_impact_speed_y = 0.0
		bounce_number = 0
		net_event = NetEvent.NONE
		net_contact_position = Vector3.ZERO
		crossed_net_clean = false
		net_clearance_m = 0.0
		paddle_hit = false
		paddle_owner_id = -1
		paddle_contact_position = Vector3.ZERO
		stopped = false


class TrajectoryResult extends RefCounted:
	var points: PackedVector3Array = PackedVector3Array()
	var step_dt: float = 1.0 / 120.0
	var total_time: float = 0.0
	var apex_height: float = 0.0
	var has_first_bounce: bool = false
	var first_bounce_position: Vector3 = Vector3.ZERO
	var first_bounce_time: float = 0.0
	var first_bounce_step: int = -1
	var first_bounce_zone: StringName = &""
	var has_second_bounce: bool = false
	var second_bounce_position: Vector3 = Vector3.ZERO
	var second_bounce_time: float = 0.0
	var second_bounce_step: int = -1
	var crosses_net: bool = false
	var net_crossing_position: Vector3 = Vector3.ZERO
	var net_clearance_m: float = 0.0
	var net_event: int = NetEvent.NONE
	var paddle_hit: bool = false
	var paddle_hit_position: Vector3 = Vector3.ZERO

	func clear() -> void:
		points.clear()
		total_time = 0.0
		apex_height = 0.0
		has_first_bounce = false
		first_bounce_position = Vector3.ZERO
		first_bounce_time = 0.0
		first_bounce_step = -1
		first_bounce_zone = &""
		has_second_bounce = false
		second_bounce_position = Vector3.ZERO
		second_bounce_time = 0.0
		second_bounce_step = -1
		crosses_net = false
		net_crossing_position = Vector3.ZERO
		net_clearance_m = 0.0
		net_event = NetEvent.NONE
		paddle_hit = false
		paddle_hit_position = Vector3.ZERO


static func compute_air_acceleration(vel: Vector3, omega: Vector3, ball_cfg: BallConfig) -> Vector3:
	var speed: float = vel.length()
	var drag_accel: Vector3 = -ball_cfg.drag_k * speed * vel
	var magnus_accel: Vector3 = ball_cfg.magnus_km * omega.cross(vel)
	return Vector3(0.0, -ball_cfg.gravity, 0.0) + drag_accel + magnus_accel


static func step_state(
	state: SimState,
	dt: float,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig,
	paddles: Array[PaddleSurface],
	out_events: StepEvents
) -> void:
	out_events.reset()
	if not state.is_active:
		return

	var radius: float = ball_cfg.get_radius()
	if state.paddle_ignore_steps > 0:
		state.paddle_ignore_steps -= 1

	state.step_index += 1
	state.elapsed_time += dt

	if state.is_grounded:
		_step_grounded(state, dt, radius, ball_cfg, court_cfg, out_events)
		return

	var p0: Vector3 = state.position
	var v0: Vector3 = state.velocity
	var w0: Vector3 = state.angular_velocity

	# Integracion RK2 (punto medio) a 120 Hz con gravedad, arrastre cuadratico y Magnus.
	var a1: Vector3 = compute_air_acceleration(v0, w0, ball_cfg)
	var v_mid: Vector3 = v0 + (0.5 * dt) * a1
	var half_decay: float = exp(-0.5 * ball_cfg.spin_decay_air * dt)
	var w_mid: Vector3 = w0 * half_decay
	var a2: Vector3 = compute_air_acceleration(v_mid, w_mid, ball_cfg)

	var p1: Vector3 = p0 + dt * v_mid
	var v1: Vector3 = v0 + dt * a2
	var w1: Vector3 = w0 * (half_decay * half_decay)

	# 1. Deteccion continua (segmento p0 -> p1) contra palas registradas.
	if state.paddle_ignore_steps == 0 and not paddles.is_empty():
		var best_t: float = 2.0
		var best_paddle: PaddleSurface = null
		var best_local_normal: Vector3 = Vector3.FORWARD

		for paddle: PaddleSurface in paddles:
			if paddle == null or not paddle.enabled:
				continue
			var hit_info: Vector4 = _intersect_segment_paddle(p0, p1, radius, paddle)
			if hit_info.w >= 0.0 and hit_info.w < best_t:
				best_t = hit_info.w
				best_paddle = paddle
				best_local_normal = Vector3(hit_info.x, hit_info.y, hit_info.z)

		if best_paddle != null:
			var hit_pos: Vector3 = p0.lerp(p1, best_t)
			var hit_vel: Vector3 = v0.lerp(v1, best_t)
			var hit_spin: Vector3 = w0.lerp(w1, best_t)

			var prev_q: Quaternion = best_paddle.prev_transform.basis.get_rotation_quaternion()
			var curr_q: Quaternion = best_paddle.curr_transform.basis.get_rotation_quaternion()
			var interp_basis: Basis = Basis(prev_q.slerp(curr_q, best_t))
			var world_normal: Vector3 = (interp_basis * best_local_normal).normalized()

			var v_rel: Vector3 = hit_vel - best_paddle.linear_velocity
			var vn_scalar: float = v_rel.dot(world_normal)
			if vn_scalar < 0.0:
				var v_rel_n: Vector3 = world_normal * vn_scalar
				var v_rel_t: Vector3 = v_rel - v_rel_n
				var grip: float = ball_cfg.default_paddle_spin_grip
				var new_v_rel: Vector3 = -v_rel_n * best_paddle.restitution + v_rel_t * (1.0 - grip)
				v1 = best_paddle.linear_velocity + new_v_rel
				w1 = hit_spin * 0.65 + (world_normal.cross(v_rel_t) / maxf(radius, 0.001)) * grip

				hit_pos += world_normal * 0.002
				var rem_dt_paddle: float = (1.0 - best_t) * dt
				p1 = hit_pos + v1 * rem_dt_paddle
				p0 = hit_pos
				v0 = v1

				state.paddle_ignore_steps = 6
				state.bounce_count = 0
				out_events.paddle_hit = true
				out_events.paddle_owner_id = best_paddle.owner_id
				out_events.paddle_contact_position = hit_pos

	# 2. Deteccion continua de cruce del plano de la red (z = 0) y postes laterales.
	var crosses_z0: bool = (p0.z > 0.0 and p1.z <= 0.0) or (p0.z < 0.0 and p1.z >= 0.0)
	if crosses_z0 and absf(p1.z - p0.z) > 0.0000001:
		var t_net: float = clampf(-p0.z / (p1.z - p0.z), 0.0, 1.0)
		var p_cross: Vector3 = p0.lerp(p1, t_net)
		p_cross.z = 0.0
		var v_cross: Vector3 = v0.lerp(v1, t_net)

		var post_x: float = court_cfg.get_post_half_span()
		var abs_x: float = absf(p_cross.x)
		var post_reach: float = ball_cfg.net_post_radius + radius
		var post_top_y: float = court_cfg.net_height_posts + 0.04

		if absf(abs_x - post_x) <= post_reach and (p_cross.y - radius) <= post_top_y:
			var incoming_sign_post: float = 1.0 if p0.z >= 0.0 else -1.0
			var post_center_x: float = (1.0 if p_cross.x >= 0.0 else -1.0) * post_x
			var n_post: Vector3 = Vector3(p_cross.x - post_center_x, 0.0, incoming_sign_post * post_reach).normalized()
			var vn_post: float = v_cross.dot(n_post)
			if vn_post < 0.0:
				v1 = (v_cross - n_post * vn_post) * 0.75 - n_post * (vn_post * ball_cfg.net_post_restitution)
			else:
				v1 = Vector3(v_cross.x * 0.75, v_cross.y * 0.75, -v_cross.z * ball_cfg.net_post_restitution)
			w1 *= 0.60
			p_cross.z = incoming_sign_post * 0.004
			p1 = p_cross + v1 * ((1.0 - t_net) * dt)
			p0 = p_cross
			out_events.net_event = NetEvent.REBOUND_POST
			out_events.net_contact_position = p_cross
		elif abs_x <= post_x + radius:
			var h_net: float = court_cfg.get_net_height_at_x(p_cross.x)
			var clearance: float = (p_cross.y - radius) - h_net
			if clearance > 0.0:
				out_events.crossed_net_clean = true
				out_events.net_clearance_m = clearance
				out_events.net_contact_position = p_cross
			else:
				var incoming_sign: float = 1.0 if p0.z >= 0.0 else -1.0
				var forward_sign: float = -incoming_sign
				var tape_climb_min_y: float = h_net - ball_cfg.net_tape_climb_window
				var tape_bottom_y: float = h_net - court_cfg.net_tape_height

				if p_cross.y >= tape_climb_min_y:
					# Cinta superior: deja pasar la pelota amortiguada (let jugable).
					var denom: float = maxf((h_net + radius) - tape_climb_min_y, 0.001)
					var clip_t: float = clampf((p_cross.y - tape_climb_min_y) / denom, 0.0, 1.0)
					var speed_scale: float = lerpf(
						ball_cfg.net_tape_pass_speed_min_scale,
						ball_cfg.net_tape_pass_speed_max_scale,
						clip_t
					)
					v1 = v_cross * speed_scale
					var pop_up: float = ball_cfg.net_tape_pop_up_speed * (1.0 - clip_t * 0.55)
					v1.y = maxf(v1.y, pop_up)
					if absf(v1.z) < 0.9:
						v1.z = forward_sign * 0.9

					var horiz_dir: Vector3 = Vector3(v1.x, 0.0, v1.z)
					if horiz_dir.length_squared() > 0.001:
						horiz_dir = horiz_dir.normalized()
						w1 = w1 * 0.55 + Vector3.UP.cross(horiz_dir) * (
							ball_cfg.net_tape_topspin_added * (1.0 - clip_t * 0.4)
						)

					p_cross.y = maxf(p_cross.y, h_net + radius * 0.35)
					p_cross.z = forward_sign * 0.003
					p1 = p_cross + v1 * ((1.0 - t_net) * dt)
					p0 = p_cross
					out_events.net_event = NetEvent.TAPE_PASS
					out_events.net_contact_position = p_cross
					out_events.net_clearance_m = clearance
				elif p_cross.y >= tape_bottom_y:
					# Cara frontal de la cinta superior: rebote amortiguado hacia atras.
					v1 = Vector3(
						v_cross.x * 0.72,
						v_cross.y * 0.45,
						-v_cross.z * ball_cfg.net_tape_restitution
					)
					w1 *= 0.45
					p_cross.z = incoming_sign * 0.004
					p1 = p_cross + v1 * ((1.0 - t_net) * dt)
					p0 = p_cross
					out_events.net_event = NetEvent.REBOUND_TAPE
					out_events.net_contact_position = p_cross
				else:
					# Malla de la red: absorbe gran parte de la energia.
					v1 = Vector3(
						v_cross.x * ball_cfg.net_mesh_tangent_damping,
						v_cross.y * ball_cfg.net_mesh_tangent_damping * 0.6,
						-v_cross.z * ball_cfg.net_mesh_restitution
					)
					w1 *= 0.30
					p_cross.z = incoming_sign * 0.004
					p1 = p_cross + v1 * ((1.0 - t_net) * dt)
					p0 = p_cross
					out_events.net_event = NetEvent.REBOUND_MESH
					out_events.net_contact_position = p_cross

	# 3. Colision continua con el suelo (y = radio) con restitucion, friccion y efecto del giro.
	if p1.y <= radius and v1.y <= 0.0:
		var dy: float = p0.y - p1.y
		var t_floor: float = 1.0
		if p0.y > radius and dy > 0.0000001:
			t_floor = clampf((p0.y - radius) / dy, 0.0, 1.0)

		var p_bounce: Vector3 = p0.lerp(p1, t_floor)
		p_bounce.y = radius

		var vy_in: float = absf(v1.y)
		var vy_out: float = vy_in * ball_cfg.bounce_restitution

		var v_horiz: Vector3 = Vector3(v1.x, 0.0, v1.z)
		var r_contact: Vector3 = Vector3(0.0, -radius, 0.0)
		var v_slip: Vector3 = v_horiz + w1.cross(r_contact)
		var slip_speed: float = v_slip.length()

		if slip_speed > 0.0001:
			var slip_dir: Vector3 = v_slip / slip_speed
			# Esfera hueca (I = 2/3 m R^2): impulso sin deslizamiento maximo = 0.4 * |v_slip|
			var transfer_cap: float = minf(ball_cfg.bounce_spin_transfer, 0.40) * slip_speed
			var coulomb_cap: float = ball_cfg.bounce_friction * (1.0 + ball_cfg.bounce_restitution) * vy_in
			var dv_mag: float = minf(transfer_cap, coulomb_cap)
			var impulse_per_mass: Vector3 = -slip_dir * dv_mag
			v_horiz += impulse_per_mass

			var inv_inertia_factor: float = 1.5 / maxf(radius * radius, 0.00001)
			var dw: Vector3 = r_contact.cross(impulse_per_mass) * inv_inertia_factor
			w1 = Vector3(
				w1.x + dw.x,
				w1.y * ball_cfg.bounce_axial_spin_retention,
				w1.z + dw.z
			)
		else:
			w1.y *= ball_cfg.bounce_axial_spin_retention

		state.bounce_count += 1
		out_events.bounced = true
		out_events.bounce_position = Vector3(p_bounce.x, 0.0, p_bounce.z)
		out_events.bounce_impact_speed_y = vy_in
		out_events.bounce_number = state.bounce_count

		var rem_dt_floor: float = (1.0 - t_floor) * dt
		if vy_out < ball_cfg.min_bounce_vertical_speed:
			state.is_grounded = true
			v1 = Vector3(v_horiz.x, 0.0, v_horiz.z)
			p1 = p_bounce + v1 * rem_dt_floor
			p1.y = radius
			w1 = Vector3.UP.cross(v1) / maxf(radius, 0.001)
		else:
			v1 = Vector3(v_horiz.x, vy_out, v_horiz.z)
			p1 = p_bounce + v1 * rem_dt_floor + Vector3(0.0, -0.5 * ball_cfg.gravity * rem_dt_floor * rem_dt_floor, 0.0)
			v1.y -= ball_cfg.gravity * rem_dt_floor
			if p1.y < radius:
				p1.y = radius

	# Limites de seguridad numerica
	var max_v_sq: float = ball_cfg.max_speed * ball_cfg.max_speed
	if v1.length_squared() > max_v_sq:
		v1 = v1.normalized() * ball_cfg.max_speed

	var max_w_sq: float = ball_cfg.max_spin_rad_s * ball_cfg.max_spin_rad_s
	if w1.length_squared() > max_w_sq:
		w1 = w1.normalized() * ball_cfg.max_spin_rad_s

	state.position = p1
	state.velocity = v1
	state.angular_velocity = w1


static func predict_trajectory(
	initial_state: SimState,
	duration_sec: float,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig,
	paddles: Array[PaddleSurface] = [],
	out_result: TrajectoryResult = null,
	max_bounces: int = 3
) -> TrajectoryResult:
	var result: TrajectoryResult = out_result if out_result != null else TrajectoryResult.new()
	result.clear()

	var dt: float = ball_cfg.get_fixed_dt()
	result.step_dt = dt
	var total_steps: int = maxi(int(ceil(duration_sec / dt)), 1)

	var sim: SimState = initial_state.duplicate_state()
	sim.is_active = true
	var initial_bounces: int = sim.bounce_count

	var events: StepEvents = StepEvents.new()
	result.points.push_back(sim.position)
	result.apex_height = sim.position.y

	for step_i: int in range(1, total_steps + 1):
		step_state(sim, dt, ball_cfg, court_cfg, paddles, events)
		result.points.push_back(sim.position)
		result.total_time = float(step_i) * dt
		if sim.position.y > result.apex_height:
			result.apex_height = sim.position.y

		if events.paddle_hit and not result.paddle_hit:
			result.paddle_hit = true
			result.paddle_hit_position = events.paddle_contact_position

		if events.crossed_net_clean and not result.crosses_net:
			result.crosses_net = true
			result.net_crossing_position = events.net_contact_position
			result.net_clearance_m = events.net_clearance_m

		if events.net_event != NetEvent.NONE and result.net_event == NetEvent.NONE:
			result.net_event = events.net_event
			result.net_crossing_position = events.net_contact_position
			if events.net_event == NetEvent.TAPE_PASS:
				result.crosses_net = true
				result.net_clearance_m = events.net_clearance_m

		if events.bounced:
			var rel_bounce: int = sim.bounce_count - initial_bounces
			if rel_bounce == 1 and not result.has_first_bounce:
				result.has_first_bounce = true
				result.first_bounce_position = events.bounce_position
				result.first_bounce_time = result.total_time
				result.first_bounce_step = step_i
				result.first_bounce_zone = court_cfg.classify_bounce_zone(
					events.bounce_position,
					ball_cfg.contact_footprint_radius
				)
			elif rel_bounce == 2 and not result.has_second_bounce:
				result.has_second_bounce = true
				result.second_bounce_position = events.bounce_position
				result.second_bounce_time = result.total_time
				result.second_bounce_step = step_i

			if rel_bounce >= max_bounces:
				break

		if not sim.is_active:
			break

	return result


static func _step_grounded(
	state: SimState,
	dt: float,
	radius: float,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig,
	out_events: StepEvents
) -> void:
	var v_horiz: Vector3 = Vector3(state.velocity.x, 0.0, state.velocity.z)
	var speed: float = v_horiz.length()
	if speed <= ball_cfg.stop_speed_threshold:
		state.velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		state.position.y = radius
		state.is_active = false
		out_events.stopped = true
		return

	var decel: float = ball_cfg.rolling_friction_accel + ball_cfg.drag_k * speed * speed
	var new_speed: float = maxf(speed - decel * dt, 0.0)
	var dir: Vector3 = v_horiz / speed
	var p0: Vector3 = state.position
	var p1: Vector3 = p0 + dir * ((speed + new_speed) * 0.5 * dt)
	p1.y = radius
	var v1: Vector3 = dir * new_speed

	# Si rueda hasta cruzar z = 0 dentro del ancho de la red, rebota contra la parte inferior/poste.
	var crosses_z0: bool = (p0.z > 0.0 and p1.z <= 0.0) or (p0.z < 0.0 and p1.z >= 0.0)
	if crosses_z0 and absf(p1.z - p0.z) > 0.0000001:
		var t_net: float = clampf(-p0.z / (p1.z - p0.z), 0.0, 1.0)
		var x_cross: float = lerpf(p0.x, p1.x, t_net)
		var post_span: float = court_cfg.get_post_half_span() + ball_cfg.net_post_radius + radius
		if absf(x_cross) <= post_span:
			var incoming_sign: float = 1.0 if p0.z >= 0.0 else -1.0
			v1.z = -v1.z * ball_cfg.net_mesh_restitution
			p1.z = incoming_sign * 0.004
			out_events.net_event = NetEvent.REBOUND_MESH
			out_events.net_contact_position = Vector3(x_cross, radius, 0.0)

	state.position = p1
	state.velocity = v1
	state.angular_velocity = Vector3.UP.cross(v1) / maxf(radius, 0.001)
	if v1.length() <= ball_cfg.stop_speed_threshold:
		state.velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		state.is_active = false
		out_events.stopped = true


static func _intersect_segment_paddle(
	p0_world: Vector3,
	p1_world: Vector3,
	ball_radius: float,
	paddle: PaddleSurface
) -> Vector4:
	# Espacio local barrido entre prev_transform (t=0) y curr_transform (t=1).
	var lp0: Vector3 = paddle.prev_transform.affine_inverse() * p0_world
	var lp1: Vector3 = paddle.curr_transform.affine_inverse() * p1_world
	var d: Vector3 = lp1 - lp0

	var hx: float = paddle.half_width + ball_radius
	var hy: float = paddle.half_height + ball_radius
	var hz: float = paddle.half_thickness + ball_radius

	var t_min: float = 0.0
	var t_max: float = 1.0
	var hit_normal: Vector3 = Vector3(0.0, 0.0, 1.0 if lp0.z >= 0.0 else -1.0)

	# Eje X
	if absf(d.x) < 0.0000001:
		if absf(lp0.x) > hx:
			return Vector4(0.0, 0.0, 0.0, -1.0)
	else:
		var inv_dx: float = 1.0 / d.x
		var tx1: float = (-hx - lp0.x) * inv_dx
		var tx2: float = (hx - lp0.x) * inv_dx
		var n_x: float = -1.0 if inv_dx >= 0.0 else 1.0
		if tx1 > tx2:
			var tmp_x: float = tx1
			tx1 = tx2
			tx2 = tmp_x
		if tx1 > t_min:
			t_min = tx1
			hit_normal = Vector3(n_x, 0.0, 0.0)
		t_max = minf(t_max, tx2)
		if t_min > t_max:
			return Vector4(0.0, 0.0, 0.0, -1.0)

	# Eje Y
	if absf(d.y) < 0.0000001:
		if absf(lp0.y) > hy:
			return Vector4(0.0, 0.0, 0.0, -1.0)
	else:
		var inv_dy: float = 1.0 / d.y
		var ty1: float = (-hy - lp0.y) * inv_dy
		var ty2: float = (hy - lp0.y) * inv_dy
		var n_y: float = -1.0 if inv_dy >= 0.0 else 1.0
		if ty1 > ty2:
			var tmp_y: float = ty1
			ty1 = ty2
			ty2 = tmp_y
		if ty1 > t_min:
			t_min = ty1
			hit_normal = Vector3(0.0, n_y, 0.0)
		t_max = minf(t_max, ty2)
		if t_min > t_max:
			return Vector4(0.0, 0.0, 0.0, -1.0)

	# Eje Z (normal principal de la cara de la pala)
	if absf(d.z) < 0.0000001:
		if absf(lp0.z) > hz:
			return Vector4(0.0, 0.0, 0.0, -1.0)
	else:
		var inv_dz: float = 1.0 / d.z
		var tz1: float = (-hz - lp0.z) * inv_dz
		var tz2: float = (hz - lp0.z) * inv_dz
		var n_z: float = -1.0 if inv_dz >= 0.0 else 1.0
		if tz1 > tz2:
			var tmp_z: float = tz1
			tz1 = tz2
			tz2 = tmp_z
		if tz1 > t_min:
			t_min = tz1
			hit_normal = Vector3(0.0, 0.0, n_z)
		t_max = minf(t_max, tz2)
		if t_min > t_max:
			return Vector4(0.0, 0.0, 0.0, -1.0)

	# Comprobacion ovalada de la cara de la pala en el instante de entrada.
	var hit_local: Vector3 = lp0 + d * t_min
	var nx_ratio: float = hit_local.x / maxf(hx, 0.001)
	var ny_ratio: float = hit_local.y / maxf(hy, 0.001)
	if (nx_ratio * nx_ratio + ny_ratio * ny_ratio) > 1.18:
		return Vector4(0.0, 0.0, 0.0, -1.0)

	return Vector4(hit_normal.x, hit_normal.y, hit_normal.z, t_min)
