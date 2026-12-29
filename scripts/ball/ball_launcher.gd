class_name BallLauncher
extends RefCounted
## Generador determinista de lanzamientos de prueba para verificar en Fase 2:
## arrastre, efecto Magnus (topspin, slice, lateral), bote con giro, cinta amortiguada,
## choque con malla de red y deteccion continua contra pala fina a alta velocidad.

enum Preset {
	DRIVE_TOPSPIN = 0,
	SLICE_BACKSPIN = 1,
	DINK_KITCHEN = 2,
	HIGH_LOB = 3,
	NET_TAPE_LET = 4,
	NET_MESH_HIT = 5,
	MAGNUS_SIDESPIN = 6,
	PADDLE_CCD_SMASH = 7,
}


class LaunchSpec extends RefCounted:
	var label: String = ""
	var start_position: Vector3 = Vector3.ZERO
	var initial_velocity: Vector3 = Vector3.ZERO
	var initial_spin: Vector3 = Vector3.ZERO
	var requires_test_paddle: bool = false


static func build_preset(
	preset: Preset,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig
) -> LaunchSpec:
	var spec: LaunchSpec = LaunchSpec.new()
	match preset:
		Preset.DRIVE_TOPSPIN:
			spec.label = "Drive Liftado"
			spec.start_position = Vector3(-1.35, 0.92, 6.25)
			spec.initial_velocity = Vector3(0.95, 2.55, -19.2)
			spec.initial_spin = _topspin_vector(spec.initial_velocity, 155.0)

		Preset.SLICE_BACKSPIN:
			spec.label = "Cortado (Backspin)"
			spec.start_position = Vector3(1.40, 0.95, 6.10)
			spec.initial_velocity = Vector3(-1.05, 2.18, -14.4)
			spec.initial_spin = _topspin_vector(spec.initial_velocity, -155.0)

		Preset.DINK_KITCHEN:
			spec.label = "Dink a Cocina"
			spec.start_position = Vector3(-0.95, 0.62, 2.22)
			spec.initial_velocity = Vector3(0.92, 3.22, -4.65)
			spec.initial_spin = _topspin_vector(spec.initial_velocity, 32.0)

		Preset.HIGH_LOB:
			spec.label = "Globo Profundo"
			spec.start_position = Vector3(0.80, 0.68, 2.30)
			spec.initial_velocity = Vector3(-0.55, 8.85, -7.75)
			spec.initial_spin = _topspin_vector(spec.initial_velocity, 45.0)

		Preset.NET_TAPE_LET:
			spec.label = "Cinta Red (Amortiguada)"
			spec.start_position = Vector3(0.22, 0.88, 5.40)
			var base_vx: float = -0.30
			var base_vz: float = -15.5
			var spin_let: Vector3 = _topspin_vector(Vector3(base_vx, 0.0, base_vz), 65.0)
			var tuned_vy: float = _solve_vy_for_net_height(
				spec.start_position,
				base_vx,
				base_vz,
				spin_let,
				court_cfg.net_height_center + 0.008,
				ball_cfg,
				court_cfg
			)
			spec.initial_velocity = Vector3(base_vx, tuned_vy, base_vz)
			spec.initial_spin = spin_let

		Preset.NET_MESH_HIT:
			spec.label = "Choque Malla Red"
			spec.start_position = Vector3(-0.60, 0.82, 4.80)
			spec.initial_velocity = Vector3(0.25, 0.45, -24.0)
			spec.initial_spin = _topspin_vector(spec.initial_velocity, 80.0)

		Preset.MAGNUS_SIDESPIN:
			spec.label = "Curva Magnus Lateral"
			spec.start_position = Vector3(2.05, 0.96, 6.20)
			spec.initial_velocity = Vector3(-0.25, 3.30, -16.8)
			spec.initial_spin = Vector3(0.0, 180.0, -95.0)

		Preset.PADDLE_CCD_SMASH:
			spec.label = "Smash 35 m/s vs Pala CCD"
			spec.start_position = Vector3(0.0, 1.55, 2.25)
			var target_paddle_pos: Vector3 = Vector3(0.0, 1.06, -2.45)
			var dir_to_paddle: Vector3 = (target_paddle_pos - spec.start_position).normalized()
			spec.initial_velocity = dir_to_paddle * 35.0
			spec.initial_spin = _topspin_vector(spec.initial_velocity, 90.0)
			spec.requires_test_paddle = true

	return spec


static func _topspin_vector(velocity: Vector3, topspin_rad_s: float) -> Vector3:
	var horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if horiz.length_squared() < 0.0001:
		return Vector3.ZERO
	return Vector3.UP.cross(horiz.normalized()) * topspin_rad_s


static func _solve_vy_for_net_height(
	start_pos: Vector3,
	vx: float,
	vz: float,
	spin: Vector3,
	desired_y_at_net: float,
	ball_cfg: BallConfig,
	court_cfg: CourtConfig
) -> float:
	var low_vy: float = 0.2
	var high_vy: float = 5.5
	var dt: float = ball_cfg.get_fixed_dt()
	var empty_paddles: Array[BallPhysics.PaddleSurface] = []
	var events: BallPhysics.StepEvents = BallPhysics.StepEvents.new()
	var state: BallPhysics.SimState = BallPhysics.SimState.new()

	for _iter: int in range(14):
		var mid_vy: float = (low_vy + high_vy) * 0.5
		state.reset(start_pos, Vector3(vx, mid_vy, vz), spin, true)
		var reached_y: float = -1.0
		var prev_pos: Vector3 = start_pos

		for _step: int in range(180):
			# Evalua vuelo libre hasta z = 0 usando la aceleracion exacta del integrador.
			var a1: Vector3 = BallPhysics.compute_air_acceleration(state.velocity, state.angular_velocity, ball_cfg)
			var v_mid: Vector3 = state.velocity + (0.5 * dt) * a1
			var half_decay: float = exp(-0.5 * ball_cfg.spin_decay_air * dt)
			var w_mid: Vector3 = state.angular_velocity * half_decay
			var a2: Vector3 = BallPhysics.compute_air_acceleration(v_mid, w_mid, ball_cfg)
			var next_pos: Vector3 = prev_pos + dt * v_mid
			state.velocity += dt * a2
			state.angular_velocity *= (half_decay * half_decay)

			if prev_pos.z > 0.0 and next_pos.z <= 0.0:
				var t: float = clampf(-prev_pos.z / (next_pos.z - prev_pos.z), 0.0, 1.0)
				reached_y = lerpf(prev_pos.y, next_pos.y, t)
				break
			prev_pos = next_pos
			if prev_pos.y <= ball_cfg.get_radius():
				reached_y = 0.0
				break

		if reached_y < desired_y_at_net:
			low_vy = mid_vy
		else:
			high_vy = mid_vy

	# Verificacion de limpieza (evita warning de variable no usada si court_cfg/events cambian)
	if court_cfg == null or events == null or empty_paddles.size() < 0:
		return 2.0
	return (low_vy + high_vy) * 0.5
