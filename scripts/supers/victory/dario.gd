extends VictoryScene
## Dario Amodei's victory (docs/ROADMAP.md §2): on the stage itself, a golden constitutional
## scroll-plaque unrolls above the arena, stamps "RLHF SAFE", and glowing safety guardrails
## box in the defeated opponent.

var scroll_root: Node3D
var roller_left: Node3D
var roller_right: Node3D
var plaque: Node3D
var seal: Node3D
var guardrail_root: Node3D
var _centre := Vector3.ZERO
var _cam_offset_x := 0.0
var _time := 0.0
var _gold_mat: StandardMaterial3D
var _guard_mat: StandardMaterial3D
var _wax_mat: StandardMaterial3D


func _init() -> void:
	own_set = false


func build() -> void:
	_centre = (attacker.global_position + defender.global_position) * 0.5
	_centre.x = clampf(_centre.x, -2.5, 2.5)

	_gold_mat = SuperStandins.metal(Color(1.0, 0.8, 0.22), 0.95, 0.22)
	_gold_mat.emission_enabled = true
	_gold_mat.emission = Color(0.85, 0.62, 0.12)
	_gold_mat.emission_energy_multiplier = 0.28

	_guard_mat = SuperStandins.glow(Color(0.25, 0.95, 0.55), 1.35)
	_wax_mat = SuperStandins.metal(Color(0.68, 0.06, 0.08), 0.15, 0.45)

	# Warm key light so Dario's glasses and expression read clearly on dark stages.
	var key := OmniLight3D.new()
	key.light_color = Color(1.0, 0.95, 0.88)
	key.light_energy = 1.4
	key.omni_range = 5.0
	add_child(key)
	key.global_position = attacker.global_position + Vector3(0.3, 2.2, 1.8)

	# Unrolling Constitutional Scroll built around a crisp dark-navy make_plaque.
	scroll_root = Node3D.new()
	scroll_root.name = "GoldenScroll"
	add_child(scroll_root)
	scroll_root.global_position = _centre + Vector3(0.0, 2.70, -1.2)

	plaque = make_plaque(
		"CONSTITUTIONAL VICTORY!",
		"★ 100% HELPFUL, HONEST & HARMLESS ★",
		7.4,
		Color(0.05, 0.08, 0.16),
		_gold_mat,
		Color(1.0, 0.92, 0.55),
		Color(0.75, 0.96, 1.0)
	)
	plaque.name = "ConstitutionPlaque"
	scroll_root.add_child(plaque)

	roller_left = _make_roller("RollerLeft")
	roller_right = _make_roller("RollerRight")
	scroll_root.add_child(roller_left)
	scroll_root.add_child(roller_right)

	# Red wax "RLHF SAFE" seal on the bottom-right corner frame, clear of all plaque text.
	seal = _make_seal()
	seal.position = Vector3(3.42, -0.52, 0.12)
	scroll_root.add_child(seal)

	# Initial closed scroll state.
	plaque.scale = Vector3(0.001, 1.0, 1.0)
	roller_left.position = Vector3.ZERO
	roller_right.position = Vector3.ZERO
	seal.scale = Vector3.ZERO

	# Funny beat: RLHF Safety Guardrail pen pops up around the defeated opponent.
	guardrail_root = _make_guardrail_pen()
	add_child(guardrail_root)
	var pen_pos := defender.global_position
	if absf(pen_pos.x - attacker.global_position.x) < 1.1:
		var away := 1.0 if pen_pos.x >= attacker.global_position.x else -1.0
		pen_pos.x = attacker.global_position.x + away * 1.1
	guardrail_root.global_position = Vector3(pen_pos.x, _centre.y, pen_pos.z)
	guardrail_root.scale = Vector3(1.0, 0.001, 1.0)
	guardrail_root.visible = false
	# Keep the guardrail sign clear of the bottom-right result menu when defender is on the right.
	var pen_dx := guardrail_root.global_position.x - _centre.x
	_cam_offset_x = clampf(pen_dx - 0.50, 0.0, 1.6) if pen_dx > -0.2 else 0.0
	scroll_root.global_position.x = _centre.x + _cam_offset_x * 0.45


func run() -> void:
	camera.fov = 46.0
	camera.global_position = _centre + Vector3(_cam_offset_x, 1.90, 6.45)
	camera.look_at(_centre + Vector3(_cam_offset_x, 1.60, -0.8))
	sound("victory")

	# Scroll unrolls quickly so the full constitution plaque is crisp and legible.
	var unroll := create_tween().set_parallel()
	unroll.tween_property(roller_left, "position:x", -3.82, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	unroll.tween_property(roller_right, "position:x", 3.82, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	unroll.tween_property(plaque, "scale:x", 1.0, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await wait(0.55)

	# Guardrail enclosure rises around the loser for everyone's safety.
	guardrail_root.visible = true
	var cage := create_tween()
	cage.tween_property(guardrail_root, "scale:y", 1.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await wait(0.35)

	# Wax seal stamps onto the corner of the scroll with golden sparkles.
	var stamp := create_tween()
	stamp.tween_property(seal, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_gold_sparkles(scroll_root.global_position)


func _process(delta: float) -> void:
	super(delta)
	_time += delta
	if scroll_root:
		scroll_root.position.y = 2.70 + sin(_time * 1.6) * 0.04
	if camera and _time > 0.1 and attacker:
		camera.global_position.x = _centre.x + _cam_offset_x + sin(_time * 0.22) * 0.30
		camera.look_at(_centre + Vector3(_cam_offset_x, 1.60, -0.8))


func _make_roller(node_name: String) -> Node3D:
	var r := Node3D.new()
	r.name = node_name

	var rod := MeshInstance3D.new()
	var rod_mesh := CylinderMesh.new()
	rod_mesh.top_radius = 0.10
	rod_mesh.bottom_radius = 0.10
	rod_mesh.height = 1.45
	rod.mesh = rod_mesh
	rod.material_override = _gold_mat
	r.add_child(rod)

	for y_off in [0.80, -0.80]:
		var knob := MeshInstance3D.new()
		var knob_sphere := SphereMesh.new()
		knob_sphere.radius = 0.15
		knob_sphere.height = 0.30
		knob.mesh = knob_sphere
		knob.material_override = _gold_mat
		knob.position.y = y_off
		r.add_child(knob)

	return r


func _make_seal() -> Node3D:
	var s := Node3D.new()
	s.name = "SafetySeal"

	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.32
	cyl.bottom_radius = 0.32
	cyl.height = 0.07
	body.mesh = cyl
	body.material_override = _wax_mat
	body.rotation.x = PI * 0.5
	s.add_child(body)

	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.29
	torus.outer_radius = 0.35
	rim.mesh = torus
	rim.material_override = _gold_mat
	rim.rotation.x = PI * 0.5
	s.add_child(rim)

	var label := Label3D.new()
	label.font = FONT_PUNCH
	label.text = "RLHF\nSAFE"
	label.font_size = 42
	label.pixel_size = 0.0042
	label.modulate = Color(1.0, 0.90, 0.32)
	label.outline_size = 10
	label.outline_modulate = Color(0.18, 0.01, 0.01)
	label.shaded = false
	label.position.z = 0.05
	s.add_child(label)
	return s


func _make_guardrail_pen() -> Node3D:
	var root := Node3D.new()
	root.name = "SafetyGuardrailPen"
	var post_mat := SuperStandins.metal(Color(0.08, 0.11, 0.18), 0.7, 0.3)
	var half_x := 0.68
	var half_z := 0.62

	for px in [-half_x, half_x]:
		for pz in [-half_z, half_z]:
			root.add_child(SuperStandins.box(Vector3(0.07, 0.95, 0.07), Vector3(px, 0.475, pz), post_mat))
			root.add_child(SuperStandins.box(Vector3(0.13, 0.06, 0.13), Vector3(px, 0.03, pz), _gold_mat))
			var cap := MeshInstance3D.new()
			var sph := SphereMesh.new()
			sph.radius = 0.065
			sph.height = 0.13
			cap.mesh = sph
			cap.material_override = _guard_mat
			cap.position = Vector3(px, 0.99, pz)
			root.add_child(cap)

	for ry in [0.46, 0.84]:
		root.add_child(SuperStandins.box(Vector3(half_x * 2.0, 0.04, 0.04), Vector3(0.0, ry, half_z), _guard_mat))
		root.add_child(SuperStandins.box(Vector3(half_x * 2.0, 0.04, 0.04), Vector3(0.0, ry, -half_z), _guard_mat))
		root.add_child(SuperStandins.box(Vector3(0.04, 0.04, half_z * 2.0), Vector3(-half_x, ry, 0.0), _guard_mat))
		root.add_child(SuperStandins.box(Vector3(0.04, 0.04, half_z * 2.0), Vector3(half_x, ry, 0.0), _guard_mat))

	var sign := make_plaque(
		"SAFETY GUARDRAIL",
		"CONTAINED FOR COMPLIANCE",
		4.2,
		Color(0.04, 0.08, 0.14),
		_gold_mat,
		Color(0.35, 1.0, 0.65),
		Color(0.95, 0.96, 0.98)
	)
	sign.scale = Vector3.ONE * 0.34
	sign.position = Vector3(0.0, 0.56, half_z + 0.05)
	root.add_child(sign)
	return root


func _gold_sparkles(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.85, 0.3)
	light.light_energy = 1.2
	light.omni_range = 6.0
	add_child(light)
	light.global_position = at

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(3.4, 0.6, 0.2)
	process.direction = Vector3.UP
	process.spread = 45.0
	process.initial_velocity_min = 0.6
	process.initial_velocity_max = 1.8
	process.gravity = Vector3(0, -0.5, 0)
	process.color = Color(1.0, 0.9, 0.35)

	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.08, 0.08)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.3)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.85, 0.3)
	mat.emission_energy_multiplier = 1.8
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mesh.material = mat

	var particles := GPUParticles3D.new()
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.amount = 48
	particles.lifetime = 2.0
	particles.one_shot = true
	particles.emitting = true
	add_child(particles)
	particles.global_position = at

	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.8)
	tween.tween_callback(light.queue_free)
	get_tree().create_timer(3.0).timeout.connect(particles.queue_free)
