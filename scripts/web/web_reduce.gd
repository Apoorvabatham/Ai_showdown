@tool
class_name WebReduce
extends RefCounted
## Takes out of materials and environments what the browser build cannot show anyway, so
## that they share shaders. Used while the game runs (WebLook) and by the web export for
## what is stored in files (addons/web_export). Colours, textures and animating them still work.

const FEATURES := [BaseMaterial3D.FEATURE_NORMAL_MAPPING, BaseMaterial3D.FEATURE_RIM, BaseMaterial3D.FEATURE_CLEARCOAT,
	BaseMaterial3D.FEATURE_ANISOTROPY, BaseMaterial3D.FEATURE_AMBIENT_OCCLUSION, BaseMaterial3D.FEATURE_HEIGHT_MAPPING,
	BaseMaterial3D.FEATURE_SUBSURFACE_SCATTERING, BaseMaterial3D.FEATURE_SUBSURFACE_TRANSMITTANCE,
	BaseMaterial3D.FEATURE_BACKLIGHT, BaseMaterial3D.FEATURE_REFRACTION, BaseMaterial3D.FEATURE_DETAIL]


static func branch(root: Node) -> void:
	var nodes := root.find_children("*", "", true, false)
	nodes.append(root)
	for node in nodes:
		if node is GeometryInstance3D:
			geometry(node)
		elif node is WorldEnvironment:
			environment((node as WorldEnvironment).environment)
		elif node is Light3D:
			(node as Light3D).shadow_enabled = false


static func geometry(node: GeometryInstance3D) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material(node.material_override)
	material(node.material_overlay)
	if node is MeshInstance3D:
		mesh((node as MeshInstance3D).mesh)
		for surface in (node as MeshInstance3D).get_surface_override_material_count():
			material((node as MeshInstance3D).get_surface_override_material(surface))
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh:
		mesh((node as MultiMeshInstance3D).multimesh.mesh)
	elif node is CPUParticles3D:
		mesh((node as CPUParticles3D).mesh)
	elif node is GPUParticles3D:
		mesh((node as GPUParticles3D).draw_pass_1)


static func mesh(target: Mesh) -> void:
	if target:
		for surface in target.get_surface_count():
			material(target.surface_get_material(surface))


static func environment(target: Environment) -> void:
	if target == null:
		return
	target.glow_enabled = false
	target.fog_enabled = false
	target.volumetric_fog_enabled = false
	target.ssao_enabled = false
	target.ssr_enabled = false
	target.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	if target.ambient_light_source != Environment.AMBIENT_SOURCE_COLOR:
		target.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		target.ambient_light_color = Color(0.82, 0.87, 1.0)
		target.ambient_light_energy = maxf(target.ambient_light_energy, 0.55)


## Only touches what differs: every change of an option makes Godot look up a shader again.
## The options kept are the ones code sets itself (transparency, emission, blending, ...).
static func material(target: Material) -> void:
	var m := target as BaseMaterial3D
	if m == null:
		return
	for feature: BaseMaterial3D.Feature in FEATURES:
		if m.get_feature(feature):
			m.set_feature(feature, false)
	if m.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and m.metallic > 0.3:
		m.metallic = 0.3 # no reflections here: metal would be black
	if m.transparency > BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	_want(m, &"diffuse_mode", BaseMaterial3D.DIFFUSE_BURLEY)
	_want(m, &"specular_mode", BaseMaterial3D.SPECULAR_SCHLICK_GGX)
	_want(m, &"emission_operator", BaseMaterial3D.EMISSION_OP_ADD)
	_want(m, &"texture_filter", BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
	_want(m, &"texture_repeat", true)
	_want(m, &"vertex_color_is_srgb", false)
	_want(m, &"distance_fade_mode", BaseMaterial3D.DISTANCE_FADE_DISABLED)
	_want(m, &"proximity_fade_enabled", false)
	_want(m, &"disable_receive_shadows", false)
	_want(m, &"disable_fog", false)
	_want(m, &"disable_ambient_light", false)
	_want(m, &"billboard_keep_scale", false)
	if m.cull_mode == BaseMaterial3D.CULL_FRONT:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED


static func _want(m: BaseMaterial3D, property: StringName, value: Variant) -> void:
	if m.get(property) != value:
		m.set(property, value)


## The options that decide which shader a material gets, as a short text.
static func signature(m: BaseMaterial3D) -> String:
	return "%d %d %d %d %d %d %d %d" % [m.shading_mode, m.transparency, m.blend_mode, m.cull_mode, m.billboard_mode,
		int(m.emission_enabled), int(m.vertex_color_use_as_albedo), int(m.uv1_triplanar) + 2 * int(m.no_depth_test)]


static func from_signature(text: String) -> StandardMaterial3D:
	var v := text.split_floats(" ")
	var m := StandardMaterial3D.new()
	m.shading_mode = int(v[0]) as BaseMaterial3D.ShadingMode
	m.transparency = int(v[1]) as BaseMaterial3D.Transparency
	m.blend_mode = int(v[2]) as BaseMaterial3D.BlendMode
	m.cull_mode = int(v[3]) as BaseMaterial3D.CullMode
	m.billboard_mode = int(v[4]) as BaseMaterial3D.BillboardMode
	m.emission_enabled = v[5] > 0.0
	m.vertex_color_use_as_albedo = v[6] > 0.0
	m.uv1_triplanar = int(v[7]) & 1 == 1
	m.no_depth_test = int(v[7]) & 2 == 2
	return m
