extends SceneTree
## The boot scene keeps frames running while the sector and alien models load
## on worker threads, then swaps in the sector.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

var checks := 0
var failures := 0


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("ERROR: " + label)


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func run() -> void:
	check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/boot.tscn", "The game starts in the boot scene")
	var paths := GameBoot.preload_paths()
	check(paths.has("res://assets/aliens/scout.glb") and paths.has("res://assets/sector/tidal/docks.scn") and paths.has("res://assets/ui/menu/hangar-background.png"), "The boot scene loads the alien, station and console art ahead (%d files)" % paths.size())
	check(not paths.has("res://assets/ui/README.md") and paths.size() == Array(paths).filter(func(p: String): return ResourceLoader.exists(p)).size(), "Only loadable resources are requested")
	var pilot := Pilot.new()
	check(paths.has("res://assets/ships/%s.glb" % ShipCatalog.canonical(pilot.ship_model)), "The boot scene loads the starter ship ahead")
	pilot.free()
	var compatibility := GameBoot.preload_paths(true)
	check(compatibility.has("res://assets/aliens/scout.glb") and not compatibility.has("res://assets/sector/tidal/docks.scn") and not compatibility.has("res://assets/sector/mineral-surface.png"), "Compatibility loads the sector art on the main thread, where its textures upload without a stall")
	# The boot frame is MenuBoot's screen with its reveal finished, so the
	# hand-over keeps the layout, the tip and the bar.
	var menu_boot := MenuBoot.new()
	check(GameBoot.HANDOFF == MenuBoot.HANDOFF and GameBoot.DESIGN == MenuBoot.DESIGN and GameBoot.BAR_WIDTH == MenuBoot.BAR_WIDTH and GameBoot.AMBER == MenuBoot.AMBER, "The boot frame shares MenuBoot's layout and hand-over key")
	check(menu_boot.tips()[GameBoot.TIP_INDEX] == GameBoot.TIP, "The boot frame shows the tip MenuBoot continues with")
	var styled := GameBoot.new()
	styled.build_screen()
	menu_boot._ready()
	menu_boot.tip.text = GameBoot.TIP
	menu_boot.status.text = "LOADING ASSETS"
	for size: Vector2 in [Vector2(1440, 900), Vector2(1920, 1080), Vector2(960, 600)]:
		styled.screen.size = size
		menu_boot.size = size
		styled.layout()
		menu_boot.layout()
		var moved: PackedStringArray = []
		for part: String in ["brand", "rule", "kicker", "track", "fill", "status", "percent", "tip"]:
			var first: Control = styled.get(part)
			var second: Control = menu_boot.get(part)
			if not (first.position.is_equal_approx(second.position) and first.size.is_equal_approx(second.size) and first.scale.is_equal_approx(second.scale)):
				moved.append(part)
		check(moved.is_empty(), "Nothing moves when MenuBoot takes over at %s (%s)" % [size, ", ".join(moved)])
	menu_boot.free()
	check(styled.brand.text == "DORBIT" and styled.status.text == "LOADING ASSETS" and styled.tip.text == GameBoot.TIP, "The boot frame draws the brand, the load status and a tip")
	styled.free()
	var boot: GameBoot = preload("res://scenes/boot.tscn").instantiate()
	var seen := {"sector": null}
	boot.sector_loaded.connect(func(sector: Node):
		seen.sector = sector
		sector.offline = true)
	root.add_child(boot)
	# Headless: only the scene; rendered starts add the art (measured in PERFORMANCE.md).
	check(boot.pending == PackedStringArray([GameBoot.SECTOR]), "The sector loads on a worker thread")
	var frames := 0
	while seen.sector == null and frames < 3000:
		await process_frame
		frames += 1
	var sector: Node = seen.sector
	check(sector != null and sector.is_inside_tree() and current_scene == sector, "The loaded sector becomes the current scene")
	check(frames > 1, "Frames keep running while the sector loads (%d)" % frames)
	check(is_instance_valid(boot) and boot.loaded.size() == 1, "The boot scene keeps what it loaded cached while the sector sets up")
	for i in GameBoot.HOLD_FRAMES + 2:
		await process_frame
	check(not is_instance_valid(boot), "The boot scene then releases it and frees itself")
	if sector != null:
		check(GameBoot.headless_protocol() == sector.session.protocol_fingerprint(),
			"The headless diagnostic matches the running sector's authentication fingerprint")
		sector.queue_free()
	await process_frame
	await process_frame
	await staged_boot()
	await staged_boot(true)
	print("Boot checks: %d passed, %d failed" % [checks - failures, failures])
	quit(1 if failures > 0 else 0)


## A rendered start keeps the boot screen up while the sector sets up one step
## per frame, fills the bar to MenuBoot's start and then hands over.
func staged_boot(skip := false) -> void:
	var boot: GameBoot = preload("res://scenes/boot.tscn").instantiate()
	root.add_child(boot)
	# Headless runs draw no boot screen; build it as a rendered start would.
	boot.build_screen()
	boot.record_first_draw()
	var frames := 0
	while not is_instance_valid(boot.sector) and frames < 3000:
		await process_frame
		frames += 1
	var sector: Sector = boot.sector
	check(sector != null and sector.staged_setup and not sector.setup_done and boot.staged, "Behind the boot screen the sector sets up in steps")
	if skip:
		sector.setup_finished.connect(func():
			var event := InputEventKey.new()
			event.keycode = KEY_A
			event.pressed = true
			sector.main_menu.fx.boot._input(event), CONNECT_ONE_SHOT)
	check(boot.status.text == "INITIALIZING SYSTEMS", "The boot screen names the setup step")
	var shown: Array[float] = []
	var covered := true
	frames = 0
	while sector != null and not sector.setup_done and frames < 120:
		await process_frame
		frames += 1
		if not sector.setup_done:
			covered = covered and is_instance_valid(boot.screen)
			shown.append(boot.shown_progress)
	var rising := shown.size() > 2
	for index in range(1, shown.size()):
		rising = rising and shown[index] >= shown[index - 1] and shown[index] <= GameBoot.SETUP_END
	check(covered and rising and shown[-1] > GameBoot.LOAD_SHARE * 0.5, "The bar keeps moving through the setup steps, up to MenuBoot's start: %s" % [shown])
	var last: float = boot.shown_progress
	await process_frame
	await process_frame
	var menu_boot: MenuBoot = sector.main_menu.fx.boot
	check(not is_instance_valid(boot.screen) and not Engine.has_meta(GameBoot.HANDOFF), "The boot screen hands over once setup ends")
	check(menu_boot.first_draw_ms >= 0 and menu_boot.first_draw_ms == boot.first_draw_ms, "The console keeps the timestamp of the first loading frame")
	if skip:
		check(menu_boot.finished, "The console accepts a skip before its first process tick")
		menu_boot.start()
		check(menu_boot.first_draw_ms == -1 and menu_boot.shown_progress == 0.0, "A skipped handoff cannot carry over to another reveal")
	else:
		check(menu_boot.running and menu_boot.shown_progress >= last - 0.001, "MenuBoot continues the bar without running backwards (%.3f from %.3f)" % [menu_boot.shown_progress, last])
	for i in GameBoot.HOLD_FRAMES + 2:
		await process_frame
	check(not is_instance_valid(boot), "The boot scene frees itself after the staged setup")
	sector.queue_free()
	await process_frame
	await process_frame
