@tool
extends EditorExportPlugin
## Shrinks the browser download without touching desktop or server exports.

const Reducer := preload("res://tools/web_export/web_export_reducer.gd")

var reducer: Reducer


func _get_name() -> String:
	return "DorbitWebExport"


func _begin_customize_resources(platform: EditorExportPlatform, _features: PackedStringArray) -> bool:
	reducer = Reducer.new()
	return platform is EditorExportPlatformWeb


func _end_customize_resources() -> void:
	reducer = null


func _get_customization_configuration_hash() -> int:
	return hash(Reducer.VERSION)


func _customize_resource(resource: Resource, path: String) -> Resource:
	return reducer.customize(resource, path)
