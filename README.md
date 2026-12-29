# Pickle Pro Tour

Videojuego de pickleball arcade-simulación en 3D desarrollado con **Godot 4.5** (renderizador Mobile, física determinista a 120 Hz, GDScript con tipado estático) para PC (Windows, macOS), Android, iOS y Web.

- **Versión jugable en la nube:** https://jbastarras.github.io/pickleball-game/

## Estado actual: Fase 3 (Jugador, golpes contextuales y peloteo contra lanzapelotas)

- **Fase 1 (Completada):** Configuración del proyecto, pista reglamentaria a escala real (`6,10 × 13,41 m`, cocina `2,13 m`, red `0,914 m / 0,864 m`) y `CameraRig` adaptable en vertical y horizontal.
- **Fase 2 (Completada):** Física determinista a `120 Hz` sin `RigidBody3D` (`BallPhysics` + `BallConfig.tres`), arrastre, Magnus, bote con giro, colisión continua con red/palas y `predict_trajectory()` compartida.
- **Fase 3 (Completada):**
  - `Player` (`CharacterBody3D`) con `PlayerStats` (atributos `1..100`), máquina de estados (`Esperar`, `Posicionarse`, `Golpear`, `Recuperar`), aceleración, frenada, paso lateral (*strafe*), salto corto, estirada (*lunge*), resistencia, buffer de entrada de `150 ms` y asistencias configurables (auto-movimiento, imán de posicionamiento, aviso de cocina y modo zurdo).
  - `ShotSystem` contextual (`Saque`, `Drive`, `Drop`, `Dink`, `Volea`, `Globo`, `Smash`, `Cortado`, `Erne` y `ATP` con ventana estricta), calidad por 3 factores (timing, posición, equilibrio), dispersión determinista y solucionador balístico RK2 iterativo.
  - `HumanController` desacoplado para teclado + ratón (`WASD`, `Shift`, `Espacio`, `J/Clic Izq` drive/contextual, `K` dink/drop, `L` globo, `U/Clic Der` cortado, `I` smash), mando y controles táctiles (joystick virtual izquierdo + swipe derecho).
  - `BallMachine` con 4 modos de ejercicio (`Peloteo Libre`, `Duelo Cocina`, `3er Golpe Drop`, `Globos / Smash`) y contador de racha continua.

## Estructura del proyecto

- `scenes/` — Escenas de Godot (`.tscn`)
- `scripts/` — Scripts GDScript con tipado estático (`.gd`)
- `resources/` — Recursos de configuración (`court_config.tres`, `BallConfig.tres`, `default_player_stats.tres`)
- `ui/` — Interfaces y overlays
- `assets/` — Modelos `.glb`, materiales y texturas
- `audio/` — Efectos, voces y música
- `tests/` — Pruebas automáticas headless (`test_ball_physics.gd`, `test_player_shots.gd`)
- `locales/` — Traducciones (ES / EN)
