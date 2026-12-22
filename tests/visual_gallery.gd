extends SceneTree
## Rendered in-flight gallery for visual review; writes PNGs to build/validation/gallery.
## Usage: godot --path . [--rendering-method forward_plus|gl_compatibility] --script res://tests/visual_gallery.gd
##   -- [--gallery-tag=name] [--gallery-max] [--gallery-preset=low|medium|high|ultra]
##   [--gallery-environment | --gallery-station] [--gallery-size=2560x1440 | --gallery-outpost | --gallery-outpost-4k]

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation/gallery"

var sector: Sector
var tag := "current"
var frame_delta: float = 1.0 / 60.0
var resolution := Vector2i(1600, 900)
var outpost_review := false
var preset := -1
var station_review := false


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	var args := OS.get_cmdline_user_args()
	for argument in args:
		if argument.begins_with("--gallery-size="):
			var parts := argument.get_slice("=", 1).split("x")
			if "--gallery-outpost" in args or "--gallery-outpost-4k" in args:
				push_error("Outpost reviews have a fixed resolution. Omit --gallery-size.")
				quit(1)
				return
			if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or int(parts[0]) <= 0 or int(parts[1]) <= 0:
				push_error("Expected --gallery-size=WIDTHxHEIGHT")
				quit(1)
				return
			resolution = Vector2i(int(parts[0]), int(parts[1]))
		if argument.begins_with("--gallery-preset="):
			preset = GameSettings.PRESET_NAMES.find(argument.get_slice("=", 1).capitalize())
			if preset < 0:
				push_error("Unknown gallery preset: " + argument)
				quit(1)
				return
		if argument.begins_with("--gallery-tag="):
			tag = argument.get_slice("=", 1)
		if argument == "--gallery-station":
			station_review = true
		if argument == "--gallery-outpost":
			outpost_review = true
			resolution = Vector2i(2560, 1440)
		if argument == "--gallery-outpost-4k":
			outpost_review = true
			resolution = Vector2i(3840, 2160)
	run.call_deferred()


func _process(delta: float) -> bool:
	frame_delta = delta
	if is_instance_valid(sector):
		sector.set_paused(false)
	return false


func frames(count: int) -> void:
	for index in range(count):
		await process_frame


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	if root.disable_3d or sector.preflight:
		push_error("Flight view is unavailable for capture")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var frame := root.get_texture().get_image()
	if frame.get_size() != resolution:
		push_error("Expected %s for %s but captured %s" % [resolution, label, frame.get_size()])
		quit(1)
		return
	if frame.save_png(OUTPUT.path_join("%s-%s.png" % [tag, label])) != OK:
		push_error("Could not save gallery frame %s" % label)
		quit(1)


func pose(position: Vector3, look: Vector3) -> void:
	sector.player.position = position
	sector.player.velocity = Vector3.ZERO
	sector.player.look_at(look)
	await frames(12)


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Visual gallery requires a rendered window")
		quit(1)
		return
	root.content_scale_size = resolution
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	if "--gallery-max" in OS.get_cmdline_user_args():
		sector.settings.bloom = true
		sector.settings.ssao = true
		sector.settings.shadow_quality = 3
	if preset >= 0:
		sector.settings.apply_preset(preset)
	print("Gallery renderer: %s, preset %d" % [GameSettings.active_renderer(), sector.settings.preset_index()])
	sector.apply_graphics(false)
	root.size = resolution
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.hud.hide()
	await frames(30)
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
	if outpost_review:
		await capture_outpost()
		return
	# Station departure, facing the outpost.
	await pose(Sector.STATION_POSITION + Vector3(60, 25, 90), Sector.STATION_POSITION + Vector3(0, 60, 0))
	await capture("01-station")
	if station_review:
		var center := Sector.STATION_POSITION + Vector3(0, 58, 0)
		await pose(center + Vector3(245, 42, 315), center)
		await capture("station-silhouette")
		await pose(center + Vector3(500, 60, 720), center)
		await capture("station-long-range")
		sector.queue_free()
		await process_frame
		quit(0)
		return
	# Looking out across the asteroid field and the backdrop.
	var rock := sector.get_node("Asteroid4") as Node3D
	await pose(rock.position + Vector3(30, 12, 60), rock.position)
	await capture("02-asteroid")
	await pose(Vector3(0, 10, 40), Vector3(0, 0, -400))
	await capture("03-field")
	await pose(Vector3(0, 10, 40), Vector3(400, 30, 200))
	await capture("04-backdrop")
	await pose(Vector3(-300, 60, 300), Vector3(600, -40, -700))
	await capture("04a-clouds")
	var sun_direction := (sector.get_node("Sun") as DirectionalLight3D).basis.z
	await pose(Vector3(0, 10, 40), Vector3(0, 10, 40) + sun_direction * 100.0 + Vector3(0, -30, 0))
	await capture("04b-sun")
	if "--gallery-environment" in OS.get_cmdline_user_args():
		await capture_environments()
		return
	# Cruise and boost through the field so dust streaks show motion.
	for speed: float in [41.0, 78.0]:
		await pose(Vector3(120, 40, 160), Vector3(120, 40, -400))
		for index in range(30):
			await process_frame
			sector.player.position += Vector3(0, 0, -speed) * frame_delta
		await capture("04c-flight-%d" % speed)
	# Alien close-up and lasers.
	var enemy := sector.alien
	await pose(Vector3(200, 100, 50), Vector3(214, 102, 18))
	enemy.position = Vector3(214, 102, 18)
	enemy.look_at(sector.player.position)
	await frames(8)
	await capture("05-alien")
	sector.player.boosting = true
	for index in range(4):
		SectorVisuals.laser(sector, sector.player.position + Vector3(0, -0.4, -2), enemy.position, false)
		await frames(3)
	SectorVisuals.laser(sector, enemy.position, sector.player.position, true)
	SectorVisuals.impact(enemy, enemy.position, false, true)
	await frames(2)
	await capture("06-combat")
	await frames(30)
	SectorVisuals.explosion(sector, enemy.position, 12.0)
	await create_timer(0.15).timeout
	await capture("07-explosion")
	await create_timer(0.35).timeout
	await capture("08-explosion-late")
	sector.player.boosting = false
	sector.queue_free()
	await process_frame
	quit(0)


func capture_environments() -> void:
	var rock := sector.get_node("Asteroid4") as Node3D
	await pose(rock.position + Vector3(12, 5, 25), rock.position)
	await capture("hero-rock")
	await pose(Vector3(185, 140, -380), SectorBackdrop.THEMES[0]["planet"] as Vector3)
	await capture("colony-limb")
	for map: int in SectorMaps.MAPS:
		sector.player.map_id = map
		sector.activate_map(map)
		var origin := SectorMaps.origin(map)
		var position := origin + Vector3(0, 10, 40)
		var planet := SectorBackdrop.THEMES[map]["planet"] as Vector3
		await pose(position, origin + planet)
		await capture("map-%d" % (map + 1))
	sector.player.map_id = 2
	sector.activate_map(2)
	var origin := SectorMaps.origin(2)
	await pose(origin + Vector3(100, 30, 30), origin + Vector3(1550, 160, -2300))
	await capture("wreck")
	await pose(origin + Vector3(610, 105, -810), origin + Vector3(2200, 445, -2240))
	await capture("freighter-detail")
	sector.queue_free()
	await process_frame
	quit(0)


func capture_outpost() -> void:
	var backdrop := sector.get_node("DistantScenery")
	var planet := backdrop.get_node("ColonyPlanet") as MeshInstance3D
	var gantry := backdrop.get_node("SupplyStaging") as Node3D
	await pose(Sector.SPAWN_POSITION, Sector.SPAWN_POSITION + Vector3.FORWARD)
	await capture("spawn")
	await pose(Vector3(900, 90, 460), Vector3(-700, 410, -3400))
	await capture("outpost")
	await pose(Vector3(185, 140, -380), planet.position)
	sector.player.camera.look_at(planet.global_position)
	await capture("colony")
	var finish := planet.material_override as ShaderMaterial
	finish.set_shader_parameter("settlement_amount", 0.0)
	await frames(2)
	await capture("colony-lights-off")
	finish.set_shader_parameter("settlement_amount", 1.0)
	await pose(Vector3(825, -60, -835), gantry.position + Vector3(0, 20, 0))
	await capture("gantry")
	sector.queue_free()
	await process_frame
	quit(0)
