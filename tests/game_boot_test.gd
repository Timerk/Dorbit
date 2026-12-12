extends SceneTree
## The boot scene keeps frames running while the sector and alien models load
## on worker threads, then swaps in the sector.

var checks := 0
var failures := 0


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("ERROR: " + label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/boot.tscn", "The game starts in the boot scene")
	var paths := GameBoot.preload_paths()
	check(paths.has("res://assets/aliens/scout.glb") and paths.has("res://assets/sector/outpost-01.glb") and paths.has("res://assets/ui/menu/hangar-background.png"), "The boot scene loads the alien, station and console art ahead (%d files)" % paths.size())
	check(not paths.has("res://assets/ui/README.md") and paths.size() == Array(paths).filter(func(p: String): return ResourceLoader.exists(p)).size(), "Only loadable resources are requested")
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
		sector.queue_free()
	await process_frame
	await process_frame
	print("Boot checks: %d passed, %d failed" % [checks - failures, failures])
	quit(1 if failures > 0 else 0)
