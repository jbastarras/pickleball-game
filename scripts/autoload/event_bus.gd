extends Node
## Bus global de senales para desacoplar simulacion, camara e interfaz.

signal camera_view_changed(view_mode: int)
signal viewport_layout_changed(viewport_size: Vector2, is_portrait: bool)
signal debug_scale_guides_toggled(enabled: bool)
signal debug_test_target_toggled(enabled: bool)
