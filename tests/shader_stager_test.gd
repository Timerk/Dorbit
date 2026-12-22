extends SceneTree
## Forward+ cold starts compile the sector's shaders a material group per frame
## behind the boot screen (ShaderStager, ShaderPump) instead of in the first
## frame that draws 3D. Headless runs skip both, so this test forces them.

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
	check_effects()
	check_record()
	await check_parking()
	await check_staged_sector()
	print("Shader stager checks: %d passed, %d failed" % [checks - failures, failures])
	quit(1 if failures > 0 else 0)


## The pump turns on every effect the warm-up sweeps at this start.
func check_effects() -> void:
	var medium := GameSettings.new()
	medium.apply_preset(1)
	var effects := medium.warmup_effects()
	var ceiling := medium.warmup_ceiling()
	check(ceiling == maxi(GameSettings.recommended_preset(), 1), "The pump covers the presets the sweep reaches")
	check(effects.ssao and effects.bloom and effects.temporal == (ceiling >= 2), "Medium needs SSAO and bloom, and TAA only when the sweep reaches High")
	var ultra := GameSettings.new()
	ultra.apply_preset(3)
	effects = ultra.warmup_effects()
	check(effects.temporal and effects.ssil and effects.ssr and effects.volumetric_fog, "An Ultra player's start needs TAA, SSIL, SSR and volumetric fog")
	var pump := ShaderPump.new(effects)
	check(pump.use_taa and pump.size == ShaderPump.SIZE and pump.own_world_3d, "The pump is a tiny TAA view of its own empty world")
	check(pump.effects_left.size() == 5 and not pump.camera.environment.ssao_enabled, "Its effects come on one per frame")
	for i in 5:
		pump._process(0.0)
	var environment := pump.camera.environment
	check(environment.ssao_enabled and environment.ssil_enabled and environment.ssr_enabled and environment.glow_enabled and environment.volumetric_fog_enabled, "After five frames every needed effect is on")
	pump.free()


## A finished staging is recorded. Warm TAA views must never restart staging.
func check_record() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ShaderPump.RECORD_PATH))
	var high := {"temporal": true, "ssao": true, "bloom": true}
	check(not ShaderPump.compiled(high), "With no record the shaders still need compiling")
	ShaderPump.record_compiled(high)
	check(ShaderPump.compiled(high) and ShaderPump.compiled(high.merged({"ssr": false})), "A record covers the same effects")
	check(not ShaderPump.compiled(high.merged({"ssr": true})), "More effects need a new staging")
	var cold := ShaderPump.for_effects(high.merged({"ssr": true}), 1, true)
	root.add_child(cold)
	check(ShaderPump.current == cold and cold.effects_left.has("ssr"), "A cache miss still stages every effect")
	cold.free()
	check(ShaderPump.for_effects(high, 1, false) == null, "A cached start on other hardware skips the pump")
	for aa in [0, 2]:
		check(ShaderPump.for_effects(high, aa, true) == null, "Off and FSR 2 skip the warm view even when the sweep includes TAA")
	var warm := ShaderPump.for_effects(high, 1, true)
	root.add_child(warm)
	check(warm.use_taa and warm.effects_left.is_empty() and warm.stage == null, "A warm desktop TAA view needs no proxies or effect sweep")
	check(ShaderPump.current == null and ShaderPump.compiled(high), "The warm view never registers as the staging pump")
	check(warm.render_target_update_mode == SubViewport.UPDATE_DISABLED and RenderingServer.frame_post_draw.is_connected(warm.begin_warm_view), "The loading screen draws before the warm view")
	warm.begin_warm_view()
	check(warm.render_target_update_mode == SubViewport.UPDATE_ONCE, "After the first draw the warm view prepares motion vectors once")
	warm.free()
	BrowserWarmup.record_variants(PackedStringArray(["fsr2"]))
	check(ShaderPump.compiled(high) and "fsr2" in BrowserWarmup.recorded_variants(), "The warm-up's record keeps the staging record")
	ShaderPump.record_compiled({})
	check("fsr2" in BrowserWarmup.recorded_variants(), "The staging record keeps the warm-up's")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ShaderPump.RECORD_PATH))
	ShaderStager.forced = false
	check(not ShaderStager.wanted(), "Without a pump nothing is staged")


## Parking leaves each node's own materials alone; proxies carry them.
func check_parking() -> void:
	ShaderStager.forced = true
	var owner := Node3D.new()
	root.add_child(owner)
	var shared := StandardMaterial3D.new()
	var other := StandardMaterial3D.new()
	other.albedo_color = Color.RED
	var overlay := StandardMaterial3D.new()
	var meshes: Array[MeshInstance3D] = []
	for material: Material in [shared, shared, other]:
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		mesh.mesh.size = Vector3(10, 2, 4)
		mesh.material_override = material
		owner.add_child(mesh)
		meshes.append(mesh)
	meshes[2].material_overlay = overlay
	var pump := ShaderPump.new({})
	root.add_child(pump)
	var stager := ShaderStager.new(owner)
	owner.add_child(stager)
	stager.capture()
	check(stager.progress() == Vector2i(0, 2) and stager.pending(), "Geometry is parked in one group per set of materials")
	check(meshes[0].material_override == shared and meshes[2].material_overlay == overlay, "Nodes keep their own materials while parked")
	stager.capture()
	check(stager.progress() == Vector2i(0, 2), "Geometry is parked once")
	check(stager.per_frame == ShaderStager.START_GROUPS_PER_FRAME and ShaderStager.START_GROUPS_PER_FRAME > 1, "A frame draws a batch of groups")
	# One group per frame here, to follow each group through.
	stager.per_frame = 1
	stager.advance()
	check(stager.staged.size() == 1 and pump.stage.get_child_count() == 1, "The first group's proxy goes into the pump")
	var proxy := pump.stage.get_child(0) as MeshInstance3D
	check(proxy.mesh == meshes[0].mesh and proxy.material_override == shared, "The proxy draws the group's mesh and materials")
	check(is_equal_approx(proxy.scale.x, 0.1) and proxy.position.is_zero_approx(), "The proxy is scaled to fit in front of the pump's camera")
	stager.advance()
	check(stager.staged.size() == 1 and stager.progress().x == 1, "A group waits until its proxy has been drawn")
	stager.on_frame_drawn()
	stager.advance()
	await process_frame
	check(stager.progress() == Vector2i(2, 2) and pump.stage.get_child_count() == 1, "Once drawn, the next group's proxy replaces it")
	check(stager.pending() and not ShaderPump.compiled({}), "The last group is pending until its proxy is drawn")
	stager.on_frame_drawn()
	stager.advance()
	check(not stager.pending() and stager.staged.is_empty(), "Every group is back after its proxy was drawn")
	check(ShaderPump.compiled({}), "Once the last group is back, the staging is recorded for later starts")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ShaderPump.RECORD_PATH))
	stager.slowest_frame_usec = (ShaderStager.SLOW_FRAME_MSEC + 1) * 1000
	stager.per_frame = 16
	stager.fast_frames = 0
	stager.advance()
	check(stager.per_frame == 8, "A slow frame halves the batch")
	stager.slowest_frame_usec = (ShaderStager.FAST_FRAME_MSEC - 1) * 1000
	stager.advance()
	check(stager.per_frame == 8, "One fast frame keeps it")
	stager.slowest_frame_usec = (ShaderStager.FAST_FRAME_MSEC - 1) * 1000
	stager.advance()
	check(stager.per_frame == 16, "Two fast frames in a row double it")
	var added := MeshInstance3D.new()
	added.mesh = BoxMesh.new()
	owner.add_child(added)
	stager.capture()
	check(stager.pending(), "Geometry added later is parked too")
	added.free()
	stager.release()
	check(not stager.pending(), "release() restores the rest at once, skipping freed geometry")
	var plain := Node3D.new()
	var empty := MeshInstance3D.new()
	check(ShaderStager.proxy_for(plain) == null and ShaderStager.proxy_for(empty) == null, "Nodes without a mesh get no proxy")
	plain.free()
	empty.free()
	owner.free()
	pump.free()
	await process_frame


## A staged sector holds setup_done until its parked groups are back.
func check_staged_sector() -> void:
	ShaderStager.forced = true
	var scene: PackedScene = load("res://scenes/sector.tscn")
	var sector: Sector = scene.instantiate()
	sector.staged_setup = true
	var finished := [0]
	sector.setup_finished.connect(func(): finished[0] += 1)
	root.add_child(sector)
	check(is_instance_valid(sector.shader_stager), "A forced stager joins the staged setup")
	var progress: Array[float] = [sector.setup_progress]
	var parked_after_steps := 0
	var frames := 0
	while not sector.setup_done and frames < 600:
		await process_frame
		frames += 1
		progress.append(sector.setup_progress)
		if sector.setup_queue.is_empty() and parked_after_steps == 0 and is_instance_valid(sector.shader_stager):
			parked_after_steps = sector.shader_stager.progress().y
			check(sector.compiling_shaders() or sector.setup_done, "After the last step the setup waits for the parked groups")
	var rising := true
	for index in range(1, progress.size()):
		rising = rising and progress[index] >= progress[index - 1]
	check(sector.setup_done and finished[0] == 1, "The staged setup finishes once (%d frames)" % frames)
	check(parked_after_steps > 0, "The setup steps' geometry was parked (%d groups)" % parked_after_steps)
	check(rising and progress[-1] == 1.0 and progress[-2] < 1.0, "Setup progress never falls and reaches 1 only at the end")
	check(sector.shader_stager == null and sector.get_node_or_null("ShaderStager") == null, "The stager leaves once setup ends")
	check(sector.process_mode == Node.PROCESS_MODE_INHERIT, "Processing resumes")
	sector.free()
	await process_frame
	ShaderStager.forced = false
