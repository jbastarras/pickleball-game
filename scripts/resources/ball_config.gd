class_name BallConfig
extends Resource
## Configuracion fisica y visual de la pelota reglamentaria de pickleball.
## Unidades del Sistema Internacional: metros (m), kilogramos (kg), segundos (s) y radianes/s (rad/s).

@export_group("Dimensiones y masa")
@export var diameter: float = 0.074
@export var mass: float = 0.025
@export var contact_footprint_radius: float = 0.024

@export_group("Aerodinamica (120 Hz)")
@export var gravity: float = 9.81
@export var drag_k: float = 0.046
@export var magnus_km: float = 0.0014
@export var spin_decay_air: float = 0.35
@export var max_speed: float = 42.0
@export var max_spin_rad_s: float = 360.0

@export_group("Bote y rodadura en pista")
@export var bounce_restitution: float = 0.64
@export var bounce_friction: float = 0.32
@export var bounce_spin_transfer: float = 0.34
@export var bounce_axial_spin_retention: float = 0.80
@export var min_bounce_vertical_speed: float = 0.32
@export var rolling_friction_accel: float = 1.15
@export var stop_speed_threshold: float = 0.08

@export_group("Colision con red, cinta y postes")
@export var net_mesh_restitution: float = 0.20
@export var net_mesh_tangent_damping: float = 0.56
@export var net_tape_restitution: float = 0.28
@export var net_tape_climb_window: float = 0.014
@export var net_tape_pass_speed_min_scale: float = 0.44
@export var net_tape_pass_speed_max_scale: float = 0.82
@export var net_tape_pop_up_speed: float = 0.95
@export var net_tape_topspin_added: float = 55.0
@export var net_post_radius: float = 0.042
@export var net_post_restitution: float = 0.52

@export_group("Colision continua con palas")
@export var default_paddle_restitution: float = 0.78
@export var default_paddle_spin_grip: float = 0.30

@export_group("Prediccion y efectos visuales")
@export var fixed_tick_hz: int = 120
@export var default_prediction_duration: float = 3.5
@export var ball_color: Color = Color(0.88, 0.98, 0.16, 1.0)
@export var hole_color: Color = Color(0.24, 0.28, 0.06, 1.0)
@export var trail_color: Color = Color(0.94, 1.0, 0.38, 0.72)
@export var trail_min_speed: float = 6.5
@export var trail_max_speed: float = 24.0
@export var shadow_max_height: float = 4.5


func get_radius() -> float:
	return diameter * 0.5


func get_fixed_dt() -> float:
	return 1.0 / float(maxi(fixed_tick_hz, 30))
