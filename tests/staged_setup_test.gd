extends SceneTree
## A staged sector setup (GameBoot's rendered desktop start) runs one step per
## frame and ends in the same sector as the one-frame setup that servers, the
## browser and tests use. Nothing below the sector runs until its last step.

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


## The sector's children by name and type; generated names only by type.
func outline(sector: Sector) -> PackedStringArray:
	var result: PackedStringArray = []
	for child in sector.get_children():
		var kind: String = child.get_script().get_global_name() if child.get_script() != null else child.get_class()
		result.append(kind if str(child.name).begins_with("@") else "%s:%s" % [child.name, kind])
	return result


func run() -> void:
	var scene: PackedScene = load("res://scenes/sector.tscn")
	var direct: Sector = scene.instantiate()
	root.add_child(direct)
	check(direct.setup_done and direct.setup_progress == 1.0 and direct.process_mode == Node.PROCESS_MODE_INHERIT, "An unstaged sector sets up in _ready")
	check(is_instance_valid(direct.main_menu) and direct.session.menu.visible, "An unstaged client opens its connection menu in _ready")
	var expected := outline(direct)
	var direct_3d := root.disable_3d
	direct.free()
	await process_frame

	var staged: Sector = scene.instantiate()
	staged.staged_setup = true
	var finished := [0]
	staged.setup_finished.connect(func(): finished[0] += 1)
	root.add_child(staged)
	check(not staged.setup_done and staged.setup_progress > 0.0 and staged.setup_progress < 0.2, "_ready runs only the first step (%.2f)" % staged.setup_progress)
	check(staged.process_mode == Node.PROCESS_MODE_DISABLED and root.disable_3d, "Nothing processes and no 3D view draws while setup runs")
	check(staged.main_menu == null and staged.hud == null and staged.session == null, "Later steps have not built their nodes yet")
	var progress: Array[float] = [staged.setup_progress]
	var hud_hidden := true
	var frames := 0
	while not staged.setup_done and frames < 60:
		await process_frame
		frames += 1
		progress.append(staged.setup_progress)
		if is_instance_valid(staged.hud) and not staged.setup_done:
			hud_hidden = hud_hidden and not (staged.hud.get_parent() as CanvasLayer).visible
		check(staged.setup_done or staged.process_mode == Node.PROCESS_MODE_DISABLED, "The sector stays disabled until its last step")
	var rising := true
	for index in range(1, progress.size()):
		rising = rising and progress[index] > progress[index - 1]
	check(staged.setup_done and frames == staged.setup_total - 1, "Each later step runs in its own frame (%d frames for %d steps)" % [frames, staged.setup_total])
	check(rising and progress[-1] == 1.0, "Setup progress rises with every step: %s" % [progress])
	check(hud_hidden and (staged.hud.get_parent() as CanvasLayer).visible, "The flight HUD stays hidden until setup ends")
	check(finished[0] == 1 and staged.process_mode == Node.PROCESS_MODE_INHERIT, "setup_finished fires once and processing resumes")
	check(outline(staged) == expected, "The staged sector has the same nodes as an unstaged one\n%s\n%s" % [outline(staged), expected])
	check(root.disable_3d == direct_3d and staged.session.menu.visible and staged.client_only, "The staged client ends with the same view and connection menu")
	await process_frame
	await process_frame
	check(not process_frame.is_connected(staged.continue_setup), "The step runner disconnects after the last step")
	staged.free()
	await process_frame

	# An offline client starts its in-process server only after the last step.
	var offline: Sector = scene.instantiate()
	offline.staged_setup = true
	offline.offline = true
	root.add_child(offline)
	frames = 0
	while not offline.setup_done and frames < 60:
		check(not is_instance_valid(offline.session) or offline.session.local_authority == null, "The offline server waits for the last step")
		await process_frame
		frames += 1
	for i in 4:
		await process_frame
	check(offline.setup_done and offline.session.local_authority != null and offline.main_menu.visible, "The staged offline client opens the console and starts its server")
	offline.free()
	await process_frame

	# A sector freed part-way stops its steps without errors.
	var abandoned: Sector = scene.instantiate()
	abandoned.staged_setup = true
	root.add_child(abandoned)
	await process_frame
	var steps_left := abandoned.setup_queue.size()
	abandoned.free()
	for i in 3:
		await process_frame
	check(steps_left > 0, "A sector freed part-way through setup stops its steps (the check harness fails on any error)")
	# The warm-up pass, which now begins after the last step, skips models
	# freed since it collected them (a ship replaced when the save arrives).
	var warmup := BrowserWarmup.new()
	var replaced := MeshInstance3D.new()
	var group: Array = [replaced]
	replaced.free()
	warmup.reveal_group(group)
	warmup.free()
	check(true, "The warm-up pass skips freed models (the check harness fails on any error)")
	print("Staged setup checks: %d passed, %d failed" % [checks - failures, failures])
	quit(1 if failures > 0 else 0)
