# Troubleshooting

## System Requirements

**Renderer**: The game uses Godot 4.7.2's default rendering pipeline. The export presets target:
- **Windows Desktop**: DirectX 11 (angle) or OpenGL 3.3 depending on driver
- **macOS**: OpenGL 4.1 / Metal
- **Linux**: OpenGL 3.3
- **Web**: WebGL 2

The `export_presets.cfg` defines four export configurations (Windows Desktop, macOS, Linux, Web) with texture formats and target architectures appropriate for each platform.

## Graphics Presets

The game offers three graphics presets, configured in `scripts/autoload/settings.gd`:

| Feature | Low | Medium | High |
|---|---|---|---|
| **Resolution scale** | 75% of window cap | 85% of window cap | 100% (native) cap |
| **MSAA** | disabled | 2× MSAA | 4× MSAA |
| **Screen-space AA** | FXAA | Off | Off |
| **Glow** | Off | On | On |
| **Volumetric fog** | Off | On | On |
| **Reflection probes** | Off | On | On |
| **Ambient particles** | Off | Half amount | Full amount |
| **Extra shadows** | Off | One shadowed light | All shadows |

### First-launch auto preset

On first launch (no `settings.cfg` present), the preset automatically follows the GPU type:

| GPU type | Auto preset |
|---|---|
| Software / CPU renderer (`llvmpipe`, `swiftshader`, `warp`, …) | **Low** |
| Integrated or virtual GPU | **Medium** |
| Dedicated GPU | **High** |
| Unknown | **Medium** (or **High** if the name matches GeForce/RTX/GTX/Quadro/Radeon RX/Pro/Arc A) |

While **Auto** is on (the default), if a fight stays below **42 fps** for **5 seconds** after a **2.5 second** warm-up, the preset steps down one level live and remembers the choice. Picking a preset in **Options → Graphics** turns Auto off.

## Slow Performance

If the game runs slowly:

1. **Lower the graphics preset** to **Low** or **Medium** in **Options → Graphics**.
2. The largest FPS gains come from:
   - Moving from **High** to **Medium** (FXAA instead of MSAA, 85% resolution)
   - Moving from **Medium** to **Low** (FXAA, 75% resolution, no glow/fog/probes/ambient particles)
3. See [`docs/PERFORMANCE.md`](docs/PERFORMANCE.md) for per-stage frame time measurements and A/B probes that isolate the impact of each feature (SSR, shadows, glow, particles, etc.).

Settings are saved in `user://settings.cfg`. On Windows, the full path is:

```
%APPDATA%\Godot\app_userdata\AI Showdown\settings.cfg
```

(Project name **AI Showdown** comes from `project.godot` `config/name`.)

**To reset settings**: Delete `settings.cfg` from that folder, or delete the entire `AI Showdown` app_userdata folder. The game will regenerate default settings on next launch.

## Gamepad Not Detected / One Gamepad in Versus

- Ensure your gamepad is connected before launching the game (the Input autoload probes devices at startup).
- In **Versus** mode with only one gamepad, go to **Options → Gamepad** and enable **"Swap Gamepads"** (sets `swap_pads := true`). This assigns Gamepad 1 to Player 2, allowing a single pad to control Player 2.
- All gamepad buttons can be remapped in **Options → Controls**.

## Audio Volume Options

The following volume sliders are available in **Options → Audio**:

| Slider | Default | Range |
|---|---|---|
| Music volume | 0.7 | 0.0 – 1.0 |
| SFX volume | 0.9 | 0.0 – 1.0 |
| Voice volume | 1.0 | 0.0 – 1.0 |
| Ambience volume | 1.0 | 0.0 – 1.0 |

Settings are persisted to `user://settings.cfg` alongside the graphics and display settings.

## Reporting a Bug

If you find a bug, please report it on the GitHub Issues page:

<https://github.com/Apoorvabatham/Ai_showdown/issues>

The project is a fork of [clintcan/3d-fighter](https://github.com/clintcan/3d-fighter). Include the game version (`0.10.3`, shown in the title screen or via `project.godot`), your operating system, graphics renderer, and steps to reproduce.

---

