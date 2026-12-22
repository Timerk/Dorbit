extends SceneTree
## Capture the exported model with the game's lighting and flight camera.
## Run rendered, with -- --interactive for an orbitable inspection window.

var stage: SubViewport
var room: Node3D
var camera: Camera3D
var display: TextureRect
var yaw := 0.55
var pitch := 0.18
var distance := 430.0
var focus := Vector3(0, 62, 0)
var dragging := false
var output := "res://art/station-review"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Station rendering requires a graphics display.")
		quit(1)
		return
	DisplayServer.window_set_title("Dorbit — Outpost 01 model review")
	DisplayServer.window_set_size(Vector2i(1000, 900))
	stage = SubViewport.new()
	stage.size = Vector2i(2560, 1440)
	stage.own_world_3d = true
	stage.msaa_3d = Viewport.MSAA_4X
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	display = TextureRect.new()
	display.texture = stage.get_texture()
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(display)
	room = Node3D.new()
	stage.add_child(room)
	var comparison := "--flight-comparison" in OS.get_cmdline_user_args()
	if not comparison:
		SectorVisuals.environment(room)
	SectorVisuals.station(room, Vector3.ZERO)
	camera = Camera3D.new()
	camera.fov = 46
	camera.far = SectorBackdrop.camera_far(0)
	room.add_child(camera)
	camera.current = true
	update_camera()
	if "--interactive" in OS.get_cmdline_user_args():
		display.gui_input.connect(orbit_input)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
	DirAccess.make_dir_recursive_absolute(output)
	if comparison:
		await measure_lods()
		await flight_comparison()
		return
	await capture("godot-hero")
	var preferences := GameSettings.new()
	preferences.shadow_quality = 3
	SectorVisuals.apply_graphics(room, preferences)
	await capture("godot-hero-shadows")
	preferences.shadow_quality = 0
	SectorVisuals.apply_graphics(room, preferences)
	yaw = PI
	pitch = .14
	update_camera()
	await capture("godot-rear")
	yaw = -.7
	pitch = -.65
	update_camera()
	await capture("godot-underside")
	focus = Vector3(0, 40, 8)
	distance = 165
	yaw = .35
	pitch = .15
	update_camera()
	await capture("godot-hangars")
	# A real flight view and slow approach into the service hangar.
	await flight_comparison()


func flight_comparison() -> void:
	display.free()
	stage.free()
	root.content_scale_size = Vector2i(2560, 1440)
	var sector := preload("res://scenes/sector.tscn").instantiate() as Sector
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	sector.apply_graphics(false)
	root.size = Vector2i(2560, 1440)
	sector.session.menu.hide()
	sector.main_menu.hide()
	sector.preflight = false
	sector.set_paused(false)
	sector.player.position = Sector.STATION_POSITION + Vector3(-150, 73, 330)
	sector.player.look_at(Sector.STATION_POSITION + Vector3(0, 61, 0))
	sector.player.camera.current = true
	await capture("godot-flight", root)
	sector.player.position = Sector.STATION_POSITION + Vector3(-192, 154, 252)
	sector.player.look_at(Sector.STATION_POSITION + Vector3(0, 60, 0))
	await capture("godot-quarter", root)
	sector.player.position = Sector.STATION_POSITION + Vector3(0, 0, 50)
	sector.player.look_at(Sector.STATION_POSITION)
	sector.player.velocity = Vector3.ZERO
	for frame in range(85):
		sector.player.fly_command(1.0 / 60.0, Vector3.FORWARD, false)
		await physics_frame
	sector.player.velocity = Vector3.ZERO
	var final_distance := sector.player.position.distance_to(Sector.STATION_POSITION)
	if final_distance >= 16.0 or not sector.repair_blocker().is_empty():
		push_error("Rendered hangar approach did not reach station services.")
		quit(1)
		return
	await capture("godot-dock", root)
	sector.player.position = Sector.STATION_POSITION + Vector3(-150, 73, 330)
	sector.player.look_at(Sector.STATION_POSITION + Vector3(0, 61, 0))
	var sun := sector.get_node("Sun") as DirectionalLight3D
	var world := sector.get_node("WorldEnvironment") as WorldEnvironment
	var original_sun := sun.light_energy
	var original_ambient := world.environment.ambient_light_energy
	sun.light_energy = 0.045
	world.environment.ambient_light_energy = 0.1
	await capture("godot-night", root)
	if "--collision-overlay" in OS.get_cmdline_user_args():
		sun.light_energy = original_sun
		world.environment.ambient_light_energy = original_ambient
		sector.hud.hide()
		sector.player.hide()
		var review_camera := Camera3D.new()
		review_camera.fov = 46.0
		sector.add_child(review_camera)
		review_camera.position = Sector.STATION_POSITION + Vector3(-211, 175, 289)
		review_camera.look_at(Sector.STATION_POSITION + Vector3(0, 64, 0))
		review_camera.make_current()
		show_collision_envelope(sector)
		await capture("godot-collision-envelope", root)
	print("Rendered station flight and service approach (%.1f m from the service point)." %
		final_distance)
	quit()


func show_collision_envelope(sector: Sector) -> void:
	var lines := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.27, 0.93, 1.0, 0.65)
	material.no_depth_test = true
	lines.surface_begin(Mesh.PRIMITIVE_LINES, material)
	var station := sector.get_node("Outpost01")
	for collider: CollisionShape3D in station.find_children("*", "CollisionShape3D", true, false):
		var half_size := (collider.shape as BoxShape3D).size * 0.5
		for corner in range(8):
			var start := Vector3(1 if corner & 1 else -1, 1 if corner & 2 else -1,
				1 if corner & 4 else -1) * half_size
			for axis in range(3):
				if (corner & (1 << axis)) == 0:
					var end := start
					end[axis] = half_size[axis]
					lines.surface_add_vertex(collider.to_global(start))
					lines.surface_add_vertex(collider.to_global(end))
	lines.surface_end()
	var instance := MeshInstance3D.new()
	instance.mesh = lines
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sector.add_child(instance)


func update_camera() -> void:
	camera.position = focus + Vector3(sin(yaw)*cos(pitch), sin(pitch), cos(yaw)*cos(pitch))*distance
	camera.look_at(focus)


func measure_lods() -> void:
	for meters in [430.0, 1000.0, 2600.0]:
		distance = meters
		update_camera()
		var counts: Array[int] = []
		for threshold in [1.0, 0.0]:
			stage.mesh_lod_threshold = threshold
			for frame in range(3):
				await RenderingServer.frame_post_draw
			counts.append(stage.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
		print("Station at %d m: %d rendered primitives with LOD, %d forced full detail." %
			[meters, counts[0], counts[1]])
	stage.mesh_lod_threshold = 1.0


func orbit_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance * (.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 85, 900)
	if event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * .007
		pitch = clampf(pitch + event.relative.y * .007, -1.4, 1.4)
	update_camera()


func capture(label: String, viewport: Viewport = null) -> void:
	if viewport == null:
		viewport = stage
	var sector := current_scene as Sector
	for frame in range(32):
		# Desktop focus can change while a scripted review is running.
		if is_instance_valid(sector) and sector.paused:
			sector.set_paused(false)
		await process_frame
	await RenderingServer.frame_post_draw
	var error := viewport.get_texture().get_image().save_png(output.path_join(label + ".png"))
	if error != OK:
		push_error("Could not save station view: " + label)
		quit(1)
