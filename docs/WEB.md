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
| Spectators | character models | simple stand-ins |
| Graphics | by GPU | Low, 720p, no shadows, at most 4 lights per object |
| Fabric maps | 2K | 1K |
| Quit button | yes | no |
| Renderer | Forward+ | Compatibility (WebGL 2), single-threaded |

The differences live in the `Web` preset's `exclude_filter` (export_presets.cfg), the `.web` settings in
project.godot and the `OS.has_feature("web")` checks in scripts/.

## Measured on 2026-12-19 (laptop, Intel UHD, browser window minimized)

| | First export | Now |
|---|---|---|
| Data pack | 245 MB | 88 MB, plus 38 MB engine (9 MB gzipped) |
| Frame in a Server Farm fight | 210 ms | 97 ms |
| Freeze before the first fight | 28 s | 22 s |

A minimized window is the worst case; measure again in a visible one. One simulation step costs
0.3 to 3 ms, so drawing is the bottleneck. The same renderer runs natively at 33 to 57 fps on this
laptop (`perf_stages.gd graphics=low --rendering-method gl_compatibility`).

## Open

1. The freeze before the first fight: shader compiling. Fewer material variants, or compile them
   during character select.
2. Fights look darker than on desktop: raise the ambient light for the Compatibility renderer.
3. Not tested: sound, gamepads, Arcade, Story, supers, saves, Firefox, Safari, phones.
