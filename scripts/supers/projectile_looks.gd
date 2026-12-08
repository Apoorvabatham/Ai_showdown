class_name ProjectileLooks
extends RefCounted
## Modelled shots for supers and specials (MoveData.projectile_look), built from simple
## meshes in code: a search bar, a graphics card. Cosmetic only: the simulation never reads
## them. Projectile builds one in _ready() and calls animate() every frame.
##
## To add a look: a case in build(), orient() and animate(). Bigger props (3D models from
## assets/props/supers/, docs/TASKS.md O2) can replace these later.

const PROP_DIR := "res://assets/props/supers/"

const SEARCH_QUERIES := ["how to win a fight", "am I losing?", "best combo 2026", "ten blue links",
	"is it over?", "near me: pain"]


static func _load_prop(subpath: String) -> Node3D:
	var path := PROP_DIR + subpath + ".tscn"
	if ResourceLoader.exists(path):
		var scene := load(path) as PackedScene
		if scene:
			return scene.instantiate() as Node3D
	return null


static func build(look: StringName, color: Color) -> Node3D:
	match look:
		&"search_bar":
			return _search_bar(color)
		&"gpu":
			return _gpu(color)
		&"container":
			return _container(color)
		&"mini_rocket":
			return _mini_rocket(color)
		&"paper_dragon":
			return _paper_dragon(color)
		&"rulebook":
			return _rulebook(color)
		&"word_token":
			return _word_token(color)
		&"net_node":
			return _net_node(color)
		&"money_bag":
			return _money_bag(color)
		&"feed_card":
			return _feed_card(color)
		&"like_bomb":
			return _like_bomb(color)
		&"barrier":
			return _barrier(color)
	push_warning("ProjectileLooks: unknown look %s" % look)
	return Node3D.new()


## Starting rotation: a search bar faces the camera (animate keeps it so); a GPU starts
## tumbled at an angle picked from `seed_value` (cosmetic).
static func orient(look: StringName, direction: Vector3, seed_value: int) -> Basis:
	if look == &"like_bomb":
		# Faces +Z toward the fight camera (animate keeps it facing the camera).
		return Basis.IDENTITY
	if look == &"paper_dragon" or look == &"barrier":
		var flat := Vector3(direction.x, 0.0, direction.z)
		return Basis.looking_at(flat.normalized()) if flat.length_squared() > 0.001 else Basis.IDENTITY
	if look == &"mini_rocket" or look == &"rulebook" or look == &"word_token" or look == &"net_node" or look == &"feed_card":
		# Nose (-Z) along the flight direction.
		var dir := direction.normalized() if direction.length_squared() > 0.001 else Vector3.FORWARD
		var up := Vector3.FORWARD if absf(dir.y) > 0.99 else Vector3.UP
		return Basis.looking_at(dir, up)
	if look == &"gpu" or look == &"container" or look == &"money_bag":
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		if look == &"container":
			return Basis.from_euler(Vector3(0.0, 0.0, rng.randf() * TAU))
		return Basis.from_euler(Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6)))
	return Basis.IDENTITY


static func animate(node: Node3D, look: StringName, direction: Vector3, age: float, delta: float) -> void:
	match look:
		&"search_bar":
			# Pops in, then faces the camera with a slight wobble as it flies.
			var pop := clampf(age / 0.12, 0.0, 1.0)
			var camera := node.get_viewport().get_camera_3d() if node.is_inside_tree() else null
			if camera:
				var away := node.global_position - camera.global_position
				if away.length_squared() > 0.001:
					node.global_basis = Basis.looking_at(away.normalized()) * Basis(Vector3.FORWARD, 0.08 * sin(age * 9.0))
			node.scale = Vector3.ONE * lerpf(0.3, 1.0, pop)
		&"mini_rocket":
			# The exhaust flame flickers.
			var flame := node.get_node_or_null("Flame") as Node3D
			if flame:
				flame.scale = Vector3(1.0 + 0.25 * sin(age * 70.0), 1.0 + 0.25 * sin(age * 70.0), 1.0 + 0.4 * sin(age * 53.0 + 1.0))
		&"container":
			# Tumbles end over end along its flight.
			node.rotate(Vector3(0, 0, 1), -5.0 * delta)
		&"paper_dragon":
			# The body weaves up and down behind the head like dancers carrying it.
			for part: Node in node.get_children():
				if part is Node3D and part.has_meta(&"segment"):
					var k: int = part.get_meta(&"segment")
					part.position.y = float(part.get_meta(&"rest_y")) + 0.16 * sin(age * 11.0 - k * 0.9)
					part.position.x = 0.08 * sin(age * 6.0 - k * 0.7)
		&"gpu":
			# Tumbles as it falls; the fans spin.
			var axis: Vector3 = node.get_meta(&"tumble_axis", Vector3.RIGHT)
			node.rotate(axis, 4.0 * delta)
			for fan_name in [&"Fan1", &"Fan2"]:
				var fan := node.get_node_or_null(NodePath(fan_name)) as Node3D
				if fan:
					fan.rotate_object_local(Vector3.FORWARD, 30.0 * delta)
		&"rulebook":
			node.rotation.z = 0.08 * sin(age * 7.0)
		&"word_token":
			var camera := node.get_viewport().get_camera_3d() if node.is_inside_tree() else null
			if camera:
				var away := node.global_position - camera.global_position
				if away.length_squared() > 0.001:
					node.global_basis = Basis.looking_at(away.normalized()) * Basis(Vector3.FORWARD, 0.06 * sin(age * 10.0))
			node.position.y += sin(age * 8.0) * 0.002
		&"net_node":
			var pulse := 1.0 + 0.15 * sin(age * 20.0)
			node.scale = Vector3.ONE * pulse
			var ring := node.get_node_or_null("Ring") as Node3D
			if ring:
				ring.rotate_z(12.0 * delta)
				ring.rotate_x(6.0 * delta)
			var dendrites := node.get_node_or_null("Dendrites") as Node3D
			if dendrites:
				dendrites.rotate_y(8.0 * delta)
				dendrites.rotate_z(5.0 * delta)
		&"money_bag":
			var axis: Vector3 = node.get_meta(&"tumble_axis", Vector3.RIGHT)
			node.rotate(axis, 3.5 * delta)
		&"feed_card":
			var camera := node.get_viewport().get_camera_3d() if node.is_inside_tree() else null
			if camera:
				var away := node.global_position - camera.global_position
				if away.length_squared() > 0.001:
					node.global_basis = Basis.looking_at(away.normalized()) * Basis(Vector3.FORWARD, 0.12 * sin(age * 12.0))
			node.scale = Vector3.ONE * (1.0 + 0.08 * sin(age * 16.0))
		&"like_bomb":
			var camera := node.get_viewport().get_camera_3d() if node.is_inside_tree() else null
			if camera:
				var away := node.global_position - camera.global_position
				if away.length_squared() > 0.001:
					node.global_basis = Basis.looking_at(away.normalized()) * Basis(Vector3.FORWARD, 0.15 * sin(age * 14.0))
			node.scale = Vector3.ONE * (1.0 + 0.1 * sin(age * 22.0))
			var badge := node.get_node_or_null("Badge") as Node3D
			if badge:
				badge.scale = Vector3.ONE * (1.0 + 0.2 * absf(sin(age * 18.0)))
		&"barrier":
			animate_barrier(node, direction, age, -1)


# --- Mini rocket -----------------------------------------------------------------

## ~0.6 m white rocket: nose toward -Z, flame at the back (+Z).
static func _mini_rocket(_color: Color) -> Node3D:
	var prop := _load_prop("tesla/mini_rocket")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "MiniRocket"
	var white := _metal(Color(0.9, 0.9, 0.92), 0.1)
	var red := _metal(Color(0.85, 0.15, 0.12), 0.2)
	root.add_child(_cylinder(0.065, 0.065, 0.38, Vector3.ZERO, white))
	root.add_child(_cylinder(0.0, 0.065, 0.18, Vector3(0, 0, -0.28), red, -PI * 0.5))
	root.add_child(_cylinder(0.068, 0.068, 0.04, Vector3(0, 0, -0.06), _metal(Color(0.12, 0.12, 0.14), 0.3)))
	for i in 3:
		var fin := _box(Vector3(0.015, 0.11, 0.13), Vector3.ZERO, red)
		var angle := TAU * i / 3.0
		fin.position = Vector3(0, 0.09, 0.15).rotated(Vector3.FORWARD, angle)
		fin.rotation.z = -angle
		root.add_child(fin)
	var flame := Node3D.new()
	flame.name = "Flame"
	flame.position = Vector3(0, 0, 0.19)
	flame.add_child(_cylinder(0.0, 0.055, 0.26, Vector3(0, 0, 0.13), _glow(Color(1.0, 0.45, 0.08), 2.5)))
	flame.add_child(_cylinder(0.0, 0.03, 0.16, Vector3(0, 0, 0.08), _glow(Color(1.0, 0.85, 0.45), 3.0)))
	root.add_child(flame)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.2)
	light.light_energy = 0.35
	light.omni_range = 1.0
	light.position = Vector3(0, 0, 0.5)
	root.add_child(light)
	return root


# --- Shipping container ----------------------------------------------------------

static func _container(color: Color) -> Node3D:
	var prop := _load_prop("donald/shipping_container")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "Container"
	var body_color := color
	root.add_child(_box(Vector3(1.0, 0.45, 0.45), Vector3.ZERO, _metal(body_color, 0.3)))
	# Thin raised ridges along the long sides.
	for i in 7:
		var x := -0.42 + 0.14 * i
		for z in [-0.228, 0.228]:
			root.add_child(_box(Vector3(0.03, 0.43, 0.012), Vector3(x, 0, z), _metal(body_color.darkened(0.15), 0.3)))
	# Darker door end with a locking bar pair.
	var door_color := body_color.darkened(0.45)
	root.add_child(_box(Vector3(0.02, 0.44, 0.44), Vector3(0.5, 0, 0), _metal(door_color, 0.4)))
	for y in [-0.08, 0.08]:
		root.add_child(_box(Vector3(0.03, 0.02, 0.36), Vector3(0.51, y, 0), _metal(Color(0.6, 0.6, 0.62), 0.8)))
	# "IMPORTS" on both long sides.
	for side in [1.0, -1.0]:
		var text := Label3D.new()
		text.text = "IMPORTS"
		text.font_size = 64
		text.pixel_size = 0.0022
		text.modulate = Color(0.97, 0.95, 0.9)
		text.outline_size = 4
		text.outline_modulate = body_color.darkened(0.6)
		text.shaded = false
		text.double_sided = false
		text.position = Vector3(-0.05, 0.0, 0.236 * side)
		text.rotation.y = 0.0 if side > 0.0 else PI
		root.add_child(text)
	return root


# --- Search bar ------------------------------------------------------------------

static func _search_bar(color: Color) -> Node3D:
	var prop := _load_prop("sundar/search_bar")
	if prop:
		var query := prop.get_node_or_null("Query") as Label3D
		if query:
			query.text = SEARCH_QUERIES[randi() % SEARCH_QUERIES.size()]
		return prop
	var root := Node3D.new()
	root.name = "SearchBar"
	# Coloured outline behind a white pill.
	root.add_child(_box(Vector3(1.78, 0.44, 0.04), Vector3(0, 0, -0.02), _glow(color, 2.0)))
	root.add_child(_box(Vector3(1.7, 0.36, 0.06), Vector3.ZERO, _flat(Color(0.98, 0.98, 1.0))))
	# Magnifying glass on the left.
	var lens := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.055
	torus.outer_radius = 0.085
	lens.mesh = torus
	lens.material_override = _flat(Color(0.35, 0.36, 0.4))
	lens.position = Vector3(-0.7, 0.02, 0.035)
	lens.rotation = Vector3(PI * 0.5, 0, 0)
	root.add_child(lens)
	var handle := _box(Vector3(0.025, 0.09, 0.02), Vector3(-0.64, -0.06, 0.035), _flat(Color(0.35, 0.36, 0.4)))
	handle.rotation.z = PI * 0.25
	root.add_child(handle)
	var text := Label3D.new()
	text.name = "Query"
	text.text = SEARCH_QUERIES[randi() % SEARCH_QUERIES.size()] # cosmetic: any query will do
	text.font_size = 56
	text.pixel_size = 0.0032
	text.modulate = Color(0.22, 0.23, 0.26)
	text.outline_size = 0
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text.position = Vector3(-0.58, 0.0, 0.035)
	text.shaded = false
	root.add_child(text)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 2.0
	light.omni_range = 2.5
	root.add_child(light)
	return root


# --- Paper dragon (Xi's power move) ----------------------------------------------

## A festival paper dragon facing -Z: a big red-and-gold head and a weaving body.
static func _paper_dragon(color: Color) -> Node3D:
	var prop := _load_prop("xi/paper_dragon")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "PaperDragon"
	var red := _metal(color, 0.0)
	var gold := _glow(Color(1.0, 0.78, 0.2), 1.5)
	var head := Node3D.new()
	head.set_meta(&"segment", 0)
	head.set_meta(&"rest_y", 0.0)
	head.add_child(_box(Vector3(0.5, 0.42, 0.6), Vector3(0, 0.05, 0), red))
	head.add_child(_box(Vector3(0.44, 0.12, 0.4), Vector3(0, -0.2, -0.18), red))
	head.add_child(_box(Vector3(0.52, 0.04, 0.62), Vector3(0, -0.13, 0), gold))
	for side: float in [-1.0, 1.0]:
		head.add_child(_box(Vector3(0.1, 0.1, 0.06), Vector3(0.15 * side, 0.17, -0.31), gold))
		var horn := _box(Vector3(0.05, 0.3, 0.05), Vector3(0.14 * side, 0.38, 0.12), gold)
		horn.rotation.x = -0.5
		head.add_child(horn)
		var whisker := _box(Vector3(0.3, 0.02, 0.02), Vector3(0.35 * side, -0.05, -0.28), gold)
		whisker.rotation.z = 0.4 * side
		head.add_child(whisker)
	root.add_child(head)
	for i in 7:
		var segment := Node3D.new()
		var rest_y := -0.02 * i
		segment.set_meta(&"segment", i + 1)
		segment.set_meta(&"rest_y", rest_y)
		segment.position = Vector3(0, rest_y, 0.45 + 0.3 * i)
		var size := 0.4 - 0.025 * i
		segment.add_child(_box(Vector3(size, size, 0.26), Vector3.ZERO, red))
		segment.add_child(_box(Vector3(size + 0.02, 0.05, 0.27), Vector3(0, size * 0.5, 0), gold))
		root.add_child(segment)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.2
	light.omni_range = 2.0
	root.add_child(light)
	return root


# --- Graphics card ---------------------------------------------------------------

static func _gpu(color: Color) -> Node3D:
	var prop := _load_prop("jensen/gpu_card")
	if prop:
		prop.set_meta(&"tumble_axis", Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized())
		return prop
	var root := Node3D.new()
	root.name = "GPU"
	root.set_meta(&"tumble_axis", Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized())
	# Shroud, backplate, glowing accent strip, gold PCIe fingers.
	root.add_child(_box(Vector3(0.95, 0.36, 0.14), Vector3.ZERO, _metal(Color(0.12, 0.12, 0.13), 0.6)))
	root.add_child(_box(Vector3(0.95, 0.36, 0.02), Vector3(0, 0, -0.08), _metal(Color(0.7, 0.72, 0.75), 0.9)))
	root.add_child(_box(Vector3(0.96, 0.03, 0.15), Vector3(0, 0.17, 0), _glow(color, 4.0)))
	root.add_child(_box(Vector3(0.42, 0.05, 0.02), Vector3(-0.12, -0.2, -0.04), _metal(Color(0.95, 0.75, 0.25), 1.0)))
	for i in 2:
		var fan := Node3D.new()
		fan.name = "Fan%d" % (i + 1)
		fan.position = Vector3(-0.22 + 0.44 * i, 0.0, 0.075)
		var ring := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = 0.15
		disc.bottom_radius = 0.15
		disc.height = 0.01
		ring.mesh = disc
		ring.rotation.x = PI * 0.5
		ring.material_override = _metal(Color(0.05, 0.05, 0.06), 0.3)
		fan.add_child(ring)
		for b in 5:
			var blade := _box(Vector3(0.025, 0.12, 0.012), Vector3.ZERO, _metal(Color(0.2, 0.2, 0.22), 0.4))
			blade.rotation.z = TAU * b / 5.0
			blade.position = Vector3(0.07, 0, 0.008).rotated(Vector3.FORWARD, -TAU * b / 5.0)
			fan.add_child(blade)
		fan.add_child(_box(Vector3(0.05, 0.05, 0.02), Vector3(0, 0, 0.012), _glow(color, 2.0)))
		root.add_child(fan)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.5
	light.omni_range = 2.0
	root.add_child(light)
	return root


# --- Helpers ---------------------------------------------------------------------

static func _box(size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = position
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh


## A cylinder / cone along Z (rotation_x PI/2 turns its Y axis onto +Z).
static func _cylinder(top: float, bottom: float, height: float, position: Vector3, material: Material, rotation_x := PI * 0.5) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = top
	cyl.bottom_radius = bottom
	cyl.height = height
	cyl.radial_segments = 12
	mesh.mesh = cyl
	mesh.position = position
	mesh.rotation.x = rotation_x
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh


# --- Rulebook shield (Dario's power move) ----------------------------------------

## An open glowing hardcover rulebook shield facing forward.
static func _rulebook(color: Color) -> Node3D:
	var prop := _load_prop("dario/rulebook")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "Rulebook"
	var leather := _flat(Color(0.28, 0.14, 0.08))
	var gold := _glow(Color(1.0, 0.84, 0.35), 2.0)
	var paper := _flat(Color(0.94, 0.92, 0.82))
	# Open book: two angled covers and page blocks forming a V/shield facing forward
	var left_wing := Node3D.new()
	left_wing.position = Vector3(-0.24, 0, 0)
	left_wing.rotation.y = deg_to_rad(22.0)
	left_wing.add_child(_box(Vector3(0.48, 0.65, 0.04), Vector3.ZERO, leather))
	left_wing.add_child(_box(Vector3(0.44, 0.60, 0.06), Vector3(0.02, 0, -0.02), paper))
	root.add_child(left_wing)

	var right_wing := Node3D.new()
	right_wing.position = Vector3(0.24, 0, 0)
	right_wing.rotation.y = deg_to_rad(-22.0)
	right_wing.add_child(_box(Vector3(0.48, 0.65, 0.04), Vector3.ZERO, leather))
	right_wing.add_child(_box(Vector3(0.44, 0.60, 0.06), Vector3(-0.02, 0, -0.02), paper))
	root.add_child(right_wing)

	# Spine in the middle
	root.add_child(_box(Vector3(0.08, 0.66, 0.08), Vector3(0, 0, 0.08), gold))

	# Glowing golden "RULES" shield seal in front of book
	var label := Label3D.new()
	label.text = "RULES\n★ SAFE ★"
	label.font_size = 48
	label.pixel_size = 0.003
	label.modulate = Color(1.0, 0.88, 0.3)
	label.outline_size = 4
	label.outline_modulate = Color(0.15, 0.08, 0.02)
	label.position = Vector3(0, 0, -0.08)
	label.shaded = false
	root.add_child(label)

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 2.0
	light.omni_range = 2.4
	root.add_child(light)
	return root


# --- Word Token (Yann's power move) ----------------------------------------------

static var _token_cycle := 0
const TOKEN_WORDS := ["the", "next", "token"]
const TOKEN_IDS := ["#464", "#1309", "#4037"]

static func _word_token(color: Color) -> Node3D:
	var prop := _load_prop("yann/word_token")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "WordToken"
	var word: String = TOKEN_WORDS[_token_cycle % TOKEN_WORDS.size()]
	var tid: String = TOKEN_IDS[_token_cycle % TOKEN_IDS.size()]
	_token_cycle += 1

	var card_mat := _metal(Color(0.12, 0.16, 0.24), 0.2)
	var border_mat := _glow(color, 2.0)

	root.add_child(_box(Vector3(0.72, 0.36, 0.06), Vector3.ZERO, card_mat))
	root.add_child(_box(Vector3(0.74, 0.03, 0.07), Vector3(0, 0.18, 0), border_mat))
	root.add_child(_box(Vector3(0.74, 0.03, 0.07), Vector3(0, -0.18, 0), border_mat))
	root.add_child(_box(Vector3(0.03, 0.38, 0.07), Vector3(0.36, 0, 0), border_mat))
	root.add_child(_box(Vector3(0.03, 0.38, 0.07), Vector3(-0.36, 0, 0), border_mat))

	var lbl := Label3D.new()
	lbl.text = "\"%s\"" % word
	lbl.font_size = 40
	lbl.pixel_size = 0.0045
	lbl.modulate = Color(1.0, 0.98, 0.9)
	lbl.position = Vector3(0, 0.02, 0.04)
	root.add_child(lbl)

	var sub_lbl := Label3D.new()
	sub_lbl.text = tid
	sub_lbl.font_size = 20
	sub_lbl.pixel_size = 0.0035
	sub_lbl.modulate = color
	sub_lbl.position = Vector3(0, -0.11, 0.04)
	root.add_child(sub_lbl)

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 0.9
	light.omni_range = 1.8
	root.add_child(light)

	return root


# --- Neural-net node (Geoff's power move) ----------------------------------------

## A glowing synaptic node with radial axons and an electric orbital ring.
static func _net_node(color: Color) -> Node3D:
	var prop := _load_prop("geoff/net_node")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "NetNode"

	var core_mat := _glow(color.lerp(Color.WHITE, 0.4), 2.2)
	root.add_child(_sphere(0.15, Vector3.ZERO, core_mat))
	root.add_child(_sphere(0.08, Vector3.ZERO, _glow(Color.WHITE, 3.5)))

	var dendrites := Node3D.new()
	dendrites.name = "Dendrites"
	root.add_child(dendrites)

	var spoke_mat := _glow(color, 1.8)
	var tip_mat := _glow(Color(1.0, 0.95, 0.6), 2.8)

	var dirs := [
		Vector3(1, 0.4, 0).normalized(),
		Vector3(-1, 0.3, 0.2).normalized(),
		Vector3(0.2, 1, -0.3).normalized(),
		Vector3(-0.3, -1, 0.2).normalized(),
		Vector3(0.4, -0.2, 1).normalized(),
		Vector3(-0.4, 0.2, -1).normalized()
	]
	for dir: Vector3 in dirs:
		var spoke_node := Node3D.new()
		spoke_node.position = dir * 0.16
		var spoke := _cylinder(0.015, 0.025, 0.22, Vector3(0, 0, 0.11), spoke_mat, 0.0)
		spoke_node.add_child(spoke)
		spoke_node.add_child(_sphere(0.04, Vector3(0, 0, 0.22), tip_mat))
		var up := Vector3.UP
		if absf(dir.dot(up)) > 0.95:
			up = Vector3.RIGHT
		spoke_node.basis = Basis.looking_at(dir, up)
		dendrites.add_child(spoke_node)

	var ring_node := Node3D.new()
	ring_node.name = "Ring"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.22
	ring_mesh.outer_radius = 0.26
	var ring_inst := MeshInstance3D.new()
	ring_inst.mesh = ring_mesh
	ring_inst.material_override = _glow(color.lerp(Color.CYAN, 0.3), 2.4)
	ring_node.add_child(ring_inst)
	root.add_child(ring_node)

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.6
	light.omni_range = 2.4
	root.add_child(light)

	return root


# --- Money bag (Ram's power move) -----------------------------------------------

## A burlap funding money bag stamped with a green "$" sign.
static func _money_bag(color: Color) -> Node3D:
	var prop := _load_prop("ram/money_bag")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "MoneyBag"
	root.set_meta(&"tumble_axis", Vector3(randf_range(-1.0, 1.0), randf_range(-0.5, 0.5), randf_range(-1.0, 1.0)).normalized())

	var burlap := _metal(Color(0.82, 0.74, 0.58), 0.0)
	var rope_mat := _metal(Color(0.75, 0.62, 0.32), 0.1)
	var green_glow := _glow(Color(0.2, 0.95, 0.4), 2.5)

	# Main bag body (squat rounded pouch)
	var body := MeshInstance3D.new()
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.22
	body_mesh.height = 0.36
	body.mesh = body_mesh
	body.material_override = burlap
	body.position = Vector3(0, -0.05, 0)
	root.add_child(body)

	# Cinch rope / neck ring
	var cinch := MeshInstance3D.new()
	var cinch_mesh := TorusMesh.new()
	cinch_mesh.inner_radius = 0.07
	cinch_mesh.outer_radius = 0.10
	cinch.mesh = cinch_mesh
	cinch.material_override = rope_mat
	cinch.position = Vector3(0, 0.12, 0)
	cinch.rotation.x = PI * 0.5
	root.add_child(cinch)

	# Flared gathered cloth collar at top
	var collar := _cylinder(0.12, 0.06, 0.10, Vector3(0, 0.18, 0), burlap, 0.0)
	root.add_child(collar)

	# Stamped green "$" sign on front and back
	for side in [1.0, -1.0]:
		var dollar := Label3D.new()
		dollar.text = "$"
		dollar.font_size = 56
		dollar.pixel_size = 0.005
		dollar.modulate = Color(0.15, 0.9, 0.35)
		dollar.outline_modulate = Color(0.02, 0.2, 0.06)
		dollar.position = Vector3(0, -0.05, 0.22 * side)
		dollar.rotation.y = 0.0 if side > 0 else PI
		root.add_child(dollar)

	# Small golden coin peek / emerald spark
	root.add_child(_sphere(0.045, Vector3(0, 0.15, 0.03), green_glow))

	var light := OmniLight3D.new()
	light.light_color = Color(0.3, 1.0, 0.5)
	light.light_energy = 1.2
	light.omni_range = 1.8
	root.add_child(light)

	return root


# --- Feed card (AGI's power move) -----------------------------------------------

## A glowing social media feed card with avatar, video thumbnail, and engagement metrics.
static func _feed_card(color: Color) -> Node3D:
	var prop := _load_prop("algorithm/feed_card")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "FeedCard"

	var dark_card := _metal(Color(0.08, 0.10, 0.15), 0.2)
	var glow_cyan := _glow(color, 2.2)
	var glow_pink := _glow(Color(1.0, 0.25, 0.65), 2.2)

	# Card base
	root.add_child(_box(Vector3(0.52, 0.72, 0.03), Vector3.ZERO, dark_card))
	# Glowing edge frame
	root.add_child(_box(Vector3(0.54, 0.02, 0.04), Vector3(0, 0.36, 0), glow_cyan))
	root.add_child(_box(Vector3(0.54, 0.02, 0.04), Vector3(0, -0.36, 0), glow_cyan))
	root.add_child(_box(Vector3(0.02, 0.74, 0.04), Vector3(0.26, 0, 0), glow_cyan))
	root.add_child(_box(Vector3(0.02, 0.74, 0.04), Vector3(-0.26, 0, 0), glow_cyan))

	# Video thumbnail area
	root.add_child(_box(Vector3(0.44, 0.36, 0.015), Vector3(0, 0.04, 0.02), _glow(Color(0.2, 0.5, 0.8), 1.2)))

	# Avatar circle at top-left
	root.add_child(_cylinder(0.035, 0.035, 0.02, Vector3(-0.16, 0.26, 0.025), glow_pink, 0.0))

	# User handle label
	var handle := Label3D.new()
	handle.text = "@agi"
	handle.font_size = 22
	handle.pixel_size = 0.004
	handle.modulate = Color(0.9, 0.95, 1.0)
	handle.position = Vector3(0.02, 0.26, 0.025)
	root.add_child(handle)

	# Engagement stats footer
	var stats := Label3D.new()
	stats.text = "♥ 1.2M  🔁 450K"
	stats.font_size = 20
	stats.pixel_size = 0.0035
	stats.modulate = Color(1.0, 0.4, 0.7)
	stats.position = Vector3(0, -0.24, 0.025)
	root.add_child(stats)

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.0
	light.omni_range = 1.6
	root.add_child(light)

	return root


# --- Like bomb (Zuckerbot's power move) -----------------------------------------

## A chunky blue thumbs-up "Like" bomb with a pulsing notification heart badge (made-up, no logo).
static func _like_bomb(color: Color) -> Node3D:
	var prop := _load_prop("zuckerbot/like_bomb")
	if prop:
		return prop
	var root := Node3D.new()
	root.name = "LikeBomb"

	var blue := _metal(color, 0.15)
	var blue_hi := _metal(color.lightened(0.22), 0.15)
	var blue_glow := _glow(color.lightened(0.25), 1.8)
	var cuff := _flat(Color(0.95, 0.97, 1.0))
	var heart_pink := _glow(Color(1.0, 0.24, 0.48), 2.2)

	# White cuff on the wrist side (-X) with a small blue button.
	root.add_child(_box(Vector3(0.11, 0.27, 0.15), Vector3(-0.20, -0.06, 0.0), cuff))
	root.add_child(_cylinder(0.022, 0.022, 0.17, Vector3(-0.20, -0.13, 0.0), blue))

	# Chunky blue palm block.
	root.add_child(_box(Vector3(0.25, 0.28, 0.14), Vector3(-0.02, -0.05, 0.0), blue))

	# Four stacked curled fingers (+X side).
	for i in 4:
		var fy := 0.058 - 0.072 * i
		var fw := 0.13 - 0.008 * i
		var mat := blue_hi if i % 2 == 0 else blue
		root.add_child(_box(Vector3(fw, 0.058, 0.135), Vector3(0.14, fy, 0.0), mat))
		root.add_child(_sphere(0.032, Vector3(0.14 + fw * 0.48, fy, 0.0), mat))

	# Raised thumb (+Y): tilted knuckle + glowing rounded tip.
	var thumb := Node3D.new()
	thumb.name = "Thumb"
	thumb.position = Vector3(-0.02, 0.16, 0.0)
	thumb.rotation.z = -0.2
	thumb.add_child(_box(Vector3(0.11, 0.16, 0.13), Vector3.ZERO, blue_hi))
	thumb.add_child(_sphere(0.066, Vector3(0.0, 0.09, 0.0), blue_glow))
	root.add_child(thumb)

	# Pulsing notification heart/like badge on the upper right.
	var badge := Node3D.new()
	badge.name = "Badge"
	badge.position = Vector3(0.20, 0.20, 0.05)
	badge.add_child(_sphere(0.068, Vector3.ZERO, heart_pink))
	var badge_lbl := Label3D.new()
	badge_lbl.text = "♥"
	badge_lbl.font_size = 36
	badge_lbl.pixel_size = 0.003
	badge_lbl.modulate = Color(1.0, 0.96, 0.98)
	badge_lbl.position = Vector3(0.0, 0.0, 0.072)
	badge_lbl.shaded = false
	badge.add_child(badge_lbl)
	root.add_child(badge)

	# "+1" stamp on the front (+Z) face of the palm.
	var plus_one := Label3D.new()
	plus_one.text = "+1"
	plus_one.font_size = 44
	plus_one.pixel_size = 0.0036
	plus_one.modulate = Color(0.97, 0.99, 1.0)
	plus_one.outline_size = 4
	plus_one.outline_modulate = color.darkened(0.6)
	plus_one.position = Vector3(-0.01, -0.05, 0.08)
	plus_one.shaded = false
	root.add_child(plus_one)

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.4
	light.omni_range = 2.0
	root.add_child(light)

	return root


static func _sphere(radius: float, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	mesh.mesh = s
	mesh.position = position
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh



static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


static func _metal(color: Color, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = 0.35
	return m


static func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


# --- Border wall (Donald's "Build the Wall" barrier) -----------------------------

const BARRIER_RISE_TIME := 0.28
const BARRIER_SINK_TICKS := 12


## Animates the barrier wall rising from the floor on spawn and sinking back at expiry.
## `ticks_left` < 0 skips the expiry sink (e.g. standalone preview).
static func animate_barrier(node: Node3D, direction: Vector3, age: float, ticks_left: int) -> void:
	node.basis = orient(&"barrier", direction, 0)
	var y := 0.0
	if age < BARRIER_RISE_TIME:
		var t := clampf(age / BARRIER_RISE_TIME, 0.0, 1.0)
		if t < 0.75:
			var u := t / 0.75
			y = lerpf(-2.22, 0.06, 1.0 - (1.0 - u) * (1.0 - u))
		else:
			var u := (t - 0.75) / 0.25
			y = lerpf(0.06, 0.0, u * u * (3.0 - 2.0 * u))
	elif ticks_left >= 0 and ticks_left <= BARRIER_SINK_TICKS:
		var sink := 1.0 - clampf(float(ticks_left) / float(BARRIER_SINK_TICKS), 0.0, 1.0)
		y = lerpf(0.0, -2.25, sink * sink)
	node.position.y = y
	var light := node.get_node_or_null("Light") as OmniLight3D
	if light:
		light.light_energy = 0.7 + 0.15 * sin(age * 6.0)


## One-shot ground dust puff spanning the base of the rising wall.
static func barrier_dust() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.85, 0.06, 0.18)
	process.direction = Vector3.UP
	process.spread = 80.0
	process.initial_velocity_min = 0.8
	process.initial_velocity_max = 2.2
	process.gravity = Vector3(0.0, -0.4, 0.0)
	process.damping_min = 1.8
	process.damping_max = 3.0
	process.scale_min = 1.5
	process.scale_max = 3.0
	process.color = Color(0.84, 0.78, 0.70, 0.7)
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.75))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = Vector2(0.36, 0.36)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = SuperStandins.soft_dot()
	quad.material = mat
	var particles := GPUParticles3D.new()
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.amount = 40
	particles.lifetime = 0.95
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.local_coords = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


## Parody border wall segment (~1.8 m wide x 2.2 m tall x 0.3 m thick, origin at floor centre):
## concrete plinth, staggered brick lower wall, vertical steel slats, gold trim/finials,
## and double-sided "BUILD THE WALL" / "KEEP OUT" signs.
static func _barrier(_color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "BuildTheWall"

	var concrete_dark := _metal(Color(0.46, 0.44, 0.41), 0.0)
	concrete_dark.roughness = 0.92
	var concrete_light := _metal(Color(0.76, 0.71, 0.62), 0.0)
	concrete_light.roughness = 0.85
	var mortar := _metal(Color(0.72, 0.69, 0.64), 0.0)
	mortar.roughness = 0.92
	var brick_mats: Array[StandardMaterial3D] = []
	for c: Color in [Color(0.66, 0.24, 0.17), Color(0.57, 0.20, 0.14), Color(0.73, 0.30, 0.20)]:
		var bm := _metal(c, 0.0)
		bm.roughness = 0.88
		brick_mats.append(bm)
	var steel_dark := _metal(Color(0.18, 0.20, 0.24), 0.75)
	steel_dark.roughness = 0.36
	var steel_rail := _metal(Color(0.28, 0.30, 0.35), 0.8)
	steel_rail.roughness = 0.32
	var gold := _metal(Color(0.98, 0.78, 0.22), 0.92)
	gold.roughness = 0.22
	gold.emission_enabled = true
	gold.emission = Color(0.85, 0.58, 0.10)
	gold.emission_energy_multiplier = 0.2
	var hazard_yellow := _metal(Color(0.95, 0.75, 0.12), 0.1)
	var hazard_black := _metal(Color(0.08, 0.08, 0.10), 0.1)
	var navy_sign := _metal(Color(0.09, 0.15, 0.32), 0.1)
	navy_sign.roughness = 0.45
	var red_banner := _metal(Color(0.78, 0.14, 0.16), 0.05)
	red_banner.roughness = 0.5

	# Concrete foundation curb.
	_add_shadow_box(root, Vector3(1.80, 0.12, 0.30), Vector3(0.0, 0.06, 0.0), concrete_dark)
	_add_shadow_box(root, Vector3(1.74, 0.08, 0.27), Vector3(0.0, 0.16, 0.0), concrete_light)

	# End pilasters with gold trim collars, hazard stripes, finials, and end-cap signs.
	for side: float in [-1.0, 1.0]:
		var px := side * 0.78
		_add_shadow_box(root, Vector3(0.24, 1.92, 0.28), Vector3(px, 1.14, 0.0), concrete_light)
		root.add_child(_box(Vector3(0.26, 0.055, 0.295), Vector3(px, 0.80, 0.0), gold))
		root.add_child(_box(Vector3(0.265, 0.065, 0.30), Vector3(px, 2.08, 0.0), gold))
		root.add_child(_box(Vector3(0.22, 0.04, 0.25), Vector3(px, 2.13, 0.0), gold))
		root.add_child(_sphere(0.062, Vector3(px, 2.19, 0.0), gold))
		for hi in 3:
			var hm := hazard_yellow if hi % 2 == 0 else hazard_black
			root.add_child(_box(Vector3(0.252, 0.07, 0.085), Vector3(px, 0.30, (hi - 1) * 0.092), hm))
		# End-cap "KEEP OUT / BUILD THE WALL" plaque facing outward (+/-X) for the side camera.
		root.add_child(_box(Vector3(0.012, 0.46, 0.26), Vector3(side * 0.900, 1.46, 0.0), gold))
		root.add_child(_box(Vector3(0.016, 0.41, 0.225), Vector3(side * 0.903, 1.46, 0.0), navy_sign))
		root.add_child(_box(Vector3(0.018, 0.085, 0.225), Vector3(side * 0.904, 1.622, 0.0), red_banner))
		root.add_child(_barrier_label("KEEP OUT", 20, 0.0019, Color(0.98, 0.96, 0.9),
				Color(0.18, 0.02, 0.02), Vector3(side * 0.916, 1.622, 0.0), PI * 0.5 * side, 0.0))
		root.add_child(_barrier_label("BUILD\nTHE\nWALL", 38, 0.0021, Color(1.0, 0.92, 0.58),
				Color(0.03, 0.05, 0.12), Vector3(side * 0.915, 1.41, 0.0), PI * 0.5 * side, -8.0))

	# Lower brick masonry section (5 staggered courses on both +/-Z faces).
	_add_shadow_box(root, Vector3(1.32, 0.57, 0.21), Vector3(0.0, 0.485, 0.0), mortar)
	for row in 5:
		var by := 0.260 + row * 0.105
		if row % 2 == 0:
			for col in 5:
				var bx := -0.516 + col * 0.258
				root.add_child(_box(Vector3(0.232, 0.086, 0.246), Vector3(bx, by, 0.0),
						brick_mats[(row * 3 + col) % brick_mats.size()]))
		else:
			for col in 4:
				var bx := -0.387 + col * 0.258
				root.add_child(_box(Vector3(0.232, 0.086, 0.246), Vector3(bx, by, 0.0),
						brick_mats[(row * 3 + col + 1) % brick_mats.size()]))
			for end_s: float in [-1.0, 1.0]:
				root.add_child(_box(Vector3(0.114, 0.086, 0.246), Vector3(end_s * 0.580, by, 0.0),
						brick_mats[(row + int(end_s > 0.0)) % brick_mats.size()]))
	# Stone + gold sill ledge above the brick section.
	_add_shadow_box(root, Vector3(1.34, 0.055, 0.26), Vector3(0.0, 0.79, 0.0), concrete_light)
	root.add_child(_box(Vector3(1.34, 0.024, 0.275), Vector3(0.0, 0.828, 0.0), gold))

	# Upper vertical steel-slat border fence + gold anti-climb top cornice.
	for i in 7:
		var sx := -0.54 + 0.18 * i
		_add_shadow_box(root, Vector3(0.078, 1.22, 0.13), Vector3(sx, 1.45, 0.0), steel_dark)
		root.add_child(_cylinder(0.0, 0.042, 0.07, Vector3(sx, 2.20, 0.0), gold, 0.0))
	for ry in [1.02, 1.90]:
		root.add_child(_box(Vector3(1.32, 0.055, 0.155), Vector3(0.0, ry, 0.0), steel_rail))
	_add_shadow_box(root, Vector3(1.34, 0.11, 0.23), Vector3(0.0, 2.11, 0.0), gold)

	# Double-sided "BUILD THE WALL" executive sign framed inside the steel slats.
	_add_shadow_box(root, Vector3(0.88, 0.42, 0.185), Vector3(0.0, 1.46, 0.0), gold)
	root.add_child(_box(Vector3(0.81, 0.35, 0.200), Vector3(0.0, 1.46, 0.0), navy_sign))
	root.add_child(_box(Vector3(0.81, 0.082, 0.208), Vector3(0.0, 1.594, 0.0), red_banner))
	for side: float in [1.0, -1.0]:
		var yaw := 0.0 if side > 0.0 else PI
		root.add_child(_barrier_label("★ BORDER WALL ★", 20, 0.0020, Color(0.98, 0.96, 0.9),
				Color(0.18, 0.02, 0.02), Vector3(0.0, 1.594, 0.107 * side), yaw, 0.0))
		root.add_child(_barrier_label("BUILD\nTHE WALL", 46, 0.0028, Color(1.0, 0.92, 0.58),
				Color(0.03, 0.05, 0.12), Vector3(0.0, 1.41, 0.105 * side), yaw, -8.0))

	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.82, 0.38)
	light.light_energy = 0.7
	light.omni_range = 2.4
	light.position = Vector3(0.0, 1.6, 0.0)
	root.add_child(light)
	return root


static func _add_shadow_box(parent: Node3D, size: Vector3, position: Vector3, material: Material) -> void:
	var mesh := _box(size, position, material)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mesh)


static func _barrier_label(text: String, font_size: int, pixel_size: float, modulate: Color,
		outline_color: Color, position: Vector3, yaw: float, spacing: float) -> Label3D:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = font_size
	lbl.pixel_size = pixel_size
	lbl.modulate = modulate
	lbl.outline_size = 7
	lbl.outline_modulate = outline_color
	lbl.line_spacing = spacing
	lbl.position = position
	lbl.rotation.y = yaw
	lbl.shaded = false
	lbl.double_sided = false
	return lbl
