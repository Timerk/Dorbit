extends SceneTree
## Render one connected map from matched player-scale cameras for art review.
## One map per process, so maps can be captured side by side:
## python tools/background.py --temporary-profile GODOT --path . --audio-driver Dummy
##   --script res://tests/map_art_review.gd -- --map=2 --art-output=DIR
## Options: --hud keeps the HUD; --views=arrival-1,centre-planet limits the set;
## --preset=low|medium|high|ultra; --rendering-method gl_compatibility before --script.
## PowerShell drops the bare --; call tools/background.py directly to pass options.

var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))
var sector: Sector
var output := "res://build/validation/map-review"
var wanted: PackedStringArray = []


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func run() -> void:
	var map := 1
	var hud := false
	var preset := "ultra"
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--map="):
			map = int(argument.trim_prefix("--map=")) - 1
		elif argument.begins_with("--art-output="):
			output = argument.trim_prefix("--art-output=")
		elif argument.begins_with("--views="):
			wanted = argument.trim_prefix("--views=").split(",")
		elif argument.begins_with("--preset="):
			preset = argument.trim_prefix("--preset=")
		elif argument == "--hud":
			hud = true
	if not map in SectorMaps.network_maps():
		push_error("--map takes a connected map number, 1 to 4")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(output)
	var size := Vector2i(1600, 900)
	root.content_scale_size = size
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	sector.settings.apply_preset(GameSettings.PRESET_NAMES.find(preset.capitalize()))
	sector.apply_graphics(false)
	root.size = size
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.player.map_id = map
	sector.activate_map(map)
	sector.hud.visible = hud
	await frames(30)
	print("Map review: M%d, %s, %s" % [map + 1, GameSettings.active_renderer(), preset])
	var origin := SectorMaps.origin(map)
	# Every map is judged from the same moments: entering through each gate,
	# mid-field towards each gate, then the centre in four directions and from above.
	for source: int in SectorMaps.GATES[map]:
		var gate := SectorMaps.gate_point(map, source)
		await capture("arrival-%d" % (source + 1), map, SectorMaps.arrival(map, source, 2), origin)
		await capture("outbound-%d" % (source + 1), map, origin + gate * 0.35, origin + gate)
	await capture("centre-planet", map, origin + Vector3(0, 40, 0), origin + SectorBackdrop.THEMES[map]["planet"])
	await capture("centre-north", map, origin, origin + Vector3(0, 0, -1000))
	await capture("centre-south", map, origin, origin + Vector3(0, 0, 1000))
	await capture("centre-west", map, origin, origin + Vector3(-1000, 0, 0))
	await capture("centre-east", map, origin, origin + Vector3(1000, 0, 0))
	await capture("high", map, origin + Vector3(200, 700, 700), origin)
	quit()


func frames(count: int) -> void:
	for index in range(count):
		await process_frame


func capture(label: String, map: int, position: Vector3, focus: Vector3) -> void:
	if not wanted.is_empty() and not label in wanted:
		return
	sector.set_paused(false)
	sector.player.position = position
	sector.player.velocity = Vector3.ZERO
	sector.player.look_at(focus)
	await frames(20)
	await RenderingServer.frame_post_draw
	var path := output.path_join("m%d-%s.png" % [map + 1, label])
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save map review capture: " + path)
		quit(1)
