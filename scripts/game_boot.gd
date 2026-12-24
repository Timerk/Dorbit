class_name GameBoot
extends Node
## The main scene. Loading the sector, the alien models of every map and the
## station, backdrop and console art used to block the main thread for 7–15 s
## before anything was drawn, longer than Windows waits before marking a window
## "Not responding". This scene draws a light loading frame first, loads the
## sector scene and that art on worker threads while frames keep running, then
## adds the sector with a staged setup: one setup step per frame while this
## screen stays up, so no single frame builds the whole sector. The browser and
## dedicated servers keep loading the sector directly and set it up in one
## _ready: the page shows its own loading screen and drives the engine's first
## frames, and servers draw nothing.

## Emitted with the new sector before it enters the tree; tests configure it here.
signal sector_loaded(sector: Node)

const SECTOR := "res://scenes/sector.tscn"
const PUMP := "res://scripts/shader_pump.gd"
const CRASH_REPORTS := "res://scripts/crash_reports.gd"
## Art the sector's setup loads: alien models (every map's aliens are created
## at start-up), the station and backdrop, and the console's icons and cards.
const PRELOAD_FOLDERS := ["res://assets/aliens", "res://assets/sector", "res://assets/ui"]
## Single files the setup loads besides those folders: the starter ship, which
## every client's own pilot flies until its save arrives.
const PRELOAD_FILES := ["res://assets/ships/liberator.glb"]
## The Compatibility renderer cannot create its VRAM-compressed textures on
## worker threads: the sector's planet maps then stalled their first draw for
## 5–9 s on a fresh profile. That renderer loads this folder on the main
## thread with the sector, which costs far less.
const MAIN_THREAD_ON_COMPATIBILITY := "res://assets/sector"
## Keep the preloaded art referenced for this many frames after the sector is
## added, so its setup and deferred calls find it in the resource cache.
const HOLD_FRAMES := 10
## MenuBoot's look, built from a handful of light resources so this first
## frame needs no game scripts: the fonts, the hangar art and the glass shader.
const BACKGROUND := Color("070b0e")
const AMBER := Color("ff880b")
const INK := Color("e3edf7")
const MUTED := Color("93a5b5")
const DESIGN := Vector2(1440, 900)
const BAR_WIDTH := 560.0
const BOLD := preload("res://assets/ui/fonts/Rajdhani-Bold.ttf")
const HANGAR := preload("res://assets/ui/menu/hangar-background.png")
const GLASS := preload("res://shaders/menu_glass.gdshader")
## MenuBoot's start-up begins at INITIALIZING SYSTEMS (0.2); loading and then
## the sector's setup steps fill the bar up to there, so the hand-over neither
## jumps nor runs backwards.
const LOAD_SHARE := 0.12
const SETUP_END := 0.2
## A MenuBoot tip that names no key binding (bindings load with the sector).
const TIP_INDEX := 3
const HANDOFF := "dorbit_boot_handoff"
## Shown while the sector's materials compile after its setup steps (ShaderStager).
const SHADERS := "PREPARING GRAPHICS"
const TIP := "Sell mined cargo in Cargo Trade; refined boosts strengthen shields, engines and lasers."

var pending: PackedStringArray = []
var loaded: Array[Resource] = []
var sector: Node
## The sector sets up one step per frame behind this screen.
var staged: bool = false
var hold: int = 0
var requested: int = 0
var elapsed: float = 0.0
var shown_progress: float = 0.0
var first_draw_ms := -1
var screen: Control
var beam: TextureRect
var halo: TextureRect
var brand: Label
var rule: ColorRect
var kicker: Label
var track: ColorRect
var fill: ColorRect
var fill_glow: ColorRect
var status: Label
var percent: Label
var tip: Label
## Null for source, headless, server and browser runs; see CrashReports.
var crash_reports: Node
## Forward+ only: renders behind this screen until the sector has set up; see ShaderPump.
var pump: SubViewport


func _ready() -> void:
	if OS.has_feature("web") or OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args():
		swap.call_deferred(load(SECTOR))
		return
	if DisplayServer.get_name() == "headless" and "--print-protocol" in OS.get_cmdline_user_args():
		print("DORBIT_PROTOCOL=" + headless_protocol())
		get_tree().quit()
		return
	crash_reports = (load(CRASH_REPORTS) as GDScript).call("start", get_tree())
	var paths: PackedStringArray = [SECTOR]
	# Headless runs draw nothing and their placeholder renderer cannot create
	# textures from worker threads, so they load only the scene ahead.
	if DisplayServer.get_name() != "headless":
		build_screen()
		start_pump()
		paths.append_array(preload_paths(RenderingServer.get_current_rendering_method() == "gl_compatibility"))
	for path in paths:
		if ResourceLoader.load_threaded_request(path, "", true) == OK:
			pending.append(path)
	requested = pending.size()


## Reflect the real RPC nodes off-tree so their _ready methods never build a
## session or menus. Load dynamically to keep the normal boot frame lightweight.
static func headless_protocol() -> String:
	var session = load("res://scripts/flight_session.gd").new()
	session.combat = load("res://scripts/session_combat.gd").new()
	var fingerprint: String = session.protocol_fingerprint()
	session.combat.free()
	session.free()
	return fingerprint


## Forward+ compiles shaders as a 3D render first meets them; this tiny view keeps
## that going behind the screen. It is created before the threaded loads create
## the sector's materials, and loaded here so the first frame needs only it and
## GameSettings of the game's scripts.
func start_pump() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	var script: GDScript = load(PUMP)
	pump = script.call("for_start")
	if pump != null:
		add_child(pump)


## Loadable resources under PRELOAD_FOLDERS. Listed from the folders rather than
## through game scripts, whose loading would pull in the game's script graph
## before the first frame. Exports list .import and .remap files.
static func preload_paths(compatibility: bool = false) -> PackedStringArray:
	var paths: PackedStringArray = []
	for folder: String in PRELOAD_FOLDERS:
		if not (compatibility and folder == MAIN_THREAD_ON_COMPATIBILITY):
			collect(folder, paths)
	for path: String in PRELOAD_FILES:
		if ResourceLoader.exists(path):
			paths.append(path)
	return paths


static func collect(folder: String, paths: PackedStringArray) -> void:
	for file in DirAccess.get_files_at(folder):
		var path := folder.path_join(file.trim_suffix(".import").trim_suffix(".remap"))
		if path.get_extension() in ["glb", "scn", "png", "svg", "ttf", "jpg", "webp"] and not path in paths and ResourceLoader.exists(path):
			paths.append(path)
	for child in DirAccess.get_directories_at(folder):
		collect(folder.path_join(child), paths)


func build_screen() -> void:
	RenderingServer.frame_post_draw.connect(record_first_draw, CONNECT_ONE_SHOT)
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	screen = Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(screen)
	var backdrop := ColorRect.new()
	backdrop.color = BACKGROUND
	backdrop.material = ShaderMaterial.new()
	(backdrop.material as ShaderMaterial).shader = GLASS
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(backdrop)
	var hangar := TextureRect.new()
	hangar.texture = HANGAR
	hangar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hangar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	hangar.modulate = Color(0.5, 0.56, 0.64, 0.13)
	hangar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(hangar)
	var shine := Gradient.new()
	shine.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	shine.colors = PackedColorArray([Color(1, 0.8, 0.55, 0.0), Color(1, 0.8, 0.55, 0.07), Color(1, 0.8, 0.55, 0.0)])
	var shine_texture := GradientTexture2D.new()
	shine_texture.gradient = shine
	shine_texture.width = 256
	shine_texture.height = 4
	beam = TextureRect.new()
	beam.texture = shine_texture
	beam.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	beam.rotation = 0.32
	screen.add_child(beam)
	halo = TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(AMBER, 0.09))
	gradient.set_color(1, Color(AMBER, 0.0))
	var radial := GradientTexture2D.new()
	radial.gradient = gradient
	radial.fill = GradientTexture2D.FILL_RADIAL
	radial.fill_from = Vector2(0.5, 0.5)
	radial.fill_to = Vector2(0.5, 1.0)
	halo.texture = radial
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.add_child(halo)
	brand = text("DORBIT", 120, INK, tracked(12))
	rule = ColorRect.new()
	rule.color = AMBER
	screen.add_child(rule)
	kicker = text("PILOT CONSOLE", 18, MUTED, tracked(8))
	track = ColorRect.new()
	track.color = Color("1c272e")
	screen.add_child(track)
	fill_glow = ColorRect.new()
	fill_glow.color = Color(AMBER, 0.25)
	screen.add_child(fill_glow)
	fill = ColorRect.new()
	fill.color = AMBER
	screen.add_child(fill)
	status = text("LOADING ASSETS", 15, MUTED, tracked(3))
	percent = text("0%", 15, AMBER, tracked(2))
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip = text(TIP, 17, Color("b4c1cc"), BOLD)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for control: Control in screen.get_children():
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.resized.connect(layout)
	layout()


func text(content: String, font_size: int, color: Color, font: Font) -> Label:
	var value := Label.new()
	value.text = content
	value.add_theme_font_override("font", font)
	value.add_theme_font_size_override("font_size", font_size)
	value.add_theme_color_override("font_color", color)
	screen.add_child(value)
	return value


static func tracked(spacing: int) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = BOLD
	font.spacing_glyph = spacing
	return font


## MenuBoot's layout with its reveal finished, so the hand-over shows no jump.
func layout() -> void:
	var size := screen.size
	var factor := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	var center := size * 0.5
	beam.size = Vector2(380 * factor, size.y * 1.6)
	beam.position = Vector2(fmod(elapsed * 0.14, 1.0) * (size.x + beam.size.x * 2.0) - beam.size.x * 1.5, -size.y * 0.3)
	halo.size = Vector2(1100, 800) * factor
	halo.position = center - halo.size * 0.5 - Vector2(0, 60) * factor
	brand.scale = Vector2.ONE * factor
	brand.size = brand.get_minimum_size()
	brand.pivot_offset = brand.size * 0.5
	brand.position = center - brand.size * 0.5 - Vector2(0, 120) * factor
	rule.size = Vector2(BAR_WIDTH * 0.7, 3) * factor
	rule.position = Vector2(center.x - rule.size.x * 0.5, center.y - 40 * factor)
	kicker.scale = Vector2.ONE * factor
	kicker.size = kicker.get_minimum_size()
	kicker.position = Vector2(center.x - kicker.size.x * factor * 0.5, center.y - 22 * factor)
	var bar := Rect2(center.x - BAR_WIDTH * 0.5 * factor, center.y + 120 * factor, BAR_WIDTH * factor, 4 * factor)
	track.position = bar.position
	track.size = bar.size
	fill.position = bar.position
	fill.size = Vector2(bar.size.x * shown_progress, bar.size.y)
	fill_glow.position = bar.position - Vector2(0, 3) * factor
	fill_glow.size = Vector2(fill.size.x, bar.size.y + 6 * factor)
	for value: Label in [status, percent]:
		value.scale = Vector2.ONE * factor
		value.size = Vector2(BAR_WIDTH * 0.5, 24)
	status.position = bar.position - Vector2(0, 30) * factor
	percent.position = Vector2(bar.end.x - BAR_WIDTH * 0.5 * factor, bar.position.y - 30 * factor)
	tip.scale = Vector2.ONE * factor
	tip.size = Vector2(820, 60)
	tip.position = Vector2(center.x - 410 * factor, size.y - 120 * factor)


## Bar position the loads and the sector's setup steps have reached.
func goal() -> float:
	if staged and is_instance_valid(sector):
		return LOAD_SHARE + (SETUP_END - LOAD_SHARE) * float(sector.get("setup_progress"))
	return load_fraction() * LOAD_SHARE


## Share of the threaded loads done, 0..1.
func load_fraction() -> float:
	if requested == 0:
		return 1.0
	var done := float(requested - pending.size())
	var progress: Array = []
	for path in pending:
		progress.clear()
		ResourceLoader.load_threaded_get_status(path, progress)
		if not progress.is_empty():
			done += clampf(float(progress[0]), 0.0, 1.0)
	return done / float(requested)


func record_first_draw() -> void:
	first_draw_ms = Time.get_ticks_msec()


func hand_over_screen() -> void:
	Engine.set_meta(HANDOFF, {"progress": shown_progress, "tip": TIP_INDEX, "first_draw_ms": first_draw_ms})


func clear_unused_handoff() -> void:
	# A skip during setup_finished can stop MenuBoot before its first tick.
	if Engine.has_meta(HANDOFF) and Engine.get_meta(HANDOFF).get("first_draw_ms") == first_draw_ms:
		Engine.remove_meta(HANDOFF)


func _process(delta: float) -> void:
	elapsed += delta
	if is_instance_valid(screen):
		shown_progress = move_toward(shown_progress, goal(), delta * 0.5)
		percent.text = "%d%%" % roundi(shown_progress * 100.0)
		layout()
	if staged:
		# MenuBoot, built with the console, continues the bar from here.
		hand_over_screen()
		if is_instance_valid(sector) and is_instance_valid(status) and sector.call("compiling_shaders") and sector.get("setup_queue").is_empty():
			status.text = SHADERS
		if is_instance_valid(sector) and not sector.get("setup_done"):
			return
		# The console and its boot screen are up.
		staged = false
		clear_unused_handoff.call_deferred()
		for child in get_children():
			child.queue_free()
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
	if is_instance_valid(screen):
		# MenuBoot continues this screen without replaying its reveal. Engine
		# metadata keeps MenuBoot's script graph out of this scene.
		hand_over_screen()
	sector = scene.instantiate()
	if is_instance_valid(crash_reports):
		crash_reports.set("sector", sector)
	# Behind the drawn screen, the sector builds itself across frames.
	staged = is_instance_valid(screen) and "staged_setup" in sector
	if staged:
		sector.set("staged_setup", true)
		status.text = "INITIALIZING SYSTEMS"
	sector_loaded.emit(sector)
	var tree := get_tree()
	tree.root.add_child(sector)
	tree.current_scene = sector
	if staged:
		return
	for child in get_children():
		child.queue_free()
	if pending.is_empty() and loaded.is_empty():
		queue_free()
