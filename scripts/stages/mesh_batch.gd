class_name MeshBatch
extends RefCounted
## Many meshes joined into one ArrayMesh. SurfaceTool.append_from reads every mesh back from
## the graphics card (thousands of stalls, seconds in a browser); boxes here are one unit box,
## read once and scaled.

static var _unit_box: Array = []
static var _shapes := {} # shape and size of a primitive -> its arrays
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var tangents := PackedFloat32Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


static func _is_plain_box(mesh: Mesh) -> bool:
	var box := mesh as BoxMesh
	return box != null and box.subdivide_width + box.subdivide_height + box.subdivide_depth == 0 and not box.flip_faces


## Adds surface 0 of `mesh` at `xform`. With `color` every vertex gets it.
func add(mesh: Mesh, xform: Transform3D, color: Variant = null) -> void:
	var arrays: Array
	var size := Vector3.ONE
	if _is_plain_box(mesh):
		if _unit_box.is_empty():
			var unit := BoxMesh.new()
			unit.size = Vector3.ONE
			_unit_box = unit.surface_get_arrays(0)
		arrays = _unit_box
		size = (mesh as BoxMesh).size
	elif mesh is CylinderMesh or mesh is SphereMesh or mesh is CapsuleMesh or mesh is BoxMesh or mesh is PlaneMesh:
		var key := mesh.get_class()
		for property in ["size", "top_radius", "bottom_radius", "radius", "height", "radial_segments", "rings", "is_hemisphere",
				"cap_top", "cap_bottom", "subdivide_width", "subdivide_height", "subdivide_depth", "orientation", "center_offset", "flip_faces"]:
			key += " %s" % mesh.get(property)
		if not _shapes.has(key):
			_shapes[key] = mesh.surface_get_arrays(0)
		arrays = _shapes[key]
	else:
		arrays = mesh.surface_get_arrays(0)
	var first := vertices.size()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	vertices.append_array(xform * Transform3D(Basis.from_scale(size), Vector3.ZERO) * points)
	if xform.basis.is_equal_approx(Basis.IDENTITY):
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		tangents.append_array(arrays[Mesh.ARRAY_TANGENT])
	else:
		var turn := xform.basis.inverse().transposed()
		for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
			normals.append((turn * normal).normalized())
		var old: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		for i in range(0, old.size(), 4):
			var t := (xform.basis * Vector3(old[i], old[i + 1], old[i + 2])).normalized()
			tangents.append(t.x)
			tangents.append(t.y)
			tangents.append(t.z)
			tangents.append(old[i + 3])
	uvs.append_array(arrays[Mesh.ARRAY_TEX_UV])
	if color is Color:
		var from := colors.size()
		colors.resize(from + points.size())
		for i in points.size():
			colors[from + i] = color
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		indices.append(first + index)


func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var merged := ArrayMesh.new()
	merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return merged
