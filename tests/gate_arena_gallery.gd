extends SceneTree
## Renders the three gate arenas from flight for visual review.
## Usage: tools/dev.ps1 background --script res://tests/gate_arena_gallery.gd
##   -- [--tag=name] [--map=4|5|6] [--preset=low|medium|high|ultra] [--size=2560x1440]
##   [--clocks=0,3,6] (landmark only, at those seconds) [--hud]

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation/gate-arenas"

var sector: Sector
var tag := "current"
var maps: Array[int] = [4, 5, 6]
var preset := 3
var resolution := Vector2i(1920, 1080)
var clocks := PackedFloat64Array()
var show_hud := false


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		if argument.begins_with("--tag="):
			tag = value
		elif argument.begins_with("--clocks="):
			clocks = value.split_floats(",")
		elif argument == "--hud":
			show_hud = true
		elif argument.begins_with("--map="):
			maps = [int(value)]
		elif argument.begins_with("--preset="):
			preset = maxi(GameSettings.PRESET_NAMES.find(value.capitalize()), 0)
		elif argument.begins_with("--size="):
			resolution = Vector2i(int(value.get_slice("x", 0)), int(value.get_slice("x", 1)))
	run.call_deferred()


func _process(_delta: float) -> bool:
	if is_instance_valid(sector):
		sector.set_paused(false)
	return false


func capture(label: String, position: Vector3, focus: Vector3, wait: int = 14) -> void:
	var origin := SectorMaps.origin(sector.map_id)
	sector.player.position = origin + position
	sector.player.velocity = Vector3.ZERO
	sector.player.look_at(origin + focus)
	for index in wait:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := OUTPUT.path_join("%s-m%d-%s.png" % [tag, sector.map_id + 1, label])
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Could not save " + path)
		quit(1)


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The arena gallery requires a rendered window")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	root.content_scale_size = resolution
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	sector.settings.apply_preset(preset)
	sector.apply_graphics(false)
	root.size = resolution
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.hud.visible = show_hud
	for index in 30:
		await process_frame
	for map in maps:
		sector.player.map_id = map
		var started := Time.get_ticks_msec()
		sector.activate_map(map)
		print("Map %d built in %d ms" % [map + 1, Time.get_ticks_msec() - started])
		var landmark := SectorBackdrop.THEMES[map]["planet"] as Vector3
		var arrival := SectorMaps.arrival(map, 0) - SectorMaps.origin(map)
		if not clocks.is_empty():
			for seconds in clocks:
				for drift: Node in sector.find_children("*Drift", "Node3D", true, false):
					if drift is ArenaScenery.Drift:
						(drift as ArenaScenery.Drift).clock = seconds
				await capture("clock-%05.1f" % seconds, Vector3(0, 10, 40), landmark, 6)
			continue
		await capture("arrival", arrival, Vector3(0, 0, -400), 40)
		await capture("landmark", Vector3(0, 10, 40), landmark)
		await capture("boundary", landmark.normalized() * 1050.0, landmark)
		await capture("flank", Vector3(500, -120, 200), landmark.lerp(Vector3(2400, 200, -2600), 0.45))
		await capture("reverse", Vector3(0, 0, -200), Vector3(300, 60, 2400))
		await pose_fight(map, landmark)
	sector.queue_free()
	await process_frame
	quit(0)


## A boss and its escort between the pilot and the landmark.
func pose_fight(map: int, landmark: Vector3) -> void:
	var origin := SectorMaps.origin(map)
	var ahead := landmark.normalized()
	var right := ahead.cross(Vector3.UP).normalized()
	var shown := 0
	var fleet := sector.map_rosters[map].values() as Array
	fleet.reverse()
	for enemy: Alien in fleet:
		if shown >= 6:
			break
		enemy.set_physics_process(false)
		enemy.alive = true
		enemy.visible = true
		var place := ahead * (230.0 if shown == 0 else 110.0 + shown * 16.0)
		place += right * [70, -38, 24, -80, 52, -12][shown] + Vector3.UP * [-8, 10, -14, 24, 20, -26][shown]
		enemy.position = origin + place
		enemy.look_at(origin)
		shown += 1
	await capture("fight", Vector3.ZERO, landmark * 0.7 + Vector3(500, -250, 0), 20)
	for enemy: Alien in fleet:
		enemy.visible = false
		enemy.alive = false
