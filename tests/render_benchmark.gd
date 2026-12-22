extends SceneTree
## Rendered flight benchmark for each graphics preset on the running renderer.
## Usage: godot --path . [--rendering-method forward_plus|gl_compatibility]
##   --script res://tests/render_benchmark.gd -- [--bench-size=1600x900] [--bench-seconds=8] [--bench-pixels=2560x1440]
## Writes build/validation/render-benchmark-<renderer>.json. Requires a window;
## run with VSync off and no --max-fps so frame times are not capped.
## --bench-pixels renders the 3D view at that resolution inside a smaller window
## (3D render scale above 100%), for displays smaller than the target.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation"

var sector: Sector


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func _process(_delta: float) -> bool:
	if is_instance_valid(sector):
		sector.set_paused(false)
	return false


func frames(count: int) -> void:
	for index in count:
		await process_frame


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Render benchmark requires a rendered window")
		quit(1)
		return
	var size := Vector2i(1600, 900)
	var seconds := 8.0
	var pixels := Vector2i.ZERO
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--bench-size="):
			var parts := argument.get_slice("=", 1).split("x")
			size = Vector2i(int(parts[0]), int(parts[1]))
		elif argument.begins_with("--bench-pixels="):
			var parts := argument.get_slice("=", 1).split("x")
			pixels = Vector2i(int(parts[0]), int(parts[1]))
		elif argument.begins_with("--bench-seconds="):
			seconds = float(argument.get_slice("=", 1))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_size(size)
	root.size = size
	Engine.max_fps = 0
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	sector.settings.resolution = size
	sector.session.menu.hide()
	if is_instance_valid(sector.main_menu):
		sector.main_menu.hide()
	sector.preflight = false
	await frames(30)
	# The sector's setup applies the saved window size over the requested one.
	if root.size != size:
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_size(size)
		await frames(10)
	if root.size != size:
		print("The window stayed at %dx%d; use --bench-pixels for a larger 3D view." % [root.size.x, root.size.y])
	var scale := float(pixels.x) / root.size.x if pixels != Vector2i.ZERO else 1.0
	var results := {"renderer": GameSettings.active_renderer(), "driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name(), "window": "%dx%d" % [root.size.x, root.size.y],
		"processor": OS.get_processor_name(), "rendered_3d": "%dx%d" % [roundi(root.size.x * scale), roundi(root.size.y * scale)], "presets": {}}
	print("Benchmark: %s on %s at %s" % [results.renderer, results.adapter, results.rendered_3d])
	for index in range(-1, GameSettings.PRESETS.size()):
		var name := "Default"
		sector.settings = GameSettings.new()
		sector.settings.resolution = size
		if index >= 0:
			sector.settings.apply_preset(index)
			name = GameSettings.PRESET_NAMES[index]
		if scale > 1.0:
			sector.settings.temporal_aa = mini(sector.settings.temporal_aa, 1)
		sector.apply_graphics(false)
		if scale > 1.0:
			root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			root.scaling_3d_scale = scale
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		results.presets[name] = await measure(seconds)
		print("%s: %s" % [name, JSON.stringify(results.presets[name])])
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var file := FileAccess.open(OUTPUT.path_join("render-benchmark-%s.json" % results.renderer), FileAccess.WRITE)
	file.store_string(JSON.stringify(results, "  "))
	file.close()
	sector.queue_free()
	await process_frame
	quit(0)


## Flies a fixed loop past the station, rock field and an alien fight with lasers.
func measure(seconds: float) -> Dictionary:
	var enemy := sector.alien
	enemy.set_physics_process(false)
	var intervals: Array[float] = []
	var start := Time.get_ticks_usec()
	var previous := start
	# First use of a preset compiles its pipelines; wait for 30 steady frames.
	var steady := 0
	var waited := Time.get_ticks_msec()
	while steady < 30 and Time.get_ticks_msec() - waited < 90000:
		var before := Time.get_ticks_usec()
		await process_frame
		steady = steady + 1 if Time.get_ticks_usec() - before < 100000 else 0
	start = Time.get_ticks_usec()
	previous = start
	var warmup := 1.0
	var elapsed := 0.0
	var next_shot := 0.0
	while elapsed < seconds + warmup:
		var t := elapsed / (seconds + warmup)
		var angle := t * TAU
		var center := Sector.STATION_POSITION + Vector3(0, 40, 0)
		sector.player.position = center + Vector3(cos(angle) * 160.0, 20.0 + sin(angle * 2.0) * 30.0, sin(angle) * 160.0)
		sector.player.velocity = Vector3.ZERO
		sector.player.look_at(center.lerp(Vector3(0, 0, -250), 0.5 + 0.5 * sin(angle)))
		sector.player.boosting = true
		enemy.position = sector.player.position - sector.player.global_basis.z * 30.0 + Vector3(4, 2, 0)
		if elapsed >= next_shot:
			SectorVisuals.laser(sector, sector.player.position + Vector3(0, -0.4, -2), enemy.position, false)
			SectorVisuals.laser(sector, enemy.position, sector.player.position, true)
			if fmod(next_shot, 2.0) < 0.25:
				SectorVisuals.explosion(sector, enemy.position + Vector3(10, 0, 0), 10.0)
			next_shot += 0.25
		await process_frame
		var now := Time.get_ticks_usec()
		elapsed = (now - start) / 1000000.0
		if elapsed > warmup:
			intervals.append((now - previous) / 1000.0)
		previous = now
	sector.player.boosting = false
	intervals.sort()
	var total := 0.0
	for value in intervals:
		total += value
	var mean := total / intervals.size()
	return {"frames": intervals.size(), "avg_fps": snappedf(1000.0 / mean, 0.1),
		"mean_ms": snappedf(mean, 0.01), "p95_ms": snappedf(intervals[int(intervals.size() * 0.95)], 0.01),
		"p99_ms": snappedf(intervals[int(intervals.size() * 0.99)], 0.01), "max_ms": snappedf(intervals[-1], 0.01)}
