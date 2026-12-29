class_name CourtConfig
extends Resource
## Fuente unica de verdad para las dimensiones reglamentarias de la pista de pickleball.
## Todas las medidas estan en metros (m). Eje X = ancho, Eje Y = altura, Eje Z = largo (red en z = 0).

@export_group("Dimensiones reglamentarias (metros)")
@export var court_width: float = 6.10
@export var court_length: float = 13.41
@export var kitchen_depth: float = 2.13
@export var line_width: float = 0.05
@export var net_height_posts: float = 0.914
@export var net_height_center: float = 0.864
@export var net_post_overhang: float = 0.305
@export var net_tape_height: float = 0.05
@export var net_bottom_clearance: float = 0.04

@export_group("Area exterior (metros)")
@export var surround_width: float = 13.5
@export var surround_length: float = 21.5

@export_group("Paleta visual base")
@export var color_court_playing: Color = Color(0.11, 0.42, 0.78, 1.0)
@export var color_kitchen: Color = Color(0.06, 0.62, 0.64, 1.0)
@export var color_surround: Color = Color(0.15, 0.56, 0.32, 1.0)
@export var color_lines: Color = Color(0.98, 0.98, 0.98, 1.0)
@export var color_net_mesh: Color = Color(0.12, 0.14, 0.18, 1.0)
@export var color_net_tape: Color = Color(0.98, 0.98, 0.98, 1.0)
@export var color_net_posts: Color = Color(0.14, 0.16, 0.20, 1.0)


func get_half_width() -> float:
	return court_width * 0.5


func get_half_length() -> float:
	return court_length * 0.5


func get_post_half_span() -> float:
	return get_half_width() + net_post_overhang


func get_net_height_at_x(x: float) -> float:
	var half_span: float = get_post_half_span()
	if half_span <= 0.0:
		return net_height_center
	var ratio: float = clampf(absf(x) / half_span, 0.0, 1.0)
	return lerpf(net_height_center, net_height_posts, ratio * ratio)


func is_point_in_bounds(point: Vector3, margin: float = 0.0) -> bool:
	return absf(point.x) <= get_half_width() + margin and absf(point.z) <= get_half_length() + margin


func is_point_in_kitchen(point: Vector3, margin: float = 0.0) -> bool:
	return absf(point.x) <= get_half_width() + margin and absf(point.z) <= kitchen_depth + margin


func get_kitchen_corner_points() -> Array[Vector3]:
	var hw: float = get_half_width()
	return [
		Vector3(-hw, 0.0, -kitchen_depth),
		Vector3(hw, 0.0, -kitchen_depth),
		Vector3(-hw, 0.0, kitchen_depth),
		Vector3(hw, 0.0, kitchen_depth),
	]


func get_framing_anchor_points() -> Array[Vector3]:
	var hw: float = get_half_width()
	var hl: float = get_half_length()
	var post_x: float = get_post_half_span()
	return [
		Vector3(-hw, 0.0, -hl),
		Vector3(hw, 0.0, -hl),
		Vector3(-hw, 0.0, hl),
		Vector3(hw, 0.0, hl),
		Vector3(-hw, 0.0, -kitchen_depth),
		Vector3(hw, 0.0, -kitchen_depth),
		Vector3(-hw, 0.0, kitchen_depth),
		Vector3(hw, 0.0, kitchen_depth),
		Vector3(-post_x, net_height_posts, 0.0),
		Vector3(post_x, net_height_posts, 0.0),
		Vector3(0.0, net_height_center, 0.0),
	]
