# Pickle Pro Tour

Videojuego de pickleball arcade-simulación en 3D desarrollado con **Godot 4.5** (renderizador Mobile, física determinista a 120 Hz, GDScript con tipado estático) para PC (Windows, macOS), Android, iOS y Web.

- **Versión jugable en la nube:** https://jbastarras.github.io/pickleball-game/

## Estado actual: Fase 2 (Física determinista de la pelota)

- **Fase 1 (Completada):** Configuración del proyecto, pista reglamentaria a escala real (`6,10 × 13,41 m`, cocina `2,13 m`, red `0,914 m / 0,864 m`) y `CameraRig` adaptable en vertical y horizontal.
- **Fase 2 (Completada):**
  - Integración determinista a `120 Hz` sin `RigidBody3D` (`BallPhysics` + `BallConfig.tres`): gravedad `9,81 m/s²`, arrastre cuadrático `k = 0,046`, efecto Magnus `km * (omega × v)` con decaimiento de giro.
  - Bote de esfera hueca (`e_y = 0,64`) con fricción horizontal, acoplamiento de giro (topspin, cortado, lateral) y transición a rodadura.
  - Colisión continua con el plano `z = 0` de la red (malla, cinta frontal, postes y paso amortiguado por cinta superior) y contra palas finas (`16 mm` a `35 m/s` sin *tunneling*).
  - `predict_trajectory()` compartida con coincidencia exacta (`0.00000 m` de desviación), sombra proyectada, estela según velocidad, pool fijo de marcas de bote y pruebas automáticas en CI (`tests/test_ball_physics.gd`).

## Estructura del proyecto

- `scenes/` — Escenas de Godot (`.tscn`)
- `scripts/` — Scripts GDScript con tipado estático (`.gd`)
- `resources/` — Recursos de configuración (`court_config.tres`, `BallConfig.tres`)
- `ui/` — Interfaces y overlays
- `assets/` — Modelos `.glb`, materiales y texturas
- `audio/` — Efectos, voces y música
- `tests/` — Pruebas automáticas headless (`test_ball_physics.gd`)
- `locales/` — Traducciones (ES / EN)
