extends SceneTree
## Renders every NPC from server_farm.json and senate.json into one transparent PNG atlas
## (res://assets/ui/spectators.png, at most 2048x2048) plus res://assets/ui/spectators.json
## with each NPC's pixel region and world height in meters.
##
## Run windowed (needs a 3D renderer, without --web-skin):
##   C:\Users\batha\.local\bin\godot-q.cmd --path . -s res://tools/render_spectators.gd --quit-after 3600

const STAGE_FILES: Array[String] = [
	"res://data/stage_life/server_farm.json",
	"res://data/stage_life/senate.json",
]
const NPC_DIR := "res://data/npcs/"
const OUT_PNG := "res://assets/ui/spectators.png"
const OUT_JSON := "res://assets/ui/spectators.json"

const CELL_SIZE := Vector2i(440, 560)
const ORTHO_HEIGHT := 2.4
const CAM_Y := 1.15 # bottom of cell = -0.05 m, top = 2.35 m
const MAX_ATLAS := 2048
const PAD := 4
const ALPHA_THRESHOLD := 0.04


func _initialize() -> void:
	await process_frame
	var settings: Node = root.get_node("Settings")
	settings.graphics = settings.Graphics.HIGH
	settings.auto_graphics = false
	settings.resolution = settings.RESOLUTIONS.size() - 1
	settings.apply_graphics(root)

	var entries := _collect_npcs()
	if entries.is_empty():
		push_error("render_spectators: no NPCs found")
		quit(1)
		return

	var mpp := ORTHO_HEIGHT / float(CELL_SIZE.y)
	var floor_py := clampi(roundi((CAM_Y + ORTHO_HEIGHT * 0.5) / mpp), 0, CELL_SIZE.y)

	var sprites: Array[Dictionary] = []
	for entry: Dictionary in entries:
		var id: String = entry.npc
		var pose: StringName = StringName(str(entry.pose))
		var path := NPC_DIR + id + ".tres"
		if not ResourceLoader.exists(path):
			push_warning("render_spectators: missing %s" % path)
			continue
		var data := load(path) as CharacterData
		if data == null or data.model_scene == null:
			push_warning("render_spectators: invalid CharacterData %s" % path)
			continue
		var raw := await _render_npc(data, pose)
		var crop := _trim_sprite(raw, floor_py)
		var img := raw.get_region(crop)
		var world_height := float(crop.size.y) * mpp
		sprites.append({
			"npc": id,
			"pose": String(pose),
			"image": img,
			"w": crop.size.x,
			"h": crop.size.y,
			"height": snappedf(world_height, 0.001),
		})
		print("rendered ", id, " (", pose, ") -> ", crop.size, " h=", snappedf(world_height, 0.001))

	if sprites.is_empty():
		push_error("render_spectators: nothing rendered")
		quit(1)
		return

	# Sort tallest first for clean shelf packing.
	sprites.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.h) > int(b.h))

	var atlas_w := MAX_ATLAS
	var cursor_x := PAD
	var cursor_y := PAD
	var shelf_h := 0
	for s: Dictionary in sprites:
		var w: int = s.w
		var h: int = s.h
		if cursor_x + w + PAD > atlas_w:
			cursor_x = PAD
			cursor_y += shelf_h + PAD
			shelf_h = 0
		s["x"] = cursor_x
		s["y"] = cursor_y
		cursor_x += w + PAD
		shelf_h = maxi(shelf_h, h)

	var atlas_h := _next_pow2_or_cap(cursor_y + shelf_h + PAD, MAX_ATLAS)
	if cursor_y + shelf_h + PAD > MAX_ATLAS:
		push_error("render_spectators: atlas height %d exceeds %d" % [cursor_y + shelf_h + PAD, MAX_ATLAS])
		quit(1)
		return

	var atlas := Image.create(atlas_w, atlas_h, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	var npcs_json := {}
	for s: Dictionary in sprites:
		var img: Image = s.image
		var rect := Rect2i(0, 0, s.w, s.h)
		atlas.blit_rect(img, rect, Vector2i(s.x, s.y))
		npcs_json[s.npc] = {
			"region": [s.x, s.y, s.w, s.h],
			"height": s.height,
		}

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_PNG.get_base_dir()))
	var png_err := atlas.save_png(OUT_PNG)
	if png_err != OK:
		push_error("render_spectators: failed to save %s (%d)" % [OUT_PNG, png_err])
		quit(1)
		return

	var meta := {
		"atlas": OUT_PNG,
		"size": [atlas_w, atlas_h],
		"npcs": npcs_json,
	}
	var out_file := FileAccess.open(OUT_JSON, FileAccess.WRITE)
	if out_file == null:
		push_error("render_spectators: failed to open %s" % OUT_JSON)
		quit(1)
		return
	out_file.store_string(JSON.stringify(meta, "\t") + "\n")
	out_file.close()
	print("saved ", OUT_PNG, " (", atlas_w, "x", atlas_h, ") and ", OUT_JSON, " (", npcs_json.size(), " NPCs)")
	quit()


func _collect_npcs() -> Array[Dictionary]:
	var seen := {}
	var out: Array[Dictionary] = []
	for path: String in STAGE_FILES:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			push_error("render_spectators: cannot open %s" % path)
			continue
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		if not parsed is Dictionary:
			continue
		for actor: Variant in parsed.get("actors", []):
			if not actor is Dictionary:
				continue
			var id := str(actor.get("npc", ""))
			if id == "" or seen.has(id):
				continue
			seen[id] = true
			out.append({
				"npc": id,
				"pose": str(actor.get("pose", "stand")),
			})
	return out


func _render_npc(character: CharacterData, pose: StringName) -> Image:
	var vp := SubViewport.new()
	vp.size = CELL_SIZE
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.95, 0.96, 1.0)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_energy = 0.85
	key.light_color = Color(1.0, 0.99, 0.96)
	vp.add_child(key)
	key.look_at_from_position(Vector3(0.5, 2.0, -3.0), Vector3(0, 1.0, 0))

	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.45
	fill.light_color = Color(0.92, 0.95, 1.0)
	vp.add_child(fill)
	fill.look_at_from_position(Vector3(-0.7, 1.2, -3.0), Vector3(0, 1.0, 0))

	var model := FighterModel.new()
	vp.add_child(model)
	model.build(character, false)
	var clip: StringName = StageActor.POSE_CLIPS.get(pose, &"ual1/Idle")
	for i in 10:
		model.show_clip(clip, 0.4, 1.0, 1.0 / 60.0)
		await process_frame

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = ORTHO_HEIGHT
	vp.add_child(camera)
	camera.look_at_from_position(Vector3(0, CAM_Y, -5.0), Vector3(0, CAM_Y, 0.0))
	camera.current = true
	for i in 4:
		await process_frame

	var image := vp.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	vp.queue_free()
	await process_frame
	return image


## Trims symmetrically around the horizontal center so the quad stays centered on x = 0,
## and locks the bottom edge to floor_py (or lower if feet extend slightly below y = 0).
func _trim_sprite(image: Image, floor_py: int) -> Rect2i:
	var w := image.get_width()
	var h := image.get_height()
	var min_x := w
	var max_x := -1
	var min_y := h
	var max_y := -1
	for y in h:
		for x in w:
			if image.get_pixel(x, y).a >= ALPHA_THRESHOLD:
				min_x = mini(min_x, x)
				max_x = maxi(max_x, x)
				min_y = mini(min_y, y)
				max_y = maxi(max_y, y)
	if max_x < min_x:
		return Rect2i(0, 0, w, h)
	var center_x := w / 2
	var half_w := maxi(center_x - min_x, max_x - center_x) + 2
	var left := clampi(center_x - half_w, 0, w - 1)
	var right := clampi(center_x + half_w, left + 1, w)
	var top := clampi(min_y - 2, 0, h - 1)
	var bottom := clampi(maxi(max_y + 1, floor_py), top + 1, h)
	return Rect2i(left, top, right - left, bottom - top)


func _next_pow2_or_cap(value: int, cap: int) -> int:
	var p := 1
	while p < value and p < cap:
		p *= 2
	return mini(p, cap)
