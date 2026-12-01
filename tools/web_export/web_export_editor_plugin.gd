@tool
extends EditorPlugin
## Registers the Web-only export customization. Editor tooling; never exported.

var exporter: EditorExportPlugin


func _enter_tree() -> void:
	exporter = preload("res://tools/web_export/web_export_plugin.gd").new()
	add_export_plugin(exporter)


func _exit_tree() -> void:
	remove_export_plugin(exporter)
	exporter = null
