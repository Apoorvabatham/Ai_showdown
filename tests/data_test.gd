# Data validation test. Load every JSON file under data/ and verify it parses
# and has the keys the code reads.
#
# Run:
#   godot --headless --path . -s tests/data_test.gd --quit-after 3600
#
# Exit code 0 if all checks pass, 1 if any failure.

extends SceneTree

var fails := 0
var checks := 0

## Prints only failures: there are thousands of checks.
func check(label: String, ok: bool, extra := "") -> void:
	checks += 1
	if not ok:
		print("FAIL  " + label + ("  [" + extra + "]" if extra != "" else ""))
		fails += 1

func _initialize() -> void:
	var data_dir := DirAccess.open("res://data")
	if data_dir == null:
		print("Failed to open data directory\n\n1 failure(s)")
		quit(1)
		return

	var json_files := _collect_json_files("res://data")
	if json_files.is_empty():
		print("No JSON files found under data/\n\n1 failure(s)")
		quit(1)
		return

	for path in json_files:
		_validate_file(path)
	_validate_super_sounds()

	print("%d checks in %d JSON files" % [checks, json_files.size()])
	print("\n%d failure(s)" % fails)
	quit(1 if fails else 0)

func _collect_json_files(dir_path: String) -> Array[String]:
	var files: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return files

	for entry in dir.get_files():
		if entry.ends_with(".json"):
			files.append(dir_path.path_join(entry))

	for subdir in dir.get_directories():
		if subdir != "." and subdir != "..":
			files.append_array(_collect_json_files(dir_path.path_join(subdir)))

	return files

func _validate_file(path: String) -> void:
	var file_name := path.get_file()
	var relative_path := path.replace("res://data/", "data/")

	var content := FileAccess.get_file_as_string(path)
	if content.is_empty():
		check("%s: not empty" % relative_path, false)
		return

	var parsed = JSON.parse_string(content)
	if not (parsed is Dictionary):
		check("%s: parses as JSON object" % relative_path, false, str(parsed))
		return

	var data: Dictionary = parsed

	if path.begins_with("res://data/story/"):
		_validate_story(relative_path, data, file_name.get_basename())
	elif path.begins_with("res://data/stage_life/"):
		_validate_stage_life(relative_path, data)
	else:
		check("%s: parses as JSON object" % relative_path, true)

func _validate_story(relative_path: String, data: Dictionary, character_id: String) -> void:
	check("%s: has 'intro'" % relative_path, data.has("intro"))
	if data.has("intro"):
		check("%s: %s is Array" % [relative_path, "intro"], data["intro"] is Array)
	if data.has("intro") and data["intro"] is Array:
		for i in range(data["intro"].size()):
			var line = data["intro"][i]
			check("%s: intro[%d] non-empty string" % [relative_path, i], line is String and not str(line).strip_edges().is_empty())

	check("%s: has 'ending'" % relative_path, data.has("ending"))
	if data.has("ending"):
		check("%s: %s is Array" % [relative_path, "ending"], data["ending"] is Array)
	if data.has("ending") and data["ending"] is Array:
		for i in range(data["ending"].size()):
			var line = data["ending"][i]
			check("%s: ending[%d] non-empty string" % [relative_path, i], line is String and not str(line).strip_edges().is_empty())

	check("%s: has 'rival'" % relative_path, data.has("rival"))
	if data.has("rival"):
		check("%s: 'rival' is string" % relative_path, data["rival"] is String)

	check("%s: has 'fights'" % relative_path, data.has("fights"))
	if data.has("fights"):
		check("%s: %s is Array" % [relative_path, "fights"], data["fights"] is Array)
	if data.has("fights") and data["fights"] is Array:
		var fights: Array = data["fights"]
		check("%s: at least one fight" % relative_path, not fights.is_empty())
		for fi in range(fights.size()):
			var fight = fights[fi]
			var tag := "%s: fight %d" % [relative_path, fi + 1]
			if not (fight is Dictionary):
				check("%s: is object" % tag, false)
				continue

			check("%s: has 'opponent'" % tag, fight.has("opponent"))
			if fight.has("opponent"):
				check("%s: 'opponent' is string" % tag, fight["opponent"] is String)

			check("%s: has 'stage'" % tag, fight.has("stage"))
			if fight.has("stage"):
				check("%s: 'stage' is string" % tag, fight["stage"] is String)

			for key in ["before", "after_win"]:
				check("%s: has '%s'" % [tag, key], fight.has(key))
				if fight.has(key):
					check("%s: %s is Array" % [tag, key], fight[key] is Array)
				if fight.has(key) and fight[key] is Array:
					var entries: Array = fight[key]
					check("%s: '%s' has entries" % [tag, key], not entries.is_empty())
					for ei in range(entries.size()):
						var entry = entries[ei]
						var etag := "%s %s[%d]" % [tag, key, ei]
						if not (entry is Dictionary):
							check("%s: is dialogue object" % etag, false)
							continue
						check("%s: has 'who'" % etag, entry.has("who"))
						if entry.has("who"):
							check("%s: 'who' is string" % etag, entry["who"] is String)
						check("%s: has 'line'" % etag, entry.has("line"))
						if entry.has("line"):
							check("%s: 'line' non-empty string" % etag, entry["line"] is String and not str(entry["line"]).strip_edges().is_empty())

func _validate_stage_life(relative_path: String, data: Dictionary) -> void:
	check("%s: has 'actors'" % relative_path, data.has("actors"))
	if data.has("actors"):
		check("%s: %s is Array" % [relative_path, "actors"], data["actors"] is Array)
	if data.has("actors") and data["actors"] is Array:
		var actors: Array = data["actors"]
		for i in range(actors.size()):
			var actor = actors[i]
			var tag := "%s: actor %d" % [relative_path, i]
			if not (actor is Dictionary):
				check("%s: is object" % tag, false)
				continue
			for key in ["npc", "pos", "yaw", "pose", "reacts", "role"]:
				check("%s: has '%s'" % [tag, key], actor.has(key))
			if actor.has("pos"):
				check("%s: %s is Array" % [tag, "pos"], actor["pos"] is Array)
			if actor.has("pos") and actor["pos"] is Array:
				check("%s: 'pos' has 3 numbers" % tag, actor["pos"].size() == 3)
			if actor.has("reacts"):
				check("%s: %s is Array" % [tag, "reacts"], actor["reacts"] is Array)
			if actor.has("reacts") and actor["reacts"] is Array:
				check("%s: 'reacts' non-empty" % tag, not actor["reacts"].is_empty())

	check("%s: has 'shouts'" % relative_path, data.has("shouts"))
	if data.has("shouts"):
		check("%s: %s is Dictionary" % [relative_path, "shouts"], data["shouts"] is Dictionary)
	if data.has("shouts") and data["shouts"] is Dictionary:
		var shouts: Dictionary = data["shouts"]
		for key in shouts:
			var tag := "%s: shouts.%s" % [relative_path, key]
			check("%s: is array" % tag, shouts[key] is Array)
			if shouts[key] is Array:
				for j in range(shouts[key].size()):
					var line = shouts[key][j]
					check("%s[%d]: non-empty string" % [tag, j], line is String and not str(line).strip_edges().is_empty())

	check("%s: has 'events'" % relative_path, data.has("events"))
	if data.has("events"):
		check("%s: %s is Dictionary" % [relative_path, "events"], data["events"] is Dictionary)
	if data.has("events") and data["events"] is Dictionary:
		var events: Dictionary = data["events"]
		for key in events:
			var tag := "%s: events.%s" % [relative_path, key]
			check("%s: is array" % tag, events[key] is Array)
			if events[key] is Array:
				for j in range(events[key].size()):
					var entry = events[key][j]
					var etag := "%s[%d]" % [tag, j]
					if entry is String:
						check("%s: string entry" % etag, not str(entry).strip_edges().is_empty())
					elif entry is Dictionary:
						check("%s: has 'event'" % etag, entry.has("event"))
						if entry.has("event"):
							check("%s: 'event' is string" % etag, entry["event"] is String)
						if entry.has("pos"):
							check("%s: %s is Array" % [etag, "pos"], entry["pos"] is Array)
						if entry.has("pos") and entry["pos"] is Array:
							check("%s: 'pos' has 3 numbers" % etag, entry["pos"].size() == 3)
					else:
						check("%s: string or object" % etag, false)

## Every sound("name") in a super scene or victory scene must exist for the fighters that use
## the scene (SuperScene.sound() stays silent when a file is missing).
func _validate_super_sounds() -> void:
	var call := RegEx.create_from_string("\\bsound\\(\"(\\w+)\"")
	var found := 0
	for file in ResourceLoader.list_directory("res://data/characters/"):
		var id := file.get_basename()
		var scripts := ["res://scripts/supers/victory/%s.gd" % id]
		for move_file in ResourceLoader.list_directory("res://data/moves/%s/" % id):
			var cinematic := str(load("res://data/moves/%s/%s" % [id, move_file]).cinematic)
			if cinematic != "":
				scripts.append("res://scripts/supers/scenes/%s.gd" % cinematic)
		for path: String in scripts:
			for hit in call.search_all(FileAccess.get_file_as_string(path)):
				var base := "res://assets/audio/supers/%s/%s" % [id, hit.get_string(1)]
				found += 1
				check("%s: sound \"%s\" exists for %s" % [path.get_file(), hit.get_string(1), id],
					ResourceLoader.exists(base + ".ogg") or ResourceLoader.exists(base + ".wav"))
	check("the super scenes' sounds were found", found > 20, "%d" % found)
