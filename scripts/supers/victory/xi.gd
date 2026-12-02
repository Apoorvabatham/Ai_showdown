extends VictoryScene
## Xi Winping's victory (docs/ROADMAP.md §2): on the stage itself, orderly red lanterns
## rise symmetrically, fireworks burst in the upper corners, and a crimson Firewall
## redacts the defeated opponent's match record.

const LANTERN_PAIRS := 6
const LANTERN_RADIUS := 0.26
const LANTERN_HEIGHT := 0.62

var lanterns: Array[Node3D] = []
var _banner: Node3D
var _firewall: Node3D
var _pillars: Array[Node3D] = []
var _centre := Vector3.ZERO
var _cam_offset_x := 0.0
var _time := 0.0
var _red_paper: StandardMaterial3D
var _gold_trim: StandardMaterial3D
var _firewall_glass: StandardMaterial3D


func _init() -> void:
	own_set = false


func build() -> void:
	_centre = (attacker.global_position + defender.global_position) * 0.5
	_centre.x = clampf(_centre.x, -2.5, 2.5)

	_red_paper = StandardMaterial3D.new()
	_red_paper.albedo_color = Color(0.85, 0.1, 0.1)
	_red_paper.emission_enabled = true
	_red_paper.emission = Color(0.95, 0.2, 0.08)
	_red_paper.emission_energy_multiplier = 0.75
	_red_paper.roughness = 0.5

	_gold_trim = SuperStandins.metal(Color(1.0, 0.82, 0.2), 0.9, 0.25)

	_firewall_glass = StandardMaterial3D.new()
	_firewall_glass.albedo_color = Color(0.88, 0.06, 0.10, 0.34)
	_firewall_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_firewall_glass.emission_enabled = true
	_firewall_glass.emission = Color(1.0, 0.14, 0.10)
	_firewall_glass.emission_energy_multiplier = 1.05
	_firewall_glass.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Soft warm key light so Xi's dark Zhongshan suit reads clearly against the stage.
	var key := OmniLight3D.new()
	key.light_color = Color(1.0, 0.93, 0.84)
	key.light_energy = 1.5
	key.omni_range = 5.0
	add_child(key)
	key.global_position = attacker.global_position + Vector3(0.3, 2.2, 1.8)

	# Symmetrical, orderly flanking columns of red lanterns, clear of the central plaque.
	for k in LANTERN_PAIRS:
		var tier := k / 3
		var col := k % 3
		for side: float in [-1.0, 1.0]:
			var lantern := _make_lantern()
			add_child(lantern)
			var x := side * (4.05 + col * 0.72)
			var y := 0.25 + tier * 0.70
			var z := -2.35 - col * 0.45
			lantern.global_position = _centre + Vector3(x, y, z)
			lanterns.append(lantern)

	# Symmetrical crimson-and-gold Order Pillars flanking the arena.
	for side: float in [-1.0, 1.0]:
		var pillar := _make_order_pillar()
		add_child(pillar)
		pillar.global_position = _centre + Vector3(side * 3.35, 0.0, -1.65)
		pillar.scale = Vector3(1.0, 0.001, 1.0)
		pillar.visible = false
		_pillars.append(pillar)

	# Wide, dark-crimson plaque so both lines sit comfortably inside the gold border.
	_banner = make_plaque(
		"+1,000,000 SOCIAL CREDIT!",
		"★ HARMONIOUS STABILITY MAINTAINED ★",
		7.4,
		Color(0.14, 0.02, 0.03),
		_gold_trim,
		Color(1.0, 0.90, 0.35),
		Color(1.0, 0.95, 0.85)
	)
	_banner.name = "CreditBanner"
	add_child(_banner)
	_banner.global_position = _centre + Vector3(0.0, 2.70, -1.2)
	_banner.scale = Vector3(0.001, 1.0, 1.0)
	_banner.visible = false

	# Funny beat: a Great Firewall redaction screen rises in front of the defeated opponent.
	_firewall = _make_firewall_screen()
	add_child(_firewall)
	var fw_pos := defender.global_position
	if absf(fw_pos.x - attacker.global_position.x) < 1.1:
		var away := 1.0 if fw_pos.x >= attacker.global_position.x else -1.0
		fw_pos.x = attacker.global_position.x + away * 1.1
	_firewall.global_position = Vector3(fw_pos.x, _centre.y, fw_pos.z + 0.62)
	_firewall.scale = Vector3(1.0, 0.001, 1.0)
	_firewall.visible = false
	# Keep the redaction plaque clear of the bottom-right result menu when defender is on the right.
	var fw_dx := _firewall.global_position.x - _centre.x
	_cam_offset_x = clampf(fw_dx - 0.50, 0.0, 1.6) if fw_dx > -0.2 else 0.0
	_banner.global_position.x = _centre.x + _cam_offset_x * 0.45


func run() -> void:
	camera.fov = 46.0
	camera.global_position = _centre + Vector3(_cam_offset_x, 1.90, 6.45)
	camera.look_at(_centre + Vector3(_cam_offset_x, 1.60, -0.8))
	sound("victory")
	sound("gong_strike", -2.0)

	# Lanterns rise in calm, orderly unison on both flanks.
	for l in lanterns:
		var rise := create_tween()
		rise.tween_property(l, "global_position:y", l.global_position.y + 1.85, 3.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	# Order pillars rise smoothly into formation.
	await wait(0.15)
	for p in _pillars:
		p.visible = true
		var p_rise := create_tween()
		p_rise.tween_property(p, "scale:y", 1.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Social credit banner unfurls front-and-center above the fighters.
	await wait(0.15)
	_banner.visible = true
	var unfurl := create_tween()
	unfurl.tween_property(_banner, "scale:x", 1.0, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Great Firewall barrier snaps up to redact the opponent's record.
	await wait(0.35)
	_firewall.visible = true
	var fw_rise := create_tween()
	fw_rise.tween_property(_firewall, "scale:y", 1.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Symmetrical pairs of fireworks in the upper left/right sky, clear of the banner.
	for f in 3:
		await wait(0.35)
		var y_fx := 3.45 + (f % 2) * 0.55
		var z_fx := -3.8 - f * 0.25
		_firework(_centre + Vector3(-4.7, y_fx, z_fx), Color(1.0, 0.22, 0.18) if f % 2 == 0 else Color(1.0, 0.85, 0.22))
		_firework(_centre + Vector3(4.7, y_fx, z_fx), Color(1.0, 0.85, 0.22) if f % 2 == 0 else Color(1.0, 0.22, 0.18))


func _process(delta: float) -> void:
	super(delta)
	_time += delta
	for i in lanterns.size():
		var l := lanterns[i]
		if is_instance_valid(l):
			l.rotation.y = sin(_time * 1.1 + i * 0.4) * 0.12
	if camera and _time > 0.1 and attacker:
		camera.global_position.x = _centre.x + _cam_offset_x + sin(_time * 0.2) * 0.28
		camera.look_at(_centre + Vector3(_cam_offset_x, 1.60, -0.8))


func _make_order_pillar() -> Node3D:
	var root := Node3D.new()
	root.name = "OrderPillar"
	var body_mat := SuperStandins.metal(Color(0.24, 0.03, 0.04), 0.3, 0.45)
	root.add_child(SuperStandins.box(Vector3(0.46, 0.14, 0.46), Vector3(0.0, 0.07, 0.0), _gold_trim))
	root.add_child(SuperStandins.box(Vector3(0.32, 2.0, 0.32), Vector3(0.0, 1.14, 0.0), body_mat))
	root.add_child(SuperStandins.box(Vector3(0.44, 0.12, 0.44), Vector3(0.0, 2.20, 0.0), _gold_trim))
	var orb := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.13
	sph.height = 0.26
	orb.mesh = sph
	orb.material_override = _gold_trim
	orb.position = Vector3(0.0, 2.38, 0.0)
	root.add_child(orb)
	return root


func _make_firewall_screen() -> Node3D:
	var root := Node3D.new()
	root.name = "FirewallRedaction"
	var w := 1.48
	var h := 1.92
	root.add_child(SuperStandins.box(Vector3(w, h, 0.04), Vector3(0.0, h * 0.5, 0.0), _firewall_glass))
	root.add_child(SuperStandins.box(Vector3(0.07, h, 0.07), Vector3(-w * 0.5, h * 0.5, 0.0), _gold_trim))
	root.add_child(SuperStandins.box(Vector3(0.07, h, 0.07), Vector3(w * 0.5, h * 0.5, 0.0), _gold_trim))
	root.add_child(SuperStandins.box(Vector3(w + 0.1, 0.07, 0.07), Vector3(0.0, h, 0.0), _gold_trim))
	for bar_y: float in [0.35, 1.25, 1.62]:
		root.add_child(SuperStandins.box(Vector3(w, 0.03, 0.05), Vector3(0.0, bar_y, 0.0), _gold_trim))

	var plaque := make_plaque(
		"DEFEAT: REDACTED",
		"404 RECORD HARMONIZED",
		4.2,
		Color(0.10, 0.015, 0.025),
		_gold_trim,
		Color(1.0, 0.38, 0.32),
		Color(1.0, 0.92, 0.72)
	)
	plaque.scale = Vector3.ONE * 0.37
	plaque.position = Vector3(0.0, 0.78, 0.07)
	root.add_child(plaque)
	return root


func _make_lantern() -> Node3D:
	var root := Node3D.new()
	root.name = "RedLantern"

	var body := MeshInstance3D.new()
	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = LANTERN_RADIUS * 0.75
	body_mesh.bottom_radius = LANTERN_RADIUS * 0.75
	body_mesh.height = LANTERN_HEIGHT
	body.mesh = body_mesh
	body.material_override = _red_paper
	body.position.y = LANTERN_HEIGHT * 0.5
	root.add_child(body)

	var middle_ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = LANTERN_RADIUS * 0.78
	ring_mesh.outer_radius = LANTERN_RADIUS * 0.95
	middle_ring.mesh = ring_mesh
	middle_ring.material_override = _gold_trim
	middle_ring.position.y = LANTERN_HEIGHT * 0.5
	root.add_child(middle_ring)

	var top_cap := MeshInstance3D.new()
	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = LANTERN_RADIUS * 0.4
	cap_mesh.bottom_radius = LANTERN_RADIUS * 0.8
	cap_mesh.height = 0.08
	top_cap.mesh = cap_mesh
	top_cap.material_override = _gold_trim
	top_cap.position.y = LANTERN_HEIGHT + 0.04
	root.add_child(top_cap)

	var bot_cap := MeshInstance3D.new()
	var bot_mesh := CylinderMesh.new()
	bot_mesh.top_radius = LANTERN_RADIUS * 0.8
	bot_mesh.bottom_radius = LANTERN_RADIUS * 0.4
	bot_mesh.height = 0.08
	bot_cap.mesh = bot_mesh
	bot_cap.material_override = _gold_trim
	bot_cap.position.y = -0.04
	root.add_child(bot_cap)

	var tassel := MeshInstance3D.new()
	var tassel_mesh := CylinderMesh.new()
	tassel_mesh.top_radius = 0.03
	tassel_mesh.bottom_radius = 0.06
	tassel_mesh.height = 0.24
	tassel.mesh = tassel_mesh
	tassel.material_override = _gold_trim
	tassel.position.y = -0.20
	root.add_child(tassel)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.35, 0.1)
	light.light_energy = 0.25
	light.omni_range = 2.5
	light.position.y = LANTERN_HEIGHT * 0.5
	root.add_child(light)

	return root


func _firework(at: Vector3, color: Color) -> void:
	var flash := OmniLight3D.new()
	flash.light_color = color
	flash.light_energy = 1.6
	flash.omni_range = 10.0
	add_child(flash)
	flash.global_position = at

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.25
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = 3.5
	process.initial_velocity_max = 7.0
	process.gravity = Vector3(0, -3.5, 0)
	process.color = color

	var spark_mesh := QuadMesh.new()
	spark_mesh.size = Vector2(0.11, 0.11)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.4
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	spark_mesh.material = mat

	var particles := GPUParticles3D.new()
	particles.process_material = process
	particles.draw_pass_1 = spark_mesh
	particles.amount = 70
	particles.lifetime = 1.1
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.emitting = true
	add_child(particles)
	particles.global_position = at

	var tween := flash.create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.6)
	tween.tween_callback(flash.queue_free)
	get_tree().create_timer(1.8).timeout.connect(particles.queue_free)
