# Browser version (itch.io)

A toned-down build that runs in a browser tab. **Prototype: not published.** Publishing needs the
owner's yes (the real logos on shirts could bring a takedown request).

## Build and try it

```pwsh
C:\Users\batha\.local\bin\godot-q.cmd --headless --path . --export-release Web build/web/index.html
python -m http.server 8060 --bind 127.0.0.1 --directory build/web
```

Open <http://localhost:8060>. Keep the window in view: browsers pause hidden pages.

## What differs from the desktop game

| | Desktop | Browser |
|---|---|---|
| Fighters | 11 | 11 |
| Stages | 4 | 2 (Server Farm, Senate Hearing Room); Story fights elsewhere move to Server Farm |
| Spectators | character models | flat pictures of them (tools/render_spectators.gd) |
| Graphics | by GPU | Low, 720p, no shadows, light per vertex, at most 4 lights per object |
| Fighters' faces | expressions, blinking, lip movement | resting expression |
| Fabric maps | 2K | 1K |
| Quit button | yes | no |
| Renderer | Forward+ | Compatibility (WebGL 2), single-threaded |

The differences live in the `Web` preset's `exclude_filter` (export_presets.cfg), the `.web` settings in
project.godot and the `OS.has_feature("web")` checks in scripts/.

## Why it is built this way

Browsers on Windows run WebGL over Direct3D 11. Measured there (Intel UHD laptop, headless Edge):

- **Skinning.** Godot's WebGL renderer skins characters with transform feedback, which stalls on
  Direct3D 11: 10 to 15 fps with two fighters, 34 without. The same build on Vulkan ran at 31 to 40.
  `WebSkin` (scripts/fighter/web_skin.gd) skins them in their own vertex shader instead.
- **Draw calls.** The Senate had about 650. `WebStage` (scripts/stages/web_stage.gd) joins still
  meshes by material when the stage loads: about 100 are left.
- **Shader compiling.** Lit-per-pixel shaders took 2 to 4 s each on a first visit; per-vertex ones
  take about 0.4 s (`force_vertex_shading.web`). Particles share one shader, compiled before the round.

`-- --web-skin` with `--rendering-method gl_compatibility` shows the web look in a desktop window.

## Measured on 2026-12-19

| | First export | Now |
|---|---|---|
| Data pack | 245 MB | 89 MB, plus 38 MB engine (9 MB gzipped) |
| Menu appears, first visit / later | 74 s / 14 s | 16 s / 12 to 15 s |
| Freeze before the first fight, first visit / later | 43 s / 5 s | 16 s / 5 to 7 s |
| Fight | about 10 fps | 17 to 28 fps, with dips when a new effect first appears |

The files came from this computer; a real download adds its own time. Other laptops will differ.

## Open

1. The first visit still compiles shaders for about 16 s before the first fight.
2. Not tested: sound, gamepads, Arcade, Story, supers, saves, Firefox, Safari, phones.
