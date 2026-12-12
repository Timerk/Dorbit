class_name GameBoot
extends Node
## The main scene. Loading the sector, the alien models of every map and the
## station, backdrop and console art used to block the main thread for 7–15 s
## before anything was drawn, longer than Windows waits before marking a window
## "Not responding". This scene draws a light loading frame first, loads the
## sector scene and that art on worker threads while frames keep running, then
## adds the sector. Only the sector's own setup and first frame still run as
## one block (about 3–4 s on an integrated GPU). The browser and dedicated
## servers keep loading the sector directly: the page shows its own loading
## screen and drives the engine's first frames, and servers draw nothing.

## Emitted with the new sector before it enters the tree; tests configure it here.
signal sector_loaded(sector: Node)

const SECTOR := "res://scenes/sector.tscn"
## Art the sector's setup loads: alien models (every map's aliens are created
## at start-up), the station and backdrop, and the console's icons and cards.
const PRELOAD_FOLDERS := ["res://assets/aliens", "res://assets/sector", "res://assets/ui"]
## Keep the preloaded art referenced for this many frames after the sector is
## added, so its setup and deferred calls find it in the resource cache.
const HOLD_FRAMES := 10
const BACKGROUND := Color("070b0e")
const AMBER := Color("ff880b")

var pending: PackedStringArray = []
var loaded: Array[Resource] = []
var sector: Node
var hold: int = 0


func _ready() -> void:
	if OS.has_feature("web") or OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args():
		swap.call_deferred(load(SECTOR))
		return
	var paths: PackedStringArray = [SECTOR]
	# Headless runs draw nothing and their placeholder renderer cannot create
	# textures from worker threads, so they load only the scene ahead.
	if DisplayServer.get_name() != "headless":
		build_screen()
		paths.append_array(preload_paths())
	for path in paths:
		if ResourceLoader.load_threaded_request(path, "", true) == OK:
			pending.append(path)


## Loadable resources under PRELOAD_FOLDERS. Listed from the folders rather than
## through game scripts, whose loading would pull in the game's script graph
## before the first frame. Exports list .import and .remap files.
static func preload_paths() -> PackedStringArray:
	var paths: PackedStringArray = []
	for folder: String in PRELOAD_FOLDERS:
		collect(folder, paths)
	return paths


static func collect(folder: String, paths: PackedStringArray) -> void:
	for file in DirAccess.get_files_at(folder):
		var path := folder.path_join(file.trim_suffix(".import").trim_suffix(".remap"))
		if path.get_extension() in ["glb", "png", "svg", "ttf", "jpg", "webp"] and not path in paths and ResourceLoader.exists(path):
			paths.append(path)
	for child in DirAccess.get_directories_at(folder):
		collect(folder.path_join(child), paths)


func build_screen() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = BACKGROUND
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(backdrop)
	var label := Label.new()
	label.text = "DORBIT\nLoading..."
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", AMBER)
	label.add_theme_font_size_override("font_size", 22)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(label)


func _process(_delta: float) -> void:
	if is_instance_valid(sector):
		hold += 1
		if hold >= HOLD_FRAMES:
			loaded.clear()
			queue_free()
		return
	if pending.is_empty():
		return
	var still: PackedStringArray = []
	for path in pending:
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			still.append(path)
		elif status == ResourceLoader.THREAD_LOAD_LOADED:
			loaded.append(ResourceLoader.load_threaded_get(path))
	pending = still
	if pending.is_empty():
		# A failed threaded load falls back to an ordinary load here.
		swap(load(SECTOR))


func swap(scene: PackedScene) -> void:
	sector = scene.instantiate()
	sector_loaded.emit(sector)
	var tree := get_tree()
	tree.root.add_child(sector)
	tree.current_scene = sector
	for child in get_children():
		child.queue_free()
	if pending.is_empty() and loaded.is_empty():
		queue_free()
