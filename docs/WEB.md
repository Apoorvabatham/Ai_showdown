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
- **Shader compiling.** A browser compiles a shader when something is first drawn with it, and
  Godot makes one per combination of material options. The game had hundreds, so the first super
  froze for 12 s. `WebLook` and `WebReduce` (scripts/web/) reduce all materials to about 25 kinds
  as they enter the game; addons/web_export does the same to the stored scenes, in the Web export
  only. The title screen draws every kind once (data/web_materials.json), and before a round both
  fighters' super and victory scenes are drawn once behind a curtain (`WebLook.rehearse`).
- **Particles.** GPU particles cost about 5 s of compiling per kind; CPU particles stand in.

After adding materials, stages or supers, run `tools/list_web_materials.gd` again (its header says how).

`-- --web-skin` with `--rendering-method gl_compatibility` shows the web look in a desktop window.

## Measured on 2026-12-20 (laptop, Intel UHD, headless Edge, Direct3D 11)

| Frozen time (frames over 0.25 s) | 19 December | First visit | Later visits |
|---|---|---|---|
| Title screen, with a progress bar | - | about 20 s | 2 to 5 s |
| Loading a fight | 22 s | about 14 s | 3 to 10 s |
| First super | 12.4 s | 0 to 0.8 s | 0 to 0.6 s |
| Second super | 1.5 s | 0 to 0.5 s | 0.3 to 0.6 s |
| K.O. and victory | 3.9 s | about 1.5 s | about 0.8 s |

Fights run at 25 to 28 fps there. The files came from this computer; a real download of about
95 MB adds its own time. Other computers will differ.

## Open

1. The first visit compiles shaders for about 20 s on the title screen.
2. Not tested in a browser: sound, gamepads, saves, Firefox, Safari, phones. All modes pass
   `playthrough_all_modes.gd -- --web-skin` on the desktop.
