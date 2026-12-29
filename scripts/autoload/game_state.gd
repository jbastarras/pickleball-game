extends Node
## Estado global minimo compartido entre escenas (configuracion de pista, pelota, camara y layout).

enum CameraView {
	REAR = 0,
	SIDE = 1,
	TOP_DOWN = 2,
}

const DEFAULT_COURT_CONFIG_PATH: String = "res://resources/court_config.tres"
const DEFAULT_BALL_CONFIG_PATH: String = "res://resources/BallConfig.tres"

var court_config: CourtConfig
var ball_config: BallConfig
var current_camera_view: CameraView = CameraView.REAR
var viewport_size: Vector2 = Vector2(1280.0, 720.0)
var is_portrait: bool = false


func _ready() -> void:
	var loaded_court: Resource = load(DEFAULT_COURT_CONFIG_PATH)
	if loaded_court is CourtConfig:
		court_config = loaded_court
	else:
		court_config = CourtConfig.new()

	var loaded_ball: Resource = load(DEFAULT_BALL_CONFIG_PATH)
	if loaded_ball is BallConfig:
		ball_config = loaded_ball
	else:
		ball_config = BallConfig.new()

	var viewport: Viewport = get_viewport()
	if viewport != null:
		viewport.size_changed.connect(_on_viewport_size_changed)
		_on_viewport_size_changed()


func set_camera_view(view: CameraView) -> void:
	if current_camera_view == view:
		return
	current_camera_view = view
	EventBus.camera_view_changed.emit(int(current_camera_view))


func cycle_camera_view() -> void:
	var next_index: int = (int(current_camera_view) + 1) % CameraView.size()
	set_camera_view(next_index as CameraView)


func get_camera_view_label(view: CameraView) -> String:
	match view:
		CameraView.REAR:
			return "Trasera"
		CameraView.SIDE:
			return "Lateral"
		CameraView.TOP_DOWN:
			return "Cenital"
		_:
			return "Trasera"


func _on_viewport_size_changed() -> void:
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var rect_size: Vector2 = viewport.get_visible_rect().size
	if rect_size.x <= 0.0 or rect_size.y <= 0.0:
		return
	viewport_size = rect_size
	is_portrait = viewport_size.y > viewport_size.x
	EventBus.viewport_layout_changed.emit(viewport_size, is_portrait)
