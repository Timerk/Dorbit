extends SceneTree
## Rendered review of M2 through the real chase camera, on the routes pilots fly.
## Usage: godot --path . [--rendering-method gl_compatibility] --script res://tests/m2_patrol_gallery.gd
##   -- [--gallery-tag=name] [--gallery-preset=low|medium|high|ultra] [--gallery-size=2560x1440]
##   [--gallery-only=name,name] [--gallery-hud] [--gallery-pose=x,y,z,x,y,z]
##   [--gallery-motion [--gallery-interval=seconds]] [--gallery-timing[=seconds]]

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation/gallery"
const MAP := 1
## [name, pilot, look at], local to M2. The first twelve follow normal routes:
## the jump from Outpost 01, the patrol area, the onward gates and Kepler. The
## rest look for weak views.
const VIEWS := [
	["arrival", Vector3(0, -77.3, 870), Vector3(0, 0, 0)],
	["lane", Vector3(0, -42, 470), Vector3(0, 0, 0)],
	["patrol", Vector3(20, 10, 80), Vector3(0, 40, -900)],
	["patrol-west", Vector3(60, 0, 0), Vector3(-780, 60, -120)],
	["patrol-east", Vector3(-60, 0, 0), Vector3(780, -60, -120)],
	["return", Vector3(0, 6, -60), Vector3(0, -80, 900)],
	["gate-m3", Vector3(-560, 130, -250), Vector3(-780, 180, -350)],
	["gate-m4", Vector3(560, -130, -250), Vector3(780, -180, -350)],
	["from-m3", Vector3(-753, 174, -338), Vector3(0, 0, 0)],
	["from-m4", Vector3(753, -174, -338), Vector3(0, 0, 0)],
	["kepler-far", Vector3(-1240, -270, -640), Vector3(-2100, -480, -1480)],
	["kepler", Vector3(-1800, -400, -1090), Vector3(-2100, -480, -1480)],
	["kepler-bore", Vector3(-2010, -470, -1270), Vector3(-2130, -470, -1560)],
	["vein", Vector3(-2560, -560, -1620), Vector3(-2670, -685, -1960)],
	["memory", Vector3(-1440, -100, -2380), Vector3(-1420, 0, -2700)],
	["shift-six", Vector3(1470, -410, 985), Vector3(1490, -430, 802)],
	["shift-six-far", Vector3(1180, -330, 1100), Vector3(1490, -430, 802)],
	["sieve", Vector3(2600, 700, -480), Vector3(2650, 690, -668)],
	["sieve-far", Vector3(2250, 560, -330), Vector3(2650, 690, -668)],
	["habitat", Vector3(380, 1240, -2690), Vector3(400, 1230, -2878)],
	["bellstone", Vector3(-1780, 720, 2320), Vector3(-1790, 710, 2132)],
	["patrol-south-west", Vector3(120, 30, 120), Vector3(-900, -40, 700)],
	["patrol-south-east", Vector3(-120, 30, 120), Vector3(900, 40, 700)],
	["below", Vector3(80, -620, -100), Vector3(100, 0, -900)],
	["above", Vector3(-60, 640, 200), Vector3(0, -120, -700)],
]
## The poses the frame-time table reports.
const TIMED := ["arrival", "lane", "patrol", "patrol-west", "patrol-east", "return", "kepler", "vein"]

var sector: Sector
var tag := "current"
var preset := 3
var resolution := Vector2i(2560, 1440)
var only: PackedStringArray = []
var step := 1.0 / 60.0
# The yard gallery shares the camera, capture and frame-time runner.
var map_id := MAP
var views := VIEWS
var timed := TIMED
var timing_settle := 90
var combat_views := ["patrol", "patrol-west", "return"]
var legs := [[Vector3(0, -77, 860), Vector3(0, 0, 0)], [Vector3(-60, 0, -40), Vector3(-2040, -460, -1360)]]
var origin: Vector3


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func _process(delta: float) -> bool:
	step = delta
	if is_instance_valid(sector):
		sector.set_paused(false)
	return false


func frames(count: int) -> void:
	for index in count:
		await process_frame


func option(label: String, fallback: String = "") -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--gallery-%s=" % label):
			return argument.get_slice("=", 1)
	return fallback


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	if root.get_texture().get_image().save_png(OUTPUT.path_join("%s-%s.png" % [tag, label])) != OK:
		push_error("Could not save " + label)


func pose(position: Vector3, look: Vector3, settle: int = 14) -> void:
	sector.player.position = origin + position
	sector.player.velocity = Vector3.ZERO
	sector.player.look_at(origin + look)
	await frames(settle)


func run() -> void:
	origin = SectorMaps.origin(map_id)
	if DisplayServer.get_name() == "headless":
		push_error("The patrol gallery requires a rendered window")
		quit(1)
		return
	tag = option("tag", tag)
	preset = GameSettings.PRESET_NAMES.find(option("preset", "ultra").capitalize())
	var size := option("size", "2560x1440").split("x")
	resolution = Vector2i(int(size[0]), int(size[1]))
	only = option("only").split(",", false)
	root.content_scale_size = resolution
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	sector.settings.apply_preset(maxi(preset, 0))
	sector.apply_graphics(false)
	root.size = resolution
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.hud.visible = "--gallery-hud" in OS.get_cmdline_user_args()
	print("Patrol gallery: %s, %s" % [GameSettings.active_renderer(), GameSettings.PRESET_NAMES[preset]])
	await frames(30)
	sector.player.map_id = map_id
	sector.activate_map(map_id)
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
		enemy.position = origin + Vector3(0, 900, 900)
	await frames(30)
	if "--gallery-motion" in OS.get_cmdline_user_args():
		await fly_past()
	elif "--gallery-timing" in " ".join(OS.get_cmdline_user_args()):
		await timing()
	elif not option("pose").is_empty():
		# Any other view: x,y,z of the ship, then x,y,z it looks at, in sector metres.
		var p := option("pose").split_floats(",")
		await pose(Vector3(p[0], p[1], p[2]), Vector3(p[3], p[4], p[5]))
		await capture("pose")
	else:
		for view: Array in views:
			if not only.is_empty() and not view[0] in only:
				continue
			await pose(view[1], view[2])
			await capture(view[0])
		if only.is_empty() or "combat" in only:
			await combat()
	sector.queue_free()
	await process_frame
	quit(0)


## Three enemies at common fighting ranges, in three directions.
func combat() -> void:
	for turn: String in combat_views:
		var view: Array = views[index_of(turn)]
		await pose(view[1], view[2])
		var eye := sector.player.camera.global_transform
		var foes: Array[Alien] = [sector.aliens.values()[0], sector.aliens.values()[1], sector.aliens.values()[3]]
		for i in foes.size():
			foes[i].position = eye * [Vector3(-9, 3, -62), Vector3(18, 9, -118), Vector3(-34, 12, -165)][i]
			foes[i].look_at(sector.player.position)
		sector.target = foes[0]
		await frames(12)
		await capture("combat-" + turn)
		sector.target = null


func index_of(label: String) -> int:
	for i in views.size():
		if views[i][0] == label:
			return i
	return 0


## A cruise from the gate through the hunting grounds. Capture one
## still each second, or each --gallery-interval, at the hull's own speed.
func fly_past() -> void:
	var index := 0
	var spacing := 82.0 * float(option("interval", "1.0"))
	for leg: Array in legs:
		var start: Vector3 = leg[0]
		var heading: Vector3 = (leg[1] - start).normalized()
		await pose(start, leg[1])
		var distance := 0.0
		var next := 0.0
		while distance < start.distance_to(leg[1]):
			distance += 82.0 * step
			sector.player.position = origin + start + heading * distance
			if distance >= next:
				await capture("motion-%02d" % index)
				index += 1
				next += spacing
			await process_frame


## Frame times at fixed poses, uncapped. On a shared GPU compare the 10th
## percentile, which is the least disturbed by other work.
func timing() -> void:
	var seconds := float(option("timing", "3"))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	for level in GameSettings.PRESET_NAMES.size():
		if not option("preset").is_empty() and level != preset:
			continue
		sector.settings.apply_preset(level)
		sector.apply_graphics(false)
		root.size = resolution
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		for label: String in timed:
			var view: Array = views[index_of(label)]
			await pose(view[1], view[2], timing_settle)
			var times: Array[float] = []
			var drawing: Array[float] = []
			var before := Time.get_ticks_usec()
			var end := before + int(seconds * 1000000.0)
			while before < end:
				await process_frame
				var now := Time.get_ticks_usec()
				times.append((now - before) / 1000.0)
				before = now
				drawing.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
			times.sort()
			drawing.sort()
			print("TIMING %s %s %s: GPU p10 %.2f, GPU median %.2f, frame p10 %.2f, median %.2f, p95 %.2f, %d draws, %dk tris" % [tag, GameSettings.PRESET_NAMES[level], label,
				drawing[drawing.size() / 10], drawing[drawing.size() / 2], times[times.size() / 10], times[times.size() / 2], times[int(times.size() * 0.95)],
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
