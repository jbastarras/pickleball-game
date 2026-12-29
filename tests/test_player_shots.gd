extends SceneTree
## Pruebas automaticas headless de Fase 3 para verificar:
## - Escalado de PlayerStats (1..100)
## - Resolucion contextual de golpes (Drive, Drop, Dink, Volea, Globo, Smash, Cortado, Erne, ATP)
## - Solucionador balistico RK2 compensando gravedad, arrastre y Magnus contra predict_trajectory()
## - Evaluacion de calidad (timing, posicion, equilibrio) y dispersion determinista
## - Simulacion logica de peloteo continuo (>= 10 intercambios)

var _failures: int = 0
var _assertions: int = 0


func _init() -> void:
	var ball_cfg: BallConfig = load("res://resources/BallConfig.tres") as BallConfig
	var court_cfg: CourtConfig = load("res://resources/court_config.tres") as CourtConfig
	var stats: PlayerStats = load("res://resources/default_player_stats.tres") as PlayerStats

	_assert_true(ball_cfg != null, "BallConfig.tres debe cargar correctamente")
	_assert_true(court_cfg != null, "court_config.tres debe cargar correctamente")
	_assert_true(stats != null, "default_player_stats.tres debe cargar correctamente")

	if ball_cfg != null and court_cfg != null and stats != null:
		_test_player_stats_ranges()
		_test_contextual_shot_resolution(ball_cfg, court_cfg)
		_test_ballistic_solver_all_shots(stats, ball_cfg, court_cfg)
		_test_quality_and_deterministic_dispersion(ball_cfg, court_cfg)
		_test_simulated_rally_ten_exchanges(stats, ball_cfg, court_cfg)

	if _failures == 0:
		print("[PASS] Fase 3 PlayerShots: %d aserciones superadas sin errores." % _assertions)
		quit(0)
	else:
		printerr("[FAIL] Fase 3 PlayerShots: %d fallos de %d aserciones." % [_failures, _assertions])
		quit(1)


func _test_player_stats_ranges() -> void:
	var low_stats: PlayerStats = PlayerStats.new()
	low_stats.power = 1
	low_stats.control = 1
	low_stats.speed = 1
	low_stats.reflexes = 1
	low_stats.stamina = 1
	low_stats.spin = 1

	var high_stats: PlayerStats = PlayerStats.new()
	high_stats.power = 100
	high_stats.control = 100
	high_stats.speed = 100
	high_stats.reflexes = 100
	high_stats.stamina = 100
	high_stats.spin = 100

	_assert_true(high_stats.get_max_run_speed() > low_stats.get_max_run_speed() + 1.5, "Mayor velocidad debe aumentar rapidez maxima")
	_assert_true(high_stats.get_max_lunge_reach() > low_stats.get_max_lunge_reach(), "Mayores reflejos deben aumentar alcance de estirada")
	_assert_true(high_stats.get_recovery_duration() < low_stats.get_recovery_duration(), "Mayores reflejos deben reducir tiempo de recuperacion")
	_assert_true(high_stats.get_power_scale() > low_stats.get_power_scale(), "Mayor potencia debe escalar velocidad de salida")
	_assert_true(high_stats.get_spin_scale() > low_stats.get_spin_scale(), "Mayor efecto debe escalar giro")
	_assert_true(high_stats.get_dispersion_scale() < low_stats.get_dispersion_scale(), "Mayor control debe reducir dispersion")
	_assert_true(high_stats.get_stamina_drain_scale() < low_stats.get_stamina_drain_scale(), "Mayor resistencia debe reducir gasto de energia")


func _test_contextual_shot_resolution(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	# 1. Drive con bola alta -> Smash contextual.
	var s_smash: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.DRIVE,
		Vector3(0.0, 0.0, 2.8),
		Vector3(0.0, 1.72, 2.4),
		Vector3(0.5, 0.0, -4.5),
		0,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_smash == ShotSystem.ShotType.SMASH, "Pulsar DRIVE con bola alta debe resolver a SMASH")

	# 2. Drive sin bote cerca de cocina -> Volea.
	var s_volley: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.DRIVE,
		Vector3(0.0, 0.0, 2.5),
		Vector3(0.2, 0.95, 2.2),
		Vector3(-0.8, 0.0, -4.0),
		0,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_volley == ShotSystem.ShotType.VOLLEY, "Pulsar DRIVE cerca de red sin bote debe resolver a VOLLEY")

	# 3. Drive tras bote en fondo -> Drive.
	var s_drive: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.DRIVE,
		Vector3(0.0, 0.0, 6.0),
		Vector3(0.0, 0.72, 5.6),
		Vector3(1.2, 0.0, -5.0),
		1,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_drive == ShotSystem.ShotType.DRIVE, "Pulsar DRIVE desde fondo tras bote debe resolver a DRIVE")

	# 4. Soft cerca de cocina -> Dink; desde fondo -> Drop.
	var s_dink: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.SOFT,
		Vector3(0.0, 0.0, 2.4),
		Vector3(0.0, 0.55, 2.0),
		Vector3(0.5, 0.0, -1.2),
		1,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_dink == ShotSystem.ShotType.DINK, "Pulsar SOFT junto a cocina debe resolver a DINK")

	var s_drop: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.SOFT,
		Vector3(0.0, 0.0, 5.9),
		Vector3(0.0, 0.65, 5.5),
		Vector3(0.0, 0.0, -1.5),
		1,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_drop == ShotSystem.ShotType.DROP, "Pulsar SOFT desde el fondo debe resolver a DROP")

	# 5. Erne fuera de linea lateral junto a cocina sin bote.
	var s_erne: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.DRIVE,
		Vector3(3.35, 0.0, 1.5),
		Vector3(3.25, 1.05, 1.2),
		Vector3(-1.0, 0.0, -2.5),
		0,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_erne == ShotSystem.ShotType.ERNE, "Volea fuera de banda junto a cocina debe resolver a ERNE")

	# 6. ATP muy abierto y bajo rodeando el poste (post_x ~ 3.51 m).
	var s_atp: ShotSystem.ShotType = ShotSystem.resolve_contextual_shot(
		ShotSystem.ShotIntent.DRIVE,
		Vector3(3.85, 0.0, 1.6),
		Vector3(4.10, 0.55, 1.2),
		Vector3(2.90, 0.0, -1.8),
		1,
		court_cfg,
		ball_cfg
	)
	_assert_true(s_atp == ShotSystem.ShotType.ATP, "Tiro abierto bajo por fuera del poste debe resolver a ATP")


func _test_ballistic_solver_all_shots(stats: PlayerStats, ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var cases: Array[Dictionary] = [
		{
			"name": "DRIVE",
			"type": ShotSystem.ShotType.DRIVE,
			"start": Vector3(0.4, 0.80, 5.6),
			"target": Vector3(-1.2, 0.0, -4.8),
			"spin": Vector3(-150.0, 0.0, 0.0),
			"power": 0.82,
		},
		{
			"name": "DROP",
			"type": ShotSystem.ShotType.DROP,
			"start": Vector3(-0.6, 0.72, 5.8),
			"target": Vector3(0.8, 0.0, -1.55),
			"spin": Vector3(-45.0, 0.0, 0.0),
			"power": 0.65,
		},
		{
			"name": "DINK",
			"type": ShotSystem.ShotType.DINK,
			"start": Vector3(0.8, 0.52, 2.2),
			"target": Vector3(-0.9, 0.0, -1.35),
			"spin": Vector3(-22.0, 0.0, 0.0),
			"power": 0.55,
		},
		{
			"name": "LOB",
			"type": ShotSystem.ShotType.LOB,
			"start": Vector3(0.0, 0.68, 2.5),
			"target": Vector3(0.6, 0.0, -5.6),
			"spin": Vector3(-35.0, 0.0, 0.0),
			"power": 0.85,
		},
		{
			"name": "SLICE",
			"type": ShotSystem.ShotType.SLICE,
			"start": Vector3(-0.9, 0.85, 5.1),
			"target": Vector3(1.1, 0.0, -4.3),
			"spin": Vector3(140.0, 0.0, 0.0),
			"power": 0.76,
		},
		{
			"name": "SMASH",
			"type": ShotSystem.ShotType.SMASH,
			"start": Vector3(0.2, 2.15, 2.3),
			"target": Vector3(-1.4, 0.0, -4.4),
			"spin": Vector3(-90.0, 0.0, 0.0),
			"power": 0.96,
		},
		{
			"name": "SERVE",
			"type": ShotSystem.ShotType.SERVE,
			"start": Vector3(1.4, 0.78, 6.85),
			"target": Vector3(-1.5, 0.0, -4.9),
			"spin": Vector3(-105.0, 0.0, 0.0),
			"power": 0.78,
		},
	]

	for c: Dictionary in cases:
		var start_pos: Vector3 = c["start"]
		var target_pos: Vector3 = c["target"]
		var spin_vec: Vector3 = c["spin"]
		var shot_type: ShotSystem.ShotType = c["type"]
		var power: float = c["power"]

		var solved: Vector4 = ShotSystem.solve_launch_velocity(
			start_pos,
			target_pos,
			spin_vec,
			shot_type,
			power,
			stats,
			ball_cfg,
			court_cfg
		)
		var v0: Vector3 = Vector3(solved.x, solved.y, solved.z)
		var sim_st: BallPhysics.SimState = BallPhysics.SimState.new()
		sim_st.reset(start_pos, v0, spin_vec, true)
		var pred: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(sim_st, 3.0, ball_cfg, court_cfg)

		_assert_true(pred.crosses_net, "%s debe cruzar la red" % c["name"])
		_assert_true(
			pred.net_event != BallPhysics.NetEvent.REBOUND_MESH,
			"%s no debe chocar contra la malla de la red" % c["name"]
		)
		_assert_true(pred.has_first_bounce, "%s debe producir primer bote" % c["name"])
		if pred.has_first_bounce:
			var err_xz: float = Vector2(
				pred.first_bounce_position.x - target_pos.x,
				pred.first_bounce_position.z - target_pos.z
			).length()
			_assert_true(
				err_xz < 0.38,
				"%s debe botar cerca del objetivo (error=%.3f m)" % [c["name"], err_xz]
			)


func _test_quality_and_deterministic_dispersion(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var low_ctrl: PlayerStats = PlayerStats.new()
	low_ctrl.control = 20

	var high_ctrl: PlayerStats = PlayerStats.new()
	high_ctrl.control = 98

	var aim: Vector3 = Vector3(0.8, 0.0, -4.5)
	var p_pos: Vector3 = Vector3(0.0, 0.0, 5.5)

	# Golpe perfecto (quieto, delante ideal +0.40 m, distancia dulce 0.58 m).
	var perfect_res: ShotSystem.ShotResult = ShotSystem.build_shot(
		ShotSystem.ShotIntent.DRIVE,
		p_pos,
		Vector3.ZERO,
		1.0,
		true,
		false,
		1.0,
		Vector3(0.58, 0.80, 5.10),
		aim,
		1,
		0.80,
		42,
		high_ctrl,
		ball_cfg,
		court_cfg
	)

	# Golpe tarde, corriendo rapido, estirandose y con poca energia.
	var late_res: ShotSystem.ShotResult = ShotSystem.build_shot(
		ShotSystem.ShotIntent.DRIVE,
		p_pos,
		Vector3(4.5, 0.0, 2.0),
		1.0,
		true,
		true,
		0.12,
		Vector3(1.10, 0.50, 6.25),
		aim,
		1,
		0.80,
		42,
		low_ctrl,
		ball_cfg,
		court_cfg
	)

	_assert_true(perfect_res.timing_grade == ShotSystem.TimingGrade.PERFECT, "Contacto en zona dulce debe ser PERFECT")
	_assert_true(late_res.timing_grade == ShotSystem.TimingGrade.LATE, "Contacto retrasado debe ser LATE")
	_assert_true(perfect_res.total_quality > late_res.total_quality + 0.30, "PERFECT debe superar ampliamente en calidad a LATE")

	var err_perfect: float = Vector2(
		perfect_res.final_target.x - perfect_res.intended_target.x,
		perfect_res.final_target.z - perfect_res.intended_target.z
	).length()
	var err_late: float = Vector2(
		late_res.final_target.x - late_res.intended_target.x,
		late_res.final_target.z - late_res.intended_target.z
	).length()
	_assert_true(err_perfect < err_late, "Menor calidad y control deben generar mayor dispersion")

	# Determinismo con misma semilla.
	var repeat_res: ShotSystem.ShotResult = ShotSystem.build_shot(
		ShotSystem.ShotIntent.DRIVE,
		p_pos,
		Vector3(4.5, 0.0, 2.0),
		1.0,
		true,
		true,
		0.12,
		Vector3(1.10, 0.50, 6.25),
		aim,
		1,
		0.80,
		42,
		low_ctrl,
		ball_cfg,
		court_cfg
	)
	_assert_near(late_res.final_target.x, repeat_res.final_target.x, 0.0001, "Dispersion X determinista con misma semilla")
	_assert_near(late_res.final_target.z, repeat_res.final_target.z, 0.0001, "Dispersion Z determinista con misma semilla")


func _test_simulated_rally_ten_exchanges(stats: PlayerStats, ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	# Simula 10 intercambios completos Lanzapelotas <-> Jugador usando solve_launch_velocity y predict_trajectory.
	var machine_stats: PlayerStats = PlayerStats.new()
	machine_stats.control = 96
	machine_stats.power = 76
	machine_stats.spin = 74

	var ball_origin: Vector3 = Vector3(0.0, 0.92, -5.7)
	var exchanges: int = 0

	for idx: int in range(10):
		# Tiro de la maquina hacia campo Sur.
		var south_target: Vector3 = Vector3(sin(float(idx) * 1.1) * 1.6, 0.0, 4.4)
		var m_spin: Vector3 = Vector3(85.0, 0.0, 0.0)
		var m_solved: Vector4 = ShotSystem.solve_launch_velocity(
			ball_origin,
			south_target,
			m_spin,
			ShotSystem.ShotType.DRIVE,
			0.75,
			machine_stats,
			ball_cfg,
			court_cfg
		)
		var m_state: BallPhysics.SimState = BallPhysics.SimState.new()
		m_state.reset(ball_origin, Vector3(m_solved.x, m_solved.y, m_solved.z), m_spin, true)
		var m_pred: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(m_state, 3.0, ball_cfg, court_cfg)

		_assert_true(m_pred.crosses_net and m_pred.has_first_bounce, "Envio %d de maquina debe cruzar y botar" % idx)
		if not m_pred.has_first_bounce:
			break
		_assert_true(court_cfg.is_footprint_in_bounds(m_pred.first_bounce_position, ball_cfg.get_radius()), "Envio %d debe botar dentro" % idx)

		# Jugador se posiciona detras del bote y ejecuta devolucion contextual (DRIVE o SOFT).
		var strike_pos: Vector3 = Vector3(
			m_pred.first_bounce_position.x,
			0.72,
			minf(m_pred.first_bounce_position.z + 0.45, 6.2)
		)
		var player_pos: Vector3 = Vector3(strike_pos.x - 0.50, 0.0, strike_pos.z + 0.40)
		var intent: ShotSystem.ShotIntent = ShotSystem.ShotIntent.SOFT if (idx % 3 == 0) else ShotSystem.ShotIntent.DRIVE
		var north_aim: Vector3 = Vector3(-sin(float(idx) * 0.9) * 1.4, 0.0, -4.1)

		var p_shot: ShotSystem.ShotResult = ShotSystem.build_shot(
			intent,
			player_pos,
			Vector3.ZERO,
			1.0,
			true,
			false,
			1.0,
			strike_pos,
			north_aim,
			1,
			0.80,
			100 + idx,
			stats,
			ball_cfg,
			court_cfg
		)

		var p_state: BallPhysics.SimState = BallPhysics.SimState.new()
		p_state.reset(strike_pos, p_shot.launch_velocity, p_shot.launch_spin, true)
		var p_pred: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(p_state, 3.0, ball_cfg, court_cfg)

		_assert_true(p_pred.crosses_net and p_pred.has_first_bounce, "Devolucion %d del jugador debe cruzar y botar" % idx)
		if not p_pred.has_first_bounce:
			break
		_assert_true(court_cfg.is_footprint_in_bounds(p_pred.first_bounce_position, ball_cfg.get_radius()), "Devolucion %d debe botar dentro" % idx)

		ball_origin = Vector3(p_pred.first_bounce_position.x, 0.68, minf(p_pred.first_bounce_position.z - 0.35, -0.5))
		exchanges += 1

	_assert_true(exchanges == 10, "Debe completarse un peloteo continuo de 10 intercambios (logrados=%d)" % exchanges)


func _assert_true(cond: bool, msg: String) -> void:
	_assertions += 1
	if not cond:
		_failures += 1
		printerr("  [ASSERT FAIL] %s" % msg)


func _assert_near(a: float, b: float, tol: float, msg: String) -> void:
	_assertions += 1
	if absf(a - b) > tol:
		_failures += 1
		printerr("  [ASSERT FAIL] %s (esperado=%.6f, obtenido=%.6f, tol=%.6f)" % [msg, b, a, tol])
