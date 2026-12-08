# Architecture guide

A map of AI Showdown for a new developer: what the pieces are, how a fight runs, and where
to make a change. Read [TASKS.md](TASKS.md) (ownership), [HANDOFF.md](HANDOFF.md) (setup and
traps) and [CONTRIBUTING.md](CONTRIBUTING.md) (fields) alongside this. Godot 4.7.2, all
GDScript; the entry point is `scenes/title.tscn`.

## The shape of the project

| Path | What lives there |
|---|---|
| `scripts/fighter/` | `Fighter`, input, controllers, projectile, model, move data |
| `scripts/fight_manager.gd` | the fight scene root and the 60 Hz simulation loop |
| `scripts/ai/` | the CPU opponent and the training dummy |
| `scripts/supers/` | super cinematics, victory scenes, projectile looks |
| `scripts/stages/` | stage base class, ambience, rethemes |
| `scripts/stage_life/` | crowd actors, shouts, events |
| `scripts/ui/` | menus, character/stage select, HUD, options, credits |
| `scripts/autoload/` | global singletons (see below) |
| `scripts/net/`, `scripts/replay/` | rollback netcode, spectator feed, replays |
| `data/` | content resources; `characters/`, `moves/`, `kits/`, `npcs/`, `story/` are generated |
| `tools/` | generators, renderers, release gate, end-to-end playthrough |
| `tests/sim_test.gd` | the headless combat regression suite |

Autoloads (`project.godot`, in tree order): `GameState` (roster, mode and selections),
`Audio`, `InputSetup`, `Settings` (options in `user://`), `Net` (online play). Autoloads tick
before scene nodes, so `Net` has the remote input ready before the fight's physics runs.

## Two kinds of code: simulation and presentation

This is the most important rule in the codebase. **The simulation** is the fight's gameplay
state, advanced in fixed 60 Hz ticks. It must be deterministic: the same starting state and
inputs must always produce the same result. That is what makes rollback netcode, replays,
CPU-vs-CPU tests and seeded AI work. **Presentation** is everything you see and hear: models,
particles, camera moves, sounds, speech bubbles, super scenes. It reads the simulation and
never writes to it. Rollback re-runs frames that were already displayed; if an effect could
change gameplay, re-running a frame would change the outcome.

How the code keeps them apart:

- `FightManager.step()` is the only place a tick advances. It never uses `_delta`; one call
  is exactly one tick. `Fighter.tick()` changes gameplay; `Fighter._process()` only animates.
- `FightManager.cosmetic(handler)` wraps a signal handler so it is skipped while
  `FightManager.resimulating` is true. `FightFx`, the camera, the HUD, stage ambience and the
  stage crowd all connect this way.
- Simulation randomness uses the seeded match/AI generator (`GameState.match_seed`). Purely
  cosmetic choices (victory pose, which shout) use their own `RandomNumberGenerator`.
- Rollback snapshots are explicit. `FightManager.save_state()` stores round flow and both
  fighters; `Fighter.save_state()` stores the fields in `Fighter.SIM_FIELDS`, plus transform,
  input buffer and projectiles; `Projectile.save_state()` stores one shot. **If you add a
  field that gameplay reads or writes, add it to `SIM_FIELDS`** (or the matching manager/
  projectile snapshot) or netcode will desync. `FightManager.checksum()` hashes a snapshot
  portably (resources by path) so peers detect desyncs.

## One tick, in order

`FightManager.step()` (called from `_physics_process`, or directly by netplay) runs a fixed
order so trades and timers are reproducible:

1. `_update_view()` — keeps the logical camera side-on to the fight axis. `view_dir` is
   simulation state because it decides which way left/right map.
2. `fighter.read_input()` — the controller returns one packed input (`InputBuffer`), pushed
   into the fighter's buffer.
3. If a super/cinematic freeze is active, count it down and return: inputs keep buffering,
   nothing else moves.
4. `fighter.tick()` — the state machine (neutral, walk, jump, dash, attack, hitstun, throw,
   knockdown, wall splat, KO, ...), including movement, hitstop, meter and move timing.
5. `_tick_projectiles()`, `_resolve_pushboxes()`, `_resolve_throws()` — shots, body
   separation, throws and command grabs.
6. `_resolve_hits()` — collect every connecting body/projectile hitbox first, then apply
   them, so simultaneous hits trade. Hits, blocks, counters, armour, reflections, reversals,
   meter and cinematic triggers happen here.
7. `_tick_round()` — round phases, timer, K.O. detection, round/match results.
8. `ticked.emit()` — cosmetic listeners and the replay recorder measure frame data here.

Inputs come from a `FighterController`: `PlayerController` reads the Input Map,
`AIController` produces the same packed inputs with a seeded RNG, `NetInputController` feeds
the input chosen by `RollbackSession`, and training/demo have their own controllers. All of
them play by the same rules.

## How a fight is set up and run

`FightManager._ready()`:

1. Fills missing selections (`GameState.ensure_selections()`), takes the stage node the
   loading screen preloaded (or loads it), and adds it.
2. Creates the AI and dummy controllers, spawns P1 (`PlayerController.new("p1_")`) and P2.
   P2's controller depends on the mode: AI, a second local player, training dummy, or
   `NetInputController` for online/replay. Mirror matches give P2 the alternate look.
3. Connects fighter signals, sets up the HUD, camera, `FightFx`, `SuperScenePlayer`,
   `VictoryScenePlayer` and `StageCrowd.attach(self)`, then the mode extras (training tools,
   demo driver, replay recorder/netplay, pre-fight intro) and calls `start_match()`.

`start_match()` resets score, meters and round state, then calls `_start_round()`. Round flow
is a small state machine in `FightManager.Phase`:

- `INTRO` (`INTRO_TICKS`, 110): "ROUND N", then "FIGHT!".
- `FIGHT`: input unlocked, 99 s timer, K.O. or time-out.
- `ROUND_OVER` (`ROUND_OVER_TICKS`, 210): winner pose, then next round or match end.
- `MATCH_OVER`: victory animation, camera cinematic, win quote, result menu.

A match is best of 3 (`GameState.ROUNDS_TO_WIN = 2`; `QUICK` is one round). Training and demo
are endless (no timer, no K.O.). Arcade and Story hook into round/match transitions;
`MAX_ROUNDS` (5) turns an unresolved tie into a draw. Modes live in `GameState.Mode`
(`VS_CPU`, `VERSUS`, `TRAINING`, `ARCADE`, `ONLINE`, `DEMO`, `REPLAY`, `QUICK`, `STORY`);
`FightManager` asks helpers (`is_versus()`, `is_training()`, ...) instead of checking it.

## How a fighter is defined

A fighter is a `CharacterData` resource in `data/characters/<id>.tres`: look (model, hair,
outfit, face, posture), stats, lines, victory animations and an array of `MoveData` moves.
`CharacterData.kit` names the original kit it is built on, which supplies the CPU personality
and showcase routine via `lookup()`.

`MoveData` is the frame data: input notation (`"LP"`, `"2HK"`, `"236P"`, `"236236P"`,
`"~followup"`), animation clip, startup/active/recovery ticks, damage, hit level,
hitstun/blockstun, knockback, cancels, projectiles, supers, cinematics and flags (armour,
reversal, command grab, focus, dive, teleport, meter drain...).

`data/` is generated. Never hand-edit `data/characters/`, `data/moves/`, `data/kits/`,
`data/npcs/` or `data/story/`; change the generator and re-run it:

1. `tools/build_movesets.gd` — source of truth for the original cast. `BASE` defines the
   shared normals; `CHARACTERS` adds per-kit tuning, signature moves and specials. Writes
   `data/moves/<kit>/*.tres` and the stats/move lists in `data/kits/<id>.tres`.
2. `tools/build_showdown_roster.gd` — reads `data/kits/`, then for each `ROSTER` entry copies
   the kit's moves into `data/moves/<fighter>/`, renames specials/supers, scales damage and
   applies the look and stats. `tools/showdown_movesets.gd` is the per-fighter gameplay
   override layer (`remove`, `tweak`, `add`, `stats`). Output: `data/characters/<id>.tres`.
3. `tools/build_npcs.gd` — `data/npcs/<id>.tres`, look-only people for stages.
4. `tools/build_story_scripts.py` — `data/story/<id>.json` for Story mode.

At runtime `Fighter.setup()` indexes specials by motion and builds the one-button Power
slots (`EasySpecials`), so simulation, move list and character select agree. The `Fighter`
node runs the state machine in `tick()`; its visual model (`FighterModel`) is separate. The
CPU (`AIController`) has difficulty profiles and per-kit personalities; it reads the fight
and returns inputs, never changing fighter state directly.

## Supers and cinematics

A super is a `MoveData` with `super_move = true`; it costs the full meter and starts a
`SUPER_FREEZE_TICKS` (45) freeze. The freeze is simulation state (`freeze_ticks`), so it is
deterministic; the HUD flash, cut-in, camera push-in and sound are cosmetic `super_flash`
listeners.

A super can also be a cinematic: `MoveData.cinematic` names a script in
`scripts/supers/scenes/`, and `cinematic_ticks` is the freeze length. On a clean hit (not
blocked), `_resolve_hits()` freezes the fight for that many ticks and emits
`cinematic_started`; `SuperScenePlayer` then hides the fight, builds the scene far below the
stage and plays its timeline. `SuperScene` scripts use sets from `scenes/supers/sets/`, props
from `assets/props/supers/` (or code-built stand-ins in `SuperStandins`) and sounds from
`assets/audio/supers/`. They are cosmetic and never read simulation state.

`VictoryScenePlayer` works the same way on `match_won`, loading
`scripts/supers/victory/<winner id>.gd`. A victory scene plays in its own set or adds things
to the real stage; it keeps running behind the result menu.

Projectiles show the split clearly: `Projectile` is a simulation object ticked by
`FightManager` (position, direction, lifetime, hit checks, `save_state`), while its orb,
light, trail and modelled looks (`scripts/supers/projectile_looks.gd`) animate in `_process()`.

## Stages and stage life

`Stage` (`scripts/stages/stage.gd`) is the base for every stage scene: `P1Spawn`/`P2Spawn`,
play-area bounds (`bounds_half_extent`, `bounds_depth`), edge behaviour (`edge_style`: wall
splat or ring ropes), fight music and camera occlusion for ring sides.

The original 3D Fighter stages are `scenes/stages/*.tscn`; the AI Showdown stages
(`server_farm`, `mensa`, `senate`, `foundry`) inherit them and add a `StageRetheme` node that
rebuilds props from simple shapes (cosmetic only).

Ambience and people are separate cosmetic layers. `StageAmbience` plays looping ambience,
random one-shots and a crowd reacting to hits, combos, supers and K.O.s. `StageCrowd`
(`scripts/stage_life/`) reads `data/stage_life/<stage>.json`: actors (NPC id, position, pose,
reactions), shouts and events. It is added by `StageCrowd.attach(manager)` only when that JSON
exists, listens through `cosmetic()`, uses its own RNG and does nothing during rollback.

## UI flow

The normal path is:

```
title.tscn -> main_menu.tscn -> character_select.tscn -> stage_select.tscn
           -> vs_screen.tscn -> loading_screen.tscn -> fight.tscn
```

- `title_screen.gd` waits for a button and goes to the main menu.
- `main_menu.gd` chooses the mode (`Vs CPU`, `Quick`, `Arcade`, `Story`, `Versus`,
  `Training`, `Demo`) and routes to character select, or straight to a demo/online menu.
- `character_select.gd` sets `GameState.player_character`/`p2_character`: Training and Quick
  Match skip stage select; Arcade goes to the VS screen; Story to the story screen; the rest
  to stage select.
- `stage_select.gd` sets `GameState.stage_path`; Training goes straight to the loading
  screen, Versus/Arcade/Quick go through the VS screen, online asks the host to pick.
- `vs_screen.gd` shows the matchup, then `GameState.go_to_fight()`. `loading_screen.gd` loads
  the fight scene and stage on worker threads, then switches to `fight.tscn`, handing the
  instantiated stage to `FightManager` through `GameState.take_stage_node()`.

The fight HUD (`scripts/ui/fight_hud.gd`) owns health bars, timer, round pips, combos,
announcements, super meter/flash, result and pause menus; it runs while the tree is paused.
After a match the result menu offers rematch, character select and main menu; Arcade goes to
`arcade_end.tscn`, Story to `story_screen.tscn`, online to the lobby, replay to `replays.tscn`.

## Tests and the release gate

`tests/sim_test.gd` instantiates the real fight scene, drives P1 with a scripted controller
and the dummy/AI for P2, and steps tick by tick. It covers movement, hits, throws, walls, AI,
rounds, every character and special, stages, stage life, supers/victory scenes, story,
online/rollback, replays, menus and graphics. It prints `PASS`/`FAIL` lines, ends with
`N failure(s)`, and exits 1 on failure:

```
godot --headless --path . -s res://tests/sim_test.gd
```

On the owner's laptop, run Godot through `C:\Users\batha\.local\bin\godot-q.cmd` (at most two
jobs machine-wide, low priority) — never several Godot runs in parallel.
`tools/playthrough_all_modes.gd` boots the game and drives every mode and menu screen back to
the main menu, reporting `MODE <name>: OK/FAIL` and exiting 0 only if all pass.

`tools/release_gate.ps1` runs the whole pre-merge/pre-release check: import twice, rebuild
`build_movesets` then `build_showdown_roster` (committed `data/` must match the generators),
`sim_test`, `playthrough_all_modes`, and windowed screenshots (skip with `-SkipCaptures`). It
prints a summary table and exits 1 on any failure. See HANDOFF §10.

## Checklists

### Add a fighter

1. Add a `ROSTER` entry in `tools/build_showdown_roster.gd` (id, name, kit, look, stats,
   moves, lines) and any gameplay overrides in `tools/showdown_movesets.gd`.
2. Optionally add a CPU personality in `AIController.PERSONALITIES` and a showcase routine.
3. Run the generators in order (HANDOFF §5): roster, outfits, portraits/cut-ins, `--import`,
   roster again. Then run `sim_test` and the release gate, and commit the generated `data/`.

### Add a move

1. Add it to `BASE`/`CHARACTERS` in `tools/build_movesets.gd` (original kits), or to the
   fighter's `tweak`/`add` entry in `tools/showdown_movesets.gd` (Showdown roster).
2. Give it a valid `input` (normals, `6HP`, `j.LP`, `236P`, `236236P`, `~followup`), an
   animation clip, timing in ticks and a hitbox. Re-run the generators and `sim_test`; never
   edit `data/moves/` by hand.

### Add a stage

1. Build a `Stage` scene in `scenes/stages/` with `P1Spawn`/`P2Spawn`, bounds and music.
   Inheriting an existing stage plus a `StageRetheme` is the usual approach.
2. Register it in `GameState.STAGES` (path, name, thumbnail, blurb) and render its thumbnail
   with `tools/render_stage_thumbs.gd`.
3. Optionally add `data/stage_life/<scene name>.json` for actors, shouts and events. Run
   `sim_test` (stage tests load every stage) and the release gate.
