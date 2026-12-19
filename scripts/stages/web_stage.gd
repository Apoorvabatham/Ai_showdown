class_name WebStage
extends RefCounted
## Makes a finished stage cheap enough for a browser (docs/WEB.md): its still, opaque meshes
## become one mesh per material, and all plain-coloured ones a single mesh with the colours in
## its vertices. WebGL pays for every draw call; the Senate had about 650. Cosmetic only.

## Floors and walls longer than this are split up: the web build lights vertices, not pixels.
const PATCH := 1.0
const MAX_PATCHES := 24
const ROUND_SEGMENTS := 14


static func simplify(stage: Node3D) -> void:
	var batches := {} # [parent, material or null] -> MeshBatch
	var merged: Array[MeshInstance3D] = []
	for node: MeshInstance3D in stage.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh
		if _going_away(node, stage):
			continue
		if mesh == null or mesh.get_surface_count() != 1 or not node.is_visible_in_tree() or node.get_script() != null \
				or node.skin != null or node.get_child_count() > 0 or node.material_overlay != null:
			continue
		var material := node.get_active_material(0) as BaseMaterial3D
		if material == null or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
				or material.cull_mode != BaseMaterial3D.CULL_BACK or material.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
			continue
		var parent := _container(node, stage)
		var xform := _relative(node, parent)
		if xform.basis.determinant() <= 0.0:
			continue
		var arrays_missing := mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_format(0) \
			& (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_INDEX) \
			!= (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_INDEX)
		if arrays_missing:
			continue
		var plain := material.albedo_texture == null and not material.emission_enabled \
			and material.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and not material.vertex_color_use_as_albedo
		var key := [parent, null if plain else material]
		if not batches.has(key):
			batches[key] = MeshBatch.new()
		(batches[key] as MeshBatch).add(_patched(mesh), xform, material.albedo_color if plain else null)
		merged.append(node)
	var painted := StandardMaterial3D.new()
	painted.vertex_color_use_as_albedo = true
	painted.vertex_color_is_srgb = true
	painted.roughness = 0.7
	for key: Array in batches:
		var instance := MeshInstance3D.new()
		instance.mesh = (batches[key] as MeshBatch).commit()
		instance.material_override = key[1] if key[1] else painted
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(key[0] as Node3D).add_child(instance)
	for node in merged:
		node.queue_free()


## Rethemed stages drop parts of the original (queue_free), which are still here this frame.
static func _going_away(node: Node, stage: Node3D) -> bool:
	while node != stage:
		if node.is_queued_for_deletion():
			return true
		node = node.get_parent()
	return false


## Ropes and posts are hidden side by side (Stage.update_camera_occlusion): each side keeps its own.
static func _container(node: Node3D, stage: Node3D) -> Node3D:
	var at: Node = node.get_parent()
	while at != stage:
		for group in at.get_groups():
			if String(group).begins_with("ring_side_"):
				return at
		at = at.get_parent()
	return stage


static func _relative(node: Node3D, parent: Node3D) -> Transform3D:
	var xform := node.transform
	var at := node.get_parent()
	while at != parent:
		if at is Node3D:
			xform = (at as Node3D).transform * xform
		at = at.get_parent()
	return xform


static func _patched(mesh: Mesh) -> Mesh:
	if mesh is BoxMesh:
		var size := (mesh as BoxMesh).size
		if maxf(size.x, maxf(size.y, size.z)) <= PATCH * 2.0:
			return mesh
		var box := mesh.duplicate() as BoxMesh
		box.subdivide_width = clampi(int(size.x / PATCH), 0, MAX_PATCHES)
		box.subdivide_height = clampi(int(size.y / PATCH), 0, MAX_PATCHES)
		box.subdivide_depth = clampi(int(size.z / PATCH), 0, MAX_PATCHES)
		return box
	if mesh is PlaneMesh:
		var plane := mesh.duplicate() as PlaneMesh
		plane.subdivide_width = clampi(int(plane.size.x / PATCH), 0, MAX_PATCHES)
		plane.subdivide_depth = clampi(int(plane.size.y / PATCH), 0, MAX_PATCHES)
		return plane
	if mesh is CylinderMesh and (mesh as CylinderMesh).radial_segments > ROUND_SEGMENTS and (mesh as CylinderMesh).bottom_radius < 1.0:
		var cylinder := mesh.duplicate() as CylinderMesh
		cylinder.radial_segments = ROUND_SEGMENTS
		cylinder.rings = 0
		return cylinder
	if mesh is CapsuleMesh or mesh is SphereMesh:
		var rounded := mesh.duplicate() as PrimitiveMesh
		rounded.set(&"radial_segments", mini(rounded.get(&"radial_segments"), ROUND_SEGMENTS))
		rounded.set(&"rings", mini(rounded.get(&"rings"), 6))
		return rounded
	return mesh
