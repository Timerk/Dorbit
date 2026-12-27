extends "res://tests/encounter_test.gd"
## Captures the sector plates in assets/ui/maps/plates that the menus and maps
## show. The subject sits right of centre, leaving the left for a title.
## Rendered runs only: --script res://tests/sector_plates.gd -- [--only=1,3]
## Writes build/validation/plates/<code>.webp; copy approved ones to the assets.

const OUTPUT := "res://build/validation/plates"
## Camera position and look target relative to each sector's origin, and the
## field of view.
const VIEWS := {
	0: [Vector3(260, 70, 420), Vector3(-75, 62, 0), 55],
	1: [Vector3(820, 60, 640), Vector3(-330, 130, -400), 55],
	2: [Vector3(900, 60, 700), Vector3(-330, 130, -400), 50],
	3: [Vector3(620, 160, -260), Vector3(-200, 80, -130), 46],
	4: [Vector3(900, 60, 700), Vector3(-330, 190, -400), 55],
	5: [Vector3(0, 260, 1100), Vector3(0, 175, 0), 52],
	SectorMaps.LAST_LIGHT: [Vector3(900, 60, 700), Vector3(-170, 80, -480), 55],
	6: [Vector3(260, 70, 420), Vector3(0, 90, 0), 55],
}


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Sector plates require a rendered window")
		quit(1)
		return
	var only: PackedStringArray = []
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.get_slice("=", 1).split(",")
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	root.size = Vector2i(1920, 1080)
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.show_performance = false
	sector.main_menu.hide()
	sector.session.menu.hide()
	(sector.hud.get_parent() as CanvasLayer).hide()
	var camera := Camera3D.new()
	camera.far = 60000
	sector.add_child(camera)
	for map: int in SectorMaps.MAPS:
		if not only.is_empty() and not str(map) in only:
			continue
		sector.set_paused(false)
		sector.player.map_id = map
		sector.activate_map(map)
		for enemy: Alien in sector.aliens.values():
			enemy.set_physics_process(false)
			enemy.hide()
		sector.player.position = SectorMaps.origin(map) + Vector3(0, -900, 0)
		sector.player.hide()
		camera.position = SectorMaps.origin(map) + VIEWS[map][0]
		camera.look_at(SectorMaps.origin(map) + VIEWS[map][1])
		camera.fov = VIEWS[map][2]
		camera.current = true
		for frame in 60:
			await process_frame
		for sign: Label3D in sector.find_children("*", "Label3D", true, false):
			sign.hide()
		await process_frame
		await RenderingServer.frame_post_draw
		var plate := root.get_texture().get_image()
		plate.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
		plate.save_webp(OUTPUT.path_join(SectorMaps.code(map).to_lower() + ".webp"), true, 0.9)
	quit(0)
