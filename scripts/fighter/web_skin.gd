class_name WebSkin
extends RefCounted
## Skins a fighter in the vertex shader, for the web build only.
##
## Godot's Compatibility renderer skins meshes with transform feedback. Browsers on Windows
## run WebGL over Direct3D 11, where that costs tens of milliseconds per fighter and frame
## (docs/WEB.md). Here the meshes are detached from the skeleton, the bone poses go into one
## small texture per fighter, and the material's own shader moves the vertices. Faces keep
## their resting expression: blend shapes use the same slow path. Cosmetic only.

const SHADER := """
shader_type spatial;
render_mode vertex_lighting, diffuse_lambert, specular_disabled, cull_disabled;

uniform sampler2D poses : filter_nearest, repeat_disable; // 3 texels per bone: the rows of its pose
uniform sampler2D binds : filter_nearest, repeat_disable; // 4 texels per bind: the rows of its bind pose, bone
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float vertex_color : hint_range(0.0, 1.0) = 0.0;
uniform float roughness = 0.8;
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform vec3 flash_tint : source_color = vec3(1.0);
uniform float flash_strength = 0.0;

mat4 from_rows(vec4 a, vec4 b, vec4 c) {
	return mat4(vec4(a.x, b.x, c.x, 0.0), vec4(a.y, b.y, c.y, 0.0), vec4(a.z, b.z, c.z, 0.0), vec4(a.w, b.w, c.w, 1.0));
}

mat4 bone_matrix(int bind) {
	int x = bind * 4;
	int bone = int(texelFetch(binds, ivec2(x + 3, 0), 0).x + 0.5) * 3;
	return from_rows(texelFetch(poses, ivec2(bone, 0), 0), texelFetch(poses, ivec2(bone + 1, 0), 0), texelFetch(poses, ivec2(bone + 2, 0), 0))
		* from_rows(texelFetch(binds, ivec2(x, 0), 0), texelFetch(binds, ivec2(x + 1, 0), 0), texelFetch(binds, ivec2(x + 2, 0), 0));
}

void vertex() {
	vec4 w = BONE_WEIGHTS / max(dot(BONE_WEIGHTS, vec4(1.0)), 0.0001);
	mat4 m = bone_matrix(int(BONE_INDICES.x)) * w.x + bone_matrix(int(BONE_INDICES.y)) * w.y
		+ bone_matrix(int(BONE_INDICES.z)) * w.z + bone_matrix(int(BONE_INDICES.w)) * w.w;
	VERTEX = (m * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(mat3(m) * NORMAL);
	UV = UV * uv_scale + uv_offset;
	COLOR = mix(vec4(1.0), COLOR, vertex_color);
}

void fragment() {
	vec4 texel = texture(albedo_texture, UV) * albedo * COLOR;
	ALBEDO = texel.rgb;
	ROUGHNESS = roughness;
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	EMISSION = emission * emission_energy + flash_tint * flash_strength * mix(0.02, 1.0, rim * rim * rim);
	%s
}
"""
const ALPHAS := ["", "ALPHA = texel.a;", "ALPHA = texel.a; ALPHA_SCISSOR_THRESHOLD = 0.5;"]
const BOUNDS := AABB(Vector3(-2.0, -1.0, -2.0), Vector3(4.0, 4.0, 4.0))

static var _shaders := {} # variant -> Shader
static var _sources: Array[Mesh] = []
static var _still_meshes := {} # mesh with blend shapes + resting face -> mesh without them

var skeleton: Skeleton3D
var materials: Array[ShaderMaterial] = []
var _rows := PackedFloat32Array()
var _image: Image
var _poses: ImageTexture


## The web build, or "-- --web-skin" on a desktop to compare the looks.
static func wanted() -> bool:
	return OS.has_feature("web") or "--web-skin" in OS.get_cmdline_user_args()


## Takes over every skinned mesh of `skeleton_` (call it when the model is complete).
func setup(skeleton_: Skeleton3D, face_rest: Dictionary) -> void:
	skeleton = skeleton_
	_rows.resize(skeleton.get_bone_count() * 12)
	_image = Image.create_empty(skeleton.get_bone_count() * 3, 1, false, Image.FORMAT_RGBAF)
	_poses = ImageTexture.create_from_image(_image)
	for mesh: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null or mesh.mesh == null:
			continue # accessories hang from a bone attachment
		var surfaces: Array[Material] = []
		for surface in mesh.mesh.get_surface_count():
			surfaces.append(mesh.get_active_material(surface))
		var bind_texture := _bind_texture(mesh.skin)
		mesh.mesh = _without_blend_shapes(mesh, face_rest)
		mesh.skin = null
		mesh.skeleton = NodePath()
		mesh.custom_aabb = BOUNDS
		for surface in surfaces.size():
			mesh.set_surface_override_material(surface, _convert(surfaces[surface], bind_texture))
	# While this signal runs the poses include the skeleton modifiers (posture, hair, cloth).
	skeleton.skeleton_updated.connect(_write_poses)
	_write_poses()


func set_flash(tint: Color, strength: float) -> void:
	for material in materials:
		material.set_shader_parameter(&"flash_tint", tint)
		material.set_shader_parameter(&"flash_strength", strength)


func _write_poses() -> void:
	var at := 0
	for bone in skeleton.get_bone_count():
		var pose := skeleton.get_bone_global_pose(bone)
		var b := pose.basis
		var o := pose.origin
		_rows[at] = b.x.x; _rows[at + 1] = b.y.x; _rows[at + 2] = b.z.x; _rows[at + 3] = o.x
		_rows[at + 4] = b.x.y; _rows[at + 5] = b.y.y; _rows[at + 6] = b.z.y; _rows[at + 7] = o.y
		_rows[at + 8] = b.x.z; _rows[at + 9] = b.y.z; _rows[at + 10] = b.z.z; _rows[at + 11] = o.z
		at += 12
	_image.set_data(_image.get_width(), 1, false, Image.FORMAT_RGBAF, _rows.to_byte_array())
	_poses.update(_image)


func _bind_texture(skin: Skin) -> ImageTexture:
	var rows := PackedFloat32Array()
	for i in skin.get_bind_count():
		var pose := skin.get_bind_pose(i)
		var b := pose.basis
		var bone := skeleton.find_bone(skin.get_bind_name(i)) if skin.get_bind_name(i) != &"" else skin.get_bind_bone(i)
		rows.append_array([b.x.x, b.y.x, b.z.x, pose.origin.x, b.x.y, b.y.y, b.z.y, pose.origin.y,
			b.x.z, b.y.z, b.z.z, pose.origin.z, float(maxi(bone, 0)), 0.0, 0.0, 0.0])
	return ImageTexture.create_from_image(Image.create_from_data(skin.get_bind_count() * 4, 1, false,
		Image.FORMAT_RGBAF, rows.to_byte_array()))


## The mesh with its resting face (`face_rest`: blend shape -> weight) baked in.
static func _without_blend_shapes(instance: MeshInstance3D, face_rest: Dictionary) -> Mesh:
	var source := instance.mesh as ArrayMesh
	if source == null or source.get_blend_shape_count() == 0:
		return instance.mesh
	var key := [source.get_instance_id(), face_rest.hash()]
	if _still_meshes.has(key):
		return _still_meshes[key]
	var still := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var shapes := source.surface_get_blend_shape_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var rest := vertices.duplicate()
		for shape: StringName in face_rest:
			var index := instance.find_blend_shape_by_name(shape)
			if index < 0 or is_zero_approx(face_rest[shape]):
				continue
			var moved: PackedVector3Array = shapes[index][Mesh.ARRAY_VERTEX]
			var relative := source.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE
			for i in vertices.size():
				vertices[i] += (moved[i] if relative else moved[i] - rest[i]) * float(face_rest[shape])
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var flags := source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		still.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	_still_meshes[key] = still
	_sources.append(source) # or its id could go to another mesh
	return still


## A material of one of the three kinds, for WebLook.warm_up().
static func sample(kind: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _shader(ALPHAS[kind])
	return material


static func _shader(alpha: String) -> Shader:
	if not _shaders.has(alpha):
		var shader := Shader.new()
		shader.code = SHADER % alpha
		_shaders[alpha] = shader
	return _shaders[alpha]


func _convert(source: Material, bind_texture: Texture2D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	var standard := source as BaseMaterial3D
	var alpha: String = ALPHAS[0]
	if standard:
		if standard.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
			alpha = ALPHAS[1]
		elif standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			alpha = ALPHAS[2]
		material.set_shader_parameter(&"albedo", standard.albedo_color)
		if standard.albedo_texture:
			material.set_shader_parameter(&"albedo_texture", standard.albedo_texture)
		material.set_shader_parameter(&"uv_scale", Vector2(standard.uv1_scale.x, standard.uv1_scale.y))
		material.set_shader_parameter(&"uv_offset", Vector2(standard.uv1_offset.x, standard.uv1_offset.y))
		material.set_shader_parameter(&"vertex_color", 1.0 if standard.vertex_color_use_as_albedo else 0.0)
		material.set_shader_parameter(&"roughness", standard.roughness)
		if standard.emission_enabled:
			material.set_shader_parameter(&"emission", standard.emission)
			material.set_shader_parameter(&"emission_energy", standard.emission_energy_multiplier)
	material.shader = _shader(alpha)
	material.set_shader_parameter(&"poses", _poses)
	material.set_shader_parameter(&"binds", bind_texture)
	materials.append(material)
	return material
