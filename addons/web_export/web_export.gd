@tool
extends EditorExportPlugin
## Web preset only: writes scenes and meshes with their materials already reduced
## (WebReduce), because a browser compiles a material's shader as soon as it is loaded,
## before any game code could simplify it. The project's own files are not changed.

const REDUCE := preload("res://scripts/web/web_reduce.gd")


func _get_name() -> String:
	return "AIShowdownWebExport"


func _begin_customize_scenes(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	return "web" in features


func _begin_customize_resources(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	return "web" in features


func _get_customization_configuration_hash() -> int:
	return FileAccess.get_file_as_string("res://scripts/web/web_reduce.gd").hash()


func _customize_scene(scene: Node, _path: String) -> Node:
	if not scene is Node3D:
		return null
	REDUCE.branch(scene)
	return scene


func _customize_resource(resource: Resource, _path: String) -> Resource:
	if resource is Mesh:
		REDUCE.mesh(resource)
		return resource
	if resource is BaseMaterial3D:
		REDUCE.material(resource)
		return resource
	return null
