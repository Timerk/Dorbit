extends SceneTree
## Browser build contract: the web feature forces offline play, the Web preset
## matches the Pages deployment, the browser build offers no networking, the
## export reducer shrinks model data once, and the page compiles shaders up front.

const Reducer := preload("res://tools/web_export/web_export_reducer.gd")

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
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
	# Godot's eager default shader variants compile without area lights or other lighting.
	check(shell.contains("context.prototype.shaderSource = function") and shell.contains("'DISABLE_LIGHT_AREA', 'DISABLE_LIGHT_DIRECTIONAL'"),
		"The page compiles unused area-light shader variants without lighting")


## The page shell compiles area-lit shader variants without lighting, which is
## only correct while nothing in the game is an area light.
func check_no_area_lights() -> void:
	check(ClassDB.class_exists("AreaLight3D"), "The engine still names its area light AreaLight3D")
	for directory in ["res://scripts", "res://scenes"]:
		for file in DirAccess.get_files_at(directory):
			if file.get_extension() in ["gd", "tscn", "tres"]:
				var text := FileAccess.get_file_as_string(directory.path_join(file))
				check(not text.contains("AreaLight3D"), "%s uses no area light; web/shell.html assumes none exist" % file)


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
	await process_frame
	await process_frame
	check(not sector.main_menu.navigation.has("connection"), "The browser build has no Connection page")
	check(sector.main_menu.navigation.has("settings"), "Other menu pages remain")
	sector.session.open_menu()
	check(not sector.session.menu.visible, "The connection shortcut opens nothing in the browser build")
	check(sector.session.host() == ERR_UNAVAILABLE, "The browser build refuses to host")
	check(sector.session.join("127.0.0.1") == ERR_UNAVAILABLE, "The browser build refuses to join")
	check(sector.multiplayer.multiplayer_peer is OfflineMultiplayerPeer and not sector.session.active and not sector.session.connecting,
		"Refused networking leaves the offline peer in place")
	check(sector.find_children("*", "AreaLight3D", true, false).is_empty(), "The browser sector contains no area light")
	sector.queue_free()
	await process_frame
	Sector.browser = incoming


## The browser build draws the flight view once behind the opening menu so
## START does not stall on first-use shader compilation; desktop never does.
func check_flight_view_warmup() -> void:
	var incoming := Sector.browser
	for web in [false, true]:
		Sector.browser = web
		var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
		sector.offline = true
		root.add_child(sector)
		var viewport := sector.get_viewport()
		check(sector.main_menu.visible and viewport.disable_3d != web, "The %s opening menu %s the flight view on its first frame" % ["browser" if web else "desktop", "draws" if web else "skips"])
		await process_frame
		await process_frame
		check(sector.main_menu.visible and viewport.disable_3d and not sector.warming_flight_view, "The %s opening menu then skips the flight view" % ["browser" if web else "desktop"])
		sector.queue_free()
		await process_frame
	Sector.browser = incoming
