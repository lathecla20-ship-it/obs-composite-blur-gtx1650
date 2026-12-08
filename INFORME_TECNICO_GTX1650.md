# Informe Técnico — OBS Composite Blur Optimized (GTX 1650 Edition)

**Base oficial:** `FiniteSingularity/obs-composite-blur` v1.6.1  
**Hardware objetivo:** Intel Core i5-9400F · NVIDIA GeForce GTX 1650 (4 GB VRAM) · 16 GB RAM · Windows 10/11 x64 · OBS Studio 30+

---

## 1. Diagnóstico Técnico del Plugin Original

Al inspeccionar el código fuente original (`src/obs-composite-blur-filter.c`, `src/obs-composite-blur-filter.h`, `src/blur/dual_kawase.c`, `src/obs-utils.c`), se detectaron **6 cuellos de botella críticos** para una GTX 1650 de 4 GB de VRAM:

1. **Asignación y destrucción de texturas GPU en cada frame (60 veces por segundo):**
   - En `src/blur/dual_kawase.c` (líneas 220–243 originales), cuando `kawase_passes` no es potencia exacta de 2 (por ejemplo, `3.0`, `6.0`, `10.0`), el código destruía `base_render` (`gs_texrender_destroy`) y ponía `data->render2 = NULL` en **cada frame**, obligando al driver D3D11/NVIDIA a crear y destruir un render target RGBA8 completo en VRAM 60 veces por segundo.
   - En `blend_composite()` (`src/obs-composite-blur-filter.c`, líneas 2503–2579) y `apply_effect_mask_source()` (líneas 762–850), se invocaba `gs_texrender_create()` y `gs_texrender_destroy()` en cada frame.
2. **Procesamiento siempre al 100% de la resolución nativa (1920×1080):**
   - El desenfoque procesaba todos los píxeles a resolución nativa, consumiendo ~33.2 MB de VRAM solo en render targets intermedios por filtro y saturando el fillrate de la GTX 1650 en escenas con múltiples fuentes.
3. **Algoritmo y valores predeterminados costosos:**
   - El algoritmo inicial quedaba en `Gaussian` (o sin inicializar a Dual Kawase) con `kawase_passes` por defecto en `10` y límite del slider en `1025.0 px`, permitiendo configuraciones capaces de colapsar la GPU.
4. **Fugas reales de recursos gráficos y referencias en `composite_blur_destroy()`:**
   - El código original nunca liberaba `vb_gradient`, `vb_smoothed_gradient` ni `vector_blur_source`.
   - Además, `blend_composite()` tenía un desbalance de `gs_blend_state_push()` / `gs_blend_state_pop()` cuando `gs_texrender_begin()` fallaba.
5. **Búsquedas de parámetros de shader por cadena en cada pasada (`gs_effect_get_param_by_name`):**
   - `down_sample()`, `up_sample()`, `mix_textures()` y `blend_composite()` resolvían los `gs_eparam_t*` por nombre en cada pasada de cada frame en lugar de cachearlos al cargar el `.effect`.
6. **Ausencia de bypass rápido con radio 0 y validación de dimensiones límite:**
   - Con radio `0`, seguía ejecutando `get_input_source()` + copia a `output_texrender` + `draw_output_to_source()`.
   - En `down_sample()` / `up_sample()`, `data->width / divisor` podía truncar a `0` en fuentes pequeñas o divisores altos, generando divisiones por cero (`ratio / (float)w`).

---

## 2. Registro de Cambios (Archivo por Archivo)

### `src/obs-composite-blur-filter.h`
- Se actualiza `PLUGIN_INFO` a **OBS Composite Blur Optimized – GTX 1650 Edition** manteniendo la atribución original.
- Se agregan constantes de rendimiento: `PERF_MODE_PERFORMANCE` (25%), `PERF_MODE_BALANCED` (50%, default), `PERF_MODE_QUALITY` (100%), `DEFAULT_KAWASE_PASSES` (`3.0`), `DEFAULT_MAX_KAWASE_PASSES` (`6`), `DEFAULT_MAX_BLUR_RADIUS` (`40.0`).
- Se agregan a `struct composite_blur_filter_data`:
  - Render targets persistentes reutilizables: `downscale_texrender`, `kawase_residual_render`, `mask_source_render` y tracking de formato (`background_texrender_format`, `mask_source_render_format`).
  - Handles cacheados de parámetros de shaders: `param_kawase_down_image`, `param_kawase_down_texel_step`, `param_kawase_up_image`, `param_kawase_up_texel_step`, `param_mix_image`, `param_mix_image2`, `param_mix_ratio`, `param_composite_image`.
  - Estado de `OBS PERFORMANCE MODE`: `perf_mode`, `perf_mode_last`, `downscale_factor`, `max_kawase_passes`, `max_blur_radius`.

### `src/blur/dual_kawase.c`
- **Cero asignaciones por frame en mezclas residuales:** se reemplaza la destrucción por frame de `base_render` por un intercambio limpio con el render target persistente `data->kawase_residual_render`.
- **Caché de uniforms:** `load_dual_kawase_down_sample_effect()` y `load_dual_kawase_up_sample_effect()` cachean `image` y `texel_step`, eliminando búsquedas por string en cada pasada.
- **Límites seguros configurables:** el bucle de downsampling respeta `max_kawase_passes` y `max_blur_radius`.
- **Validación de dimensiones GPU:** `w` y `h` se aseguran `>= 1` en `down_sample()`, `up_sample()` y `mix_textures()`, cortando el bucle antes de dimensiones nulas.

### `src/obs-composite-blur-filter.c`
- **Downscaling Inteligente (`compute_scaled_dim`, `get_input_source_scaled`, `downsample_texture_to_texrender`):**
  - **Sin máscara (ruta rápida):** captura la fuente directamente a resolución reducida (50% o 25%), ejecuta todo el desenfoque en esa resolución y deja que `draw_output_to_source()` escale de vuelta al tamaño original usando el sampler `Filter = Linear` de `render_output.effect` (0 pasadas extra de upscaling).
  - **Con máscara activa:** captura la entrada a resolución completa para preservar nítida la zona sin desenfoque, reduce a `downscale_texrender`, procesa el blur reducido y compone la máscara a resolución completa.
  - Dimensiones alineadas a números pares (`>= 16` cuando la fuente lo permite) para óptimo rendimiento en GPU.
- **Dual Kawase como algoritmo predeterminado:** `composite_blur_defaults()` configura `perf_mode = 50%`, `blur_algorithm = Dual Kawase`, `kawase_passes = 3.0`, `max_kawase_passes = 6`, `max_blur_radius = 40.0 px`, `radius = 8.0 px`. Todos los demás algoritmos (Gaussian, Box, Pixelate, Temporal), máscaras y composición se mantienen 100% funcionales.
- **Procesamiento inteligente (compatible con la API de OBS):**
  - Verificación de `obs_source_enabled(filter->context)`, `obs_filter_get_target(filter->context)`, `width == 0 || height == 0`, y protección contra recursividad (`filter->rendering`).
  - Bypass inmediato (`obs_source_skip_video_filter`) cuando el radio/pasadas es `<= 0.01` y no hay máscara, composición de fondo ni transición activa.
- **Sección `OBS PERFORMANCE MODE` en propiedades:**
  - Selector de modo (Rendimiento 25%, Equilibrado 50%, Calidad 100%).
  - Texto informativo dinámico del modo activo.
  - Controles de límite máximo de pasadas Dual Kawase y radio máximo.
  - Botón **Restaurar valores predeterminados (GTX 1650)**.
- **Corrección de fugas en `composite_blur_destroy()`:** se destruyen `downscale_texrender`, `kawase_residual_render`, `mask_source_render`, `vb_gradient`, `vb_smoothed_gradient` y se libera `vector_blur_source`.
- **Reutilización de render targets en `blend_composite()` y `apply_effect_mask_source()`** + corrección del desbalance `gs_blend_state_push/pop`.

### `data/locale/en-US.ini` y `data/locale/es-ES.ini`
- Traducciones completas en inglés y español para toda la sección `OBS PERFORMANCE MODE`.

---

## 3. Impacto Esperado en GPU y VRAM (1080p RGBA8)

| Modo | Resolución Interna | Píxeles Procesados | VRAM Estimada (4 RTs) | Reducción Carga GPU/VRAM |
| :--- | :---: | :---: | :---: | :---: |
| **Original / Calidad (100%)** | 1920 × 1080 | 2,073,600 (100%) | ~33.2 MB | Base (sin fugas por frame) |
| **Equilibrado (50%) [Default]** | 960 × 540 | 518,400 (25%) | ~8.3 MB | **~75% menos** |
| **Rendimiento (25%)** | 480 × 270 | 129,600 (6.25%) | ~2.1 MB | **~93.75% menos** |

---

## 4. Validación Realizada y Pruebas Pendientes en Equipo Real

- **Comprobado:**
  - Compilación nativa **Windows x64 Release (MSVC + CMake)** con dependencias oficiales de OBS Studio 30+.
  - Verificación de dependencias de `obs-composite-blur.dll` mediante `dumpbin /dependents` (incluido en `build_info.txt` / `dll_dependents.txt`).
  - Empaquetado completo con carpeta `data/` (shaders `.effect` y locales `.ini`), instalador con respaldo automático y script de restauración.
- **Pendiente de medición en tu PC Windows con GTX 1650:**
  - Este entorno de compilación no cuenta con tu GPU física GTX 1650 ni una sesión interactiva de OBS Studio.
  - Para medir los números reales en tu equipo, abrí **OBS → Paneles → Estadísticas** (FPS, tiempo medio de renderizado, fotogramas perdidos por retraso de renderizado) y el **Administrador de tareas → Rendimiento → GPU / VRAM** probando los modos **100%**, **50%** y **25%**.
