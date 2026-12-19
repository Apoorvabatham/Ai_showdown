extends Control
## Soft, dim, blurred live view of the Server Farm stage behind the main menu's
## fighter showcase. Cosmetic only; skipped on Low graphics and web builds, and freed
## when leaving the main menu.

const STAGE_PATH := "res://scenes/stages/server_farm.tscn"
const VIEWPORT_SIZE := Vector2i(480, 270)
const BASE_CAMERA_POS := Vector3(0.6, 1.95, 3.6)
const BASE_LOOK_TARGET := Vector3(-0.5, 1.4, -6.5)
const CAMERA_FOV := 48.0
const DRIFT_AMP := Vector3(0.28, 0.05, 0.12)
const DRIFT_SPEED := Vector3(0.17, 0.23, 0.13)

const BLUR_DIM_SHADER := """
shader_type canvas_item;
uniform float brightness = 0.54;
uniform float blur_radius = 2.2;

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE * blur_radius;
	// 13-tap two-ring disk blur to avoid grid/dot doubling on small rack LEDs.
	vec3 col = texture(TEXTURE, UV).rgb * 0.16;
	col += texture(TEXTURE, UV + vec2( 0.55,  0.00) * px).rgb * 0.10;
	col += texture(TEXTURE, UV + vec2(-0.55,  0.00) * px).rgb * 0.10;
	col += texture(TEXTURE, UV + vec2( 0.00,  0.55) * px).rgb * 0.10;
	col += texture(TEXTURE, UV + vec2( 0.00, -0.55) * px).rgb * 0.10;
	col += texture(TEXTURE, UV + vec2( 1.00,  0.40) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2(-1.00, -0.40) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2(-0.40,  1.00) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2( 0.40, -1.00) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2( 0.78, -0.78) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2(-0.78,  0.78) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2( 0.78,  0.78) * px).rgb * 0.055;
	col += texture(TEXTURE, UV + vec2(-0.78, -0.78) * px).rgb * 0.055;
	float vig = smoothstep(1.42, 0.35, length((UV - 0.5) * vec2(1.1, 1.0)));
	float bottom_dim = mix(1.0, 0.58, smoothstep(0.84, 1.0, UV.y));
	col *= brightness * mix(0.68, 1.0, vig) * bottom_dim;
	COLOR = vec4(col, 1.0);
}
"""

var viewport: SubViewport
var camera: Camera3D
var _stage: Node
var _time := 0.0


static func should_show(node: Node) -> bool:
	if OS.has_feature("web") or "--smoke-test" in OS.get_cmdline_user_args():
		return false
	var settings := node.get_node_or_null("/root/Settings")
	return settings != null and settings.graphics != settings.Graphics.LOW


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not ResourceLoader.exists(STAGE_PATH):
		return

	viewport = SubViewport.new()
	viewport.name = "StageViewport"
	viewport.size = VIEWPORT_SIZE
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.scaling_3d_scale = 1.0
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	var packed := load(STAGE_PATH) as PackedScene
	if packed == null:
		return
	_stage = packed.instantiate()
	var sound := _stage.get_node_or_null("Sound")
	if sound:
		_stage.remove_child(sound)
		sound.free()
	viewport.add_child(_stage)
	_strip_for_menu(_stage)

	camera = Camera3D.new()
	camera.fov = CAMERA_FOV
	viewport.add_child(camera)
	camera.current = true
	_place_camera()

	var display := TextureRect.new()
	display.name = "StageDisplay"
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	display.texture = viewport.get_texture()
	var shader := Shader.new()
	shader.code = BLUR_DIM_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	display.material = mat
	add_child(display)


func _process(delta: float) -> void:
	if camera == null:
		return
	_time += delta
	_place_camera()


func _exit_tree() -> void:
	if viewport:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _place_camera() -> void:
	var offset := Vector3(
		sin(_time * DRIFT_SPEED.x) * DRIFT_AMP.x,
		sin(_time * DRIFT_SPEED.y) * DRIFT_AMP.y,
		cos(_time * DRIFT_SPEED.z) * DRIFT_AMP.z
	)
	camera.look_at_from_position(BASE_CAMERA_POS + offset, BASE_LOOK_TARGET)


func _strip_for_menu(stage: Node) -> void:
	for node in stage.find_children("*", "AudioStreamPlayer", true, false):
		node.stop()
		node.queue_free()
	for node in stage.find_children("*", "AudioStreamPlayer3D", true, false):
		node.stop()
		node.queue_free()
	for node in stage.find_children("*", "WorldEnvironment", true, false):
		var world := node as WorldEnvironment
		if world.environment:
			world.environment = world.environment.duplicate()
			world.environment.ssr_enabled = false
			world.environment.volumetric_fog_enabled = false
			world.environment.ssao_enabled = false
			world.environment.glow_enabled = false
	for node in stage.find_children("*", "Light3D", true, false):
		(node as Light3D).shadow_enabled = false
	for node in stage.find_children("*", "ReflectionProbe", true, false):
		(node as ReflectionProbe).visible = false
	for node in stage.find_children("*", "GPUParticles3D", true, false):
		(node as GPUParticles3D).amount_ratio = 0.3
