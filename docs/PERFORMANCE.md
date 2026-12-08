# Performance

How to measure the frame rate, what the graphics presets change, and the latest
known numbers. Everything here is **visual only**: the fight simulation is a
deterministic 60 Hz rollback and never reads the graphics preset.

Both tools are cosmetic probes. They need a real GPU renderer (a window, not
`--headless`) and, for stable numbers, an otherwise idle machine.

## Run them through godot-q

On the owner's laptop, run Godot **only** through the wrapper
`C:\Users\batha\.local\bin\godot-q.cmd` (same arguments as `godot`). It allows at
most two Godot jobs machine-wide and runs them at low priority. Never start two
Godot runs in parallel.

The tools take their arguments after a `--` separator (Godot user args):

```bat
godot-q.cmd --path . -s res://tools/perf_stages.gd -- seconds=15 graphics=high
godot-q.cmd --path . -s res://tools/perf_ab.gd -- stage=server_farm graphics=medium seconds=3
```

## Per-stage sweep: `tools/perf_stages.gd`

Runs a CPU-vs-CPU fight on **every** `GameState.STAGES` entry for ~15 s at
1280×720 windowed and prints, per stage, the average FPS, 1 %-low FPS, draw
calls, primitives and node count, then a summary table.

| Argument | Default | Meaning |
|---|---|---|
| `seconds=<float>` | `15` | Measure time per stage (after a 120-frame warm-up). |
| `graphics=low\|medium\|high` | `high` | Preset to measure under. |

Example:

```bat
godot-q.cmd --path . -s res://tools/perf_stages.gd -- seconds=15 graphics=medium
```

Output lines look like:

```
PERF Server Farm: avg 31.2 fps, 1% low 24.8 fps, draws 1840, prims 512000, nodes 3120
...
PERF SUMMARY (stage | avg fps | 1% low fps | draw calls | primitives | nodes)
```

## A/B toggle probe: `tools/perf_ab.gd`

Starts a fresh CPU-vs-CPU fight for each row, switches one feature off, and
measures FPS plus GPU and render-CPU frame time. Reloading the fight per row
keeps every row in the same fight phase, so rows are comparable.

| Argument | Default | Meaning |
|---|---|---|
| `stage=<name>` | `server_farm` | Stage scene name (`scenes/stages/<name>.tscn`). |
| `graphics=low\|medium\|high` | `medium` | Preset to measure under. |
| `seconds=<float>` | `3` | Measure time per row. |
| `only=a,b` | (all rows) | Ordered subset of rows; repeats allowed (quote `"only=..."` when a name has spaces or `>`). |
| `shots=<abs dir>` | (none) | Also save a JPG of every row into this directory. |

Example — measure just the two rows that mattered for Server Farm:

```bat
godot-q.cmd --path . -s res://tools/perf_ab.gd -- stage=server_farm graphics=medium seconds=3 "only=ssr off,shadows off"
```

Rows (default order): `baseline`, `fog off`, `ssr off`, `glow off`, `sky->color`,
`shadows off`, `reflprobe off`, `omni/spot off`, `dirlights off`, `particles off`,
`labels off`, `hide Retheme`, `hide Geometry`, `hide Lights`, `fighters hidden`,
`baseline`. Extra labels the script also understands: `legacy` (undo the MEDIUM
shadow/SSR trims), `ssr rough off`, `spots off`, `omni off`, `ssr 4 steps`, and
`hide <NodeName>` for any node under the stage.

Output lines look like:

```
AB ssr off            31.2 fps  gpu  12.4 ms  rcpu  3.1 ms  draws  1102  prims  310144
```

`gpu` is the measured GPU render time and `rcpu` the render-CPU time per frame;
lower is better. `only=` is an ordered list, so a row name may appear twice.

## What the graphics presets change

`Settings` (`scripts/autoload/settings.gd`) has three presets — `LOW`, `MEDIUM`,
`HIGH` (default `HIGH`). Two functions apply them:

- `apply_graphics(viewport)` — the viewport side: MSAA, anti-aliasing and 3D
  render scale.
- `apply_graphics_to_stage(stage)` — the stage side, called by every stage when it
  enters the tree: environment, shadows, particles and reflection probes.

### Viewport (`apply_graphics`)

| | Low | Medium | High |
|---|---|---|---|
| MSAA | off | 2× | 4× |
| Screen-space AA | FXAA | off | off |
| 3D scale | 0.75 × cap | 0.85 × cap | 1.0 × cap |
| Scaling | bilinear | bilinear | bilinear |

The scale is the resolution cap (`Options → Resolution`, 720p…Native) times the
preset factor, floored at 0.25. The 3D image is scaled up; menus, HUD and text stay
sharp.

### Stage (`apply_graphics_to_stage`)

`HIGH` returns immediately — the stage is left as authored. `LOW` and `MEDIUM`
both:

- turn **screen-space reflections (SSR) off** (the reflection probe still gives
  the floor its reflections; only the live fighter mirror image is lost),
- keep the **first shadowed light** (the key light) and disable the rest,
- turn a sun/moon shadow into a **single orthogonal cascade** with a short
  max distance (≤ 11 m) instead of four cascades.

`LOW` additionally duplicates the environment and disables **volumetric fog** and
**glow**, hides **reflection probes**, and stops and hides **ambient particles**.
`MEDIUM` keeps fog and glow but halves the ambient particle amount
(`amount_ratio = 0.5`).

### First launch and auto preset

On the first launch (no `settings.cfg`) the preset follows the GPU
(`_graphics_for_gpu` / `graphics_for_adapter`):

| GPU | Preset |
|---|---|
| Software / CPU renderer (`llvmpipe`, `swiftshader`, `warp`, …) | Low |
| Integrated or virtual GPU | Medium |
| Dedicated GPU | High |
| Unknown | Medium (or High if the name matches GeForce/RTX/GTX/Quadro/Radeon RX/Pro/Arc A) |

While **Auto** is on (the default), a fight that stays under `AUTO_MIN_FPS`
(42 fps) for `AUTO_SAMPLE_SECONDS` (5 s), after a `AUTO_WARMUP_SECONDS` (2.5 s)
warm-up, steps the preset down one level live and remembers it. Picking a preset
in **Options** turns Auto off.

## Latest known numbers

Measured on **Intel UHD** integrated graphics at **1280×720**, `MEDIUM` preset:

| Stage | Result |
|---|---|
| Server Farm | 25.7 → **31.2 fps** after SSR off + one short shadow cascade |
| Other stages | ~**39 fps** average |

The Server Farm gain came from the two `MEDIUM` stage trims above (SSR off and a
single short sun-shadow map); `tools/perf_ab.gd` is the probe that isolates each
one.