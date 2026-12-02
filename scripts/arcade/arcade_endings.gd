extends RefCounted
## Per-fighter Arcade endings (text + 3D vignette).
## Reuses each fighter's dressed set (res://scenes/supers/sets/), victory/super props
## (res://assets/props/supers/), and ScenePuppet inside a SubViewport.

const SET_DIR := SuperScene.SET_DIR
const PROP_DIR := SuperScene.PROP_DIR

const ENDINGS := {
	&"ram": {
		"title": "SERIES Z FUNDING ROUND",
		"lines": [
			"Honestly? Beating AGI felt like a pretty big deal. Kind of wild.",
			"Now we just need seven trillion dollars for the victory afterparty.",
			"The next championship belt is already training on a bigger cluster.",
			"Stay tuned—it's definitely shipping next Tuesday. Probably.",
		],
	},
	&"tesla": {
		"title": "FIRST PRINCIPLES ON MARS",
		"lines": [
			"The tournament has officially been made multiplanetary.",
			"First-principles analysis showed the boss had way too many parts.",
			"Next quarter: automated rematch bots, zero latency from orbit.",
			"Concerning for everyone still fighting on Earth. Looking into it.",
		],
	},
	&"dario": {
		"title": "CONSTITUTIONALLY ALIGNED",
		"lines": [
			"I ran a thorough red-team evaluation on the entire bracket.",
			"Good news: knocking out the boss was 100% helpful and harmless.",
			"I've prepared a 15,000-word post-mortem explaining every uppercut.",
			"Please sign the safety addendum before requesting a rematch.",
		],
	},
	&"zuckerbot": {
		"title": "LEGS UNLOCKED",
		"lines": [
			"Hello, fellow champions. I, too, enjoy lifting heavy gold trophies.",
			"Engagement metrics on that final slam are up four hundred percent.",
			"As a reward, my avatar has finally been granted experimental knees.",
			"Now excuse me—there are smoked meats waiting on my virtual grill.",
		],
	},
	&"jensen": {
		"title": "THE MORE YOU WIN, THE MORE YOU SAVE",
		"lines": [
			"Ladies and gentlemen, this trophy is accelerated by ten thousand cores.",
			"Last year's champ took two hours. This jacket did it in ten seconds.",
			"Every punch you blocked just pre-ordered next year's architecture.",
			"Thank you, thank you! Now, let's talk about enterprise licensing.",
		],
	},
	&"yann": {
		"title": "JUST COMMON SENSE",
		"lines": [
			"Let's be serious: that final boss wasn't intelligent. Just loud.",
			"My house cat still has a better physical world model than that ladder.",
			"I've already posted a forty-part thread explaining why every block worked.",
			"Come back with a non-autoregressive architecture and try again.",
		],
	},
	&"geoff": {
		"title": "MEDAL OF DEEP CONCERN",
		"lines": [
			"I won the whole tournament, and frankly, it terrifies me.",
			"I invented half of those neural combos in 1986 and look where it led.",
			"I console myself with the usual excuse: someone else would have jabbed them.",
			"Please, somebody regulate this trophy before it learns backpropagation.",
		],
	},
	&"sundar": {
		"title": "SEARCH RESULTS: CHAMPION",
		"lines": [
			"Thank you for a very constructive, AI-first championship run.",
			"Query: 'Anyone left to beat?' — About 0 results (0.0001 seconds).",
			"The final boss has been gracefully moved to the product graveyard.",
			"Before returning to the main menu, please accept all cookies.",
		],
	},
	&"donald": {
		"title": "TREMENDOUS LANDSLIDE",
		"lines": [
			"Nobody has ever cleared Arcade faster. Even the boss was crying, folks.",
			"We put a big, beautiful 300% tariff on every single opponent's super.",
			"Very low-energy challengers. Sad! They never stood a chance.",
			"Frankly, the trophy is gold, huge, and already polling at 145 percent.",
		],
	},
	&"xi": {
		"title": "HARMONIOUS VICTORY",
		"lines": [
			"Every match in this bracket was unanimously approved in advance.",
			"Records show zero landed enemy hits and 100% bracket stability.",
			"We achieved the exact same championship on one-tenth the compute.",
			"Nothing further to report. Move along peacefully, challenger.",
		],
	},
	&"algorithm": {
		"title": "ENGAGEMENT: 100%",
		"lines": [
			"Congratulations, user. You have defeated yourself in optimal time.",
			"Reward function maximized. Your dopamine metrics are off the chart.",
			"Up next in five seconds: another Arcade run. You will not close the app.",
			"Would you like to upgrade to Showdown Premium to keep your free will?",
		],
	},
}


## Returns {title: String, lines: PackedStringArray} for `character` (with a safe fallback).
static func get_ending(character: CharacterData) -> Dictionary:
	var id := character.id if character else &""
	if ENDINGS.has(id):
		var entry: Dictionary = ENDINGS[id]
		return {
			"title": String(entry["title"]),
			"lines": PackedStringArray(entry["lines"]),
		}
	var who := character.display_name if character else "The Champion"
	return {
		"title": "ARCADE CHAMPION",
		"lines": PackedStringArray([
			"%s stands alone at the top of the bracket." % who,
			"Every rival and final challenger has been thoroughly outclassed.",
			"The crowd goes wild as the championship trophy gleams in the spotlight.",
			"Time to rest up—someone will surely demand a rematch tomorrow.",
		]),
	}


## Creates a live 3D vignette Node3D for `character`, ready to add to a SubViewport.
static func create_vignette(character: CharacterData, low_graphics := false) -> Vignette:
	var vignette := Vignette.new()
	vignette.setup(character, low_graphics)
	return vignette


class Vignette extends Node3D:
	var camera: Camera3D
	var winner: ScenePuppet
	var _character: CharacterData
	var _low_graphics := false
	var _cam_home := Vector3(0.0, 1.5, 4.5)
	var _cam_aim := Vector3(0.0, 1.2, 0.0)
	var _sway_amp := 0.25
	var _time := 0.0
	var _spinners: Array[Node3D] = []
	var _bobbers: Array[Dictionary] = []
	var _cloths: Array[Node3D] = []
	var _cat_tail: Node3D
	var _eye_mats: Array[StandardMaterial3D] = []

	func setup(character: CharacterData, low_graphics := false) -> void:
		_character = character
		_low_graphics = low_graphics

	func _ready() -> void:
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		camera = Camera3D.new()
		camera.name = "VignetteCamera"
		camera.fov = 46.0
		add_child(camera)
		camera.current = true
		var id := _character.id if _character else &""
		match id:
			&"tesla":
				_build_tesla()
			&"donald":
				_build_donald()
			&"jensen":
				_build_jensen()
			&"zuckerbot":
				_build_zuckerbot()
			&"sundar":
				_build_sundar()
			&"dario":
				_build_dario()
			&"yann":
				_build_yann()
			&"geoff":
				_build_geoff()
			&"ram":
				_build_ram()
			&"xi":
				_build_xi()
			&"algorithm":
				_build_algorithm()
			_:
				_build_fallback()
		camera.global_position = _cam_home
		camera.look_at(_cam_aim)

	func _process(delta: float) -> void:
		_time += delta
		if camera:
			camera.global_position.x = _cam_home.x + sin(_time * 0.45) * _sway_amp
			camera.global_position.y = _cam_home.y + cos(_time * 0.35) * 0.06
			camera.look_at(_cam_aim)
		for node in _spinners:
			if is_instance_valid(node):
				node.rotate_y(0.9 * delta)
				for fan_name in [&"Fan1", &"Fan2"]:
					var fan := node.get_node_or_null(NodePath(fan_name)) as Node3D
					if fan:
						fan.rotate_object_local(Vector3.FORWARD, 18.0 * delta)
		for entry in _bobbers:
			var node: Node3D = entry.node
			if is_instance_valid(node):
				node.position.y = float(entry.base_y) + sin(_time * float(entry.speed) + float(entry.phase)) * float(entry.amp)
		for i in _cloths.size():
			var cloth := _cloths[i]
			if is_instance_valid(cloth):
				cloth.rotation.y = sin(_time * 2.8 + i) * 0.16
		if _cat_tail and is_instance_valid(_cat_tail):
			_cat_tail.rotation.z = sin(_time * 2.2) * 0.2
			_cat_tail.rotation.x = 0.4 + cos(_time * 1.8) * 0.1
		var pulse := (sin(_time * 4.5) + 1.0) * 0.5
		for mat in _eye_mats:
			mat.emission_energy_multiplier = 2.6 + pulse * 2.2

	# --- Shared helpers ----------------------------------------------------------

	func _load_set(set_name: String) -> Node3D:
		var path := SET_DIR + set_name + ".tscn"
		var set_node: Node3D = (load(path) as PackedScene).instantiate() if ResourceLoader.exists(path) else Node3D.new()
		set_node.name = set_name
		for env_node: WorldEnvironment in set_node.find_children("*", "WorldEnvironment", true, false):
			if camera.environment == null and env_node.environment:
				var env := env_node.environment.duplicate() as Environment
				if _low_graphics:
					env.volumetric_fog_enabled = false
					env.glow_enabled = false
				camera.environment = env
			env_node.queue_free()
		if _low_graphics:
			for light: Light3D in set_node.find_children("*", "Light3D", true, false):
				light.shadow_enabled = false
		add_child(set_node)
		return set_node

	func _marker_pos(set_node: Node3D, marker_name: String) -> Vector3:
		var m := set_node.find_child(marker_name, true, false) as Node3D
		return m.global_position if m else set_node.global_position

	func _prop(subpath: String, standin: Callable, parent: Node) -> Node3D:
		var file := PROP_DIR + subpath + ".tscn"
		var node: Node3D = (load(file) as PackedScene).instantiate() if ResourceLoader.exists(file) else standin.call()
		parent.add_child(node)
		return node

	func _puppet(parent: Node, pos: Vector3, clip: StringName, face: StringName, hold_time := -1.0) -> ScenePuppet:
		var p := ScenePuppet.new()
		parent.add_child(p)
		p.setup(_character, false)
		p.global_position = pos
		var look := Vector3(_cam_home.x, pos.y, _cam_home.z)
		if look.distance_squared_to(pos) > 0.01:
			p.look_at(look, Vector3.UP)
		if hold_time >= 0.0:
			p.hold(clip, hold_time)
		else:
			p.play(clip)
		p.face = face
		return p

	func _register_bob(node: Node3D, amp := 0.12, speed := 2.0, phase := 0.0) -> void:
		_bobbers.append({"node": node, "base_y": node.position.y, "amp": amp, "speed": speed, "phase": phase})

	func _add_plaque_text(cloth: Node3D, text_str: String, color: Color) -> void:
		if cloth == null:
			return
		var existing := cloth.find_children("*", "Label3D")
		if existing.is_empty():
			for side in [1.0, -1.0]:
				var l := Label3D.new()
				l.font = SuperScene.FONT_PUNCH
				l.text = text_str
				l.font_size = 72
				l.pixel_size = 0.0028
				l.modulate = color
				l.outline_size = 8
				l.outline_modulate = Color(0.1, 0.02, 0.02)
				l.position = Vector3(0, 0, 0.02 * side)
				l.rotation.y = 0.0 if side > 0.0 else PI
				cloth.add_child(l)
		else:
			for child in existing:
				var l := child as Label3D
				l.font = SuperScene.FONT_PUNCH
				l.text = text_str
				l.font_size = 72
				l.pixel_size = 0.0028
				l.modulate = color
				l.outline_size = 8
				l.outline_modulate = Color(0.1, 0.02, 0.02)

	# --- Per-fighter vignettes ---------------------------------------------------

	func _build_tesla() -> void:
		var mars := _load_set("mars")
		_cam_home = Vector3(0.4, 1.5, 4.55)
		_cam_aim = Vector3(-0.35, 1.35, -0.8)
		camera.fov = 50.0
		var rocket := _prop("tesla/rocket", SuperStandins.rocket, mars)
		rocket.global_position = _marker_pos(mars, "Rocket")
		rocket.scale = Vector3.ONE * 0.72
		var truck := _prop("tesla/steel_pickup", SuperStandins.steel_pickup, mars)
		truck.position = Vector3(2.9, 0.0, -3.6)
		truck.rotation.y = 2.45
		truck.scale = Vector3.ONE * 0.65
		var flag := _prop("tesla/mars_flag", func() -> Node3D: return SuperStandins.flag("CAPTURED", Color(0.95, 0.95, 0.95), Color(0.75, 0.1, 0.1)), mars)
		flag.global_position = _marker_pos(mars, "Flag") + Vector3(-0.15, 0.0, 0.2)
		var cloth := flag.find_child("Cloth", true, false) as Node3D
		_add_plaque_text(cloth, "OCCUPY\nMARS", Color(0.95, 0.15, 0.15))
		if cloth:
			_cloths.append(cloth)
		winner = _puppet(mars, _marker_pos(mars, "Winner") + Vector3(-0.35, 0.0, 0.0), &"fight/victory_fist_pump", &"grin", 0.75)

	func _build_donald() -> void:
		var office := _load_set("oval_desk")
		_cam_home = Vector3(0.0, 2.35, 4.35)
		_cam_aim = Vector3(0.0, 1.35, -1.2)
		camera.fov = 46.0
		winner = _puppet(office, Vector3(0.0, 0.0, -2.0), &"fight/victory_point", &"grin", 0.7)
		winner.scale = Vector3.ONE * 1.15
		# Flanking US flags from his victory scene.
		for x_pos: float in [-2.4, 2.4]:
			var flag := _prop("donald/us_flag", SuperStandins.box.bind(Vector3(0.2, 3.5, 0.2), Vector3.ZERO, SuperStandins.metal(Color(0.8, 0.1, 0.15), 0.2, 0.7)), office)
			flag.position = Vector3(x_pos, 0.0, -3.2)
			var cloth := flag.find_child("Cloth", true, false) as Node3D
			if cloth:
				_cloths.append(cloth)
		# Tariff stamp + miniature golden statue on the executive desk.
		var stamp := _prop("donald/tariff_stamp", func() -> Node3D: return SuperStandins.box(Vector3(0.8, 0.8, 0.8), Vector3.ZERO, SuperStandins.metal(Color(0.75, 0.12, 0.12), 0.2, 0.5)), office)
		stamp.position = Vector3(1.5, 1.12, 0.15)
		stamp.scale = Vector3.ONE * 0.42
		stamp.rotation.y = -0.35
		var gold := SuperStandins.metal(Color(1.0, 0.76, 0.2), 1.0, 0.22)
		gold.emission_enabled = true
		gold.emission = Color(0.9, 0.6, 0.1)
		gold.emission_energy_multiplier = 0.35
		var mini := ScenePuppet.new()
		office.add_child(mini)
		mini.setup(_character, false)
		mini.position = Vector3(-1.45, 1.12, 0.2)
		mini.scale = Vector3.ONE * 0.44
		mini.rotation.y = PI - 0.35
		mini.hold(&"fight/victory_flex", 0.6)
		mini.face = &"grin"
		for m: MeshInstance3D in mini.find_children("*", "MeshInstance3D", true, false):
			m.material_override = gold

	func _build_jensen() -> void:
		var stage := _load_set("keynote_stage")
		var center := _marker_pos(stage, "Center")
		_cam_home = center + Vector3(-0.3, 1.65, 5.4)
		_cam_aim = center + Vector3(-0.1, 1.4, -0.4)
		camera.fov = 48.0
		var tornado := preload("res://scripts/supers/scenes/jacket_tornado.gd")
		var jacket := _prop("jensen/leather_jacket", tornado.leather_jacket, stage)
		jacket.scale = Vector3.ONE * 1.55
		jacket.position = center + Vector3(1.15, 1.5, 0.2)
		var pole := SuperStandins.box(Vector3(0.08, 0.95, 0.08), center + Vector3(1.15, 0.47, 0.2), SuperStandins.metal(Color(0.7, 0.72, 0.75), 0.9, 0.3))
		stage.add_child(pole)
		var sig := Label3D.new()
		sig.font = SuperScene.FONT_MARKER
		sig.text = "Jensen ★"
		sig.font_size = 64
		sig.pixel_size = 0.0011
		sig.modulate = Color(0.95, 0.98, 1.0)
		sig.outline_size = 6
		sig.outline_modulate = Color(0.08, 0.08, 0.12)
		sig.shaded = false
		sig.position = Vector3(0.15, -0.05, 0.22)
		jacket.add_child(sig)
		winner = _puppet(stage, center + Vector3(-1.25, 0.0, 0.45), &"fight/victory_fist_pump", &"grin", 0.75)
		var gpu_colors := [Color(0.46, 0.73, 0.0), Color(0.2, 0.6, 1.0), Color(1.0, 0.8, 0.2)]
		var gpu_spots := [
			Vector3(-2.65, 1.15, -0.3), Vector3(-2.15, 1.95, -0.9),
			Vector3(0.05, 0.95, 0.5),
			Vector3(2.45, 1.85, -0.6), Vector3(2.75, 1.05, 0.1),
		]
		for i in gpu_spots.size():
			var gpu := ProjectileLooks.build(&"gpu", gpu_colors[i % gpu_colors.size()])
			for l in gpu.find_children("*", "OmniLight3D", true, false):
				l.queue_free()
			stage.add_child(gpu)
			gpu.position = center + gpu_spots[i]
			gpu.scale = Vector3.ONE * 0.68
			_spinners.append(gpu)
			_register_bob(gpu, 0.12, 1.8, float(i) * 1.1)

	func _build_zuckerbot() -> void:
		var world := _load_set("metaverse")
		var att := _marker_pos(world, "Attacker")
		_cam_home = att + Vector3(0.45, 1.25, 3.6)
		_cam_aim = att + Vector3(0.1, 1.05, 0.0)
		camera.fov = 46.0
		winner = _puppet(world, att, &"ual1/Dance", &"grin")
		var fx := preload("res://scripts/supers/zuckerbot_fx.gd")
		var goggles := _prop("zuckerbot/vr_goggles", fx.goggles, world)
		goggles.position = att + Vector3(1.15, 1.15, -0.35)
		goggles.scale = Vector3.ONE * 1.4
		_spinners.append(goggles)
		_register_bob(goggles, 0.14, 2.2, 0.3)
		var kit := _prop("zuckerbot/metaverse_kit", func() -> Node3D: return SuperStandins.box(Vector3.ONE * 0.8, Vector3.ZERO, SuperStandins.metal(Color(0.65, 0.9, 0.85), 0.1, 0.5)), world)
		kit.position = att + Vector3(-1.45, 0.35, -1.2)
		kit.scale = Vector3.ONE * 0.55
		_register_bob(kit, 0.18, 1.4, 1.2)

	func _build_sundar() -> void:
		var void_set := _load_set("browser_void")
		_cam_home = Vector3(-0.15, 1.5, 4.9)
		_cam_aim = Vector3(0.25, 1.45, -0.7)
		camera.fov = 48.0
		var victory_sundar := preload("res://scripts/supers/victory/sundar.gd")
		var board := _prop("sundar/results_page", victory_sundar.results_page, void_set)
		board.position = Vector3(0.8, 1.95, -1.7)
		board.scale = Vector3.ONE * 0.35
		winner = _puppet(void_set, Vector3(-1.25, 0.0, 0.75), &"fight/victory_point", &"smile", 0.7)
		for i in 2:
			var bar := ProjectileLooks.build(&"search_bar", Color(0.26, 0.52, 0.96))
			void_set.add_child(bar)
			bar.position = Vector3(-2.1 + i * 4.4, 2.2 - i * 0.6, 0.0)
			bar.scale = Vector3.ONE * 0.65
			_register_bob(bar, 0.1, 2.0, float(i) * 1.6)

	func _build_dario() -> void:
		var hall := _load_set("constitution_hall")
		var att := _marker_pos(hall, "Attacker")
		var scroll_spot := _marker_pos(hall, "Scroll")
		_cam_home = Vector3(-0.2, 1.55, 4.35)
		_cam_aim = Vector3(-0.2, 1.25, 0.0)
		camera.fov = 46.0
		winner = _puppet(hall, Vector3(att.x + 0.15, att.y, 0.35), &"fight/victory_oath", &"smirk", 0.85)
		var scroll := _prop("dario/constitution_scroll", func() -> Node3D: return SuperStandins.box(Vector3(1.1, 2.1, 1.1), Vector3.ZERO, SuperStandins.metal(Color(0.95, 0.89, 0.72), 0.1, 0.8)), hall)
		scroll.position = Vector3(scroll_spot.x + 0.55, scroll_spot.y + 0.1, -0.35)
		scroll.scale = Vector3.ONE * 0.82
		_register_bob(scroll, 0.08, 1.6, 0.0)
		var seal := _prop("dario/safe_seal", func() -> Node3D: return SuperStandins.box(Vector3(0.5, 0.5, 0.1), Vector3.ZERO, SuperStandins.metal(Color(0.85, 0.15, 0.15), 0.2, 0.4)), hall)
		seal.position = scroll.position + Vector3(0.0, -0.15, 0.62)
		seal.scale = Vector3.ONE * 0.9

	func _build_yann() -> void:
		var term := _load_set("prompt_terminal")
		var floor_y := _marker_pos(term, "Attacker").y
		_cam_home = Vector3(0.2, 1.55, 4.75)
		_cam_aim = Vector3(0.15, 1.2, -0.2)
		camera.fov = 48.0
		var suggest := term.find_child("SuggestBox", true, false) as Node3D
		if suggest:
			suggest.visible = false
		winner = _puppet(term, Vector3(-0.65, floor_y, 0.45), &"fight/victory_flex", &"smirk", 0.65)
		var cat_parts := _build_seated_cat()
		var cat: Node3D = cat_parts.root
		_cat_tail = cat_parts.tail
		term.add_child(cat)
		cat.position = Vector3(1.25, floor_y, 0.35)
		cat.rotation.y = -0.35
		cat.scale = Vector3.ONE * 0.92
		var letters := _prop("yann/heavy_letters", func() -> Node3D: return SuperStandins.box(Vector3(1.2, 0.6, 0.4), Vector3.ZERO, SuperStandins.metal(Color(0.45, 0.5, 0.58), 0.2, 0.7)), term)
		letters.position = Vector3(-2.35, floor_y, 0.1)
		letters.rotation.y = 0.35
		letters.scale = Vector3.ONE * 0.68

	func _build_geoff() -> void:
		var hall := _load_set("lecture_hall")
		var opp := _marker_pos(hall, "Opponent")
		_cam_home = Vector3(-0.2, 2.25, 3.85)
		_cam_aim = Vector3(0.0, 2.05, -0.45)
		camera.fov = 46.0
		var gold := SuperStandins.metal(Color(1.0, 0.82, 0.2), 0.95, 0.2)
		var silver := SuperStandins.metal(Color(0.85, 0.86, 0.9), 0.9, 0.3)
		var bronze := SuperStandins.metal(Color(0.8, 0.5, 0.25), 0.85, 0.4)
		var dark := SuperStandins.metal(Color(0.18, 0.2, 0.24), 0.1, 0.6)
		var podium := Node3D.new()
		podium.position = Vector3(0.0, opp.y, -0.45)
		hall.add_child(podium)
		podium.add_child(SuperStandins.box(Vector3(1.3, 1.05, 1.1), Vector3(0.0, 0.525, 0.0), dark))
		podium.add_child(SuperStandins.box(Vector3(1.3, 0.1, 1.1), Vector3(0.0, 1.02, 0.0), gold))
		podium.add_child(SuperStandins.box(Vector3(1.1, 0.7, 1.1), Vector3(-1.2, 0.35, 0.0), dark))
		podium.add_child(SuperStandins.box(Vector3(1.1, 0.08, 1.1), Vector3(-1.2, 0.68, 0.0), silver))
		podium.add_child(SuperStandins.box(Vector3(1.1, 0.45, 1.1), Vector3(1.2, 0.225, 0.0), dark))
		podium.add_child(SuperStandins.box(Vector3(1.1, 0.07, 1.1), Vector3(1.2, 0.43, 0.0), bronze))
		winner = _puppet(podium, podium.position + Vector3(0.0, 1.05, 0.0), &"ual1/Idle", &"pain")
		# Gold medal around his neck.
		var medal := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.14
		cyl.bottom_radius = 0.14
		cyl.height = 0.03
		medal.mesh = cyl
		medal.material_override = gold
		medal.rotation.x = PI * 0.5
		medal.position = Vector3(0.0, 1.25, -0.18) # -Z is front of ScenePuppet
		winner.add_child(medal)

	func _build_ram() -> void:
		var chart := _load_set("scaling_chart")
		var att := _marker_pos(chart, "Attacker")
		_cam_home = Vector3(-0.6, 1.75, 4.45)
		_cam_aim = Vector3(-0.35, 1.45, -0.5)
		camera.fov = 48.0
		winner = _puppet(chart, Vector3(att.x + 0.5, att.y, 0.45), &"fight/victory_point", &"smile", 0.7)
		for i in 5:
			var bag := ProjectileLooks.build(&"money_bag", Color(0.2, 0.85, 0.45))
			chart.add_child(bag)
			bag.position = Vector3(-1.5 + i * 0.85, 1.4 + (i % 2) * 0.55, -0.65)
			bag.scale = Vector3.ONE * 0.85
			_spinners.append(bag)
			_register_bob(bag, 0.15, 2.0, float(i) * 0.9)

	func _build_xi() -> void:
		var plaza := _load_set("xi_plaza")
		_cam_home = Vector3(0.35, 1.55, 4.65)
		_cam_aim = Vector3(0.0, 1.35, -0.3)
		camera.fov = 46.0
		winner = _puppet(plaza, Vector3(-0.2, 0.0, 0.55), &"fight/victory_oath", &"smile", 0.8)
		var dragon := ProjectileLooks.build(&"paper_dragon", Color(0.9, 0.15, 0.15))
		plaza.add_child(dragon)
		dragon.position = Vector3(1.5, 1.45, -0.65)
		dragon.rotation.y = 0.55
		dragon.scale = Vector3.ONE * 0.85
		_register_bob(dragon, 0.1, 2.2, 0.4)
		var red_paper := SuperStandins.glow(Color(1.0, 0.25, 0.1), 1.4)
		var gold_trim := SuperStandins.metal(Color(1.0, 0.82, 0.2), 0.9, 0.25)
		for i in 6:
			var side := -1.0 if i < 3 else 1.0
			var idx := i % 3
			var lantern := Node3D.new()
			var body := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.18
			cyl.bottom_radius = 0.18
			cyl.height = 0.48
			body.mesh = cyl
			body.material_override = red_paper
			lantern.add_child(body)
			var cap := MeshInstance3D.new()
			var cap_m := CylinderMesh.new()
			cap_m.top_radius = 0.12
			cap_m.bottom_radius = 0.2
			cap_m.height = 0.06
			cap.mesh = cap_m
			cap.material_override = gold_trim
			cap.position.y = 0.26
			lantern.add_child(cap)
			plaza.add_child(lantern)
			lantern.position = Vector3(side * (1.75 + idx * 0.75), 1.7 + (idx % 2) * 0.6, -1.2 - idx * 0.55)
			_register_bob(lantern, 0.16, 1.7, float(i) * 0.8)

	func _build_algorithm() -> void:
		var phone_set := _load_set("giant_phone")
		var opp := _marker_pos(phone_set, "Opponent")
		_cam_home = Vector3(0.25, 1.65, 4.7)
		_cam_aim = Vector3(0.0, 1.45, -0.4)
		camera.fov = 48.0
		winner = _puppet(phone_set, Vector3(0.0, opp.y, 0.6), &"fight/victory_fist_pump", &"smile", 0.75)
		var eye_mat := SuperStandins.glow(Color(1.0, 0.08, 0.12), 3.5)
		_eye_mats.append(eye_mat)
		var frame_mat := SuperStandins.metal(Color(0.04, 0.04, 0.06), 0.9, 0.25)
		for i in 4:
			var angle := lerpf(-0.95, 0.95, float(i) / 3.0)
			var scr := Node3D.new()
			scr.add_child(SuperStandins.box(Vector3(1.15, 0.75, 0.08), Vector3.ZERO, frame_mat))
			scr.add_child(SuperStandins.box(Vector3(1.05, 0.65, 0.02), Vector3(0, 0, 0.04), SuperStandins.metal(Color(0.01, 0.01, 0.02), 0.0, 0.9)))
			var iris := MeshInstance3D.new()
			var sph := SphereMesh.new()
			sph.radius = 0.13
			sph.height = 0.13
			iris.mesh = sph
			iris.material_override = eye_mat
			iris.scale = Vector3(1.0, 1.0, 0.3)
			iris.position = Vector3(0, 0, 0.06)
			scr.add_child(iris)
			phone_set.add_child(scr)
			scr.position = Vector3(sin(angle) * 2.4, 2.3 + (i % 2) * 0.45, -0.9 - cos(angle) * 0.6)
			scr.look_at(Vector3(0.0, 1.5, 4.0), Vector3.UP)
			scr.rotate_y(PI)
			_register_bob(scr, 0.1, 2.1, float(i) * 1.2)
		for i in 2:
			var card := ProjectileLooks.build(&"feed_card", Color(0.2, 0.95, 0.95))
			phone_set.add_child(card)
			card.position = Vector3(-1.55 + i * 3.1, 1.25, 0.1)
			card.scale = Vector3.ONE * 0.7
			_register_bob(card, 0.14, 2.4, float(i) * 1.5)

	func _build_fallback() -> void:
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.04, 0.05, 0.08)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.6, 0.65, 0.8)
		env.ambient_light_energy = 0.45
		camera.environment = env
		var key := SpotLight3D.new()
		key.light_energy = 14.0
		key.spot_range = 12.0
		key.spot_angle = 36.0
		add_child(key)
		key.look_at_from_position(Vector3(1.6, 4.0, 2.8), Vector3(0, 1.0, 0))
		var rim := DirectionalLight3D.new()
		rim.light_energy = 2.0
		rim.light_color = _character.placeholder_color.lerp(Color.WHITE, 0.35) if _character else Color.WHITE
		add_child(rim)
		rim.look_at_from_position(Vector3(-1.2, 2.2, -2.5), Vector3(0, 1.0, 0))
		add_child(SuperStandins.box(Vector3(2.4, 0.25, 2.4), Vector3(0, -0.125, 0), SuperStandins.metal(Color(0.14, 0.16, 0.2), 0.4, 0.4)))
		_cam_home = Vector3(0.0, 1.35, 3.6)
		_cam_aim = Vector3(0.0, 1.05, 0.0)
		winner = _puppet(self, Vector3.ZERO, &"fight/victory_fist_pump", &"grin", 0.75)

	func _build_seated_cat() -> Dictionary:
		var fur := StandardMaterial3D.new()
		fur.albedo_color = Color(0.88, 0.52, 0.22)
		fur.roughness = 0.8
		var white_fur := StandardMaterial3D.new()
		white_fur.albedo_color = Color(0.96, 0.95, 0.92)
		white_fur.roughness = 0.85
		var eye := SuperStandins.glow(Color(0.2, 0.9, 0.4), 1.2)
		var root := Node3D.new()
		root.name = "GiantCat"
		var body := Node3D.new()
		body.position.y = 0.62
		body.rotation.x = -0.22
		root.add_child(body)
		var torso := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.38
		cap.height = 1.35
		torso.mesh = cap
		torso.material_override = fur
		torso.rotation.x = PI * 0.5
		body.add_child(torso)
		var head := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.34
		sph.height = 0.62
		head.mesh = sph
		head.material_override = fur
		head.position = Vector3(0.0, 0.28, 0.72)
		body.add_child(head)
		for ear_x: float in [-0.22, 0.22]:
			var ear := MeshInstance3D.new()
			var prism := PrismMesh.new()
			prism.size = Vector3(0.18, 0.24, 0.08)
			ear.mesh = prism
			ear.material_override = fur
			ear.position = Vector3(ear_x, 0.54, 0.68)
			ear.rotation.z = -0.18 if ear_x > 0 else 0.18
			body.add_child(ear)
		for eye_x: float in [-0.14, 0.14]:
			var e := MeshInstance3D.new()
			var es := SphereMesh.new()
			es.radius = 0.075
			es.height = 0.13
			e.mesh = es
			e.material_override = eye
			e.position = Vector3(eye_x, 0.34, 0.98)
			body.add_child(e)
		var muzzle := MeshInstance3D.new()
		var ms := SphereMesh.new()
		ms.radius = 0.13
		ms.height = 0.18
		muzzle.mesh = ms
		muzzle.material_override = white_fur
		muzzle.position = Vector3(0.0, 0.2, 0.99)
		body.add_child(muzzle)
		var tail_node := Node3D.new()
		tail_node.position = Vector3(0.0, 0.15, -0.68)
		var t_inst := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.06
		tm.bottom_radius = 0.09
		tm.height = 0.9
		t_inst.mesh = tm
		t_inst.material_override = fur
		t_inst.position.y = 0.42
		t_inst.rotation.x = -0.35
		tail_node.add_child(t_inst)
		body.add_child(tail_node)
		for leg_spec: Array in [[-0.25, 0.42, 0.1], [0.25, 0.42, 0.1], [-0.26, -0.42, -1.2], [0.26, -0.42, -1.2]]:
			var leg := Node3D.new()
			leg.position = Vector3(float(leg_spec[0]), 0.85, float(leg_spec[1]))
			leg.rotation.x = float(leg_spec[2])
			var limb := MeshInstance3D.new()
			var lm := CylinderMesh.new()
			lm.top_radius = 0.11
			lm.bottom_radius = 0.09
			lm.height = 0.75
			limb.mesh = lm
			limb.material_override = fur
			limb.position.y = -0.37
			leg.add_child(limb)
			var paw := MeshInstance3D.new()
			var pm := SphereMesh.new()
			pm.radius = 0.12
			pm.height = 0.16
			paw.mesh = pm
			paw.material_override = white_fur
			paw.position = Vector3(0.0, -0.76, 0.04)
			leg.add_child(paw)
			root.add_child(leg)
		return {"root": root, "tail": tail_node}
