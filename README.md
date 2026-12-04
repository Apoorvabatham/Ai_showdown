# AI Showdown

A parody 2-player 3D fighting game in which caricatures of AI-industry public personas settle the future of AI in the ring. A fun parody project built in **Godot 4.7**, forked from [clintcan/3d-fighter](https://github.com/clintcan/3d-fighter).

![AI Showdown key art](assets/ui/splash.png)

> **Parody. Not affiliated with or endorsed by any real person or company.**
> The satire targets public personas and ideas only.

<<<<<<< HEAD
New to the game? Read the [Player FAQ](docs/FAQ.md) and the [Fighter Guide](docs/FIGHTERS.md).
=======
New to the game? Read the [Player FAQ](docs/FAQ.md) or the [Game Modes guide](docs/MODES.md).
>>>>>>> relay/k-modes-doc

## Features

- **11 fighters**: 10 AI-industry caricatures plus AGI, the final boss. Each has unique specials, supers and outfits.
- **4 stages**: Server Farm, Mensa, Senate Hearing Room and GPU Foundry.
- **One-button specials and cinematic supers**: Full moveset with no motion inputs required.
- **Six game modes**: Story campaign, Vs CPU, Versus (2-player), Quick Match, Arcade ladder, and Training.
- **Easy by default**: CPU difficulty starts on Easy; adjustable in Options. "How to play" card shows controls on first launch and from the pause menu.

## Screenshots

| | |
|---|---|
| ![Title screen](docs/screenshots/title.jpg) | ![Character select](docs/screenshots/character_select.jpg) |
| *Eleven parody personas enter; only one gets Series B.* | *Dario Amoday: counters first, cites his constitution second.* |
| ![Stage select](docs/screenshots/stage_select.jpg) | ![VS loading card](docs/screenshots/loading_vs.jpg) |
| *Four arenas, including a billion-dollar cleanroom laser you shouldn't lean on.* | *Jensen Wong vs. Sundar Pickai, plus Senate hearing etiquette tips.* |
| ![Fight in Mensa](docs/screenshots/fight_mensa.jpg) | ![Leather Jacket Tornado](docs/screenshots/super_jacket_tornado.jpg) |
| *Peer review in the campus cafeteria: Reviewer Two strikes hard.* | *The more you buy, the more you spin (0% discounts).* |
| ![1986 Backpropagation](docs/screenshots/super_lecture_hall.jpg) | ![Tesla Man victory on Mars](docs/screenshots/victory_tesla.jpg) |
| *Sent back to 1986 for a mandatory backpropagation refresher.* | *420x secured: first principles say the GPUs fit on the rocket.* |

## Roster

Fighters have individual builds (height, belly, slim or heavy), glasses, hair pieces and shoes, defined per fighter in the roster builder.

![Roster model sheet](docs/screenshots/roster.jpg)

| id | Name | Kit (original moveset) | Super |
|---|---|---|---|
| ram | Ram Altman | mira | Scaling Law (powers up with the "Add More Compute" stance) |
| tesla | tesla man | rhea | Rocket Launch |
| dario | Dario Amoday | lian | Constitutional Shield (counter stance: Refusal Stance) |
| zuckerbot | Mark Zuckerbot | valka | Metaverse Trap (grab) |
| jensen | Jensen Wong | kenji | Leather Jacket Tornado |
| yann | Yann LeCant | brutus | It's Just Autocomplete |
| geoff | Geoff Hintoff | aelia (super armour) | I Regret Nothing... Wait |
| sundar | Sundar Pickai | kenji (tankier, slower) | 404 Not Found |
| donald | Donald Tarrif | valka (heavier) | Shower of Tariffs |
| xi | Xi Winping | aelia | Open-Source Squad |
| algorithm | AGI (final boss) | rhea | Engagement Loop |

Each fighter also has a themed Power move that throws an animated object. Mark Zuckerbot's Power slot is **Like Bomb**, a pair of blue thumbs-up projectiles (`data/moves/zuckerbot/like_bomb.tres`; ROADMAP §2).

## Stages

The stages have had a realism pass (lighting, materials and props).

- **Server Farm**: the original rooftop, rethemed.
- **Mensa**: a university cafeteria, rethemed from the dojo.
- **Senate Hearing Room**: the boxing ring, with the ropes replaced by a railing.
- **GPU Foundry**: the night market, turned into a semiconductor cleanroom with an EUV scanner, wafer pods and bunny-suit technicians.

The retheme code is `scripts/stages/stage_retheme.gd`; the scenes `scenes/stages/server_farm.tscn`, `mensa.tscn`, `senate.tscn` and `foundry.tscn` inherit the originals.

See the [Stage Guide](docs/STAGES.md) for a player-facing guide to every stage, with blurbs, props, crowd types and sample shouts.

## Controls

The full reference for both players — every key and gamepad button, Power + direction
specials, the Super meter and remapping — is in [docs/CONTROLS.md](docs/CONTROLS.md).

| | Keyboard (P1) | Gamepad |
|---|---|---|
| Move / jump / crouch | W A S D | Left stick / D-pad |
| Light / Heavy Punch | U / I | X / Y |
| Light / Heavy Kick | J / K | A / B |
| Power special | O | LB |
| Super | P | RT |
| Sidestep | L | RB |
| Pause & move list | Esc | Start |

- **Power specials:** the Power button fires the fighter's signature special; hold a direction (forward, back or down) with Power for the other specials. **Super** fires the super once the meter is full. No motion inputs to learn; the pause menu lists each fighter's moves.
- **Player 2** uses the arrow keys with numpad 4/5 (punches), 1/2 (kicks), 7/8 (Power/Super) and 6 (sidestep), or a second gamepad. On keyboards without a numpad the fallback keys are `[` `]` (punches), `;` `'` (kicks), `\` (Power), `=` (Super) and `/` (sidestep).
- **Remapping:** every key and gamepad button can be changed per player in **Options → Controls**.

## Power-move voice drop-in

Put one audio file per fighter at `assets/audio/voice/fighters/<id>_super_1.ogg` (`.wav` and `.mp3` also work). Extra takes `_2` to `_8` are picked at random.

The 11 ids: `ram`, `tesla`, `dario`, `zuckerbot`, `jensen`, `yann`, `geoff`, `sundar`, `donald`, `xi`, `algorithm`. For example `ram_super_1.ogg`, `tesla_super_1.ogg`, ... `algorithm_super_1.ogg`.

- Open the project in the Godot editor (or run `godot --headless --path . --import`) so the file is imported.
- Optional: `python tools/build_voice_envelopes.py` (needs ffmpeg) makes the mouth move with the voice.
- Without a file, supers are silent; special and KO shouts fall back to an original male fighter's voice (`CharacterData.voice_fallback`).

## Run from source

Requires **Godot 4.7** with a Vulkan-capable GPU.

```bash
godot -e --path .   # open in the editor
godot --path .      # run the game
```

## How the roster is built

- The original 8 fighters live in `data/kits/` (movesets, CPU personalities, showcase routines). The engine regression tests run against them via `GameState.use_engine_content()`.
- `data/characters/<id>.tres` is generated by `godot --headless --path . -s res://tools/build_showdown_roster.gd`. It copies kit moves into `data/moves/<id>/`, renames specials and scales damage (`CharacterData.kit` names the source kit).
- **Outfits:** `tools/build_outfits.gd` (`_showdown_specs`): suits with ties, sweaters, tee and jeans, leather jacket, hoodie, cardigan, glowing bodysuit.
- **Portraits and cut-ins:** `tools/render_portraits.gd`, `tools/render_cutins.gd`.
- **Key art:** `tools/render_key_art.gd`, then `python tools/build_showdown_art.py` (logo, splash, wallpaper, icon; Inter Display font, OFL).
- **Stage thumbnails:** `tools/render_stage_thumbs.gd`. **Screenshots:** `tools/render_screenshots.gd`.

Rendering tools need a renderer:

```bash
xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . -s res://tools/<tool>.gd
```

Design notes for the original kits are in [docs/characters](docs/characters/README.md). Assets are committed as normal files (no Git LFS).

## Tests

```bash
godot --headless --path . -s res://tests/sim_test.gd   # exit code 1 on failure
```

The suite runs the original engine tests on the kits plus AI Showdown checks: all 11 fighters load with moves and a super, a CPU-vs-CPU match finishes for each, the stages, and the disclaimer.

[Balance doc](docs/BALANCE.md) — how CPU-vs-CPU balance is measured, target bands, and history.

## Build releases

This needs the Godot 4.7.2 export templates for Windows, macOS and Linux, plus Python 3.

```bash
python tools/build_release.py all                     # Windows + macOS + Linux -> dist/
python tools/build_release.py windows linux           # any subset
python tools/build_release.py all --test              # run the tests first, stop on failure
python tools/build_release.py all --version 0.3.0 --test --notarize   # full release
```

| Output | Contents |
|---|---|
| `dist/AIShowdown-v<ver>-windows.zip` | Single exe plus README; smoke-tested |
| `dist/AIShowdown-v<ver>-macos.zip` | Universal `.app`, signed with Developer ID; `--notarize` notarizes and staples it |
| `dist/AIShowdown-v<ver>-linux.tar.gz` | x86_64 binary plus README; smoke-tested in WSL when available |

Mac signing reads its credentials from `%USERPROFILE%\AppleDeveloper`, which stays outside the repo. Use `--no-sign` for a local unsigned build.

## Project layout

```
scripts/   gameplay (fighter, AI, camera, FX, UI, arcade, training)
scenes/    menus, fight scene, stages
data/      kits (original movesets), characters and moves (generated)
tools/     generators (roster, outfits, art, screenshots) and build_release.py
tests/     headless simulation tests
```

How the code fits together: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
Measuring FPS and what the graphics presets change: [docs/PERFORMANCE.md](docs/PERFORMANCE.md).

## Credits and license

Based on [3D Fighter](https://github.com/clintcan/3d-fighter) by Clint Christopher Canada (MIT / CC BY 4.0). The main menu's **Credits** screen (`scripts/ui/credits_screen.gd`) shows the title, the 3D Fighter credit, the parody disclaimer and the third-party asset credits read from `assets/CREDITS.md`.

- **Code:** [MIT License](LICENSE).
- **Original assets:** [CC BY 4.0](LICENSE-ASSETS.md).
- **Third-party assets:** keep their own licenses; the full list is in [assets/CREDITS.md](assets/CREDITS.md).

Made with [Godot Engine](https://godotengine.org).

## Contributing

See [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) for how to add or change fighters, moves, voices, stages and title art.
