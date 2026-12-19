# Replay regression test (save/list/play/delete, damaged files, old versions, the screen).
# Run: godot_console --headless --path . -s res://tests/replay_test.gd
# Exit code 1 on failure.
extends SceneTree

var fails := 0
var errors := ScriptErrorCounter.new()


## A script error aborts the rest of a test section without failing a check, so count
## them as failures too.
class ScriptErrorCounter extends Logger:
	var count := 0
	var first := ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1
			if first == "":
				first = "%s (%s:%d %s)" % [rationale, file, line, function]


func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok:
		fails += 1


func _clear_replays() -> void:
	var dir := DirAccess.open(Replay.directory)
	if dir:
		for file in dir.get_files():
			dir.remove(file)


func _label_texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		out.append_array(_label_texts(child))
	return out


func _make_replay(mode := "vs_cpu", date := 1700000000) -> Replay:
	var gs = root.get_node("GameState")
	var replay := Replay.new()
	replay.meta = Replay.new_meta(mode, gs.DOJO_STAGE, gs.roster[0], gs.roster[1], "Kenji", "Brutus")
	replay.meta.date = date
	var neutral := InputBuffer.pack(5, 0)
	replay.p1 = PackedInt32Array([neutral, neutral])
	replay.p2 = PackedInt32Array([neutral, neutral])
	replay.finish(SpectatorFeed.Result.P1_WON, 2, 1)
	return replay


func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	var screen_script = load("res://scripts/replay/replays_screen.gd") # uses autoloads: load after them
	Replay.directory = "user://replays_bugtest/"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Replay.directory))
	_clear_replays()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Replay.directory))
	var gs = root.get_node("GameState")
	gs.use_engine_content()
	gs.mode = gs.Mode.VS_CPU
	gs.replay = null
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[1]
	gs.stage_path = gs.DOJO_STAGE

	# Type-safe meta reads: damaged values must never abort a script or a screen row.
	check("Replays: meta_int reads numbers, numeric strings and falls back safely",
		Replay.meta_int(3.0) == 3 and Replay.meta_int("42") == 42 and Replay.meta_int("P1", -1) == -1
		and Replay.meta_int({"bad": 1}, 7) == 7 and Replay.meta_int([1], 8) == 8 and Replay.meta_int(true) == 1
		and Replay.meta_int(1.0e300, 9) == 9)
	check("Replays: meta_bool reads flags and falls back safely",
		Replay.meta_bool(true) and not Replay.meta_bool(false, true) and not Replay.meta_bool(0.0, true)
		and Replay.meta_bool(2) and not Replay.meta_bool("false") and Replay.meta_bool([], true))
	var damaged := _make_replay()
	damaged.meta.kept = "false"
	var kept_flag: bool = damaged.kept()
	damaged.meta.content = {"bad": 1}
	var bad_problem: String = damaged.problem()
	check("Replays: damaged kept/content values are read without script errors",
		not kept_flag and bad_problem != "", "kept %s, problem '%s'" % [kept_flag, bad_problem])
	damaged.meta.result = {"bad": 1}
	check("Replays: a damaged result reads as unfinished", screen_script.result_text(damaged) == "Unfinished")
	damaged.meta.result = "P1"
	check("Replays: a non-numeric result reads as unfinished", screen_script.result_text(damaged) == "Unfinished")
	damaged.meta.result = SpectatorFeed.Result.P1_WON
	damaged.meta.wins = ["two", {"bad": 1}]
	var damaged_text: String = screen_script.result_text(damaged)
	check("Replays: damaged wins don't break the result line", damaged_text.begins_with("Kenji wins"), damaged_text)

	# A file whose meta has a field of the wrong type is damaged: it must not load.
	var variants := {
		"content": {"bad": 1}, "date": [1, 2], "result": {"bad": 1}, "ticks": "2",
		"mode": 5, "stage": [], "p1": {"id": "kenji"}, "p1_name": 7,
		"boss": "false", "kept": 1, "wins": "2-1", "wins_bad_item": ["P1", 1],
	}
	var rejected := 0
	for key: String in variants:
		var bad := _make_replay()
		if key == "wins_bad_item":
			bad.meta.wins = variants[key]
		else:
			bad.meta[key] = variants[key]
		var bad_path := Replay.directory.path_join("bad_%s.rpl" % key)
		bad.save(bad_path)
		if Replay.load_file(bad_path) == null:
			rejected += 1
	check("Replays: meta fields of the wrong type make a file damaged", rejected == variants.size(),
		"%d of %d rejected" % [rejected, variants.size()])
	check("Replays: damaged files are skipped by the list", Replay.list().is_empty(), "%d listed" % Replay.list().size())
	_clear_replays()
	var base := _make_replay("quick", 1700000000)
	var base_path := Replay.directory.path_join("base.rpl")
	var loaded_base: Replay = Replay.load_file(base_path) if base.save(base_path) else null
	check("Replays: a valid replay saves and loads", loaded_base != null and loaded_base.problem() == ""
		and loaded_base.ticks() == base.ticks() and loaded_base.kept() == false)

	# Save folder handling, collisions, pruning and delete.
	_clear_replays()
	var save_dir := "user://replays_bugtest_save/nested/"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays_bugtest_save/"))
	Replay.directory = save_dir
	var saved := _make_replay("vs_cpu", 1700000100)
	saved.path = ""
	var made_folder: bool = saved.save() and FileAccess.file_exists(saved.path) and saved.path.contains("replays_bugtest_save")
	var first_path := saved.path
	var again := _make_replay("vs_cpu", 1700000100)
	var collided: bool = again.save() and again.path != first_path and FileAccess.file_exists(again.path)
	check("Replays: save creates a missing folder and names a same-second copy apart", made_folder and collided,
		"%s / %s" % [first_path, again.path])
	var dir_as_file := Replay.directory.path_join("folder.rpl")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_as_file))
	check("Replays: save reports failure on an unwritable target", not _make_replay().save(dir_as_file))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays_bugtest_nope/"))
	check("Replays: an explicit save into a missing folder fails", not _make_replay().save("user://replays_bugtest_nope/none.rpl"))
	var save_lookup := DirAccess.open(Replay.directory)
	if save_lookup:
		for file in save_lookup.get_files():
			save_lookup.remove(file)
	save_lookup = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_as_file))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays_bugtest_save/nested/"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays_bugtest_save/"))
	Replay.directory = "user://replays_bugtest/"
	_clear_replays()
	var kept := _make_replay("arcade", 900)
	kept.meta.kept = true
	kept.save(Replay.directory.path_join("kept.rpl"))
	for i in Replay.MAX_UNKEPT + 3:
		_make_replay("vs_cpu", 1000 + i).save()
	Replay.prune()
	var left := Replay.list()
	var unkept_left := left.filter(func(r: Replay) -> bool: return not r.kept())
	check("Replays: pruning keeps the newest unkept ones plus every kept one",
		left.size() == Replay.MAX_UNKEPT + 1 and unkept_left.size() == Replay.MAX_UNKEPT
		and unkept_left.all(func(r: Replay) -> bool: return Replay.meta_int(r.meta.date) >= 1003)
		and left.any(func(r: Replay) -> bool: return r.kept() and r.path.ends_with("kept.rpl")),
		"left %d, unkept %d" % [left.size(), unkept_left.size()])
	var victim: Replay = unkept_left[0]
	var victim_path := victim.path
	victim.delete()
	check("Replays: delete removes the file", not FileAccess.file_exists(victim_path)
		and Replay.list().size() == left.size() - 1)
	_clear_replays()

	# Play: record a short stretch of a real match, then watch it back through ReplayMatch.
	gs.mode = gs.Mode.VS_CPU
	gs.replay = null
	gs.player_character = gs.roster[0]
	gs.p2_character = gs.roster[1]
	gs.stage_path = gs.DOJO_STAGE
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var fight = current_scene
	fight.set_physics_process(false)
	var ai := AIController.new(AIController.Difficulty.HARD, 4242)
	ai.attach(fight.fighters[0])
	fight.fighters[0].controller = ai
	fight.ai.set_difficulty(AIController.Difficulty.HARD)
	fight.fighters[1].controller = fight.ai
	fight.start_match()
	for i in 120:
		if fight.phase == fight.Phase.MATCH_OVER:
			break
		fight.step()
	var recorded: Replay = fight.recorder.replay
	check("Replays: a match records its inputs and checksums", recorded != null and recorded.ticks() == 120
		and recorded.checksums.has(0) and recorded.checksums.has(60) and recorded.checksums.has(120),
		"ticks %d, checksums %s" % [recorded.ticks() if recorded else -1, recorded.checksums.keys() if recorded else []])
	recorded.finish(SpectatorFeed.Result.ABORTED, 0, 0)
	recorded.meta.p1_name = "Kenji"
	recorded.meta.p2_name = "Brutus"
	check("Replays: the recording saves into the replay folder", recorded.save(), recorded.path)
	var recorded_path := recorded.path
	var watched: Replay = Replay.load_file(recorded_path)
	check("Replays: the recording is listed and round-trips", watched != null and Replay.list().any(
		func(r: Replay) -> bool: return r.path == recorded_path) and watched.p1 == recorded.p1 and watched.p2 == recorded.p2,
		"%d ticks" % watched.ticks() if watched else "not loaded")
	gs.mode = gs.Mode.REPLAY
	gs.replay = watched
	for c: CharacterData in gs.roster:
		if String(c.id) == str(watched.meta.p1):
			gs.player_character = c
		if String(c.id) == str(watched.meta.p2):
			gs.p2_character = c
	gs.stage_path = str(watched.meta.stage)
	change_scene_to_file("res://scenes/fight.tscn")
	await process_frame; await process_frame
	var watch = current_scene
	var rm: ReplayMatch = watch.replay_match
	check("Replays: watching starts ReplayMatch and shows the recorded names", rm != null and watch.recorder == null
		and watch.hud.p1_name.text == "Kenji" and watch.hud.p2_name.text == "Brutus")
	while rm.frame < watched.ticks() and rm.advance():
		pass
	var played_all: bool = rm.frame == watched.ticks() and not rm.diverged
	var extra: bool = rm.advance()
	check("Replays: playback matches every recorded checksum including the last", played_all and extra
		and not rm.diverged and rm.checks_passed == watched.checksums.size(),
		"frame %d, %d/%d checks" % [rm.frame, rm.checks_passed, watched.checksums.size()])
	rm.seek(60)
	var seeked_ok: bool = rm.frame == 60 and not rm.diverged
	rm.seek(120)
	rm.advance()
	check("Replays: seeking back and forth re-simulates without drifting", seeked_ok and rm.frame == 121
		and not rm.diverged, "frame %d, checks %d" % [rm.frame, rm.checks_passed])
	rm.restart()
	check("Replays: restart returns to the first tick", rm.frame == 0 and not rm.diverged and not rm.paused)
	rm.paused = true
	rm._physics_process(1.0 / 60.0)
	var held: bool = rm.frame == 0
	rm._step_once = true
	rm._physics_process(1.0 / 60.0)
	check("Replays: paused holds and a frame step advances one tick", held and rm.frame == 1)

	# The screen: valid quick replay, old-version replay, uppercase extension, damaged file.
	_clear_replays()
	_make_replay("quick", 1700000500).save(Replay.directory.path_join("quick.rpl"))
	var old := _make_replay("vs_cpu", 1700000400)
	old.meta.version = "0.1.0"
	old.save(Replay.directory.path_join("old.rpl"))
	_make_replay("arcade", 1700000300).save(Replay.directory.path_join("UPPER.RPL"))
	var corrupt := _make_replay("vs_cpu", 1700000600)
	corrupt.meta.boss = "false"
	corrupt.save(Replay.directory.path_join("corrupt.rpl"))
	var listed := Replay.list()
	check("Replays: uppercase .RPL files are listed and damaged files are skipped", listed.size() == 3
		and listed.any(func(r: Replay) -> bool: return r.path.get_file() == "UPPER.RPL")
		and FileAccess.file_exists(Replay.directory.path_join("corrupt.rpl")), "%d listed" % listed.size())
	gs.mode = gs.Mode.VS_CPU
	gs.replay = null
	change_scene_to_file("res://scenes/replays.tscn")
	await process_frame; await process_frame
	var screen = current_scene
	check("Replays: the screen lists the three good replays newest first", screen.rows.size() == 3
		and screen.replays[0].path.ends_with("quick.rpl") and screen.replays[1].path.ends_with("old.rpl")
		and screen.replays[2].path.get_file() == "UPPER.RPL",
		str(screen.replays.map(func(r: Replay) -> String: return r.path.get_file())))
	var quick_texts := _label_texts(screen.rows[0])
	check("Replays: a quick match row names its mode and result", quick_texts.any(
		func(t: String) -> bool: return t.contains("Quick Match"))
		and quick_texts.any(func(t: String) -> bool: return t.contains("Kenji wins")),
		str(quick_texts))
	var old_texts := _label_texts(screen.rows[1])
	check("Replays: an old-version replay is listed as unwatchable", screen.replays[1].problem().contains("0.1.0")
		and old_texts.any(func(t: String) -> bool: return t.contains("0.1.0")), str(old_texts))
	var before_scene := current_scene
	screen.watch(1)
	await process_frame
	check("Replays: an unwatchable replay is not started", current_scene == before_scene and gs.mode != gs.Mode.REPLAY)
	screen.toggle_keep(0)
	check("Replays: keep toggles and is saved on disk", Replay.list().any(
		func(r: Replay) -> bool: return r.path.ends_with("quick.rpl") and r.kept()) and screen.replays[0].kept())
	var count_before: int = screen.replays.size()
	screen.request_delete(2)
	screen._delete_time -= 10000
	screen.request_delete(2)
	check("Replays: an expired delete confirmation only re-arms", screen.replays.size() == count_before
		and FileAccess.file_exists(Replay.directory.path_join("UPPER.RPL")))
	screen.request_delete(2)
	check("Replays: the next delete press removes the replay", screen.replays.size() == count_before - 1
		and not FileAccess.file_exists(Replay.directory.path_join("UPPER.RPL")))
	while not screen.replays.is_empty():
		screen.request_delete(0)
		screen.request_delete(0)
	check("Replays: an empty folder shows the empty state", screen.rows.is_empty() and screen._empty.visible
		and screen._hint.text == "Esc / B to return", screen._hint.text)

	_clear_replays()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Replay.directory))
	check("Replays: no script errors during the run", errors.count == 0, "%d, first: %s" % [errors.count, errors.first])
	print("\n%d failure(s)" % fails)
	paused = false
	if current_scene:
		current_scene.free()
	quit(1 if fails else 0)
