extends SceneTree
## Pruebas automaticas headless de Fase 2 para verificar determinismo a 120 Hz,
## coincidencia exacta de predict_trajectory(), arrastre, Magnus, bote con giro,
## colision con red/cinta, deteccion continua con pala y huella circular en lineas.

var _failures: int = 0
var _assertions: int = 0


func _init() -> void:
	var ball_cfg: BallConfig = load("res://resources/BallConfig.tres") as BallConfig
	var court_cfg: CourtConfig = load("res://resources/court_config.tres") as CourtConfig

	_assert_true(ball_cfg != null, "BallConfig.tres debe cargar correctamente")
	_assert_true(court_cfg != null, "court_config.tres debe cargar correctamente")

	if ball_cfg != null and court_cfg != null:
		_test_default_spec_parameters(ball_cfg)
		_test_drag_reduces_range(ball_cfg, court_cfg)
		_test_magnus_topspin_backspin_sidespin(ball_cfg, court_cfg)
		_test_bounce_restitution_and_spin(ball_cfg, court_cfg)
		_test_net_tape_and_mesh_ccd(ball_cfg, court_cfg)
		_test_paddle_ccd_no_tunneling(ball_cfg, court_cfg)
		_test_circular_footprint_lines(ball_cfg, court_cfg)
		_test_prediction_matches_real_across_all_presets(ball_cfg, court_cfg)

	if _failures == 0:
		print("[PASS] Fase 2 BallPhysics: %d aserciones superadas sin errores." % _assertions)
		quit(0)
	else:
		printerr("[FAIL] Fase 2 BallPhysics: %d fallos de %d aserciones." % [_failures, _assertions])
		quit(1)


func _test_default_spec_parameters(ball_cfg: BallConfig) -> void:
	_assert_near(ball_cfg.diameter, 0.074, 0.0001, "Diametro reglamentario 0.074 m")
	_assert_near(ball_cfg.mass, 0.025, 0.0001, "Masa reglamentaria 0.025 kg")
	_assert_near(ball_cfg.gravity, 9.81, 0.001, "Gravedad 9.81 m/s^2")
	_assert_near(ball_cfg.drag_k, 0.046, 0.0001, "Coeficiente de arrastre inicial 0.046")
	_assert_near(ball_cfg.bounce_restitution, 0.64, 0.0001, "Restitucion vertical 0.64")


func _test_drag_reduces_range(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var no_drag_cfg: BallConfig = ball_cfg.duplicate() as BallConfig
	no_drag_cfg.drag_k = 0.0

	var s_drag: BallPhysics.SimState = BallPhysics.SimState.new()
	s_drag.reset(Vector3(0.0, 1.0, 6.0), Vector3(0.0, 3.5, -18.0), Vector3.ZERO, true)
	var pred_drag: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(s_drag, 2.5, ball_cfg, court_cfg)

	var s_vac: BallPhysics.SimState = BallPhysics.SimState.new()
	s_vac.reset(Vector3(0.0, 1.0, 6.0), Vector3(0.0, 3.5, -18.0), Vector3.ZERO, true)
	var pred_vac: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(s_vac, 2.5, no_drag_cfg, court_cfg)

	_assert_true(pred_drag.has_first_bounce and pred_vac.has_first_bounce, "Ambos tiros deben botar")
	var dist_drag: float = 6.0 - pred_drag.first_bounce_position.z
	var dist_vac: float = 6.0 - pred_vac.first_bounce_position.z
	_assert_true(dist_drag < dist_vac - 1.0, "El arrastre cuadratico debe acortar el alcance respecto al vacio")


func _test_magnus_topspin_backspin_sidespin(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var start: Vector3 = Vector3(0.0, 1.05, 6.0)
	var vel: Vector3 = Vector3(0.0, 3.2, -16.5)
	var topspin: Vector3 = Vector3(-160.0, 0.0, 0.0)
	var backspin: Vector3 = Vector3(160.0, 0.0, 0.0)
	var sidespin: Vector3 = Vector3(0.0, 160.0, 0.0)

	var st_flat: BallPhysics.SimState = BallPhysics.SimState.new()
	st_flat.reset(start, vel, Vector3.ZERO, true)
	var p_flat: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st_flat, 2.5, ball_cfg, court_cfg)

	var st_top: BallPhysics.SimState = BallPhysics.SimState.new()
	st_top.reset(start, vel, topspin, true)
	var p_top: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st_top, 2.5, ball_cfg, court_cfg)

	var st_back: BallPhysics.SimState = BallPhysics.SimState.new()
	st_back.reset(start, vel, backspin, true)
	var p_back: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st_back, 2.5, ball_cfg, court_cfg)

	var st_side: BallPhysics.SimState = BallPhysics.SimState.new()
	st_side.reset(start, vel, sidespin, true)
	var p_side: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st_side, 2.5, ball_cfg, court_cfg)

	# Avanzando hacia -Z, menor z significa mayor distancia recorrida.
	_assert_true(
		p_top.first_bounce_position.z > p_flat.first_bounce_position.z + 0.35,
		"El topspin debe hacer caer la pelota antes por efecto Magnus descendente"
	)
	_assert_true(
		p_back.first_bounce_position.z < p_flat.first_bounce_position.z - 0.35,
		"El backspin debe sostener la pelota mas lejos por sustentacion Magnus"
	)
	_assert_true(
		absf(p_side.first_bounce_position.x) > 0.25,
		"El giro lateral debe curvar horizontalmente la trayectoria"
	)


func _test_bounce_restitution_and_spin(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var dt: float = ball_cfg.get_fixed_dt()
	var paddles: Array[BallPhysics.PaddleSurface] = []
	var ev: BallPhysics.StepEvents = BallPhysics.StepEvents.new()

	# Bote vertical puro desde muy cerca del suelo para aislar restitucion vertical 0.64.
	var r: float = ball_cfg.get_radius()
	var st_drop: BallPhysics.SimState = BallPhysics.SimState.new()
	st_drop.reset(Vector3(0.0, r + 0.01, 3.0), Vector3(0.0, -5.0, 0.0), Vector3.ZERO, true)
	BallPhysics.step_state(st_drop, dt, ball_cfg, court_cfg, paddles, ev)
	_assert_true(ev.bounced, "La caida vertical inmediata debe detectar bote")
	_assert_near(st_drop.velocity.y / ev.bounce_impact_speed_y, ball_cfg.bounce_restitution, 0.02, "Restitucion vertical ~0.64")

	# Comparacion de velocidad horizontal post-bote entre topspin fuerte y backspin fuerte.
	var st_top_b: BallPhysics.SimState = BallPhysics.SimState.new()
	st_top_b.reset(Vector3(0.0, r + 0.01, 3.0), Vector3(0.0, -4.5, -8.0), Vector3(-280.0, 0.0, 0.0), true)
	BallPhysics.step_state(st_top_b, dt, ball_cfg, court_cfg, paddles, ev)

	var st_back_b: BallPhysics.SimState = BallPhysics.SimState.new()
	st_back_b.reset(Vector3(0.0, r + 0.01, 3.0), Vector3(0.0, -4.5, -8.0), Vector3(280.0, 0.0, 0.0), true)
	BallPhysics.step_state(st_back_b, dt, ball_cfg, court_cfg, paddles, ev)

	_assert_true(
		absf(st_top_b.velocity.z) > absf(st_back_b.velocity.z) + 0.8,
		"El bote con topspin debe salir mas rapido horizontalmente que el bote con cortado"
	)


func _test_net_tape_and_mesh_ccd(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	# 1. Cinta amortiguada (let)
	var tape_spec: BallLauncher.LaunchSpec = BallLauncher.build_preset(
		BallLauncher.Preset.NET_TAPE_LET,
		ball_cfg,
		court_cfg
	)
	var st_tape: BallPhysics.SimState = BallPhysics.SimState.new()
	st_tape.reset(tape_spec.start_position, tape_spec.initial_velocity, tape_spec.initial_spin, true)
	var pred_tape: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st_tape, 3.0, ball_cfg, court_cfg)
	_assert_true(pred_tape.net_event == BallPhysics.NetEvent.TAPE_PASS, "El tiro a la cinta debe registrar TAPE_PASS")
	_assert_true(pred_tape.has_first_bounce and pred_tape.first_bounce_position.z < 0.0, "La pelota amortiguada por la cinta debe pasar al campo norte")

	# 2. Disparo ultrarrapido (38 m/s) directo a la malla: no debe atravesar z = 0.
	var st_fast_net: BallPhysics.SimState = BallPhysics.SimState.new()
	st_fast_net.reset(Vector3(0.0, 0.45, 1.5), Vector3(0.0, 0.0, -38.0), Vector3.ZERO, true)
	var pred_net: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st_fast_net, 1.2, ball_cfg, court_cfg)
	_assert_true(pred_net.net_event == BallPhysics.NetEvent.REBOUND_MESH, "Tiro rapido a malla debe chocar con REBOUND_MESH")
	for pt: Vector3 in pred_net.points:
		if pt.z < -0.001:
			_assert_true(false, "La pelota nunca debe atravesar el plano z = 0 al chocar con la malla")
			break


func _test_paddle_ccd_no_tunneling(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var paddle: BallPhysics.PaddleSurface = BallPhysics.PaddleSurface.new()
	paddle.owner_id = 1
	paddle.enabled = true
	paddle.half_thickness = 0.008
	paddle.set_static_transform(Transform3D(Basis.IDENTITY, Vector3(0.0, 1.06, -2.45)))
	var paddles: Array[BallPhysics.PaddleSurface] = [paddle]

	var spec: BallLauncher.LaunchSpec = BallLauncher.build_preset(
		BallLauncher.Preset.PADDLE_CCD_SMASH,
		ball_cfg,
		court_cfg
	)
	var st: BallPhysics.SimState = BallPhysics.SimState.new()
	st.reset(spec.start_position, spec.initial_velocity, spec.initial_spin, true)
	var pred: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(st, 2.0, ball_cfg, court_cfg, paddles)

	_assert_true(pred.paddle_hit, "Smash a 35 m/s debe impactar por CCD contra pala de 16 mm sin atravesarla")
	_assert_true(pred.has_first_bounce and pred.first_bounce_position.z > -2.45, "Tras impactar la pala debe rebotar en sentido +Z")


func _test_circular_footprint_lines(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var r_fp: float = ball_cfg.contact_footprint_radius
	var hw: float = court_cfg.get_half_width()

	# Centro 1.5 cm fuera de la linea lateral (pero dentro del radio de huella 2.4 cm) -> BUENA (boundary_line).
	var grazing_pt: Vector3 = Vector3(hw + 0.015, 0.0, 3.5)
	_assert_true(court_cfg.is_footprint_in_bounds(grazing_pt, r_fp), "Huella circular que toca linea exterior es buena")
	_assert_true(court_cfg.classify_bounce_zone(grazing_pt, r_fp) == &"boundary_line", "Debe clasificarse como boundary_line")

	# Centro 3.5 cm fuera de la linea lateral -> FUERA.
	var out_pt: Vector3 = Vector3(hw + 0.035, 0.0, 3.5)
	_assert_true(not court_cfg.is_footprint_in_bounds(out_pt, r_fp), "Huella circular fuera de los 2.4 cm es fuera")
	_assert_true(court_cfg.classify_bounce_zone(out_pt, r_fp) == &"out", "Debe clasificarse como out")

	# Huella rozando el borde exterior de la linea de cocina (2.13 + 0.012 m) -> toca linea cocina.
	var kitchen_graze: Vector3 = Vector3(1.0, 0.0, court_cfg.kitchen_depth + 0.012)
	_assert_true(
		court_cfg.is_footprint_touching_kitchen(kitchen_graze, r_fp),
		"Huella que pisa la linea de cocina cuenta como cocina"
	)


func _test_prediction_matches_real_across_all_presets(ball_cfg: BallConfig, court_cfg: CourtConfig) -> void:
	var dt: float = ball_cfg.get_fixed_dt()
	var ev: BallPhysics.StepEvents = BallPhysics.StepEvents.new()

	var paddle: BallPhysics.PaddleSurface = BallPhysics.PaddleSurface.new()
	paddle.owner_id = 99
	paddle.half_width = 0.10
	paddle.half_height = 0.135
	paddle.half_thickness = 0.008
	paddle.restitution = 0.76
	paddle.set_static_transform(
		Transform3D(Basis.from_euler(Vector3(deg_to_rad(10.0), 0.0, 0.0)), Vector3(0.0, 1.06, -2.45))
	)

	for preset_idx: int in range(BallLauncher.Preset.size()):
		var preset: BallLauncher.Preset = preset_idx as BallLauncher.Preset
		var spec: BallLauncher.LaunchSpec = BallLauncher.build_preset(preset, ball_cfg, court_cfg)
		paddle.enabled = spec.requires_test_paddle
		var paddles: Array[BallPhysics.PaddleSurface] = [paddle]

		var initial_state: BallPhysics.SimState = BallPhysics.SimState.new()
		initial_state.reset(spec.start_position, spec.initial_velocity, spec.initial_spin, true)

		var pred: BallPhysics.TrajectoryResult = BallPhysics.predict_trajectory(
			initial_state,
			ball_cfg.default_prediction_duration,
			ball_cfg,
			court_cfg,
			paddles
		)

		var live_state: BallPhysics.SimState = initial_state.duplicate_state()
		var max_err: float = 0.0
		var bounce_err: float = 0.0

		for step_i: int in range(1, pred.points.size()):
			BallPhysics.step_state(live_state, dt, ball_cfg, court_cfg, paddles, ev)
			var err: float = live_state.position.distance_to(pred.points[step_i])
			max_err = maxf(max_err, err)
			if ev.bounced and ev.bounce_number == 1 and pred.has_first_bounce:
				bounce_err = ev.bounce_position.distance_to(pred.first_bounce_position)

		_assert_true(
			max_err <= 0.000001,
			"Preset '%s': predict_trajectory() debe coincidir con la simulacion real (max_err=%.8f m)" % [
				spec.label,
				max_err,
			]
		)
		_assert_true(
			bounce_err <= 0.000001,
			"Preset '%s': punto de primer bote previsto debe coincidir con el real (err=%.8f m)" % [
				spec.label,
				bounce_err,
			]
		)


func _assert_true(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		printerr("  [ASSERT FAIL] %s" % message)


func _assert_near(actual: float, expected: float, tolerance: float, message: String) -> void:
	_assertions += 1
	if absf(actual - expected) > tolerance:
		_failures += 1
		printerr("  [ASSERT FAIL] %s (esperado %.5f +- %.5f, obtenido %.5f)" % [
			message,
			expected,
			tolerance,
			actual,
		])
