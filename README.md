# Pickle Pro Tour

Videojuego de pickleball arcade-simulación en 3D desarrollado con **Godot 4** (renderizador Mobile, física determinista a 120 Hz, GDScript con tipado estático) para PC (Windows, macOS), Android e iOS.

## Estado actual: Fase 1 (Base)

- Configuración del proyecto (`project.godot`): renderizador Mobile, 120 Hz de física, escalado adaptable para horizontal y vertical (`720×720` + `expand`, ventana PC `1280×720`, sensor en móvil).
- Pista reglamentaria a escala real (`6,10 × 13,41 m`), cocina (`2,13 m` por lado), red con caída exacta (`0,914 m` en postes / `0,864 m` en centro) y marcadores low-poly sustituibles por `.glb`.
- `CameraRig` con vistas trasera, lateral y cenital y encuadre matemático garantizado en vertical y horizontal.
- Panel de verificación de Fase 1 (cambio de vista, cotas 3D, objetivo móvil de seguimiento y vista previa 16:9 / 9:16 en PC).

## Estructura del proyecto

- `scenes/` — Escenas de Godot (`.tscn`)
- `scripts/` — Scripts GDScript con tipado estático (`.gd`)
- `resources/` — Recursos de configuración (`.tres`)
- `ui/` — Interfaces y overlays
- `assets/` — Modelos `.glb`, materiales y texturas
- `audio/` — Efectos, voces y música
- `tests/` — Pruebas automáticas
- `locales/` — Traducciones (ES / EN)
