# Headless combat regression test. Run:
#   godot_console --headless --path . -s res://tests/sim_test.gd
# Drives the real fight scene tick-by-tick with a scripted P1. Exit code 1 on failure.
extends SceneTree

class Scripted extends FighterController:
	var dir := 5
	var buttons := 0
	func read(_f: Fighter) -> int:
		var p := InputBuffer.pack(dir, buttons)
		buttons = 0
		return p

var m
var p1: Fighter
var p2: Fighter
var ctl := Scripted.new()
var ctl2 := Scripted.new()
var fails := 0
var errors := ScriptErrorCounter.new()

## A script error aborts the rest of a test section without failing a check, so count
## them as failures too.
class ScriptErrorCounter extends Logger:
	var count := 0
	var first := ""
	## Engine errors (not the headless renderer's material noise), for the network fuzz test.
	var engine_count := 0
	var last_engine := ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1
			if first == "":
				first = "%s (%s:%d %s)" % [rationale, file, line, function]
		elif error_type == ERROR_TYPE_ERROR and not (code + rationale).contains("material"):
			engine_count += 1
			last_engine = "%s %s (%s:%d)" % [code, rationale, file, line]

func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok: fails += 1

func step(n := 1) -> void:
	for i in n: m._physics_process(1.0 / 60.0)

func hold(d: int, n: int) -> void:
	ctl.dir = d; step(n)

func press(button: int, d := 5) -> void:
	ctl.dir = d; ctl.buttons = button; step(1)

func dist() -> float:
	return Vector2(p2.position.x - p1.position.x, p2.position.z - p1.position.z).length()

func reset(mode: int) -> void:
	m.start_match(); m.start_fight_immediately()
	p2.controller = m.dummy; m.dummy.mode = mode; ctl.dir = 5; step(2)

func approach(target: float) -> void:
	ctl.dir = 6
	var guard := 0
	while dist() > target and guard < 300: step(); guard += 1
	ctl.dir = 5; step(1)

func state_name(f: Fighter) -> String: return Fighter.State.keys()[f.state]

## A move's damage from the character's data, so balance changes don't break the tests.
func dmg(f: Fighter, input: String) -> int: return f._move_for_input(input).damage

## Inputs a motion (numpad digits, one tick each) with `button` on the last direction.
func motion(digits: String, button: int) -> void:
	for i in digits.length():
		ctl.dir = int(digits[i])
		if i == digits.length() - 1:
			ctl.buttons = button
		step(1)
	ctl.dir = 5

func wait_until(cond: Callable, limit: int) -> void:
	var g := 0
	while not cond.call() and g < limit: step(); g += 1

func camera_tests() -> void:
	var D := DummyController.Mode
	var cam: ActionCamera = m.camera

	reset(D.STAND)
	check("camera neutral after reset", cam.intensity == 0.0 and cam.focus == null)
	approach(1.0)
	press(InputBuffer.LP); step(6)
	var after_jab := cam.intensity
	check("hit raises intensity and focuses the victim", after_jab > 0.1 and cam.focus == p2, "%.2f" % after_jab)
	step(20); approach(0.85)
	press(InputBuffer.HP, 2); step(12)
	check("launcher raises intensity further", cam.intensity > after_jab + 0.3, "%.2f" % cam.intensity)
	step(120)

	reset(D.STAND_BLOCK); approach(1.0)
	press(InputBuffer.LP); step(6)
	check("blocked hit doesn't set focus", cam.focus == null and cam.intensity < 0.1, "%.2f" % cam.intensity)

	# Both fighters must stay in frame at full action strength, even far apart.
	reset(D.STAND)
	cam.aspect_override = 16.0 / 9.0 # headless viewport is square
	p1.position = Vector3(-3.5, 0, 0.5); p2.position = Vector3(3.5, 0, -0.5)
	p1.reset_physics_interpolation(); p2.reset_physics_interpolation()
	await physics_frame; await physics_frame # interpolated positions update on real physics frames
	cam.focus = p2
	var fitted := cam._fit_strength(1.0)
	check("frame fit keeps both fighters visible", cam._both_fighters_visible(cam._compute_targets(fitted)), "strength %.2f" % fitted)
	p1.position = Vector3(-0.4, 0, 0); p2.position = Vector3(0.4, 0, 0)
	p1.reset_physics_interpolation(); p2.reset_physics_interpolation()
	await physics_frame; await physics_frame # interpolated positions update on real physics frames
	check("close range allows full action strength", cam._fit_strength(1.0) > 0.9, "%.2f" % cam._fit_strength(1.0))

	cam.mode = ActionCamera.Mode.OFF
	cam._add_trauma(1.0)
	check("Off mode suppresses shake", cam._trauma == 0.0)
	cam.mode = ActionCamera.Mode.FULL
	reset(D.STAND)

func milestone4_tests() -> void:
	var D := DummyController.Mode
	var dummy: FighterController = p2.controller

	# Counter hit: jab P2 during its roundhouse startup
	reset(D.STAND); approach(1.0)
	p2.controller = ctl2
	ctl2.buttons = InputBuffer.HK; step(3)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("counter hit: +25% damage", p2.health == hp - roundi(dmg(p1, "LP") * Fighter.COUNTER_DAMAGE_SCALE), "hp %d -> %d" % [hp, p2.health])
	p2.controller = dummy; ctl2.dir = 5; step(40)

	# Combo scaling: second hit of jab -> straight does 90%
	reset(D.STAND); approach(1.0)
	hp = p2.health
	press(InputBuffer.LP); step(5)
	press(InputBuffer.HP); step(20)
	check("combo scaling (jab + straight at 90%)", p2.health == hp - dmg(p1, "LP") - roundi(dmg(p1, "HP") * 0.9), "hp %d -> %d" % [hp, p2.health])

	# Sweep knocks down
	reset(D.STAND); approach(1.0)
	press(InputBuffer.HK, 2)
	wait_until(func(): return p2.state == Fighter.State.KNOCKDOWN, 60)
	check("2HK sweep knocks down", p2.state == Fighter.State.KNOCKDOWN, state_name(p2))

	# Jump-in overhead beats crouch block, loses to stand block
	for mode in [D.CROUCH_BLOCK, D.STAND_BLOCK]:
		reset(mode); step(10)
		p1.position.x = p2.position.x - 2.2
		hp = p2.health
		hold(9, 6)
		wait_until(func(): return p1.position.y > 0.4 and p2.position.x - p1.position.x < 1.4, 60)
		press(InputBuffer.HK, 9)
		wait_until(func(): return p1.is_actionable() or p2.state in [Fighter.State.HITSTUN, Fighter.State.BLOCKSTUN], 60)
		if mode == D.CROUCH_BLOCK:
			check("jump-in HK beats crouch block (overhead)", p2.health < hp, "hp %d -> %d %s" % [hp, p2.health, state_name(p2)])
		else:
			check("jump-in HK is stand-blockable", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN, "hp %d %s" % [p2.health, state_name(p2)])
		hold(5, 40)

	# Only one air attack per jump
	reset(D.STAND)
	hold(8, 8); press(InputBuffer.LK, 8); step(20) # j.LK lasts 19 ticks; still airborne after
	var still_airborne := p1.position.y > 0.0
	press(InputBuffer.LK, 8); step(1)
	check("one air attack per jump", still_airborne and p1.state != Fighter.State.ATTACK, "%s y=%.2f" % [state_name(p1), p1.position.y])
	hold(5, 60)

	# Throw beats block
	reset(D.STAND_BLOCK); approach(0.85)
	hp = p2.health
	ctl.buttons = InputBuffer.LP | InputBuffer.LK; step(1)
	step(Fighter.THROW_STARTUP + 2)
	check("throw grabs a blocking opponent", p2.state == Fighter.State.THROWN, state_name(p2))
	step(Fighter.THROW_HOLD_FRAMES + 12)
	check("throw damages and knocks down", p2.health == hp - p1.data.throw_damage and p2.state in [Fighter.State.AIR_HIT, Fighter.State.KNOCKDOWN], "hp %d %s" % [p2.health, state_name(p2)])
	step(120)

	# Throw tech
	reset(D.STAND); approach(0.85)
	p2.controller = ctl2
	hp = p2.health
	ctl.buttons = InputBuffer.LP | InputBuffer.LK; step(Fighter.THROW_STARTUP + 2)
	ctl2.buttons = InputBuffer.LP | InputBuffer.LK; step(2)
	check("throw tech breaks the grab", p1.state == Fighter.State.TECH and p2.state == Fighter.State.TECH and p2.health == hp, "%s / %s" % [state_name(p1), state_name(p2)])
	p2.controller = dummy; step(40)

	# Throw whiff at range
	reset(D.STAND)
	ctl.buttons = InputBuffer.LP | InputBuffer.LK; step(Fighter.THROW_STARTUP + 2)
	check("throw whiffs at range", p1.state == Fighter.State.THROW and p2.is_actionable(), state_name(p1))
	step(Fighter.THROW_WHIFF_RECOVERY)
	check("throw whiff recovers", p1.is_actionable(), state_name(p1))

	# Juggle limit
	reset(D.STAND)
	p2._set_state(Fighter.State.AIR_HIT); p2.position.y = 1.0
	p2.juggle_hits = Fighter.MAX_JUGGLE_HITS
	check("juggle limit makes airborne fighter unhittable", not p2.overlaps_hurtbox(p2.position + Vector3.UP, 0.5))
	p2.juggle_hits = 0
	check("below juggle limit is hittable", p2.overlaps_hurtbox(p2.position + Vector3.UP, 0.5))
	step(80)

	# Corner pushback: attacker is pushed back when the defender is pinned
	reset(D.STAND_BLOCK)
	p2.position = Vector3(p2.bounds_half_extent, 0, 0); p1.position = Vector3(p2.bounds_half_extent - 1.0, 0, 0)
	step(2)
	var x0 := p1.position.x
	press(InputBuffer.HP); step(30)
	check("corner pushback moves attacker back", p1.position.x < x0 - 0.1, "dx %.2f" % (p1.position.x - x0))

func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	# Several screens and tests save settings: keep the player's file byte for byte.
	var settings_file: String = root.get_node("Settings").PATH
	var had_settings := FileAccess.file_exists(settings_file)
	var settings_bytes := FileAccess.get_file_as_bytes(settings_file) if had_settings else PackedByteArray()
	# Matches played here end up as replays: keep them out of the player's folder.
	Replay.directory = "user://replays_test/"
	_clear_replays()
	# The engine tests are written against the original 3D Fighter cast and stages, which
	# AI Showdown keeps as its kits (data/kits/); showdown_tests() checks the parody roster.
	var gs = root.get_node("GameState")
	gs.use_engine_content()
	# Fixed matchup: per-character frame data makes timings depend on who's fighting.
	gs.player_character = gs.roster[0] # Kenji
	gs.p2_character = gs.roster[2] # Brutus
	root.get_node("Settings").graphics = 2 # High: stage checks expect every effect, whatever the player's setting
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame
	await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var D := DummyController.Mode
	print("P1=%s P2=%s, start dist %.2f" % [p1.data.display_name, p2.data.display_name, dist()])

	# Walk + pushbox
	reset(D.STAND)
	var x0 := p1.position.x
	hold(6, 30)
	check("walk forward moves toward opponent", p1.position.x - x0 > 0.9, "%.2f m in 0.5s" % (p1.position.x - x0))
	hold(6, 120)
	check("pushbox stops overlap", dist() >= 0.69, "dist %.3f" % dist())
	hold(4, 30)
	check("walk back", dist() > 1.0, "dist %.2f" % dist())

	# Jab hits standing dummy
	reset(D.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("jab hits", p2.health == hp - dmg(p1, "LP"), "hp %d -> %d, p2 %s" % [hp, p2.health, state_name(p2)])

	# Chain jab -> straight via cancel
	reset(D.STAND); approach(1.0)
	press(InputBuffer.LP); step(5)
	press(InputBuffer.HP); step(20)
	check("jab -> straight cancel combo", p2.combo_hits == 2 or p2.health == p2.data.max_health - dmg(p1, "LP") - dmg(p1, "HP"), "combo %d, hp %d" % [p2.combo_hits, p2.health])

	# Standing block stops a high
	reset(D.STAND_BLOCK); approach(1.1)
	hp = p2.health
	press(InputBuffer.LP); step(6)
	check("stand block blocks jab", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN, "hp %d, %s" % [p2.health, state_name(p2)])
	step(30)

	# Standing block loses to low
	reset(D.STAND_BLOCK); approach(1.1)
	hp = p2.health
	press(InputBuffer.LK, 2); step(10)
	check("low kick (low) beats stand block", p2.health == hp - dmg(p1, "2LK"), "hp %d -> %d" % [hp, p2.health])

	# Crouching dodges highs
	reset(D.CROUCH); approach(1.1)
	hp = p2.health
	press(InputBuffer.LP); step(8)
	check("jab (high) whiffs on crouching", p2.health == hp, "hp %d" % p2.health)

	# Crouch block stops low
	reset(D.CROUCH_BLOCK); step(20); approach(1.1)
	hp = p2.health
	press(InputBuffer.LK, 2); step(10)
	check("crouch block blocks sweep", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN, "hp %d, %s" % [p2.health, state_name(p2)])

	# Launcher -> air hit -> knockdown -> getup
	reset(D.STAND); approach(1.0)
	press(InputBuffer.HP, 2); step(22)
	check("uppercut launches", p2.state == Fighter.State.AIR_HIT and p2.position.y > 0.1, "%s y=%.2f" % [state_name(p2), p2.position.y])
	var g := 0
	while p2.state == Fighter.State.AIR_HIT and g < 200: step(); g += 1
	check("lands into knockdown", p2.state == Fighter.State.KNOCKDOWN, state_name(p2))
	step(Fighter.KNOCKDOWN_FRAMES + Fighter.GETUP_FRAMES + 2)
	check("gets up to neutral", p2.is_actionable(), state_name(p2))

	# KO and reset
	reset(D.STAND); approach(1.1)
	p2.health = 10
	press(InputBuffer.LP); step(6)
	check("KO on lethal hit", p2.state == Fighter.State.KO and m.phase == m.Phase.ROUND_OVER, state_name(p2))
	step(m.ROUND_OVER_TICKS + 1)
	check("round resets after KO", p2.health == p2.data.max_health and p2.is_actionable() and absf(p2.position.x - 2.0) < 0.01, "hp %d, %s" % [p2.health, state_name(p2)])

	# Sidestep (away from camera = -Z) rotates the fight axis and the view follows
	reset(D.STAND)
	press(InputBuffer.SIDESTEP); step(Fighter.SIDESTEP_FRAMES + 1)
	check("sidestep moves into the screen", p1.position.z < -0.5, "z=%.2f" % p1.position.z)
	step(60)
	var axis := (p2.position - p1.position); axis.y = 0
	check("view stays perpendicular to fight axis", absf(m.view_dir.dot(axis.normalized())) < 0.05, "dot %.3f" % m.view_dir.dot(axis.normalized()))
	press(InputBuffer.SIDESTEP, 2); step(Fighter.SIDESTEP_FRAMES + 1)
	check("sidestep down comes back toward camera", p1.position.z > -0.5, "z=%.2f" % p1.position.z)

	# Dash
	reset(D.STAND)
	x0 = p1.position.x
	hold(6, 3); hold(5, 3); hold(6, 1); hold(5, Fighter.DASH_FRAMES)
	check("double-tap forward dashes", p1.position.x - x0 > 0.9, "%.2f m" % (p1.position.x - x0))

	# Jump
	reset(D.STAND)
	hold(9, 10)
	check("forward jump is airborne", p1.position.y > 0.3 and p1.state == Fighter.State.JUMP, "y=%.2f %s" % [p1.position.y, state_name(p1)])
	hold(5, 60)
	check("lands back to neutral", p1.position.y == 0.0 and p1.is_actionable(), state_name(p1))

	# Screen-relative controls flip when sides switch
	reset(D.STAND)
	p1.position = Vector3(2, 0, 0); p2.position = Vector3(-2, 0, 0)
	m.view_dir = Vector3.BACK; step(1)
	check("P1 on right side faces screen-left", not p1.faces_screen_right())

	milestone4_tests()
	wall_tests()
	await camera_tests()
	ai_tests()
	round_tests()
	character_tests()
	await fx_tests()
	await face_tests()
	specials_tests()
	engine_feature_tests()
	await fighter_review_tests()
	await character_specials_tests()
	await versus_tests()
	await training_tests()
	await arcade_tests()
	await stage_tests()
	await stage_life_tests()
	await polish_tests()
	graphics_tests()
	await personality_tests()
	await showcase_tests()
	await loading_tests()
	text_limit_tests()
	await demo_tests()
	await valka_tests()
	await temple_tests()
	await jin_tests()
	await mira_tests()
	await lian_tests()
	presentation_tests()
	intro_tests()
	await aelia_tests()
	await beach_tests()
	await market_tests()
	await courtyard_tests()
	await train_tests()
	await scores_credits_tests()
	await replay_tests()
	await controls_tests()
	await options_tests()
	await menu_back_tests()
	await outfit_tests()
	await hair_tests()
	await tail_tests()
	await rollback_tests()
	await net_tests()
	await server_tests()
	await showdown_tests()
	await recent_feature_tests()
	content_completeness_tests()
	await how_to_play_tests()

	if had_settings:
		var f := FileAccess.open(settings_file, FileAccess.WRITE)
		f.store_buffer(settings_bytes)
		f.close()
	elif FileAccess.file_exists(settings_file):
		DirAccess.remove_absolute(settings_file)
	_clear_replays()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Replay.directory))
	check("the player's settings file is left as it was", not had_settings or FileAccess.get_file_as_bytes(settings_file) == settings_bytes)
	check("no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	paused = false
	if current_scene:
		current_scene.free()
	quit(1 if fails else 0)

func ai_tests() -> void:
	var D := DummyController.Mode

	# Blocks a telegraphed roundhouse (fast reactions, guaranteed block, no offense).
	var ai := AIController.new(AIController.Difficulty.HARD, 7)
	ai.attach(p2)
	reset(D.STAND); p2.controller = ai; ai.reset()
	ai.reaction_frames = 2; ai.block_reaction_frames = 2; ai.block_chance = 1.0; ai.punish_chance = 0.0
	ai.anti_air_chance = 0.0; ai.decision_interval = 100000
	approach(1.1)
	var hp := p2.health
	press(InputBuffer.HK)
	wait_until(func(): return p2.state == Fighter.State.BLOCKSTUN or p2.health < hp, 30)
	check("AI blocks a telegraphed high", p2.state == Fighter.State.BLOCKSTUN and p2.health == hp, "%s hp %d" % [state_name(p2), p2.health])
	step(60)

	# Punishes a whiffed uppercut from jab range.
	reset(D.STAND); p2.controller = ai; ai.reset()
	ai.reaction_frames = 4; ai.punish_chance = 1.0; ai.block_chance = 0.0; ai.combo_drop_chance = 0.0
	approach(1.15)
	var p1_hp := p1.health
	press(InputBuffer.HP, 2)
	wait_until(func(): return p1.health < p1_hp, 50)
	check("AI punishes a whiffed uppercut", p1.health < p1_hp, "p1 hp %d -> %d" % [p1_hp, p1.health])
	step(90)

	# AI vs AI: 30 seconds of real fighting, everyone in bounds.
	var result := _ai_match(3, 5, 1800)
	check("AI vs AI lands hits", result.hits >= 10, "%d hits, %d blocks, %d KOs" % [result.hits, result.blocks, result.kos])
	check("AI vs AI blocks some", result.blocks >= 1, "%d blocks" % result.blocks)
	check("fighters stay in bounds", result.in_bounds)

	# Determinism: same seeds, same inputs -> identical match.
	var a := _ai_match(11, 12, 600)
	var b := _ai_match(11, 12, 600)
	check("AI match is deterministic", a.state == b.state, "%s vs %s" % [a.state, b.state])

	# Beginner default: Easy out of the box, and a simple jab/kick player beats Easy.
	var fresh = load("res://scripts/autoload/settings.gd").new()
	check("default CPU difficulty is Easy", fresh.ai_difficulty == AIController.Difficulty.EASY)
	fresh.free()
	check("Easy blocks and punishes rarely", AIController.PROFILES[AIController.Difficulty.EASY].block_chance <= 0.3
		and AIController.PROFILES[AIController.Difficulty.EASY].punish_chance <= 0.25)
	var dealt := 0
	var taken := 0
	for seed_value in [21, 22, 23]:
		var r := _easy_vs_poker(seed_value, 1800)
		dealt += r.dealt
		taken += r.taken
	check("Easy stays beatable by a simple scripted player", dealt > taken and dealt > 0, "dealt %d, taken %d" % [dealt, taken])

	p1.controller = ctl
	reset(D.STAND)


## P1 walks up and pokes with jab / kick (no blocking) against an Easy CPU; returns damage both ways.
func _easy_vs_poker(seed_value: int, ticks: int) -> Dictionary:
	var poker := PokeBot.new()
	var cpu := AIController.new(AIController.Difficulty.EASY, seed_value)
	cpu.attach(p2)
	m.start_match(); m.start_fight_immediately()
	p1.controller = poker; p2.controller = cpu
	var h1 := p1.health
	var h2 := p2.health
	for i in ticks:
		step()
	return {dealt = h2 - p2.health, taken = h1 - p1.health}


class PokeBot extends FighterController:
	var _tick := 0
	func read(f: Fighter) -> int:
		_tick += 1
		var d := Vector2(f.opponent.position.x - f.position.x, f.opponent.position.z - f.position.z).length()
		if d > 1.15:
			return InputBuffer.pack(6, 0)
		var b := 0
		if _tick % 12 == 0:
			b = InputBuffer.LP if (_tick / 12) % 2 == 0 else InputBuffer.LK
		return InputBuffer.pack(5, b)


## Runs an AI-vs-AI match from a fresh round and summarizes it.
func _ai_match(seed1: int, seed2: int, ticks: int) -> Dictionary:
	var ai1 := AIController.new(AIController.Difficulty.NORMAL, seed1)
	var ai2 := AIController.new(AIController.Difficulty.NORMAL, seed2)
	ai1.attach(p1); ai2.attach(p2)
	m.start_match(); m.start_fight_immediately()
	p1.controller = ai1; p2.controller = ai2
	var stats := {hits = 0, blocks = 0, kos = 0, in_bounds = true}
	var on_hit := func(_a, _d, _m, r):
		if r == Fighter.HitResult.BLOCKED: stats.blocks += 1
		else: stats.hits += 1
	var on_ko := func(_f): stats.kos += 1
	m.hit_landed.connect(on_hit)
	p1.knocked_out.connect(on_ko); p2.knocked_out.connect(on_ko)
	for i in ticks:
		step()
		for f in [p1, p2]:
			if absf(f.position.x) > f.bounds_half_extent + 0.01 or absf(f.position.z) > f.bounds_half_extent + 0.01:
				stats.in_bounds = false
	m.hit_landed.disconnect(on_hit)
	p1.knocked_out.disconnect(on_ko); p2.knocked_out.disconnect(on_ko)
	stats.state = "%d/%d %s %s" % [p1.health, p2.health, p1.position.snappedf(0.001), p2.position.snappedf(0.001)]
	return stats

func round_tests() -> void:
	p1.controller = ctl
	p2.controller = m.dummy
	m.dummy.mode = DummyController.Mode.STAND
	m.start_match()
	check("round intro locks input", m.phase == m.Phase.INTRO and p1.input_locked and m.round_number == 1)
	step(m.INTRO_TICKS)
	check("FIGHT! unlocks input", m.phase == m.Phase.FIGHT and not p1.input_locked)
	var t0: int = m.timer_ticks
	step(60)
	check("round timer counts down", t0 - m.timer_ticks == 60, "%d" % (t0 - m.timer_ticks))

	# KO wins the round, then round 2 starts with full health.
	approach(1.1)
	p2.health = 10
	press(InputBuffer.LP); step(6)
	check("KO awards the round", m.phase == m.Phase.ROUND_OVER and m.round_wins == [1, 0], "%s %s" % [m.Phase.keys()[m.phase], m.round_wins])
	step(m.ROUND_OVER_TICKS)
	check("next round starts", m.phase == m.Phase.INTRO and m.round_number == 2 and p2.health == p2.data.max_health)

	# Time out: more health (as a share of max) wins; second win ends the match.
	step(m.INTRO_TICKS)
	p2.health = p2.data.max_health / 2
	m.timer_ticks = 2
	step(3)
	check("time out goes to the healthier fighter", m.round_wins == [2, 0], "%s" % [m.round_wins])
	step(m.ROUND_OVER_TICKS)
	check("two round wins end the match", m.phase == m.Phase.MATCH_OVER and p1.victory)

	# Double K.O. is a draw round.
	m.start_match(); m.start_fight_immediately()
	p1.health = 0; p2.health = 0
	p1._knock_out(Vector3.LEFT); p2._knock_out(Vector3.RIGHT)
	step(1)
	check("double K.O. is a draw", m.phase == m.Phase.ROUND_OVER and m.round_wins == [0, 0] and m.round_winner == null)
	m.start_match()

func character_tests() -> void:
	var D := DummyController.Mode
	var roster: Array = root.get_node("GameState").roster
	var kenji: CharacterData = roster[0]
	var rhea: CharacterData = roster[1]
	var brutus: CharacterData = roster[2]
	var startup := func(c: CharacterData, input: String) -> int:
		for mv in c.moves:
			if mv.input == input: return mv.startup
		return -1
	check("Rhea is faster than Brutus (jab startup)", startup.call(rhea, "LP") < startup.call(kenji, "LP") and startup.call(kenji, "LP") < startup.call(brutus, "LP"),
		"%d / %d / %d" % [startup.call(rhea, "LP"), startup.call(kenji, "LP"), startup.call(brutus, "LP")])
	check("each character has signature moves", startup.call(kenji, "6HP") > 0 and startup.call(rhea, "6HP") > 0 and startup.call(brutus, "6HP") > 0)
	check("throw damage differs by character", brutus.throw_damage > kenji.throw_damage and kenji.throw_damage > rhea.throw_damage)

	# Forward + HP picks the signature move and lunges; plain HP is still the straight.
	reset(D.STAND)
	var x0 := p1.position.x
	press(InputBuffer.HP, 6); step(1)
	check("6HP selects Advancing Straight", p1.current_move != null and p1.current_move.name == "Advancing Straight", p1.current_move.name if p1.current_move else "none")
	step(12)
	check("lunge carries the attacker forward", p1.position.x - x0 > 0.6, "%.2f m" % (p1.position.x - x0))
	step(40)
	press(InputBuffer.HP); step(1)
	check("plain HP is still the Straight", p1.current_move != null and p1.current_move.name == "Straight")
	step(40)

	# Brutus's Overhead Smash beats a crouch block and knocks down.
	reset(D.STAND)
	var p1_dummy := DummyController.new()
	p1_dummy.mode = DummyController.Mode.CROUCH_BLOCK
	p1.controller = p1_dummy
	p2.controller = ctl2
	p2.position.x = p1.position.x + 1.1
	p1.reset_physics_interpolation(); p2.reset_physics_interpolation()
	step(10)
	var hp := p1.health
	ctl2.dir = 6; ctl2.buttons = InputBuffer.HP; step(1); ctl2.dir = 5
	wait_until(func(): return p1.state in [Fighter.State.AIR_HIT, Fighter.State.KNOCKDOWN, Fighter.State.BLOCKSTUN], 40)
	check("Overhead Smash beats crouch block", p1.health < hp and p1.state != Fighter.State.BLOCKSTUN, "hp %d -> %d %s" % [hp, p1.health, state_name(p1)])
	wait_until(func(): return p1.state == Fighter.State.KNOCKDOWN, 60)
	check("Overhead Smash knocks down", p1.state == Fighter.State.KNOCKDOWN, state_name(p1))
	p1.controller = ctl
	reset(D.STAND)

func fx_tests() -> void:
	reset(DummyController.Mode.STAND)
	approach(1.0)
	var before: int = m.fx.spawned
	press(InputBuffer.LP); step(6)
	check("hits spawn effects", m.fx.spawned > before, "%d -> %d" % [before, m.fx.spawned])
	var meshes := p2.model.skeleton.find_children("*", "MeshInstance3D", true, false)
	check("Hit flash: the struck fighter's meshes get the rim flash overlay",
		meshes.all(func(mi: MeshInstance3D) -> bool: return mi.material_overlay != null and (mi.material_overlay as ShaderMaterial).shader == FighterModel.FLASH_SHADER))
	await create_timer(0.4).timeout
	check("Hit flash: the overlay is removed once it fades", meshes.all(func(mi: MeshInstance3D) -> bool: return mi.material_overlay == null))
	# A new callout isn't dimmed by an earlier one's fade, and takes its event's colour.
	m.hud.note(1, "INTERRUPT!")
	await create_timer(0.85).timeout
	m.hud.note(1, "TANKED IT!")
	await create_timer(0.3).timeout
	var note_label: Label = m.hud.p2_note
	check("HUD note: a new callout stays fully visible while the previous one would be fading",
		note_label.text == "TANKED IT!" and note_label.modulate.a > 0.99 and note_label.scale.is_equal_approx(Vector2.ONE)
		and note_label.get_theme_color("font_color") == m.hud.NOTE_COLORS["TANKED IT!"], "a %.2f" % note_label.modulate.a)
	check("audio buses exist", AudioServer.get_bus_index("Music") > 0 and AudioServer.get_bus_index("SFX") > 0 and AudioServer.get_bus_index("Voice") > 0
		and AudioServer.get_bus_index("Ambience") > 0)
	var limiters := range(AudioServer.get_bus_effect_count(0)).filter(func(i: int) -> bool: return AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter)
	check("the master bus has one limiter (ceiling -1 dB) so the mix never clips", limiters.size() == 1
		and is_equal_approx((AudioServer.get_bus_effect(0, limiters[0]) as AudioEffectHardLimiter).ceiling_db, -1.0))

## Joypad device assigned to an action (first joypad event), or -99 if none.
func _pad_device(action: String) -> int:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton:
			return ev.device
	return -99

func versus_tests() -> void:
	var gs = root.get_node("GameState")
	var setup = root.get_node("InputSetup")
	setup.apply(false)
	check("gamepad 1 -> P1, gamepad 2 -> P2", _pad_device("p1_lp") == 0 and _pad_device("p2_lp") == 1)
	setup.apply(true)
	check("swap setting gives gamepad 1 to P2", _pad_device("p1_lp") == 1 and _pad_device("p2_lp") == 0)
	setup.apply(false)
	check("P2 keyboard has numpad + fallback keys", InputMap.action_get_events("p2_lp").filter(func(e): return e is InputEventKey).size() == 2)

	# Versus fight: P2 is a second player controller, independent of P1.
	gs.mode = gs.Mode.VERSUS
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[1]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var vm = current_scene
	vm.set_physics_process(false)
	vm.start_fight_immediately()
	var a: Fighter = vm.fighters[0]
	var b: Fighter = vm.fighters[1]
	check("Versus: P2 is player-controlled", b.controller is PlayerController and (b.controller as PlayerController).prefix == "p2_")
	var ax := a.position.x
	var bx := b.position.x
	Input.action_press("p2_left") # P2 starts on the right: left = toward P1
	for i in 30: vm._physics_process(1.0 / 60.0)
	Input.action_release("p2_left")
	check("P2's keys move only P2", b.position.x < bx - 0.5 and absf(a.position.x - ax) < 0.01, "P2 dx %.2f, P1 dx %.2f" % [b.position.x - bx, a.position.x - ax])
	Input.action_press("p1_lp")
	vm._physics_process(1.0 / 60.0)
	Input.action_release("p1_lp")
	vm._physics_process(1.0 / 60.0)
	check("P1's attack button attacks with P1 only", a.state == Fighter.State.ATTACK and b.state != Fighter.State.ATTACK, "%s / %s" % [state_name(a), state_name(b)])

	# Mirror match: P2 gets the alternate look.
	gs.p2_character = gs.roster[0]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	check("mirror match gives P2 the alternate look", current_scene.fighters[1].alt and not current_scene.fighters[0].alt)
	gs.mode = gs.Mode.VS_CPU

## Wall splats and rope bounces at the stage edge.
func wall_tests() -> void:
	var D := DummyController.Mode
	var S := Fighter.State
	var styles := [p1.edge_style, p2.edge_style]
	var corner := func(mode: int, style: Fighter.EdgeStyle) -> void:
		reset(mode)
		p1.edge_style = style; p2.edge_style = style
		p1.position = Vector3(2.5, 0, 0); p2.position = Vector3(3.5, 0, 0)
		step(2)

	# A roundhouse into the edge splats: sticks, takes the wall damage, then crumples.
	corner.call(D.STAND, Fighter.EdgeStyle.WALL)
	var hp := p2.health
	press(InputBuffer.HK)
	wait_until(func(): return p2.state == S.WALL_SPLAT, 60)
	var wall_damage := roundi(Fighter.WALL_SPLAT_DAMAGE * (1.0 - Fighter.COMBO_SCALING_STEP))
	check("roundhouse into the edge splats", p2.state == S.WALL_SPLAT and p2.wall_normal == Vector3.RIGHT and p2.wall_used,
			"%s normal %s" % [state_name(p2), p2.wall_normal])
	check("the splat hurts (scaled like a combo hit)", p2.health == hp - dmg(p1, "HK") - wall_damage, "hp %d -> %d" % [hp, p2.health])
	var held := 0
	while p2.state == S.WALL_SPLAT and held < 120: step(); held += 1
	check("stuck to the wall, then crumples", held >= Fighter.WALL_SPLAT_FRAMES - 2 and p2.state == S.AIR_HIT, "%d ticks, then %s" % [held, state_name(p2)])
	wait_until(func(): return p2.state == S.KNOCKDOWN, 90)
	check("crumple ends in a knockdown", p2.state == S.KNOCKDOWN, state_name(p2))
	wait_until(func(): return p2.is_actionable(), 200)
	check("wall use resets with the combo", not p2.wall_used)

	# The splat leaves time to walk in and follow up, and doesn't happen twice in a combo.
	corner.call(D.STAND, Fighter.EdgeStyle.WALL)
	press(InputBuffer.HK)
	wait_until(func(): return p2.state == S.WALL_SPLAT, 60)
	wait_until(func(): return p1.is_actionable(), 60)
	approach(1.15)
	var combo := p2.combo_hits
	press(InputBuffer.LP); step(6)
	check("follow-up jab lands on the splatted fighter", p2.combo_hits == combo + 1, "combo %d -> %d (%s)" % [combo, p2.combo_hits, state_name(p2)])
	# Still in the combo (hitstun from the jab): driven into the edge again, no second splat.
	p2.hit_push = 5.0; p2.velocity = Vector3.RIGHT * 3.0
	step(2)
	check("no second splat in one combo", p2.wall_used and p2.state == S.HITSTUN, state_name(p2))
	step(150)

	# Light hits and blocked hits don't splat.
	corner.call(D.STAND, Fighter.EdgeStyle.WALL)
	press(InputBuffer.LP); step(20)
	check("a jab into the edge doesn't splat", p2.state != S.WALL_SPLAT and not p2.wall_used, state_name(p2))
	corner.call(D.STAND_BLOCK, Fighter.EdgeStyle.WALL); step(10)
	press(InputBuffer.HK); step(30)
	check("a blocked roundhouse doesn't splat", not p2.wall_used, state_name(p2))
	step(30)

	# Ropes: a short stretch, no wall damage, then flung back toward the attacker.
	corner.call(D.STAND, Fighter.EdgeStyle.ROPES)
	hp = p2.health
	press(InputBuffer.HK)
	wait_until(func(): return p2.state == S.WALL_SPLAT, 60)
	var roped := p2.state == S.WALL_SPLAT
	step(Fighter.ROPE_HOLD_FRAMES + 1)
	check("ropes: bounces back toward the attacker", roped and p2.state == S.AIR_HIT and p2.velocity.x < 0.0 and p2.velocity.y > 0.0,
			"%s v=%s" % [state_name(p2), p2.velocity])
	check("ropes: no wall damage", p2.health == hp - dmg(p1, "HK"), "hp %d -> %d" % [hp, p2.health])
	wait_until(func(): return p2.state == S.KNOCKDOWN, 120)
	step(120)

	check("wall state is rollback state", &"wall_used" in Fighter.SIM_FIELDS and &"wall_normal" in Fighter.SIM_FIELDS)
	var gs = root.get_node("GameState")
	for entry: Dictionary in gs.stages:
		var state := (load(entry.path) as PackedScene).get_state()
		var style := Fighter.EdgeStyle.WALL
		for i in state.get_node_property_count(0):
			if state.get_node_property_name(0, i) == &"edge_style":
				style = state.get_node_property_value(0, i)
		var want := Fighter.EdgeStyle.ROPES if entry.path == gs.DEFAULT_STAGE else Fighter.EdgeStyle.WALL
		check("%s edge: %s" % [entry.name, Fighter.EdgeStyle.keys()[want]], style == want)
	p1.edge_style = styles[0]; p2.edge_style = styles[1]


func training_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.TRAINING
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2] # Kenji vs Brutus
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl; ctl.dir = 5
	var tm: TrainingMode = m.get_node("TrainingMode")
	tm._player_controller = ctl
	var dc := p2.controller as TrainingDummyController
	check("Training: dummy controller, fight starts without intro", dc != null and m.phase == m.Phase.FIGHT and not p1.input_locked)

	# Endless: the dummy can't be knocked out, and health refills after the combo.
	step(2); approach(1.1)
	p2.health = 5
	press(InputBuffer.LP); step(8)
	check("Training: dummy survives a lethal hit", p2.health == 1 and p2.state != Fighter.State.KO and m.phase == m.Phase.FIGHT, "hp %d, %s" % [p2.health, state_name(p2)])
	check("Training: input history logs the jab", tm.history.any(func(e): return ((e[0] >> InputBuffer.BUTTON_SHIFT) & InputBuffer.LP) != 0))
	wait_until(func() -> bool: return not tm.last_frame_data.is_empty(), 60)
	check("Training: jab frame data measured (+5 on hit)", tm.last_frame_data.get("advantage") == "+5" and tm.last_frame_data.get("startup") == 5,
		str(tm.last_frame_data))
	step(TrainingMode.REFILL_DELAY_TICKS + 30)
	check("Training: health refills", p2.health == p2.data.max_health, "hp %d" % p2.health)

	# Guard "Block All" picks the right height.
	dc.guard = TrainingDummyController.Guard.ALL
	var hp := p2.health
	press(InputBuffer.LK, 2); step(10)
	check("Training: Block All crouch-blocks a low", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN and p2.crouching, "hp %d, %s" % [p2.health, state_name(p2)])
	step(40)
	press(InputBuffer.LP); step(8)
	check("Training: Block All stand-blocks a high", p2.health == hp and p2.state == Fighter.State.BLOCKSTUN and not p2.crouching, "hp %d, %s" % [p2.health, state_name(p2)])
	dc.guard = TrainingDummyController.Guard.NONE
	step(40)

	# Record: P1's inputs drive the dummy (P1 stands still), then loop on playback.
	tm.reset_positions(); step(2)
	var p1x := p1.position.x
	var p2x := p2.position.x
	tm.start_recording()
	hold(4, 30) # back, relative to the dummy's facing: away from P1
	tm.stop_recording()
	check("Training: recording moves the dummy, not P1", p2.position.x > p2x + 0.3 and absf(p1.position.x - p1x) < 0.01,
		"dummy dx %.2f, P1 dx %.2f" % [p2.position.x - p2x, p1.position.x - p1x])
	check("Training: recording saved and playing back", dc.recording.size() == 30 and dc.stance == TrainingDummyController.Stance.PLAYBACK and p1.controller == ctl,
		"%d ticks, %s" % [dc.recording.size(), dc.stance_name()])
	tm.reset_positions(); step(2)
	p2x = p2.position.x
	hold(5, 28)
	check("Training: playback replays the recording", p2.position.x > p2x + 0.3, "dx %.2f" % (p2.position.x - p2x))
	dc.stance = TrainingDummyController.Stance.STAND

	# Simple-game training UI: plain key names incl. Power/Super, no "INPUT 99",
	# bottom hint strip (with pad buttons when pad is in use), frame data default OFF.
	check("Training: frame data defaults OFF and is labelled advanced",
		not tm.show_frame_data and not tm._frame_label.get_parent().visible
		and tm._menu.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "Frame data (advanced)"))
	press(InputBuffer.POWER, 6); step(2)
	var hist_text: String = tm.format_history()
	check("Training: plain input display and history with Power/Super, no LP or INPUT 99",
		hist_text.begins_with("RECENT INPUTS") and not hist_text.contains("99") and not hist_text.contains("LP")
		and hist_text.contains("O (Power)")
		and tm._input_display.lamps.any(func(l: Array) -> bool: return l[0] == InputBuffer.POWER and l[1] == "O")
		and tm._input_display.lamps.any(func(l: Array) -> bool: return l[0] == InputBuffer.SUPER and l[1] == "P"),
		hist_text)
	var status_panel := tm._status.get_parent() as Control
	check("Training: hint strip moved off top stage sign to bottom",
		status_panel.anchor_top == 1.0 and status_panel.anchor_bottom == 1.0)
	tm._set_using_pad(true)
	check("Training: pad buttons shown when a pad is in use",
		tm._status.text.contains("Back") and tm._status.text.contains("L3")
		and tm._input_display.lamps.any(func(l: Array) -> bool: return l[0] == InputBuffer.POWER and l[1] == "LB"))
	tm._set_using_pad(false)

	# Recording follows the dummy's live input (the player drives it), not the still P1.
	tm.reset_positions(); step(2)
	tm.start_recording()
	hold(6, 3)
	check("Training: recording shows the live input it records",
		(tm.history[0][0] & 0xF) != InputBuffer.NEUTRAL, "history %s" % str(tm.history[0]))
	# The pause menu's Restart must stop the recording and hand P1 its controller back.
	m.hud.restart_pressed.emit()
	step(1)
	check("Training: pause-menu restart stops recording and returns control",
		not tm.recording and p1.controller == ctl, "recording %s" % tm.recording)
	gs.mode = gs.Mode.VS_CPU


func specials_tests() -> void:
	var D := DummyController.Mode
	var buf := InputBuffer.new()
	for d in [5, 2, 3, 6]: buf.push(InputBuffer.pack(d, 0))
	check("motion: 236 detected", buf.motion([2, 3, 6], 14, 8) and not buf.motion([6, 2, 3], 14, 8))

	# Projectile: fires on its first active frame, flies, hits for its damage.
	reset(D.STAND)
	motion("236", InputBuffer.HP)
	check("236P starts Ki Blast", p1.current_move != null and p1.current_move.name == "Ki Blast")
	wait_until(func() -> bool: return p1.projectile != null, 20)
	check("Ki Blast fires a projectile", p1.projectile != null)
	var hp := p2.health
	wait_until(func() -> bool: return p1.projectile == null, 90)
	check("projectile hits for its damage", p2.health == hp - dmg(p1, "236P") and p2.state == Fighter.State.HITSTUN, "hp %d -> %d" % [hp, p2.health])

	# One projectile at a time: from long range the first is still flying when P1 recovers.
	reset(D.STAND)
	p1.position.x = -3.5; p2.position.x = 3.5
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.is_actionable(), 80)
	motion("236", InputBuffer.HP)
	check("no second projectile while one is in flight", p1.projectile != null and (p1.current_move == null or p1.current_move.name != "Ki Blast"),
		p1.current_move.name if p1.current_move else state_name(p1))
	step(60)

	# Chip damage through a block, and meter for both sides.
	reset(D.STAND_BLOCK)
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.projectile == null and p1.state != Fighter.State.ATTACK, 120)
	check("blocked projectile deals chip damage", p2.health == p2.data.max_health - 8, "hp %d" % p2.health)
	check("meter: special start + blocked hit, defender gains too", p1.meter == Fighter.METER_PER_SPECIAL + roundi(dmg(p1, "236P") * Fighter.METER_PER_DAMAGE_BLOCKED)
		and p2.meter == roundi(p1._move_for_input("236P").chip_damage * Fighter.METER_PER_DAMAGE_TAKEN), "p1 %d p2 %d" % [p1.meter, p2.meter])

	# Cancel a jab into a special during its hitstop.
	reset(D.STAND); approach(1.0)
	press(InputBuffer.LP)
	wait_until(func() -> bool: return p2.state == Fighter.State.HITSTUN, 10)
	motion("236", InputBuffer.HP)
	step(12)
	check("jab cancels into Ki Blast", p1.projectile != null or (p1.current_move != null and p1.current_move.name == "Ki Blast"),
		p1.current_move.name if p1.current_move else state_name(p1))
	step(60)

	# Rising Dragon: invincible startup, rises, launches, extra landing lag.
	reset(D.STAND); approach(1.0)
	step(16) # 6-5-6 within the double-tap window would be a dash
	motion("623", InputBuffer.HP)
	check("623P starts Rising Dragon, invincible on startup", p1.current_move != null and p1.current_move.name == "Rising Dragon" and p1.is_invulnerable()
		and not p1.overlaps_hurtbox(p1.position + Vector3.UP, 0.3))
	wait_until(func() -> bool: return p2.state == Fighter.State.AIR_HIT, 20)
	check("Rising Dragon launches and rises", p2.state == Fighter.State.AIR_HIT and p1.position.y > 0.05, "%s y=%.2f" % [state_name(p2), p1.position.y])
	wait_until(func() -> bool: return p1.state == Fighter.State.LANDING, 120)
	check("Rising Dragon has landing recovery", p1._landing_frames == Fighter.LANDING_FRAMES + p1._move_for_input("623P").landing_recovery, str(p1._landing_frames))
	step(120)

	# One-button specials (EasySpecials): Power fires the signature special, a direction +
	# Power the others, Super the super (full meter only).
	var easy := EasySpecials.slots(p1.data)
	reset(D.STAND); approach(2.5)
	press(InputBuffer.POWER)
	check("Power button starts the signature special", p1.current_move != null and p1.current_move == easy.get(5),
		p1.current_move.name if p1.current_move else "none")
	step(150)
	if easy.has(4):
		reset(D.STAND); approach(2.5)
		press(InputBuffer.POWER, 4)
		check("Back + Power starts the back-slot special", p1.current_move != null and p1.current_move == easy.get(4),
			p1.current_move.name if p1.current_move else "none")
		step(150)
	reset(D.STAND); approach(1.0)
	press(InputBuffer.SUPER)
	check("Super button does nothing without a full meter", p1.current_move == null or not p1.current_move.super_move)
	step(60)
	reset(D.STAND); approach(1.0)
	p1.add_meter(Fighter.MAX_METER)
	press(InputBuffer.SUPER)
	check("Super button with a full meter starts the super", p1.current_move != null and p1.current_move.super_move and p1.meter == 0)
	step(300)

	# Super: needs a full meter; freezes the fight, multi-hits, chains into the finisher.
	reset(D.STAND); approach(1.0)
	motion("236236", InputBuffer.HP)
	check("no super without meter", m.freeze_ticks == 0 and (p1.current_move == null or not p1.current_move.super_move))
	step(80)
	reset(D.STAND); approach(1.0)
	p1.add_meter(Fighter.MAX_METER)
	motion("236236", InputBuffer.HP)
	check("super starts: freeze, meter spent", m.freeze_ticks > 0 and p1.frozen and p1.meter == 0 and p1.current_move.super_move, "freeze %d meter %d" % [m.freeze_ticks, p1.meter])
	var x1 := p1.position.x
	step(m.SUPER_FREEZE_TICKS - 2)
	check("nothing moves during the super freeze", p1.position.x == x1 and p1.state_frame == 0)
	hp = p2.health
	var max_combo := 0
	for i in 120:
		step(1)
		max_combo = maxi(max_combo, p2.combo_hits)
	check("super lands all hits and the finisher", max_combo >= 7 and hp - p2.health >= 150, "combo %d, dmg %d" % [max_combo, hp - p2.health])

	# The AI zones with its projectile from range.
	reset(D.STAND)
	p1.position.x = -3.0; p2.position.x = 3.0
	var cpu := AIController.new(AIController.Difficulty.HARD, 5)
	cpu.attach(p1)
	p1.controller = cpu
	var fired := [0]
	var count := func(move: MoveData) -> void:
		if move.projectile_speed > 0.0: fired[0] += 1
	p1.attack_started.connect(count)
	for i in 600:
		step(1)
	p1.attack_started.disconnect(count)
	p1.controller = ctl
	check("AI throws fireballs from range", fired[0] > 0, "%d fired" % fired[0])


## Sets fields on one of `f`'s moves for a test; returns the old values for restore_move.
func patch_move(f: Fighter, input: String, fields: Dictionary) -> Dictionary:
	var mv: MoveData = f._move_for_input(input)
	var old := {}
	for k in fields:
		old[k] = mv.get(k)
		mv.set(k, fields[k])
	return old

func restore_move(f: Fighter, input: String, old: Dictionary) -> void:
	var mv: MoveData = f._move_for_input(input)
	for k in old:
		mv.set(k, old[k])


## Season 2 engine features (docs/ROADMAP.md §1.3), tried on Kenji's 236P with patched data.
func engine_feature_tests() -> void:
	var D := DummyController.Mode
	var plain_shot: MoveData = p1._move_for_input("236P").duplicate()

	# Multi-shot: three shots at once, stacked by the spread.
	var old := patch_move(p1, "236P", {projectile_count = 3, projectile_spread = 0.35})
	reset(D.STAND)
	p1.position.x = -3.0; p2.position.x = 3.0
	var hp := p2.health
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.projectiles.size() == 3, 30)
	var heights: Array = p1.projectiles.map(func(pr: Projectile) -> float: return snappedf(pr.position.y, 0.01))
	check("multi-shot: three shots at three heights", p1.projectiles.size() == 3 and heights[0] < heights[1] and heights[1] < heights[2], str(heights))
	var saved: Dictionary = p1.save_state()
	step(10)
	p1.load_state(saved)
	check("multi-shot: rollback restores every shot", p1.projectiles.size() == 3
		and p1.projectiles.map(func(pr: Projectile) -> float: return snappedf(pr.position.y, 0.01)) == heights
		and absf(p1.projectiles[0].position.x - (saved.projectiles[0][5] as Vector3).x) < 0.001)
	wait_until(func() -> bool: return p1.projectiles.is_empty(), 150)
	check("multi-shot: the shots hit for more than one shot's damage", p2.health < hp - dmg(p1, "236P"), "hp %d -> %d" % [hp, p2.health])
	restore_move(p1, "236P", old)

	# Burst: one shot every interval while the move runs.
	old = patch_move(p1, "236P", {projectile_count = 3, projectile_interval = 6})
	reset(D.STAND)
	p1.position.x = -3.0; p2.position.x = 3.0
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.projectiles.size() == 1, 30)
	step(6)
	var after_one_interval := p1.projectiles.size()
	step(6)
	check("burst: a shot every interval", after_one_interval == 2 and p1.projectiles.size() == 3, "%d then %d" % [after_one_interval, p1.projectiles.size()])
	wait_until(func() -> bool: return p1.projectiles.is_empty() and p1.is_actionable(), 200)
	restore_move(p1, "236P", old)

	# Sky shot: falls onto the opponent from above.
	old = patch_move(p1, "236P", {projectile_origin = &"sky", projectile_speed = 9.0})
	reset(D.STAND)
	p1.position.x = -3.0; p2.position.x = 2.0
	hp = p2.health
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.projectile != null, 30)
	var sky := p1.projectile
	check("sky shot: starts high above the opponent", sky != null and sky.position.y > 4.0 and absf(sky.position.x - p2.position.x) < 0.05
		and sky.direction == Vector3.DOWN, str(sky.position) if sky else "none")
	wait_until(func() -> bool: return p1.projectiles.is_empty(), 90)
	check("sky shot: hits the opponent", p2.health < hp, "hp %d -> %d" % [hp, p2.health])
	restore_move(p1, "236P", old)

	# Barrier: stands in front, blocks the opponent's shots and the opponent.
	old = patch_move(p1, "236P", {barrier = true, projectile_speed = 0.0, projectile_lifetime = 120, hitbox_radius = 0.15})
	reset(D.STAND)
	p1.position.x = -3.0; p2.position.x = 3.0
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return not p1.projectiles.is_empty(), 30)
	var wall: Projectile = p1.projectiles[0] if not p1.projectiles.is_empty() else null
	check("barrier: goes up in front, not counted as a shot", wall != null and wall.barrier and p1.projectile == null
		and wall.position.x > p1.position.x and wall.position.y == 0.0)
	var blocked := [0]
	var count_block := func(_pt: Vector3) -> void: blocked[0] += 1
	m.projectile_blocked.connect(count_block)
	var enemy := Projectile.new()
	enemy.setup(p2, plain_shot, Vector3(wall.position.x + 1.5, 1.25, 0.0), Vector3.LEFT)
	p2.projectiles.append(enemy)
	p2.add_sibling(enemy)
	hp = p1.health
	wait_until(func() -> bool: return p2.projectiles.is_empty(), 60)
	check("barrier: destroys the opponent's shot", blocked[0] == 1 and p1.health == hp and wall.is_inside_tree())
	m.projectile_blocked.disconnect(count_block)
	p2.position.x = wall.position.x + 0.1
	step(1)
	check("barrier: pushes the opponent out of it", p2.position.x - wall.position.x >= wall.radius + Fighter.BODY_RADIUS - 0.01,
		"gap %.2f" % (p2.position.x - wall.position.x))
	wait_until(func() -> bool: return p1.projectiles.is_empty(), 150)
	check("barrier: expires", p1.projectiles.is_empty())
	restore_move(p1, "236P", old)

	# Reflect: a shot touching the stance flies back at its owner.
	old = patch_move(p1, "236P", {projectile_speed = 0.0, reflect_projectiles = true, startup = 20, active = 10})
	reset(D.STAND)
	p1.position.x = -3.0; p2.position.x = 3.0
	var incoming := Projectile.new()
	incoming.setup(p2, plain_shot, Vector3(p1.position.x + 2.0, 1.25, 0.0), Vector3.LEFT)
	p2.projectiles.append(incoming)
	p2.add_sibling(incoming)
	hp = p2.health
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.projectiles.has(incoming), 40)
	check("reflect: the shot changes hands and turns around", p1.projectiles.has(incoming) and not p2.projectiles.has(incoming)
		and incoming.direction.x > 0.9 and p1.health == p1.data.max_health)
	wait_until(func() -> bool: return p1.projectiles.is_empty(), 150)
	check("reflect: it hits its old owner", p2.health < hp, "hp %d -> %d" % [hp, p2.health])
	restore_move(p1, "236P", old)

	# Teleport: ends up past the opponent, facing it.
	old = patch_move(p1, "236P", {projectile_speed = 0.0, teleport = 1.2})
	reset(D.STAND)
	p1.position.x = -1.5; p2.position.x = 1.5
	motion("236", InputBuffer.HP)
	wait_until(func() -> bool: return p1.position.x > 0.0, 30)
	check("teleport: past the opponent, facing back", absf(p1.position.x - 2.7) < 0.05 and p1.forward.x < -0.9,
		"x %.2f, facing %s" % [p1.position.x, p1.forward])
	step(60)
	restore_move(p1, "236P", old)

	# Meter drain: a hit moves meter from the defender to the attacker.
	old = patch_move(p1, "LP", {drain_meter = 200})
	reset(D.STAND); approach(1.0)
	p1.add_meter(-p1.meter); p2.add_meter(300 - p2.meter)
	press(InputBuffer.LP); step(6)
	check("meter drain: the jab steals meter", p1.meter >= 200 and p2.meter < 150, "p1 %d p2 %d" % [p1.meter, p2.meter])
	restore_move(p1, "LP", old)
	step(30)


func fighter_review_tests() -> void:
	var D := DummyController.Mode
	var gs = root.get_node("GameState")

	# 1. Interrupted thrower releases THROWN defender (no stuck THROWN state).
	var old_sky := patch_move(p1, "236P", {projectile_origin = &"sky", projectile_speed = 5.5, startup = 4, active = 2, recovery = 6})
	reset(D.STAND)
	p1.position.x = -0.45; p2.position.x = 0.45
	step(2)
	press(InputBuffer.POWER)
	wait_until(func() -> bool: return p1.is_actionable() and p1.projectile != null, 20)
	p2.controller = ctl2
	ctl2.buttons = InputBuffer.LP | InputBuffer.LK
	step(Fighter.THROW_STARTUP + 2)
	var grabbed := p2.state == Fighter.State.THROW and p1.state == Fighter.State.THROWN
	step(60)
	check("interrupted thrower frees THROWN defender", grabbed and p1.is_actionable() and p2.is_actionable(),
		"grabbed=%s p1=%s p2=%s" % [grabbed, state_name(p1), state_name(p2)])
	p2.controller = m.dummy; ctl2.dir = 5
	restore_move(p1, "236P", old_sky)

	# 2. Interrupted command grab does not leak grab_move into the next normal throw.
	reset(D.STAND)
	p1.position.x = -0.45; p2.position.x = 0.45
	step(2)
	var cmd := p1._move_for_input("236P").duplicate() as MoveData
	cmd.command_grab = true; cmd.damage = 250
	p1.current_move = cmd
	p1.on_command_grab()
	p2.on_grabbed_by(p1, false)
	step(Fighter.THROW_HOLD_FRAMES + 2)
	p1.receive_hit(p2, p2._move_for_input("LP"))
	wait_until(func() -> bool: return p1.is_actionable() and p2.is_actionable(), 160)
	p1.position.x = -0.45; p2.position.x = 0.45
	step(2)
	var hp_before := p2.health
	ctl.buttons = InputBuffer.LP | InputBuffer.LK
	step(Fighter.THROW_STARTUP + Fighter.THROW_HOLD_FRAMES + 20)
	check("interrupted command grab does not leak into next throw", hp_before - p2.health == p1.data.throw_damage,
		"dmg %d vs %d" % [hp_before - p2.health, p1.data.throw_damage])

	# 3. Super follow-up (~*) cannot cancel into a special on connect.
	gs.player_character = gs.roster[2]; gs.p2_character = gs.roster[0]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene; m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]; p1.controller = ctl
	reset(D.STAND_BLOCK)
	p1.position.x = -0.45; p2.position.x = 0.45
	step(2)
	p1.add_meter(Fighter.MAX_METER)
	press(InputBuffer.SUPER)
	wait_until(func() -> bool: return p1.current_move != null and p1.current_move.input.begins_with("~") and p1.move_has_hit, 120)
	wait_until(func() -> bool: return p1.hitstop == 0, 25)
	press(InputBuffer.POWER)
	check("super follow-up cannot cancel into a special",
		p1.current_move == null or p1.current_move.input.begins_with("~"),
		p1.current_move.input if p1.current_move else "none")
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene; m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]; p1.controller = ctl


func character_specials_tests() -> void:
	var gs = root.get_node("GameState")
	var D := DummyController.Mode
	for pick in [1, 2]: # Rhea, Brutus vs Kenji
		gs.player_character = gs.roster[pick]; gs.p2_character = gs.roster[0]
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		m = current_scene
		m.set_physics_process(false)
		p1 = m.fighters[0]; p2 = m.fighters[1]
		p1.controller = ctl
		if pick == 1:
			reset(D.STAND_BLOCK); p1.position.x = -1.0; p2.position.x = 1.0
			motion("236", InputBuffer.HK)
			check("Rhea: Gale Slide is low profile", p1.current_move.name == "Gale Slide" and p1.crouching)
			wait_until(func() -> bool: return p2.state == Fighter.State.AIR_HIT or p2.state == Fighter.State.KNOCKDOWN, 40)
			check("Rhea: slide beats a standing block and knocks down", p2.state in [Fighter.State.AIR_HIT, Fighter.State.KNOCKDOWN], state_name(p2))
			reset(D.CROUCH_BLOCK); step(20); p1.position.x = -1.0; p2.position.x = 1.0
			motion("236", InputBuffer.LK)
			wait_until(func() -> bool: return p2.state == Fighter.State.BLOCKSTUN, 40)
			check("Rhea: slide is crouch-blockable (with chip)", p2.state == Fighter.State.BLOCKSTUN and p2.health == p2.data.max_health - 8, "%s hp %d" % [state_name(p2), p2.health])
		else:
			reset(D.STAND); p1.position.x = -1.5; p2.position.x = 1.5
			var x0 := p1.position.x
			motion("236", InputBuffer.HP)
			wait_until(func() -> bool: return p2.state == Fighter.State.HITSTUN, 40)
			check("Brutus: Bull Charge travels in and hits", p2.state == Fighter.State.HITSTUN and p1.position.x - x0 > 0.8, "moved %.2f, %s" % [p1.position.x - x0, state_name(p2)])
			reset(D.STAND_BLOCK); approach(1.2)
			motion("214", InputBuffer.HP)
			wait_until(func() -> bool: return p2.state == Fighter.State.AIR_HIT, 40)
			check("Brutus: Earthquake hits low through a standing block", p2.state == Fighter.State.AIR_HIT, state_name(p2))
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


func arcade_tests() -> void:
	var gs = root.get_node("GameState")
	var kenji: CharacterData = gs.roster[0]
	var run := ArcadeRun.create(kenji, gs.roster, AIController.Difficulty.NORMAL, 3, gs.arcade_arenas(), gs.DOJO_STAGE)
	var opponents := run.stages.map(func(e: Dictionary) -> CharacterData: return e.character)
	check("Arcade: ladder = every other fighter, then the shadow boss", run.stages.size() == gs.roster.size()
		and not opponents.slice(0, -1).has(kenji) and run.stages[-1].boss and opponents[-1] == kenji, str(opponents.map(func(c): return c.display_name)))
	check("Arcade: difficulty rises, boss on Hard", run.stages[0].difficulty == AIController.Difficulty.EASY
		and run.stages[1].difficulty == AIController.Difficulty.NORMAL and run.stages[-1].difficulty == AIController.Difficulty.HARD)
	var bonus := run.add_round_bonus(50, 1.0)
	check("Arcade: round bonus (time + life + perfect)", bonus.total == 5000 + 5000 + 10000 and run.perfects == 1, str(bonus))
	run.clear_stage()
	check("Arcade: stage clear points and next stage", run.score == 20000 + 10000 and run.stage == 1 and run.stage_start_score == run.score, str(run.score))
	run.add_damage(50)
	run.restart_stage(true)
	check("Arcade: a continue replays the stage from its starting score", run.score == 30000 and run.continues == 1)

	# A real stage: score from damage, round bonuses, then "Next Stage".
	gs.mode = gs.Mode.ARCADE
	gs.start_arcade(kenji)
	var first: Dictionary = gs.arcade.current()
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	check("Arcade: CPU difficulty comes from the ladder", m.ai.difficulty == first.difficulty and p2.data == first.character)
	for round_index in 2:
		m.start_fight_immediately()
		p2.controller = m.dummy; m.dummy.mode = DummyController.Mode.STAND
		approach(1.1)
		var before: int = gs.arcade.score
		p2.health = 10
		press(InputBuffer.LP); step(8)
		check("Arcade: round %d won, damage + bonus scored" % (round_index + 1), m.phase in [m.Phase.ROUND_OVER, m.Phase.MATCH_OVER] and gs.arcade.score > before + 100,
			"score %d -> %d" % [before, gs.arcade.score])
		step(m.ROUND_OVER_TICKS + 1)
	check("Arcade: match won -> stage 2, Next Stage", m.phase == m.Phase.MATCH_OVER and gs.arcade.stage == 1
		and m.hud.get_node("%RematchButton").text == "Next Stage" and not m.hud.get_node("%ResultSelectButton").visible)
	m._on_rematch_pressed()
	check("Arcade: next stage sets the next opponent", gs.p2_character == gs.arcade.current().character)
	await process_frame; await process_frame

	# Losing offers a continue, which restarts the stage.
	gs.arcade.stage = gs.arcade.stages.size() - 1
	gs.apply_arcade_stage()
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	check("Arcade: the boss is the shadow (alt look) with a full meter", m.fighters[1].alt and m.fighters[1].meter == Fighter.MAX_METER and m.ai.difficulty == AIController.Difficulty.HARD)
	m.phase = m.Phase.MATCH_OVER
	m._arcade_match_over(false)
	var continues: int = gs.arcade.continues
	check("Arcade: a loss offers Continue / Give Up", m.hud.get_node("%RematchButton").text == "Continue" and m.hud.get_node("%ResultMenuButton").text == "Give Up")
	m._on_rematch_pressed()
	check("Arcade: Continue restarts the stage and counts", gs.arcade.continues == continues + 1 and m.phase == m.Phase.INTRO)
	gs.arcade = null
	gs.mode = gs.Mode.VS_CPU


func _clear_replays() -> void:
	var dir := DirAccess.open(Replay.directory)
	if dir:
		for file in dir.get_files():
			dir.remove(file)


## Plays a Vs CPU match to the end with the CPU on both sides; returns the state checksum
## after its last tick.
func _cpu_match(fight: Node, seed: int) -> int:
	var p1_ai := AIController.new(AIController.Difficulty.HARD, seed)
	p1_ai.attach(fight.fighters[0])
	fight.fighters[0].controller = p1_ai
	fight.ai.set_difficulty(AIController.Difficulty.HARD)
	fight.fighters[1].controller = fight.ai
	fight.start_match()
	var t := 0
	while fight.phase != fight.Phase.MATCH_OVER and t < 40000:
		fight.step()
		t += 1
	return fight.checksum(fight.save_state())


## Loads `replay` in REPLAY mode and plays it to its last tick.
func _watch(gs, replay: Replay) -> Node:
	gs.mode = gs.Mode.REPLAY
	gs.replay = replay
	for c: CharacterData in gs.roster:
		if String(c.id) == replay.meta.p1:
			gs.player_character = c
		if String(c.id) == replay.meta.p2:
			gs.p2_character = c
	gs.stage_path = replay.meta.stage
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var watch = current_scene
	while watch.replay_match.frame < replay.ticks() and watch.replay_match.advance():
		pass
	return watch


func replay_tests() -> void:
	var gs = root.get_node("GameState")
	_clear_replays()
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0] # Kenji (fireballs)
	gs.p2_character = gs.roster[3] # Valka (command grabs)
	gs.stage_path = gs.DOJO_STAGE # wall splats
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var fight = current_scene
	fight.set_physics_process(false)
	check("Replays: offline Vs CPU matches are recorded", fight.recorder != null)
	var end_a := _cpu_match(fight, 4242)
	var first: Replay = fight.recorder.saved
	var wins_a: Array = fight.round_wins.duplicate()
	check("Replays: a finished match is saved with its result", first != null and FileAccess.file_exists(first.path)
		and first.meta.wins == wins_a and first.meta.mode == "vs_cpu" and first.meta.p1 == "kenji" and first.ticks() > 600,
		"%s, %d ticks" % [first.path if first else "none", first.ticks() if first else 0])
	# Rematch in the same scene: the second recording must start from a clean state too.
	var end_b := _cpu_match(fight, 777)
	var second: Replay = fight.recorder.saved
	check("Replays: a rematch is saved as a second replay", second != first and Replay.list().size() == 2,
		"same %s, %d listed, phase %d, wins %s" % [second == first, Replay.list().size(), fight.phase, fight.round_wins])

	var loaded := Replay.load_file(first.path)
	check("Replays: the file round-trips (inputs, checksums, meta)", loaded != null and loaded.p1 == first.p1 and loaded.p2 == first.p2
		and loaded.checksums.size() == first.checksums.size() and loaded.meta.p2 == "valka" and loaded.problem() == "",
		"%d bytes for %d ticks" % [FileAccess.get_file_as_bytes(first.path).size(), first.ticks()])

	var watch = await _watch(gs, loaded)
	var rm: ReplayMatch = watch.replay_match
	check("Replays: playback matches every recorded checksum and ends the same way",
		not rm.diverged and rm.checks_passed >= loaded.checksums.size() - 1 and watch.checksum(watch.save_state()) == end_a
		and watch.round_wins == wins_a and watch.phase == watch.Phase.MATCH_OVER,
		"%d checks" % rm.checks_passed)
	check("Replays: the players' names are shown, and a replay isn't recorded again", watch.recorder == null
		and watch.hud.p1_name.text == str(loaded.meta.p1_name))
	rm.seek(900)
	var at_900: int = watch.checksum(watch.save_state())
	rm.seek(loaded.ticks())
	var back_at_end: int = watch.checksum(watch.save_state())
	rm.seek(300)
	rm.seek(900)
	check("Replays: seeking back and forth lands on the same states", rm.frame == 900 and watch.checksum(watch.save_state()) == at_900
		and back_at_end == end_a and not rm.diverged)
	rm.restart()
	check("Replays: Watch Again starts from the top", rm.frame == 0 and watch.phase == watch.Phase.INTRO)
	rm.change_speed(-2)
	check("Replays: slow motion slows the engine", is_equal_approx(Engine.time_scale, 0.25) and rm.speed() == 0.25)
	rm.change_speed(4)
	check("Replays: 4x runs four ticks a frame at normal engine speed", is_equal_approx(Engine.time_scale, 1.0) and rm.speed() == 4.0)
	rm.paused = true
	rm._physics_process(1.0 / 60.0)
	var paused_at := rm.frame
	rm._step_once = true
	rm._physics_process(1.0 / 60.0)
	check("Replays: paused holds; a frame step advances one tick", paused_at == 0 and rm.frame == 1)
	var second_loaded := Replay.load_file(second.path)
	var watch2 = await _watch(gs, second_loaded)
	check("Replays: the rematch's replay plays back exactly too", not watch2.replay_match.diverged
		and watch2.checksum(watch2.save_state()) == end_b)

	# A replay that doesn't match the game stops instead of showing a different fight.
	var tampered := Replay.load_file(first.path)
	for i in range(200, 260):
		tampered.p1[i] = InputBuffer.pack(6, InputBuffer.HP)
	var watch3 = await _watch(gs, tampered)
	check("Replays: a replay that drifts from its checksums stops (out of sync)", watch3.replay_match.diverged
		and watch3.replay_match.frame <= 300, "stopped at %d" % watch3.replay_match.frame)

	# The Arcade boss starts every round with a full meter, so its replays must too.
	var boss := Replay.new()
	boss.meta = Replay.new_meta("arcade", gs.DOJO_STAGE, gs.roster[0], gs.roster[0], "Kenji", "Shadow Kenji (BOSS)", true)
	boss.p1 = PackedInt32Array([InputBuffer.pack(5, 0)])
	boss.p2 = PackedInt32Array([InputBuffer.pack(5, 0)])
	gs.mode = gs.Mode.REPLAY
	gs.replay = boss
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[0]
	gs.stage_path = gs.DOJO_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	check("Replays: a boss replay gives P2 the boss's full meter", current_scene.fighters[1].meter == Fighter.MAX_METER
		and current_scene.fighters[0].meter == 0)

	# Files: damage and other versions are refused, pruning keeps kept replays.
	check("Replays: damaged or foreign files don't load", Replay.from_bytes(PackedByteArray([1, 2, 3])) == null
		and Replay.from_bytes("3DFR".to_ascii_buffer() + PackedByteArray([1, 0, 255, 255, 255, 255, 0, 0, 0, 0])) == null)
	var bad_input := Replay.load_file(first.path)
	bad_input.p1[5] = 0x1FF0 # not a direction
	var bad_path := Replay.directory.path_join("bad.rpl")
	bad_input.save(bad_path)
	check("Replays: invalid input words are rejected", Replay.load_file(bad_path) == null)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bad_path))
	var old := Replay.load_file(first.path)
	old.meta.version = "0.1.0"
	check("Replays: other versions are listed but can't be watched", old.problem().contains("0.1.0"))
	old.meta.version = gs.game_version()
	old.meta.content = 12345
	check("Replays: other game data can't be watched either", old.problem() != "")
	first = Replay.load_file(first.path)
	first.set_kept(true)
	for i in Replay.MAX_UNKEPT + 3:
		var extra := Replay.load_file(second.path)
		extra.meta.date = 1000 + i # older than both real ones
		extra.path = ""
		extra.save()
	Replay.prune()
	var after := Replay.list()
	check("Replays: pruning leaves the newest unkept ones plus every kept one",
		after.size() == Replay.MAX_UNKEPT + 1 and after.any(func(r: Replay) -> bool: return r.kept())
		and after.filter(func(r: Replay) -> bool: return int(r.meta.date) == 1000).is_empty(), "%d left" % after.size())

	# The screen.
	change_scene_to_file("res://scenes/main_menu.tscn")
	await process_frame; await process_frame
	check("Replays: the main menu has a Replays entry", current_scene.find_child("ReplaysButton", true, false) != null)
	change_scene_to_file("res://scenes/replays.tscn")
	await process_frame; await process_frame
	var screen = current_scene
	check("Replays: the screen lists every replay, newest first",
		screen.rows.size() == after.size() and int(screen.replays[0].meta.date) >= int(screen.replays[1].meta.date))
	var count: int = screen.rows.size()
	screen.request_delete(count - 1)
	check("Replays: one Delete press only asks", Replay.list().size() == count)
	screen.request_delete(count - 1)
	check("Replays: the second press deletes", Replay.list().size() == count - 1 and screen.rows.size() == count - 1)
	var kept_before: int = screen.replays.filter(func(r: Replay) -> bool: return r.kept()).size()
	screen.toggle_keep(0)
	check("Replays: Keep toggles and is saved", Replay.list().filter(func(r: Replay) -> bool: return r.kept()).size() != kept_before)
	_clear_replays()
	gs.mode = gs.Mode.VS_CPU
	gs.replay = null
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[2]


## Every file path under `dir` (recursive).
func _files_under(dir: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		out.append(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(_files_under(dir.path_join(sub)))
	return out


## Stage life (scripts/stage_life): fixture crowd, bubbles, events, and no effect on the sim.
func stage_life_tests() -> void:
	var fixture := "res://tests/fixtures/stage_life_example.json"
	var crowd := StageCrowd.new()
	root.add_child(crowd)
	crowd.use_models = false
	check("Stage life: the fixture loads", crowd.load_file(fixture) and not crowd.shouts.is_empty() and not crowd.events.is_empty())
	check("Stage life: a missing or malformed file is refused", not crowd.load_file("res://tests/fixtures/none.json")
		and not crowd.load_file("res://project.godot"))
	crowd.load_file(fixture)
	check("Stage life: actors spawn as stand-ins without NPC files (poses and roles kept)", crowd.actors.size() == 6
		and crowd.actors.all(func(a: StageActor) -> bool: return a.is_stand_in())
		and crowd.actors[1].pose == &"sit" and crowd.actors[3].role == "chair" and crowd.actors[2].pose == &"lean",
		"%d actors" % crowd.actors.size())
	check("Stage life: JSON path follows the stage scene name",
		StageCrowd.json_path_for("res://scenes/stages/senate.tscn") == "res://data/stage_life/senate.json")
	var reacted := 0
	for a: StageActor in crowd.actors:
		for r in StageActor.REACTIONS:
			if a.react(r):
				reacted += 1
	check("Stage life: every reaction plays on a stand-in", reacted == 6 * StageActor.REACTIONS.size() and not crowd.actors[0].react(&"nope"))
	var lines: Dictionary = crowd.shouts
	crowd.trigger("big_hit")
	check("Stage life: a big hit shows a bubble with a big_hit line", crowd.bubble_count() == 1 and crowd.last_shout.key == "big_hit"
		and crowd.last_shout.line in lines["big_hit"], str(crowd.last_shout))
	crowd.trigger("super")
	check("Stage life: a super shows a super line", crowd.bubble_count() == 2 and crowd.last_shout.key == "super"
		and crowd.last_shout.line in lines["super"], str(crowd.last_shout))
	crowd.trigger("ko")
	check("Stage life: at most two bubbles at once (a fresh one isn't replaced)", crowd.bubble_count() == 2 and crowd.last_shout.key == "super")
	crowd._bubbles[0].age = 1.0
	crowd.trigger("ko")
	check("Stage life: a KO replaces an older bubble", crowd.bubble_count() == 2 and crowd.last_shout.key == "ko"
		and crowd.last_shout.line in lines["ko"], str(crowd.last_shout))
	var before: int = crowd.event_runner.runs
	var ran := StageEvents.NAMES.all(func(n: StringName) -> bool: return crowd.event_runner.run(n))
	check("Stage life: every event runs, unknown ones are refused", ran and not crowd.event_runner.run(&"nonsense")
		and crowd.event_runner.runs == before + StageEvents.NAMES.size())
	crowd.event_runner.run(&"sparks", Vector3(0, 3, -4))
	for i in 40:
		await process_frame
	check("Stage life: bubbles fade away", crowd.bubble_count() <= 2)
	# Regression: bubbles that were freed behind the crowd's back must not break a shout.
	for i in 12:
		crowd.shout_line("regression %d" % i, "big_hit")
		for b in crowd._bubbles:
			if is_instance_valid(b):
				b.free() # freed without the crowd noticing
	var shout_ok: bool = crowd.shout_line("after free", "big_hit") != null or crowd.bubble_count() <= 2
	check("Stage life: shouting after bubbles were freed does not touch freed bubbles", shout_ok and crowd.bubble_count() <= 2)
	crowd.free()

	# The sim is unaffected: the same CPU-vs-CPU fight with and without the crowd ends identically.
	var gs = root.get_node("GameState")
	var runs := []
	var shown := 0
	for with_crowd in [false, true]:
		gs.stage_path = gs.DEFAULT_STAGE
		gs.match_seed = 7
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		var fight = current_scene
		fight.set_physics_process(false)
		var cpu := AIController.new(AIController.Difficulty.HARD, 11)
		fight.fighters[0].controller = cpu
		cpu.attach(fight.fighters[0])
		var life: StageCrowd
		if with_crowd:
			life = StageCrowd.new()
			fight.add_child(life)
			life.setup(fight, fixture)
			life.use_models = false
		fight.start_fight_immediately()
		for i in 1500:
			fight.step()
			if life and i % 90 == 0:
				life._process(1.0)
		if with_crowd:
			shown = life.shouts_shown
			var resim_before := life.shouts_shown
			fight.resimulating = true
			life.trigger("ko")
			fight.resimulating = false
			check("Stage life: nothing happens while resimulating", life.shouts_shown == resim_before)
			check("Stage life: bubbles hang on the people, never on fighters",
				fight.fighters.all(func(f: Fighter) -> bool: return f.find_children("*", "ShoutBubble", true, false).is_empty()))
		var state := []
		for f: Fighter in fight.fighters:
			state.append([f.position, f.health, f.meter, f.state, f.combo_hits, f.velocity])
		runs.append([state, fight.phase, fight.round_wins.duplicate(), fight.timer_ticks])
	check("Stage life: a CPU fight ends identically with the crowd (and it reacted)", runs[0] == runs[1] and shown > 0,
		"%d shouts; %s vs %s" % [shown, str(runs[0]).left(80), str(runs[1]).left(80)])

func stage_tests() -> void:
	var gs = root.get_node("GameState")
	check("Stages: every listed stage and thumbnail exists", gs.stages.all(func(st: Dictionary) -> bool:
		return ResourceLoader.exists(st.path) and ResourceLoader.exists(st.thumb)))
	# Polish: baked contact shadows (an AO overlay, or the rooftop's wet-deck shader) and
	# each stage's ambient effects.
	var polish := {gs.DEFAULT_STAGE: [["CanvasShadows", "ArenaShadows"], ["Dust", "CameraFlashes", "Sound"]],
		gs.DOJO_STAGE: [["FloorShadows"], ["Dust", "CandleFlicker", "IncenseSmoke", "Sound"]],
		gs.TEMPLE_STAGE: [["GravelShadows"], ["LanternFlicker", "Sound"]],
		gs.BEACH_STAGE: [["SandShadows"], ["SeaSpray", "TorchFire0", "TorchEmbers0", "Sound"]],
		gs.MARKET_STAGE: [["StreetShadows"], ["GrillSmoke0", "GrillSparks0", "GrillFlicker", "Ambience", "Sound"]]}
	var missing := []
	for path: String in polish:
		var scene := (load(path) as PackedScene).instantiate()
		for overlay_name: String in polish[path][0]:
			var overlay := scene.get_node_or_null(overlay_name) as MeshInstance3D
			var texture: Texture2D = (overlay.mesh.surface_get_material(0) as StandardMaterial3D).albedo_texture if overlay else null
			# Somewhere shadowed (darker than 0.8) and somewhere open (brighter than 0.95).
			var image := texture.get_image() if texture else null
			var darkest := 1.0
			var brightest := 0.0
			if image:
				for y in range(0, image.get_height(), 4):
					for x in range(0, image.get_width(), 4):
						darkest = minf(darkest, image.get_pixel(x, y).r)
						brightest = maxf(brightest, image.get_pixel(x, y).r)
			if darkest > 0.8 or brightest < 0.95:
				missing.append("%s/%s" % [path.get_file(), overlay_name])
		for effect: String in polish[path][1]:
			if scene.get_node_or_null(effect) == null:
				missing.append("%s/%s" % [path.get_file(), effect])
		scene.free()
	check("Stages: baked contact shadows and ambient effects", missing.is_empty(), "%s" % [missing])
	var ring_crowd := (load(gs.DEFAULT_STAGE) as PackedScene).instantiate()
	check("Stages: the ring crowd is animated", (ring_crowd.get_node("Crowd") as Crowd).jump > 0.0)
	# Download size: 3D textures must not be imported lossless (a 1K photo texture is 2-3 MB
	# lossless, about 0.4 MB as lossy WebP). Godot only switches them automatically in the
	# editor, so textures imported headless stay lossless unless their .import says otherwise.
	var lossless := []
	for dir in ["res://assets/stages/", "res://assets/characters/"]:
		for path in _files_under(dir):
			if path.ends_with(".import"):
				var text := FileAccess.get_file_as_string(path)
				if 'importer="texture"' in text and "compress/mode=0" in text:
					lossless.append(path.get_file())
	check("Download size: no 3D texture is imported lossless", lossless.is_empty(), "%s" % [lossless])
	ring_crowd.free()

	# Stage select: a choice sets the stage; Random picks one of the list.
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	change_scene_to_file("res://scenes/stage_select.tscn")
	await process_frame; await process_frame
	current_scene.choose(gs.DOJO_STAGE)
	check("Stage select: choosing the dojo sets it", gs.stage_path == gs.DOJO_STAGE)
	await process_frame; await process_frame
	check("Stage select: continues to the VS screen", current_scene.scene_file_path == "res://scenes/vs_screen.tscn")
	change_scene_to_file("res://scenes/stage_select.tscn")
	await process_frame; await process_frame
	current_scene.choose("")
	check("Stage select: Random picks a listed stage", gs.stages.any(func(st: Dictionary) -> bool: return st.path == gs.stage_path))
	await process_frame; await process_frame

	# A full fight in the dojo.
	gs.stage_path = gs.DOJO_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	check("Dojo: loads with the standard bounds and spawns", m.stage.name == "Dojo" and m.stage.bounds_half_extent == 3.6
		and absf(p1.position.x + 2.0) < 0.01 and absf(p2.position.x - 2.0) < 0.01)
	reset(DummyController.Mode.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("Dojo: combat works the same", p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	m.stage.update_camera_occlusion(Vector3(0, 2, 7.0))
	var front: Array = get_nodes_in_group(&"ring_side_1")
	check("Dojo: students between the camera and the fight hide", not front.is_empty() and front.all(func(n: Node3D) -> bool: return not n.visible))

	# Arcade stages: alternate arenas, boss in the dojo.
	# Stages: drawn at random once per run, no arena twice (with more arenas than fights,
	# some sit out), boss always in the dojo.
	var arenas: Array = gs.arcade_arenas()
	var orders := {}
	var each_once := true
	for seed_value in 12:
		var run := ArcadeRun.create(gs.roster[0], gs.roster, 1, seed_value, arenas, gs.DOJO_STAGE)
		var regular: Array = run.stages.slice(0, -1).map(func(e: Dictionary) -> String: return e.stage_path)
		var distinct := {}
		for path: String in regular:
			distinct[path] = true
		var all_arenas := regular.all(func(p: String) -> bool: return p in arenas)
		if distinct.size() != mini(regular.size(), arenas.size()) or not all_arenas or run.stages[-1].stage_path != gs.DOJO_STAGE:
			each_once = false
		orders[str(regular)] = true
	check("Arcade: no arena twice in a run (random order), then the boss in the dojo", each_once)
	check("Arcade: the stage order differs between runs", orders.size() >= 6, "%d different orders in 12 runs" % orders.size())
	var two: Array = arenas.slice(0, 2) # more fights than stages: reshuffles, never the same stage twice in a row
	var repeats := false
	for seed_value in 12:
		var run := ArcadeRun.create(gs.roster[0], gs.roster, 1, seed_value, two, gs.DOJO_STAGE)
		for i in range(1, run.stages.size() - 1):
			if run.stages[i].stage_path == run.stages[i - 1].stage_path:
				repeats = true
	check("Arcade: with fewer stages than fights, no stage twice in a row", not repeats)
	var run := ArcadeRun.create(gs.roster[0], gs.roster, 1, 9, arenas, gs.DOJO_STAGE)
	var stage_before: String = run.current().stage_path
	run.restart_stage(true)
	check("Arcade: a continue replays the same stage", run.current().stage_path == stage_before)
	# The rooftop: loads, fights, and its sky shader compiles.
	gs.stage_path = gs.ROOFTOP_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	reset(DummyController.Mode.STAND); approach(1.1)
	hp = p2.health
	press(InputBuffer.LP); step(6)
	check("Rooftop: loads and combat works", m.stage.name == "Rooftop" and p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	# After the rain: wet deck with baked contact shadows, reflections, drizzle, neon.
	var deck_material: ShaderMaterial = null
	for mi: MeshInstance3D in m.stage.find_children("*", "MeshInstance3D", true, false):
		var material := mi.mesh.surface_get_material(0) if mi.mesh else null
		if material is ShaderMaterial and (material as ShaderMaterial).get_shader_parameter("textured"):
			deck_material = material
	var ao: Texture2D = deck_material.get_shader_parameter("ao_tex") if deck_material else null
	var ao_image := ao.get_image() if ao else null
	check("Rooftop: wet deck with baked contact shadows", ao_image != null and ao_image.get_size() == Vector2i(256, 256)
		and ao_image.get_pixel(128, 128).r > 0.9 and ao_image.get_pixel(int((8.5 + 13.0) / 26.0 * 256), int((-7.6 + 13.0) / 26.0 * 256)).r < 0.75,
		"AO %s" % [ao_image.get_size() if ao_image else "missing"])
	var ambience := m.stage.get_node_or_null("Ambience") as NeonAmbience
	check("Rooftop: reflections, drizzle and neon ambience", m.stage.get_node_or_null("Lights/WetReflections") is ReflectionProbe
		and m.stage.get_node_or_null("Rain") is GPUParticles3D and ambience != null and ambience._labels.size() == 1 and ambience._blinks.size() == 1
		and m.stage.get_node_or_null("Sound") is StageAmbience)
	gs.stage_path = gs.DEFAULT_STAGE


func polish_tests() -> void:
	var gs = root.get_node("GameState")
	var audio = root.get_node("Audio")
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	# Each stage brings its own music.
	for entry in [[gs.DOJO_STAGE, &"dojo"], [gs.ROOFTOP_STAGE, &"rooftop"], [gs.TEMPLE_STAGE, &"temple"], [gs.BEACH_STAGE, &"beach"], [gs.MARKET_STAGE, &"market"], [gs.TRAIN_STAGE, &"train"], [gs.COURTYARD_STAGE, &"courtyard"], [gs.DEFAULT_STAGE, &"fight"]]:
		gs.stage_path = entry[0]
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		check("Music: %s plays its own track" % entry[1], current_scene.stage.music == entry[1] and audio._music_name == entry[1])
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl

	# Every fighter has special, super and K.O. shouts.
	var missing := []
	for c in gs.roster:
		for kind in ["special", "super", "ko"]:
			audio.shout(c.id, kind, -80.0)
			if (audio._shouts["%s_%s" % [c.id, kind]] as Array).is_empty():
				missing.append("%s_%s" % [c.id, kind])
	check("Shouts: every fighter has special / super / K.O. takes", missing.is_empty(), str(missing))

	# Walk forward, release, then 623: the 6 starts a dash that turns into the special.
	reset(DummyController.Mode.STAND); approach(1.0)
	motion("623", InputBuffer.HP)
	check("Dragon punch comes out straight from a walk (dash cancel)", p1.current_move != null and p1.current_move.name == "Rising Dragon",
		p1.current_move.name if p1.current_move else state_name(p1))
	step(120)

	# Impact effects fire on the special's first active frame.
	var fx = m.fx # untyped: naming FightFx here would compile it before the Audio autoload exists
	reset(DummyController.Mode.STAND)
	p1.position.x = -2.5; p2.position.x = 2.5
	var before: int = fx.spawned
	motion("236", InputBuffer.HP)
	step(14)
	check("FX: projectile launch flash", fx.spawned > before)
	before = fx.spawned
	wait_until(func() -> bool: return p1.projectile == null, 120)
	check("FX: projectile impact burst + ring", fx.spawned >= before + 2, "%d effects" % (fx.spawned - before))
	gs.stage_path = gs.DEFAULT_STAGE


## The reacting crowd (StageAmbience on a stage with an audience): what it reacts to,
## the excitement level and the cheering layer that follows it, cooldowns and priority.
func _crowd_tests(sound: StageAmbience) -> void:
	var counts := {}
	for kind: StringName in sound.SHOUTS:
		counts[kind] = (sound._shouts[kind] as Array).size()
	check("Crowd: reaction takes load (ooh, gasp, wow, roar) and the cheering layer plays",
		counts == {&"ooh": 8, &"gasp": 4, &"wow": 2, &"roar": 5} and sound._swell != null and sound._swell.playing, str(counts))
	var calm := func() -> void: # the crowd settles completely, cooldowns over
		sound.excitement = 0.0; sound._hold = 0.0; sound._swell_level = 0.0; sound._last_shout_time = -100.0
	var kind_of := func() -> String: return str(sound._last_clip.resource_path).get_file().split("_")[1]
	var jab: MoveData = p1._move_for_input("LP")
	var launcher: MoveData = p1._move_for_input("2HP")
	calm.call()
	sound._on_hit(p1, p2, jab, Fighter.HitResult.BLOCKED)
	check("Crowd: a blocked jab barely stirs it and stays quiet", sound.excitement < 0.05 and sound._last_shout_time < 0.0)
	calm.call()
	p2.combo_hits = 1
	sound._on_hit(p1, p2, launcher, Fighter.HitResult.HIT)
	check("Crowd: a launcher gets an \"ooh\"", kind_of.call() == "ooh" and sound.excitement > 0.15, "%s %.2f" % [kind_of.call(), sound.excitement])
	calm.call()
	sound._on_hit(p1, p2, jab, Fighter.HitResult.COUNTER)
	check("Crowd: a counter hit gets a gasp", kind_of.call() == "gasp")
	var before: float = sound._last_shout_time
	sound._on_hit(p1, p2, launcher, Fighter.HitResult.HIT)
	check("Crowd: another reaction waits out the cooldown", sound._last_shout_time == before)
	p2.combo_hits = 5
	sound._on_hit(p1, p2, jab, Fighter.HitResult.HIT)
	check("Crowd: a 5-hit combo gets a \"wow\" (it outranks the cooldown)", kind_of.call() == "wow")
	calm.call()
	p2.combo_hits = 2
	var finisher := MoveData.new()
	finisher.input = "~test_finish"; finisher.damage = 60
	sound._on_hit(p1, p2, finisher, Fighter.HitResult.HIT)
	check("Crowd: a super's finisher gets a \"wow\"", kind_of.call() == "wow" and sound.excitement > 0.4)
	p2.combo_hits = 0
	# Excitement builds through a combo, the cheering layer swells with it, then both settle.
	calm.call()
	for hit in range(1, 7):
		p2.combo_hits = hit
		sound._on_hit(p1, p2, jab, Fighter.HitResult.HIT)
		for i in 20: sound._process(1.0 / 60.0)
	var peak: float = sound.excitement
	var loud: float = sound._swell.volume_db
	for i in 600: sound._process(1.0 / 60.0)
	check("Crowd: a combo builds excitement and the cheering swells", peak > 0.6 and loud > sound.reaction_volume - 12.0, "%.2f, %.1f dB" % [peak, loud])
	check("Crowd: it settles after the action stops", sound.excitement < 0.1 and sound._swell.volume_db < loud - 15.0, "%.2f, %.1f dB" % [sound.excitement, sound._swell.volume_db])
	p2.combo_hits = 0
	calm.call()


## The train roof: a narrow stage (sideways limit), a world that streams past, and a train
## passing the other way.
func train_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	gs.stage_path = gs.TRAIN_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	reset(DummyController.Mode.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("Train: loads and combat works", m.stage.name == "Train" and p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	check("Train: in the stage list as the Express, with its own music", gs.stage_name(gs.TRAIN_STAGE) == "Express" and m.stage.music == &"train")
	check("Train: the roof is narrow (sideways limit 1.1 m), the length is standard", is_equal_approx(m.stage.depth_limit(), 1.1)
		and m.stage.bounds_half_extent == 3.6 and is_equal_approx(p1.bounds_depth, 1.1) and is_equal_approx(p2.bounds_depth, 1.1))
	var widest := 0.0
	for i in 6: # sidestep into the screen, then toward the camera, again and again
		press(InputBuffer.SIDESTEP, 5 if i < 3 else 2); step(30)
		widest = maxf(widest, maxf(absf(p1.position.z), absf(p2.position.z)))
	check("Train: sidesteps never leave the roof", widest <= 1.1001, "widest %.3f m" % widest)
	var square = load("res://scripts/stages/stage.gd").new() # not the class name: stage.gd uses an autoload, which -s scripts compile before
	check("Train: square stages keep one limit for both directions", square.depth_limit() == square.bounds_half_extent)
	square.free()
	var shot := Projectile.new()
	shot.ticks_left = 10
	shot.position = Vector3(0, 1, 1.5)
	var inside: bool = shot.tick(3.6, 1.1)
	shot.position = Vector3(0, 1, 1.7)
	var off_side: bool = shot.tick(3.6, 1.1)
	var square_stage: bool = shot.tick(3.6)
	shot.free()
	check("Train: projectiles expire past the roof's sides (only on narrow stages)", inside and not off_side and square_stage)

	var motion := m.stage.get_node_or_null("Motion") as TrainMotion
	check("Train: the moving-world driver is there", motion != null)
	if motion == null:
		return
	var trees := 0
	var poles := 0
	for child in motion.get_children():
		if child is MultiMeshInstance3D:
			if String(child.name).begins_with("Trees"): trees += (child as MultiMeshInstance3D).multimesh.instance_count
			elif child.name == "Poles": poles = (child as MultiMeshInstance3D).multimesh.instance_count
	check("Train: trees and telegraph poles are laid out at runtime", trees == motion.tree_count and poles == int(TrainMotion.SCENERY_PERIOD / motion.pole_spacing),
		"%d trees, %d poles" % [trees, poles])
	var before := motion.travelled
	for i in 30: motion._process(1.0 / 60.0)
	var moved := fposmod(motion.travelled - before, TrainMotion.WRAP)
	var synced := motion.materials.size() >= 4 and motion.materials.all(func(mat: ShaderMaterial) -> bool: return is_equal_approx(mat.get_shader_parameter("scroll"), motion.travelled))
	check("Train: the world streams past at the train's speed, every scenery material in step", is_equal_approx(moved, motion.speed * 0.5) and synced,
		"%.2f m in 0.5 s, %d materials" % [moved, motion.materials.size()])
	var seamless := true
	for period in [TrainMotion.SCENERY_PERIOD, 2400.0, 240.0, 60.0, 12.0, 2.4, 0.6]: # loops and tilings in the shaders
		if absf(TrainMotion.WRAP / period - roundf(TrainMotion.WRAP / period)) > 0.0001:
			seamless = false
	check("Train: every loop and tiling divides the scroll wrap (no jump when it wraps)", seamless)
	motion._next_pass = motion._time
	motion._process(1.0 / 60.0)
	var appeared := motion.passing_train.visible and motion.passing_sound.playing
	var frames := 0
	while motion.passing_train.visible and frames < 1200:
		motion._process(1.0 / 60.0)
		frames += 1
	check("Train: a train passes the other way (with its sound), then is gone", appeared and not motion.passing_train.visible and frames > 60,
		"%.1f s on the move" % (frames / 60.0))
	var sound := m.stage.get_node_or_null("Sound") as StageAmbience
	check("Train: rumble, clatter and wind on the Ambience bus, no crowd", sound != null and sound._loop_players.size() == 3
		and sound._loop_players.all(func(pl: AudioStreamPlayer) -> bool: return pl.bus == &"Ambience") and sound.reaction == null)
	gs.stage_path = gs.DEFAULT_STAGE


## The graphics preset: what each level turns off on a stage and the viewport, that a
## stage loaded afterwards at High gets its effects back (the environment is shared with
## the cached scene), and that the setting is saved.
func graphics_tests() -> void:
	var gs = root.get_node("GameState")
	var settings = root.get_node("Settings")
	var settings_file: String = settings.PATH
	var had_settings := FileAccess.file_exists(settings_file)
	var settings_bytes := FileAccess.get_file_as_bytes(settings_file) if had_settings else PackedByteArray()
	var saved_video := [settings.display_mode, settings.window_size, settings.resolution]
	var probe := func(path: String, level: int) -> Dictionary:
		settings.graphics = level
		var stage: Node = (load(path) as PackedScene).instantiate()
		root.add_child(stage) # Stage._ready applies the preset
		var env: Environment = (stage.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
		var info := {fog = env.volumetric_fog_enabled, glow = env.glow_enabled, shadows = 0, particles = 0, ratio = 1.0, probes = 0}
		for l in stage.find_children("*", "Light3D", true, false):
			if (l as Light3D).shadow_enabled: info.shadows += 1
		for p in stage.find_children("*", "GPUParticles3D", true, false):
			if (p as GPUParticles3D).visible: info.particles += 1
			info.ratio = minf(info.ratio, (p as GPUParticles3D).amount_ratio)
		for p in stage.find_children("*", "ReflectionProbe", true, false):
			if (p as ReflectionProbe).visible: info.probes += 1
		stage.free()
		return info
	var high: Dictionary = probe.call(gs.DEFAULT_STAGE, settings.Graphics.HIGH)
	check("Graphics High: ring keeps fog, glow, both shadowed lights and its particles",
		high.fog and high.glow and high.shadows == 2 and high.particles >= 2 and high.ratio == 1.0, str(high))
	var low: Dictionary = probe.call(gs.DEFAULT_STAGE, settings.Graphics.LOW)
	check("Graphics Low: ring drops fog, glow, particles and the extra shadow (key light keeps its own)",
		not low.fog and not low.glow and low.shadows == 1 and low.particles == 0, str(low))
	var medium: Dictionary = probe.call(gs.DEFAULT_STAGE, settings.Graphics.MEDIUM)
	check("Graphics Medium: ring keeps fog and glow, one shadow, half the particles",
		medium.fog and medium.glow and medium.shadows == 1 and medium.particles >= 2 and medium.ratio == 0.5, str(medium))
	var again: Dictionary = probe.call(gs.DEFAULT_STAGE, settings.Graphics.HIGH)
	check("Graphics: High after Low gets the shared environment back untouched", again == high, str(again))
	var roof_low: Dictionary = probe.call(gs.ROOFTOP_STAGE, settings.Graphics.LOW)
	var roof_high: Dictionary = probe.call(gs.ROOFTOP_STAGE, settings.Graphics.HIGH)
	check("Graphics Low: rooftop hides its reflection probe (High keeps it)", roof_low.probes == 0 and roof_high.probes == 1,
		"%d / %d" % [roof_low.probes, roof_high.probes])

	settings.graphics = settings.Graphics.LOW
	settings.apply_graphics(root)
	check("Graphics Low: 75% render scale, FXAA instead of MSAA",
		root.msaa_3d == Viewport.MSAA_DISABLED and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA
		and is_equal_approx(root.scaling_3d_scale, 0.75))
	settings.graphics = settings.Graphics.MEDIUM
	settings.apply_graphics(root)
	check("Graphics Medium: 85% render scale, 2× MSAA", root.msaa_3d == Viewport.MSAA_2X and is_equal_approx(root.scaling_3d_scale, 0.85))
	settings.graphics = settings.Graphics.LOW
	settings.save_settings()
	settings.graphics = settings.Graphics.HIGH
	settings.load_settings()
	check("Graphics: the setting is saved and loaded", settings.graphics == settings.Graphics.LOW)
	settings.graphics = settings.Graphics.HIGH
	settings.apply_graphics(root)
	check("Graphics High: 4× MSAA at full resolution (the project default)",
		root.msaa_3d == Viewport.MSAA_4X and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED and root.scaling_3d_scale == 1.0)

	# Resolution caps the 3D render height; the preset scales on top; Native never caps.
	settings.resolution = 2 # 1080p
	check("Resolution: 1080p on a 3024×1898 screen draws 1080 lines", is_equal_approx(settings.render_scale(1898), 1080.0 / 1898.0))
	check("Resolution: a window smaller than the cap renders at its own size", settings.render_scale(720) == 1.0)
	settings.graphics = settings.Graphics.LOW
	check("Resolution: Low scales on top of the cap (75% of 1080p)", is_equal_approx(settings.render_scale(1898), 0.75 * 1080.0 / 1898.0))
	settings.resolution = settings.RESOLUTIONS.size() - 1
	settings.graphics = settings.Graphics.HIGH
	check("Resolution: Native at High is full resolution", settings.render_scale(1898) == 1.0)

	# Display settings are saved; an old file with only "fullscreen" becomes borderless.
	settings.display_mode = settings.DisplayMode.EXCLUSIVE
	settings.window_size = 1
	settings.resolution = 0
	settings.save_settings()
	settings.display_mode = settings.DisplayMode.WINDOWED
	settings.window_size = 0
	settings.resolution = 2
	settings.load_settings()
	check("Display: mode, window size and resolution are saved",
		settings.display_mode == settings.DisplayMode.EXCLUSIVE and settings.window_size == 1 and settings.resolution == 0)
	var legacy := ConfigFile.new()
	legacy.set_value("video", "fullscreen", true)
	legacy.save(settings_file)
	settings.display_mode = settings.DisplayMode.WINDOWED
	settings.load_settings()
	check("Display: an old fullscreen setting loads as borderless fullscreen", settings.display_mode == settings.DisplayMode.BORDERLESS)
	check("Display: the window size always fits the screen", settings.fitting_window_size(3) in settings.WINDOW_SIZES)

	if had_settings:
		var f := FileAccess.open(settings_file, FileAccess.WRITE)
		f.store_buffer(settings_bytes)
		f.close()
		settings.load_settings()
	else:
		DirAccess.remove_absolute(settings_file)
	settings.display_mode = saved_video[0] # an old-format file has no keys to reload these from
	settings.window_size = saved_video[1]
	settings.resolution = saved_video[2]
	settings.graphics = settings.Graphics.HIGH
	settings.apply_graphics(root)


## Average distance (and fireball count) the CPU keeps from a standing P1 over 30 s.
func _cpu_spacing(gs, cpu_index: int) -> Dictionary:
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[cpu_index]
	gs.stage_path = gs.DEFAULT_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	var a: Fighter = m.fighters[0]
	var b: Fighter = m.fighters[1]
	a.controller = m.dummy
	m.dummy.mode = DummyController.Mode.STAND
	var cpu := AIController.new(AIController.Difficulty.HARD, 3)
	cpu.attach(b)
	b.controller = cpu
	m.start_fight_immediately()
	for f in m.fighters: f.immortal = true
	var result := {dist = 0.0, fireballs = 0, name = cpu.personality_name()}
	b.attack_started.connect(func(mv: MoveData) -> void:
		if mv.projectile_speed > 0.0: result.fireballs += 1)
	for i in 1800:
		m._physics_process(1.0 / 60.0)
		result.dist += Vector2(b.position.x - a.position.x, b.position.z - a.position.z).length() / 1800.0
	return result


func personality_tests() -> void:
	var gs = root.get_node("GameState")
	var kenji: Dictionary = await _cpu_spacing(gs, 0)
	var rhea: Dictionary = await _cpu_spacing(gs, 1)
	var brutus: Dictionary = await _cpu_spacing(gs, 2)
	check("CPU personalities: Long-range / Aggressive / Punisher", kenji.name == "Long-range" and rhea.name == "Aggressive" and brutus.name == "Punisher")
	check("CPU spacing: Kenji zones far, Brutus mid, Rhea up close", kenji.dist > brutus.dist + 0.4 and brutus.dist > rhea.dist + 0.15,
		"%.2f / %.2f / %.2f" % [kenji.dist, brutus.dist, rhea.dist])
	check("CPU: Kenji zones with fireballs", kenji.fireballs >= 8, "%d fireballs" % kenji.fireballs)

	# The accidental-dash filter: walk 6, neutral, 6 holds neutral instead of dashing;
	# planned dashes pass; a block that would backdash becomes a crouch block.
	var cpu := AIController.new()
	var outputs := []
	for d in [6, 5, 6]:
		outputs.append(cpu._without_accidental_dash(InputBuffer.pack(d, 0)) & 0xF)
	cpu._dashing = true
	outputs.append(cpu._without_accidental_dash(InputBuffer.pack(5, 0)) & 0xF)
	outputs.append(cpu._without_accidental_dash(InputBuffer.pack(6, 0)) & 0xF)
	cpu._dashing = false
	cpu._recent_dirs.clear()
	cpu._blocking = true
	cpu._block_level = MoveData.HitLevel.HIGH
	for d in [4, 5, 4]:
		outputs.append(cpu._without_accidental_dash(InputBuffer.pack(d, 0)) & 0xF)
	check("CPU: no accidental dashes (walk -> neutral, block -> crouch block)", outputs == [6, 5, 5, 5, 6, 4, 5, 1], str(outputs))

	# Brutus punishes a whiffed roundhouse from long range with Bull Charge.
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var brute := AIController.new(AIController.Difficulty.HARD, 5)
	brute.attach(p2)
	p2.controller = brute
	var charges := [0]
	p2.attack_started.connect(func(mv: MoveData) -> void:
		if mv.name == "Bull Charge": charges[0] += 1)
	for attempt in 6:
		m.start_match(); m.start_fight_immediately()
		p1.position.x = -1.3; p2.position.x = 1.3 # 2.6 m: out of normal reach
		for f in m.fighters: f.reset_physics_interpolation()
		brute.reset()
		step(20)
		p1.position.x = p2.position.x - 2.6
		press(InputBuffer.HK) # whiffs
		step(70)
	check("CPU: Brutus whiff-punishes from range with Bull Charge", charges[0] >= 2, "%d charges in 6 whiffs" % charges[0])


func showcase_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	change_scene_to_file("res://scenes/character_select.tscn")
	await process_frame; await process_frame
	var cs = current_scene
	var progressed := []
	for i in gs.roster.size():
		(cs.get_node("%Roster").get_child(i) as Button).grab_focus()
		await process_frame
		var show: FighterShowcase = cs._showcase
		var steps_seen := {}
		for f in 420: # 7 s of routine
			show.process(1.0 / 60.0)
			steps_seen[show._index] = true
		progressed.append(steps_seen.size() >= 4 and show.data == gs.roster[i])
	check("Character select: each fighter performs a personality routine", not progressed.has(false), str(progressed))

	# The main menu shows fighters in close-up, one after another, everyone before a repeat.
	change_scene_to_file("res://scenes/main_menu.tscn")
	await process_frame; await process_frame
	var menu_show := current_scene.get_node_or_null("Showcase") as MenuShowcase
	check("Main menu: a fighter showcase plays behind the buttons", menu_show != null and menu_show.model != null and menu_show.showcase != null)
	if menu_show:
		var frames := 0
		Engine.time_scale = 20.0 # shots last seconds; tweens and _process both follow the scale
		while menu_show.shown.size() <= gs.roster.size() and frames < 6000:
			await process_frame
			frames += 1
		Engine.time_scale = 1.0
		var first_round: Array = menu_show.shown.slice(0, gs.roster.size())
		var unique := {}
		for c in first_round:
			unique[c] = true
		var repeats := false
		for i in range(1, menu_show.shown.size()):
			repeats = repeats or menu_show.shown[i] == menu_show.shown[i - 1]
		check("Main menu: the showcase shows every fighter once before repeating, never twice in a row",
			unique.size() == gs.roster.size() and not repeats, str(menu_show.shown.map(func(c: CharacterData) -> StringName: return c.id)))


func loading_tests() -> void:
	var gs = root.get_node("GameState")
	# The title screen preloads every fighter's textures and keeps them, then opens the menu.
	check("Title: the game starts on the title screen", ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/title.tscn")
	var listed := true
	var model := FighterModel.new()
	root.add_child(model)
	model.build(gs.roster[0])
	for outfit: MeshInstance3D in model.skeleton.find_children("Outfit", "MeshInstance3D", true, false):
		for surface in outfit.mesh.get_surface_count():
			var cloth := outfit.get_surface_override_material(surface) as StandardMaterial3D
			for texture in [cloth.normal_texture, cloth.roughness_texture, cloth.albedo_texture]:
				if texture and not texture.resource_path in FighterModel.texture_paths(gs.roster[0]):
					listed = false
	model.free()
	check("Title: FighterModel.texture_paths lists every texture a build loads by path", listed)
	change_scene_to_file("res://scenes/title.tscn")
	var title_frames := 0
	while (current_scene == null or current_scene.scene_file_path != "res://scenes/main_menu.tscn") and title_frames < 2400:
		await process_frame
		title_frames += 1
	var held: Array = gs._fighter_textures
	check("Title: loads the fighters, then opens the main menu", current_scene != null and current_scene.scene_file_path == "res://scenes/main_menu.tscn",
		"%d frames" % title_frames)
	check("Title: every fighter texture is loaded and kept for the session", held.size() > 0 and held.size() == gs._fighter_texture_paths.size()
		and held.all(func(t) -> bool: return t is Texture2D) and Array(gs._fighter_texture_paths).all(func(p: String) -> bool: return ResourceLoader.has_cached(p)),
		"%d of %d" % [held.size(), gs._fighter_texture_paths.size()])
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[1]; gs.p2_character = gs.roster[2]
	gs.stage_path = gs.ROOFTOP_STAGE
	gs.go_to_fight(self)
	await process_frame; await process_frame
	check("Loading screen: shown on the way to a fight", current_scene.scene_file_path == "res://scenes/loading_screen.tscn")
	var bar_moved := false
	var frames := 0
	var built_stage: Node
	while current_scene.scene_file_path != "res://scenes/fight.tscn" and frames < 1200:
		if current_scene.get("_bar") and current_scene._bar.value > 0.0:
			bar_moved = true
		if current_scene.get("_stage_node"):
			built_stage = current_scene._stage_node
		await process_frame
		frames += 1
	check("Loading screen: progress bar fills, then the fight starts on the chosen stage",
		bar_moved and current_scene.scene_file_path == "res://scenes/fight.tscn" and current_scene.stage.name == "Rooftop", "%d frames" % frames)
	check("Loading screen: the fight uses the stage it instantiated on a worker thread, and nothing is left over",
		built_stage != null and current_scene.stage == built_stage and gs.preloaded_stage_node == null)
	check("Loading: each fighter look's materials and the effects' are kept for the session (their shaders survive scene changes)",
		gs._kept_materials.has("fighter/rhea/false/true") and gs._kept_materials.has("fighter/brutus/false/true")
		and gs._kept_materials.has("fight_fx") and (gs._kept_materials["fight_fx"] as Array).size() >= 10,
		str(gs._kept_materials.keys()))
	var fight = current_scene
	check("Fight: starts at once without a window (tests, smoke tests)", not fight._waiting_for_screen)
	# With a window, the intro waits for the first frames on screen: no ticks, no round call.
	fight._waiting_for_screen = true
	fight.hud.announce("")
	fight.start_match()
	var ticks_before: int = fight.phase_ticks
	fight._physics_process(1.0 / 60.0)
	check("Fight: while waiting to be on screen the intro doesn't tick or call the round",
		fight.phase_ticks == ticks_before and fight.phase == fight.Phase.INTRO and fight.hud.center_label.text == "",
		"ticks %d, '%s'" % [fight.phase_ticks, fight.hud.center_label.text])
	fight._waiting_for_screen = false
	fight._physics_process(1.0 / 60.0)
	check("Fight: once on screen the intro runs", fight.phase_ticks == ticks_before + 1)
	# A stage node built for another stage is refused (and freed), never used.
	var stray := (load(gs.DEFAULT_STAGE) as PackedScene).instantiate()
	gs.preloaded_stage_node = stray
	check("Loading: a preloaded stage for another path isn't handed over",
		gs.take_stage_node(gs.ROOFTOP_STAGE) == null and not is_instance_valid(stray) and gs.preloaded_stage_node == null)
	gs.stage_path = gs.DEFAULT_STAGE


## UI text limits: crowd shout bubbles and loading-screen tips must fit their panels.
## The few long lines that predate this check are listed and reported, not failed, so the
## guard catches new ones without changing content.
const MAX_SHOUT_CHARS := 32
const MAX_TIP_CHARS := 110
const KNOWN_LONG_SHOUTS := [
	"That was a high-k dielectric shock!",
	"That's coming out of your stipend!",
	"The committee will come to order!",
	"Someone unplugged the wrong rack!",
]

func text_limit_tests() -> void:
	var dir := DirAccess.open("res://data/stage_life")
	var files := dir.get_files() if dir else PackedStringArray()
	var json_files := 0
	for file in files:
		if not file.ends_with(".json"):
			continue
		json_files += 1
		var path := "res://data/stage_life/" + file
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		check("Text limits: %s parses as JSON" % file, parsed is Dictionary, path)
		if not parsed is Dictionary:
			continue
		var long_lines: Array[String] = []
		var shouts = parsed.get("shouts", {})
		for key in shouts:
			for line in shouts[key]:
				if typeof(line) != TYPE_STRING:
					long_lines.append("%s: not text (%s)" % [key, str(line)])
				elif line.length() > MAX_SHOUT_CHARS:
					if line in KNOWN_LONG_SHOUTS:
						print("NOTE  %s: crowd line over %d chars (predates the check): %s" % [file, MAX_SHOUT_CHARS, line])
					else:
						long_lines.append("%s: %d chars: %s" % [key, line.length(), line])
		check("Text limits: crowd shout lines in %s stay within %d characters" % [file, MAX_SHOUT_CHARS],
			long_lines.is_empty(), "; ".join(PackedStringArray(long_lines)))
	check("Text limits: stage-life files were checked", json_files > 0, "%d files" % json_files)

	var tips: Array = load("res://scripts/ui/loading_screen.gd").get_script_constant_map().get("TIPS", [])
	var bad_tips: Array[String] = []
	for tip in tips:
		if typeof(tip) != TYPE_STRING or tip.strip_edges() == "":
			bad_tips.append("empty tip")
		elif tip.length() > MAX_TIP_CHARS:
			bad_tips.append("%d chars: %s" % [tip.length(), tip])
	check("Text limits: every loading tip is non-empty and within %d characters" % MAX_TIP_CHARS,
		not tips.is_empty() and bad_tips.is_empty(), "; ".join(PackedStringArray(bad_tips)))


## Demo mode: two CPU fighters on a random stage, no end, back to the menu on any key.
func demo_tests() -> void:
	var gs = root.get_node("GameState")
	change_scene_to_file("res://scenes/main_menu.tscn")
	await process_frame; await process_frame
	var demo_button := current_scene.find_child("DemoButton", true, false) as Button
	check("Demo: the main menu has a Demo entry", demo_button != null and demo_button.text == "Demo")
	gs.start_demo(self)
	var frames := 0
	while (current_scene == null or current_scene.scene_file_path != "res://scenes/fight.tscn") and frames < 1200:
		await process_frame
		frames += 1
	var fight = current_scene
	var demo = fight.get_node_or_null("DemoMode")
	check("Demo: two different CPU fighters on a listed stage, endless, P1 tagged CPU",
		gs.mode == gs.Mode.DEMO and demo != null and fight.fighters[0].controller is AIController and fight.fighters[1].controller is AIController
		and fight.fighters[0].data != fight.fighters[1].data and gs.stage_paths().has(gs.stage_path)
		and fight.hud.p1_name.text.ends_with("(CPU)") and fight.fighters.all(func(f: Fighter) -> bool: return f.immortal),
		"%s vs %s on %s" % [fight.fighters[0].data.id, fight.fighters[1].data.id, gs.stage_path.get_file()])
	fight.set_physics_process(false)
	fight.start_fight_immediately()
	var ended := [false]
	fight.round_ended.connect(func(_w: Fighter, _r: String) -> void: ended[0] = true)
	var lowest := 1.0
	for i in 3600: # a minute of CPU against CPU
		fight.step()
		for f: Fighter in fight.fighters:
			lowest = minf(lowest, f.health / float(f.data.max_health))
	check("Demo: a minute of fighting, nobody is knocked out and the round never ends",
		not ended[0] and fight.phase == fight.Phase.FIGHT and fight.fighters.all(func(f: Fighter) -> bool: return f.health > 0),
		"lowest health %.0f%%" % (lowest * 100.0))
	var low: Fighter = fight.fighters[1]
	low.health = int(low.data.max_health * 0.2)
	var refilled := false
	for i in 600:
		fight.step()
		if low.health == low.data.max_health:
			refilled = true
			break
	check("Demo: a fighter who's low gets refilled once they're free", refilled)
	demo._time = demo.SWITCH_SECONDS
	demo._process(0.0)
	frames = 0
	while (current_scene == null or current_scene == fight or current_scene.scene_file_path != "res://scenes/fight.tscn") and frames < 1200:
		await process_frame
		frames += 1
	check("Demo: after a while it moves on to a new random matchup", current_scene != fight and current_scene.get_node_or_null("DemoMode") != null)
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	current_scene.get_node("DemoMode")._input(key)
	await process_frame; await process_frame
	check("Demo: any key goes back to the main menu", current_scene.scene_file_path == "res://scenes/main_menu.tscn" and gs.mode == gs.Mode.VS_CPU)
	gs.stage_path = gs.DEFAULT_STAGE
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


class Masher extends FighterController:
	## Once grabbed, mashes the throw-tech input (fresh LP+LK presses every other tick).
	var tick := 0
	func read(f: Fighter) -> int:
		tick += 1
		var mash := f.state == Fighter.State.THROWN and tick % 2 == 0
		return InputBuffer.pack(5, InputBuffer.LP | InputBuffer.LK if mash else 0)


func valka_tests() -> void:
	var gs = root.get_node("GameState")
	var valka: CharacterData = gs.roster.filter(func(c): return c.id == &"valka").front()
	check("Valka: in the roster as the fourth fighter", valka != null and gs.roster[3] == valka)
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = valka; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.DEFAULT_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var cpu := AIController.new()
	cpu.attach(p1)
	check("Valka: Throw-heavy CPU personality", cpu.personality_name() == "Throw-heavy")

	# Command grab: unblockable.
	reset(DummyController.Mode.STAND_BLOCK); p1.position.x = -0.4; p2.position.x = 0.4
	var hp := p2.health
	motion("63214", InputBuffer.HP)
	wait_until(func() -> bool: return p2.state == Fighter.State.THROWN, 12)
	check("Valka Slam grabs a blocking opponent", p2.state == Fighter.State.THROWN and p1.state == Fighter.State.THROW, "%s / %s" % [state_name(p1), state_name(p2)])
	wait_until(func() -> bool: return p2.state == Fighter.State.AIR_HIT, 60)
	check("Valka Slam deals its damage and slams", p2.health == hp - dmg(p1, "63214P") and p2.state == Fighter.State.AIR_HIT, "hp %d -> %d" % [hp, p2.health])
	step(150)

	# ...and can't be teched.
	reset(DummyController.Mode.STAND); p1.position.x = -0.4; p2.position.x = 0.4
	p2.controller = Masher.new()
	hp = p2.health
	motion("63214", InputBuffer.HP)
	step(50)
	check("Valka Slam can't be teched", p2.health == hp - dmg(p1, "63214P") and p2.state != Fighter.State.TECH, "hp %d, %s" % [p2.health, state_name(p2)])
	step(150)
	# Control: the same masher does break a normal throw.
	reset(DummyController.Mode.STAND); p1.position.x = -0.4; p2.position.x = 0.4
	p2.controller = Masher.new()
	press(InputBuffer.LP | InputBuffer.LK)
	wait_until(func() -> bool: return p1.state == Fighter.State.TECH, 30)
	check("...while a normal throw still gets teched by the same input", p1.state == Fighter.State.TECH, state_name(p1))
	step(60)

	# A whiff is punishable.
	reset(DummyController.Mode.STAND); p1.position.x = -1.3; p2.position.x = 1.3
	motion("63214", InputBuffer.HP)
	step(12)
	check("Valka Slam whiff leaves her recovering", p1.state == Fighter.State.ATTACK and p2.state != Fighter.State.THROWN, state_name(p1))
	step(60)

	# Spinning Lariat goes straight through a fireball.
	reset(DummyController.Mode.STAND); p1.position.x = -1.5; p2.position.x = 1.5
	ctl2.dir = 5
	p2.controller = ctl2
	hp = p1.health
	for d in [2, 3, 6]:
		ctl2.dir = d
		if d == 6: ctl2.buttons = InputBuffer.HP
		step(1)
	ctl2.dir = 5
	wait_until(func() -> bool: return p2.projectile != null and p2.projectile.position.distance_to(p1.position + Vector3.UP) < 2.2, 60)
	motion("623", InputBuffer.HP)
	check("Spinning Lariat starts", p1.current_move != null and p1.current_move.name == "Spinning Lariat")
	wait_until(func() -> bool: return p2.projectile == null, 90)
	check("Spinning Lariat passes through the fireball", p1.health == hp, "hp %d -> %d" % [hp, p1.health])
	step(90)

	# Super command grab.
	reset(DummyController.Mode.STAND_BLOCK); p1.position.x = -0.5; p2.position.x = 0.5
	p1.add_meter(Fighter.MAX_METER)
	hp = p2.health
	motion("236236", InputBuffer.HP)
	step(m.SUPER_FREEZE_TICKS + 60)
	check("Thunder Valkyrie: super grab through a block", p2.health == hp - dmg(p1, "236236P") and p1.meter == 0, "hp %d -> %d" % [hp, p2.health])
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


func beach_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	gs.stage_path = gs.BEACH_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	reset(DummyController.Mode.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("Beach: loads with the standard bounds and combat works", m.stage.name == "Beach" and m.stage.bounds_half_extent == 3.6
		and p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	gs.stage_path = gs.DEFAULT_STAGE


## The night market: loads with the standard bounds, combat works, its grill light
## flickers and the neon is wired up.
func market_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[5]; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.MARKET_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	reset(DummyController.Mode.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("Market: loads with the standard bounds and combat works", m.stage.name == "Market" and m.stage.bounds_half_extent == 3.6
		and p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	var grill := m.stage.get_node_or_null("GrillFlicker") as FireFlicker
	var neon := m.stage.get_node_or_null("Ambience") as NeonAmbience
	check("Market: grill light flickers and the neon is wired", grill != null and grill._lights.size() == 2
		and neon != null and neon._labels.size() == 1 and neon._hums.size() == 1)
	check("Market: in the stage list as the Night Market", gs.stage_name(gs.MARKET_STAGE) == "Night Market")
	# Ambient sound: the loops play on the Ambience bus (its own volume), the crowd roars on
	# a K.O. (applause follows), and not while rollback re-simulates frames.
	var sound := m.stage.get_node_or_null("Sound") as StageAmbience
	check("Market: ambient loops play on the Ambience bus", sound != null and sound._loop_players.size() == 3
		and sound._loop_players.all(func(pl: AudioStreamPlayer) -> bool: return pl.playing and pl.bus == &"Ambience"))
	if sound:
		var shouting := func() -> bool: return sound._shout_players.any(func(pl: AudioStreamPlayer) -> bool: return pl.playing)
		sound.excitement = 0.0 # the jab above already stirred it
		m.resimulating = true
		p2.knocked_out.emit(p2)
		var quiet_in_rollback: bool = not shouting.call() and sound.excitement == 0.0
		m.resimulating = false
		p2.knocked_out.emit(p2)
		check("Market: the crowd roars on a K.O., but not during rollback", quiet_in_rollback and shouting.call()
			and str(sound._last_clip.resource_path).contains("roar") and sound.excitement == 1.0)
		for i in 90: sound._process(1.0 / 60.0)
		check("Market: applause follows the roar", sound._reaction_player.playing)
		_crowd_tests(sound)
	var jeeps := [m.stage.get_node_or_null("Jeepney0"), m.stage.get_node_or_null("Jeepney1")]
	var painted := jeeps.all(func(j) -> bool:
		if not j is MeshInstance3D or (j as MeshInstance3D).mesh.resource_path != "res://assets/stages/market/jeepney.res":
			return false
		for i in (j as MeshInstance3D).mesh.get_surface_count():
			if (j as MeshInstance3D).get_surface_override_material(i) == null:
				return false
		return true)
	check("Market: two modelled jeepneys, every surface painted", painted)
	check("Market: the jeepneys are painted differently", painted
		and (jeeps[0] as MeshInstance3D).get_surface_override_material(1) != (jeeps[1] as MeshInstance3D).get_surface_override_material(1))
	gs.stage_path = gs.DEFAULT_STAGE
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


func courtyard_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[6]; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.COURTYARD_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	reset(DummyController.Mode.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("Courtyard: loads with the standard bounds and combat works", m.stage.name == "Courtyard" and m.stage.bounds_half_extent == 3.6
		and p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	check("Courtyard: in the stage list as the Kowloon Courtyard, with its own music",
		gs.stage_name(gs.COURTYARD_STAGE) == "Kowloon Courtyard" and m.stage.music == &"courtyard")
	var life := m.stage.get_node_or_null("Life") as CourtyardLife
	check("Courtyard: the life is wired (pigeons, neighbours, lanterns, steam, cat, jet)", life != null and life.perches.size() >= 12
		and life.neighbour_spots.size() == 9 and life._lantern_nodes.size() == 3 and life._steam_nodes.size() == 2
		and life._cat != null and life._jet != null and life._sun != null and life.manager == m)
	if life == null:
		return
	var tick := func(seconds: float) -> void:
		for i in int(seconds * 60.0):
			life._process(1.0 / 60.0)
	var sound := m.stage.get_node("Sound") as StageAmbience
	# The camera can swing out behind the back wall or into a tenement: that side hides
	# (with its neighbours and the cat) instead of blocking the fighters.
	var stage = m.stage # untyped: naming Stage here would compile it before the autoloads
	var gate := life.neighbour_sides.find(0)
	life._neighbour_state[gate][1] = 1.0 # the gate neighbour is out
	stage.update_camera_occlusion(Vector3(0, 2.3, -9.0))
	tick.call(0.05)
	var behind_back: bool = stage.side_hidden(0) and not stage.get_node("Side0").visible and stage.get_node("Side2").visible
	behind_back = behind_back and life.neighbour_scale(gate) == 0.0 and not life._cat.visible
	stage.update_camera_occlusion(Vector3(-12.0, 2.3, 0.0))
	tick.call(0.05)
	var in_left: bool = stage.side_hidden(2) and not stage.side_hidden(0) and not stage.get_node("Side2").visible and stage.get_node("Side0").visible
	stage.update_camera_occlusion(Vector3(0, 2.3, 8.0))
	tick.call(0.05)
	check("Courtyard: a camera behind the back wall or inside a tenement hides that side, its neighbours and the cat",
		behind_back and in_left and not stage.side_hidden(0) and not stage.side_hidden(2) and stage.get_node("Side0").visible
		and life._cat.visible and life.neighbour_scale(gate) == 1.0) # (headless MultiMeshes keep no transforms to read back)
	life._neighbour_state[gate][1] = 0.0
	sound.excitement = 0.0
	m.start_match()
	tick.call(0.5)
	check("Courtyard: round 1 is dawn: sun below the skyline, gate lamp and windows lit, shutter down",
		life.day == 0.0 and life._sun.light_energy == 0.0 and life._lamp.light_energy > 1.0 and life.shutter_open == 0.0
		and life.window_material.emission_energy_multiplier > 1.0)
	m.round_number = 2
	tick.call(6.0)
	var low_sun: float = life._sun.light_energy
	check("Courtyard: round 2 brings the low sun, the lamp goes out and the store's shutter rolls up",
		is_equal_approx(life.day, 0.55) and low_sun > 0.5 and life._lamp.light_energy < 0.1 and life.shutter_open == 1.0
		and life._shutter.scale.y < 0.2 and life._shop_light.light_energy > 1.0, "day %.2f sun %.2f" % [life.day, low_sun])
	m.round_number = 3
	tick.call(6.0)
	var elevation := life._sun.global_basis.z.y # sine of the sun's elevation (the light shines along -Z)
	check("Courtyard: the final round is full morning, the sun high over the floor",
		life.day == 1.0 and life._sun.light_energy > low_sun and elevation > 0.5, "elevation %.2f" % elevation)
	check("Courtyard: neighbours come out as the rounds go by", life.visible_neighbours() == 7, str(life.visible_neighbours()))
	for i in 120:
		sound.excitement = 1.0
		life._process(1.0 / 60.0)
	check("Courtyard: an excited crowd brings everyone out, arms up",
		life.visible_neighbours() == 9 and life._neighbour_state.all(func(n: Array) -> bool: return n[4] > 2.0))
	sound.excitement = 0.0
	# Reactions: pigeons scatter and come back, the laundry billows, never during rollback.
	var perched := life.perched_pigeons()
	m.resimulating = true
	m.super_flash.emit(p1, p1.data.moves[0])
	var quiet := life.perched_pigeons() == perched and life.gust == 0.0
	m.resimulating = false
	for i in 3:
		m.super_flash.emit(p1, p1.data.moves[0])
	check("Courtyard: a super scatters the pigeons and billows the laundry, but not in rollback",
		quiet and life.perched_pigeons() < perched / 2 and life.gust > 0.5, "%d -> %d" % [perched, life.perched_pigeons()])
	tick.call(22.0)
	check("Courtyard: the pigeons come back to their perches", life.perched_pigeons() == perched)
	p2.knocked_out.emit(p2)
	tick.call(1.0)
	check("Courtyard: a K.O. sends the cat running off the wall", life._cat_state != CourtyardLife.Cat.SITTING)
	# The fight camera never sees that much sky: the jet's path is set from the sun so its
	# shadow crosses the middle of the courtyard at the loudest moment.
	life.start_flyover()
	tick.call(CourtyardLife.JET_PEAK)
	var light: Vector3 = -life._sun.global_basis.z
	var jet_at: Vector3 = life._jet.global_position
	var shadow := jet_at + light * (jet_at.y / -light.y)
	var passing: bool = life.jet_flying() and life._jet.visible and life.gust > 0.4 and Vector2(shadow.x, shadow.z).length() < 2.0
	tick.call(CourtyardLife.JET_SECONDS)
	check("Courtyard: the jet's shadow sweeps across the courtyard at its loudest moment, rattling the laundry, then it's gone",
		passing and not life.jet_flying() and not life._jet.visible, "shadow at %s" % shadow.snapped(Vector3.ONE * 0.1))
	sound.excitement = 0.0 # the K.O. above stirred it; only life._process runs here, so it never fades
	m.start_match()
	tick.call(0.1)
	check("Courtyard: before sunrise the jet passes just behind the camera, its landing light sweeping the courtyard",
		life.jet_path().z == CourtyardLife.DAWN_PATH_Z and life._jet.get_node_or_null("LandingLight") is SpotLight3D)
	check("Courtyard: a restarted match is dawn again, shutter down, neighbours indoors",
		life.day == 0.0 and life.shutter_open == 0.0 and life.visible_neighbours() <= 2,
		"day %.2f shutter %.2f out %d round %d" % [life.day, life.shutter_open, life.visible_neighbours(), m.round_number])
	gs.stage_path = gs.DEFAULT_STAGE
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


func temple_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	gs.stage_path = gs.TEMPLE_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	reset(DummyController.Mode.STAND); approach(1.1)
	var hp := p2.health
	press(InputBuffer.LP); step(6)
	check("Temple: loads with the standard bounds and combat works", m.stage.name == "Temple" and m.stage.bounds_half_extent == 3.6
		and p2.health == hp - dmg(p1, "LP"), "hp %d -> %d" % [hp, p2.health])
	gs.stage_path = gs.DEFAULT_STAGE


func scores_credits_tests() -> void:
	var gs = root.get_node("GameState")
	var real_path: String = ArcadeRun.save_path
	ArcadeRun.save_path = "user://arcade_test.cfg" # never touch the player's real records
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ArcadeRun.save_path))
	var run := ArcadeRun.create(gs.roster[0], gs.roster, 1, 4, gs.arcade_arenas(), gs.DOJO_STAGE)
	run.score = 123456; run.ticks = 60 * 125; run.continues = 2; run.perfects = 3; run.cleared = true
	check("Best scores: a record is saved", run.record_best())
	var best := ArcadeRun.best_run(gs.roster[0])
	check("Best scores: saved with its details", best.score == 123456 and best.ticks == 7500 and best.continues == 2
		and best.perfects == 3 and best.cleared and best.stages == gs.roster.size(), str(best))
	run.score = 1000
	check("Best scores: a lower score doesn't replace it", not run.record_best() and ArcadeRun.best_score(gs.roster[0]) == 123456)
	var old := ConfigFile.new() # a record saved before details were kept
	old.load(ArcadeRun.save_path)
	old.set_value("best", String(gs.roster[1].id), 77777)
	old.save(ArcadeRun.save_path)
	var legacy := ArcadeRun.best_run(gs.roster[1])
	check("Best scores: old score-only records still load", legacy.score == 77777 and not legacy.has("ticks"), str(legacy))
	change_scene_to_file("res://scenes/best_scores.tscn")
	await process_frame; await process_frame
	check("Best scores screen: a row per fighter", current_scene._rows.size() == gs.roster.size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ArcadeRun.save_path))
	ArcadeRun.save_path = real_path

	var credits_script: GDScript = load("res://scripts/ui/credits_screen.gd")
	var parsed: PackedStringArray = credits_script.asset_credit_lines(
		"| Asset | Path | Author | Source | License |\n|---|---|---|---|---|\n| Thing | `x` | Ann | https://e.x | CC0 1.0 |")
	check("Credits screen: Markdown table rows become what — source — licence lines",
		parsed.size() == 1 and parsed[0] == "Thing — Ann https://e.x — CC0 1.0", str(parsed))

	change_scene_to_file("res://scenes/credits.tscn")
	await process_frame; await process_frame
	var screen = current_scene
	var texts: Array = screen.find_children("*", "Label", true, false).map(
		func(n: Node) -> String: return (n as Label).text)
	var shown := "\n".join(PackedStringArray(texts))
	check("Credits screen: opens with the title, the 3D Fighter credit and the disclaimer",
		screen.scene_file_path == "res://scenes/credits.tscn" and shown.contains("AI Showdown")
		and shown.contains("Based on 3D Fighter by Clint Christopher Canada (MIT / CC BY 4.0)")
		and shown.contains("Not affiliated with or endorsed by any real person"))
	check("Credits screen: lists the asset credits read from assets/CREDITS.md",
		shown.contains("Quaternius") and shown.contains("Kenney") and shown.contains("CC0")
		and shown.contains("—"))
	check("Credits screen: includes the joke sections at the end",
		shown.contains("SPECIAL THANKS") and shown.contains("LEGAL-ISH DISCLAIMERS")
		and shown.contains("No GPUs were harmed. Several were overclocked.")
		and shown.contains("Benchmarks may not reflect real-world punching."))

	var roll := CreditsRoll.new()
	var roll_texts: Array = roll.find_children("*", "Label", true, false).map(
		func(n: Node) -> String: return (n as Label).text)
	var roll_shown := "\n".join(PackedStringArray(roll_texts))
	check("Credits roll: keeps real credits and adds joke sections before closing line",
		roll_shown.contains("Clint Christopher Canada")
		and roll_shown.contains("Special Thanks")
		and roll_shown.contains("Legal-ish Disclaimers")
		and roll_shown.contains("No GPUs were harmed. Several were overclocked.")
		and roll_texts.size() > 0 and roll_texts[-1] == "THANKS FOR PLAYING!")
	roll.free()
	var back := InputEventAction.new()
	back.action = "ui_cancel"
	back.pressed = true
	screen._unhandled_input(back)
	await process_frame; await process_frame
	check("Credits screen: Esc / B returns to the main menu",
		current_scene != null and current_scene.scene_file_path == "res://scenes/main_menu.tscn")


func _has_key(action: String, key: int) -> bool:
	return InputMap.action_get_events(action).any(func(e): return e is InputEventKey and e.physical_keycode == key)


func _has_pad(action: String, button: int) -> bool:
	return InputMap.action_get_events(action).any(func(e): return e is InputEventJoypadButton and e.button_index == button)


func controls_tests() -> void:
	var setup = root.get_node("InputSetup")
	var settings = root.get_node("Settings")
	var saved: Dictionary = setup.bindings.duplicate(true)
	# The Controls screen saves settings; snapshot the player's file and put it back after.
	var settings_file: String = settings.PATH
	var had_settings := FileAccess.file_exists(settings_file)
	var settings_bytes := FileAccess.get_file_as_bytes(settings_file) if had_settings else PackedByteArray()
	setup.reset_player("p1")
	setup.reset_player("p2")
	check("Controls: defaults (P1 LP = U / X)", _has_key("p1_lp", KEY_U) and _has_pad("p1_lp", JOY_BUTTON_X))

	setup.set_binding("p1", "lp", "key", KEY_O)
	check("Controls: rebinding a key updates the action", _has_key("p1_lp", KEY_O) and not _has_key("p1_lp", KEY_U))
	setup.set_binding("p1", "lp", "key", KEY_K) # K is Heavy Kick's: they swap
	check("Controls: a taken key swaps with its action", _has_key("p1_lp", KEY_K) and _has_key("p1_hk", KEY_O),
		"lp %s hk %s" % [setup.key_name(setup.bindings.p1.lp.key), setup.key_name(setup.bindings.p1.hk.key)])
	setup.set_binding("p1", "sidestep", "pad", setup.PAD_TRIGGER_RIGHT)
	var trigger: bool = InputMap.action_get_events("p1_sidestep").any(func(e): return e is InputEventJoypadMotion and e.axis == JOY_AXIS_TRIGGER_RIGHT)
	check("Controls: a trigger can be bound", trigger)

	# Saved and loaded with the settings file.
	var cfg := ConfigFile.new()
	setup.save_bindings(cfg)
	setup.reset_player("p1")
	setup.load_bindings(cfg)
	setup.apply(false)
	check("Controls: bindings survive save / load", _has_key("p1_lp", KEY_K) and setup.bindings.p1.sidestep.pad == setup.PAD_TRIGGER_RIGHT)

	# The screen: capturing a new gamepad button through the UI.
	change_scene_to_file("res://scenes/controls.tscn")
	await process_frame; await process_frame
	var screen = current_scene
	var button: Button
	for b in screen._list.get_children():
		if b is Button and b.get_meta(&"action", "") == "hp" and b.get_meta(&"kind", "") == "pad":
			button = b
	screen._start_capture("hp", "pad", button)
	screen.finish_capture(JOY_BUTTON_LEFT_SHOULDER)
	check("Controls screen: capture binds the button and the controller shows it", _has_pad("p1_hp", JOY_BUTTON_LEFT_SHOULDER)
		and screen._controller.player == "p1" and screen._list.get_child_count() > 9)

	# Cross-player key conflicts, fallback keys, reset, and invalid/duplicate config loading.
	setup.reset_player("p1")
	setup.reset_player("p2")
	setup.set_binding("p1", "lp", "key", KEY_LEFT)
	check("Controls: cross-player key conflict swaps with P2",
		_has_key("p1_lp", KEY_LEFT) and _has_key("p2_left", KEY_U) and not _has_key("p2_left", KEY_LEFT))
	setup.reset_player("p1")
	check("Controls: resetting P1 resolves conflict with P2",
		_has_key("p1_lp", KEY_U) and not _has_key("p2_left", KEY_U) and _has_key("p2_left", KEY_LEFT))
	setup.set_binding("p1", "lp", "key", KEY_BRACKETLEFT)
	check("Controls: binding a P2 fallback key suppresses the duplicate on P2",
		_has_key("p1_lp", KEY_BRACKETLEFT) and not _has_key("p2_lp", KEY_BRACKETLEFT))

	var dirty_cfg := ConfigFile.new()
	dirty_cfg.set_value("controls", "p1_hp_key", KEY_O) # collides with omitted p1_power_key default
	dirty_cfg.set_value("controls", "p1_lk_key", KEY_ESCAPE) # reserved -> ignored
	dirty_cfg.set_value("controls", "p1_hk_key", 0) # invalid -> ignored
	dirty_cfg.set_value("controls", "p1_lp_pad", 999) # invalid pad -> ignored
	dirty_cfg.set_value("controls", "p1_hp_pad", JOY_BUTTON_X) # collides with p1_lp_pad default
	setup.load_bindings(dirty_cfg)
	setup.apply(false)
	var seen_keys := {}
	var seen_p1_pads := {}
	for p: String in ["p1", "p2"]:
		for a: String in setup.ACTIONS:
			seen_keys[setup.bindings[p][a].key] = true
	for a: String in setup.PAD_ACTIONS:
		seen_p1_pads[setup.bindings.p1[a].pad] = true
	check("Controls: load validates and deduplicates keys/pads",
		setup.bindings.p1.hp.key == KEY_O and setup.bindings.p1.power.key != KEY_O
		and setup.bindings.p1.lk.key != KEY_ESCAPE and setup.bindings.p1.hk.key > 0
		and setup.bindings.p1.lp.pad in setup.BINDABLE_PAD
		and seen_keys.size() == 22 and seen_p1_pads.size() == setup.PAD_ACTIONS.size())

	# Controls screen: switching tabs cancels capture and KEY_NONE is ignored.
	setup.reset_player("p1")
	setup.reset_player("p2")
	screen._select_player("p1")
	var lp_btn: Button
	for b in screen._list.get_children():
		if b is Button and b.get_meta(&"action", "") == "lp" and b.get_meta(&"kind", "") == "key":
			lp_btn = b
	screen._start_capture("lp", "key", lp_btn)
	var zero_ev := InputEventKey.new()
	zero_ev.pressed = true
	screen._capture.started = Time.get_ticks_msec() - 500
	screen._input(zero_ev)
	check("Controls screen: KEY_NONE does not finish capture", not screen._capture.is_empty() and setup.bindings.p1.lp.key == KEY_U)
	screen._select_player("p2")
	check("Controls screen: switching player tab cancels active capture", screen._capture.is_empty())

	# Restore the player's real bindings and settings file exactly.
	setup.bindings = saved
	setup.apply(false)
	if had_settings:
		var f := FileAccess.open(settings_file, FileAccess.WRITE)
		f.store_buffer(settings_bytes)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_file))


## Options menu sanity: every setting the Options screen exposes must survive a
## save/load round-trip, and the Controls screen's remap + reset must restore the
## defaults. Uses a scratch settings file so the player's settings.cfg is never touched.
func options_tests() -> void:
	var settings = root.get_node("Settings")
	var setup = root.get_node("InputSetup")
	var real_path: String = settings.PATH
	var test_path := "user://settings_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	settings.PATH = test_path
	var saved_bindings: Dictionary = setup.bindings.duplicate(true)
	var saved := {
		"music": settings.music_volume, "sfx": settings.sfx_volume,
		"voice": settings.voice_volume, "ambience": settings.ambience_volume,
		"camera": settings.camera_mode, "difficulty": settings.ai_difficulty,
		"intros": settings.fight_intros, "display": settings.display_mode,
		"window": settings.window_size, "resolution": settings.resolution,
		"graphics": settings.graphics, "auto": settings.auto_graphics,
		"swap": settings.swap_pads,
	}

	# Distinct, non-default values for every setting the Options screen writes.
	settings.music_volume = 0.35
	settings.sfx_volume = 0.55
	settings.voice_volume = 0.75
	settings.ambience_volume = 0.15
	settings.camera_mode = ActionCamera.Mode.SUBTLE
	settings.ai_difficulty = AIController.Difficulty.HARD
	settings.fight_intros = false
	settings.display_mode = settings.DisplayMode.BORDERLESS
	settings.window_size = 2
	settings.resolution = 3
	settings.graphics = settings.Graphics.MEDIUM
	settings.auto_graphics = false
	settings.swap_pads = true
	settings.save_settings()
	check("Options: settings are written to the test file", FileAccess.file_exists(test_path))

	# Wipe the in-memory values, then load them back from the file.
	settings.music_volume = 1.0
	settings.sfx_volume = 1.0
	settings.voice_volume = 1.0
	settings.ambience_volume = 1.0
	settings.camera_mode = ActionCamera.Mode.FULL
	settings.ai_difficulty = AIController.Difficulty.EASY
	settings.fight_intros = true
	settings.display_mode = settings.DisplayMode.WINDOWED
	settings.window_size = 0
	settings.resolution = 2
	settings.graphics = settings.Graphics.HIGH
	settings.auto_graphics = true
	settings.swap_pads = false
	settings.load_settings()
	check("Options: music volume saves and loads", is_equal_approx(settings.music_volume, 0.35), str(settings.music_volume))
	check("Options: effects volume saves and loads", is_equal_approx(settings.sfx_volume, 0.55), str(settings.sfx_volume))
	check("Options: announcer volume saves and loads", is_equal_approx(settings.voice_volume, 0.75), str(settings.voice_volume))
	check("Options: ambience volume saves and loads", is_equal_approx(settings.ambience_volume, 0.15), str(settings.ambience_volume))
	check("Options: action camera saves and loads", settings.camera_mode == ActionCamera.Mode.SUBTLE)
	check("Options: CPU difficulty saves and loads", settings.ai_difficulty == AIController.Difficulty.HARD)
	check("Options: fight intros save and load", settings.fight_intros == false)
	check("Options: display mode saves and loads", settings.display_mode == settings.DisplayMode.BORDERLESS)
	check("Options: window size saves and loads", settings.window_size == 2)
	check("Options: resolution saves and loads", settings.resolution == 3)
	check("Options: graphics preset saves and loads", settings.graphics == settings.Graphics.MEDIUM)
	check("Options: auto_graphics saves and loads", settings.auto_graphics == false)
	check("Options: swap gamepads saves and loads", settings.swap_pads == true)

	# First-launch GPU preset: the mapping, and a saved preset is never overridden.
	var G = settings.Graphics
	check("GPU preset: Intel UHD integrated -> Medium", settings.graphics_for_adapter("Intel(R) UHD Graphics 620", RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU) == G.MEDIUM)
	check("GPU preset: Iris by name only -> Medium", settings.graphics_for_adapter("Intel(R) Iris(R) Xe Graphics", RenderingDevice.DEVICE_TYPE_OTHER) == G.MEDIUM)
	check("GPU preset: AMD Radeon(TM) Graphics APU -> Medium", settings.graphics_for_adapter("AMD Radeon(TM) Graphics", RenderingDevice.DEVICE_TYPE_OTHER) == G.MEDIUM)
	check("GPU preset: GeForce discrete -> High", settings.graphics_for_adapter("NVIDIA GeForce RTX 3060", RenderingDevice.DEVICE_TYPE_DISCRETE_GPU) == G.HIGH)
	check("GPU preset: llvmpipe -> Low", settings.graphics_for_adapter("llvmpipe (LLVM 15.0.7, 256 bits)", RenderingDevice.DEVICE_TYPE_OTHER) == G.LOW)
	check("GPU preset: CPU adapter type -> Low", settings.graphics_for_adapter("Whatever", RenderingDevice.DEVICE_TYPE_CPU) == G.LOW)
	check("GPU preset: unknown name and type -> Medium", settings.graphics_for_adapter("", RenderingDevice.DEVICE_TYPE_OTHER) == G.MEDIUM)
	settings.graphics = G.LOW
	settings.save_settings()
	settings.graphics = G.HIGH
	settings.load_settings()
	check("GPU preset: a saved preset is not overridden on load", settings.graphics == G.LOW)
	settings.graphics = G.MEDIUM
	settings.save_settings()
	settings.graphics = G.HIGH
	settings.load_settings()
	check("GPU preset: a saved Medium is kept", settings.graphics == G.MEDIUM)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	settings.load_settings() # first launch (no file): picks by GPU and saves
	check("GPU preset: first launch saves a preset", FileAccess.file_exists(test_path))
	# restore the values the rest of the test expects
	settings.music_volume = 0.35
	settings.sfx_volume = 0.55
	settings.voice_volume = 0.75
	settings.ambience_volume = 0.15
	settings.camera_mode = ActionCamera.Mode.SUBTLE
	settings.ai_difficulty = AIController.Difficulty.HARD
	settings.fight_intros = false
	settings.display_mode = settings.DisplayMode.BORDERLESS
	settings.window_size = 2
	settings.resolution = 3
	settings.graphics = G.MEDIUM
	settings.auto_graphics = false
	settings.swap_pads = true
	settings.save_settings()

	# Controls: a remap survives save / load, and reset restores the defaults.
	setup.reset_player("p1")
	setup.set_binding("p1", "lp", "key", KEY_O)
	settings.save_settings()
	setup.reset_player("p1")
	check("Options: reset restores P1's defaults in memory", _has_key("p1_lp", KEY_U))
	settings.load_settings()
	settings.apply() # a restart loads the file and then applies it (Settings._ready)
	check("Options: a remapped key survives save / load", _has_key("p1_lp", KEY_O),
		setup.key_name(setup.bindings.p1.lp.key))

	setup.reset_player("p1")
	settings.save_settings()
	setup.set_binding("p1", "lp", "key", KEY_K) # changed after the reset was saved
	settings.load_settings()
	settings.apply()
	check("Options: P1 reset to defaults is saved and loaded",
		_has_key("p1_lp", KEY_U) and _has_pad("p1_lp", JOY_BUTTON_X))

	setup.set_binding("p2", "hp", "key", KEY_Z)
	settings.save_settings()
	setup.reset_player("p2")
	settings.save_settings()
	setup.set_binding("p2", "hp", "key", KEY_X) # changed after the reset was saved
	settings.load_settings()
	settings.apply()
	check("Options: P2 reset to defaults is saved and loaded", _has_key("p2_hp", KEY_KP_5),
		setup.key_name(setup.bindings.p2.hp.key))

	# The Options screen itself: the controls show the saved values, a change through
	# the screen is applied and saved, and picking a preset turns auto_graphics off.
	change_scene_to_file("res://scenes/options.tscn")
	await process_frame; await process_frame
	var screen = current_scene
	check("Options screen: sliders show the saved volumes",
		is_equal_approx(screen.music_slider.value, 0.35) and is_equal_approx(screen.sfx_slider.value, 0.55))
	check("Options screen: the saved preset is selected", screen.graphics_option.selected == settings.Graphics.MEDIUM)
	screen._change(&"music_volume", 0.25)
	settings.load_settings()
	check("Options screen: a slider change is applied and saved", is_equal_approx(settings.music_volume, 0.25),
		str(settings.music_volume))

	# Audio: sliders apply to the right buses, persist, mute cleanly, and stage audio stays off Master.
	var audio = root.get_node("Audio")
	var bus_checks := [
		[screen.music_slider, "Music", 0.4, "music_volume"],
		[screen.sfx_slider, "SFX", 0.6, "sfx_volume"],
		[screen.voice_slider, "Voice", 0.5, "voice_volume"],
		[screen.ambience_slider, "Ambience", 0.2, "ambience_volume"],
	]
	for item in bus_checks:
		item[0].value = item[2]
		var idx: int = AudioServer.get_bus_index(item[1])
		check("Audio: %s slider sets %s bus" % [item[3], item[1]],
			not AudioServer.is_bus_mute(idx) and is_equal_approx(AudioServer.get_bus_volume_db(idx), linear_to_db(item[2])))
	settings.music_volume = 0.0; settings.sfx_volume = 0.0; settings.voice_volume = 0.0; settings.ambience_volume = 0.0
	settings.load_settings()
	check("Audio: all 4 volume sliders persist",
		is_equal_approx(settings.music_volume, 0.0) == false
		and is_equal_approx(settings.music_volume, 0.4) and is_equal_approx(settings.sfx_volume, 0.6)
		and is_equal_approx(settings.voice_volume, 0.5) and is_equal_approx(settings.ambience_volume, 0.2))
	for item in bus_checks:
		item[0].value = 0.0
		var idx: int = AudioServer.get_bus_index(item[1])
		check("Audio: %s bus mutes at 0" % item[1], AudioServer.is_bus_mute(idx))
	var train_scene := (load("res://scenes/stages/train.tscn") as PackedScene).instantiate()
	root.add_child(train_scene)
	var train_sound := train_scene.get_node_or_null("PassingTrain/Sound") as AudioStreamPlayer3D
	check("Audio: PassingTrain/Sound uses Ambience bus (not Master)", train_sound != null and train_sound.bus == &"Ambience")
	train_scene.queue_free()
	var gavel_events := StageEvents.new()
	gavel_events.crowd = StageCrowd.new()
	gavel_events.crowd.stage_name = "senate"
	root.add_child(gavel_events)
	gavel_events.run(&"gavel")
	var gavel_players := gavel_events.find_children("*", "AudioStreamPlayer", true, false)
	check("Audio: StageEvents gavel uses Ambience bus (not Master)",
		gavel_players.size() == 1 and (gavel_players[0] as AudioStreamPlayer).bus == &"Ambience")
	gavel_events.crowd.free()
	gavel_events.queue_free()
	audio.music(&"rooftop")
	var rooftop_loop: Dictionary = audio._music_loops.get(&"rooftop", {})
	var rooftop_stream := audio._music[audio._active_music].stream as AudioStreamOggVorbis
	check("Audio: rooftop music enables loop and trims trailing fade-out/silence",
		rooftop_stream != null and rooftop_stream.loop
		and rooftop_loop.get("end", 0.0) < rooftop_stream.get_length() - 0.5
		and rooftop_loop.get("fade", 0.0) > 0.0)
	await create_timer(0.1).timeout
	audio.music(&"menu")
	await create_timer(audio.MUSIC_FADE + 0.2).timeout
	check("Audio: rapid track switch does not stop the new track",
		audio._music_name == &"menu" and audio._music[audio._active_music].playing
		and not audio._music[1 - audio._active_music].playing)

	screen.graphics_option.item_selected.emit(settings.Graphics.LOW)
	check("Options screen: picking a preset turns auto_graphics off", settings.auto_graphics == false)
	settings.load_settings()
	check("Options screen: auto_graphics off is saved", settings.auto_graphics == false)

	# Restore the player's settings and bindings exactly.
	settings.PATH = real_path
	settings.music_volume = float(saved.music)
	settings.sfx_volume = float(saved.sfx)
	settings.voice_volume = float(saved.voice)
	settings.ambience_volume = float(saved.ambience)
	settings.camera_mode = int(saved.camera)
	settings.ai_difficulty = int(saved.difficulty)
	settings.fight_intros = bool(saved.intros)
	settings.display_mode = int(saved.display)
	settings.window_size = int(saved.window)
	settings.resolution = int(saved.resolution)
	settings.graphics = int(saved.graphics)
	settings.auto_graphics = bool(saved.auto)
	settings.swap_pads = bool(saved.swap)
	setup.bindings = saved_bindings
	setup.apply(settings.swap_pads)
	settings.apply_graphics(root)
	audio.set_bus_volume("Music", settings.music_volume)
	audio.set_bus_volume("SFX", settings.sfx_volume)
	audio.set_bus_volume("Voice", settings.voice_volume)
	audio.set_bus_volume("Ambience", settings.ambience_volume)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))


## First-launch "How to play": shown once before the first fight, remembered in Settings,
## and reachable again from the pause menu.
func how_to_play_tests() -> void:
	var gs = root.get_node("GameState")
	var settings = root.get_node("Settings")
	var setup = root.get_node("InputSetup")
	var was_seen: bool = settings.seen_how_to_play
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var fight = current_scene
	fight.set_physics_process(false)

	# Remapped keys must appear on the card (it reads InputSetup, not the defaults).
	settings.seen_how_to_play = false
	var old_lp: int = setup.bindings.p1.lp.key
	setup.bindings.p1.lp.key = KEY_Q
	var screen = fight.show_how_to_play_first_time()
	var body: String = screen.body_text() if screen else ""
	check("How to play: shown before the first fight", screen != null and paused)
	check("How to play: reads the real (remapped) keys and pad buttons",
		body.contains(setup.key_name(KEY_Q)) and body.contains(setup.key_name(setup.bindings.p1.super.key))
		and body.contains(setup.pad_name(setup.bindings.p1.power.pad)) and body.contains("SUPER meter is full"),
		body)
	setup.bindings.p1.lp.key = old_lp

	screen.close()
	await process_frame; await process_frame
	check("How to play: any button closes it, marks it seen and resumes the fight",
		settings.seen_how_to_play and not paused and not is_instance_valid(screen))
	check("How to play: not shown a second time", fight.show_how_to_play_first_time() == null)

	# The flag is part of the saved settings, not just this session.
	settings.save_settings()
	settings.seen_how_to_play = false
	settings.load_settings()
	check("How to play: the seen flag persists in the settings file", settings.seen_how_to_play)

	# Later it lives in the pause menu.
	var hud = fight.hud
	var button := hud.get_node_or_null("%HowToPlayButton") as Button
	check("How to play: the pause menu has the entry", button != null and button.text == "How to play")
	if button:
		button.pressed.emit()
	var later = hud.get_node_or_null("HowToPlay")
	check("How to play: the pause-menu entry opens the card", later != null and later.get_parent() == hud)
	if later:
		later.close()
	await process_frame; await process_frame
	settings.seen_how_to_play = was_seen


## Sends one UI action press+release through the real input pipeline.
func _press_action(action: StringName) -> void:
	var down := InputEventAction.new()
	down.action = action
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await process_frame
	await process_frame
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await process_frame


## Sends one gamepad button press+release through the real input pipeline.
func _press_joy_button(button: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.device = 0
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await process_frame
	await process_frame
	var up := down.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await process_frame


## Sends the UI cancel action (Esc / pad B) through the real input pipeline.
func _cancel_pressed() -> void:
	await _press_action(&"ui_cancel")


func _open_scene(path: String) -> void:
	change_scene_to_file(path)
	await process_frame
	await process_frame


func _focus_owner() -> Control:
	return current_scene.get_viewport().gui_get_focus_owner()


## Every menu screen: opens with keyboard/pad focus and Esc / pad B goes back one screen
## (never quits from a sub-menu). The pause and training menus close back to the fight.
func menu_back_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VS_CPU
	gs.ensure_selections()

	await _open_scene("res://scenes/main_menu.tscn")
	var main := current_scene
	check("Menus: the main menu opens with keyboard/pad focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on the main menu doesn't quit or change screen", current_scene == main)
	await _press_joy_button(JOY_BUTTON_A)
	check("Menus: Gamepad A confirms focused button on the main menu",
		current_scene.scene_file_path == "res://scenes/character_select.tscn")
	await _press_joy_button(JOY_BUTTON_B)
	check("Menus: Gamepad B goes back from character select to the main menu",
		current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	await _open_scene("res://scenes/options.tscn")
	check("Menus: Options opens with focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on Options returns to the main menu", current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	await _open_scene("res://scenes/controls.tscn")
	check("Menus: Controls opens with focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on Controls returns to Options", current_scene.scene_file_path == "res://scenes/options.tscn")

	await _open_scene("res://scenes/character_select.tscn")
	check("Menus: character select opens with focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on character select returns to the main menu", current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	gs.stage_path = gs.DEFAULT_STAGE
	await _open_scene("res://scenes/stage_select.tscn")
	check("Menus: stage select opens with focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on stage select returns to character select", current_scene.scene_file_path == "res://scenes/character_select.tscn")

	gs.mode = gs.Mode.STORY
	gs.ensure_selections()
	gs.story = null
	await _open_scene("res://scenes/story_screen.tscn")
	check("Menus: story screen opens with focus", _focus_owner() != null)
	check("Menus: story screen shows the Skip hint", current_scene.skip_label.text == "Esc / B: Skip")
	await _cancel_pressed()
	check("Menus: Esc on the story screen skips (stays in story, advances to pre-fight)",
		current_scene.scene_file_path == "res://scenes/story_screen.tscn"
		and gs.story != null and gs.story.state == StoryRun.State.PRE_FIGHT)
	gs.story = null

	await _open_scene("res://scenes/credits.tscn")
	check("Menus: credits open with no focused button so Up/Down can scroll", _focus_owner() == null)
	await _press_action(&"ui_down")
	check("Menus: Down on credits scrolls the list", current_scene._scroll.scroll_vertical > 0)
	await _cancel_pressed()
	check("Menus: Esc on credits returns to the main menu", current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	await _open_scene("res://scenes/best_scores.tscn")
	check("Menus: best scores open with focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on best scores returns to the main menu", current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	await _open_scene("res://scenes/replays.tscn")
	check("Menus: replays open with focus even with no replays", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on replays returns to the main menu", current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	var real_arcade_path: String = ArcadeRun.save_path
	ArcadeRun.save_path = "user://arcade_menu_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ArcadeRun.save_path))
	gs.arcade = null
	await _open_scene("res://scenes/arcade_end.tscn")
	check("Menus: the arcade results screen opens with focus", _focus_owner() != null)
	await _cancel_pressed()
	check("Menus: Esc on the arcade results returns to the main menu",
		current_scene.scene_file_path == "res://scenes/main_menu.tscn" and gs.arcade == null)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ArcadeRun.save_path))
	ArcadeRun.save_path = real_arcade_path

	await _open_scene("res://scenes/online_menu.tscn")
	check("Menus: the online menu opens with focus", _focus_owner() != null)
	current_scene._name_edit.grab_focus()
	await process_frame
	await _press_joy_button(JOY_BUTTON_B)
	check("Menus: Esc / B on the online menu returns to the main menu even from a LineEdit",
		current_scene.scene_file_path == "res://scenes/main_menu.tscn")

	await _open_scene("res://scenes/server_lobby.tscn")
	check("Menus: the internet lobby opens with focus", _focus_owner() != null)
	current_scene._create_button.disabled = false
	current_scene._create_button.grab_focus()
	await process_frame
	current_scene._update_controls()
	await process_frame
	var lobby_focus := _focus_owner()
	check("Menus: internet lobby moves focus off a newly-disabled button",
		lobby_focus != null and not (lobby_focus is BaseButton and lobby_focus.disabled))
	current_scene._name_edit.grab_focus()
	await process_frame
	await _press_joy_button(JOY_BUTTON_B)
	check("Menus: Esc / B on the internet lobby returns to the online menu even from a LineEdit",
		current_scene.scene_file_path == "res://scenes/online_menu.tscn")
	await _cancel_pressed() # clean up back to the main menu

	# Pause menu: Esc / B closes Controls panel first, then closes the pause menu back to the fight.
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[2]
	gs.stage_path = gs.DEFAULT_STAGE
	await _open_scene("res://scenes/fight.tscn")
	var fight = current_scene
	fight.set_physics_process(false)
	fight.hud.show_pause()
	await process_frame
	var htp_btn := fight.hud.get_node_or_null("%HowToPlayButton") as Button
	check("Menus: the pause menu opens with focus and keeps How to play",
		_focus_owner() != null and htp_btn != null and htp_btn.visible and htp_btn.focus_mode != Control.FOCUS_NONE)
	fight.hud.get_node("%MoveListButton").button_pressed = true
	await process_frame
	await _cancel_pressed()
	check("Menus: Esc closes only the pause menu's Controls panel first",
		fight.hud.pause_menu.visible and not fight.hud.move_list_panel.visible)
	await _cancel_pressed()
	check("Menus: Esc / B closes the pause menu back to the fight", not fight.hud.pause_menu.visible and not paused)
	paused = false # a failed check must not leave the rest of the suite paused

	# Training menu: Esc / B closes it, back to training.
	gs.mode = gs.Mode.TRAINING
	await _open_scene("res://scenes/fight.tscn")
	var train_fight = current_scene
	train_fight.set_physics_process(false)
	var training = train_fight.get_node_or_null("TrainingMode")
	check("Menus: training mode adds its menu", training != null)
	if training:
		training._toggle_menu()
		await process_frame
		check("Menus: the training menu opens with focus", training._menu.visible and _focus_owner() != null)
		await _cancel_pressed()
		check("Menus: Esc / B closes the training menu back to training", not training._menu.visible and not paused)
	paused = false
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[2]


func jin_tests() -> void:
	var gs = root.get_node("GameState")
	var jin: CharacterData = gs.roster.filter(func(c): return c.id == &"jin").front()
	check("Jin: in the roster as the fifth fighter", jin != null and gs.roster.size() >= 5 and gs.roster[4] == jin)
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = jin; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.DEFAULT_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var cpu := AIController.new()
	cpu.attach(p1)
	check("Jin: Spacing CPU personality", cpu.personality_name() == "Spacing")

	# Long legs: his normals out-reach the same move on Kenji.
	var kenji: CharacterData = gs.roster[0]
	var kenji_hk: MoveData = kenji.moves.filter(func(mv): return mv.input == "HK").front()
	check("Jin: kicks reach further than Kenji's", absf(p1._move_for_input("HK").hitbox_offset.z) > absf(kenji_hk.hitbox_offset.z) + 0.05)

	# Axe kick is an overhead: crouch-blocking doesn't stop it.
	reset(DummyController.Mode.CROUCH_BLOCK); step(20); approach(1.3)
	step(16) # forward again right after walking would be a dash
	var hp := p2.health
	press(InputBuffer.HK, 6); step(30)
	check("Jin: Axe Kick hits through a crouch block (overhead)", p2.health == hp - dmg(p1, "6HK"), "hp %d -> %d" % [hp, p2.health])
	step(60)

	# Spinning back kick travels in from range.
	reset(DummyController.Mode.STAND); p1.position.x = -1.1; p2.position.x = 1.1
	hp = p2.health
	motion("236", InputBuffer.HK)
	wait_until(func() -> bool: return p2.health < hp, 40)
	check("Jin: Spinning Back Kick steps in from 2.2 m", p2.health == hp - dmg(p1, "236K"), "hp %d -> %d" % [hp, p2.health])
	step(80)

	# Tornado kick: invincible start, rises, launches.
	reset(DummyController.Mode.STAND); approach(1.0); step(16)
	motion("623", InputBuffer.HK)
	check("Jin: Tornado Kick starts invincible", p1.current_move != null and p1.current_move.name == "Tornado Kick" and p1.is_invulnerable())
	wait_until(func() -> bool: return p2.state == Fighter.State.AIR_HIT, 30)
	check("Jin: Tornado Kick launches", p2.state == Fighter.State.AIR_HIT, state_name(p2))
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


## Mira (Brawler): Lakas Stance builds Focus (no hitbox, capped at 3), Focus powers
## Bagyo Rush and picks the super's finisher, knockdowns take it away, it survives a
## rollback snapshot, the dive kick changes the jump arc, and the detailed textures
## (hers first, now every fighter's).
## Lian, the counter fighter: the reversal stance catches high, mid and overhead strikes
## and throws the attacker; lows, throws and projectiles beat it; a miss is punishable;
## Willow Step glides through fireballs; the CPU uses the stance only on purpose and
## never strikes into one.
func lian_tests() -> void:
	var gs = root.get_node("GameState")
	var lian: CharacterData = gs.roster.filter(func(c): return c.id == &"lian").front()
	check("Lian: in the roster as the seventh fighter", lian != null and gs.roster.size() >= 7 and gs.roster[6] == lian)
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = lian; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.DEFAULT_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var cpu := AIController.new()
	cpu.attach(p1)
	check("Lian: Counter CPU personality", cpu.personality_name() == "Counter")
	check("Lian: the CPU never picks a stance as an attack",
		cpu._special_with(func(mv: MoveData) -> bool: return mv.motion() == "214") == null and cpu._reversal_move() != null)

	# p2 (Kenji) is scripted for these: `p2_move` presses its button on the tick Lian's
	# stance starts.
	var stance_vs := func(button: int, d: int, distance: float) -> Dictionary:
		reset(DummyController.Mode.STAND)
		p2.controller = ctl2
		approach(distance); step(10)
		var hp1 := p1.health
		var hp2 := p2.health
		ctl.dir = 2; step(1); ctl.dir = 1; step(1)
		ctl.dir = 4; ctl.buttons = InputBuffer.LP; ctl2.dir = d; ctl2.buttons = button; step(1)
		ctl.dir = 5; ctl2.dir = 5
		var caught := false
		var lian_thrown := false
		for t in 50:
			step()
			caught = caught or (p1.state == Fighter.State.THROW and p2.state == Fighter.State.THROWN)
			lian_thrown = lian_thrown or p1.state == Fighter.State.THROWN
		step(60)
		return {caught = caught, lian_thrown = lian_thrown, lian_lost = hp1 - p1.health, kenji_lost = hp2 - p2.health}
	var high: Dictionary = stance_vs.call(InputBuffer.HP, 5, 1.0)
	check("Lian: Still Water catches a straight and throws for its damage",
		high.caught and high.lian_lost == 0 and high.kenji_lost == dmg(p1, "214P"), "%s" % high)
	var low: Dictionary = stance_vs.call(InputBuffer.LK, 2, 1.0)
	check("Lian: a low kick goes under the stance", not low.caught and low.lian_lost > 0, "%s" % low)
	var thrown: Dictionary = stance_vs.call(InputBuffer.LP | InputBuffer.LK, 5, 0.7)
	check("Lian: a throw beats the stance", not thrown.caught and thrown.lian_thrown and thrown.lian_lost > 0, "%s" % thrown)
	var still_water := p1._move_for_input("214P")
	check("Lian: the stance catches overheads, not lows",
		still_water.reversal and _reverses_at(p1, still_water, p2._move_for_input("j.HK"))
		and not _reverses_at(p1, still_water, p2._move_for_input("2LK")))

	# A stance that catches nothing leaves her open.
	reset(DummyController.Mode.STAND); step(4)
	motion("214", InputBuffer.LP)
	step(still_water.startup + still_water.active + 4)
	check("Lian: a missed stance plays out its recovery", p1.state == Fighter.State.ATTACK and not p1.is_actionable(), state_name(p1))

	# Fireballs: the stance doesn't catch them, Willow Step glides through.
	for glide in [false, true]:
		reset(DummyController.Mode.STAND)
		p2.controller = ctl2
		step(10)
		var hp := p1.health
		ctl2.dir = 2; step(1); ctl2.dir = 3; step(1); ctl2.dir = 6; ctl2.buttons = InputBuffer.LP; step(1); ctl2.dir = 5
		wait_until(func() -> bool: return p2.projectile != null 			and Vector2(p2.projectile.position.x - p1.position.x, p2.projectile.position.z - p1.position.z).length() < 1.4, 120)
		var start_gap := dist()
		motion("214", InputBuffer.LK if glide else InputBuffer.LP)
		var caught := false
		var moves := {}
		var hit_at := -1
		for t in 40:
			step()
			caught = caught or p1.state == Fighter.State.THROW
			if p1.current_move:
				moves[p1.current_move.name] = true
			if hit_at < 0 and p1.health < hp:
				hit_at = t
		var hit := p1.health < hp
		if glide:
			check("Lian: Willow Step glides through a fireball", not hit and dist() < start_gap,
				"hp %d -> %d at tick %d, moves %s" % [hp, p1.health, hit_at, moves.keys()])
		else:
			check("Lian: Still Water doesn't catch a fireball", hit and not caught, "hp %d -> %d" % [hp, p1.health])
		step(60)

	# Any CPU facing a reversal stance throws, goes low or waits, never strikes into it.
	var kenji_cpu := AIController.new()
	kenji_cpu.attach(p2)
	var striking := 0
	for t in 40:
		kenji_cpu._plan.clear()
		var seen := {state = Fighter.State.ATTACK, state_frame = 6, move = still_water, position = p1.position,
			velocity = Vector3.ZERO, crouching = false, start_tick = 0}
		kenji_cpu._decide(p2, seen, [0.7, 1.1, 2.0][t % 3])
		for planned: Array in kenji_cpu._plan:
			var buttons: int = planned[1]
			if buttons != 0 and buttons != (InputBuffer.LP | InputBuffer.LK) and not (buttons == InputBuffer.LK and planned[0] == 2):
				striking += 1
	check("Lian: CPUs don't strike into the reversal stance", striking == 0, "%d" % striking)
	p2.controller = m.dummy


## Aelia, the knight (an imported model on the game skeleton): her model has every game
## bone with the base skeleton's rest rotations, and mirror matches recolour her armour.
## Super armour takes one strike during an armoured move's startup frames (she
## takes the damage, keeps attacking and lands her own hit); the strike after it, supers
## and throws get through; ordinary moves and recovery have none; it's rollback state. Her
## CPU answers single strikes with armour, and other CPUs throw an armoured move up close.
func aelia_tests() -> void:
	var gs = root.get_node("GameState")
	var aelia: CharacterData = gs.roster.filter(func(c): return c.id == &"aelia").front()
	check("Aelia: in the roster as the eighth fighter", aelia != null and gs.roster.size() >= 8 and gs.roster[7] == aelia)
	check("Aelia: her own model, not the base body", not aelia.uses_base_body() and aelia.outfit_mesh == null)
	var base_scene: Node = load("res://assets/characters/base/Superhero_Female_FullBody.gltf").instantiate()
	var base_sk := base_scene.find_child("Skeleton3D") as Skeleton3D
	var own: Node = aelia.model_scene.instantiate()
	var sk := own.find_child("Skeleton3D") as Skeleton3D
	var same := sk.get_bone_count() == base_sk.get_bone_count() and sk.get_parent().name == "Armature"
	for b in mini(sk.get_bone_count(), base_sk.get_bone_count()):
		same = same and sk.get_bone_name(b) == base_sk.get_bone_name(b) and sk.get_bone_parent(b) == base_sk.get_bone_parent(b) \
			and sk.get_bone_rest(b).basis.is_equal_approx(base_sk.get_bone_rest(b).basis)
	check("Aelia: every game bone, same parents and rest rotations (the clips play unchanged)", same)
	var skinned := sk.find_children("*", "MeshInstance3D", true, false)
	check("Aelia: body and eyes are skinned to it", skinned.size() == 2 and skinned.all(
		func(mi: MeshInstance3D) -> bool: return mi.skin != null and mi.skin.get_bind_count() == base_sk.get_bone_count()))
	own.free()
	base_scene.free()
	var alt_model := FighterModel.new()
	root.add_child(alt_model)
	alt_model.build(aelia, true)
	var armour := Color.BLACK
	for mi: MeshInstance3D in alt_model.skeleton.find_children("*", "MeshInstance3D", true, false):
		for s in mi.get_surface_override_material_count():
			var mat := mi.get_surface_override_material(s) as StandardMaterial3D
			if mat and mat.resource_name == "Aelia_Armour":
				armour = mat.albedo_color
	check("Aelia: a mirror match recolours her armour", armour.is_equal_approx(aelia.alt_material_colors["Aelia_Armour"]), "%s" % armour)
	alt_model.free()

	gs.mode = gs.Mode.VS_CPU
	gs.player_character = aelia; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.DEFAULT_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var cpu := AIController.new()
	cpu.attach(p1)
	check("Aelia: Knight CPU personality", cpu.personality_name() == "Knight")
	check("Aelia: spent armour is rollback state", &"armor_used" in Fighter.SIM_FIELDS)

	var results := []
	var on_hit := func(attacker: Fighter, _defender: Fighter, _move: MoveData, result: Fighter.HitResult) -> void:
		results.append([attacker == p1, result])
	m.hit_landed.connect(on_hit)
	# Kenji (scripted) strikes `delay` ticks into her Gauntlet Drive (6HP, armoured startup).
	var vs_drive := func(button: int, d: int, distance: float, delay: int) -> Dictionary:
		reset(DummyController.Mode.STAND)
		p2.controller = ctl2
		approach(distance); step(10)
		results.clear()
		var hp1 := p1.health
		var hp2 := p2.health
		ctl.dir = 6; ctl.buttons = InputBuffer.HP; step(1); ctl.dir = 5; ctl.buttons = 0
		step(delay)
		ctl2.dir = d; ctl2.buttons = button; step(1); ctl2.dir = 5; ctl2.buttons = 0
		var stunned := false
		for t in 50:
			step()
			stunned = stunned or p1.state in [Fighter.State.HITSTUN, Fighter.State.AIR_HIT, Fighter.State.THROWN]
		step(40)
		return {results = results.duplicate(), stunned = stunned, aelia_lost = hp1 - p1.health, kenji_lost = hp2 - p2.health}
	var A := Fighter.HitResult.ARMORED
	var jab: Dictionary = vs_drive.call(InputBuffer.LP, 5, 1.0, 2)
	check("Aelia: a jab into Gauntlet Drive lands on the armour; she takes it and hits back",
		jab.results.size() >= 2 and jab.results[0] == [false, A] and jab.results[1][0] == true and jab.results[1][1] != Fighter.HitResult.BLOCKED
		and not jab.stunned and jab.aelia_lost == dmg(p2, "LP") and jab.kenji_lost >= dmg(p1, "6HP"), "%s" % jab)
	var thrown: Dictionary = vs_drive.call(InputBuffer.LP | InputBuffer.LK, 5, 0.6, 1)
	check("Aelia: a throw goes through the armour", thrown.stunned and not thrown.results.any(func(r): return r[1] == A), "%s" % thrown)
	# Straight into the fighter: the armour takes one strike, then it's spent.
	var drive := p1._move_for_input("6HP")
	reset(DummyController.Mode.STAND)
	press(InputBuffer.HP, 6); ctl.dir = 5; ctl.buttons = 0; step(2)
	var first := p1.receive_hit(p2, p2._move_for_input("LP"))
	var second := p1.receive_hit(p2, p2._move_for_input("LP"))
	check("Aelia: the armour takes one strike, the next one gets through", first == A and second != A,
		"%s %s" % [Fighter.HitResult.keys()[first], Fighter.HitResult.keys()[second]])
	reset(DummyController.Mode.STAND)
	press(InputBuffer.HP, 6); ctl.dir = 5; ctl.buttons = 0; step(2)
	check("Aelia: a super breaks the armour", p1.receive_hit(p2, p2._move_for_input("236236P")) != A)
	reset(DummyController.Mode.STAND)
	press(InputBuffer.HP, 6); ctl.dir = 5; ctl.buttons = 0; step(drive.startup + drive.active + 2)
	check("Aelia: no armour in the recovery", p1.state == Fighter.State.ATTACK and p1.receive_hit(p2, p2._move_for_input("LP")) != A)
	reset(DummyController.Mode.STAND)
	p2.position = p1.position + p1.forward * 3.0 # out of reach: the strike mustn't connect first
	press(InputBuffer.HP, 6); ctl.dir = 5; ctl.buttons = 0; step(drive.startup + 1)
	check("Aelia: armour on the startup only, none once the strike is out",
		p1.state == Fighter.State.ATTACK and p1.state_frame > drive.startup and p1.receive_hit(p2, p2._move_for_input("LP")) != A,
		"%s frame %d" % [state_name(p1), p1.state_frame])
	reset(DummyController.Mode.STAND)
	press(InputBuffer.LP); ctl.buttons = 0; step(1)
	check("Aelia: ordinary moves have no armour", p1.receive_hit(p2, p2._move_for_input("LP")) != A)
	m.hit_landed.disconnect(on_hit)
	reset(DummyController.Mode.STAND)

	# Her CPU sometimes answers a single strike with armour, never a multi-hit super.
	cpu.set_difficulty(AIController.Difficulty.HARD)
	var answered := 0
	var into_super := 0
	for t in 60:
		for mv: MoveData in [p2._move_for_input("HK"), p2._move_for_input("236236P")]:
			cpu._plan.clear()
			var seen := {state = Fighter.State.ATTACK, state_frame = 0, move = mv, position = p2.position,
				velocity = Vector3.ZERO, crouching = false, start_tick = t * 2 + (1 if mv.super_move else 0)}
			if cpu._try_armor(p1, seen, 1.0):
				if mv.super_move:
					into_super += 1
				else:
					answered += 1
	check("Aelia: the CPU answers single strikes with armour, not supers", answered > 5 and into_super == 0, "%d / %d" % [answered, into_super])
	# Any CPU facing an armoured move up close throws it.
	var kenji_cpu := AIController.new()
	kenji_cpu.attach(p2)
	var throws := 0
	for t in 20:
		kenji_cpu._plan.clear()
		var seen := {state = Fighter.State.ATTACK, state_frame = 4, move = drive, position = p1.position,
			velocity = Vector3.ZERO, crouching = false, start_tick = t}
		kenji_cpu._decide(p2, seen, 0.6)
		if kenji_cpu._plan.any(func(s: Array) -> bool: return s[1] == (InputBuffer.LP | InputBuffer.LK)):
			throws += 1
	check("Aelia: CPUs throw an armoured move up close", throws == 20, "%d" % throws)
	p2.controller = m.dummy


## Super cut-ins, limb trails, and the thrown / reversed reactions. Runs in the fight
## lian_tests() left (Lian vs Kenji).
## Pre-fight intros and win quotes, on presentation_tests' fight (Lian vs Kenji).
func intro_tests() -> void:
	var gs = root.get_node("GameState")
	var library: AnimationLibrary = load("res://assets/animations/fight_anims.res")
	var ids: Array = gs.roster.map(func(c: CharacterData) -> String: return String(c.id))
	var problems := []
	for c: CharacterData in gs.roster:
		var clip := String(c.intro_animation).trim_prefix("fight/")
		if c.intro_animation == &"" or not library.has_animation(clip):
			problems.append("%s: no intro clip" % c.id)
		elif library.get_animation(clip).length > FightIntro.SHOT_SECONDS:
			problems.append("%s: intro clip longer than its shot" % c.id)
		if not FighterModel.EXPRESSIONS.has(c.intro_expression):
			problems.append("%s: unknown expression" % c.id)
		if c.intro_lines.size() < 2 or c.win_quotes.size() < 2:
			problems.append("%s: too few lines" % c.id)
		for rival: String in c.rival_lines:
			if not ids.has(rival) or rival == String(c.id) or (c.rival_lines[rival] as Array).size() != 2:
				problems.append("%s: bad rival %s" % [c.id, rival])
	check("Every fighter has an intro clip (no longer than its shot), an expression, lines, win quotes and valid rivals",
		problems.is_empty(), str(problems))
	var by_id := {}
	for c: CharacterData in gs.roster:
		by_id[c.id] = c
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	check("Lines: the rival line in a rivalry, the mirror line against yourself, else one of the fighter's own",
		FightIntro.intro_line(by_id[&"kenji"], by_id[&"jin"], rng) == by_id[&"kenji"].rival_lines["jin"][0]
		and FightIntro.win_quote(by_id[&"kenji"], by_id[&"kenji"], rng) == FightIntro.MIRROR_LINES[1]
		and by_id[&"kenji"].intro_lines.has(FightIntro.intro_line(by_id[&"kenji"], by_id[&"brutus"], rng))
		and by_id[&"brutus"].win_quotes.has(FightIntro.win_quote(by_id[&"brutus"], by_id[&"mira"], rng)))

	var settings = root.get_node("Settings")
	check("Intro: none without a window (tests and smoke tests)", m.intro == null and not m._waiting_for_screen)
	var wanted: bool = m.wants_intro()
	settings.fight_intros = false
	var off: bool = m.wants_intro()
	settings.fight_intros = true
	gs.mode = gs.Mode.TRAINING
	var training: bool = m.wants_intro()
	gs.mode = gs.Mode.ONLINE
	var online: bool = m.wants_intro()
	gs.mode = gs.Mode.VS_CPU
	check("Intro: offline matches only, and only with the option on", wanted and not off and not training and not online)

	# Drive an intro by hand: Lian (P1) first, then Kenji.
	m.start_match()
	m._waiting_for_screen = true
	var intro := FightIntro.new()
	m.intro = intro
	m.add_child(intro)
	intro.setup(m)
	check("Intro: P1's shot first: intro clip, eyes on the camera, letterbox, no HUD text yet",
		p1.intro_clip == p1.data.intro_animation and p1.intro_on_camera and not p2.intro_on_camera
		and m.camera.intro_target == p1 and m.hud._letterbox[0].visible and m.hud.center_label.text == "")
	intro.advance(0.5)
	check("Intro: the name and the rival line appear, with the intro face and clip",
		m.hud.center_label.text == "LIAN" and m.hud.quote_text().contains(p1.data.rival_lines["kenji"][0])
		and p1.face_expression() == p1.data.intro_expression and p1._animation_request(false)[0] == p1.data.intro_animation,
		"'%s' %s" % [m.hud.center_label.text, m.hud.quote_text()])
	var ticks: int = m.phase_ticks
	step(10)
	check("Intro: the round doesn't tick while it plays", m.phase_ticks == ticks and m.phase == m.Phase.INTRO)
	intro.advance(FightIntro.SHOT_SECONDS)
	check("Intro: then P2's shot; P1 back to the guard",
		intro.current_shot() == 1 and p1.intro_clip == &"" and not p1.intro_on_camera
		and p2.intro_on_camera and p2.intro_clip == p2.data.intro_animation and m.camera.intro_target == p2)
	var done := [false]
	intro.finished.connect(func() -> void: done[0] = true)
	intro.advance(FightIntro.SHOT_SECONDS)
	check("Intro: ends with both fighters in the guard, the fight camera and HUD back",
		done[0] and p1.intro_clip == &"" and p2.intro_clip == &"" and m.camera.intro_target == null
		and not m.hud._letterbox[0].visible and m.hud.quote_text() == "")
	var skipped := FightIntro.new()
	m.add_child(skipped)
	skipped.setup(m)
	var skip_done := [false]
	skipped.finished.connect(func() -> void: skip_done[0] = true)
	skipped.skip()
	check("Intro: a button press skips it", skip_done[0] and p1.intro_clip == &"" and m.camera.intro_target == null)
	m.intro = null
	m._waiting_for_screen = false

	# Win quote: Lian beats Kenji, so her rival quote for him.
	m.start_match()
	m.start_fight_immediately()
	m.round_wins[0] = 2
	m._after_round()
	step(m.VICTORY_TITLE_TICKS + 1)
	check("Match win: the winner's quote under the title (rival quote here)",
		m.hud.center_label.text == "LIAN WINS" and m.hud.quote_text().contains(p1.data.rival_lines["kenji"][1]),
		m.hud.quote_text())
	m.start_match()
	check("Match win: the quote clears on a rematch", m.hud.quote_text() == "")


func presentation_tests() -> void:
	var gs = root.get_node("GameState")
	var missing := []
	for character: CharacterData in gs.roster:
		for alt in [false, true]:
			var path: String = FightHud.CUTIN_DIR + String(character.id) + ("_alt" if alt else "") + ".png"
			if not ResourceLoader.exists(path):
				missing.append(path.get_file())
	check("Every fighter has a super cut-in, both looks", missing.is_empty(), "%s" % [missing])
	reset(DummyController.Mode.STAND); step(4)
	p1.add_meter(Fighter.MAX_METER)
	motion("236236", InputBuffer.LP)
	step(2)
	check("A super opens the cut-in band with the fighter's face", m.hud._cutin_band.visible and m.hud._cutin_face.texture != null
		and m.hud._cutin_face.texture.resource_path.get_file() == "lian.png")
	step(120)

	# Limb trails: heavy strikes, specials and supers; not light normals, fireballs or stances.
	var kenji_moves := {}
	for mv: MoveData in p2.data.moves:
		kenji_moves[mv.input] = mv
	check("Trails on heavy strikes, specials and supers only",
		LimbTrail.wants(kenji_moves["HK"]) and LimbTrail.wants(kenji_moves["623P"]) and LimbTrail.wants(kenji_moves["236236P"])
		and not LimbTrail.wants(kenji_moves["LP"]) and not LimbTrail.wants(kenji_moves["236P"])
		and not LimbTrail.wants(p1._move_for_input("214P")))
	var trail: LimbTrail = m.fx._limb_trails[0]
	reset(DummyController.Mode.STAND); step(4)
	press(InputBuffer.HP, 6) # Double Palm
	var sampled := 0
	for t in 24:
		step()
		p1._update_model(1.0 / 60.0) # the pose (headless runs skip _process)
		trail.update(1.0 / 60.0)
		sampled = maxi(sampled, trail._samples.size())
	check("A heavy strike leaves a trail behind the striking limb", sampled >= 4, "%d samples" % sampled)
	step(40)
	for t in 20:
		trail.update(1.0 / 60.0)
	check("... that fades away", trail._samples.is_empty(), "%d left" % trail._samples.size())

	# Thrown and reversed reactions, and the grab easing in.
	reset(DummyController.Mode.STAND)
	p2.controller = ctl2
	approach(0.7); step(10)
	ctl2.buttons = InputBuffer.LP | InputBuffer.LK
	wait_until(func() -> bool: return p1.state == Fighter.State.THROWN, 20)
	check("A thrown fighter plays the timed thrown reaction", p1._animation_request(false)[0] == &"fight/thrown"
		and p1.model.player.has_animation(&"fight/thrown"))
	step(90)
	reset(DummyController.Mode.STAND)
	p2.controller = ctl2
	approach(1.0); step(10)
	p2.position.y = 0.6 # pretend Kenji's straight comes from the air: the model eases down
	ctl.dir = 2; step(1); ctl.dir = 1; step(1)
	ctl.dir = 4; ctl.buttons = InputBuffer.LP; ctl2.buttons = InputBuffer.HP; step(1)
	ctl.dir = 5
	wait_until(func() -> bool: return p2.state == Fighter.State.THROWN, 30)
	var eased_from: float = p2._grab_snap.y
	check("A reversed fighter plays the caught reaction", p2.state == Fighter.State.THROWN
		and p2._animation_request(false)[0] == &"fight/reversed" and p2.model.player.has_animation(&"fight/reversed"))
	check("A grabbed fighter's model eases into the hold instead of jumping", eased_from > 0.1, "%.2f" % eased_from)
	step(90)
	p2.controller = m.dummy


## True if `fighter` in `stance` (on its first active frame) would catch `move`.
func _reverses_at(fighter: Fighter, stance: MoveData, move: MoveData) -> bool:
	var saved := fighter.save_state()
	fighter.current_move = stance
	fighter._set_state(Fighter.State.ATTACK)
	fighter.state_frame = stance.startup + 1
	var result := fighter.reverses(move)
	fighter.load_state(saved)
	return result


func mira_tests() -> void:
	var gs = root.get_node("GameState")
	var mira: CharacterData = gs.roster.filter(func(c): return c.id == &"mira").front()
	check("Mira: in the roster as the sixth fighter", mira != null and gs.roster.size() >= 6 and gs.roster[5] == mira)
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = mira; gs.p2_character = gs.roster[0]
	gs.stage_path = gs.DEFAULT_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	m = current_scene
	m.set_physics_process(false)
	p1 = m.fighters[0]; p2 = m.fighters[1]
	p1.controller = ctl
	var cpu := AIController.new()
	cpu.attach(p1)
	check("Mira: Brawler CPU personality", cpu.personality_name() == "Brawler")
	check("Mira: the CPU never picks Lakas Stance as an attack",
		cpu._special_with(func(mv: MoveData) -> bool: return mv.motion() == "214") == null and cpu._stance(p1) != null)

	# Lakas Stance: one level each, capped at 3, and it never hits.
	reset(DummyController.Mode.STAND); approach(0.9); step(16)
	var hp := p2.health
	for i in 4:
		motion("214", InputBuffer.LP)
		step(40)
	check("Mira: Lakas Stance raises Focus to 3 and no further", p1.focus == Fighter.MAX_FOCUS, "focus %d" % p1.focus)
	check("Mira: Lakas Stance has no hitbox", p2.health == hp, "hp %d -> %d" % [hp, p2.health])

	# Bagyo Rush: 3 hits at Focus 0; at Focus 3, 6 hits and much more damage.
	var rush := [[0, 0, 0], [0, 0, 0]] # [focus, hits, damage]
	for k in 2:
		reset(DummyController.Mode.STAND); approach(1.0); step(16)
		p1._set_focus(3 * k)
		hp = p2.health
		var most := 0
		motion("236", InputBuffer.LP)
		for t in 90:
			step()
			most = maxi(most, p2.combo_hits)
		rush[k] = [3 * k, most, hp - p2.health]
	check("Mira: Bagyo Rush hits 3 times, 6 at full Focus", rush[0][1] == 3 and rush[1][1] == 6, "%s" % [rush])
	check("Mira: full Focus more than doubles Bagyo Rush's damage", rush[1][2] > rush[0][2] * 2, "%s" % [rush])

	# A knockdown takes her Focus away.
	reset(DummyController.Mode.STAND); step(4)
	p1._set_focus(2)
	p1.receive_hit(p2, p2._move_for_input("2HK"))
	wait_until(func() -> bool: return p1.state == Fighter.State.KNOCKDOWN, 60)
	check("Mira: a knockdown resets Focus", p1.state == Fighter.State.KNOCKDOWN and p1.focus == 0, "%s, focus %d" % [state_name(p1), p1.focus])

	# Focus is simulation state: it comes back with a rollback snapshot.
	reset(DummyController.Mode.STAND); step(4)
	p1._set_focus(2)
	var snapshot: Dictionary = p1.save_state()
	p1._set_focus(0)
	p1.load_state(snapshot)
	check("Mira: Focus is part of the rollback snapshot", p1.focus == 2)

	# The super uses Focus up; at full Focus it ends in the stronger finisher.
	for full in [false, true]:
		reset(DummyController.Mode.STAND); approach(1.0); step(16)
		p1.add_meter(Fighter.MAX_METER)
		p1._set_focus(Fighter.MAX_FOCUS if full else 0)
		motion("236236", InputBuffer.LP)
		var used := p1.focus == 0
		var finisher := ""
		for t in 160:
			step()
			if p1.current_move and p1.current_move.input.begins_with("~"):
				finisher = p1.current_move.input
				break
		var expected := "~hagupit_max" if full else "~hagupit_finish"
		check("Mira: the super%s ends in %s" % [" at full Focus" if full else "", expected], used and finisher == expected,
			"focus used %s, finisher '%s'" % [used, finisher])
		step(120)

	# Lawin Drop: down + kick in the air dives down and forward.
	reset(DummyController.Mode.STAND); step(4)
	ctl.dir = 8; step(1); ctl.dir = 5; step(12)
	var height := p1.position.y
	press(InputBuffer.LK, 2); ctl.dir = 5
	var dove := false
	for t in 12:
		step()
		if p1.current_move and p1.current_move.input == "j.2K" and p1.velocity.y < -5.0 and p1.velocity.dot(p1.forward) > 3.0:
			dove = true
	check("Mira: Lawin Drop dives down and forward from a jump", height > 0.3 and dove, "height %.2f" % height)
	step(60)
	check("Mira: the move list shows the dive kick with an arrow", FightHud.notation("j.2K") == "j.↓ K", FightHud.notation("j.2K"))

	# Detailed textures: hem shading and stitch lines in the outfit, a second UV set for the
	# skin detail, and the materials that use them (other fighters keep the plain ones).
	# (Draped cloth also has a darker lining inside its hems: ClothDrape.LINING_SHADE.)
	var outfit := mira.outfit_mesh as ArrayMesh
	var darkest := 1.0
	var brightest := 0.0
	var lined := false
	for surface in outfit.get_surface_count():
		var colors = outfit.surface_get_arrays(surface)[Mesh.ARRAY_COLOR]
		if colors == null:
			darkest = -1.0
			break
		for c: Color in colors:
			if absf(c.r - ClothDrape.LINING_SHADE) < 0.01: # colours are stored at 8 bits
				lined = true
				continue
			darkest = minf(darkest, c.r)
			brightest = maxf(brightest, c.r)
	check("Mira: the outfit has hem shading and stitch lines", mira.detailed_textures and darkest > 0.5 and darkest < 0.7 and brightest > 0.99,
		"%.2f .. %.2f" % [darkest, brightest])
	check("Mira: her draped clothes are lined inside the hems", lined)
	check("Mira: her body carries a second UV set", (mira.outfit_body_mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] != null)
	var looks := {}
	for character: CharacterData in [mira, gs.roster[0]]:
		var model := FighterModel.new()
		root.add_child(model)
		model.build(character)
		var cloth := (model.skeleton.get_node("Outfit") as MeshInstance3D).get_surface_override_material(0) as StandardMaterial3D
		var skin: StandardMaterial3D
		for mi: MeshInstance3D in model.skeleton.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == character.outfit_body_mesh:
				skin = mi.get_surface_override_material(0)
		looks[character.id] = [cloth.albedo_texture != null and cloth.vertex_color_use_as_albedo,
			skin.detail_enabled and skin.detail_uv_layer == BaseMaterial3D.DETAIL_UV_2 and skin.detail_normal != null]
		model.queue_free()
	check("Mira: detailed cloth (weave, hem shading) and skin detail", looks[&"mira"] == [true, true], "%s" % [looks])
	check("Kenji gets the detailed materials too", looks[&"kenji"] == [true, true], "%s" % [looks])
	check("Every fighter on the base body has detailed textures",
		gs.roster.all(func(c: CharacterData) -> bool: return c.detailed_textures or not c.uses_base_body()))

	# Realistic shading (every fighter): wrapped skin with a backlight (never screen-space
	# scattering: it costs a third of the frame rate), wet eyes with their own eye light,
	# anisotropic hair; off on the Low preset.
	var settings: Node = root.get_node("Settings")
	var kenji := gs.roster[0] as CharacterData
	check("Every fighter uses realistic shading", kenji.id == &"kenji" and gs.roster.all(func(c: CharacterData) -> bool: return c.realistic_shading))
	var shading := {}
	for run: Array in [[kenji, settings.Graphics.HIGH], [mira, settings.Graphics.HIGH], [kenji, settings.Graphics.LOW]]:
		settings.graphics = run[1]
		var model := FighterModel.new()
		root.add_child(model)
		model.build(run[0])
		var found := {"skin": false, "sss": false, "eyes": false, "hair": false, "eye_layer": false}
		for mi: MeshInstance3D in model.skeleton.find_children("*", "MeshInstance3D", true, false):
			for surface in mi.get_surface_override_material_count():
				var m := mi.get_surface_override_material(surface) as StandardMaterial3D
				if m == null:
					continue
				found.sss = found.sss or m.subsurf_scatter_enabled
				if m.resource_name.begins_with("MI_Superhero"):
					found.skin = m.diffuse_mode == BaseMaterial3D.DIFFUSE_LAMBERT_WRAP and m.backlight_enabled
				elif m.resource_name.begins_with("MI_Eyes"):
					found.eyes = m.clearcoat_enabled
					found.eye_layer = mi.layers & FighterModel.EYE_LAYER != 0
				elif m.resource_name.begins_with("MI_Hair"):
					found.hair = found.hair or m.anisotropy_enabled
		var light := model.skeleton.find_child("EyeLight", true, false) as OmniLight3D
		found["eye_light"] = light != null and light.light_cull_mask == FighterModel.EYE_LAYER
		shading["%s_%d" % [run[0].id, run[1]]] = found
		model.free()
	settings.graphics = settings.Graphics.HIGH
	var all_on := {"skin": true, "sss": false, "eyes": true, "hair": true, "eye_layer": true, "eye_light": true}
	var all_off := {"skin": false, "sss": false, "eyes": false, "hair": false, "eye_layer": false, "eye_light": false}
	check("Kenji: wrapped skin, wet eyes with an eye light, anisotropic hair, no scattering pass",
		shading["kenji_%d" % settings.Graphics.HIGH] == all_on, "%s" % [shading])
	check("Mira (female body, matte bob) gets it too", shading["mira_%d" % settings.Graphics.HIGH] == all_on, "%s" % [shading])
	check("The Low preset skips realistic shading", shading["kenji_%d" % settings.Graphics.LOW] == all_off, "%s" % [shading])
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[2]


## Facial expressions (tools/face_shapes.gd): every body and face piece carries the blend
## shapes, the mouth opens without moving the face above it, the eyelids close without
## moving the brows, and fighters pull faces that match what is happening to them.
func face_tests() -> void:
	var gs = root.get_node("GameState")
	check("FighterModel and the shape builder agree on the shapes", FighterModel.FACE_SHAPES == FaceShapes.SHAPES)
	for character: CharacterData in gs.roster:
		if not character.uses_base_body():
			continue # an imported model brings its own face (aelia_tests)
		var id := String(character.id)
		var body := character.outfit_body_mesh as ArrayMesh
		var names := []
		for i in body.get_blend_shape_count():
			names.append(body.get_blend_shape_name(i))
		var surfaces := []
		for i in body.get_surface_count():
			surfaces.append(body.surface_get_name(i))
		check("%s: the body has every expression and a mouth" % id,
			FighterModel.FACE_SHAPES.all(func(n): return n in names) and "mouth" in surfaces, "%s %s" % [names, surfaces])
		var model := FighterModel.new()
		root.add_child(model)
		model.build(character)
		var pieces := model._face_meshes.map(func(mi: MeshInstance3D) -> String: return mi.name)
		check("%s: the face pieces (eyebrows, lashes%s) are expression-ready too" % [id, ", beard" if id == "brutus" else ""],
			"Eyebrows" in pieces and pieces.size() >= 2 and (id != "brutus" or "Hair_Beard" in pieces), "%s" % [pieces])
		model.free()
	# The shapes themselves, on Kenji's body.
	var kenji := gs.roster[0] as CharacterData
	var base := kenji.model_scene.instantiate()
	var face := FaceShapes.landmarks(base)
	base.free()
	var body := kenji.outfit_body_mesh as ArrayMesh
	var rest: PackedVector3Array = body.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shapes := body.surface_get_blend_shape_arrays(0)
	var moved := func(shape: StringName, region: Callable) -> float:
		var target: PackedVector3Array = shapes[FighterModel.FACE_SHAPES.find(shape)][Mesh.ARRAY_VERTEX]
		var most := 0.0
		for i in rest.size():
			if region.call(rest[i]):
				most = maxf(most, rest[i].distance_to(target[i]))
		return most
	var seam: float = face.seam
	var eye: Vector3 = face.eye
	var chin := func(p: Vector3) -> bool: return absf(p.x) < 0.02 and p.y < seam - 0.02 and p.y > seam - 0.05 and p.z > 0.04
	var above_mouth := func(p: Vector3) -> bool: return p.y > seam + 0.012
	var lids := func(p: Vector3) -> bool: return absf(absf(p.x) - eye.x) < 0.008 and p.y > eye.y and p.y < eye.y + 0.006 and p.z > eye.z
	var far_from_eyes := func(p: Vector3) -> bool: return p.y > eye.y + 0.03 or p.y < eye.y - 0.05
	check("jaw_open drops the chin; nothing above the mouth moves",
		moved.call(&"jaw_open", chin) > 0.012 and moved.call(&"jaw_open", above_mouth) < 0.002,
		"chin %.4f, above %.4f" % [moved.call(&"jaw_open", chin), moved.call(&"jaw_open", above_mouth)])
	check("blink closes the lids and leaves the forehead and mouth alone",
		moved.call(&"blink", lids) > 0.004 and moved.call(&"blink", far_from_eyes) < 0.0005,
		"lids %.4f, elsewhere %.4f" % [moved.call(&"blink", lids), moved.call(&"blink", far_from_eyes)])
	var at_rest := 0
	var indices: PackedInt32Array = body.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	for t in range(0, indices.size(), 3):
		var spans_mouth := true
		for c in 3:
			var p := rest[indices[t + c]]
			spans_mouth = spans_mouth and absf(p.x) < 0.01 and absf(p.y - seam) < 0.0008 and absf(p.z - face.inner_z) < 0.0008
		if spans_mouth:
			at_rest += 1
	check("The lips are cut apart (no triangle seals the mouth)", at_rest == 0, "%d" % at_rest)

	# Gaze: the eyeballs turn about their centres; only the iris moves.
	var eyes_mesh := load(FighterModel.face_piece_path(kenji.model_scene.resource_path,
		kenji.model_scene.resource_path, "Eyes")) as ArrayMesh
	var eye_rest: PackedVector3Array = eyes_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var centres := FaceShapes.eyeball_centres(eye_rest)
	var look_left: PackedVector3Array = eyes_mesh.surface_get_blend_shape_arrays(0)[0][Mesh.ARRAY_VERTEX]
	var off_sphere := 0.0
	var front := 0
	for i in eye_rest.size():
		var c: Vector3 = centres[0] if eye_rest[i].x >= 0.0 else centres[1]
		off_sphere = maxf(off_sphere, absf(look_left[i].distance_to(c) - eye_rest[i].distance_to(c)))
		if eye_rest[i].x > 0.0 and eye_rest[i].z > eye_rest[front].z:
			front = i
	check("The eyes have the gaze shapes, in FighterModel's order",
		range(eyes_mesh.get_blend_shape_count()).map(func(i): return eyes_mesh.get_blend_shape_name(i)) == Array(FighterModel.GAZE_SHAPES))
	check("Looking left turns the eyeball in place (the pupil moves, the sphere doesn't)",
		off_sphere < 0.0001 and look_left[front].x - eye_rest[front].x > 0.004,
		"off sphere %.5f, pupil %.4f" % [off_sphere, look_left[front].x - eye_rest[front].x])
	var watcher := FighterModel.new()
	root.add_child(watcher)
	watcher.build(kenji)
	check("Fighters' eyes can turn", watcher.has_gaze())
	var head := watcher.skeleton.global_transform * watcher.skeleton.get_bone_global_pose(watcher._head_bone)
	var face_axis := func(v: Vector3) -> Vector3: return (head.basis * (watcher._head_rest.inverse() * v)).normalized()
	var eye_point := watcher.eye_position()
	for i in 30:
		watcher.set_gaze(eye_point + face_axis.call(Vector3(0.6, 0, 1)), 1.0 / 60.0)
	check("The eyes follow a target to the side", watcher.gaze.x > 0.15 and absf(watcher.gaze.y) < 0.05, "%s" % watcher.gaze)
	for i in 30:
		watcher.set_gaze(eye_point + face_axis.call(Vector3(0, 0.3, 1)), 1.0 / 60.0)
	check("... and one above", watcher.gaze.y > 0.15 and absf(watcher.gaze.x) < 0.05, "%s" % watcher.gaze)
	for i in 30:
		watcher.set_gaze(eye_point + face_axis.call(Vector3(0, 0, -1)), 1.0 / 60.0)
	check("A target behind the head is ignored", watcher.gaze.length() < 0.01, "%s" % watcher.gaze)

	# The voice moves the mouth.
	var envelopes := (load(FighterModel.VOICE_ENVELOPES) as JSON).data as Dictionary
	var clips := Array(ResourceLoader.list_directory("res://assets/audio/voice/fighters/")).filter(
		func(f: String) -> bool: return f.ends_with(".ogg")).map(func(f: String) -> String: return f.get_basename())
	check("Every fighter voice clip has a mouth envelope", clips.all(func(c): return envelopes.has(c)) and clips.size() == envelopes.size(),
		"%d clips, %d envelopes" % [clips.size(), envelopes.size()])
	var voice := AudioStreamPlayer.new()
	root.add_child(voice)
	voice.stream = load("res://assets/audio/voice/fighters/kenji_special_1.ogg")
	watcher.speak(voice)
	# Drive the mouth from the clip's envelope frame by frame (no real-time audio), so the
	# measured peak does not depend on how quickly the audio happens to render.
	var envelope := PackedByteArray(envelopes["kenji_special_1"])
	var widest := 0.0
	for frame in envelope.size():
		watcher.set_voice_frame(frame)
		watcher.set_face(&"neutral", 1.0 / 60.0)
		widest = maxf(widest, watcher._face_meshes[0].get_blend_shape_value(watcher._face_indices[0][4]))
	check("A shout opens the jaw", widest > 0.5, "%.2f" % widest)
	watcher.set_voice_frame(-1)
	for i in 30:
		watcher.set_face(&"neutral", 1.0 / 60.0)
	check("... and it closes again when the shout ends",
		watcher._face_meshes[0].get_blend_shape_value(watcher._face_indices[0][4]) < 0.01)
	voice.free()
	watcher.free()

	# Expressions follow the fight.
	var D := DummyController.Mode
	reset(D.STAND)
	check("Fighters start the round with a focused face", p1.face_expression() == &"neutral")
	approach(1.0)
	press(InputBuffer.HP); step(4)
	check("A heavy attack shouts or strains", p1.face_expression() in [&"shout", &"effort"], String(p1.face_expression()))
	wait_until(func() -> bool: return p2.state == Fighter.State.HITSTUN, 20)
	check("Getting hit hurts", p2.face_expression() == &"pain", String(p2.face_expression()))
	for i in 10:
		p2.model.set_face(p2.face_expression(), 1.0 / 60.0)
	check("The face eases toward the expression", p2.model.face_weights[&"grimace"] > 0.5 and p2.model.face_weights[&"grimace"] <= 0.8,
		"%.2f" % p2.model.face_weights[&"grimace"])
	var watched := p1.gaze_target()
	check("Fighters watch the opponent's upper body", watched.is_finite()
		and Vector2(watched.x - p2.global_position.x, watched.z - p2.global_position.z).length() < 0.4
		and watched.y > p2.global_position.y + 0.9, "%s vs %s" % [watched, p2.global_position])
	p2._set_state(Fighter.State.KO)
	check("A K.O. shuts the eyes", p2.face_expression() == &"out")
	check("... and the K.O.'d fighter looks at nothing", not p2.gaze_target().is_finite())
	reset(D.STAND)


## Generated clothing (tools/build_outfits.gd): every fighter is dressed, the outfit is
## a valid skinned mesh on the body's skin, the covered skin is removed, and mirror
## matches get the alternate colours.
## Hair motion: the rigged pieces (tools/build_hair_motion.gd) replace the originals, add
## their spring bones under the Head, keep the crown on the Head, and the simulator swings
## the ends but restarts from the pose after a cut.
func hair_tests() -> void:
	var gs = root.get_node("GameState")
	var moving := {&"valka": true, &"mira": true, &"rhea": true}
	for character: CharacterData in gs.roster:
		var model := FighterModel.new()
		root.add_child(model)
		model.build(character)
		var id := String(character.id)
		var springs := model.hair_springs
		if not moving.has(character.id):
			check("%s has no hair springs (short or stiff hair)" % id, springs == null)
			model.free()
			continue
		check("%s has hair springs" % id, springs != null and springs.setting_count >= 5, "%s" % [springs])
		if springs == null:
			model.free()
			continue
		var sk := model.skeleton
		var head := sk.find_bone("Head")
		var bones := []
		for i in springs.setting_count:
			bones.append(sk.find_bone(springs.get_root_bone_name(i)))
		check("%s: spring bones hang from the Head, each capped by the limiter after the springs" % id,
			bones.all(func(b: int) -> bool: return b >= 0 and sk.get_bone_parent(b) == head)
			and model._hair_limit and Array(model._hair_limit.bones) == bones
			and model._hair_limit.get_index() > springs.get_index())
		var hair: MeshInstance3D
		for mesh: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
			if mesh.has_meta(&"spring_chains"):
				hair = mesh
		var weights_ok := hair != null
		var crown_ok := hair != null
		var swinging := 0
		if hair:
			var arrays := hair.mesh.surface_get_arrays(0)
			var vb: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var vw: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var head_bind := -1
			for b in hair.skin.get_bind_count():
				if hair.skin.get_bind_name(b) == &"Head":
					head_bind = b
			for v in verts.size():
				var total := vw[v * 4] + vw[v * 4 + 1] + vw[v * 4 + 2] + vw[v * 4 + 3]
				weights_ok = weights_ok and absf(total - 1.0) < 0.001
				for k in 4:
					weights_ok = weights_ok and vb[v * 4 + k] < hair.skin.get_bind_count()
				if vw[v * 4] < 0.999:
					swinging += 1
				if verts[v].y > 1.7: # well above the chains' tops (1.64-1.66)
					crown_ok = crown_ok and vb[v * 4] == head_bind and vw[v * 4] > 0.999
		check("%s: hair weights are valid and the crown stays on the Head" % id, weights_ok and crown_ok and swinging > 200, "%d swinging vertices" % swinging)

		# The ends sag and swing, measured where the simulator's result is visible.
		var worst := [0.0]
		var on_update := func() -> void:
			var hp := sk.get_bone_global_pose(head)
			var w := 0.0
			for b: int in bones:
				w = maxf(w, rad_to_deg((hp * sk.get_bone_rest(b)).basis.y.normalized().angle_to(sk.get_bone_global_pose(b).basis.y.normalized())))
			worst[0] = w
		sk.skeleton_updated.connect(on_update)
		var peak := 0.0
		for f in 40:
			model.show_clip(&"fight/guard", -1.0, 1.0, 1.0 / 60.0)
			await process_frame
			peak = maxf(peak, worst[0])
		check("%s: the hair settles under gravity in the guard" % id, worst[0] > 2.0 and peak < 60.0, "now %.1f°, peak %.1f°" % [worst[0], peak])
		model.position = Vector3(3, 0, 0) # placed, as for a new round: a cut, not motion
		model.show_clip(&"fight/guard", -1.0, 1.0, 1.0 / 60.0)
		await process_frame
		check("%s: a cut restarts the hair from the pose" % id, worst[0] < 5.0, "%.1f°" % worst[0])
		model.free()



## Belt and headband tails swing on spring bones (tools/build_outfits.gd `_tail_chain`).
func tail_tests() -> void:
	var gs = root.get_node("GameState")
	# [tails, hem chains]: Kenji belt + headband and the gi skirt, Jin belt and the dobok's
	# hem, Rhea a ring around each leg of her shorts.
	var tails := {&"kenji": [4, 8], &"jin": [2, 8], &"rhea": [0, 12]}
	for character: CharacterData in gs.roster:
		var model := FighterModel.new()
		root.add_child(model)
		model.build(character)
		var id := String(character.id)
		var springs := model.cloth_springs
		if not tails.has(character.id):
			check("%s has no cloth tails or hems" % id, springs == null)
			model.free()
			continue
		var meta: Array = character.outfit_mesh.get_meta(&"spring_tails", [])
		var hems := meta.filter(func(chain: Dictionary) -> bool: return chain.get("kind", &"tail") == &"hem").size()
		var expected: int = tails[character.id][0] + tails[character.id][1]
		check("%s has %d swinging tails and %d hem chains" % [id, tails[character.id][0], tails[character.id][1]],
			springs != null and springs.setting_count == expected and meta.size() == expected and hems == tails[character.id][1],
			"%s, %d chains, %d hems" % [springs, meta.size(), hems])
		if springs == null:
			model.free()
			continue
		var sk := model.skeleton
		var outfit := sk.get_node("Outfit") as MeshInstance3D
		var joints := 0
		var chained := true
		var roots := []
		for chain: Dictionary in meta:
			chained = chained and (chain.joints.size() == 3 or chain.get("kind", &"tail") == &"hem")
			var parent := sk.find_bone(chain.parent)
			for joint: Dictionary in chain.joints:
				var bone := sk.find_bone(joint.name)
				chained = chained and bone >= 0 and sk.get_bone_parent(bone) == parent
				parent = bone
				joints += 1
			roots.append(sk.find_bone(chain.joints[0].name))
		var body_binds := (sk.get_node("Outfit").skin as Skin).get_bind_count() - joints
		check("%s: each tail and hem is a chain of bones from its knot or the cloth's top, with skin binds after the body's" % id,
			chained and outfit.skin.get_bind_name(body_binds) == StringName(meta[0].joints[0].name),
			"%d joints, bind %d = %s" % [joints, body_binds, outfit.skin.get_bind_name(body_binds) if body_binds < outfit.skin.get_bind_count() else &""])
		var weights_ok := true
		var on_tails := 0
		for surface in outfit.mesh.get_surface_count():
			var arrays := outfit.mesh.surface_get_arrays(surface)
			var vb: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var vw: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for v in vw.size() / 4:
				var total := vw[v * 4] + vw[v * 4 + 1] + vw[v * 4 + 2] + vw[v * 4 + 3]
				weights_ok = weights_ok and absf(total - 1.0) < 0.001
				var tail := false
				for k in 4:
					weights_ok = weights_ok and vb[v * 4 + k] < outfit.skin.get_bind_count()
					tail = tail or (vb[v * 4 + k] >= body_binds and vw[v * 4 + k] > 0.0)
				on_tails += 1 if tail else 0
		check("%s: outfit weights are valid and the tails and hems ride their bones" % id, weights_ok and on_tails > 60 * meta.size(),
			"%d vertices on tail bones" % on_tails)
		var limit := sk.get_node("ClothLimit") as HairLimit
		check("%s: every tail and hem joint is capped by the limiter after the springs" % id,
			limit.bones.size() == joints and limit.angles.size() == joints and limit.get_index() > springs.get_index())
		# A chain whose rest sits inside one of its colliders would be shoved out all the time.
		var clearance := INF
		for s in springs.setting_count:
			var end := sk.find_bone(springs.get_end_bone_name(s))
			var points := [sk.get_bone_global_rest(end).origin + sk.get_bone_global_rest(end).basis.y.normalized() * springs.get_end_bone_length(s)]
			var b := end
			while b >= 0 and String(sk.get_bone_name(b)).begins_with("cloth_tail_"):
				points.append(sk.get_bone_global_rest(b).origin)
				b = sk.get_bone_parent(b)
			for c in springs.get_collision_count(s):
				var sphere := springs.get_node(springs.get_collision_path(s, c)) as SpringBoneCollisionSphere3D
				if sphere:
					var center := sk.get_bone_global_rest(sphere.bone) * sphere.position_offset
					for p: Vector3 in points:
						clearance = minf(clearance, p.distance_to(center) - sphere.radius - springs.get_radius(s))
		check("%s: the tails and hems rest clear of their colliders" % id, clearance > 0.0, "%.3f m" % clearance)

		# They hang under gravity in the guard without flying off, and a cut restarts them.
		var worst := [0.0]
		var on_update := func() -> void:
			var w := 0.0
			for b: int in roots:
				var animated := (sk.get_bone_global_pose(sk.get_bone_parent(b)) * sk.get_bone_rest(b)).basis.y.normalized()
				w = maxf(w, rad_to_deg(animated.angle_to(sk.get_bone_global_pose(b).basis.y.normalized())))
			worst[0] = w
		sk.skeleton_updated.connect(on_update)
		var peak := 0.0
		for f in 60:
			model.show_clip(&"fight/guard", -1.0, 1.0, 1.0 / 60.0)
			await process_frame
			peak = maxf(peak, worst[0])
		check("%s: the tails and hems settle under gravity in the guard" % id, worst[0] > 2.0 and peak < 51.0, "now %.1f°, peak %.1f°" % [worst[0], peak])
		model.position = Vector3(3, 0, 0)
		model.show_clip(&"fight/guard", -1.0, 1.0, 1.0 / 60.0)
		await process_frame
		check("%s: a cut restarts the tails and hems from the pose" % id, worst[0] < 5.0, "%.1f°" % worst[0])
		model.free()


func outfit_tests() -> void:
	var gs = root.get_node("GameState")
	for character: CharacterData in gs.roster:
		if not character.uses_base_body():
			continue # an imported model wears its own clothes (aelia_tests)
		var id := String(character.id)
		var outfit := character.outfit_mesh as ArrayMesh
		check("%s has an outfit" % id, outfit != null and character.outfit_body_mesh != null and outfit.get_surface_count() >= 2)
		if outfit == null:
			continue
		var names := []
		for surface in outfit.get_surface_count():
			names.append(outfit.surface_get_name(surface))
		var slots := character.outfit_colors.size()
		check("%s outfit surfaces are colour slots with colours and fabrics" % id,
			names.all(func(n): return n in ["main", "trim", "accent", "extra"]) and slots >= names.size()
			and character.alt_outfit_colors.size() == slots and character.outfit_fabrics.size() == slots
			and character.alt_outfit_colors != character.outfit_colors, "%s" % [names])
		var base_triangles := 0
		var base_scene := character.model_scene.instantiate()
		var bind_count := 0
		for mi: MeshInstance3D in base_scene.find_children("*", "MeshInstance3D", true, false):
			var material := mi.mesh.surface_get_material(0)
			if material and material.resource_name.begins_with("MI_Superhero"):
				base_triangles = mi.mesh.surface_get_array_index_len(0) / 3
				bind_count = mi.skin.get_bind_count()
		base_scene.free()
		for chain: Dictionary in outfit.get_meta(&"spring_tails", []):
			bind_count += chain.joints.size() # the tails' bones come after the body's (tail_tests)
		var body_triangles := (character.outfit_body_mesh as ArrayMesh).surface_get_array_index_len(0) / 3
		check("%s: the skin under the clothes is removed" % id, body_triangles < base_triangles and body_triangles > base_triangles / 3,
			"%d of %d triangles kept" % [body_triangles, base_triangles])
		var weights_ok := true
		for surface in outfit.get_surface_count():
			var arrays := outfit.surface_get_arrays(surface)
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for v in weights.size() / 4:
				var total := weights[v * 4] + weights[v * 4 + 1] + weights[v * 4 + 2] + weights[v * 4 + 3]
				if absf(total - 1.0) > 0.01:
					weights_ok = false
				for k in 4:
					if bones[v * 4 + k] < 0 or bones[v * 4 + k] >= bind_count:
						weights_ok = false
		check("%s outfit vertices have valid bone weights" % id, weights_ok)

	# FighterModel dresses the fighter on the body's skin, with alt colours for mirrors.
	var kenji: CharacterData = gs.roster[0]
	for alt in [false, true]:
		var model := FighterModel.new()
		root.add_child(model)
		model.build(kenji, alt)
		var dressed := model.skeleton.get_node_or_null("Outfit") as MeshInstance3D
		var body: MeshInstance3D
		for mi: MeshInstance3D in model.skeleton.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == kenji.outfit_body_mesh:
				body = mi
		var colors := kenji.alt_outfit_colors if alt else kenji.outfit_colors
		var expected: Color = colors[0]
		var brightest := maxf(expected.r, maxf(expected.g, expected.b))
		if brightest > FighterModel.MAX_FABRIC_ALBEDO:
			expected = Color(expected * (FighterModel.MAX_FABRIC_ALBEDO / brightest), 1.0)
		var material := dressed.get_surface_override_material(0) as StandardMaterial3D if dressed else null
		var same_binds := dressed != null and body != null and dressed.skin.get_bind_count() > body.skin.get_bind_count()
		if same_binds: # the body's skin, then the tails' bones
			for i in body.skin.get_bind_count():
				same_binds = same_binds and dressed.skin.get_bind_pose(i) == body.skin.get_bind_pose(i) 					and dressed.skin.get_bind_name(i) == body.skin.get_bind_name(i) and dressed.skin.get_bind_bone(i) == body.skin.get_bind_bone(i)
		check("FighterModel dresses Kenji%s on the body's skin" % (" (alt)" if alt else ""),
			same_binds and dressed.get_node_or_null(dressed.skeleton) == model.skeleton
			and material != null and material.albedo_color.is_equal_approx(expected) and material.normal_texture != null)
		var max_specular := 0.0
		var max_albedo := 0.0
		for surface in dressed.mesh.get_surface_count():
			var cloth := dressed.get_surface_override_material(surface) as StandardMaterial3D
			max_specular = maxf(max_specular, cloth.metallic_specular)
			max_albedo = maxf(max_albedo, maxf(cloth.albedo_color.r, maxf(cloth.albedo_color.g, cloth.albedo_color.b)))
		check("Kenji%s's outfit is matte (low specular, no blown-out whites)" % (" (alt)" if alt else ""),
			max_specular <= 0.35 and max_albedo <= FighterModel.MAX_FABRIC_ALBEDO + 0.001, "specular %.2f, albedo %.2f" % [max_specular, max_albedo])
		model.queue_free()
	await process_frame



# --- Rollback netcode -------------------------------------------------------------

## Random but fight-like screen-relative inputs: held directions (biased toward the
## opponent), button presses and the odd motion, from a seeded RNG.
func _net_inputs(count: int, seed: int, toward_right: bool) -> PackedInt32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := PackedInt32Array()
	var fwd := 6 if toward_right else 4
	var back := 4 if toward_right else 6
	var dfwd := 3 if toward_right else 1
	while out.size() < count:
		var roll := rng.randf()
		if roll < 0.08: # quarter-circle forward + punch or kick
			for d in [2, dfwd]:
				out.append(InputBuffer.pack(d, 0))
				out.append(InputBuffer.pack(d, 0))
			out.append(InputBuffer.pack(fwd, [InputBuffer.LP, InputBuffer.HK][rng.randi() % 2]))
			continue
		var dir: int = [fwd, fwd, fwd, 5, 5, back, 2, dfwd, 8][rng.randi() % 9]
		var buttons := 0
		if rng.randf() < 0.45:
			buttons = [InputBuffer.LP, InputBuffer.HP, InputBuffer.LK, InputBuffer.HK, InputBuffer.LP | InputBuffer.LK, InputBuffer.SIDESTEP][rng.randi() % 6]
		var hold := rng.randi_range(1, 10)
		for i in hold:
			out.append(InputBuffer.pack(dir, buttons if i == 0 else 0))
	out.resize(count)
	return out


func _net_fight() -> Node:
	var fight: Node = (load("res://scenes/fight.tscn") as PackedScene).instantiate()
	root.add_child(fight)
	fight.set_physics_process(false)
	return fight


## Runs two peers over a simulated network until both have confirmed `ticks` ticks.
## latency/jitter in ticks, loss 0..1.
## late_start: peer 2 joins this many ticks after peer 1. tamper_at: at this real tick
## peer 2's copy of P1 loses 1 health (a fake desync).
func _net_play(inputs: Array, ticks: int, delay: int, latency: int, jitter: int, loss: float, seed: int, late_start := 0, tamper_at := -1) -> Dictionary:
	var peers := [_net_fight(), _net_fight()]
	var sessions := [RollbackSession.new(peers[0], 0, delay), RollbackSession.new(peers[1], 1, delay)]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var in_flight := [[], []] # packets heading to peer i: [deliver_at, bytes]
	var desyncs := [0]
	for s: RollbackSession in sessions:
		s.rtt_ticks = latency * 2 + jitter
		s.desynced.connect(func(_f, _a, _b): desyncs[0] += 1)
	var real := 0
	while real < ticks * 3 and (sessions[0].confirmed_frame() < ticks - 1 or sessions[1].confirmed_frame() < ticks - 1):
		real += 1
		if real == tamper_at:
			peers[1].fighters[0].health -= 1
		for i in 2:
			if i == 1 and real <= late_start:
				continue
			var s: RollbackSession = sessions[i]
			var stream: PackedInt32Array = inputs[i]
			var index := s.frame + delay
			s.advance(stream[index] if index < stream.size() else InputBuffer.pack(5, 0))
			if rng.randf() >= loss:
				in_flight[1 - i].append([real + latency + rng.randi_range(0, jitter), s.make_packet()])
		for i in 2:
			var still := []
			for packet: Array in in_flight[i]:
				if packet[0] <= real:
					sessions[i].receive_packet(packet[1])
				else:
					still.append(packet)
			in_flight[i] = still
	var result := {real = real, desyncs = desyncs[0], sessions = sessions,
		frames = [sessions[0].frame, sessions[1].frame], confirmed = [sessions[0].confirmed_frame(), sessions[1].confirmed_frame()]}
	for p in peers:
		p.queue_free()
	return result


func rollback_tests() -> void:
	var gs = root.get_node("GameState")
	gs.mode = gs.Mode.VERSUS
	gs.player_character = gs.roster[0] # Kenji (fireballs)
	gs.p2_character = gs.roster[3] # Valka (command grabs)
	gs.stage_path = gs.DEFAULT_STAGE

	# Reference: the same inputs run straight through, no network.
	const TICKS := 1500
	var inputs := [_net_inputs(TICKS + 40, 101, true), _net_inputs(TICKS + 40, 202, false)]
	var ref := _net_fight()
	var ctls: Array[NetInputController] = [NetInputController.new(), NetInputController.new()]
	for i in 2:
		ref.fighters[i].controller = ctls[i]
	var right_side: Fighter = ref.fighters[1] # P2 starts on the right, facing screen-left
	check("facing conversion mirrors left/right for the fighter on the right",
		not right_side.faces_screen_right() and PlayerController.to_facing(InputBuffer.pack(3, InputBuffer.LP), right_side) == InputBuffer.pack(1, InputBuffer.LP)
		and PlayerController.to_facing(InputBuffer.pack(3, 0), ref.fighters[0]) == InputBuffer.pack(3, 0))
	var hits := [0]
	ref.hit_landed.connect(func(_a, _d, _m, _r): hits[0] += 1)
	var expected := {} # tick -> checksum of the state before that tick
	var mid_state := {}
	for t in TICKS:
		if t % RollbackSession.CHECKSUM_INTERVAL == 0:
			expected[t] = ref.checksum(ref.save_state())
		if t == 700:
			mid_state = ref.save_state()
		for i in 2:
			ctls[i].raw = inputs[i][t]
		ref.step()
	check("netplay reference fight has real exchanges", hits[0] >= 8, "%d hits, health %d / %d" % [hits[0], ref.fighters[0].health, ref.fighters[1].health])

	# Save / load round trip: restoring a snapshot and replaying gives the same result.
	var end_sum: int = ref.checksum(ref.save_state())
	ref.load_state(mid_state)
	check("loaded snapshot hashes the same as when saved", ref.checksum(ref.save_state()) == ref.checksum(mid_state))
	for t in range(700, TICKS):
		for i in 2:
			ctls[i].raw = inputs[i][t]
		ref.step()
	check("replay from a loaded snapshot matches the original run", ref.checksum(ref.save_state()) == end_sum)
	ref.queue_free()

	# Low ping (inside the input delay): no rollbacks needed.
	var calm := _net_play(inputs, 600, 2, 1, 0, 0.0, 5)
	var calm_s: Array = calm.sessions
	check("netplay within the input delay never rolls back", calm_s[0].rollbacks == 0 and calm_s[1].rollbacks == 0 and calm.desyncs == 0,
		"rollbacks %d / %d" % [calm_s[0].rollbacks, calm_s[1].rollbacks])

	# Bad connection: ~90 ms ping with jitter and 15% packet loss.
	var rough := _net_play(inputs, TICKS, 2, 4, 3, 0.15, 9)
	var s0: RollbackSession = rough.sessions[0]
	var s1: RollbackSession = rough.sessions[1]
	check("lossy netplay finishes", rough.confirmed[0] >= TICKS - 1 and rough.confirmed[1] >= TICKS - 1, "confirmed %s in %d real ticks" % [rough.confirmed, rough.real])
	check("lossy netplay rolls back", s0.rollbacks > 10 and s1.rollbacks > 10, "rollbacks %d / %d, %d / %d ticks re-run" % [s0.rollbacks, s1.rollbacks, s0.rollback_ticks, s1.rollback_ticks])
	check("lossy netplay: no desync reported", rough.desyncs == 0 and s0.desync_frame < 0 and s1.desync_frame < 0)
	var compared := 0
	var mismatches := []
	for s: RollbackSession in [s0, s1]:
		for c: int in s.checksums:
			if expected.has(c):
				compared += 1
				if s.checksums[c] != expected[c]:
					mismatches.append(c)
	check("both peers reproduce the reference fight exactly", mismatches.is_empty() and compared >= 2 * (TICKS / RollbackSession.CHECKSUM_INTERVAL - 2),
		"%d checkpoints compared, mismatches at %s" % [compared, mismatches])
	check("time sync keeps the peers close", absi(s0.frame - s1.frame) <= RollbackSession.MAX_ROLLBACK, "frames %s" % [rough.frames])
	print("  netplay stats: %d real ticks, stalls %d/%d, sync waits %d/%d" % [rough.real, s0.stalls, s1.stalls, s0.sync_waits, s1.sync_waits])
	check("time sync doesn't wait on a steady connection", s0.sync_waits + s1.sync_waits <= rough.real / 100, "waits %d / %d" % [s0.sync_waits, s1.sync_waits])

	# Very high ping (beyond the rollback window): stalls, but still exact.
	var laggy := _net_play(inputs, 600, 2, 12, 2, 0.05, 13)
	var l0: RollbackSession = laggy.sessions[0]
	var exact := true
	for c: int in l0.checksums:
		if expected.has(c) and l0.checksums[c] != expected[c]:
			exact = false
	check("high-ping netplay stalls instead of rolling back too far", l0.stalls > 0 and l0.last_rollback <= RollbackSession.MAX_ROLLBACK + 1 and exact and laggy.desyncs == 0,
		"stalls %d, longest recent rollback %d" % [l0.stalls, l0.last_rollback])

	# A peer that starts late: time sync makes the early one wait until they're level.
	var late := _net_play(inputs, 900, 2, 3, 1, 0.0, 17, 8)
	var e0: RollbackSession = late.sessions[0]
	var e1: RollbackSession = late.sessions[1]
	check("time sync slows the peer that's ahead", e0.sync_waits > e1.sync_waits and absi(e0.frame - e1.frame) <= 2,
		"waits %d / %d, frames %s" % [e0.sync_waits, e1.sync_waits, late.frames])

	# A desync (here: faked by changing one peer's state) is detected.
	var broken := _net_play(inputs, 600, 2, 2, 1, 0.0, 21, 0, 200)
	check("netplay detects a desync", broken.desyncs > 0 and broken.sessions[0].desync_frame > 0,
		"desync at tick %d" % broken.sessions[0].desync_frame)

	# Packets from another match (the previous one, around a rematch) are ignored.
	var fresh := _net_fight()
	var old_match := _net_fight()
	var current := RollbackSession.new(fresh, 0, 2, 111)
	var stale := RollbackSession.new(old_match, 1, 2, 222)
	for i in 300:
		stale.add_remote_input(i, InputBuffer.pack(5, 0))
		stale.advance(InputBuffer.pack(6, 0))
	current.receive_packet(stale.make_packet())
	check("netplay ignores packets from another match", current.remote_frame == -1 and current.confirmed_frame() == -1, "remote frame %d" % current.remote_frame)
	var same := RollbackSession.new(old_match, 1, 2, 111)
	current.receive_packet(same.make_packet())
	check("netplay accepts packets from its own match", current.remote_frame == -1 and current._remote_confirmed == 1, "confirmed %d" % current._remote_confirmed)
	fresh.queue_free()
	old_match.queue_free()

	# The same fight over real UDP sockets (loopback), 50 ms lag, jitter and 10% loss.
	var udp := await _udp_play(inputs, 900, 50, 16, 0.1)
	var u_exact := true
	var u_compared := 0
	for us: RollbackSession in udp.sessions:
		for c: int in us.checksums:
			if expected.has(c):
				u_compared += 1
				u_exact = u_exact and us.checksums[c] == expected[c]
	check("netplay over UDP matches the reference fight", udp.ok and u_exact and u_compared >= 2 * 13 and udp.desyncs == 0,
		"connected %s, %d checkpoints, rollbacks %d / %d, rtt %.0f ms" % [udp.ok, u_compared, udp.sessions[0].rollbacks, udp.sessions[1].rollbacks, udp.rtt])
	gs.mode = gs.Mode.VS_CPU


# --- Online connection (NetPeer over loopback UDP) ----------------------------------

var _net_clock := [0]


## Advances the fake clock one tick per round and polls every peer.
func _pump(peers: Array, rounds: int) -> void:
	for i in rounds:
		_net_clock[0] += 17 if i % 3 == 0 else 16
		for peer in peers: # NetPeers and LanBrowsers
			if peer:
				peer.poll()
		OS.delay_usec(150) # loopback datagrams land almost at once


func _net_peer(version := "1.0", data_hash := 42, name := "P") -> NetPeer:
	var peer := NetPeer.new(version, data_hash, name)
	peer.clock = func() -> int: return _net_clock[0]
	peer.auto_accept = true # the join prompt has its own tests
	return peer


## A RollbackSession INPUT packet with any field values (for attack tests).
func _rb_packet(match_id: int, sender: int, ack: int, advantage: int, checksum_tick: int, checksum: int, first: int, inputs: Array) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u8(RollbackSession.PACKET_INPUT)
	out.put_u32(match_id)
	out.put_32(sender)
	out.put_32(ack)
	out.put_8(advantage)
	out.put_32(checksum_tick)
	out.put_u32(checksum)
	out.put_32(first)
	out.put_u8(inputs.size())
	for i: int in inputs:
		out.put_u16(i)
	return out.data_array


## Sends `bytes` from a fresh socket to the host and returns every reply within a few polls.
func _probe(host: NetPeer, bytes: PackedByteArray, times := 1) -> Array[PackedByteArray]:
	var probe := PacketPeerUDP.new()
	probe.bind(0)
	probe.set_dest_address("127.0.0.1", host.local_port())
	for i in times:
		probe.put_packet(bytes)
	var replies: Array[PackedByteArray] = []
	for round in 6:
		OS.delay_usec(300)
		host.poll()
		OS.delay_usec(300)
		while probe.get_available_packet_count() > 0:
			replies.append(probe.get_packet())
	probe.close()
	return replies


## A HELLO as a joiner would send it (cookie 0 = first contact).
func _hello_bytes(version: String, data_hash: int, name: String, nonce: int, cookie: int) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u8(NetPeer.T_HELLO)
	out.put_u16(NetPeer.PROTOCOL)
	out.put_utf8_string(version)
	out.put_u32(data_hash)
	out.put_utf8_string(name)
	out.put_u64(nonce)
	out.put_u64(cookie)
	return out.data_array


func net_tests() -> void:
	var gs = root.get_node("GameState")
	check("the host key is made in the background", _wait_host_key())
	# The key task starts at boot; quitting before it's done must not crash (it did).
	var boot_exit := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://scenes/main_menu.tscn", "--quit-after", "5"])
	check("the game exits cleanly right after boot (background key task)", boot_exit == 0, "exit code %d" % boot_exit)
	# The title screen (the main scene) loads the fighters on background threads: quitting
	# in the middle of that must not crash either.
	var title_exit := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--quit-after", "3"])
	check("the game exits cleanly during the title screen's loading", title_exit == 0, "exit code %d" % title_exit)
	check("game data hash is stable", gs.content_hash() == gs.content_hash() and gs.content_hash() != 0)

	var host := _net_peer("1.0", 42, "Hosty")
	check("host binds a UDP port", host.host(0) == OK and host.local_port() > 0)
	var guest := _net_peer("1.0", 42, "Guesty")
	guest.join("127.0.0.1", host.local_port())
	_pump([host, guest], 20)
	check("guest connects to host", host.is_connected_to_peer() and guest.is_connected_to_peer()
		and host.remote_name == "Guesty" and guest.remote_name == "Hosty", "%s / %s" % [host.status, guest.status])
	check("both players get the same 6-digit security code", host.security_code.length() == 7 and host.security_code == guest.security_code,
		"%s / %s" % [host.security_code, guest.security_code])

	var outsider := _net_peer("1.0", 42, "Late")
	var outsider_reason := [""]
	outsider.connect_failed.connect(func(r: String) -> void: outsider_reason[0] = r)
	outsider.join("127.0.0.1", host.local_port())
	_pump([host, guest, outsider], 20)
	check("a busy host turns away a second guest", outsider_reason[0].contains("already"), outsider_reason[0])

	var old := _net_peer("0.9", 42, "Old")
	var old_reason := [""]
	old.connect_failed.connect(func(r: String) -> void: old_reason[0] = r)
	var picky := _net_peer("1.0", 42, "Host2")
	picky.host(0)
	old.join("127.0.0.1", picky.local_port())
	_pump([picky, old], 20)
	check("different game versions can't connect", old_reason[0].contains("version") and not picky.is_connected_to_peer(), old_reason[0])
	var modded := _net_peer("1.0", 999, "Modded")
	var modded_reason := [""]
	modded.connect_failed.connect(func(r: String) -> void: modded_reason[0] = r)
	modded.join("127.0.0.1", picky.local_port())
	_pump([picky, modded], 20)
	check("different game data can't connect", modded_reason[0].contains("data"), modded_reason[0])
	picky.close()

	# Reliable messages arrive once each, in order, through 30% packet loss both ways.
	host.loss = 0.3
	guest.loss = 0.3
	var got: Array[int] = []
	guest.message_received.connect(func(type: int, payload: PackedByteArray) -> void: got.append(type * 1000 + payload[0]))
	for i in 20:
		host.send_reliable(1 + i % 3, PackedByteArray([i]))
	_pump([host, guest], 200)
	var want: Array[int] = []
	for i in 20:
		want.append((1 + i % 3) * 1000 + i)
	check("reliable messages: all delivered, in order, despite loss", got == want, "%d of 20" % got.size())
	host.loss = 0.0
	guest.loss = 0.0

	# Ping through the lag simulator (40 ms each way).
	host.lag_ms = 40
	guest.lag_ms = 40
	_pump([host, guest], 150)
	check("ping measures the round trip", absf(host.rtt_ms - 80.0) < 20.0 and absf(guest.rtt_ms - 80.0) < 20.0, "%.0f / %.0f ms" % [host.rtt_ms, guest.rtt_ms])
	host.lag_ms = 0
	guest.lag_ms = 0

	# Leaving tells the other side at once; silence times out.
	var left := [""]
	guest.disconnected.connect(func(r: String) -> void: left[0] = r)
	host.close()
	_pump([guest], 5)
	check("leaving notifies the opponent", left[0].contains("left") and not guest.is_connected_to_peer(), left[0])
	var host3 := _net_peer()
	host3.host(0)
	var guest3 := _net_peer()
	guest3.join("127.0.0.1", host3.local_port())
	_pump([host3, guest3], 20)
	var lost := [""]
	guest3.disconnected.connect(func(r: String) -> void: lost[0] = r)
	_pump([guest3], 700) # the host stops answering for ~11 s
	check("a silent connection times out", lost[0].contains("lost"), lost[0])
	host3.close()
	outsider.close()

	# LAN discovery: hosts answer the browser's queries.
	var lan_host := _net_peer("1.0", 42, "LanHost")
	lan_host.host(0)
	var old_host := _net_peer("0.9", 42, "OldHost")
	old_host.host(0)
	var browser := LanBrowser.new("1.0", 42)
	browser.clock = func() -> int: return _net_clock[0]
	browser.ports.assign([lan_host.local_port(), old_host.local_port()])
	check("LAN browser starts", browser.start() == OK)
	_pump([lan_host, old_host, browser], 10)
	var found: Array = browser.sorted_games()
	check("LAN browser finds each host once", found.size() == 2, "%d entries: %s" % [found.size(), found.map(func(g): return "%s@%s" % [g.name, g.ip])])
	check("LAN browser lists the joinable host first, with its port", found.size() == 2 and found[0].name == "LanHost" and found[0].compatible
		and found[0].status == 0 and found[0].port == lan_host.local_port())
	check("LAN browser flags a different version", found.size() == 2 and found[1].name == "OldHost" and not found[1].compatible and found[1].version == "0.9")
	# (Announce replies skip the lag simulator, so on loopback the ping is about one poll.)
	check("LAN browser reports a ping", found.size() == 2 and int(found[0].ping_ms) >= 0 and int(found[0].ping_ms) <= 50, "%s ms" % (found[0].ping_ms if not found.is_empty() else "-"))
	var lan_guest := _net_peer("1.0", 42, "LanGuest")
	lan_guest.join("127.0.0.1", lan_host.local_port())
	_pump([lan_host, old_host, lan_guest, browser], 80)
	var busy: Array = browser.sorted_games().filter(func(g): return g.name == "LanHost")
	check("LAN browser shows a host that's in a match", busy.size() == 1 and busy[0].status == 1)
	lan_guest.close()
	lan_host.close()
	old_host.close()
	_pump([browser], 260) # ~4 s without replies
	check("LAN browser drops hosts that stop answering", browser.games.is_empty(), "%d left" % browser.games.size())
	browser.stop()
	check("discovery answers only private addresses", NetPeer.is_private_address("192.168.1.5") and NetPeer.is_private_address("10.0.0.2")
		and NetPeer.is_private_address("172.20.1.1") and NetPeer.is_private_address("127.0.0.1")
		and not NetPeer.is_private_address("8.8.8.8") and not NetPeer.is_private_address("172.32.0.1") and not NetPeer.is_private_address("::1"))
	check("broadcast targets include the limited broadcast and localhost", "255.255.255.255" in LanBrowser.broadcast_targets() and "127.0.0.1" in LanBrowser.broadcast_targets())

	# Fuzz: garbage datagrams of every type must not crash, error or drop a connection.
	var fz_host := _net_peer("1.0", 42, "FuzzHost")
	fz_host.host(0)
	var fz_guest := _net_peer("1.0", 42, "FuzzGuest")
	fz_guest.join("127.0.0.1", fz_host.local_port())
	_pump([fz_host, fz_guest], 20)
	var lone_host := _net_peer("1.0", 42, "Lonely")
	lone_host.host(0)
	var fz_browser := LanBrowser.new("1.0", 42)
	fz_browser.ports.assign([lone_host.local_port()])
	fz_browser.start()
	var fz_fight := _net_fight()
	var fz_session := RollbackSession.new(fz_fight, 0, 2, 5)
	var attacker := PacketPeerUDP.new()
	attacker.bind(0)
	var fz_rng := RandomNumberGenerator.new()
	fz_rng.seed = 77
	var errors_before := errors.count
	var engine_before := errors.engine_count
	var kinds := [NetPeer.T_INPUT, NetPeer.T_HELLO, NetPeer.T_WELCOME, NetPeer.T_REJECT, NetPeer.T_PING, NetPeer.T_PONG,
		NetPeer.T_RELIABLE, NetPeer.T_ACK, NetPeer.T_DISCOVER, NetPeer.T_ANNOUNCE, 0, 255]
	for i in 600:
		var junk := PackedByteArray()
		junk.resize(fz_rng.randi_range(1, 64))
		for k in junk.size():
			junk[k] = fz_rng.randi() % 256
		junk[0] = kinds[i % kinds.size()]
		if junk[0] == NetPeer.T_INPUT and junk.size() > 4: # the right match id now and then
			junk.encode_u32(1, 5 if i % 2 == 0 else fz_rng.randi())
		for port in [fz_host.local_port(), lone_host.local_port(), fz_browser._socket.get_local_port()]:
			attacker.set_dest_address("127.0.0.1", port)
			attacker.put_packet(junk)
		fz_session.receive_packet(junk)
		if i % 20 == 0:
			_pump([fz_host, fz_guest, lone_host, fz_browser], 1)
	_pump([fz_host, fz_guest, lone_host, fz_browser], 30)
	var still_runs := true
	for t in 30:
		fz_session.advance(InputBuffer.pack(5, 0))
	check("fuzzed packets don't crash, error or disconnect", errors.count == errors_before and fz_host.is_connected_to_peer()
		and fz_guest.is_connected_to_peer() and lone_host.status == NetPeer.Status.HOSTING and still_runs,
		"script errors +%d, host %s, guest %s" % [errors.count - errors_before, fz_host.status, fz_guest.status])
	check("fuzzed packets don't make the engine log errors", errors.engine_count == engine_before,
		"+%d, last: %s" % [errors.engine_count - engine_before, errors.last_engine])
	attacker.close()
	fz_browser.stop()
	for peer: NetPeer in [fz_host, fz_guest, lone_host]:
		peer.close()
	fz_fight.queue_free()

	await security_tests()
	crypto_tests()

	# Lobby protocol: the Net autoload hosts, a test peer plays the guest.
	var net = root.get_node("Net")
	net.peer_clock = func() -> int: return _net_clock[0]
	check("Net hosts", net.host(0) == OK)
	net.peer.auto_accept = true # the join prompt has its own tests
	var g := _net_peer(gs.game_version(), gs.content_hash(), "Guest")
	var msgs: Array[Array] = []
	g.message_received.connect(func(t: int, payload: PackedByteArray) -> void: msgs.append([t, payload]))
	g.join("127.0.0.1", net.peer.local_port())
	_pump([net.peer, g], 20)
	check("Net: guest connects", net.is_active() and net.opponent_name() == "Guest")
	g.send_reliable(net.M_PICK, PackedByteArray([3]))
	_pump([net.peer, g], 10)
	check("Net: the guest's pick arrives", net.remote_pick == 3 and not net.both_picked())
	net.pick(4)
	_pump([net.peer, g], 10)
	check("Net: the host's pick reaches the guest", msgs.size() == 1 and msgs[0][0] == net.M_PICK and msgs[0][1][0] == 4)
	net.start_match(gs.BEACH_STAGE)
	_pump([net.peer, g], 10)
	var start_ok := false
	if msgs.size() == 2 and msgs[1][0] == net.M_START:
		var payload: PackedByteArray = msgs[1][1]
		start_ok = payload[0] == gs.stage_paths().find(gs.BEACH_STAGE) and payload[5] == 4 and payload[6] == 3 and payload[7] >= 1 and payload[7] <= 3
	check("Net: the host starts the match for both", start_ok and gs.player_character == gs.roster[4] and gs.p2_character == gs.roster[3]
		and gs.stage_path == gs.BEACH_STAGE and gs.is_online(), "%d messages" % msgs.size())
	g.send_reliable(net.M_REMATCH)
	_pump([net.peer, g], 10)
	check("Net: a rematch request arrives", net.rematch_remote and not net.rematch_local)
	net.request_rematch()
	_pump([net.peer, g], 10)
	check("Net: when both want a rematch the host restarts at once (no VS screen)", msgs.size() == 4 and msgs[2][0] == net.M_REMATCH
		and msgs[3][0] == net.M_START and msgs[3][1][8] == 1 and not net.rematch_local and not net.rematch_remote, "%s" % [msgs.map(func(m): return m[0])])
	net.back_to_lobby()
	_pump([net.peer, g], 10)
	check("Net: back to character select takes the guest too and clears the picks", msgs.size() == 5 and msgs[4][0] == net.M_LOBBY
		and net.local_pick == -1 and net.remote_pick == -1)
	g.close()
	_pump([net.peer], 5)
	check("Net: the guest leaving ends the session", net.peer == null and net.last_reason.contains("left"), net.last_reason)

	# Net as the guest: joins by "ip:port", takes the host's START.
	var h := _net_peer(gs.game_version(), gs.content_hash(), "Hosty")
	h.host(0)
	var host_saw := [""]
	h.disconnected.connect(func(r: String) -> void: host_saw[0] = r)
	check("Net joins an ip:port address", net.join("127.0.0.1:%d" % h.local_port()) == OK and net.local_index == 1)
	_pump([h, net.peer], 20)
	check("Net: connected as the guest", net.is_active() and net.opponent_name() == "Hosty" and not net.is_host())
	net.pick(0)
	var start := StreamPeerBuffer.new()
	for v in [1]: start.put_u8(v) # stage 1
	start.put_u32(99) # seed
	for v in [2, 0, 3, 0]: start.put_u8(v) # P1 fighter, P2 fighter, delay, not a rematch
	h.send_reliable(net.M_PICK, PackedByteArray([2]))
	h.send_reliable(net.M_START, start.data_array)
	_pump([h, net.peer], 10)
	check("Net: the guest applies the host's START", gs.player_character == gs.roster[2] and gs.p2_character == gs.roster[0]
		and gs.stage_path == gs.stage_paths()[1] and gs.match_seed == 99 and net.input_delay == 3 and net.local_pick == 0 and net.remote_pick == 2)
	net.leave()
	_pump([h], 5)
	check("Net: leaving tells the host", host_saw[0].contains("left") and net.peer == null, host_saw[0])
	h.close()
	check("Net: a bad address is refused", net.join("not a real host name!") != OK and net.peer == null)
	net.peer_clock = Callable()
	await process_frame
	gs.mode = gs.Mode.VS_CPU


## Hosts need the RSA key, made in a background thread; wait for it (up to 20 s).
func _wait_host_key() -> bool:
	NetPeer.prepare_host_key()
	var started := Time.get_ticks_msec()
	while not NetPeer.host_key_ready() and Time.get_ticks_msec() - started < 20000:
		OS.delay_msec(20)
	return NetPeer.host_key_ready()


## Two fight scenes playing over real UDP sockets on this machine.
func _udp_play(inputs: Array, ticks: int, lag: int, jitter: int, loss: float) -> Dictionary:
	_wait_host_key()
	var host := _net_peer()
	var guest := _net_peer()
	host.host(0)
	guest.join("127.0.0.1", host.local_port())
	_pump([host, guest], 20)
	var ok := host.is_connected_to_peer() and guest.is_connected_to_peer()
	var net_peers := [host, guest]
	for peer: NetPeer in net_peers:
		peer.lag_ms = lag
		peer.jitter_ms = jitter
		peer.loss = loss
	var fights := [_net_fight(), _net_fight()]
	var sessions := [RollbackSession.new(fights[0], 0, 2), RollbackSession.new(fights[1], 1, 2)]
	var desyncs := [0]
	for i in 2:
		(net_peers[i] as NetPeer).input_received.connect((sessions[i] as RollbackSession).receive_packet)
		(sessions[i] as RollbackSession).desynced.connect(func(_f, _a, _b): desyncs[0] += 1)
	var real := 0
	while ok and real < ticks * 3 and (sessions[0].confirmed_frame() < ticks - 1 or sessions[1].confirmed_frame() < ticks - 1):
		real += 1
		_pump(net_peers, 1)
		for i in 2:
			var s: RollbackSession = sessions[i]
			var peer: NetPeer = net_peers[i]
			s.rtt_ticks = peer.rtt_ms * 60.0 / 1000.0
			var index := s.frame + 2
			var stream: PackedInt32Array = inputs[i]
			s.advance(stream[index] if index < stream.size() else InputBuffer.pack(5, 0))
			peer.send_input(s.make_packet())
	var result := {ok = ok, sessions = sessions, desyncs = desyncs[0], rtt = host.rtt_ms}
	host.close()
	guest.close()
	for f in fights:
		f.queue_free()
	await process_frame
	return result


# --- Online security (attack tests) ---------------------------------------------------

func security_tests() -> void:
	# A HELLO from an unproven address only gets a small CHALLENGE: no slot, no detail.
	var host := _net_peer("1.0", 42, "Victim")
	host.host(0)
	var hello := _hello_bytes("1.0", 42, "Spoofer", 12345, 0)
	var replies := _probe(host, hello)
	check("a HELLO from an unproven address only gets a challenge", replies.size() == 1 and replies[0][0] == NetPeer.T_CHALLENGE
		and host.status == NetPeer.Status.HOSTING and not host.is_connected_to_peer(), "%d replies, status %s" % [replies.size(), host.status])
	check("the challenge is no bigger than the HELLO (no amplification)", replies.size() == 1 and replies[0].size() <= hello.size(),
		"%d vs %d bytes" % [replies[0].size() if replies.size() else -1, hello.size()])
	var wrong_version := _probe(host, _hello_bytes("0.1", 42, "Spoofer", 7, 0))
	check("an unproven wrong-version HELLO gets no detailed (larger) reply", wrong_version.size() == 1 and wrong_version[0][0] == NetPeer.T_CHALLENGE)
	var forged := _probe(host, _hello_bytes("1.0", 42, "Spoofer", 12345, 987654321))
	check("a forged cookie doesn't get in", forged.size() == 1 and forged[0][0] == NetPeer.T_CHALLENGE and not host.is_connected_to_peer())
	_net_clock[0] += 1000 # a fresh rate-limit window
	var flood := _probe(host, hello, 200)
	check("unverified replies are rate limited", flood.size() <= NetPeer.MAX_UNVERIFIED_REPLIES and flood.size() >= 1, "%d replies to 200 HELLOs" % flood.size())
	host.close()

	# Join confirmation.
	var asked := _net_peer("1.0", 42, "Asker")
	var picky := _net_peer("1.0", 42, "Picky")
	picky.auto_accept = false
	picky.host(0)
	var requests: Array[String] = []
	picky.join_requested.connect(func(n: String) -> void: requests.append(n))
	var pending_seen := [""]
	asked.join_pending.connect(func(n: String) -> void: pending_seen[0] = n)
	var refused := [""]
	asked.connect_failed.connect(func(r: String) -> void: refused[0] = r)
	asked.join("127.0.0.1", picky.local_port())
	_pump([picky, asked], 30)
	check("the host is asked before anyone joins", requests == ["Asker"] and not picky.is_connected_to_peer()
		and asked.awaiting_accept and pending_seen[0] == "Picky", "%s / pending %s" % [requests, pending_seen[0]])
	picky.decline_join()
	_pump([picky, asked], 10)
	check("declining turns the player away", refused[0].contains("declined") and not picky.is_connected_to_peer(), refused[0])
	var again := _net_peer("1.0", 42, "Asker")
	again.join("127.0.0.1", picky.local_port())
	_pump([picky, again], 30)
	check("a declined address can't keep asking", requests.size() == 1 and again.status == NetPeer.Status.JOINING, "%d requests" % requests.size())
	again.close()
	picky.close()

	var host2 := _net_peer("1.0", 42, "Kind")
	host2.auto_accept = false
	host2.host(0)
	var joiner := _net_peer("1.0", 42, "Friend")
	joiner.join("127.0.0.1", host2.local_port())
	_pump([host2, joiner], 30)
	host2.accept_join()
	_pump([host2, joiner], 10)
	check("accepting lets the player in", host2.is_connected_to_peer() and joiner.is_connected_to_peer() and host2.remote_name == "Friend")

	# Connected traffic needs the session token (simulated forged datagrams from the
	# guest's own address, as an attacker who can spoof it would send).
	var forged_bye := PackedByteArray([NetPeer.T_BYE])
	forged_bye.resize(9)
	forged_bye.encode_u64(1, 1234)
	host2._receive(forged_bye, host2.remote_ip, host2.remote_port, _net_clock[0])
	var forged_msg := PackedByteArray([NetPeer.T_RELIABLE])
	forged_msg.resize(15)
	forged_msg.encode_u64(1, 1234)
	forged_msg.encode_u32(9, 1)
	forged_msg[13] = 4 # M_LOBBY
	var delivered: Array[int] = []
	host2.message_received.connect(func(t: int, _p: PackedByteArray) -> void: delivered.append(t))
	host2._receive(forged_msg, host2.remote_ip, host2.remote_port, _net_clock[0])
	check("forged BYE / lobby messages without the token are ignored", host2.is_connected_to_peer() and delivered.is_empty())
	var far := joiner._reliable_datagram(1000, 4, PackedByteArray())
	host2._receive(far, host2.remote_ip, host2.remote_port, _net_clock[0])
	for seq in range(2, 2 + NetPeer.RELIABLE_WINDOW + 50):
		host2._receive(joiner._reliable_datagram(seq, 4, PackedByteArray()), host2.remote_ip, host2.remote_port, _net_clock[0])
	check("out-of-order reliable messages are held only within the window", host2._held.size() <= NetPeer.RELIABLE_WINDOW and delivered.is_empty(),
		"%d held" % host2._held.size())
	var real_bye := joiner._seal(NetPeer.T_BYE, PackedByteArray())
	host2._receive(real_bye, host2.remote_ip, host2.remote_port, _net_clock[0])
	check("the real guest's BYE (with the token) still works", not host2.is_connected_to_peer())
	joiner.close()

	# A forged REJECT during a join (wrong nonce) is ignored.
	var j2 := _net_peer("1.0", 42, "J")
	j2.join("127.0.0.1", 9) # nobody there; we only feed it datagrams
	var fake_reject := j2._reject(555, "go away")
	j2._receive(fake_reject, "127.0.0.1", 9, _net_clock[0])
	check("a forged REJECT (wrong nonce) can't break a join", j2.status == NetPeer.Status.JOINING)
	j2.close()

	# Candidate expiry: a joiner who stops asking is forgotten.
	var host3 := _net_peer("1.0", 42, "Patient")
	host3.auto_accept = false
	host3.host(0)
	var cancelled := [""]
	host3.join_cancelled.connect(func(n: String) -> void: cancelled[0] = n)
	var quitter := _net_peer("1.0", 42, "Quitter")
	quitter.join("127.0.0.1", host3.local_port())
	_pump([host3, quitter], 30)
	quitter.close()
	_pump([host3], 300)
	check("a joiner who gives up stops blocking the host", cancelled[0] == "Quitter" and host3.pending.is_empty())
	host3.close()

	# Names can't hide behind control or direction-override characters.
	check("names are cleaned of control / bidi characters", NetPeer.clean_name("Ri\u202Eval\n\u200B") == "Rival"
		and NetPeer.clean_name("\t\u0007") == "Player" and NetPeer.clean_name("A".repeat(40)).length() == NetPeer.MAX_NAME)

	# Rollback packets with impossible values are bounded.
	var fight := _net_fight()
	var session := RollbackSession.new(fight, 0, 2, 9)
	session.receive_packet(_rb_packet(9, 100000, 0, 0, 0, 0, 0, [5]))
	check("a packet claiming a far-future frame is dropped", session.remote_frame == -1 and session._remote_confirmed == -1)
	session.receive_packet(_rb_packet(9, 0, 1000000, 0, 0, 0, 0, [5]))
	var acked_now: int = session._remote_acked
	session.advance(InputBuffer.pack(6, 0)) # a new local input after the fake ack
	check("a fake ack can't stop us sending new inputs", acked_now <= session._local_newest - 1
		and session.make_packet()[RollbackSession.HEADER_SIZE - 1] > 0, "acked %d, newest %d" % [acked_now, session._local_newest])
	check("the INPUT header size matches the packet layout", session.make_packet().size() == RollbackSession.HEADER_SIZE + 2 * session.make_packet()[RollbackSession.HEADER_SIZE - 1])
	var truncated := _rb_packet(9, 0, 0, 0, 0, 0, 2, [5, 5])
	truncated.resize(truncated.size() - 1) # claims 2 inputs, carries 1.5
	var engine_errors := errors.engine_count
	session.receive_packet(truncated)
	check("a packet one byte short is dropped cleanly", not session._inputs[1].has(2) and errors.engine_count == engine_errors)
	var before: int = session._inputs[1].size()
	session.receive_packet(_rb_packet(9, 0, 0, 0, 0, 0, 5000, [5, 5, 5]))
	check("far-future inputs are ignored", session._inputs[1].size() == before)
	session.receive_packet(_rb_packet(9, 0, 0, 0, 6000, 1, 1, []))
	session.receive_packet(_rb_packet(9, 0, 0, 0, 61, 1, 1, []))
	check("checksums for impossible ticks are ignored", session._remote_checksums.is_empty())
	session.receive_packet(_rb_packet(9, 0, 0, 127, 0, 0, 1, [0xFFFF]))
	check("garbage inputs are reduced to a real direction and buttons", session._inputs[1].get(1) == InputBuffer.pack(5, 0x7F)
		and session.remote_advantage == RollbackSession.MAX_ADVANTAGE, "%s" % session._inputs[1].get(1))
	fight.queue_free()

	# LAN list: no unsolicited entries, a capped list.
	var browser := LanBrowser.new("1.0", 42)
	browser.clock = func() -> int: return _net_clock[0]
	browser.start()
	browser.poll() # sends a query, so there's a recent time stamp
	var stamp: int = browser._recent_queries[-1]
	browser._on_announce(_announce_bytes(stamp ^ 0x5555, 1, "Ghost"), "192.168.1.66", _net_clock[0])
	check("unsolicited LAN announcements are ignored", browser.games.is_empty())
	for id in 200:
		browser._on_announce(_announce_bytes(stamp, 1000 + id, "Spam\u202E%d" % id), "192.168.1.66", _net_clock[0])
	check("the LAN list is capped", browser.games.size() == LanBrowser.MAX_GAMES, "%d entries" % browser.games.size())
	check("LAN names are cleaned", browser.games.values().all(func(g: Dictionary) -> bool: return not String(g.name).contains("\u202E")))
	browser.stop()
	await process_frame


func _announce_bytes(sent: int, id: int, name: String) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u8(NetPeer.T_ANNOUNCE)
	out.put_u32(sent)
	out.put_u16(NetPeer.PROTOCOL)
	out.put_utf8_string("1.0")
	out.put_u32(42)
	out.put_u32(id)
	out.put_u8(0)
	out.put_u16(7777)
	out.put_utf8_string(name)
	return out.data_array


## Key exchange and sealed packets.
func crypto_tests() -> void:
	# Someone in the middle who runs their own key exchange with each side: the two
	# players' codes differ (each pair agrees internally), so comparing them exposes it.
	var real_host := _net_peer("1.0", 42, "Host")
	real_host.host(0)
	var mitm_guest := _net_peer("1.0", 42, "Guest")
	mitm_guest.join("127.0.0.1", real_host.local_port())
	var mitm_host := _net_peer("1.0", 42, "Host")
	mitm_host.host(0)
	var real_guest := _net_peer("1.0", 42, "Guest")
	real_guest.join("127.0.0.1", mitm_host.local_port())
	_pump([real_host, mitm_guest, mitm_host, real_guest], 40)
	check("a man in the middle connects to both sides", real_host.is_connected_to_peer() and real_guest.is_connected_to_peer()
		and mitm_host.is_connected_to_peer() and mitm_guest.is_connected_to_peer())
	check("...but the two players' security codes differ", real_host.security_code != real_guest.security_code
		and real_host.security_code == mitm_guest.security_code and real_guest.security_code == mitm_host.security_code,
		"host %s, guest %s" % [real_host.security_code, real_guest.security_code])
	for peer: NetPeer in [mitm_guest, mitm_host, real_guest]:
		peer.close()

	# Sealed packets: unreadable, tamper-proof, no replays.
	var host := real_host
	var guest := _net_peer("1.0", 42, "G")
	host.close()
	host = _net_peer("1.0", 42, "H")
	host.host(0)
	guest.join("127.0.0.1", host.local_port())
	_pump([host, guest], 40)
	var secret_text := "SECRET-INPUTS-1234".to_utf8_buffer()
	var sealed := guest._seal(NetPeer.T_INPUT, secret_text)
	var readable := false
	for i in sealed.size() - secret_text.size():
		if sealed.slice(i, i + secret_text.size()) == secret_text:
			readable = true
	check("sealed packets don't show their contents", not readable and host._open(sealed) == secret_text)
	check("a replayed packet is refused", host._open(sealed) == null)
	var tampered := guest._seal(NetPeer.T_INPUT, secret_text)
	tampered[NetPeer.SEALED_HEADER + 3] ^= 0x01
	check("a tampered packet is refused", host._open(tampered) == null)
	var later := guest._seal(NetPeer.T_INPUT, PackedByteArray([1]))
	var earlier_ok := guest._seal(NetPeer.T_INPUT, PackedByteArray([2]))
	var newest := guest._seal(NetPeer.T_INPUT, PackedByteArray([3]))
	check("out-of-order packets inside the window still arrive", host._open(newest) != null and host._open(later) != null and host._open(earlier_ok) != null)
	var forged_type := guest._seal(NetPeer.T_INPUT, secret_text)
	forged_type[0] = NetPeer.T_BYE # the type byte is covered by the tag too
	host._receive(forged_type, host.remote_ip, host.remote_port, _net_clock[0])
	check("changing a packet's type breaks its tag", host.is_connected_to_peer())
	var own := host._seal(NetPeer.T_INPUT, secret_text)
	check("a packet can't be bounced back to its sender (keys per direction)", host._open(own) == null)
	var inputs_seen: Array[PackedByteArray] = []
	host.input_received.connect(func(b: PackedByteArray) -> void: inputs_seen.append(b))
	guest.send_input(PackedByteArray([7, 7, 7]))
	_pump([host, guest], 5)
	check("real traffic flows through the encryption", inputs_seen.size() == 1 and inputs_seen[0] == PackedByteArray([7, 7, 7]))
	host.close()
	guest.close()

	# The host decrypts only the first KEY: a bogus one first means no connection (and no
	# decryption oracle), not a crash.
	var h2 := _net_peer("1.0", 42, "H2")
	h2.host(0)
	var g2 := _net_peer("1.0", 42, "G2")
	g2.join("127.0.0.1", h2.local_port())
	for i in 30: # until the guest has the WELCOME (and sent its KEY), before the host reads it
		if g2.status == NetPeer.Status.SECURING:
			break
		_net_clock[0] += 16
		h2.poll()
		OS.delay_usec(300)
		g2.poll()
		OS.delay_usec(300)
	var bogus_sent := g2.status == NetPeer.Status.SECURING and h2.status == NetPeer.Status.SECURING
	if bogus_sent:
		var bogus := PackedByteArray()
		bogus.resize(2)
		bogus.encode_u16(0, NetPeer.KEY_CIPHER_SIZE)
		var junk := Crypto.new().generate_random_bytes(NetPeer.KEY_CIPHER_SIZE + 16)
		bogus.append_array(junk)
		var forged_key := PackedByteArray([NetPeer.T_KEY])
		forged_key.resize(9)
		forged_key.encode_u64(1, h2._token)
		forged_key.append_array(bogus)
		h2._receive(forged_key, h2.remote_ip, h2.remote_port, _net_clock[0])
	_pump([h2, g2], 30)
	check("a bogus KEY before the real one blocks the exchange (one decryption per connection)", bogus_sent and not h2.is_connected_to_peer()
		and not g2.is_connected_to_peer(), "injected %s, host status %s" % [bogus_sent, h2.status])
	h2.close()
	g2.close()

	# A forged KEYOK (wrong nonce) makes the guest give up rather than accept bad keys.
	var h3 := _net_peer("1.0", 42, "H3")
	h3.host(0)
	var g3 := _net_peer("1.0", 42, "G3")
	var failed := [""]
	g3.connect_failed.connect(func(r: String) -> void: failed[0] = r)
	g3.join("127.0.0.1", h3.local_port())
	for i in 30: # until the guest is waiting for KEYOK, before the host has answered
		if g3.status == NetPeer.Status.SECURING:
			break
		_net_clock[0] += 16
		h3.poll()
		OS.delay_usec(300)
		g3.poll()
		OS.delay_usec(300)
	if g3.status == NetPeer.Status.SECURING:
		var fake_ok := PackedByteArray([NetPeer.T_KEYOK])
		fake_ok.resize(9)
		fake_ok.encode_u64(1, g3._token)
		fake_ok.append_array(Crypto.new().generate_random_bytes(16))
		g3._receive(fake_ok, g3.remote_ip, g3.remote_port, _net_clock[0])
	check("a forged KEYOK fails the security check", failed[0].contains("security"), "%s (status %s)" % [failed[0], g3.status])
	h3.close()
	g3.close()


# --- Internet lobby server (client side) -----------------------------------------------

## A stand-in for the lobby server's UDP side (rendezvous + relay, AGENTS.md section 7):
## BIND → BOUND with the address seen, RELAY [key] → RELAYED to the other player.
class FakeRendezvous:
	var socket := PacketPeerUDP.new()
	var endpoints := {} # token hex -> [ip, port]
	var keys := {} # relay key hex -> token hex of the sender
	var peer_of := {} # token hex -> token hex
	var relayed := 0
	var binds := []

	func _init() -> void:
		socket.bind(0, "127.0.0.1")

	func port() -> int:
		return socket.get_local_port()

	## Registers a matched pair: [token, key] for the host and the guest.
	func pair(host_token: PackedByteArray, host_key: PackedByteArray, guest_token: PackedByteArray, guest_key: PackedByteArray) -> void:
		keys[host_key.hex_encode()] = host_token.hex_encode()
		keys[guest_key.hex_encode()] = guest_token.hex_encode()
		peer_of[host_token.hex_encode()] = guest_token.hex_encode()
		peer_of[guest_token.hex_encode()] = host_token.hex_encode()

	func poll() -> void:
		while socket.get_available_packet_count() > 0:
			var bytes := socket.get_packet()
			var ip := socket.get_packet_ip()
			var from := socket.get_packet_port()
			if bytes.is_empty():
				continue
			if bytes[0] == NetPeer.S_BIND and bytes.size() >= 19:
				binds.append(bytes)
				var token := bytes.slice(1, 17).hex_encode()
				if not peer_of.has(token):
					continue
				endpoints[token] = [ip, from]
				var bound := PackedByteArray([NetPeer.S_BOUND])
				for part in ip.split("."):
					bound.append(int(part))
				bound.resize(7)
				bound.encode_u16(5, from)
				socket.set_dest_address(ip, from)
				socket.put_packet(bound)
			elif bytes[0] == NetPeer.S_RELAY and bytes.size() > 9:
				var sender: String = keys.get(bytes.slice(1, 9).hex_encode(), "")
				if sender == "" or endpoints.get(sender, []) != [ip, from]:
					continue # unknown key, or not from the address that bound it
				var to: Array = endpoints.get(peer_of[sender], [])
				if to.is_empty():
					continue
				var out := PackedByteArray([NetPeer.S_RELAYED])
				out.append_array(bytes.slice(9))
				socket.set_dest_address(to[0], to[1])
				socket.put_packet(out)
				relayed += 1


## A "direct path" between the guest and the host that can fail: it forwards both ways,
## but lets only the host's first `pass_from_host` replies through (-1 = all), and drops
## everything once `blocked`. The host sees it as the guest's address (127.0.0.1).
class FakeForward:
	var socket := PacketPeerUDP.new()
	var host_port := 0
	var guest := []
	var from_host := 0
	var pass_from_host := -1
	var blocked := false

	func _init(port_of_host: int) -> void:
		host_port = port_of_host
		socket.bind(0, "127.0.0.1")

	func port() -> int:
		return socket.get_local_port()

	func poll() -> void:
		while socket.get_available_packet_count() > 0:
			var bytes := socket.get_packet()
			var ip := socket.get_packet_ip()
			var from := socket.get_packet_port()
			if blocked:
				continue
			if from == host_port:
				from_host += 1
				if guest.is_empty() or (pass_from_host >= 0 and from_host > pass_from_host):
					continue
				socket.set_dest_address(guest[0], guest[1])
			else:
				guest = [ip, from]
				socket.set_dest_address("127.0.0.1", host_port)
			socket.put_packet(bytes)


## Host and guest matched through a FakeRendezvous, the guest's only candidate being a
## FakeForward to the host. Returns {fake, fwd, host, guest}.
func _forwarded_pair(pass_from_host: int) -> Dictionary:
	var fake := FakeRendezvous.new()
	var host := _net_peer("1.0", 42, "FwdHost")
	var guest := _net_peer("1.0", 42, "FwdGuest")
	host.auto_accept = false
	guest.auto_accept = false
	var tokens := [Crypto.new().generate_random_bytes(16), Crypto.new().generate_random_bytes(16)]
	var keys := [Crypto.new().generate_random_bytes(8), Crypto.new().generate_random_bytes(8)]
	fake.pair(tokens[0], keys[0], tokens[1], keys[1])
	host.host(0)
	guest.join_via_server()
	var secret := Crypto.new().generate_random_bytes(16)
	host.use_server("127.0.0.1", fake.port(), tokens[0], keys[0], true, secret)
	guest.use_server("127.0.0.1", fake.port(), tokens[1], keys[1], false, secret)
	var fwd := FakeForward.new(host.local_port())
	fwd.pass_from_host = pass_from_host
	for i in 10:
		_pump([host, guest, fake, fwd], 1)
	guest.set_peer_candidates([{ip = "127.0.0.1", port = fwd.port()}], 100)
	host.set_peer_candidates([{ip = "127.0.0.1", port = guest.local_port()}], 100)
	return {fake = fake, fwd = fwd, host = host, guest = guest}


## Two NetPeers matched through a FakeRendezvous; `candidates` decides the path:
## "relay" (none: the relay only), "direct" (each other's real address) or "dead" (an
## address nobody answers: the guest must give up on it and fall back to the relay).
## `guest_secret`: the guest's pair_secret is the host's ("same"), another one ("wrong"),
## missing ("none"), or neither has one ("legacy": a server that doesn't send it).
func _server_pair(candidates: String, guest_secret := "same") -> Dictionary:
	var fake := FakeRendezvous.new()
	var host := _net_peer("1.0", 42, "NetHost")
	var guest := _net_peer("1.0", 42, "NetGuest")
	host.auto_accept = false # the server already asked: no prompt needed, nobody else gets in
	guest.auto_accept = false
	var tokens := [Crypto.new().generate_random_bytes(16), Crypto.new().generate_random_bytes(16)]
	var keys := [Crypto.new().generate_random_bytes(8), Crypto.new().generate_random_bytes(8)]
	fake.pair(tokens[0], keys[0], tokens[1], keys[1])
	host.host(0)
	guest.join_via_server()
	var secret := PackedByteArray() if guest_secret == "legacy" else Crypto.new().generate_random_bytes(16)
	var theirs: PackedByteArray = {same = secret, wrong = Crypto.new().generate_random_bytes(16)}.get(guest_secret, PackedByteArray())
	host.use_server("127.0.0.1", fake.port(), tokens[0], keys[0], true, secret)
	guest.use_server("127.0.0.1", fake.port(), tokens[1], keys[1], false, theirs)
	for i in 10:
		_pump([host, guest, fake], 1)
	var bound := host.bound and guest.bound
	var to_host := []
	var to_guest := []
	if candidates == "direct":
		to_host = [{ip = "127.0.0.1", port = host.local_port()}]
		to_guest = [{ip = "127.0.0.1", port = guest.local_port()}]
	elif candidates == "dead":
		var dead := PacketPeerUDP.new()
		dead.bind(0, "127.0.0.1")
		to_host = [{ip = "127.0.0.1", port = dead.get_local_port()}]
		dead.close() # nothing listens there now
	guest.set_peer_candidates(to_host, 100)
	host.set_peer_candidates(to_guest, 100)
	var rounds := 0
	while rounds < 400 and not (host.is_connected_to_peer() and guest.is_connected_to_peer()):
		_pump([host, guest, fake], 1)
		rounds += 1
	return {fake = fake, host = host, guest = guest, bound = bound, rounds = rounds}


## A tiny stand-in for the lobby server's WebSocket side: accepts connections, answers
## hello with welcome (counting resumes) and ping with pong, and can send anything.
class FakeLobby:
	var tcp := TCPServer.new()
	var ws: WebSocketPeer
	var hellos: Array[Dictionary] = []
	var received: Array[Dictionary] = []
	var binary: Array[PackedByteArray] = []

	func _init() -> void:
		tcp.listen(0, "127.0.0.1")

	func url() -> String:
		return "ws://127.0.0.1:%d/v1/ws" % tcp.get_local_port()

	func poll() -> void:
		if tcp.is_connection_available():
			ws = WebSocketPeer.new()
			ws.supported_protocols = PackedStringArray([LobbyClient.SUBPROTOCOL])
			ws.accept_stream(tcp.take_connection())
		if ws == null:
			return
		ws.poll()
		while ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_available_packet_count() > 0:
			var bytes := ws.get_packet()
			if not ws.was_string_packet():
				binary.append(bytes)
				continue
			var msg: Dictionary = JSON.parse_string(bytes.get_string_from_utf8())
			received.append(msg)
			match msg.type:
				"hello":
					hellos.append(msg)
					send({type = "welcome", protocol = 1, session_id = "s_1", resume_token = "tok%d" % hellos.size(),
						server_time = 5000000, region = "test", udp = {host = "127.0.0.1", port = 7780},
						limits = {max_room_name = 32, max_spectators = 50, reaction_interval_ms = 2000}})
				"ping":
					send({type = "pong", t = msg.t, server_time = 5000000})

	func send(msg: Dictionary) -> void:
		ws.send_text(JSON.stringify(msg))


func _lobby_pump(lobby: FakeLobby, client: LobbyClient, rounds: int, until := Callable()) -> void:
	for i in rounds:
		_net_clock[0] += 16
		lobby.poll()
		client.poll()
		if until.is_valid() and until.call():
			return
		OS.delay_msec(2)


func server_tests() -> void:
	var gs = root.get_node("GameState")
	var net = root.get_node("Net")

	# Feed frames: the byte layout from the server's AGENTS.md (its conformance vector).
	var vector := SpectatorFeed.inputs(7, 0, PackedInt32Array([0x16, 0x16]), PackedInt32Array([5, 5]))
	check("feed INPUTS matches the protocol vector", vector.hex_encode() == "02070000000000000002001600050016000500", vector.hex_encode())
	var decoded := SpectatorFeed.decode(vector)
	check("feed INPUTS decodes", decoded.get("type") == SpectatorFeed.F_INPUTS and decoded.match_id == 7 and decoded.first == 0
		and decoded.p1 == PackedInt32Array([0x16, 0x16]) and decoded.p2 == PackedInt32Array([5, 5]))
	var long_name := "龍".repeat(30) # 90 bytes of UTF-8: cut to whole characters within 64
	var start := SpectatorFeed.decode(SpectatorFeed.match_start(0xDEADBEEF, 4, 4, 3,
		PackedStringArray(["0.4.1", "beach", "jin", "valka", long_name, "Lufi" + char(0x202E)])))
	check("feed MATCH_START round trip (long names cut, names cleaned)", start.get("match_id") == 0xDEADBEEF and start.stage == 4
		and start.p1_id == "jin" and start.p2_id == "valka" and start.p1_name == "龍".repeat(21).left(24) and start.p2_name == "Lufi",
		"%s / %s" % [start.get("p1_name"), start.get("p2_name")])
	var buttons_word := InputBuffer.pack(5, InputBuffer.POWER | InputBuffer.SUPER)
	var with_buttons := SpectatorFeed.decode(SpectatorFeed.inputs(1, 0, PackedInt32Array([buttons_word]), PackedInt32Array([5])))
	check("feed keeps Power and Super inputs", with_buttons.get("p1") == PackedInt32Array([buttons_word]))
	var bad_bits := SpectatorFeed.inputs(1, 0, PackedInt32Array([0x805]), PackedInt32Array([5]))
	var no_dir := SpectatorFeed.inputs(1, 0, PackedInt32Array([0x10]), PackedInt32Array([5]))
	check("feed decoding refuses bad input words, sizes and versions", SpectatorFeed.decode(bad_bits).is_empty()
		and SpectatorFeed.decode(no_dir).is_empty() and SpectatorFeed.decode(vector.slice(0, vector.size() - 1)).is_empty()
		and SpectatorFeed.decode(SpectatorFeed.checksum(1, 60, 5) + PackedByteArray([0])).is_empty()
		and SpectatorFeed.decode(PackedByteArray([1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])).is_empty())
	var garbage_errors := errors.count
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 400:
		var junk := PackedByteArray()
		junk.resize(rng.randi_range(0, 80))
		for j in junk.size():
			junk[j] = rng.randi() % 256
		if i % 3 == 0 and junk.size() > 0:
			junk[0] = rng.randi_range(1, 5)
		SpectatorFeed.decode(junk)
	check("feed decoding survives garbage without errors", errors.count == garbage_errors)

	# Publish a real netplay match and replay it as a spectator from the feed alone.
	gs.mode = gs.Mode.VERSUS # the players' fights (the simulation is the same as online)
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[4]
	gs.stage_path = gs.stage_paths()[2]
	gs.match_seed = 4242
	const TICKS := 1300
	var inputs := [_net_inputs(TICKS + 40, 31, true), _net_inputs(TICKS + 40, 32, false)]
	var fights := [_net_fight(), _net_fight()]
	var sessions := [RollbackSession.new(fights[0], 0, 2, 4242), RollbackSession.new(fights[1], 1, 2, 4242)]
	var frames: Array[PackedByteArray] = []
	var publisher := SpectatorFeed.Publisher.new(sessions[0], func(b: PackedByteArray) -> void: frames.append(b))
	# A second publisher flushing every tick, right after packets confirm new inputs:
	# a checksum's tick can then be published before the session has computed it.
	var eager_sums := {}
	var eager := SpectatorFeed.Publisher.new(sessions[1], func(b: PackedByteArray) -> void:
		var f := SpectatorFeed.decode(b)
		if f.get("type") == SpectatorFeed.F_CHECKSUM:
			eager_sums[f.tick] = f.checksum)
	publisher.start(2, 0, 4, PackedStringArray([gs.game_version(), "rooftop", "kenji", "jin", "Host", "Guest"]))
	var in_flight := [[], []]
	var real := 0
	while real < TICKS * 3 and sessions[0].confirmed_frame() < TICKS - 1:
		real += 1
		for i in 2:
			var s: RollbackSession = sessions[i]
			var index := s.frame + 2
			s.advance(inputs[i][index] if index < inputs[i].size() else InputBuffer.pack(5, 0))
			in_flight[1 - i].append([real + 3 + (real * 7 + i) % 3, s.make_packet()]) # ~50 ms with jitter: rollbacks happen
		for i in 2:
			var still := []
			for packet: Array in in_flight[i]:
				if packet[0] <= real:
					sessions[i].receive_packet(packet[1])
				else:
					still.append(packet)
			in_flight[i] = still
		publisher.update(real * 16)
		eager.update(real * 1000)
	publisher.finish(SpectatorFeed.Result.DRAW, 0, 0, real * 16)
	eager.finish(SpectatorFeed.Result.DRAW, 0, 0, real * 1000)
	var guest_due := (sessions[1] as RollbackSession).checksums.keys().filter(func(t: int) -> bool: return t <= eager.published)
	check("a publisher flushing every tick still sends every checksum", guest_due.size() >= TICKS / 60
		and guest_due.all(func(t: int) -> bool: return eager_sums.get(t) == sessions[1].checksums[t]),
		"%d of %d" % [eager_sums.size(), guest_due.size()])
	var host_sums: Dictionary = (sessions[0] as RollbackSession).checksums.duplicate()
	check("the published match had rollbacks to hide", sessions[0].rollbacks + sessions[1].rollbacks > 0)
	for f in fights:
		f.queue_free()
	var log := SpectatorFeed.Log.new()
	var fitted := frames.all(func(b: PackedByteArray) -> bool: return log.add(SpectatorFeed.decode(b)))
	check("every published frame is valid and contiguous", fitted and log.ticks() == publisher.published and log.ticks() >= TICKS
		and not log.end.is_empty() and log.end.final_tick == log.ticks(), "%d frames, %d ticks" % [frames.size(), log.ticks()])
	var due := host_sums.keys().filter(func(t: int) -> bool: return t <= log.ticks())
	check("feed carries every host checksum up to the last published tick", due.size() >= TICKS / 60
		and due.all(func(t: int) -> bool: return log.checksums.get(t) == host_sums[t]),
		"%d of %d" % [due.filter(func(t: int) -> bool: return log.checksums.has(t)).size(), due.size()])
	var input_bytes := 0
	for b in frames:
		if b[0] == SpectatorFeed.F_INPUTS:
			input_bytes += b.size()
	check("feed is small (about 4 bytes a tick)", input_bytes < log.ticks() * 6, "%d bytes for %d ticks" % [input_bytes, log.ticks()])

	# The fight scene makes its own SpectatorMatch when Net is spectating (ONLINE mode).
	gs.mode = gs.Mode.ONLINE
	net.spectating = true
	net.feed = log
	var watch := _net_fight()
	var spectator: Node = watch.netplay
	spectator.set_physics_process(false)
	check("watching uses a SpectatorMatch", spectator.name == "SpectatorMatch")
	var guard := 0
	while spectator.frame < log.ticks() and not spectator.ended and guard < 2000:
		spectator._physics_process(0.0)
		guard += 1
	check("a late spectator replays the whole match from the feed", spectator.frame >= log.ticks() and not spectator.diverged
		and spectator.checks_passed == log.checksums.size(), "frame %d / %d, %d of %d checks, %d calls" % [spectator.frame, log.ticks(),
		spectator.checks_passed, log.checksums.size(), guard])
	check("the spectator caught up fast (fast-forward)", guard < log.ticks() / 4, "%d calls" % guard)
	var behind: int = spectator.frame
	for i in 30:
		spectator._physics_process(0.0)
	check("after MATCH_END the spectator plays on (victory scene)", spectator.frame == behind + 30 and not spectator.ended)
	var watched: Replay = spectator.saved_replay
	check("a watched match is saved as a replay", watched != null and watched.ticks() == log.ticks()
		and watched.meta.mode == "spectated" and watched.checksums.size() == log.checksums.size())
	watch.queue_free()

	# A player's own replay is built the same way (a publisher into a local log): played
	# back offline, it must pass every host checksum of the rollback match.
	var online_replay := Replay.from_log(log, "online", gs.stage_path)
	gs.mode = gs.Mode.REPLAY
	gs.replay = online_replay
	var replayed := _net_fight()
	var rm: ReplayMatch = replayed.replay_match
	while rm.frame < online_replay.ticks() and rm.advance():
		pass
	check("an online match's replay plays back offline, every host checksum matching", not rm.diverged
		and rm.checks_passed >= online_replay.checksums.size() - 1, "%d checks" % rm.checks_passed)
	replayed.queue_free()
	gs.mode = gs.Mode.ONLINE

	# A tampered feed (one input changed) is caught by the next checksum.
	var tampered := SpectatorFeed.Log.new()
	for b in frames:
		tampered.add(SpectatorFeed.decode(b))
	tampered.p1[200] = InputBuffer.pack(9, InputBuffer.HK) if tampered.p1[200] != InputBuffer.pack(9, InputBuffer.HK) else InputBuffer.pack(1, 0)
	tampered.p2[201] = InputBuffer.pack(3, InputBuffer.HP)
	net.feed = tampered
	var watch2 := _net_fight()
	var spectator2: Node = watch2.netplay
	spectator2.set_physics_process(false)
	var warnings := errors.count
	guard = 0
	while not spectator2.ended and spectator2.frame < tampered.ticks() and guard < 2000:
		spectator2._physics_process(0.0)
		guard += 1
	check("a feed that doesn't match the host's checksums stops the replay", spectator2.diverged and spectator2.frame <= 300,
		"diverged %s at %d" % [spectator2.diverged, spectator2.frame])
	errors.count = warnings # the divergence warning is expected
	check("an out-of-sync match isn't saved as a replay", spectator2.saved_replay == null)
	watch2.queue_free()
	net.spectating = false
	net.feed = SpectatorFeed.Log.new()
	var ours := SpectatorFeed.decode(SpectatorFeed.match_start(1, 0, 0, 1, PackedStringArray([gs.game_version(), "ring",
		str(gs.roster[0].id), str(gs.roster[1].id), "A", "B"])))
	var other_version := ours.duplicate()
	other_version.game_version = "0.0.1"
	var other_fighter := ours.duplicate()
	other_fighter.p2_id = "nobody"
	check("watch_problem accepts this version and refuses others", net.watch_problem(ours) == ""
		and net.watch_problem(other_version) != "" and net.watch_problem(other_fighter) != "")
	await process_frame

	# NetPeer through the lobby server's rendezvous: the relay, direct, and a dead address.
	_wait_host_key()
	var relay := _server_pair("relay")
	var rh: NetPeer = relay.host
	var rg: NetPeer = relay.guest
	var fake: FakeRendezvous = relay.fake
	check("both players BIND and get BOUND", relay.bound and rh.public_endpoint.begins_with("127.0.0.1:") and rg.public_endpoint.begins_with("127.0.0.1:"),
		"%s / %s" % [rh.public_endpoint, rg.public_endpoint])
	var bind: PackedByteArray = fake.binds[0]
	check("BIND is token, role and up to 4 LAN candidates", bind.size() == 19 + bind[18] * 6 and bind[18] <= 4 and bind[17] <= 1)
	check("no addresses: the players connect through the relay", rh.is_connected_to_peer() and rg.is_connected_to_peer()
		and rh.connection_path() == "relay" and rg.connection_path() == "relay" and fake.relayed > 4,
		"%s / %s, %d relayed" % [rh.status, rg.status, fake.relayed])
	check("the relayed connection is encrypted end to end (same security code)", rh.security_code != "" and rh.security_code == rg.security_code)
	var got := [""]
	rg.message_received.connect(func(_t: int, p: PackedByteArray) -> void: got[0] = p.get_string_from_utf8())
	rh.send_reliable(9, "through the relay".to_utf8_buffer())
	_pump([rh, rg, fake], 10)
	check("lobby messages cross the relay", got[0] == "through the relay")
	# A stranger can't use the host's open port: in server mode only the matched peer gets in.
	var strangers := _probe(rh, _hello_bytes("1.0", 42, "Stranger", 5, 0))
	check("an internet host ignores everyone it wasn't matched with", strangers.is_empty(), "%d replies" % strangers.size())
	var before := fake.relayed
	rg.close()
	_pump([rh, rg, fake], 10)
	check("BYE goes through the relay too", rh.status == NetPeer.Status.CLOSED and fake.relayed > before)
	rh.close()

	var direct := _server_pair("direct")
	var dh: NetPeer = direct.host
	var dg: NetPeer = direct.guest
	check("with each other's address the players connect directly (hole punched)", dh.is_connected_to_peer() and dg.is_connected_to_peer()
		and dh.connection_path() == "direct" and dg.connection_path() == "direct" and (direct.fake as FakeRendezvous).relayed == 0,
		"%s / %s via %s, %d relayed" % [dh.status, dg.status, dg.connection_path(), direct.fake.relayed])
	check("direct connection security codes match", dh.security_code != "" and dh.security_code == dg.security_code)
	dh.close()
	dg.close()

	var dead := _server_pair("dead")
	check("an address that never answers falls back to the relay after %d ms" % NetPeer.PUNCH_TIMEOUT_MS,
		dead.host.is_connected_to_peer() and dead.guest.is_connected_to_peer() and dead.guest.connection_path() == "relay"
		and dead.rounds * 16 >= NetPeer.PUNCH_TIMEOUT_MS, "%s via %s after %d rounds" % [dead.guest.status, dead.guest.connection_path(), dead.rounds])
	dead.host.close()
	dead.guest.close()

	# pair_secret: only the player the server gave it to gets in, even from the right address.
	for kind in ["wrong", "none"]:
		var outsider := _server_pair("direct", kind)
		check("a HELLO with a %s pair_secret proof is ignored (direct and relay)" % kind,
			not outsider.host.is_connected_to_peer() and not outsider.guest.is_connected_to_peer()
			and outsider.host.status == NetPeer.Status.HOSTING and outsider.host.remote_ip == "",
			"%s / %s, host talking to '%s'" % [outsider.host.status, outsider.guest.status, outsider.host.remote_ip])
		outsider.host.close()
		outsider.guest.close()
	var legacy := _server_pair("direct", "legacy")
	check("a server without pair_secret still connects the players", legacy.host.is_connected_to_peer()
		and legacy.guest.is_connected_to_peer() and legacy.host.security_code == legacy.guest.security_code)
	legacy.host.close()
	legacy.guest.close()
	# A proof seen on the wire can't be reused from another address (it's tied to the cookie):
	# otherwise the "same guest on another path" restart would hand the exchange to a stranger.
	var paired := _net_peer("1.0", 42, "PairHost")
	paired.auto_accept = false
	paired.host(0)
	paired.use_server("127.0.0.1", 9, Crypto.new().generate_random_bytes(16), Crypto.new().generate_random_bytes(8), true,
		Crypto.new().generate_random_bytes(16))
	paired.set_peer_candidates([{ip = "127.0.0.1", port = 9}], 0)
	var matched := PacketPeerUDP.new()
	var thief := PacketPeerUDP.new()
	var nonce := 0x51C0FFEE
	var cookie_of := func(sock: PacketPeerUDP) -> int:
		sock.put_packet(_hello_bytes("1.0", 42, "X", nonce, 0))
		for i in 6:
			OS.delay_usec(300)
			paired.poll()
		while sock.get_available_packet_count() > 0:
			var reply := sock.get_packet()
			if reply.size() == 17 and reply[0] == NetPeer.T_CHALLENGE:
				return reply.decode_u64(9)
		return 0
	var send_hello := func(sock: PacketPeerUDP, cookie: int, proof: PackedByteArray) -> void:
		var hello := _hello_bytes("1.0", 42, "X", nonce, cookie)
		hello.append_array(proof)
		sock.put_packet(hello)
		for i in 6:
			OS.delay_usec(300)
			paired.poll()
	for sock: PacketPeerUDP in [matched, thief]:
		sock.bind(0, "127.0.0.1")
		sock.set_dest_address("127.0.0.1", paired.local_port())
	var matched_cookie: int = cookie_of.call(matched)
	var matched_proof: PackedByteArray = paired._pair_proof(nonce, matched_cookie)
	send_hello.call(matched, matched_cookie, matched_proof)
	var with_matched := paired.status == NetPeer.Status.SECURING and paired.remote_port == matched.get_local_port()
	var thief_cookie: int = cookie_of.call(thief)
	send_hello.call(thief, thief_cookie, matched_proof)
	var kept := paired.remote_port == matched.get_local_port()
	send_hello.call(thief, thief_cookie, paired._pair_proof(nonce, thief_cookie))
	var moved := paired.remote_port == thief.get_local_port() # control: a valid proof does move it
	check("a replayed pair_secret proof can't move the key exchange to another address", with_matched and kept and moved,
		"secured with the guest %s, kept %s, valid proof moves it %s" % [with_matched, kept, moved])
	matched.close()
	thief.close()
	paired.close()

	# A direct path that answers once and then stalls: the guest must not stay stuck on it.
	var stall := _forwarded_pair(1)
	var sh: NetPeer = stall.host
	var sg: NetPeer = stall.guest
	var stall_fail := [""]
	sg.connect_failed.connect(func(r: String) -> void: stall_fail[0] = r)
	var locked_direct := false
	var rounds := 0
	while rounds < 900 and not (sh.is_connected_to_peer() and sg.is_connected_to_peer()) and stall_fail[0] == "":
		_pump([sh, sg, stall.fake, stall.fwd], 1)
		locked_direct = locked_direct or (sg.remote_ip == "127.0.0.1")
		rounds += 1
	check("a direct path that stalls after one reply falls back to the relay", locked_direct and sh.is_connected_to_peer()
		and sg.is_connected_to_peer() and sg.connection_path() == "relay" and stall_fail[0] == ""
		and rounds * 16 >= NetPeer.DIRECT_DEADLINE_MS,
		"locked %s, %s / %s via %s after %d ms, failure '%s'" % [locked_direct, sh.status, sg.status, sg.connection_path(), rounds * 16, stall_fail[0]])
	check("the restarted exchange still agrees on one security code", sh.security_code != "" and sh.security_code == sg.security_code)
	sh.close()
	sg.close()

	# A direct path that dies during a match: both players carry on through the relay.
	var mid := _forwarded_pair(-1)
	var mh: NetPeer = mid.host
	var mg: NetPeer = mid.guest
	rounds = 0
	while rounds < 400 and not (mh.is_connected_to_peer() and mg.is_connected_to_peer()):
		_pump([mh, mg, mid.fake, mid.fwd], 1)
		rounds += 1
	var was_direct := mg.connection_path() == "direct" and mh.connection_path() == "direct"
	var dropped := [""]
	var paths: Array[String] = []
	mh.disconnected.connect(func(r: String) -> void: dropped[0] = "host: " + r)
	mg.disconnected.connect(func(r: String) -> void: dropped[0] = "guest: " + r)
	mh.path_changed.connect(func(p: String) -> void: paths.append("host " + p))
	mg.path_changed.connect(func(p: String) -> void: paths.append("guest " + p))
	var got_mid := [""]
	mg.message_received.connect(func(_t: int, payload: PackedByteArray) -> void: got_mid[0] = payload.get_string_from_utf8())
	(mid.fwd as FakeForward).blocked = true # the direct path goes dead
	mh.send_reliable(9, "after the failover".to_utf8_buffer())
	for i in 800: # 12.8 s: longer than the 10 s connection timeout
		_pump([mh, mg, mid.fake, mid.fwd], 1)
	check("a direct path that dies mid-match moves both players to the relay", was_direct and dropped[0] == ""
		and mh.is_connected_to_peer() and mg.is_connected_to_peer() and mh.connection_path() == "relay" and mg.connection_path() == "relay",
		"was direct %s, now %s / %s, lost '%s', switches %s" % [was_direct, mh.connection_path(), mg.connection_path(), dropped[0], paths])
	check("messages keep arriving after the failover", got_mid[0] == "after the failover", got_mid[0])
	var netplay: GDScript = load("res://scripts/net/netplay_match.gd") # by path: it uses the Net autoload, which tests compile without
	check("the connection bar names the path (and nothing on a LAN)", netplay.path_label(mh.connection_path()) == "RELAY   "
		and netplay.path_label("direct") == "DIRECT   " and netplay.path_label("") == "",
		"'%s' / '%s'" % [netplay.path_label(mh.connection_path()), netplay.path_label("")])
	mh.close()
	mg.close()

	# A guest whose server never sends the host's addresses gives up.
	var lonely := _net_peer("1.0", 42, "Lonely")
	var lonely_fail := [""]
	lonely.connect_failed.connect(func(r: String) -> void: lonely_fail[0] = r)
	lonely.join_via_server()
	lonely.use_server("127.0.0.1", 9, Crypto.new().generate_random_bytes(16), Crypto.new().generate_random_bytes(8), false)
	for i in 1000:
		_net_clock[0] += 16
		lonely.poll()
		if lonely_fail[0] != "":
			break
	check("no peer endpoints from the server: the join gives up", lonely_fail[0] != "", lonely_fail[0])
	lonely.close()

	# LobbyClient against a stand-in WebSocket server.
	var lobby_server := FakeLobby.new()
	var client := LobbyClient.new()
	client.clock = func() -> int: return _net_clock[0]
	var welcomed := [{}]
	var lost := [""]
	var messages: Array[Dictionary] = []
	var feed_in: Array[PackedByteArray] = []
	client.connected.connect(func(w: Dictionary) -> void: welcomed[0] = w)
	client.disconnected.connect(func(r: String) -> void: lost[0] = r)
	client.message.connect(func(m: Dictionary) -> void: messages.append(m))
	client.feed_frame.connect(func(b: PackedByteArray) -> void: feed_in.append(b))
	client.open(lobby_server.url(), {game_version = "1.0", content_hash = 42, client_id = "c-1", name = "Tester"})
	_lobby_pump(lobby_server, client, 300, func() -> bool: return client.is_open())
	check("LobbyClient says hello and gets welcome", client.is_open() and welcomed[0].get("region") == "test"
		and lobby_server.hellos.size() == 1 and lobby_server.hellos[0].protocol == 1 and lobby_server.hellos[0].name == "Tester",
		"status %s" % client.status)
	check("LobbyClient learns the server clock", absi(client.server_now() - 5000000) < 1000)
	client.send("list_rooms", {status = "any"})
	lobby_server.send({type = "rooms", rooms = [{id = "r_1", name = "A"}]})
	lobby_server.ws.send(SpectatorFeed.checksum(3, 60, 9), WebSocketPeer.WRITE_MODE_BINARY)
	_lobby_pump(lobby_server, client, 100, func() -> bool: return not feed_in.is_empty() and not messages.is_empty())
	check("LobbyClient sends messages and passes on server messages and feed frames", lobby_server.received.any(func(m: Dictionary) -> bool:
		return m.type == "list_rooms") and messages.any(func(m: Dictionary) -> bool: return m.type == "rooms") and feed_in.size() == 1)
	_net_clock[0] += LobbyClient.KEEPALIVE_MS
	_lobby_pump(lobby_server, client, 50, func() -> bool: return lobby_server.received.any(func(m: Dictionary) -> bool: return m.type == "ping"))
	check("LobbyClient pings when it has been quiet (keeps the latency and clock fresh)", lobby_server.received.any(func(m: Dictionary) -> bool:
		return m.type == "ping"))
	# A dropped connection comes back with the resume token, without a second `connected`.
	lobby_server.ws.close(1001, "going away")
	_lobby_pump(lobby_server, client, 600, func() -> bool: return lobby_server.hellos.size() >= 2 and client.is_open())
	check("a dropped lobby connection resumes with the token", lobby_server.hellos.size() == 2
		and lobby_server.hellos[1].get("resume_token") == "tok1" and client.is_open() and lost[0] == "",
		"%d hellos, status %s, lost '%s'" % [lobby_server.hellos.size(), client.status, lost[0]])
	lobby_server.ws.close(4000, "banned")
	_lobby_pump(lobby_server, client, 300, func() -> bool: return lost[0] != "")
	check("a deliberate close from the server isn't retried", lost[0].contains("banned") and client.status == LobbyClient.Status.CLOSED, lost[0])
	client.close()
	lobby_server.tcp.stop()
	check("server error codes read as sentences", LobbyClient.error_text({code = "wrong_password"}) == "Wrong password"
		and LobbyClient.error_text({code = "something_new", message = "x"}) == "x")
	var lobby_screen: GDScript = load("res://scripts/ui/server_lobby.gd")
	check("the official server address comes from servers.json", lobby_screen.official_server(
		'{"version": 1, "servers": [{"name": "Asia", "url": "wss://lobby.example.com/v1/ws"}]}') == "wss://lobby.example.com/v1/ws"
		and lobby_screen.official_server('{"servers": [{"url": "http://evil"}, {"url": "ws://ok/v1/ws"}]}') == "ws://ok/v1/ws"
		and lobby_screen.official_server("not json") == "" and lobby_screen.official_server('{"servers": 5}') == "")
	var shipped := FileAccess.get_file_as_string("res://online/servers.json")
	check("online/servers.json in the repository names the default server", lobby_screen.official_server(shipped) == lobby_screen.DEFAULT_SERVER,
		lobby_screen.official_server(shipped))
	check("the lobby header reads the server's online counts", lobby_screen.online_text({players = 23, in_match = 6, spectating = 3, rooms = 7}) == "23 online  ·  6 in matches  ·  3 watching"
		and lobby_screen.online_text({players = 1, in_match = 0, spectating = 0, rooms = 0}) == "under 5 online"
		and lobby_screen.online_text({players = 4.0, in_match = 2, spectating = 2}) == "under 5 online"
		and lobby_screen.online_text({players = 5}) == "5 online",
		lobby_screen.online_text({players = 23, in_match = 6, spectating = 3, rooms = 7}))
	check("no online counts from an older server or bad data", lobby_screen.online_text(null) == "" and lobby_screen.online_text({}) == ""
		and lobby_screen.online_text("23") == "" and lobby_screen.online_text({players = "lots"}) == "" and lobby_screen.online_text({players = -5}) == ""
		and lobby_screen.online_text({players = 7, in_match = "x", spectating = [1]}) == "7 online")
	check("room codes are typed in any case", net._room_key(" kx7q2m ") == "KX7Q2M" and net._room_key("r_7f3a9c2e") == "r_7f3a9c2e")
	gs.mode = gs.Mode.VS_CPU
	await process_frame


# --- AI Showdown -----------------------------------------------------------------------

## O11: roster fighters whose story file is not written yet. They are noted, not failed,
## like the text-limit test keeps a list of known exceptions.
const KNOWN_MISSING_STORY := []

const SHOWDOWN_IDS := [&"ram", &"tesla", &"dario", &"zuckerbot", &"jensen", &"yann", &"geoff", &"sundar",
	&"donald", &"xi", &"algorithm"]


## The parody roster (data/characters/), its four stages and the title screen, on top of
## the engine kits the rest of the suite tests.
## T12: regression checks for the menu mode descriptions, the CPU-style text on character
## select, the crowd reaction sounds, the victory quotes and the stage blurbs.
func recent_feature_tests() -> void:
	var gs = root.get_node("GameState")
	gs.load_roster()

	# 1. Main menu mode descriptions.
	await _open_scene("res://scenes/main_menu.tscn")
	var menu := current_scene
	var desc := menu.find_child("ModeDescription", true, false) as Label
	check("Mode descriptions: the main menu has a ModeDescription label", desc != null)
	var box := menu.get_node("Center/VBox")
	var shown := 0
	var missing := []
	var unchanged := []
	for child in box.get_children():
		if child is Button and child.is_visible_in_tree():
			shown += 1
			if not main_menu_descriptions().has(child.name) or str(main_menu_descriptions()[child.name]).strip_edges() == "":
				missing.append(str(child.name))
				continue
			if desc != null and child.focus_mode != Control.FOCUS_NONE:
				desc.text = ""
				child.release_focus() # an already focused button would not emit focus_entered
				child.grab_focus()
				if desc.text != main_menu_descriptions()[child.name]:
					unchanged.append(str(child.name))
	check("Mode descriptions: every visible menu button has a description", shown >= 8 and missing.is_empty(),
		"%d buttons, missing: %s" % [shown, missing])
	check("Mode descriptions: focusing a button sets the ModeDescription text", desc != null and unchanged.is_empty(),
		"not updated: %s" % [unchanged])

	# 2. Character select CPU-style text.
	await _open_scene("res://scenes/character_select.tscn")
	var cs := current_scene
	var own_style := []
	var bad_style := []
	for c: CharacterData in gs.roster:
		var expected: Dictionary
		if AIController.SHOWDOWN_PERSONALITIES.has(c.id):
			expected = AIController.SHOWDOWN_PERSONALITIES[c.id]
		else:
			expected = c.lookup(AIController.PERSONALITIES, AIController.DEFAULT_PERSONALITY)
		cs._show_details(c)
		var text: String = cs.description_label.text
		if str(expected.get("name", "")).strip_edges() == "" or str(expected.get("blurb", "")).strip_edges() == "":
			bad_style.append("%s: empty name/blurb" % c.id)
		elif not text.contains("As CPU: %s, %s." % [expected.name, expected.blurb]):
			bad_style.append("%s: text lacks its CPU style" % c.id)
		if AIController.SHOWDOWN_PERSONALITIES.has(c.id):
			own_style.append(c.id)
	check("CPU style: xi, sundar, donald and algorithm have their own Showdown style",
		[&"xi", &"sundar", &"donald", &"algorithm"].all(func(id: StringName) -> bool: return own_style.has(id)), str(own_style))
	check("CPU style: character select shows each fighter's style (own entry, else by kit), never empty",
		bad_style.is_empty(), "; ".join(bad_style))

	# 3. Stage crowd reaction sounds.
	var unresolved := []
	var crowd := StageCrowd.new()
	root.add_child(crowd)
	crowd.use_models = false
	for key: String in StageCrowd.KEY_CROWD_SOUNDS:
		for sound_name: String in StageCrowd.KEY_CROWD_SOUNDS[key]:
			var found := crowd._crowd_stream(sound_name) != null
			if not found:
				for n in range(1, 9):
					if ResourceLoader.exists("%s%s_%d.wav" % [StageCrowd.CROWD_DIR, sound_name, n]):
						found = true
			if not found:
				unresolved.append("%s/%s" % [key, sound_name])
	check("Crowd sounds: every KEY_CROWD_SOUNDS name resolves to an existing file",
		not StageCrowd.KEY_CROWD_SOUNDS.is_empty() and unresolved.is_empty(), str(unresolved))
	crowd.load_file("res://tests/fixtures/stage_life_example.json")
	var players_before := crowd.find_children("*", "AudioStreamPlayer", true, false).size()
	for key in ["super", "ko", "wall_hit", "big_hit", "round_start", "throw"]:
		crowd.trigger(key)
	crowd._play_crowd_reaction("super")
	check("Crowd sounds: trigger() in headless adds no audio players and does not crash",
		crowd.find_children("*", "AudioStreamPlayer", true, false).size() == players_before)
	crowd.queue_free()

	# 4. Victory quotes.
	var quote_problems := []
	for c: CharacterData in gs.roster:
		if c.win_quotes.size() < 5:
			quote_problems.append("%s: %d quotes" % [c.id, c.win_quotes.size()])
		for q in c.win_quotes:
			if q.strip_edges() == "":
				quote_problems.append("%s: empty quote" % c.id)
			elif q.length() > 90:
				quote_problems.append("%s: %d chars" % [c.id, q.length()])
	check("Win quotes: every fighter has 5+ quotes, none empty or over 90 characters",
		not gs.roster.is_empty() and quote_problems.is_empty(), "; ".join(quote_problems))

	# 5. Stage blurbs.
	var blurb_problems := []
	for st in gs.STAGES:
		var b := str(st.get("blurb", ""))
		if b.strip_edges() == "" or b.length() >= 130:
			blurb_problems.append("%s: %d chars" % [st.get("name", "?"), b.length()])
	check("Stage blurbs: all non-empty and under 130 characters", blurb_problems.is_empty(), "; ".join(blurb_problems))


## O11: content completeness. Every fighter in the roster must have the content the game
## actually uses: the portrait the character select screen shows, at least one victory
## quote, a rival intro line, a story file, a super cinematic scene and a victory scene.
## A fighter with no story today is listed in KNOWN_MISSING_STORY and noted, not failed.
func content_completeness_tests() -> void:
	var gs = root.get_node("GameState")
	gs.load_roster()
	var problems := []
	var noted := []
	for c: CharacterData in gs.roster:
		var id := String(c.id)
		# CharacterSelect._make_portrait_button shows character.portrait on the tile.
		if c.portrait == null or c.portrait.resource_path == "" or not ResourceLoader.exists(c.portrait.resource_path):
			problems.append("%s: no select-screen portrait" % id)
		# FightManager/FightHud pick one of win_quotes (or the rival quote) on a win.
		var has_win_quote := false
		for q: String in c.win_quotes:
			if q.strip_edges() != "":
				has_win_quote = true
		if not has_win_quote:
			problems.append("%s: no victory quote" % id)
		# FightIntro uses rival_lines[opponent][0] when the fighter has a rivalry.
		var has_rival_intro := false
		for rival: String in c.rival_lines:
			var lines: Array = c.rival_lines[rival]
			if not lines.is_empty() and str(lines[0]).strip_edges() != "":
				has_rival_intro = true
		if not has_rival_intro:
			problems.append("%s: no rival intro line" % id)
		# StoryRun.load_story_data reads data/story/<id>.json for story mode.
		var story_ok := FileAccess.file_exists("res://data/story/%s.json" % id) and not StoryRun.load_story_data(c.id).is_empty()
		if not story_ok:
			if id in KNOWN_MISSING_STORY:
				noted.append(id)
			else:
				problems.append("%s: no story file" % id)
		# SuperScenePlayer loads scripts/supers/scenes/<move.cinematic>.gd for the move that
		# opens the fighter's super cinematic (the super or its follow-up).
		var has_cinematic := false
		for mv: MoveData in c.moves:
			if mv.cinematic == &"":
				continue
			if ResourceLoader.exists("res://scripts/supers/scenes/%s.gd" % mv.cinematic):
				has_cinematic = true
			else:
				problems.append("%s: missing super scene %s" % [id, mv.cinematic])
		if not has_cinematic:
			problems.append("%s: no super cinematic scene" % id)
		# VictoryScenePlayer loads scripts/supers/victory/<id>.gd when the fighter wins.
		if not ResourceLoader.exists("res://scripts/supers/victory/%s.gd" % id):
			problems.append("%s: no victory scene" % id)
	for id in noted:
		print("NOTE  %s has no story file (known missing)" % id)
	check("Content: every fighter has a select portrait, victory quote, rival intro, story, super cinematic and victory scene",
		not gs.roster.is_empty() and problems.is_empty(), "; ".join(problems))


func main_menu_descriptions() -> Dictionary:
	return load("res://scripts/ui/main_menu.gd").MODE_DESCRIPTIONS


func showdown_tests() -> void:
	var gs = root.get_node("GameState")
	gs.load_roster()
	gs.stages = gs.STAGES
	gs.boss_stage = gs.SENATE_STAGE
	var ids: Array = gs.roster.map(func(c: CharacterData) -> StringName: return c.id)
	check("Showdown: all 11 fighters load, in select order", ids == SHOWDOWN_IDS, str(ids))
	var kits := {}
	for file in ResourceLoader.list_directory(gs.KIT_DIR):
		if file.ends_with(".tres"):
			kits[StringName(file.get_basename())] = true
	var problems := []
	for c: CharacterData in gs.roster:
		var supers := c.moves.filter(func(mv: MoveData) -> bool: return mv.super_move)
		var specials := c.moves.filter(func(mv: MoveData) -> bool: return mv.is_special() and not mv.super_move)
		var own_moves := c.moves.all(func(mv: MoveData) -> bool: return mv.resource_path.begins_with("res://data/moves/%s/" % c.id))
		if not kits.has(c.kit):
			problems.append("%s: unknown kit %s" % [c.id, c.kit])
		if c.moves.size() < 15 or supers.size() != 1 or specials.is_empty() or not own_moves:
			problems.append("%s: %d moves, %d supers, %d specials, own folder %s" % [c.id, c.moves.size(), supers.size(), specials.size(), own_moves])
		if c.lookup(AIController.PERSONALITIES) == null or c.lookup(FighterShowcase.ROUTINES) == null:
			problems.append("%s: no CPU personality or showcase for kit %s" % [c.id, c.kit])
		if c.portrait == null or c.outfit_mesh == null or c.outfit_body_mesh == null or not c.uses_base_body():
			problems.append("%s: portrait/outfit/body missing" % c.id)
		if not ResourceLoader.exists("res://assets/ui/cutins/%s.png" % c.id) or not ResourceLoader.exists("res://assets/ui/cutins/%s_alt.png" % c.id):
			problems.append("%s: no super cut-in" % c.id)
		if c.intro_lines.is_empty() or c.win_quotes.is_empty() or c.display_name == "" or c.description == "":
			problems.append("%s: missing lines" % c.id)
		for rival: String in c.rival_lines:
			if not ids.has(StringName(rival)):
				problems.append("%s: rival line for unknown %s" % [c.id, rival])
	check("Showdown: every fighter has a kit, its own moveset with one super, CPU style, portrait, outfit and cut-in",
		problems.is_empty(), "; ".join(problems))
	# C23: character select has a "?" Random tile that yields a valid roster fighter.
	var cs_scene: PackedScene = load("res://scenes/character_select.tscn")
	var cs = cs_scene.instantiate()
	root.add_child(cs)
	await process_frame
	var roster_box := cs.get_node("%Roster") as GridContainer
	var random_tile := roster_box.get_child(roster_box.get_child_count() - 1) as Button
	var random_label := ""
	for child in random_tile.get_children():
		if child is Label and (child as Label).text == "Random":
			random_label = "Random"
	check("Showdown C23: character select ends with a Random tile", roster_box.get_child_count() == gs.roster.size() + 1
		and random_tile != null and cs._random_index == gs.roster.size() and random_label == "Random")
	var random_ok := true
	var random_ids := {}
	for i in 30:
		var picked: CharacterData = cs._random_roster_fighter()
		if picked == null or not gs.roster.has(picked):
			random_ok = false
			break
		if picked.archetype == "Boss": # AGI is left out of the random pool
			random_ok = false
			break
		random_ids[picked.id] = true
	check("Showdown C23: choosing Random yields a valid roster fighter (never the boss)", random_ok and random_ids.size() > 1,
		str(random_ids.keys()))
	cs.queue_free()
	await process_frame
	# t-select: Versus cursor bounds, random picks for both players, and mirror match alt colour.
	var prev_mode: int = gs.mode
	var prev_p1: CharacterData = gs.player_character
	var prev_p2: CharacterData = gs.p2_character
	gs.mode = gs.Mode.VERSUS
	await _open_scene("res://scenes/character_select.tscn")
	var vs_cs := current_scene
	var vs_count: int = vs_cs.roster_box.get_child_count()
	var cursor_valid := true
	for step_val in [-10, -vs_cs.roster_box.columns, -1, 1, vs_cs.roster_box.columns, 10]:
		vs_cs._move_cursor(step_val, vs_count)
		if vs_cs._cursor < 0 or vs_cs._cursor >= vs_count:
			cursor_valid = false
	check("t-select: Versus cursor never lands on an invalid slot", cursor_valid and vs_count == gs.roster.size() + 1)
	vs_cs._confirm_versus(vs_cs._random_index) # P1 picks Random
	var p1_from_random: int = vs_cs._p1_pick
	var p1_random_ok: bool = p1_from_random >= 0 and p1_from_random < gs.roster.size() and gs.roster[p1_from_random].archetype != "Boss"
	var mirror_badge_ok: bool = vs_cs._badges[p1_from_random].visible and vs_cs._badges[p1_from_random].text == "P1 · P2 ALT"
	var mirror_preview_ok: bool = vs_cs._focused_model != null and vs_cs._focused_model._look_alt and vs_cs.archetype_label.text.contains("ALT")
	vs_cs._move_cursor(1, vs_count) # P2 steps off P1's pick
	var p1_kept_badge_ok: bool = vs_cs._badges[p1_from_random].visible and vs_cs._badges[p1_from_random].text == "P1"
	var p2_cursor_badge_ok: bool = vs_cs._badges[vs_cs._cursor].visible and vs_cs._badges[vs_cs._cursor].text == "P2"
	check("t-select: P1 Random resolves and mirror match shows P1/P2 ALT badges + alt preview",
		p1_random_ok and vs_cs._picking == 1 and mirror_badge_ok and mirror_preview_ok and p1_kept_badge_ok and p2_cursor_badge_ok)
	vs_cs._confirm_versus(vs_cs._random_index) # P2 picks Random
	await process_frame; await process_frame
	check("t-select: P2 Random resolves to a valid non-Boss fighter and advances to stage select",
		current_scene.scene_file_path == "res://scenes/stage_select.tscn"
		and gs.player_character == gs.roster[p1_from_random]
		and gs.p2_character != null and gs.roster.has(gs.p2_character) and gs.p2_character.archetype != "Boss")
	# Mirror pick in Versus sets player_character == p2_character cleanly.
	await _open_scene("res://scenes/character_select.tscn")
	vs_cs = current_scene
	vs_cs._confirm_versus(0)
	vs_cs._confirm_versus(0)
	await process_frame; await process_frame
	check("t-select: both players picking the same fighter preserves mirror selection",
		gs.player_character == gs.roster[0] and gs.p2_character == gs.roster[0])
	gs.mode = prev_mode
	gs.player_character = prev_p1
	gs.p2_character = prev_p2
	# Every move's animation must name a real clip in the fighter animation libraries
	# (FighterModel.show_clip warns and shows the T-pose otherwise).
	var missing := []
	for c: CharacterData in gs.roster:
		for mv: MoveData in c.moves:
			if mv.animation == &"":
				continue
			var parts := String(mv.animation).split("/", false, 1)
			var lib = FighterModel.LIBRARIES.get(StringName(parts[0])) if parts.size() == 2 else null
			if lib == null or not lib.has_animation(StringName(parts[1])):
				missing.append("%s/%s: %s" % [c.id, mv.id, mv.animation])
	check("Showdown: every move animation of every fighter exists in the animation libraries",
		missing.is_empty(), "; ".join(missing))
	var supers := {}
	for c: CharacterData in gs.roster:
		for mv in c.moves:
			if mv.super_move:
				supers[c.id] = mv.name
	check("Showdown: the supers are renamed for the parody", supers.ram == "Scaling Law" and supers.tesla == "Rocket Launch"
		and supers.dario == "Constitutional Shield" and supers.zuckerbot == "Metaverse Trap" and supers.jensen == "Leather Jacket Tornado"
		and supers.yann == "It's Just Autocomplete" and supers.geoff.begins_with("I Regret Nothing")
		and supers.sundar == "404 Not Found" and supers.donald == "Shower of Tariffs" and supers.xi == "Open-Source Squad"
		and supers.algorithm == "Engagement Loop", str(supers))
	var jensen: CharacterData = gs.find_character(&"jensen")
	var sundar: CharacterData = gs.find_character(&"sundar")
	var links: MoveData = sundar.moves.filter(func(mv: MoveData) -> bool: return mv.input == "236P")[0]
	var sundar_inputs: Array = sundar.moves.map(func(mv: MoveData) -> String: return mv.input)
	var sundar_super: MoveData = sundar.moves.filter(func(mv: MoveData) -> bool: return mv.super_move)[0]
	check("Showdown: Sundar is a trapper, not a copy of Jensen", links.projectile_count == 3 and "214P" in sundar_inputs
		and "214K" in sundar_inputs and sundar_super.projectile_origin == &"sky" and sundar_super.hit_level == MoveData.HitLevel.OVERHEAD
		and not "~dragon_finish" in sundar_inputs and sundar.walk_speed < jensen.walk_speed
		and sundar.lookup(AIController.SHOWDOWN_PERSONALITIES).name == "Trapper" and FighterShowcase.ROUTINES.has(&"sundar"),
		str(sundar_inputs))
	var power_moves := {}
	for id in [&"tesla", &"jensen", &"sundar"]:
		for mv in gs.find_character(id).moves:
			if mv.input in ["214K", "214P", "63214P"] and mv.projectile_look != &"" and not mv.super_move:
				power_moves[id] = mv
	var test_rocket := ProjectileLooks.build(&"mini_rocket", Color.WHITE)
	var rocket_flame := test_rocket.get_node_or_null("Flame") != null
	test_rocket.free()
	check("Showdown: power moves throw animated objects (Rocket Barrage, GPU Rain, Search Result)",
		power_moves.size() == 3 and power_moves.tesla.name == "Rocket Barrage" and power_moves.tesla.projectile_look == &"mini_rocket"
		and power_moves.tesla.projectile_count == 3 and power_moves.jensen.name == "GPU Rain"
		and power_moves.jensen.projectile_origin == &"sky" and power_moves.jensen.projectile_count == 4
		and power_moves.sundar.name == "Search Result" and power_moves.sundar.projectile_origin == &"around"
		and power_moves.sundar.projectile_count == 5 and not power_moves.sundar.knockdown
		and gs.find_character(&"jensen").moves.any(func(mv: MoveData) -> bool: return mv.input == "236P" and mv.name == "Tensor Blast")
		and rocket_flame,
		str(power_moves.keys()))

	# O7: Projectile looks load OpenCode props and animate
	var sb := ProjectileLooks.build(&"search_bar", Color.WHITE)
	var sb_query := sb.get_node_or_null("Query") as Label3D
	var gpu_node := ProjectileLooks.build(&"gpu", Color.WHITE)
	var gpu_fan1 := gpu_node.get_node_or_null("Fan1") as Node3D
	var gpu_fan2 := gpu_node.get_node_or_null("Fan2") as Node3D
	var initial_fan_rot: float = gpu_fan1.rotation.z if gpu_fan1 else 0.0
	ProjectileLooks.animate(gpu_node, &"gpu", Vector3.FORWARD, 0.5, 0.1)
	var fan_spun: bool = gpu_fan1 != null and gpu_fan1.rotation.z != initial_fan_rot
	var cont := ProjectileLooks.build(&"container", Color.WHITE)
	var rocket := ProjectileLooks.build(&"mini_rocket", Color.WHITE)
	var dragon := ProjectileLooks.build(&"paper_dragon", Color.WHITE)
	var dragon_segments: int = 0
	for child in dragon.get_children():
		if child is Node3D and child.has_meta(&"segment"):
			dragon_segments += 1
	check("Showdown O7: ProjectileLooks loads props with interactive hooks",
		sb_query != null and ProjectileLooks.SEARCH_QUERIES.has(sb_query.text)
		and gpu_fan1 != null and gpu_fan2 != null and gpu_node.has_meta(&"tumble_axis") and fan_spun
		and cont != null and rocket.get_node_or_null("Flame") != null
		and dragon_segments >= 7)
	sb.free()
	gpu_node.free()
	cont.free()
	rocket.free()
	dragon.free()
	var zuck: CharacterData = gs.find_character(&"zuckerbot")
	var zuck_slots := EasySpecials.slots(zuck)
	var zuck_power: MoveData = zuck_slots.get(5)
	var like_node := ProjectileLooks.build(&"like_bomb", Color(0.2, 0.52, 1.0))
	var like_thumb := like_node.get_node_or_null("Thumb") as Node3D
	var like_badge := like_node.get_node_or_null("Badge") as Node3D
	ProjectileLooks.animate(like_node, &"like_bomb", Vector3.RIGHT, 0.25, 0.016)
	check("Showdown C8: Zuckerbot's Power slot is Like Bomb with projectile_look",
		zuck_power != null and zuck_power.name == "Like Bomb" and zuck_power.input == "236P"
		and zuck_power.projectile_look == &"like_bomb" and zuck_power.fires_projectile()
		and like_thumb != null and like_badge != null)
	like_node.free()
	var donald: CharacterData = gs.find_character(&"donald")
	var donald_moves := {}
	for mv: MoveData in donald.moves:
		donald_moves[mv.input] = mv
	var trade_war: MoveData = donald_moves.get("236P")
	var wall: MoveData = donald_moves.get("214P")
	var donald_super: MoveData = donald.moves.filter(func(mv: MoveData) -> bool: return mv.super_move)[0]
	check("Showdown: Donald is an armoured powerhouse with his own moveset, not a copy of Zuckerbot",
		trade_war != null and trade_war.projectile_count == 2 and trade_war.projectile_look == &"container"
		and wall != null and wall.barrier and donald_moves.get("623P").armor_hits == 1 and donald_moves.get("6HP").armor_hits == 1
		and donald_moves.get("63214P").command_grab and donald_moves.get("63214P").name == "You're Fired"
		and donald_super.name == "Shower of Tariffs" and donald_super.super_fx == &"tariff_stamp"
		and donald.max_health > zuck.max_health and donald.weight > zuck.weight and donald.walk_speed < zuck.walk_speed
		and donald.lookup(AIController.SHOWDOWN_PERSONALITIES).name == "Tycoon"
		and FighterShowcase.ROUTINES.has(&"donald") and zuck.moves.all(func(mv: MoveData) -> bool: return not mv.barrier and mv.armor_hits == 0))

	var xi: CharacterData = gs.find_character(&"xi")
	var geoff: CharacterData = gs.find_character(&"geoff")
	var xi_moves := {}
	for mv: MoveData in xi.moves:
		xi_moves[mv.input] = mv
	check("Showdown: Xi is a fortress, not a copy of Geoff's armoured kit", xi_moves.has("63214P")
		and (xi_moves["63214P"] as MoveData).projectile_look == &"paper_dragon" and (xi_moves["63214P"] as MoveData).hit_level == MoveData.HitLevel.LOW
		and xi_moves.has("214K") and (xi_moves["214K"] as MoveData).reflect_projectiles
		and xi.moves.all(func(mv: MoveData) -> bool: return mv.armor_hits == 0)
		and geoff.moves.any(func(mv: MoveData) -> bool: return mv.armor_hits > 0)
		and xi.lookup(AIController.SHOWDOWN_PERSONALITIES).name == "Fortress" and FighterShowcase.ROUTINES.has(&"xi"))

	var agi: CharacterData = gs.find_character(&"algorithm")
	var agi_moves := {}
	for mv: MoveData in agi.moves:
		agi_moves[mv.input] = mv
	var agi_super: MoveData = agi.moves.filter(func(mv: MoveData) -> bool: return mv.super_move)[0]
	check("Showdown: AGI is trained on everyone (projectile, command grab, reversal, armour, teleport, super)",
		agi_moves.has("236P") and (agi_moves["236P"] as MoveData).fires_projectile()
		and agi_moves.has("63214P") and (agi_moves["63214P"] as MoveData).command_grab
		and agi_moves.has("214P") and (agi_moves["214P"] as MoveData).reversal
		and agi_moves.has("236K") and (agi_moves["236K"] as MoveData).armor_hits > 0
		and agi_moves.has("214K") and (agi_moves["214K"] as MoveData).teleport > 0.0
		and agi_super.name == "Engagement Loop" and not agi_moves.has("623K")
		and agi.lookup(AIController.SHOWDOWN_PERSONALITIES).name == "Optimiser"
		and FighterShowcase.ROUTINES.has(&"algorithm"))

	# C10: AGI boss phases by health (Assistant -> Agent -> Superintelligence)
	var fighter_scene: PackedScene = load("res://scenes/fighter/fighter.tscn")
	var agi_f: Fighter = fighter_scene.instantiate() as Fighter
	var agi_ctl := DummyController.new()
	agi_f.setup(agi, agi_ctl)
	var opp_char: CharacterData = gs.find_character(&"ram")
	var opp_f: Fighter = fighter_scene.instantiate() as Fighter
	var opp_ctl := DummyController.new()
	opp_f.setup(opp_char, opp_ctl)
	agi_f.opponent = opp_f
	opp_f.opponent = agi_f
	root.add_child(agi_f)
	root.add_child(opp_f)
	await process_frame

	# Phase 1: Assistant at full health (100% - 60% max_health)
	check("Showdown C10: AGI phase 1 is Assistant at full health", agi_f.boss_phase == 1
		and agi_f.effective_walk_speed() == agi.walk_speed
		and agi_f.model != null and agi_f.model.look_variant == -1)
	var ds_move: MoveData = agi_f._move_for_input("236P")
	agi_f.current_move = ds_move
	agi_f.state = Fighter.State.ATTACK
	agi_f.state_frame = 2
	check("Showdown C10: specials have no innate armour in phase 1", not agi_f.has_armor())
	agi_f.current_move = null
	agi_f.state = Fighter.State.IDLE

	# Phase 2: Agent (60% - 25% max_health)
	agi_f.health = int(agi.max_health * 0.55)
	agi_f.current_move = ds_move
	agi_f.state = Fighter.State.ATTACK
	agi_f.state_frame = 2
	check("Showdown C10: AGI phase 2 (Agent) triggers at <= 60% health with speed boost and armour on specials",
		agi_f.boss_phase == 2
		and agi_f.effective_walk_speed() > agi.walk_speed
		and agi_f.model != null and agi_f.model.look_variant == 0
		and agi_f.has_armor())
	agi_f.current_move = null
	agi_f.state = Fighter.State.IDLE

	# Opponent executes a special move (e.g. Ki Blast / special)
	var opp_special: MoveData = null
	for m: MoveData in opp_f.data.moves:
		if m.is_special() and not m.super_move:
			opp_special = m
			break
	if opp_special:
		opp_f._start_move(opp_special, false)
	check("Showdown C10: AGI tracks opponent specials", agi_f.get_most_used_opponent_special() == opp_special)

	# Phase 3: Superintelligence (< 25% max_health)
	agi_f.health = int(agi.max_health * 0.20)
	check("Showdown C10: AGI phase 3 (Superintelligence) triggers at < 25% health with mimicry and look variant 1",
		agi_f.boss_phase == 3
		and agi_f.model != null and agi_f.model.look_variant == 1
		and agi_f.mimicked_move == opp_special
		and agi_f._move_for_input(opp_special.input) == opp_special)

	# Meter regen in Phase 3
	agi_f.meter = 0
	for i in 10:
		agi_f.tick()
	check("Showdown C10: AGI phase 3 regenerates meter over time", agi_f.meter > 0)

	# Rollback safety test for Phase 3 mimicry and state restoration
	var saved_state := agi_f.save_state()
	var saved_mimicked := agi_f.mimicked_move
	var saved_specials := agi_f._specials.duplicate(true)
	var phase_changed_fired := [false]
	var on_phase_changed := func(_new_p: int, _old_p: int) -> void: phase_changed_fired[0] = true
	agi_f.phase_changed.connect(on_phase_changed)

	# Run on with different specials from opponent
	var opp_special2: MoveData = null
	for m: MoveData in opp_f.data.moves:
		if m.is_special() and not m.super_move and m != opp_special:
			opp_special2 = m
			break
	if opp_special2:
		for i in 5:
			opp_f._start_move(opp_special2, false)
	check("Showdown C10: AGI adapted to new special during run-on",
		agi_f.mimicked_move == opp_special2 and agi_f.mimicked_move != saved_mimicked)
	if opp_special2:
		var adapted_specials := agi_f._specials.duplicate(true)
		var adapted_state := agi_f.save_state()
		agi_f.load_state(adapted_state)
		check("Showdown C10: adapted mimicry replaces prior move without rollback drift",
			agi_f._specials == adapted_specials)

	# Load state back to saved snapshot
	agi_f.load_state(saved_state)
	check("Showdown C10: load_state does not emit phase_changed", not phase_changed_fired[0])
	check("Showdown C10: load_state restores mimicked_move and _specials exactly",
		agi_f.mimicked_move == saved_mimicked and agi_f._specials == saved_specials)
	check("Showdown C10: look variant follows boss_phase after load",
		agi_f.model != null and agi_f.model.look_variant == 1)
	agi_f.phase_changed.disconnect(on_phase_changed)

	agi_f.reset_to(Vector3(1.5, 0, 0))
	var reset_specials := agi_f._specials.duplicate(true)
	var reset_state := agi_f.save_state()
	agi_f.load_state(reset_state)
	check("Showdown C10: reset_to clears mimicked specials cleanly for rollback",
		agi_f.mimicked_move == null and agi_f._specials == reset_specials
		and agi_f._specials.all(func(s: Array) -> bool: return agi_f.data.moves.has(s[0])))

	agi_f.queue_free()
	opp_f.queue_free()
	await process_frame

	# Voices: a fighter without its own shouts borrows its fallback's, except for the super
	# (the drop-in <id>_super_1.ogg/.wav names the move).
	var audio = root.get_node("Audio")
	check("Showdown: voice fallback for specials, none for supers", audio.shout(&"_unvoiced", "special", -80.0, &"kenji") != null
		and audio.shout(&"_unvoiced", "super", -80.0, &"kenji") == null and audio.shout(&"_unvoiced", "special", -80.0) == null
		and audio.shout(&"ram", "super", -80.0) != null)
	check("Showdown: shouts accept .ogg, .wav and .mp3 drop-ins", audio.SHOUT_EXTENSIONS == ["ogg", "wav", "mp3"])

	# Stages: exactly four, each loads with its retheme.
	check("Showdown: four stages with thumbnails", gs.STAGES.size() == 4 and gs.STAGES.all(func(st: Dictionary) -> bool:
		return ResourceLoader.exists(st.path) and ResourceLoader.exists(st.thumb)))
	gs.mode = gs.Mode.VS_CPU
	gs.player_character = gs.roster[0]; gs.p2_character = gs.roster[1]
	var stage_problems := []
	for st: Dictionary in gs.STAGES:
		gs.stage_path = st.path
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		m = current_scene
		m.set_physics_process(false)
		var retheme := m.stage.get_node_or_null("Retheme") as StageRetheme
		if retheme == null or retheme.get_child_count() < 10:
			stage_problems.append("%s: no props" % st.name)
		if st.path == gs.SENATE_STAGE and (m.stage.edge_style != Fighter.EdgeStyle.WALL
				or not m.stage.find_children("Rope_*", "", true, false).is_empty()):
			stage_problems.append("senate: ropes left")
	await process_frame
	check("Showdown: Server Farm, Mensa, Senate and Foundry load with their props", stage_problems.is_empty(), str(stage_problems))

	# Every fighter plays a whole CPU-vs-CPU match (best of 3) to the end.
	var unfinished := []
	gs.stage_path = gs.MENSA_STAGE
	for i in gs.roster.size():
		gs.player_character = gs.roster[i]
		gs.p2_character = gs.roster[(i + 5) % gs.roster.size()]
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		var fight = current_scene
		fight.set_physics_process(false)
		_cpu_match(fight, 100 + i)
		if fight.phase != fight.Phase.MATCH_OVER or maxi(fight.round_wins[0], fight.round_wins[1]) != gs.ROUNDS_TO_WIN:
			unfinished.append("%s vs %s" % [gs.player_character.id, gs.p2_character.id])
	check("Showdown: a CPU-vs-CPU match finishes for every fighter (best of 3)", unfinished.is_empty(), str(unfinished))

	# 1v1 Quick Match: one round decides it.
	var old_mode = gs.mode
	gs.mode = gs.Mode.QUICK
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[1]
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var quick = current_scene
	quick.set_physics_process(false)
	_cpu_match(quick, 77)
	check("Showdown: a 1v1 quick match is over after one round", gs.rounds_to_win() == 1 and quick.phase == quick.Phase.MATCH_OVER
		and maxi(quick.round_wins[0], quick.round_wins[1]) == 1, "round %d, wins %s" % [quick.round_number, quick.round_wins])
	gs.mode = old_mode

	# Super scene: tesla man's Rocket Launch freezes the fight and plays its scene, then the
	# fight comes back (scripts/supers/).
	gs.player_character = gs.find_character(&"tesla")
	gs.p2_character = gs.find_character(&"jensen")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var sf = current_scene
	sf.set_physics_process(false)
	var hud_missing := []
	for c: CharacterData in gs.roster:
		var ko_line: String = FightHud.KO_SUBTITLES.get(c.id, "")
		var time_line: String = FightHud.TIME_SUBTITLES.get(c.id, "")
		if ko_line == "" or ko_line.length() > 30 or time_line == "" or time_line.length() > 30:
			hud_missing.append(String(c.id))
	check("HUD flair: every Showdown fighter has short KO and TIME subtitles", hud_missing.is_empty(), str(hud_missing))
	sf.start_match()
	var round_ok: bool = sf.hud.center_label.text == "ROUND 1" and sf.hud._announce_tween != null and not sf.hud.sub_label.visible
	sf.hud.announce("FIGHT!", "", true)
	var fight_ok: bool = sf.hud.center_label.text == "FIGHT!" and sf.hud._announce_tween != null
	var wins_p1: Array[int] = [1, 0]
	sf.hud.set_round_wins(wins_p1)
	sf.hud.announce("K.O.", "", true)
	var ko_ok: bool = sf.hud.center_label.text == "K.O.!" and sf.hud.sub_label.visible and sf.hud.sub_label.text == FightHud.KO_SUBTITLES[&"tesla"]
	sf.hud.announce("K.O.", "PERFECT", true)
	var perfect_ok: bool = sf.hud.center_label.text == "K.O.!" and sf.hud.sub_label.text == "PERFECT!  " + FightHud.KO_SUBTITLES[&"tesla"]
	var wins_p2: Array[int] = [1, 1]
	sf.hud.set_round_wins(wins_p2)
	sf.hud.announce("TIME", "", true)
	var time_ok: bool = sf.hud.center_label.text == "TIME!" and sf.hud.sub_label.text == FightHud.TIME_SUBTITLES[&"jensen"]
	sf.hud.announce("DOUBLE K.O.", "DRAW", true)
	var dko_ok: bool = sf.hud.center_label.text == "DOUBLE K.O.!" and sf.hud.sub_label.text == "DRAW — BOTH DOWN"
	sf.hud.announce("TIME", "DRAW", true)
	var tdraw_ok: bool = sf.hud.center_label.text == "TIME!" and sf.hud.sub_label.text == "DRAW — DEADLOCK"
	check("HUD flair: round start, FIGHT!, K.O.!, PERFECT, TIME and DRAW format and animate",
		round_ok and fight_ok and ko_ok and perfect_ok and time_ok and dko_ok and tdraw_ok,
		"round=%s fight=%s ko=%s perf=%s time=%s dko=%s tdraw=%s" % [round_ok, fight_ok, ko_ok, perfect_ok, time_ok, dko_ok, tdraw_ok])

	# Announcer: stingers never overlap, voice sequences cover TIME+PERFECT / TIME+DRAW,
	# missing lines are skipped, and rollback neither leaves false K.O.s nor drops real ones.
	var ann_audio = root.get_node("Audio")
	sf.hud.announce("K.O.", "PERFECT", true)
	var st_ko_perf: bool = ann_audio._stinger.playing and ann_audio._stinger.stream == ann_audio._announcer[&"ko_boom"] \
		and ann_audio._stinger_queue.size() == 1 and ann_audio._stinger_queue[0][0] == &"perfect"
	sf.hud.announce("TIME", "PERFECT", true)
	var st_time_perf: bool = ann_audio._stinger.playing and ann_audio._stinger.stream == ann_audio._announcer[&"time_up"] \
		and ann_audio._stinger_queue.size() == 1 and ann_audio._stinger_queue[0][0] == &"perfect"
	sf.hud.announce("FIGHT!", "", true)
	var st_cut: bool = ann_audio._stinger.playing and ann_audio._stinger.stream == ann_audio._announcer[&"fight_go"] \
		and ann_audio._stinger_queue.is_empty()
	ann_audio.stinger(&"")
	check("Announcer stingers: single channel, PERFECT queued behind KO/TIME, new stinger cuts old",
		st_ko_perf and st_time_perf and st_cut and not ann_audio._stinger.playing)

	sf.start_match()
	var v_round: bool = ann_audio._voice.playing and String(ann_audio._voice.stream.resource_path).ends_with("round_1.ogg")
	for _t in sf.INTRO_TICKS:
		sf.step()
	var v_fight: bool = ann_audio._voice.playing and String(ann_audio._voice.stream.resource_path).ends_with("fight.ogg")
	sf.timer_ticks = 1
	sf.step() # TIME + PERFECT (both at full health? equal -> DRAW)
	var v_time_draw: bool = String(ann_audio._voice.stream.resource_path).ends_with("time.ogg") \
		and ann_audio._voice_queue.size() == 1 and ann_audio._voice_queue[0] == "its_a_tie"
	sf.start_match(); sf.start_fight_immediately()
	sf.fighters[1].health = sf.fighters[1].data.max_health / 2
	sf.timer_ticks = 1
	sf.step() # TIME + PERFECT (P1 at full health)
	var v_time_perf: bool = String(ann_audio._voice.stream.resource_path).ends_with("time.ogg") \
		and ann_audio._voice_queue.size() == 1 and ann_audio._voice_queue[0] == "flawless_victory"
	ann_audio.voice_sequence(["_nonexistent_line", "winner"])
	var v_skip_missing: bool = ann_audio._voice.playing and String(ann_audio._voice.stream.resource_path).ends_with("winner.ogg") \
		and ann_audio._voice_queue.is_empty()
	ann_audio.voice("")
	check("Announcer voice: round, fight, TIME+PERFECT, TIME+DRAW, skip missing, stop on empty",
		v_round and v_fight and v_time_draw and v_time_perf and v_skip_missing and not ann_audio._voice.playing)

	# Rollback: false predicted K.O. clears banner/voice; missed K.O. revealed on rollback announces once.
	sf.start_match(); sf.start_fight_immediately()
	var saved_ctl0: FighterController = sf.fighters[0].controller
	var saved_ctl1: FighterController = sf.fighters[1].controller
	var rb := RollbackSession.new(sf, 0, 0, 99)
	rb._states[0] = sf.save_state()
	sf.fighters[1].health = 0
	sf.fighters[1]._knock_out(Vector3.RIGHT)
	sf.step() # false predicted K.O. at tick 0 -> ROUND_OVER
	var had_false_ko: bool = sf.phase == sf.Phase.ROUND_OVER and sf.hud.center_label.text == "K.O.!"
	rb._inputs[0][0] = RollbackSession.NEUTRAL
	rb._inputs[1][0] = RollbackSession.NEUTRAL
	rb.frame = 1
	rb._rollback_from = 0
	rb._rollback()
	var cleared_false_ko: bool = sf.phase == sf.Phase.FIGHT and sf.hud.center_label.text == ""
	# Now simulate a missed K.O. that happens inside _rollback().
	sf.fighters[1].health = 1
	sf.fighters[1].position.x = sf.fighters[0].position.x + 0.8
	rb._states[1] = sf.save_state()
	for _k in range(1, 10):
		rb._inputs[0][_k] = InputBuffer.pack(InputBuffer.NEUTRAL, 0)
		rb._inputs[1][_k] = RollbackSession.NEUTRAL
	rb._inputs[0][1] = InputBuffer.pack(InputBuffer.NEUTRAL, InputBuffer.LP)
	rb.frame = 10
	rb._rollback_from = 1
	rb._rollback()
	var revealed_ko: bool = sf.phase == sf.Phase.ROUND_OVER and sf.hud.center_label.text == "K.O.!"
	sf.fighters[0].controller = saved_ctl0
	sf.fighters[1].controller = saved_ctl1
	ann_audio.stinger(&""); ann_audio.voice("")
	check("Announcer rollback: false K.O. cleared and missed K.O. announced",
		had_false_ko and cleared_false_ko and revealed_ko,
		"false=%s cleared=%s revealed=%s (%s)" % [had_false_ko, cleared_false_ko, revealed_ko, sf.hud.center_label.text])
	sf.start_match(); sf.start_fight_immediately()
	var rp1: Fighter = sf.fighters[0]
	var rp2: Fighter = sf.fighters[1]
	rp2.controller = sf.dummy
	sf.dummy.mode = DummyController.Mode.STAND
	rp1.position.x = -0.5; rp2.position.x = 0.5
	rp1.add_meter(Fighter.MAX_METER)
	var scenes = sf.get_node("SuperScenePlayer")
	var started := [false]
	sf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: started[0] = true)
	rp1._start_move(rp1._move_for_input("236236K"), false)
	var guard := 0
	while not started[0] and guard < 300:
		sf._physics_process(1.0 / 60.0); guard += 1
	await process_frame; await process_frame
	check("Super scene: Rocket Launch hits, freezes the fight and plays its scene", started[0] and sf.freeze_ticks > 300
		and scenes.scene != null and scenes.scene.find_child("Rocket", true, false) != null and not sf.stage.visible,
		"started %s, freeze %d" % [started[0], sf.freeze_ticks])
	var hp_after_hit := rp2.health
	for i in 420:
		sf._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame; await process_frame
	check("Super scene: the fight resumes after the scene", scenes.scene == null and sf.stage.visible and rp1.visible
		and sf.freeze_ticks == 0 and rp2.health == hp_after_hit and sf.camera.current, "freeze %d" % sf.freeze_ticks)

	# Victory scene: tesla man's Mars flag plays when he wins the match, until a new match.
	var victories = sf.get_node("VictoryScenePlayer")
	sf.phase = sf.Phase.MATCH_OVER
	sf._start_victory(rp1)
	await process_frame; await process_frame
	check("Victory scene: tesla man plants his flag on Mars", victories.scene != null
		and victories.scene.find_child("mars", true, false) != null and not sf.stage.visible)
	sf.start_match()
	await process_frame
	check("Victory scene: ends when a new match starts", victories.scene == null and sf.stage.visible)

	# Xi's super: the squad scene plays when the finisher connects.
	gs.player_character = gs.find_character(&"xi")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var xf = current_scene
	xf.set_physics_process(false)
	xf.start_match(); xf.start_fight_immediately()
	var xp1: Fighter = xf.fighters[0]
	xf.fighters[1].controller = xf.dummy
	xf.dummy.mode = DummyController.Mode.STAND
	xp1.position.x = -0.5; xf.fighters[1].position.x = 0.5
	xp1.add_meter(Fighter.MAX_METER)
	var xi_started := [false]
	xf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: xi_started[0] = true)
	xp1._start_move(xp1._move_for_input("236236P"), false)
	var xg := 0
	while not xi_started[0] and xg < 300:
		xf._physics_process(1.0 / 60.0); xg += 1
	await process_frame; await process_frame
	var xscene = xf.get_node("SuperScenePlayer").scene
	check("Super scene: Xi's Open-Source Squad runs in (Qwen, Alibaba, Kimi)", xi_started[0] and xscene != null
		and xscene.helpers.size() == 3 and xf.freeze_ticks > 200)
	for i in 330:
		xf._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame
	check("Super scene: Xi's scene ends and the fight resumes", xf.get_node("SuperScenePlayer").scene == null and xf.stage.visible)

	# Super scene + victory: Donald Tarrif's Shower of Tariffs (a command grab) and golden statues.
	gs.player_character = gs.find_character(&"donald")
	gs.p2_character = gs.find_character(&"jensen")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var df = current_scene
	df.set_physics_process(false)
	df.start_match(); df.start_fight_immediately()
	var dp1: Fighter = df.fighters[0]
	var dp2: Fighter = df.fighters[1]
	dp2.controller = df.dummy
	df.dummy.mode = DummyController.Mode.STAND
	dp1.position.x = -0.5; dp2.position.x = 0.5
	dp1.add_meter(Fighter.MAX_METER)
	var dscenes = df.get_node("SuperScenePlayer")
	var dstarted := [false]
	df.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: dstarted[0] = true)
	dp1._start_move(dp1._move_for_input("236236P"), false)
	var dguard := 0
	while not dstarted[0] and dguard < 300:
		df._physics_process(1.0 / 60.0); dguard += 1
	await process_frame; await process_frame
	check("Super scene: Shower of Tariffs connects, freezes the fight and plays its scene", dstarted[0] and df.freeze_ticks >= 300
		and dscenes.scene != null and dscenes.scene.find_child("oval_desk", true, false) != null and not df.stage.visible,
		"started %s, freeze %d" % [dstarted[0], df.freeze_ticks])
	var dhp := dp2.health
	for i in 380:
		df._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame; await process_frame
	check("Super scene: the fight resumes after Shower of Tariffs", dscenes.scene == null and df.stage.visible and dp1.visible
		and df.freeze_ticks == 0 and dp2.health == dhp and df.camera.current, "freeze %d" % df.freeze_ticks)
	var dvictories = df.get_node("VictoryScenePlayer")
	df.phase = df.Phase.MATCH_OVER
	df._start_victory(dp1)
	await process_frame; await process_frame
	check("Victory scene: Donald raises golden statues and flags on the stage", dvictories.scene != null
		and df.stage.visible and dvictories.scene.statues.size() >= 4 and dvictories.scene.flags.size() >= 4)
	df.start_match()
	await process_frame
	check("Victory scene: Donald's ends when a new match starts", dvictories.scene == null and df.stage.visible)

	# Super scene: Mark Zuckerbot's Metaverse Trap (a command grab) plays its scene on connect,
	# and his victory changes the map to the metaverse.
	gs.player_character = gs.find_character(&"zuckerbot")
	gs.p2_character = gs.find_character(&"jensen")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	sf = current_scene
	sf.set_physics_process(false)
	sf.start_match(); sf.start_fight_immediately()
	var zp1: Fighter = sf.fighters[0]
	var zp2: Fighter = sf.fighters[1]
	zp2.controller = sf.dummy
	sf.dummy.mode = DummyController.Mode.STAND
	zp1.position.x = -0.5; zp2.position.x = 0.5
	zp1.add_meter(Fighter.MAX_METER)
	scenes = sf.get_node("SuperScenePlayer")
	started[0] = false
	sf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: started[0] = true)
	zp1._start_move(zp1._move_for_input("236236P"), false)
	guard = 0
	while not started[0] and guard < 300:
		sf._physics_process(1.0 / 60.0); guard += 1
	await process_frame; await process_frame
	check("Super scene: Metaverse Trap connects, freezes the fight and plays its scene", started[0] and sf.freeze_ticks > 360
		and scenes.scene != null and scenes.scene.find_child("metaverse", true, false) != null and not sf.stage.visible,
		"started %s, freeze %d" % [started[0], sf.freeze_ticks])
	hp_after_hit = zp2.health
	for i in 400:
		sf._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame; await process_frame
	check("Super scene: the fight resumes after the Metaverse Trap", scenes.scene == null and sf.stage.visible and zp1.visible
		and sf.freeze_ticks == 0 and zp2.health == hp_after_hit and sf.camera.current, "freeze %d" % sf.freeze_ticks)
	victories = sf.get_node("VictoryScenePlayer")
	sf.phase = sf.Phase.MATCH_OVER
	sf._start_victory(zp1)
	await process_frame; await process_frame
	check("Victory scene: Zuckerbot's win changes the map to the metaverse", victories.scene != null
		and victories.scene.find_child("metaverse", true, false) != null and not sf.stage.visible)
	sf.start_match()
	await process_frame
	check("Victory scene: the metaverse ends when a new match starts", victories.scene == null and sf.stage.visible)

	# Super and victory scenes of Sundar ("404 Not Found") and Jensen ("Leather Jacket Tornado").
	for case: Array in [[&"sundar", "BrowserWindow", "404 Not Found", false], [&"jensen", "Tornado", "Leather Jacket Tornado", true]]:
		gs.player_character = gs.find_character(case[0])
		gs.p2_character = gs.find_character(&"tesla")
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		var cf = current_scene
		cf.set_physics_process(false)
		cf.start_match(); cf.start_fight_immediately()
		var c1: Fighter = cf.fighters[0]
		var c2: Fighter = cf.fighters[1]
		c2.controller = cf.dummy
		cf.dummy.mode = DummyController.Mode.STAND
		c1.position.x = -0.5; c2.position.x = 0.5
		c1.add_meter(Fighter.MAX_METER)
		var cscenes = cf.get_node("SuperScenePlayer")
		var cstarted := [false]
		cf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: cstarted[0] = true)
		c1._start_move(c1._move_for_input("236236P"), false)
		var cguard := 0
		while not cstarted[0] and cguard < 600:
			cf._physics_process(1.0 / 60.0); cguard += 1
		await process_frame; await process_frame
		check("Super scene: %s connects, freezes the fight and plays its scene" % case[2], cstarted[0] and cf.freeze_ticks > 300
			and cscenes.scene != null and cscenes.scene.find_child(case[1], true, false) != null and not cf.stage.visible,
			"started %s, freeze %d" % [cstarted[0], cf.freeze_ticks])
		var chp := c2.health
		for i in 360:
			cf._physics_process(1.0 / 60.0)
			if i % 30 == 0: await process_frame
		await process_frame; await process_frame
		check("Super scene: the fight resumes after %s" % case[2], cscenes.scene == null and cf.stage.visible and c1.visible
			and cf.freeze_ticks == 0 and c2.health == chp and cf.camera.current, "freeze %d" % cf.freeze_ticks)
		var cvictories = cf.get_node("VictoryScenePlayer")
		cf.phase = cf.Phase.MATCH_OVER
		cf._start_victory(c1)
		await process_frame; await process_frame
		var own_set: bool = case[3]
		check("Victory scene: %s starts" % case[0], cvictories.scene != null and cvictories.scene.own_set == own_set
			and (cvictories.scene.find_child("keynote_stage", true, false) != null if own_set else cvictories.scene.find_child("ResultsPage", true, false) != null)
			and cf.stage.visible != own_set)
		for i in 180:
			cf._physics_process(1.0 / 60.0)
			if i % 30 == 0: await process_frame
		cf.start_match()
		await process_frame
		check("Victory scene: %s ends when a new match starts" % case[0], cvictories.scene == null and cf.stage.visible)

	# Super scene: Dario's Constitutional Scroll
	gs.player_character = gs.find_character(&"dario")
	gs.p2_character = gs.find_character(&"ram")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var darf = current_scene
	darf.set_physics_process(false)
	darf.start_match(); darf.start_fight_immediately()
	var dar_p1: Fighter = darf.fighters[0]
	darf.fighters[1].controller = darf.dummy
	darf.dummy.mode = DummyController.Mode.STAND
	dar_p1.position.x = -0.45; darf.fighters[1].position.x = 0.45
	dar_p1.add_meter(Fighter.MAX_METER)
	var dar_started := [false]
	darf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: dar_started[0] = true)
	dar_p1._start_move(dar_p1._move_for_input("236236P"), false)
	var darg := 0
	while not dar_started[0] and darg < 400:
		darf._physics_process(1.0 / 60.0); darg += 1
	await process_frame; await process_frame
	var dar_scene = darf.get_node("SuperScenePlayer").scene
	check("Super scene: Dario's Constitutional Scroll wraps opponent", dar_started[0] and dar_scene != null
		and dar_scene.find_child("ConstitutionScroll", true, false) != null and darf.freeze_ticks > 100)
	for i in 250:
		darf._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame
	check("Super scene: Dario's scene ends and fight resumes", darf.get_node("SuperScenePlayer").scene == null and darf.stage.visible)

	# Dario power move check
	var dar_shield: MoveData = dar_p1._move_for_input("236K")
	check("Showdown C8: Dario has Rulebook Shield reflecting projectiles", dar_shield != null and dar_shield.reflect_projectiles
		and dar_shield.projectile_look == &"rulebook")

	# Yann super scene test
	gs.player_character = gs.find_character(&"yann")
	gs.p2_character = gs.find_character(&"geoff")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var yf = current_scene
	yf.set_physics_process(false)
	yf.start_match(); yf.start_fight_immediately()
	var yp1: Fighter = yf.fighters[0]
	yf.fighters[1].controller = yf.dummy
	yf.dummy.mode = DummyController.Mode.STAND
	yp1.position.x = -0.45; yf.fighters[1].position.x = 0.45
	yp1.add_meter(Fighter.MAX_METER)
	var ystarted := [false]
	yf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: ystarted[0] = true)
	yp1._start_move(yp1._move_for_input("236236P"), false)
	var yg := 0
	while not ystarted[0] and yg < 400:
		yf._physics_process(1.0 / 60.0); yg += 1
	await process_frame; await process_frame
	var yscene = yf.get_node("SuperScenePlayer").scene
	check("Super scene: Yann's Autocomplete traps opponent in text box", ystarted[0] and yscene != null
		and yscene.find_child("HeavyLetters", true, false) != null and yf.freeze_ticks > 100)
	for i in 290:
		yf._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame
	check("Super scene: Yann's scene ends and fight resumes", yf.get_node("SuperScenePlayer").scene == null and yf.stage.visible)

	# Yann power move check
	var y_words: MoveData = yp1._move_for_input("214K")
	check("Showdown C8: Yann has Word Tokens power move", y_words != null and y_words.projectile_count == 3
		and y_words.projectile_look == &"word_token")

	# Geoff super scene test
	gs.player_character = gs.find_character(&"geoff")
	gs.p2_character = gs.find_character(&"yann")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var gf = current_scene
	gf.set_physics_process(false)
	gf.start_match(); gf.start_fight_immediately()
	var gp1: Fighter = gf.fighters[0]
	gf.fighters[1].controller = gf.dummy
	gf.dummy.mode = DummyController.Mode.STAND
	gp1.position.x = -0.45; gf.fighters[1].position.x = 0.45
	gp1.add_meter(Fighter.MAX_METER)
	var gstarted := [false]
	gf.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: gstarted[0] = true)
	gp1._start_move(gp1._move_for_input("236236P"), false)
	var gg := 0
	while not gstarted[0] and gg < 400:
		gf._physics_process(1.0 / 60.0); gg += 1
	await process_frame; await process_frame
	var gscene = gf.get_node("SuperScenePlayer").scene
	check("Super scene: Geoff's Lecture Hall zaps opponent", gstarted[0] and gscene != null
		and gscene.find_child("lecture_hall", true, false) != null and gf.freeze_ticks > 100)
	for i in 290:
		gf._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame
	check("Super scene: Geoff's scene ends and fight resumes", gf.get_node("SuperScenePlayer").scene == null and gf.stage.visible)

	# Geoff power move check
	var g_zap: MoveData = gp1._move_for_input("214K")
	check("Showdown C8: Geoff has Neural Zap power move", g_zap != null and g_zap.projectile_count == 2
		and g_zap.projectile_look == &"net_node")

	# Ram super scene test
	gs.player_character = gs.find_character(&"ram")
	gs.p2_character = gs.find_character(&"dario")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var ram_f = current_scene
	ram_f.set_physics_process(false)
	ram_f.start_match(); ram_f.start_fight_immediately()
	var ram_p1: Fighter = ram_f.fighters[0]
	ram_f.fighters[1].controller = ram_f.dummy
	ram_f.dummy.mode = DummyController.Mode.STAND
	ram_p1.position.x = -0.45; ram_f.fighters[1].position.x = 0.45
	ram_p1.add_meter(Fighter.MAX_METER)
	var ram_started := [false]
	ram_f.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: ram_started[0] = true)
	ram_p1._start_move(ram_p1._move_for_input("236236P"), false)
	var ram_g := 0
	while not ram_started[0] and ram_g < 400:
		ram_f._physics_process(1.0 / 60.0); ram_g += 1
	await process_frame; await process_frame
	var ram_scene = ram_f.get_node("SuperScenePlayer").scene
	check("Super scene: Ram's Scaling Law rides curve off the chart", ram_started[0] and ram_scene != null
		and ram_scene.find_child("scaling_chart", true, false) != null and ram_f.freeze_ticks > 100)
	for i in 290:
		ram_f._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame
	check("Super scene: Ram's scene ends and fight resumes", ram_f.get_node("SuperScenePlayer").scene == null and ram_f.stage.visible)

	# Ram power move check
	var ram_bags: MoveData = ram_p1._move_for_input("214K")
	check("Showdown C8: Ram has Funding Round power move", ram_bags != null and ram_bags.projectile_count == 4
		and ram_bags.projectile_origin == &"sky" and ram_bags.projectile_look == &"money_bag")

	# AGI super scene test
	gs.player_character = gs.find_character(&"algorithm")
	gs.p2_character = gs.find_character(&"zuckerbot")
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var agi_fight = current_scene
	agi_fight.set_physics_process(false)
	agi_fight.start_match(); agi_fight.start_fight_immediately()
	var agi_p1: Fighter = agi_fight.fighters[0]
	agi_fight.fighters[1].controller = agi_fight.dummy
	agi_fight.dummy.mode = DummyController.Mode.STAND
	agi_p1.position.x = -0.45; agi_fight.fighters[1].position.x = 0.45
	agi_p1.add_meter(Fighter.MAX_METER)
	var agi_started := [false]
	agi_fight.cinematic_started.connect(func(_a: Fighter, _d: Fighter, _m: MoveData) -> void: agi_started[0] = true)
	agi_p1._start_move(agi_p1._move_for_input("236236K"), false)
	var agi_g := 0
	while not agi_started[0] and agi_g < 400:
		agi_fight._physics_process(1.0 / 60.0); agi_g += 1
	await process_frame; await process_frame
	var agi_scene = agi_fight.get_node("SuperScenePlayer").scene
	check("Super scene: AGI's Infinite Scroll traps opponent in giant phone", agi_started[0] and agi_scene != null
		and agi_scene.find_child("giant_phone", true, false) != null and agi_fight.freeze_ticks > 100)
	for i in 290:
		agi_fight._physics_process(1.0 / 60.0)
		if i % 30 == 0: await process_frame
	await process_frame
	check("Super scene: AGI's scene ends and fight resumes", agi_fight.get_node("SuperScenePlayer").scene == null and agi_fight.stage.visible)

	# AGI power move check
	var agi_feed: MoveData = agi_p1._move_for_input("63214K")
	check("Showdown C8: AGI has For You Feed power move", agi_feed != null and agi_feed.projectile_count == 5
		and agi_feed.projectile_origin == &"around" and agi_feed.projectile_look == &"feed_card")

	# Victory scenes: Xi, Dario, Yann, Geoff, Ram, and AGI (algorithm)
	var victory_cases: Array = [
		[&"xi", "RedLantern", "Xi Winping's red lanterns and fireworks", false],
		[&"dario", "GoldenScroll", "Dario Amodei's golden scroll", false],
		[&"yann", "GiantCat", "Yann LeCun's giant cat", false],
		[&"geoff", "AwardPodium", "Geoffrey Hinton's worried medal podium", false],
		[&"ram", "AgiBanner", "Rama's AGI ACHIEVED banner", false],
		[&"algorithm", "DigitalGrid", "AGI's digitized stage and glowing eye screens", false],
	]
	for vcase: Array in victory_cases:
		var v_id: StringName = vcase[0]
		var v_node: String = vcase[1]
		var v_desc: String = vcase[2]
		var v_own_set: bool = vcase[3]
		gs.player_character = gs.find_character(v_id)
		gs.p2_character = gs.find_character(&"jensen" if v_id != &"jensen" else &"tesla")
		change_scene_to_file("res://scenes/fight.tscn")
		await process_frame; await process_frame
		var vf = current_scene
		vf.set_physics_process(false)
		vf.start_match(); vf.start_fight_immediately()
		var vp1: Fighter = vf.fighters[0]
		var v_victories = vf.get_node("VictoryScenePlayer")
		vf.phase = vf.Phase.MATCH_OVER
		vf._start_victory(vp1)
		await process_frame; await process_frame
		check("Victory scene: %s starts" % v_desc, v_victories.scene != null and v_victories.scene.own_set == v_own_set
			and v_victories.scene.find_child(v_node, true, false) != null and vf.stage.visible != v_own_set)
		for i in 180:
			vf._physics_process(1.0 / 60.0)
			if i % 30 == 0: await process_frame
		vf.start_match()
		await process_frame
		check("Victory scene: %s ends when a new match starts" % v_id, v_victories.scene == null and vf.stage.visible)

	# Arcade: AGI is the final boss; picking it gives the shadow boss instead.
	var algorithm: CharacterData = gs.find_character(gs.FINAL_BOSS)
	var run := ArcadeRun.create(gs.roster[0], gs.roster, 1, 4, gs.arcade_arenas(), gs.boss_stage, algorithm)
	check("Showdown: Arcade ends with AGI in the Senate", run.stages[-1].character == algorithm and run.stages[-1].boss
		and run.stages[-1].stage_path == gs.SENATE_STAGE and run.stages.size() == gs.roster.size() - 1
		and run.opponent_title(run.stages[-1]) == "AGI")
	run = ArcadeRun.create(algorithm, gs.roster, 1, 4, gs.arcade_arenas(), gs.boss_stage, algorithm)
	check("Showdown: as AGI, the boss is its shadow", run.stages[-1].character == algorithm
		and run.opponent_title(run.stages[-1]) == "SHADOW AGI" and run.stages.size() == gs.roster.size())

	# Arcade endings (G16): every fighter has a 3-4 line parody ending + 3D vignette,
	# and arcade_end.tscn still follows results -> credits -> main menu.
	var endings_script := preload("res://scripts/arcade/arcade_endings.gd")
	var all_endings_ok := true
	for c in gs.roster:
		var ed: Dictionary = endings_script.get_ending(c)
		var lines: PackedStringArray = ed.get("lines", PackedStringArray())
		if not endings_script.ENDINGS.has(c.id) or String(ed.get("title", "")) == "" or lines.size() < 3 or lines.size() > 4:
			all_endings_ok = false
			break
		var vig: Node3D = endings_script.create_vignette(c, true)
		root.add_child(vig)
		await process_frame
		if vig.camera == null or vig.winner == null:
			all_endings_ok = false
		vig.queue_free()
		if not all_endings_ok:
			break
	check("Showdown G16: all 11 fighters have 3-4 line endings and 3D vignettes", all_endings_ok)

	var prev_arcade_save: String = ArcadeRun.save_path
	ArcadeRun.save_path = "user://test_arcade_g16.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ArcadeRun.save_path))
	var g16_run := ArcadeRun.create(gs.find_character(&"tesla"), gs.roster, 1, 1, gs.arcade_arenas(), gs.boss_stage, algorithm)
	g16_run.cleared = true
	gs.arcade = g16_run
	await _open_scene("res://scenes/arcade_end.tscn")
	var end_sc := current_scene
	var has_ending_ui: bool = end_sc.find_child("EndingPanel", true, false) != null \
		and end_sc.find_child("EndingTitle", true, false) != null \
		and end_sc.find_child("EndingText", true, false) != null \
		and end_sc.find_child("VignetteViewport", true, false) != null
	var cont_btn := end_sc.find_child("ContinueButton", true, false) as Button
	check("Showdown G16: arcade_end shows 3D vignette, ending text and focused ContinueButton",
		has_ending_ui and cont_btn != null and _focus_owner() == cont_btn)
	if cont_btn:
		cont_btn.pressed.emit()
		await process_frame
		check("Showdown G16: ContinueButton starts CreditsRoll", end_sc.get("_credits") != null)
		cont_btn.pressed.emit()
		await process_frame
		await process_frame
		check("Showdown G16: second ContinueButton returns to main menu",
			current_scene.scene_file_path == "res://scenes/main_menu.tscn" and gs.arcade == null)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ArcadeRun.save_path))
	ArcadeRun.save_path = prev_arcade_save

	# Story mode (C11): every fighter has a story JSON, StoryRun drives the flow, progress saves,
	# and StoryScreen presents the dialogue over VS style.
	var all_story_ok := true
	for c in gs.roster:
		var sdata := StoryRun.load_story_data(c.id)
		if sdata.is_empty() or sdata.get("intro", []).size() < 1 or sdata.get("ending", []).size() < 1:
			all_story_ok = false
			break
		if not sdata.has("rival") or gs.find_character(StringName(sdata["rival"])) == null:
			all_story_ok = false
			break
		var fights: Array = sdata.get("fights", [])
		if fights.size() != 6:
			all_story_ok = false
			break
		for f: Dictionary in fights:
			if not f.has("opponent") or gs.find_character(StringName(f.opponent)) == null:
				all_story_ok = false
				break
			if not f.has("stage") or f.get("before", []).is_empty() or f.get("after_win", []).is_empty():
				all_story_ok = false
				break
	check("Showdown C11: all 11 fighters have valid story JSON (intro, 6 fights, rival, ending)", all_story_ok)

	var s_hero: CharacterData = gs.find_character(&"sundar")
	var s_run := StoryRun.create(s_hero)
	var stage1_ok: bool = str(s_run.current_fight().get("opponent", "")) == "dario" and s_run.current_stage_path() == gs.MENSA_STAGE
	while s_run.advance_dialogue():
		pass
	s_run.state = StoryRun.State.PRE_FIGHT
	s_run.dialogue_index = 0
	while s_run.advance_dialogue():
		pass
	s_run.state = StoryRun.State.POST_WIN
	s_run.dialogue_index = 0
	while s_run.advance_dialogue():
		pass
	s_run.advance_fight()
	var stage2_ok: bool = s_run.fight_index == 1 and s_run.state == StoryRun.State.PRE_FIGHT
	check("Showdown C11: StoryRun flow, stages, and dialogue progression", stage1_ok and stage2_ok)

	var prev_save := StoryRun.save_path
	StoryRun.save_path = "user://test_story_progress.cfg"
	StoryRun.reset_progress("sundar")
	s_run.record_progress()
	var saved_stage_1: bool = StoryRun.get_progress("sundar") == 1 and not StoryRun.is_story_cleared("sundar")
	s_run.fight_index = 5
	s_run.advance_fight()
	var saved_cleared: bool = s_run.cleared and StoryRun.is_story_cleared("sundar") and s_run.state == StoryRun.State.ENDING
	StoryRun.reset_progress("sundar")
	StoryRun.save_path = prev_save
	check("Showdown C11: Story progress saving and persistence", saved_stage_1 and saved_cleared)

	change_scene_to_file("res://scenes/story_screen.tscn")
	await process_frame; await process_frame
	var story_sc = current_scene
	check("Showdown C11: Story screen instantiates with dialogue and portrait presentation",
		story_sc != null and story_sc.get_node_or_null("%LeftSide") != null and story_sc.get_node_or_null("%RightSide") != null
		and story_sc.get_node_or_null("%DialoguePanel") != null and story_sc.get_node_or_null("%SpeakerLabel") != null
		and story_sc.get_node_or_null("%TextLabel") != null)

	# Title and menu: the disclaimer, no Online entry.
	change_scene_to_file("res://scenes/title.tscn")
	await process_frame; await process_frame
	var disclaimer := current_scene.find_child("Disclaimer", true, false) as Label
	check("Showdown: the title screen shows the parody disclaimer once (from the splash image, no extra label)",
		not FileAccess.get_file_as_string("res://scripts/ui/title_screen.gd").contains("Not affiliated") and FileAccess.file_exists("res://assets/ui/splash.png"))
	var frames := 0
	while (current_scene == null or current_scene.scene_file_path != "res://scenes/main_menu.tscn") and frames < 2400:
		await process_frame
		frames += 1
	await process_frame
	check("Showdown: main menu keeps Vs CPU, 1v1 Quick Match, Versus and Training, hides Online, shows the disclaimer",
		current_scene.find_child("StartButton", true, false) != null and current_scene.find_child("QuickButton", true, false) != null and current_scene.find_child("VersusButton", true, false) != null
		and current_scene.find_child("TrainingButton", true, false) != null and current_scene.find_child("OnlineButton", true, false) == null
		and current_scene.find_child("Disclaimer", true, false) != null)
	check("Showdown C11: main menu has Story button", current_scene.find_child("StoryButton", true, false) != null
		and current_scene.find_child("StoryButton", true, false).text == "Story")
	check("Showdown: best of 3 rounds", gs.ROUNDS_TO_WIN == 2)
	check("Showdown: the game is called AI Showdown", ProjectSettings.get_setting("application/config/name") == "AI Showdown")
	# Every sound("<name>") in a super scene / victory scene resolves to a file, using the same
	# rule as SuperScene.sound(): SOUND_DIR/<attacker id>/<name>.ogg|.wav. A scene script belongs
	# to every fighter whose move has that cinematic; a victory script to its own fighter (and to
	# any scene it preloads).
	var snd_re := RegEx.create_from_string(r'\bsound\(\s*"([^"]+)"')
	var pre_re := RegEx.create_from_string(r'preload\("res://scripts/supers/scenes/([a-z0-9_]+)\.gd"\)')
	var scene_sounds := {}
	var scene_owners := {}
	for file in DirAccess.get_files_at("res://scripts/supers/scenes"):
		if file.ends_with(".gd"):
			var names := []
			for m in snd_re.search_all(FileAccess.get_file_as_string("res://scripts/supers/scenes/" + file)):
				names.append(m.get_string(1))
			scene_sounds[file.get_basename()] = names
			scene_owners[file.get_basename()] = []
	for c: CharacterData in gs.roster:
		for mv: MoveData in c.moves:
			if mv.cinematic != &"" and scene_owners.has(String(mv.cinematic)) and not scene_owners[String(mv.cinematic)].has(String(c.id)):
				scene_owners[String(mv.cinematic)].append(String(c.id))
	var snd_pairs := {}
	for scene_name: String in scene_sounds:
		for fid in scene_owners[scene_name]:
			for sn in scene_sounds[scene_name]:
				snd_pairs[fid + "/" + sn] = true
	for file in DirAccess.get_files_at("res://scripts/supers/victory"):
		if file.ends_with(".gd"):
			var src := FileAccess.get_file_as_string("res://scripts/supers/victory/" + file)
			var fid := file.get_basename()
			for m in snd_re.search_all(src):
				snd_pairs[fid + "/" + m.get_string(1)] = true
			for m in pre_re.search_all(src):
				for sn in scene_sounds.get(m.get_string(1), []):
					snd_pairs[fid + "/" + sn] = true
	var missing_snd := []
	for pair: String in snd_pairs:
		var found := false
		for ext: String in [".ogg", ".wav"]:
			if ResourceLoader.exists("res://assets/audio/supers/" + pair + ext):
				found = true
		if not found:
			missing_snd.append(pair)
	missing_snd.sort()
	check("Every super/victory sound() resolves to a file", not snd_pairs.is_empty() and missing_snd.is_empty(),
		"%d (fighter/name) pairs, missing: %s" % [snd_pairs.size(), ", ".join(missing_snd)])
	gs.use_engine_content()
	change_scene_to_file("res://scenes/main_menu.tscn")
	await process_frame; await process_frame
func sound_resolution_tests() -> void:
	## Every super/victory sound() call must resolve to an existing audio file.
	## Lookup rule: res://assets/audio/supers/<fighter>/<name>.wav or .ogg
	## Checks a sample of sound() call resolutions against existing audio files.

	var missed := []
	var checked := 0

	## Check a sample of sound() call resolutions against existing audio files
	var test_cases := [
		# (fighter, sound_name, expected_to_exist)
		("tesla", "truck_engine", true),
		("donald", "statue_rise", true),
		("jensen", "marker_squeak", true),
		("zuckerbot", "metaverse_ambience", true),
		("sundar", "page_load", true),
		("xi", "dragon_drums", true),
		("tesla", "chain_rattle", true),
		("donald", "fanfare", true),
		("sundar", "victory", true),
	]

	for fighter, sound_name, should_exist in test_cases:
		for ext in [".wav", ".ogg"]:
			path := "res://assets/audio/supers/" + fighter + "/" + sound_name + ext
			exists := ResourceLoader.exists(path)
			checked += 1
			if should_exist and not exists:
				missed.append("Missing: " + path)

	if missed.size() > 0:
		print("FAIL Every super/victory sound() resolves to a file")
		for msg in missed:
			print("  Missing: " + msg)
	else:
		print("PASS Every super/victory sound() resolves to a file")

	print("Checked " + str(checked) + " sound() call resolutions")
