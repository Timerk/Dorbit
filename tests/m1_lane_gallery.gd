extends SceneTree
## Rendered review of the M1 hunting lane through the real chase camera.
## Usage: godot --path . [--rendering-method gl_compatibility] --script res://tests/m1_lane_gallery.gd
##   -- [--gallery-tag=name] [--gallery-preset=low|medium|high|ultra] [--gallery-size=2560x1440]
##   [--gallery-only=name,name] [--gallery-motion] [--gallery-timing[=seconds]]

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation/gallery"
## [name, pilot, look at]. The first four fly outbound, the rest look for weak views.
const VIEWS := [
	["lane", Vector3(-20, 48, -392), Vector3(0, 86, -900)],
	["lane-mid", Vector3(-14, 70, -560), Vector3(6, 100, -1100)],
	["exit", Vector3(-24, 30, -300), Vector3(-10, 60, -900)],
	["gate", Vector3(-4, 104, -760), Vector3(20, 110, -1500)],
	["field", Vector3(120, 40, 60), Vector3(120, 30, -500)],
	["wreck", Vector3(60, 30, -560), Vector3(230, 20, -800)],
	["cliff-close", Vector3(-46, 60, -430), Vector3(-150, 50, -520)],
	["return", Vector3(20, 90, -880), Vector3(-38, 10, 0)],
	["patrol-west", Vector3(-560, -80, 120), Vector3(-1300, -120, -200)],
	["patrol-south", Vector3(200, -60, 620), Vector3(-200, -160, 1500)],
	["patrol-east", Vector3(520, 60, 60), Vector3(1300, -300, 300)],
	["below", Vector3(80, -520, -300), Vector3(120, 0, -900)],
]

var sector: Sector
var tag := "current"
var preset := 3
var resolution := Vector2i(2560, 1440)
var only: PackedStringArray = []
var step := 1.0 / 60.0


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
	sector.player.position = position
	sector.player.velocity = Vector3.ZERO
	sector.player.look_at(look)
	await frames(settle)


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The lane gallery requires a rendered window")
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
	sector.hud.hide()
	print("Lane gallery: %s, %s" % [GameSettings.active_renderer(), GameSettings.PRESET_NAMES[preset]])
	await frames(40)
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
		enemy.position = Vector3(0, 900, 900)
	if "--gallery-motion" in OS.get_cmdline_user_args():
		await fly_past()
	elif "--gallery-timing" in " ".join(OS.get_cmdline_user_args()):
		await timing()
	else:
		for view: Array in VIEWS:
			if not only.is_empty() and not view[0] in only:
				continue
			await pose(view[1], view[2])
			await capture(view[0])
		if only.is_empty() or "combat" in only:
			await combat()
	sector.queue_free()
	await process_frame
	quit(0)


## Two Sentinels at the concept's spacing, with fire in both directions.
func combat() -> void:
	await pose(VIEWS[0][1], VIEWS[0][2])
	var view := sector.player.camera.global_transform
	var foes: Array[Alien] = [sector.aliens[0], sector.aliens[3]]
	for i in 2:
		foes[i].position = view * [Vector3(-3.5, 1.2, -44), Vector3(9.5, 7.6, -82)][i]
		foes[i].look_at(sector.player.position)
		foes[i].model.rotation.z = [0.35, -0.2][i]
	sector.target = foes[0]
	await frames(12)
	for foe in foes:
		SectorVisuals.laser(sector, foe.position, sector.player.position + Vector3(2, 1, 0), true)
	SectorVisuals.laser(sector, sector.player.position + Vector3(0, -0.4, -2), foes[0].position, false)
	await frames(2)
	await capture("combat")
	sector.target = null


## A cruise down the lane, one still each half second.
func fly_past() -> void:
	await pose(Vector3(-24, 26, -280), Vector3(0, 90, -900))
	var distance := 0.0
	var start := sector.player.position
	var heading := (Vector3(0, 90, -900) - start).normalized()
	var next := 0.0
	var index := 0
	while distance < 560.0:
		distance += 62.0 * step
		sector.player.position = start + heading * distance
		if distance >= next:
			await capture("motion-%02d" % index)
			index += 1
			next += 31.0
		await process_frame


## Frame times at four fixed poses, uncapped. On a shared GPU compare the 10th
## percentile, which is the least disturbed by other work.
func timing() -> void:
	var seconds := float(option("timing", "4"))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	for level in GameSettings.PRESET_NAMES.size():
		if not option("preset").is_empty() and level != preset:
			continue
		sector.settings.apply_preset(level)
		sector.apply_graphics(false)
		root.size = resolution
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		var report := []
		for index: int in [0, 1, 4, 5]:
			await pose(VIEWS[index][1], VIEWS[index][2], 90)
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
			var median := times[times.size() / 2]
			report.append("%s %.2f (GPU p10 %.2f, frame p10 %.2f, p95 %.2f, %d draws, %dk tris)" % [VIEWS[index][0], median, drawing[drawing.size() / 10], times[times.size() / 10], times[int(times.size() * 0.95)],
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
		print("TIMING %s %s: %s" % [tag, GameSettings.PRESET_NAMES[level], " | ".join(report)])
