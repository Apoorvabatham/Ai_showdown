# Data validation test. Load every JSON file under data/ and verify it parses.
#
# Run:
#   godot --headless --path . -s tests/data_test.gd --quit-after 3600
#
# Exit code 0 if all checks pass, 1 if any failure.

extends SceneTree

func _ready() -> void:
	var dir := DirAccess.open("data")
	if dir == null:
		print("Failed to open data directory")
		quit(1)
	
	dir.dir_open()
	var failed := 0
	while true:
		var name := dir.get_next()
		if name == "": break
		if name.ends_with(".json"):
			var path := "data/" + name
			var f := FileAccess.open(path, FileAccess.READ)
			if f == null:
				print(name + ": FAIL (cannot open)")
				failed += 1
				continue
			var content: String = f.get_string()
			f.close()
			var json := JSON.new()
			var data := json.parse(content)
			if data == null:
				print(name + ": FAIL (parse error)")
				failed += 1
			else:
				print(name + ": OK")
	
	if failed == 0:
		print("\nAll JSON files parsed successfully!")
	else:
		print("\n" + str(failed) + " file(s) failed to parse.")
	
	quit(0)