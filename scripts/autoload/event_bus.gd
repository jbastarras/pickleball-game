extends Node
## Bus global de senales para desacoplar simulacion, jugador, camara e interfaz.

# Camara y ventana (Fase 1)
signal camera_view_changed(view_mode: int)
signal viewport_layout_changed(viewport_size: Vector2, is_portrait: bool)
signal debug_scale_guides_toggled(enabled: bool)
signal debug_test_target_toggled(enabled: bool)

# Fisica de la pelota y depuracion (Fase 2)
signal ball_launched(position: Vector3, velocity: Vector3, spin: Vector3, shot_label: String)
signal ball_bounced(ground_position: Vector3, bounce_count: int, zone: StringName, impact_speed_y: float)
signal ball_net_contact(contact_position: Vector3, net_event: int)
signal ball_paddle_contact(contact_position: Vector3, owner_id: int)
signal ball_stopped(final_position: Vector3)

signal debug_trajectory_toggled(enabled: bool)
signal debug_slow_motion_toggled(enabled: bool)
signal debug_test_paddle_toggled(enabled: bool)
signal debug_auto_launcher_toggled(enabled: bool)

# Jugador, golpes, asistencias y lanzapelotas (Fase 3)
signal player_shot_executed(player_id: int, shot_name: String, timing_label: String, quality_pct: int, target_pos: Vector3)
signal player_state_changed(player_id: int, state_name: String)
signal player_kitchen_state_changed(player_id: int, in_kitchen: bool)

signal rally_updated(current_streak: int, best_streak: int, status_message: String)
signal drill_mode_changed(drill_mode: int)

signal assist_auto_move_toggled(enabled: bool)
signal assist_magnet_toggled(enabled: bool)
signal assist_kitchen_warning_toggled(enabled: bool)
signal left_handed_toggled(enabled: bool)
