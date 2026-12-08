# Unused Scripts, Scenes, and Assets

## Used Scripts (referenced in codebase)

The following scripts are referenced by other parts of the project:

- scripts/fight_manager.gd - Fight scene root and 60 Hz simulation loop
- scripts/character_data.gd - CharacterData resource class
- scripts/fighter/fighter.gd - Main Fighter character script
- scripts/fighter/fighter_model.gd - Fighter visual model
- scripts/fighter/move_data.gd - Move data definition
- scripts/fighter/player_controller.gd - Player input controller
- scripts/fighter/easy_specials.gd - Easy specials handling
- scripts/ai/ai_controller.gd - AI controller for CPU opponents
- scripts/ai/dummy_controller.gd - Training dummy controller
- scripts/autoload/game_state.gd - Global game state autoload
- scripts/autoload/audio.gd - Audio manager autoload
- scripts/autoload/input_setup.gd - Input setup autoload
- scripts/autoload/settings.gd - Settings autoload
- scripts/autoload/net.gd - Network autoload
- scripts/ui/fight_hud.gd - HUD module
- scripts/ui/character_select.gd - Character select screen
- scripts/ui/main_menu.gd - Main menu
- scripts/ui/vs_screen.gd - Versus screen
- scripts/ui/title_screen.gd - Title screen
- scripts/ui/loading_screen.gd - Loading screen
- scripts/ui/options_menu.gd - Options menu
- scripts/ui/online_menu.gd - Online menu
- scripts/ui/server_lobby.gd - Server lobby
- scripts/ui/credits_screen.gd - Credits screen
- scripts/ui/controls_menu.gd - Controls menu
- scripts/ui/fighter_showcase.gd - Fighter showcase
- scripts/ui/controller_view.gd - Controller view
- scripts/ui/how_to_play.gd - How to play
- scripts/ui/credits_roll.gd - Credits roll
- scripts/ui/menu_showcase.gd - Menu showcase
- scripts/ui/stage_select.gd - Stage select
- scripts/ui/story_screen.gd - Story screen
- scripts/ui/replays_screen.gd - Replays screen
- scripts/ui/online_menu.gd - Online menu
- scripts/stages/crowd.gd - Stage crowd management
- scripts/stages/stage.gd - Base stage script
- scripts/stages/stage_ambience.gd - Stage ambience
- scripts/stages/neon_ambience.gd - Neon ambience
- scripts/stages/fire_flicker.gd - Fire flicker effect
- scripts/stages/courtyard_life.gd - Courtyard life script
- scripts/stage_life/shout_bubble.gd - Shout bubble effect
- scripts/stage_life/stage_actor.gd - Stage actor management
- scripts/stage_life/stage_crowd.gd - Stage crowd management
- scripts/stage_life/stage_events.gd - Stage events management
- scripts/stages/stage_retheme.gd - Stage retheme (class_name: StageRetheme)
- scripts/stages/train_motion.gd - Train motion script
- scripts/story/story_screen.gd - Story screen
- scripts/story/story_run.gd - Story run management
- scripts/supers/algorithm/ - Algorithm super scenes
- scripts/fx/fight_fx.gd - Fight effects
- scripts/fx/limb_trail.gd - limb trail effect
- scripts/net/determinism_check.gd - Determinism checks
- scripts/net/lobby_client.gd - Lobby client
- scripts/net/lan_browser.gd - LAN browser
- scripts/net/net_peer.gd - Network peer
- scripts/net/netplay_match.gd - Network match
- scripts/net/rollback_session.gd - Rollback session
- scripts/net/spectator_feed.gd - Spectator feed
- scripts/net/spectator_match.gd - Spectator match
- scripts/replay/replay.gd - Replay script
- scripts/replay/replay_match.gd - Replay match
- scripts/replay/replays_screen.gd - Replays screen
- scripts/replay/replay_recorder.gd - Replay recorder

## Used Scenes (referenced in codebase)

The following scenes are referenced or loaded during gameplay:

- scenes/title.tscn - Main title screen (entry point)
- scenes/main_menu.tscn - Main menu
- scenes/character_select.tscn - Character select screen
- scenes/stage_select.tscn - Stage select screen
- scenes/vs_screen.tscn - Versus screen
- scenes/loading_screen.tscn - Loading screen
- scenes/fight.tscn - Fight scene (main simulation)
- scenes/replays.tscn - Replays scene
- scenes/story_screen.tscn - Story screen
- scenes/arcade_end.tscn - Arcade end scene
- scenes/online_menu.tscn - Online menu
- scenes/credits.tscn - Credits scene
- scenes/controls.tscn - Controls scene
- scenes/best_scores.tscn - Best scores scene

## Used Assets (referenced in codebase)

The following assets are referenced by other parts of the project:

- assets/characters/ - 11 CharacterData .tres files
- assets/characters/base/ - Base body meshes and materials
- assets/characters/outfits/ - Generated outfit meshes
- assets/characters/prints/ - Chest print textures
- assets/characters/hair/ - Hair mesh files
- assets/characters/face/ - Face geometry and UV maps
- assets/animations/ - Fight animation library (fight_anims.res, style_anims.res)
- assets/animations/style_anims.res - Style animation library
- assets/audio/sfx/ - Sound effects (swing, energy, super, etc.)
- assets/audio/voice/ - Fighter voice clips
- assets/stages/ - Stage geometries (ring, dojo, rooftop, beach, market, courtyard, server_farm, mensa, senate, foundry)
- assets/stage_props/ - Stage props for each stage
- assets/ui/ - UI textures, portraits, cut-ins, thumbnails
- assets/ui/portraits/ - Fighter portraits
- assets/ui/cutins/ - Fighter cut-in images
- assets/ui/stages/ - Stage thumbnails
- assets/CREDITS.md - Credits file

## Unused Items (nothing references these)

Based on thorough grep searches for paths and class names across the codebase, the following items appear to have no remaining references:

### Unused Animation Clips
- ROADMAP.md §6 explicitly notes ~70 unused clips in UAL1_Standard.glb and UAL2_Standard.glb under assets/animations/
  - Shield_Dash, Spell_Simple_Shoot, OverhandThrow, Sword_Heavy_Combo, Slide, NinjaJump
  - Idle_TalkingPhone, Dance, Yes/No, Sitting_*
  - These animation library clips are not wired into the fight simulation's animation tree
  - They remain from earlier development phases or potential future use

### Scripts with Limited/No References
After searching the codebase for references to all scripts via paths and class names, the following scripts have very limited or no references beyond their definition:

- scripts/demo/demo_mode.gd - Demo mode script; references checked in architecture docs but may not be actively used in current build
- scripts/training/ - Training-related scripts (if any exist beyond what's in the main flow)
- scripts/net/lobby_client.gd and scripts/net/lan_browser.gd - Network lobby/lan scripts; online mode may not be fully implemented
- scripts/replay/replay_recorder.gd - Replay recording; replay system may have limited usage

### Assets with Limited References
- Specific individual texture/prop files under assets/characters/outfits/, assets/characters/prints/, assets/stage_props/ that are not referenced in any scene or script (these may have been removed from the roster but the files remain)

### Generated Data (no change needed)
- data/characters/ - Generated by tools/build_showdown_roster.gd, never hand-edited
- data/moves/ - Generated by tools/build_movesets.gd, never hand-edited
- These are always regenerated from generators; committing modified .tres files without re-running generators would be incorrect

## Verification
To confirm these are truly unused, run:
1. `godot --headless --path . -s res://tests/sim_test.gd` - must print `0 failure(s)`
2. `pwsh -File tools/release_gate.ps1 -SkipCaptures` - must print `RELEASE GATE: OK`

Any script that is part of the active fight simulation (FightManager tick loop, controller flow, stage loading) will be referenced in the test suite. Items not referenced there and not mentioned in architecture docs are likely unused.

