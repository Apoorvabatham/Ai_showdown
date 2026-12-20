class_name WebLook
extends Node
## Keeps the browser build free of mid-fight freezes (docs/WEB.md). A browser compiles a
## shader the first time something is drawn with it, up to seconds each, and Godot makes one
## shader per combination of material options. So every material is reduced to one of a few
## combinations as it enters the game, GPU particles become CPU particles, lights lose their
## shadows, and warm_up() draws each combination once behind the title screen. Cosmetic only.

## Every kind of material the browser build draws (written by tools/list_web_materials.gd).
const LIST := "res://data/web_materials.json"

static var instance: WebLook
static var _held: Array = [] # one material per combination, so no shader is ever freed
## With "-- --web-skin --list-materials": the kinds of material seen, for tools/list_web_materials.gd.
static var seen := {}
var _fresh: Array[Node] = []
var _mirrors: Array[Array] = [] # [CPUParticles3D, was emitting, the GPUParticles3D it stands in for]


## Starts it (GameState, in the web build or with "-- --web-skin").
static func start(tree: SceneTree) -> void:
	if instance:
		return
	instance = WebLook.new()
	instance.name = "WebLook"
	instance.process_mode = Node.PROCESS_MODE_ALWAYS
	instance.process_priority = 100000 # after everything that creates nodes this frame
	instance.process_physics_priority = 100000
	tree.node_added.connect(instance._on_node_added)
	tree.root.add_child.call_deferred(instance)


func _on_node_added(node: Node) -> void:
	if node is VisualInstance3D or node is WorldEnvironment or node is Camera3D:
		if not node is GPUParticles3D: # their script is still setting them up
			adopt_node(node)
		_fresh.append(node) # again at the end of the frame: materials are often set after add_child


func _process(_delta: float) -> void:
	_settle()
	for i in range(_mirrors.size() - 1, -1, -1):
		var mirror: Array = _mirrors[i]
		if not is_instance_valid(mirror[2]) or not is_instance_valid(mirror[0]):
			_mirrors.remove_at(i)
			continue
		var particles: GPUParticles3D = mirror[2]
		var cpu: CPUParticles3D = mirror[0]
		if particles.emitting != mirror[1]:
			mirror[1] = particles.emitting
			if particles.emitting:
				cpu.visible = true
				cpu.restart()
			elif not cpu.one_shot:
				cpu.emitting = false


func _physics_process(_delta: float) -> void:
	_settle()


func _settle() -> void:
	if _fresh.is_empty():
		return
	var nodes := _fresh
	_fresh = []
	for node in nodes:
		if is_instance_valid(node):
			adopt_node(node)


## What holds the colour and speed of `particles`: their process material or the stand-in
## (CPUParticles3D names these properties the same).
static func process_of(particles: GPUParticles3D) -> Object:
	return particles.get_meta(&"web_particles") if particles.has_meta(&"web_particles") else particles.process_material


## Restarts `particles`, or the CPU particles standing in for them.
static func restart(particles: GPUParticles3D) -> void:
	if particles.has_meta(&"web_particles"):
		var cpu := particles.get_meta(&"web_particles") as CPUParticles3D
		cpu.visible = true
		cpu.restart()
	else:
		particles.restart()


## Reduces a whole branch that is not in the tree yet (a stage made by the loading screen).
static func adopt_branch(root: Node) -> void:
	for node in root.find_children("*", "", true, false):
		adopt_node(node)


static func adopt_node(node: Node) -> void:
	if node is GPUParticles3D:
		_replace_particles(node)
	elif node is GeometryInstance3D:
		WebReduce.geometry(node)
		if node is Label3D:
			(node as Label3D).shaded = false
		if OS.has_feature("editor"):
			_note(node)
	elif node is SpotLight3D:
		_replace_spot(node)
	elif node is Light3D:
		(node as Light3D).shadow_enabled = false
	elif node is ReflectionProbe:
		(node as ReflectionProbe).visible = false
	elif node is WorldEnvironment:
		WebReduce.environment((node as WorldEnvironment).environment)
	elif node is Camera3D:
		WebReduce.environment((node as Camera3D).environment)


static func _note(node: GeometryInstance3D) -> void:
	var materials: Array[Material] = [node.material_override]
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		for surface in (node as MeshInstance3D).mesh.get_surface_count():
			materials.append((node as MeshInstance3D).get_active_material(surface))
			materials.append((node as MeshInstance3D).mesh.surface_get_material(surface))
	elif node is CPUParticles3D and (node as CPUParticles3D).mesh:
		materials.append((node as CPUParticles3D).mesh.surface_get_material(0))
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh and (node as MultiMeshInstance3D).multimesh.mesh:
		materials.append((node as MultiMeshInstance3D).multimesh.mesh.surface_get_material(0))
	for material in materials:
		if material is BaseMaterial3D:
			seen[WebReduce.signature(material)] = true


## A lamp without a cone: spot lights double the number of shaders.
static func _replace_spot(spot: SpotLight3D) -> void:
	spot.shadow_enabled = false
	if spot.has_meta(&"web_lamp"):
		return
	spot.light_cull_mask = 0
	var lamp := OmniLight3D.new()
	lamp.light_color = spot.light_color
	lamp.light_energy = spot.light_energy * 0.6
	lamp.omni_range = spot.spot_range
	spot.set_meta(&"web_lamp", lamp)
	spot.add_child.call_deferred(lamp)


## GPU particles need a shader each (about 5 s) and stall the browser while they run.
static func _replace_particles(particles: GPUParticles3D) -> void:
	if particles.process_material == null or instance == null:
		return
	var cpu := CPUParticles3D.new()
	cpu.convert_from_particles(particles)
	cpu.material_override = particles.material_override
	cpu.mesh = particles.draw_pass_1
	cpu.preprocess = 0.0
	particles.process_material = null
	particles.draw_pass_1 = null
	particles.set_meta(&"web_particles", cpu)
	cpu.one_shot = particles.one_shot
	cpu.emitting = particles.emitting
	cpu.visible = particles.emitting # before its first burst it would draw garbage
	particles.add_child.call_deferred(cpu)
	WebReduce.mesh(cpu.mesh)
	WebReduce.material(cpu.material_override)
	RenderingServer.instance_set_base(particles.get_instance(), RID()) # nothing left to draw or run
	instance._mirrors.append([cpu, particles.emitting, particles])


## Draws both fighters' super and victory scenes for a moment behind a curtain, before the
## round: their sets load, their textures reach the graphics card and nothing is left to
## prepare when the super lands. `fight` is the FightManager.
static func rehearse(fight: Node) -> void:
	var tree := fight.get_tree()
	var curtain := CanvasLayer.new()
	curtain.layer = 120
	var cloth := ColorRect.new()
	cloth.color = Color(0.03, 0.03, 0.05)
	cloth.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.add_child(cloth)
	var sign_ := Label.new()
	sign_.text = "REHEARSING THE SUPERS"
	sign_.set_anchors_preset(Control.PRESET_FULL_RECT)
	sign_.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign_.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sign_.add_theme_font_size_override("font_size", 34)
	curtain.add_child(sign_)
	fight.add_child(curtain)
	await tree.process_frame
	var scenes: Array[String] = []
	for fighter: Fighter in fight.fighters:
		for move: MoveData in fighter.data.moves:
			if move.cinematic != &"":
				await _rehearse(fight, fighter, move, SuperScenePlayer.SCENE_DIR + String(move.cinematic) + ".gd")
		await _rehearse(fight, fighter, null, VictoryScenePlayer.VICTORY_DIR + String(fighter.data.id) + ".gd")
	if is_instance_valid(fight) and fight.is_inside_tree():
		fight.camera.make_current()
		await tree.process_frame
		curtain.queue_free()


static func _rehearse(fight: Node, fighter: Fighter, move: MoveData, path: String) -> void:
	if not is_instance_valid(fight) or not fight.is_inside_tree() or not ResourceLoader.exists(path):
		return
	var script := load(path) as GDScript
	_held.append(script)
	var scene: SuperScene = script.new()
	scene.silent = true
	fight.add_child(scene)
	scene.position = SuperScenePlayer.SCENE_ORIGIN
	scene.setup(fight, fighter, fighter.opponent, move)
	scene.start()
	for set_node: Node3D in scene._sets.values():
		set_node.visible = true
		if set_node.scene_file_path != "":
			_held.append(load(set_node.scene_file_path))
	# From far enough to have everything in view: what is not seen is not prepared.
	var eye := Camera3D.new()
	eye.fov = 100.0
	eye.far = 400.0
	eye.environment = scene.camera.environment
	scene.add_child(eye)
	eye.position = Vector3(0.0, 25.0, 45.0)
	eye.look_at(scene.global_position)
	for i in 3:
		eye.make_current()
		await fight.get_tree().process_frame
	if is_instance_valid(scene):
		if scene.get_parent():
			scene.get_parent().remove_child(scene)
		scene.queue_free()


## Draws every material combination with every mix of lights once, under the title screen.
## `host` gets a tiny viewport; `progress` is called with 0..1.
static func warm_up(host: Node, progress: Callable) -> void:
	var tree := host.get_tree()
	var combos: Array[Material] = []
	for text: String in JSON.parse_string(FileAccess.get_file_as_string(LIST)).materials:
		combos.append(WebReduce.from_signature(text))
	_held.append_array(combos)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(16, 16)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(viewport)
	var camera := Camera3D.new()
	camera.position.z = 3.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	WebReduce.environment(camera.environment)
	viewport.add_child(camera)
	var sun := DirectionalLight3D.new()
	viewport.add_child(sun)
	var omni := OmniLight3D.new()
	omni.position.z = 1.0
	viewport.add_child(omni)
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	camera.environment.sky = sky
	var quad := QuadMesh.new()
	var single := MeshInstance3D.new()
	single.mesh = quad
	viewport.add_child(single)
	var many := MultiMeshInstance3D.new()
	many.multimesh = MultiMesh.new()
	many.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	many.multimesh.use_colors = true
	many.multimesh.mesh = quad
	many.multimesh.instance_count = 2
	viewport.add_child(many)
	var engine_default := GPUParticles3D.new() # Godot's own particle shader, 1.5 s at the first confetti
	engine_default.amount = 1
	engine_default.draw_pass_1 = quad
	viewport.add_child(engine_default)
	for kind in 3:
		combos.append(WebSkin.sample(kind))
	for i in combos.size():
		single.material_override = combos[i]
		many.material_override = combos[i]
		for mix_ in 4:
			camera.environment.background_mode = Environment.BG_SKY if mix_ & 1 else Environment.BG_COLOR
			omni.visible = mix_ & 2 == 0 # every scene has a directional light
			await tree.process_frame
			await RenderingServer.frame_post_draw
		progress.call((i + 1.0) / combos.size())
	viewport.queue_free()
