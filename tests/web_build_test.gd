extends SceneTree
## Browser build contract: the web feature forces offline play, the Web preset
## matches the Pages deployment, the browser build offers no networking, the
## export reducer shrinks model data once, and the page compiles shaders up front.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Reducer := preload("res://tools/web_export/web_export_reducer.gd")

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func run() -> void:
	check(Sector.starts_offline(PackedStringArray(), true), "The web build starts offline without command-line arguments")
	check(Sector.starts_offline(PackedStringArray(["--offline"]), false), "Desktop --offline still starts offline")
	check(not Sector.starts_offline(PackedStringArray(["--server"]), false), "Desktop clients without --offline stay online")
	check_preset()
	check_shell()
	check_reducer()
	check_no_area_lights()
	await check_networking()
	await check_flight_view_warmup()
	await check_desktop_preset_sweep()
	print("Web build: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check_preset() -> void:
	var presets := ConfigFile.new()
	check(presets.load("res://export_presets.cfg") == OK, "Export presets load")
	var section := ""
	for candidate in presets.get_sections():
		if presets.get_value(candidate, "name", "") == "Web":
			section = candidate
	check(not section.is_empty(), "A preset named Web exists")
	if section.is_empty():
		return
	var options := section + ".options"
	check(presets.get_value(section, "platform") == "Web", "Web preset targets the Web platform")
	check(presets.get_value(section, "export_path") == "build/web/index.html", "Web preset exports to build/web/index.html")
	# GitHub Pages cannot send the COOP/COEP headers that threaded builds need.
	check(presets.get_value(options, "variant/thread_support") == false, "Web preset disables threads")
	check(presets.get_value(options, "custom_template/release") == ".tools/templates/web_nothreads_release.zip", "Web preset uses the no-threads release template")
	check(presets.get_value(options, "custom_template/debug") == ".tools/templates/web_nothreads_debug.zip", "Web preset uses the no-threads debug template")
	var excluded := (presets.get_value(section, "exclude_filter", "") as String).split(",")
	for pattern in ["tests/*", "tools/*", "*.md"]:
		check(pattern in excluded, "Web preset excludes " + pattern)
	var starter := "assets/ships/%s.glb" % ShipCatalog.canonical(Equipment.starter()["ships"]["starter"])
	check(FileAccess.file_exists("res://" + starter), "The offline starter hull exists")
	check(not starter in excluded, "The offline starter hull stays in the web pack")
	for sheet: String in SurfaceKit.PLATES.values():
		check(SurfaceKit.FOLDER.trim_prefix("res://") + sheet in excluded and FileAccess.file_exists(SurfaceKit.FOLDER + "web/" + sheet),
			"The browser ships only the half-size " + sheet)
		for other in presets.get_sections():
			if presets.get_value(other, "dedicated_server", false):
				check((presets.get_value(other, "customized_files", {}) as Dictionary).get(SurfaceKit.FOLDER + sheet) == "remove",
					"Servers ship no " + sheet)
	var sample := ShaderMaterial.new()
	SurfaceKit.apply(sample, true)
	var plates := sample.get_shader_parameter("kit_normals") as TextureLayered
	check(plates != null and plates.get_layers() == 3 and plates.get_width() == 1024, "The browser's surface kit has three half-size plate sheets")
	for pattern in excluded:
		if pattern.begins_with("assets/"):
			check(FileAccess.file_exists("res://" + pattern), "Excluded web asset still exists: " + pattern)


func check_shell() -> void:
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	var shell_path := ""
	for section in presets.get_sections():
		if presets.get_value(section, "name", "") == "Web":
			shell_path = presets.get_value(section + ".options", "html/custom_html_shell", "")
	check(shell_path == "res://web/shell.html", "The Web preset uses the Dorbit page shell")
	var shell := FileAccess.get_file_as_string(shell_path)
	check(not shell.is_empty(), "The page shell exists")
	for placeholder in ["$GODOT_URL", "$GODOT_CONFIG", "$GODOT_THREADS_ENABLED", "$GODOT_HEAD_INCLUDE"]:
		check(shell.contains(placeholder), "The page shell keeps " + placeholder)
	check(shell.contains("<title>Dorbit</title>"), "The page is titled Dorbit")
	check(shell.contains("webgl2") and shell.contains("WebGL 2 is not available"), "The page explains a missing WebGL 2")
	check(shell.contains("https://github.com/Timerk/Dorbit"), "The page links the repository")
	# Self-contained: the only external address is the repository link.
	var external := RegEx.create_from_string(r"(?:src|href)\s*=\s*[\"']?(?:https?:)?//")
	check(external.search_all(shell).size() == 1, "The page loads no external scripts, styles or fonts")
	check(not shell.contains("@import") and not shell.contains("url(http"), "The page styles load nothing external")
	# The controls card lists the default keys.
	for action: String in ["forward", "backward", "strafe_left", "strafe_right", "move_down", "move_up", "boost", "cycle_target", "fire", "rocket", "launcher"]:
		var key := OS.get_keycode_string(GameSettings.DEFAULT_BINDINGS[action])
		check(shell.contains("<kbd>%s</kbd>" % key), "The controls card shows %s for %s" % [key, action])
	check(shell.contains("<kbd>%s</kbd>" % OS.get_keycode_string(GameSettings.SHORTCUTS["sector_map"])), "The controls card shows the sector map key")
	check(GameSettings.DEFAULT_BINDINGS["steer"] == -MOUSE_BUTTON_RIGHT and shell.contains("<kbd>Right mouse</kbd>"), "The controls card shows right-mouse steering")
	check(GameSettings.SHORTCUTS["pause_game"] == KEY_ESCAPE and shell.contains("<kbd>Esc</kbd>"), "The controls card shows Esc for the menu")
	check(shell.contains("<kbd>%s</kbd>" % OS.get_keycode_string(GameSettings.SHORTCUTS["fullscreen"])) and shell.contains("or F11 switches fullscreen"), "The page names the fullscreen key")
	# Fullscreen needs a click, so the ready page starts play with one. It takes
	# the canvas, as Godot does, and locks Escape for the game where it can.
	check(shell.contains("id=\"play-fullscreen\"") and shell.contains("id=\"play-window\"") and shell.contains("id=\"fullscreen-toggle\""), "The page offers fullscreen play and a corner toggle")
	check(shell.contains("canvas.requestFullscreen") and shell.contains("lockedKeys = ['Escape']") and shell.contains("navigator.keyboard.unlock()"), "The page fullscreens the canvas and locks Escape while fullscreen")
	# Sector reads and drives fullscreen through this page API.
	for name: String in ["window.dorbitFullscreen", "state: function", "request: function", "exit: exitFullscreen", "document.webkitExitFullscreen", "visibilitychange"]:
		check(shell.contains(name), "The page fullscreen API provides %s" % name)
	# tests/web_shader_hook_test.py checks what the hook rewrites.
	check(shell.contains("<script id=\"shader-variant-hook\">") and shell.contains("context.prototype.shaderSource = function"),
		"The page compiles Godot's unused default scene variant without lighting")
	var version := Engine.get_version_info()
	check(version["major"] == 4 and version["minor"] == 7 and version["patch"] == 2,
		"web/shell.html's shader hook matches Godot 4.7.2's scene shader; verify it against the new engine's shaders before upgrading")


## The page shell compiles Godot's area-lit default scene variant without
## lighting, which is only correct while nothing in the game is an area light.
## Scripts must not create one, and no scene or model may contain one.
func check_no_area_lights() -> void:
	check(ClassDB.class_exists("AreaLight3D"), "The engine still names its area light AreaLight3D")
	var scenes := 0
	for path in project_files("res://"):
		var extension := path.get_extension()
		if extension in ["gd", "tscn", "tres", "gdshader"]:
			var text := FileAccess.get_file_as_string(path)
			for name in ["AreaLight3D", "area_light_create", "LIGHT_AREA"]:
				check(not text.contains(name), "%s uses no area light (%s); web/shell.html assumes none exist" % [path, name])
		if extension in ["tscn", "scn", "glb", "gltf"]:
			var packed := load(path) as PackedScene
			check(packed != null, "%s loads as a scene" % path)
			if packed == null:
				continue
			scenes += 1
			var state := packed.get_state()
			for index in state.get_node_count():
				var type := state.get_node_type(index)
				check(type.is_empty() or not ClassDB.is_parent_class(type, "AreaLight3D"),
					"%s contains no area light; web/shell.html assumes none exist" % path)
	check(scenes > 30, "The area-light guard inspected every scene and model (%d)" % scenes)


## Game files under res://, skipping tooling, tests and directories Godot ignores.
func project_files(directory: String) -> Array[String]:
	var result: Array[String] = []
	if FileAccess.file_exists(directory.path_join(".gdignore")):
		return result
	for file in DirAccess.get_files_at(directory):
		result.append(directory.path_join(file))
	for child in DirAccess.get_directories_at(directory):
		if not child.begins_with(".") and not (directory == "res://" and child in ["tests", "tools", "build", "art"]):
			result.append_array(project_files(directory.path_join(child)))
	return result


func check_reducer() -> void:
	var source := (load("res://assets/ships/liberator.glb") as PackedScene).instantiate()
	var material: BaseMaterial3D = null
	var mesh: ArrayMesh = null
	for node: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		mesh = node.mesh
		material = mesh.surface_get_material(0)
		break
	var albedo := material.albedo_texture as PortableCompressedTexture2D
	var normal := material.normal_texture as PortableCompressedTexture2D
	check(albedo != null and albedo.get_width() > Reducer.MAX_MODEL_TEXTURE, "Source hull textures exceed the web limit")
	var reducer := Reducer.new()
	var first := reducer.customize(albedo) as PortableCompressedTexture2D
	check(first != null and first.get_width() == Reducer.MAX_MODEL_TEXTURE and first.get_height() == Reducer.MAX_MODEL_TEXTURE, "Model textures shrink to the web limit")
	check(first != null and first.get_compression_mode() == albedo.get_compression_mode(), "Model textures keep their compression mode")
	check(first != null and first.get_image().has_mipmaps(), "Shrunk model textures keep mipmaps")
	var source_image := albedo.get_image()
	check(source_image.get_width() == albedo.get_width() and source_image.is_compressed(), "Reducing a texture leaves the source image untouched")
	var again := Reducer.new().customize(albedo) as Texture2D
	check(again != null and again.get_width() == Reducer.MAX_MODEL_TEXTURE, "Reducing again starts from the full-size source")
	# Shared textures are offered once per material; reuse the first result.
	var surface_path := "res://assets/aliens/scout-surface.png"
	var surface := reducer.customize(load(surface_path), surface_path) as Texture2D
	check(surface != null and surface.get_width() == Reducer.MAX_MODEL_TEXTURE, "Baked alien surfaces shrink to the web limit")
	for relief: Array in [["bench-normal.webp", 1024], ["boulder-a-normal.webp", 512], ["sandstone-albedo.webp", 1024]]:
		var sculpted := load(OuterPatrol.ART + str(relief[0])) as Texture2D
		var half := reducer.customize(sculpted, OuterPatrol.ART + str(relief[0])) as Texture2D
		check(half != null and half.get_width() == relief[1] and half.get_image().get_format() == sculpted.get_image().get_format()
			and half.get_image().has_mipmaps(), "%s ships at half size in its own format" % relief[0])
	for filename: String in ["lancet-relief.webp", "core-wear.webp", "indigo.webp"]:
		var path := Frontier.ART + filename
		var texture := load(path) as Texture2D
		var reduced := reducer.customize(texture, path) as Texture2D
		check(reduced != null and reduced.get_width() * 2 == texture.get_width()
			and reduced.get_height() * 2 == texture.get_height() and reduced.get_image().has_mipmaps(),
			"Frontier ships %s at half size with mipmaps" % filename)
	check(reducer.customize(albedo) == first, "A shared texture is encoded only once per export")
	var shrunk_normal := reducer.customize(normal) as PortableCompressedTexture2D
	check(shrunk_normal != null and shrunk_normal.get_image().get_format() == normal.get_image().get_format(), "Normal maps stay two-channel")
	check(mesh.shadow_mesh != null, "Source hull meshes include shadow meshes")
	var web_mesh := reducer.customize(mesh) as ArrayMesh
	check(web_mesh != null and web_mesh.shadow_mesh == null, "Web meshes drop shadow meshes")
	check(web_mesh != null and web_mesh.get_surface_count() == mesh.get_surface_count(), "Web meshes keep every surface")
	check(mesh.shadow_mesh != null, "The cached source mesh is left unchanged")
	source.free()


## The browser cannot open ENet's UDP sockets, so it hides the Connection page
## and refuses to host or join instead of failing inside the transport.
func check_networking() -> void:
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	var incoming := Sector.browser
	Sector.browser = true
	root.add_child(sector)
	RenderingServer.frame_post_draw.emit()
	await process_frame
	await process_frame
	check(not sector.main_menu.navigation.has("connection"), "The browser build has no Connection page")
	check(sector.main_menu.navigation.has("settings"), "Other menu pages remain")
	sector.session.open_menu()
	check(not sector.session.menu.visible, "The connection shortcut opens nothing in the browser build")
	check(sector.session.host() == ERR_UNAVAILABLE, "The browser build refuses to host")
	check(sector.session.join("127.0.0.1") == ERR_UNAVAILABLE, "The browser build refuses to join")
	check(sector.multiplayer.multiplayer_peer is LoopbackPeer and sector.session.local and (sector.session.active or sector.session.connecting),
		"Refused networking keeps the offline pilot on its in-process server")
	check(sector.find_children("*", "AreaLight3D", true, false).is_empty(), "The browser sector contains no area light")
	sector.queue_free()
	await process_frame
	Sector.browser = incoming


## A rendered desktop start draws every preset's effects for a frame behind the
## menu, so a later preset switch does not compile pipelines mid-flight. Headless
## desktop runs create no warm-up, so the test adds the node a rendered start would.
func check_desktop_preset_sweep() -> void:
	var incoming := Sector.browser
	Sector.browser = false
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	await process_frame
	var warmup := BrowserWarmup.new()
	warmup.name = "BrowserWarmup"
	warmup.sector = sector
	sector.browser_warmup = warmup
	sector.add_child(warmup)
	sector.settings.apply_preset(0)
	sector.apply_graphics(false)
	var environment := (sector.get_node("WorldEnvironment") as WorldEnvironment).environment
	var viewport := sector.get_viewport()
	var cinematic := GameSettings.active_renderer() == "cinematic"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BrowserWarmup.SWEEP_PATH))
	# Headless reports no dedicated GPU, so this machine's default is Medium.
	check(GameSettings.recommended_preset() == 1 and warmup.sweep_ceiling() == 1, "Without a dedicated GPU the sweep stops at Medium")
	check(RenderPipeline.warmup_variants(1).keys() == ["low", "medium"], "Sweeping up to Medium covers Low and Medium only")
	check(RenderPipeline.warmup_variants(3).keys() == (["low", "medium", "high", "ultra", "fsr2"] if cinematic else ["low", "medium", "high", "ultra"]), "Sweeping up to Ultra adds High, Ultra and, on Cinematic, FSR 2")
	check(warmup.wants_sweep(), "A desktop start without a sweep record sweeps the presets")
	var reports: Array[Vector2i] = []
	warmup.sweep_progressed.connect(func(done: int, total: int): reports.append(Vector2i(done, total)))
	warmup.request()
	var saw_taa := false
	var saw_fsr2 := false
	var saw_ssao := false
	var saw_label := false
	var sweep_frames := 0
	var frames := 0
	while warmup.busy() and frames < 2000:
		RenderingServer.frame_post_draw.emit()
		await process_frame
		frames += 1
		if warmup.state == BrowserWarmup.State.SWEEP:
			sweep_frames += 1
			saw_label = saw_label or (is_instance_valid(warmup.sweep_label) and warmup.sweep_label.text.begins_with("Preparing graphics"))
		saw_taa = saw_taa or viewport.use_taa
		saw_fsr2 = saw_fsr2 or viewport.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2
		saw_ssao = saw_ssao or environment.ssao_enabled
	check(not warmup.busy() and warmup.swept_variants == 2, "The first desktop pass draws Low and Medium (%d variants)" % warmup.swept_variants)
	check(saw_ssao and not saw_taa and not saw_fsr2, "The sweep reaches Medium's effects but never TAA or FSR 2 on a machine that defaults to Medium")
	check(sweep_frames > 4 and sweep_frames >= 2 * warmup.total_groups, "Each variant reveals the scene one material group per frame (%d frames for %d groups)" % [sweep_frames, warmup.total_groups])
	check(reports.size() == 3 and reports[0] == Vector2i(0, 2) and reports[-1] == Vector2i(2, 2) and warmup.sweep_progress == Vector2i(2, 2), "The sweep reports its progress from 0/2 to 2/2 (%s)" % str(reports))
	# A boot screen that shows the sweep itself (MenuBoot) turns the built-in label off.
	check(saw_label == warmup.show_sweep_label and not is_instance_valid(warmup.sweep_label) and warmup.get_node_or_null("SweepProgress") == null, "The progress label shows during the sweep unless a boot screen shows it, and is removed afterwards")
	check(warmup.hidden.is_empty(), "The sweep leaves no instance hidden")
	check(not environment.ssao_enabled and not environment.glow_enabled and viewport.msaa_3d == Viewport.MSAA_DISABLED, "The sweep restores the player's Low settings")
	check(BrowserWarmup.recorded_variants() == PackedStringArray(["low", "medium"]), "The sweep records the variants it compiled")
	warmup.request()
	frames = 0
	while warmup.busy() and frames < 2000:
		RenderingServer.frame_post_draw.emit()
		await process_frame
		frames += 1
	check(not warmup.busy() and warmup.swept_variants == 2, "Later passes draw only the chosen settings")
	var later := BrowserWarmup.new()
	later.sector = sector
	check(not later.wants_sweep(), "Later starts with the same game, renderer and driver skip the sweep")
	# A higher preset chosen in Settings compiles there, behind its notice, and is recorded.
	var menu := sector.settings_menu
	var choosing := {"done": false}
	var choose := func() -> void:
		await menu.select_preset(3)
		choosing.done = true
	choose.call()
	var saw_notice := menu.compile_status.visible
	frames = 0
	while not choosing.done and frames < 2000:
		RenderingServer.frame_post_draw.emit()
		await process_frame
		frames += 1
	check(saw_notice and choosing.done and not menu.compile_status.visible and (menu.compile_status as Label).text == "Preparing graphics...", "Choosing Ultra in Settings shows Preparing graphics until it has drawn")
	check(warmup.swept_variants == 2, "Choosing a preset in Settings compiles only that preset")
	check(BrowserWarmup.recorded_variants() == PackedStringArray(["low", "medium", "ultra"]), "The preset chosen in Settings is recorded")
	check(later.sweep_ceiling() == 3 and later.pending_variants().keys() == (["high", "fsr2"] if cinematic else ["high"]), "A player on Ultra later sweeps only what is still missing")
	var stale := ConfigFile.new()
	stale.set_value("warmup", "key", "an older driver")
	stale.set_value("warmup", "variants", PackedStringArray(["low", "medium", "high", "ultra", "fsr2"]))
	stale.save(BrowserWarmup.SWEEP_PATH)
	check(later.wants_sweep() and later.pending_variants().size() == RenderPipeline.warmup_variants(3).size(), "A changed driver, renderer or game version sweeps again")
	later.free()
	# Leaving the menu mid-sweep restores the player's settings too.
	sector.settings.apply_preset(0)
	sector.apply_graphics(false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BrowserWarmup.SWEEP_PATH))
	warmup.swept = false
	warmup.request()
	frames = 0
	while warmup.state != BrowserWarmup.State.SWEEP and frames < 500:
		RenderingServer.frame_post_draw.emit()
		await process_frame
		frames += 1
	for i in 3:
		RenderingServer.frame_post_draw.emit()
		await process_frame
	sector.main_menu.hide()
	await process_frame
	check(warmup.state == BrowserWarmup.State.IDLE and not environment.ssao_enabled and viewport.msaa_3d == Viewport.MSAA_DISABLED and warmup.hidden.is_empty(), "Leaving the menu mid-sweep restores the player's settings and scene")
	await process_frame
	check(warmup.get_node_or_null("SweepProgress") == null, "Leaving the menu mid-sweep removes the progress label")
	sector.queue_free()
	await process_frame
	Sector.browser = incoming


## The browser build draws the flight view behind the opening menu so START
## does not stall on first-use shader compilation, a few materials per frame so
## the page keeps updating. Rendered desktop clients run the same pass, but
## headless desktop runs create none. Headless runs never draw, so the test
## emits the draw signal itself.
func check_flight_view_warmup() -> void:
	var incoming := Sector.browser
	for web in [false, true]:
		var label := "browser" if web else "desktop"
		Sector.browser = web
		var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
		sector.offline = true
		root.add_child(sector)
		var viewport := sector.get_viewport()
		check((sector.browser_warmup != null) == web, "Only the %s build has a warm-up when headless" % label)
		check(sector.main_menu.visible and viewport.disable_3d and not sector.warming_flight_view,
			"The %s opening menu's first draw skips the flight view" % label)
		await process_frame
		await process_frame
		check((sector.session.ownership == null) == web, "Only the browser waits for the first draw before claiming the save")
		check(not sector.warming_flight_view, "The %s warm-up waits for a drawn frame, not processed ones" % label)
		RenderingServer.frame_post_draw.emit()
		await process_frame
		check(sector.session.ownership != null, "The %s offline session claims the save after a draw" % label)
		if not web:
			check(viewport.disable_3d and not sector.warming_flight_view, "The headless desktop menu never draws the flight view")
		else:
			await check_browser_passes(sector)
		sector.queue_free()
		await process_frame
	Sector.browser = incoming


func check_browser_passes(sector: Sector) -> void:
	var warmup := sector.browser_warmup
	var viewport := sector.get_viewport()
	await process_frame
	check(sector.warming_flight_view and not viewport.disable_3d, "After the first draw the browser draws the flight view behind the menu")
	check(warmup.total_groups > 1 and warmup.shown_groups < warmup.total_groups, "The first warm-up frame reveals only part of the scene (%d of %d groups)" % [warmup.shown_groups, warmup.total_groups])
	check(warmup.reported == Vector2i(0, warmup.total_groups), "The warm-up reports its progress to the page")
	var kinds := {}
	for kind: String in SectorMaps.MAPS[sector.map_id]["aliens"]:
		kinds[kind] = true
	# Other systems may register extra probes (WarmupExtra*); count only the alien models.
	var aliens := warmup.probes.filter(func(probe: Node3D): return probe.name.begins_with("WarmupProbe"))
	var wrecks := warmup.probes.filter(func(probe: Node3D): return probe.name.begins_with("WarmupWreck"))
	check(wrecks.size() == kinds.size() + 1, "The wreck of each alien kind and the player's ship is drawn during the warm-up")
	check(aliens.size() == kinds.size(), "Each alien kind of the map is drawn during the warm-up")
	for i in aliens.size():
		var kind: String = kinds.keys()[i]
		var warmed := 0
		for part: MeshInstance3D in aliens[i].find_children("*", "MeshInstance3D", true, false):
			for index in part.mesh.get_surface_count():
				var finish := part.get_surface_override_material(index) as ShaderMaterial
				if finish != null and finish.shader == AlienFinish.SHADER:
					warmed += 1
		check(warmed >= 3, kind + " warm-up draws the flight hull surfaces")
		check(aliens[i].has_node("Drive"), kind + " warm-up draws the engine plume")
	for probe in warmup.probes:
		check(sector.player.camera.is_position_in_frustum(probe.global_position), "%s is in the warm-up view" % probe.name)
	var probes := warmup.probes.duplicate()
	var first_groups := warmup.total_groups
	var frames := 0
	var steps: Array[int] = []
	while warmup.busy() and frames < 500:
		RenderingServer.frame_post_draw.emit()
		await process_frame
		frames += 1
		if steps.is_empty() or steps[-1] != warmup.shown_groups:
			steps.append(warmup.shown_groups)
	check(not warmup.busy(), "The warm-up pass finishes")
	check(steps.size() > 2, "The warm-up spreads over several frames (%d steps)" % steps.size())
	var single := true
	for i in range(1, steps.size()):
		# The offline session's first snapshot may start a second pass.
		single = single and (steps[i] - steps[i - 1] == 1 or steps[i] == 1)
	check(single, "Each warm-up frame reveals one more group (%s)" % str(steps))
	check(warmup.reported.x == warmup.reported.y and warmup.reported.y > 0, "The last reported progress is complete")
	check(viewport.disable_3d and not sector.warming_flight_view, "After the warm-up the opening menu skips the flight view")
	await process_frame
	var removed := 0
	for probe: Variant in probes:
		removed += int(not is_instance_valid(probe))
	check(removed == probes.size(), "The warm-up removes its alien models")
	# Ready only once the offline session's first snapshot has been drawn too.
	var deadline := Time.get_ticks_msec() + 10000
	while not warmup.reported_ready and Time.get_ticks_msec() < deadline:
		RenderingServer.frame_post_draw.emit()
		await process_frame
	check(warmup.reported_ready and sector.session.received_snapshot and not warmup.busy(), "The game tells the page it is ready after the offline session's first snapshot")
	check(warmup.passes == 1 or warmup.total_groups < first_groups, "Later passes skip groups already drawn (%d after %d)" % [warmup.total_groups, first_groups])
	await process_frame
	check(warmup.game_state() == "start" and warmup.reported_state == "start", "With the offline world in place the game tells the page START can launch (%s)" % warmup.game_state())
	# The browser may still be answering about the save: no session, no snapshot yet.
	var local := sector.session.local
	sector.session.local = false
	sector.session.received_snapshot = false
	warmup.finished_msec = Time.get_ticks_msec()
	check(not warmup.settled(), "Before the offline session starts the game does not report ready")
	check(warmup.game_state() == "menu", "Before the offline session's snapshot START is not reported as launchable")
	warmup.finished_msec = Time.get_ticks_msec() - BrowserWarmup.SNAPSHOT_WAIT_MSEC - 1
	check(warmup.settled(), "The game reports ready anyway once the snapshot is long overdue")
	sector.session.local = local
	sector.session.received_snapshot = true
	# Registered factories add on-demand materials, such as combat effects, to a pass.
	# Other systems may have registered factories already; they must be drawn and freed too.
	var registered := BrowserWarmup.probe_factories.duplicate()
	BrowserWarmup.probe_factories.append(func() -> Node3D:
		var effect := MeshInstance3D.new()
		effect.mesh = SectorVisuals.effect_resource("glow")
		effect.material_override = SectorVisuals.effect_resource("glow_material")
		effect.set_meta("web_build_test_probe", true)
		return effect)
	warmup.request()
	RenderingServer.frame_post_draw.emit()
	await process_frame
	var extras := warmup.probes.filter(func(probe: Node3D): return probe.name.begins_with("WarmupExtra"))
	var own := extras.filter(func(probe: Node3D): return probe.has_meta("web_build_test_probe"))
	check(own.size() == 1 and sector.player.camera.is_position_in_frustum(own[0].global_position), "A registered warm-up factory is drawn in view during a pass")
	var in_view := true
	for probe: Node3D in extras:
		in_view = in_view and sector.player.camera.is_position_in_frustum(probe.global_position)
	check(extras.size() == registered.size() + 1 and in_view, "Every registered factory, including other systems', is drawn in view (%d of %d)" % [extras.size(), registered.size() + 1])
	var frames_left := 500
	while warmup.busy() and frames_left > 0:
		RenderingServer.frame_post_draw.emit()
		await process_frame
		frames_left -= 1
	await process_frame
	var freed := not extras.is_empty()
	for probe: Variant in extras:
		freed = freed and not is_instance_valid(probe)
	check(freed, "The pass frees all factory content afterwards")
	BrowserWarmup.probe_factories.assign(registered)
	# Leaving the menu mid-pass shows the whole flight view at once.
	warmup.request()
	await process_frame
	check(sector.warming_flight_view, "A requested pass starts behind the menu")
	sector.main_menu.hide()
	await process_frame
	check(not warmup.busy() and not sector.warming_flight_view and not viewport.disable_3d, "Leaving the menu ends a pass and restores the view")
	check(warmup.game_state() == "menu", "A hidden menu before launch is not flight")
	sector.main_menu.show()
	sector.session.launch()
	# The offline server confirms the launch a few frames later.
	for frame in 300:
		await process_frame
		if warmup.reported_state == "flying":
			break
	check(warmup.game_state() == "flying" and warmup.reported_state == "flying", "After START the game tells the page it is in flight (%s)" % warmup.game_state())
