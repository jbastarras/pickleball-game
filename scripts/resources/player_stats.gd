class_name PlayerStats
extends Resource
## Atributos del jugador (1 a 100) y conversion a parametros fisicos de movimiento y golpeo.

@export_group("Atributos principales (1 - 100)")
@export_range(1, 100, 1) var power: int = 74
@export_range(1, 100, 1) var control: int = 76
@export_range(1, 100, 1) var speed: int = 75
@export_range(1, 100, 1) var reflexes: int = 75
@export_range(1, 100, 1) var stamina: int = 78
@export_range(1, 100, 1) var spin: int = 74

@export_group("Locomocion base (SI)")
@export var base_run_speed_min: float = 4.1
@export var base_run_speed_max: float = 6.1
@export var sprint_multiplier: float = 1.30
@export var strafe_multiplier: float = 0.88
@export var acceleration_mps2: float = 26.0
@export var braking_mps2: float = 32.0
@export var jump_velocity_mps: float = 3.45
@export var gravity_mps2: float = 13.5

@export_group("Estirada y alcance (metros)")
@export var comfort_strike_radius: float = 0.98
@export var max_lunge_reach_min: float = 1.35
@export var max_lunge_reach_max: float = 1.72
@export var lunge_burst_speed: float = 6.8
@export var lunge_duration_sec: float = 0.22
@export var swing_recovery_min_sec: float = 0.16
@export var swing_recovery_max_sec: float = 0.28

@export_group("Resistencia")
@export var sprint_stamina_drain_per_sec: float = 18.0
@export var lunge_stamina_cost: float = 9.0
@export var stamina_regen_per_sec: float = 14.0


func get_normalized(stat_value: int) -> float:
	return clampf(float(stat_value - 1) / 99.0, 0.0, 1.0)


func get_max_run_speed() -> float:
	return lerpf(base_run_speed_min, base_run_speed_max, get_normalized(speed))


func get_max_lunge_reach() -> float:
	return lerpf(max_lunge_reach_min, max_lunge_reach_max, get_normalized(reflexes))


func get_recovery_duration() -> float:
	return lerpf(swing_recovery_max_sec, swing_recovery_min_sec, get_normalized(reflexes))


func get_power_scale() -> float:
	return lerpf(0.84, 1.16, get_normalized(power))


func get_spin_scale() -> float:
	return lerpf(0.70, 1.30, get_normalized(spin))


func get_dispersion_scale() -> float:
	# A mayor control (100), menor dispersion del punto de destino.
	return lerpf(1.45, 0.42, get_normalized(control))


func get_stamina_drain_scale() -> float:
	return lerpf(1.35, 0.68, get_normalized(stamina))
