# Headless data test for Story mode. Run:
#   godot_console --headless --path . -s res://tests/story_test.gd
# Validates every data/story/*.json against what scripts/story/story_run.gd and
# scripts/story/story_screen.gd read: intro/ending text, rival, fights with an
# opponent, a stage, and before/after_win dialogue. Speakers and opponents must be
# roster fighters, stages must resolve to a real stage scene, and no line may be empty.
# Exit code 1 on failure.
extends SceneTree

const STORY_DIR := "res://data/story"

var fails := 0


func check(label: String, ok: bool, extra := "") -> void:
	print(("PASS  " if ok else "FAIL  ") + label + ("  [" + extra + "]" if extra != "" else ""))
	if not ok:
		fails += 1


func _initialize() -> void:
	await process_frame
	var gs = root.get_node("GameState")
	var roster_ids := {}
	for character in gs.roster:
		roster_ids[String(character.id)] = true
	check("roster is not empty", not gs.roster.is_empty(), "%d fighter(s)" % gs.roster.size())

	var files := _story_files()
	check("data/story has files", not files.is_empty(), "%d file(s)" % files.size())
	for path in files:
		_validate_file(path, roster_ids)

	# Story mode is reachable for every roster fighter, so each needs a file.
	for id in roster_ids:
		check("data/story/%s.json exists" % id, FileAccess.file_exists("%s/%s.json" % [STORY_DIR, id]))

	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)


func _story_files() -> Array[String]:
	var files: Array[String] = []
	for name in ResourceLoader.list_directory(STORY_DIR):
		if name.ends_with(".json"):
			files.append(STORY_DIR.path_join(name))
	files.sort()
	return files


func _validate_file(path: String, roster_ids: Dictionary) -> void:
	var file := path.get_file()
	var id := file.get_basename()
	check("%s: belongs to a roster fighter" % file, roster_ids.has(id), id)

	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		check("%s: parses as a JSON object" % file, false, str(parsed))
		return
	var data: Dictionary = parsed

	_validate_text_array(file, data, "intro")
	_validate_text_array(file, data, "ending")
	_validate_roster_id(file, data, "rival", roster_ids)
	_validate_fights(file, data, roster_ids)


func _validate_text_array(file: String, data: Dictionary, key: String) -> void:
	if not data.has(key):
		check("%s: has '%s'" % [file, key], false)
		return
	var lines = data[key]
	if not (lines is Array):
		check("%s: '%s' is an array" % [file, key], false, type_string(typeof(lines)))
		return
	check("%s: '%s' has lines" % [file, key], not lines.is_empty(), "%d" % lines.size())
	for i in lines.size():
		var line = lines[i]
		var ok := line is String and not str(line).strip_edges().is_empty()
		check("%s: %s[%d] is a non-empty line" % [file, key, i], ok, "" if ok else str(line))


func _validate_fights(file: String, data: Dictionary, roster_ids: Dictionary) -> void:
	if not data.has("fights"):
		check("%s: has 'fights'" % file, false)
		return
	var fights = data["fights"]
	if not (fights is Array):
		check("%s: 'fights' is an array" % file, false, type_string(typeof(fights)))
		return
	check("%s: has at least one fight" % file, not fights.is_empty(), "%d" % fights.size())
	for i in fights.size():
		var fight = fights[i]
		var tag := "%s: fight %d" % [file, i + 1]
		if not (fight is Dictionary):
			check("%s is an object" % tag, false, type_string(typeof(fight)))
			continue
		var entry: Dictionary = fight
		_validate_roster_id(tag, entry, "opponent", roster_ids)
		_validate_stage(tag, entry)
		_validate_dialogue(tag, entry, "before", roster_ids)
		_validate_dialogue(tag, entry, "after_win", roster_ids)


func _validate_roster_id(tag: String, obj: Dictionary, key: String, roster_ids: Dictionary) -> void:
	if not obj.has(key):
		check("%s: has '%s'" % [tag, key], false)
		return
	var id = obj[key]
	if not (id is String):
		check("%s: '%s' is a character id" % [tag, key], false, type_string(typeof(id)))
		return
	check("%s: '%s' is a roster fighter" % [tag, key], roster_ids.has(id), id)


func _validate_stage(tag: String, fight: Dictionary) -> void:
	if not fight.has("stage"):
		check("%s: has 'stage'" % tag, false)
		return
	var stage = fight["stage"]
	if not (stage is String) or str(stage).strip_edges().is_empty():
		check("%s: 'stage' is a stage name" % tag, false, str(stage))
		return
	var path := StoryRun.stage_path_for_name(stage)
	check("%s: stage '%s' exists" % [tag, stage],
		ResourceLoader.exists(path) and path.get_file().get_basename() == stage, path)


func _validate_dialogue(tag: String, fight: Dictionary, key: String, roster_ids: Dictionary) -> void:
	if not fight.has(key):
		check("%s: has '%s'" % [tag, key], false)
		return
	var entries = fight[key]
	if not (entries is Array):
		check("%s: '%s' is an array" % [tag, key], false, type_string(typeof(entries)))
		return
	check("%s: '%s' has lines" % [tag, key], not entries.is_empty(), "%d" % entries.size())
	for i in entries.size():
		var entry = entries[i]
		var entry_tag := "%s %s[%d]" % [tag, key, i]
		if not (entry is Dictionary):
			check("%s is a dialogue entry" % entry_tag, false, type_string(typeof(entry)))
			continue
		var line_entry: Dictionary = entry
		_validate_roster_id(entry_tag, line_entry, "who", roster_ids)
		if not line_entry.has("line"):
			check("%s: has 'line'" % entry_tag, false)
			continue
		var line = line_entry["line"]
		check("%s: 'line' is non-empty" % entry_tag,
			line is String and not str(line).strip_edges().is_empty(), str(line))
