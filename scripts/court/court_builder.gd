@tool
class_name CourtBuilder
extends Node3D
## Construye la pista de pickleball a escala reglamentaria (metros), la red con caida
## central exacta, la colision de suelo y los marcadores de posicion de entorno.

const NET_SEGMENTS: int = 24
const FLOOR_THICKNESS: float = 0.2
const LINE_HEIGHT: float = 0.002
const LINE_ELEVATION: float = 0.0015

@export var court_config: CourtConfig:
	set(value):
		court_config = value
		if is_node_ready():
			rebuild_court()

@onready var _floor_collision: CollisionShape3D = $FloorBody/FloorCollision
@onready var _court_surface_root: Node3D = $CourtSurfaceRoot
@onready var _net_placeholder: Node3D = $NetPlaceholder
@onready var _environment_placeholder: Node3D = $EnvironmentPlaceholder
@onready var _scale_guides: Node3D = $ScaleGuides


func _ready() -> void:
	if court_config == null:
		var loaded: Resource = load("res://resources/court_config.tres")
		if loaded is CourtConfig:
			court_config = loaded
		else:
			court_config = CourtConfig.new()
	rebuild_court()
	if not Engine.is_editor_hint():
		var bus: Node = get_node_or_null("/root/EventBus")
		if bus != null and bus.has_signal("debug_scale_guides_toggled"):
			bus.connect("debug_scale_guides_toggled", set_scale_guides_visible)


func set_scale_guides_visible(enabled: bool) -> void:
	if _scale_guides != null:
		_scale_guides.visible = enabled


func rebuild_court() -> void:
	if court_config == null:
		return
	_clear_children(_court_surface_root)
	_clear_children(_net_placeholder)
	_clear_children(_environment_placeholder)
	_clear_children(_scale_guides)

	_configure_floor_collider()
	_build_surfaces()
	_build_lines()
	_build_net()
	_build_environment_placeholders()
	_build_scale_guides()


func _clear_children(container: Node) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _configure_floor_collider() -> void:
	var box_shape: BoxShape3D = BoxShape3D.new()
	box_shape.size = Vector3(court_config.surround_width, FLOOR_THICKNESS, court_config.surround_length)
	_floor_collision.shape = box_shape
	_floor_collision.position = Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0)


func _create_matte_material(albedo: Color, roughness: float = 0.85) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = roughness
	mat.metallic = 0.0
	return mat


func _add_slab(
	parent: Node3D,
	node_name: String,
	size: Vector3,
	pos: Vector3,
	material: Material,
	cast_shadows: bool = false
) -> MeshInstance3D:
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = node_name
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.position = pos
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	parent.add_child(mesh_instance)
	return mesh_instance


func _build_surfaces() -> void:
	var hw: float = court_config.get_half_width()
	var hl: float = court_config.get_half_length()
	var kd: float = court_config.kitchen_depth
	var sw: float = court_config.surround_width
	var sl: float = court_config.surround_length
	var slab_h: float = 0.04
	var slab_y: float = -slab_h * 0.5

	var mat_playing: StandardMaterial3D = _create_matte_material(court_config.color_court_playing, 0.78)
	var mat_kitchen: StandardMaterial3D = _create_matte_material(court_config.color_kitchen, 0.75)
	var mat_surround: StandardMaterial3D = _create_matte_material(court_config.color_surround, 0.88)

	# Superficies sin solapamiento para evitar z-fighting en GPUs moviles.
	var service_depth: float = hl - kd
	var service_center_z: float = kd + service_depth * 0.5

	_add_slab(
		_court_surface_root,
		"ServiceCourtNorth",
		Vector3(court_config.court_width, slab_h, service_depth),
		Vector3(0.0, slab_y, -service_center_z),
		mat_playing
	)
	_add_slab(
		_court_surface_root,
		"ServiceCourtSouth",
		Vector3(court_config.court_width, slab_h, service_depth),
		Vector3(0.0, slab_y, service_center_z),
		mat_playing
	)
	_add_slab(
		_court_surface_root,
		"KitchenZone",
		Vector3(court_config.court_width, slab_h, kd * 2.0),
		Vector3(0.0, slab_y, 0.0),
		mat_kitchen
	)

	var side_apron_w: float = maxf((sw - court_config.court_width) * 0.5, 0.5)
	var end_apron_l: float = maxf((sl - court_config.court_length) * 0.5, 0.5)

	_add_slab(
		_court_surface_root,
		"SurroundNorth",
		Vector3(sw, slab_h, end_apron_l),
		Vector3(0.0, slab_y, -(hl + end_apron_l * 0.5)),
		mat_surround
	)
	_add_slab(
		_court_surface_root,
		"SurroundSouth",
		Vector3(sw, slab_h, end_apron_l),
		Vector3(0.0, slab_y, hl + end_apron_l * 0.5),
		mat_surround
	)
	_add_slab(
		_court_surface_root,
		"SurroundWest",
		Vector3(side_apron_w, slab_h, court_config.court_length),
		Vector3(-(hw + side_apron_w * 0.5), slab_y, 0.0),
		mat_surround
	)
	_add_slab(
		_court_surface_root,
		"SurroundEast",
		Vector3(side_apron_w, slab_h, court_config.court_length),
		Vector3(hw + side_apron_w * 0.5, slab_y, 0.0),
		mat_surround
	)


func _build_lines() -> void:
	var hw: float = court_config.get_half_width()
	var hl: float = court_config.get_half_length()
	var kd: float = court_config.kitchen_depth
	var lw: float = court_config.line_width
	var mat_lines: StandardMaterial3D = _create_matte_material(court_config.color_lines, 0.6)

	# Lineas de fondo (incluidas dentro de los 13,41 m reglamentarios).
	_add_slab(
		_court_surface_root,
		"BaselineNorth",
		Vector3(court_config.court_width, LINE_HEIGHT, lw),
		Vector3(0.0, LINE_ELEVATION, -(hl - lw * 0.5)),
		mat_lines
	)
	_add_slab(
		_court_surface_root,
		"BaselineSouth",
		Vector3(court_config.court_width, LINE_HEIGHT, lw),
		Vector3(0.0, LINE_ELEVATION, hl - lw * 0.5),
		mat_lines
	)

	# Lineas laterales (recortadas entre las lineas de fondo para evitar solape en esquinas).
	var inner_length: float = court_config.court_length - lw * 2.0
	_add_slab(
		_court_surface_root,
		"SidelineWest",
		Vector3(lw, LINE_HEIGHT, inner_length),
		Vector3(-(hw - lw * 0.5), LINE_ELEVATION, 0.0),
		mat_lines
	)
	_add_slab(
		_court_surface_root,
		"SidelineEast",
		Vector3(lw, LINE_HEIGHT, inner_length),
		Vector3(hw - lw * 0.5, LINE_ELEVATION, 0.0),
		mat_lines
	)

	# Lineas de zona de no volea (cocina): borde exterior a 2,13 m de la red.
	var inner_width: float = court_config.court_width - lw * 2.0
	_add_slab(
		_court_surface_root,
		"KitchenLineNorth",
		Vector3(inner_width, LINE_HEIGHT, lw),
		Vector3(0.0, LINE_ELEVATION, -(kd - lw * 0.5)),
		mat_lines
	)
	_add_slab(
		_court_surface_root,
		"KitchenLineSouth",
		Vector3(inner_width, LINE_HEIGHT, lw),
		Vector3(0.0, LINE_ELEVATION, kd - lw * 0.5),
		mat_lines
	)

	# Lineas centrales de saque (desde la linea de cocina hasta la linea de fondo).
	var center_line_len: float = (hl - lw) - kd
	var center_line_z: float = kd + center_line_len * 0.5
	_add_slab(
		_court_surface_root,
		"CenterLineNorth",
		Vector3(lw, LINE_HEIGHT, center_line_len),
		Vector3(0.0, LINE_ELEVATION, -center_line_z),
		mat_lines
	)
	_add_slab(
		_court_surface_root,
		"CenterLineSouth",
		Vector3(lw, LINE_HEIGHT, center_line_len),
		Vector3(0.0, LINE_ELEVATION, center_line_z),
		mat_lines
	)


func _build_net() -> void:
	var post_x: float = court_config.get_post_half_span()
	var post_h: float = court_config.net_height_posts + 0.04
	var mat_post: StandardMaterial3D = _create_matte_material(court_config.color_net_posts, 0.45)
	mat_post.metallic = 0.2
	var mat_tape: StandardMaterial3D = _create_matte_material(court_config.color_net_tape, 0.55)
	mat_tape.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Postes laterales (a 0,305 m fuera de cada linea lateral).
	for side_sign: float in [-1.0, 1.0]:
		var post_mesh: MeshInstance3D = MeshInstance3D.new()
		post_mesh.name = "NetPostWest" if side_sign < 0.0 else "NetPostEast"
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.038
		cyl.bottom_radius = 0.042
		cyl.height = post_h
		cyl.radial_segments = 12
		post_mesh.mesh = cyl
		post_mesh.position = Vector3(side_sign * post_x, post_h * 0.5, 0.0)
		post_mesh.material_override = mat_post
		_net_placeholder.add_child(post_mesh)

	# Correa central que fija la altura de la red a 0,864 m en x = 0.
	_add_slab(
		_net_placeholder,
		"CenterStrap",
		Vector3(0.045, court_config.net_height_center, 0.03),
		Vector3(0.0, court_config.net_height_center * 0.5, 0.0),
		mat_tape,
		true
	)

	# Malla procedural con curvatura exacta get_net_height_at_x(x).
	var net_mesh_instance: MeshInstance3D = MeshInstance3D.new()
	net_mesh_instance.name = "NetMesh"
	net_mesh_instance.mesh = _create_net_surface_mesh(
		-post_x,
		post_x,
		false
	)
	net_mesh_instance.material_override = _create_net_shader_material()
	_net_placeholder.add_child(net_mesh_instance)

	# Cinta superior blanca con grosor visible incluso en vista cenital.
	var tape_mesh_instance: MeshInstance3D = MeshInstance3D.new()
	tape_mesh_instance.name = "NetTopTape"
	tape_mesh_instance.mesh = _create_net_surface_mesh(
		-post_x,
		post_x,
		true
	)
	tape_mesh_instance.material_override = mat_tape
	_net_placeholder.add_child(tape_mesh_instance)


func _create_net_surface_mesh(x_start: float, x_end: float, is_top_tape: bool) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var total_span: float = x_end - x_start
	var half_thick: float = 0.014 if is_top_tape else 0.0

	for i: int in range(NET_SEGMENTS):
		var u0: float = float(i) / float(NET_SEGMENTS)
		var u1: float = float(i + 1) / float(NET_SEGMENTS)
		var x0: float = x_start + total_span * u0
		var x1: float = x_start + total_span * u1

		var top0: float = court_config.get_net_height_at_x(x0)
		var top1: float = court_config.get_net_height_at_x(x1)
		var bot0: float = top0 - court_config.net_tape_height if is_top_tape else court_config.net_bottom_clearance
		var bot1: float = top1 - court_config.net_tape_height if is_top_tape else court_config.net_bottom_clearance
		if not is_top_tape:
			top0 -= court_config.net_tape_height
			top1 -= court_config.net_tape_height

		if is_top_tape:
			# Caras frontal, trasera y superior para lectura nitida desde cualquier camara.
			_add_quad(
				st,
				Vector3(x0, bot0, half_thick),
				Vector3(x1, bot1, half_thick),
				Vector3(x1, top1, half_thick),
				Vector3(x0, top0, half_thick),
				Vector3(0.0, 0.0, 1.0),
				u0,
				u1
			)
			_add_quad(
				st,
				Vector3(x1, bot1, -half_thick),
				Vector3(x0, bot0, -half_thick),
				Vector3(x0, top0, -half_thick),
				Vector3(x1, top1, -half_thick),
				Vector3(0.0, 0.0, -1.0),
				u1,
				u0
			)
			_add_quad(
				st,
				Vector3(x0, top0, half_thick),
				Vector3(x1, top1, half_thick),
				Vector3(x1, top1, -half_thick),
				Vector3(x0, top0, -half_thick),
				Vector3(0.0, 1.0, 0.0),
				u0,
				u1
			)
		else:
			_add_quad(
				st,
				Vector3(x0, bot0, 0.0),
				Vector3(x1, bot1, 0.0),
				Vector3(x1, top1, 0.0),
				Vector3(x0, top0, 0.0),
				Vector3(0.0, 0.0, 1.0),
				u0,
				u1
			)

	return st.commit()


func _add_quad(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	normal: Vector3,
	u0: float,
	u1: float
) -> void:
	st.set_normal(normal)
	st.set_uv(Vector2(u0, 0.0))
	st.add_vertex(p0)
	st.set_normal(normal)
	st.set_uv(Vector2(u1, 0.0))
	st.add_vertex(p1)
	st.set_normal(normal)
	st.set_uv(Vector2(u1, 1.0))
	st.add_vertex(p2)

	st.set_normal(normal)
	st.set_uv(Vector2(u0, 0.0))
	st.add_vertex(p0)
	st.set_normal(normal)
	st.set_uv(Vector2(u1, 1.0))
	st.add_vertex(p2)
	st.set_normal(normal)
	st.set_uv(Vector2(u0, 1.0))
	st.add_vertex(p3)


func _create_net_shader_material() -> ShaderMaterial:
	var shader: Shader = Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform vec4 net_color : source_color = vec4(0.12, 0.14, 0.18, 1.0);
uniform float cells_x = 134.0;
uniform float cells_y = 18.0;
uniform float line_thickness = 0.18;

void fragment() {
	vec2 grid = fract(vec2(UV.x * cells_x, UV.y * cells_y));
	float mask_x = step(grid.x, line_thickness) + step(1.0 - line_thickness, grid.x);
	float mask_y = step(grid.y, line_thickness) + step(1.0 - line_thickness, grid.y);
	float mask = clamp(mask_x + mask_y, 0.0, 1.0);
	ALBEDO = net_color.rgb;
	ROUGHNESS = 0.85;
	ALPHA = mask;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
"""
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("net_color", court_config.color_net_mesh)
	return mat


func _build_environment_placeholders() -> void:
	# Marcadores low-poly (parque al atardecer) sustituibles por .glb en Fase 9.
	var half_sw: float = court_config.surround_width * 0.5
	var half_sl: float = court_config.surround_length * 0.5

	var mat_wall: StandardMaterial3D = _create_matte_material(Color(0.20, 0.28, 0.34, 1.0), 0.75)
	var mat_trim: StandardMaterial3D = _create_matte_material(Color(0.95, 0.58, 0.22, 1.0), 0.6)
	var mat_ground_outer: StandardMaterial3D = _create_matte_material(Color(0.24, 0.44, 0.23, 1.0), 0.95)
	var mat_trunk: StandardMaterial3D = _create_matte_material(Color(0.42, 0.26, 0.16, 1.0), 0.9)
	var mat_foliage: StandardMaterial3D = _create_matte_material(Color(0.18, 0.54, 0.24, 1.0), 0.85)

	# Terreno exterior amplio para evitar cortes de horizonte en cualquier camara.
	_add_slab(
		_environment_placeholder,
		"ParkGroundOuter",
		Vector3(70.0, 0.2, 70.0),
		Vector3(0.0, -0.15, 0.0),
		mat_ground_outer
	)

	# Murete perimetral bajo con remate calido alrededor de la zona de juego.
	var wall_h: float = 0.95
	var wall_t: float = 0.18
	_add_slab(
		_environment_placeholder,
		"PerimeterNorth",
		Vector3(court_config.surround_width + wall_t * 2.0, wall_h, wall_t),
		Vector3(0.0, wall_h * 0.5, -(half_sl + wall_t * 0.5)),
		mat_wall,
		true
	)
	_add_slab(
		_environment_placeholder,
		"PerimeterSouth",
		Vector3(court_config.surround_width + wall_t * 2.0, wall_h, wall_t),
		Vector3(0.0, wall_h * 0.5, half_sl + wall_t * 0.5),
		mat_wall,
		true
	)
	_add_slab(
		_environment_placeholder,
		"PerimeterWest",
		Vector3(wall_t, wall_h, court_config.surround_length),
		Vector3(-(half_sw + wall_t * 0.5), wall_h * 0.5, 0.0),
		mat_wall,
		true
	)
	_add_slab(
		_environment_placeholder,
		"PerimeterEast",
		Vector3(wall_t, wall_h, court_config.surround_length),
		Vector3(half_sw + wall_t * 0.5, wall_h * 0.5, 0.0),
		mat_wall,
		true
	)
	_add_slab(
		_environment_placeholder,
		"AccentRailNorth",
		Vector3(court_config.surround_width, 0.08, 0.24),
		Vector3(0.0, wall_h + 0.04, -(half_sl + wall_t * 0.5)),
		mat_trim
	)

	# Arboles low-poly de referencia espacial fuera del recinto.
	var tree_positions: Array[Vector3] = [
		Vector3(-9.5, 0.0, -11.5),
		Vector3(-10.5, 0.0, -4.5),
		Vector3(-10.0, 0.0, 5.5),
		Vector3(9.5, 0.0, -11.0),
		Vector3(10.5, 0.0, -3.0),
		Vector3(10.0, 0.0, 6.0),
		Vector3(-4.5, 0.0, -14.0),
		Vector3(4.5, 0.0, -14.0),
	]
	for idx: int in range(tree_positions.size()):
		_add_lowpoly_tree(idx, tree_positions[idx], mat_trunk, mat_foliage)


func _add_lowpoly_tree(
	index: int,
	pos: Vector3,
	mat_trunk: StandardMaterial3D,
	mat_foliage: StandardMaterial3D
) -> void:
	var tree_root: Node3D = Node3D.new()
	tree_root.name = "TreePlaceholder_%d" % index
	tree_root.position = pos

	var trunk: MeshInstance3D = MeshInstance3D.new()
	var trunk_mesh: CylinderMesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.26
	trunk_mesh.height = 1.6
	trunk_mesh.radial_segments = 6
	trunk.mesh = trunk_mesh
	trunk.position = Vector3(0.0, 0.8, 0.0)
	trunk.material_override = mat_trunk
	tree_root.add_child(trunk)

	var crown: MeshInstance3D = MeshInstance3D.new()
	var crown_mesh: CylinderMesh = CylinderMesh.new()
	crown_mesh.top_radius = 0.05
	crown_mesh.bottom_radius = 1.35
	crown_mesh.height = 2.6
	crown_mesh.radial_segments = 7
	crown.mesh = crown_mesh
	crown.position = Vector3(0.0, 2.7, 0.0)
	crown.material_override = mat_foliage
	tree_root.add_child(crown)

	_environment_placeholder.add_child(tree_root)


func _build_scale_guides() -> void:
	var hw: float = court_config.get_half_width()
	var hl: float = court_config.get_half_length()
	var kd: float = court_config.kitchen_depth
	var post_x: float = court_config.get_post_half_span()

	_add_dimension_label("WidthLabel", "Ancho: %.2f m" % court_config.court_width, Vector3(0.0, 0.35, hl + 0.55))
	_add_dimension_label("LengthLabel", "Largo: %.2f m" % court_config.court_length, Vector3(hw + 0.95, 0.35, 0.0))
	_add_dimension_label("KitchenSouthLabel", "Cocina: %.2f m" % kd, Vector3(0.0, 0.28, kd * 0.5))
	_add_dimension_label("KitchenNorthLabel", "Cocina: %.2f m" % kd, Vector3(0.0, 0.28, -kd * 0.5))
	_add_dimension_label(
		"NetCenterLabel",
		"Red centro: %.3f m" % court_config.net_height_center,
		Vector3(0.0, court_config.net_height_center + 0.32, 0.0)
	)
	_add_dimension_label(
		"NetPostLabel",
		"Poste: %.3f m" % court_config.net_height_posts,
		Vector3(post_x, court_config.net_height_posts + 0.35, 0.0)
	)

	var mat_cone: StandardMaterial3D = _create_matte_material(Color(1.0, 0.85, 0.12, 1.0), 0.4)
	var markers: Array[Vector3] = [
		Vector3(-hw, 0.0, -hl),
		Vector3(hw, 0.0, -hl),
		Vector3(-hw, 0.0, hl),
		Vector3(hw, 0.0, hl),
		Vector3(-hw, 0.0, -kd),
		Vector3(hw, 0.0, -kd),
		Vector3(-hw, 0.0, kd),
		Vector3(hw, 0.0, kd),
	]
	for idx: int in range(markers.size()):
		var marker: MeshInstance3D = MeshInstance3D.new()
		marker.name = "ScaleMarker_%d" % idx
		var cone: CylinderMesh = CylinderMesh.new()
		cone.top_radius = 0.02
		cone.bottom_radius = 0.10
		cone.height = 0.22
		cone.radial_segments = 8
		marker.mesh = cone
		marker.position = markers[idx] + Vector3(0.0, 0.11, 0.0)
		marker.material_override = mat_cone
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_scale_guides.add_child(marker)


func _add_dimension_label(node_name: String, text: String, pos: Vector3) -> void:
	var label: Label3D = Label3D.new()
	label.name = node_name
	label.text = text
	label.position = pos
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.outline_size = 10
	label.pixel_size = 0.0055
	label.modulate = Color(1.0, 0.96, 0.35, 1.0)
	label.outline_modulate = Color(0.05, 0.08, 0.12, 1.0)
	label.no_depth_test = true
	_scale_guides.add_child(label)
