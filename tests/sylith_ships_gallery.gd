extends SceneTree
## Renders the Sylith ships in the M7 arena's own light, and measures a fight there.
## Usage: tools/dev.ps1 background --script res://tests/sylith_ships_gallery.gd
##   -- [--tag=name] [--kinds=Wisp,Ascendant] [--views=perspective,front] [--fight] [--preview] [--bench]
##   [--preset=ultra] [--size=2560x1440]

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation/sylith-ships"
const MAP: int = 6
# Viewing direction from the hull. Models point along -Z.
const VIEWS := {
	"perspective": Vector3(-0.62, 0.62, -0.92), "front": Vector3(0, 0.02, -1), "rear": Vector3(0, 0.02, 1),
	"side": Vector3(-1, 0.02, 0), "top": Vector3(0, 1, 0.02), "underside": Vector3(0, -1, 0.02),
	"rear-quarter": Vector3(0.6, 0.35, 0.95), "low": Vector3(0.7, -0.5, -0.8), "close": Vector3(-0.75, 0.25, -1),
}
const FIGHTS := {
	"swarm": {"Wisp": 14}, "wave": {"Wisp": 8, "Veilcaster": 4}, "boss": {"Ascendant": 1, "Wisp": 6, "Veilcaster": 2},
}

var sector: Sector
var tag := "current"
var kinds: Array = ["Wisp", "Veilcaster", "Ascendant"]
var views: Array = VIEWS.keys()
var preset := "ultra"
var resolution := Vector2i(2560, 1440)
var camera: Camera3D
var lit := false


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		if argument.begins_with("--tag="):
			tag = value
		elif argument.begins_with("--kinds="):
			kinds = value.split(",", false)
		elif argument.begins_with("--views="):
			views = value.split(",", false)
		elif argument.begins_with("--preset="):
			preset = value
		elif argument.begins_with("--size="):
			resolution = Vector2i(int(value.get_slice("x", 0)), int(value.get_slice("x", 1)))
		elif argument == "--lit":
			lit = true
	run.call_deferred()


func _process(_delta: float) -> bool:
	if is_instance_valid(sector):
		sector.set_paused(false)
	return false


func frames(count: int) -> void:
	for index in count:
		await process_frame


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var path := OUTPUT.path_join("%s-%s.png" % [tag, label])
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Could not save " + path)
		quit(1)


func stage(kind: String, place: Vector3, face: Vector3, index: int = 0) -> Alien:
	var found := 0
	for enemy: Alien in sector.map_rosters[MAP].values():
		if enemy.kind != kind:
			continue
		if found == index:
			enemy.set_physics_process(false)
			enemy.alive = true
			enemy.visible = true
			enemy.global_position = place
			if not place.is_equal_approx(face):
				enemy.look_at(face)
			return enemy
		found += 1
	return null


func clear() -> void:
	for enemy: Alien in sector.map_rosters[MAP].values():
		enemy.visible = false
		enemy.alive = false


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The Sylith gallery requires a rendered window")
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
	sector.settings.apply_preset(maxi(GameSettings.PRESET_NAMES.find(preset.capitalize()), 0))
	sector.apply_graphics(false)
	root.size = resolution
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.hud.visible = false
	await frames(30)
	sector.player.map_id = MAP
	sector.activate_map(MAP)
	await frames(30)
	clear()
	var args := OS.get_cmdline_user_args()
	if "--bench" in args:
		await bench()
	elif "--preview" in args:
		await previews()
	elif "--fight" in args:
		await fights()
	else:
		await portraits()
	sector.queue_free()
	await process_frame
	quit(0)


## The interface's own preview, side by side.
func previews() -> void:
	var row := HBoxContainer.new()
	row.size = Vector2(1500, 500)
	var layer := CanvasLayer.new()
	layer.layer = 100
	sector.add_child(layer)
	layer.add_child(row)
	for kind: String in kinds:
		var preview := ContractPreview.new()
		preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(preview)
		preview.show_kind(kind)
	await frames(20)
	await capture("preview")
	layer.free()


func portraits() -> void:
	camera = Camera3D.new()
	camera.fov = 32.0
	camera.far = SectorBackdrop.camera_far(MAP)
	sector.add_child(camera)
	camera.attributes = sector.player.camera.attributes
	camera.make_current()
	var center := SectorMaps.origin(MAP) + Vector3(0, 40, 60)
	sector.player.visible = false
	for kind: String in kinds:
		var enemy := stage(kind, center, center + Vector3.FORWARD * 100.0)
		var size := SectorVisuals.destruction_size(enemy)
		camera.near = size * 0.05
		for view: String in views:
			var direction := (VIEWS[view] as Vector3).normalized()
			var distance := size * (1.05 if view != "close" else 0.42) / tan(deg_to_rad(camera.fov * 0.5)) * 0.5
			camera.global_position = center + direction * distance
			camera.look_at(center, Vector3.UP if absf(direction.y) < 0.9 else Vector3.BACK)
			await frames(14)
			await capture("%s-%s" % [kind.to_lower(), view])
		clear()


## Formation in front of the chase camera, as wave spawns arrive.
func muster(fight: String) -> Array[Alien]:
	var origin := SectorMaps.origin(MAP)
	var player := sector.player
	player.visible = true
	player.global_position = origin + Vector3(0, 10, 40)
	player.velocity = Vector3.ZERO
	# The pulsar's light comes from behind the default heading.
	player.look_at(origin + (Vector3(-60, 0, 480) if lit else Vector3(60, 0, -400)))
	var fleet: Array[Alien] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var frame := player.global_basis
	for kind: String in FIGHTS[fight]:
		for index: int in FIGHTS[fight][kind]:
			var range_m: float = {"Wisp": rng.randf_range(38.0, 120.0), "Veilcaster": rng.randf_range(70.0, 130.0), "Ascendant": 210.0}[kind]
			var side := rng.randf_range(-0.5, 0.5) if kind != "Ascendant" else 0.16
			var up := rng.randf_range(-0.22, 0.26) if kind != "Ascendant" else 0.05
			var place := player.global_position + frame * (Vector3(side, up, -1.0).normalized() * range_m)
			var enemy := stage(kind, place, player.global_position + frame.x * rng.randf_range(-60, 60), index)
			if enemy != null:
				fleet.append(enemy)
	return fleet


func fights() -> void:
	for fight: String in FIGHTS:
		var fleet := muster(fight)
		await frames(30)
		await capture("fight-" + fight)
		for index in 3:
			var enemy := fleet[index % fleet.size()]
			SectorVisuals.laser(sector, sector.player.global_position - sector.player.global_basis.z * 2.0, enemy.global_position, false)
			enemy.present_impact(true, index == 1)
			var shooter := fleet[(index + 1) % fleet.size()]
			SectorVisuals.laser(sector, shooter.global_position - shooter.global_basis.z * 3.0, sector.player.global_position, true)
		await frames(3)
		await capture("fight-%s-fire" % fight)
		var victim := fleet[0]
		SectorVisuals.explosion(sector, victim.global_position, SectorVisuals.destruction_size(victim), victim)
		victim.visible = false
		await frames(14)
		await capture("fight-%s-kill" % fight)
		clear()
		await frames(60)


func bench() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	print("SYLITH_BENCH %s %s %s %s" % [GameSettings.active_renderer(), RenderingServer.get_video_adapter_name(), root.size, preset])
	for fight: String in ["empty"] + FIGHTS.keys():
		if fight != "empty":
			muster(fight)
		await frames(120)
		var spans: Array[float] = []
		var gpu := 0.0
		var cpu := 0.0
		var last := Time.get_ticks_usec()
		while spans.size() < 600:
			await process_frame
			var now := Time.get_ticks_usec()
			spans.append((now - last) / 1000.0)
			last = now
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
		var drawn := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var memory := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0
		spans.sort()
		print("SYLITH_BENCH %s average=%.2f p95=%.2f gpu=%.2f cpu=%.2f ms primitives=%d draws=%d textures=%.0f MB" % [fight,
			spans.reduce(func(a: float, b: float) -> float: return a + b) / spans.size(), spans[int(spans.size() * 0.95)],
			gpu / spans.size(), cpu / spans.size(), drawn, calls, memory])
		clear()
