class_name BrowserWarmup
extends Node
## WebGL links each shader variant synchronously on its first draw, so the
## browser build draws the flight view behind the opaque opening menu before
## START. Drawing it all in one frame held the page for many seconds on a first
## visit, so each pass reveals the scene one group of instances sharing their
## materials per frame and reports progress to web/shell.html. The page offers
## Play once the game reports it is ready.
##
## The page first compiles the shaders this pass will need in a background
## WebGL context (window.dorbitShaders), which fills the browser's program cache
## in parallel; a pass waits for that so it does not compile them twice.
##
## Browser builds and rendered desktop clients create this node. On desktop
## it draws the flight view once behind the menu so Forward+ compiles the
## preset's pipelines during loading rather than at START; page reports only
## happen in the browser. Headless runs create none.
##
## The first desktop start for a game version, renderer and graphics driver
## then sweeps the presets up to this machine's recommended one (or the
## player's, if higher): its first pass draws the scene again with each of
## them (and FSR 2 on Cinematic when TAA is included) before restoring the
## player's settings. An integrated GPU therefore sweeps Low and Medium only. Like the main pass, each variant hides the scene and reveals one
## material group per frame, so pipeline compiles spread over many short
## frames. One step cannot be split: the first frame with TAA (or FSR 2) makes
## Godot compile its motion-vector shader group for every loaded shader at
## once, about 6 s on a Vega 8 iGPU from a cold cache, even with the scene
## hidden. The progress label is drawn before that frame, so it stays on screen.
## A higher preset chosen later in Settings compiles there instead, behind a
## "Preparing graphics..." notice (SettingsMenu.select_preset), and is recorded
## so neither path compiles it again.
## sweep_progressed (and sweep_progress) report variants done for a boot screen;
## until one connects, a small "Preparing graphics" label shows it. Godot keeps compiled shaders and pipelines in its on-disk shader
## and pipeline caches (both on by default), so the cold cache pays this once
## behind the menu instead of freezing the first flight after a preset switch.
## SWEEP_PATH records the variants swept so later starts skip them: some integrated GPUs
## recompile TAA's motion-vector pipelines on every start whatever the cache,
## and sweeping would then hold every opening menu for seconds. Later passes,
## after a change in the menu, draw only the chosen settings.

## Where each alien kind of the current map waits in the player camera's frame
## during a pass, so its materials compile even when no alien is in view.
const PROBE_VIEW := Vector3(0.0, -4.0, -90.0)
const PROBE_SPACING := 14.0
## Give up waiting for the page's background compile after this long. The page
## itself stops that compile after 30 s, before it starts the engine.
const PRELINK_WAIT_MSEC := 30000
## Report ready this long after a pass even if the offline session never delivered a snapshot.
const SNAPSHOT_WAIT_MSEC := 15000

const SWEEP_PATH := ShaderPump.RECORD_PATH

enum State { IDLE, DRAWING, FINAL, SWEEP, BAY, APPROACH }

## At a 90 degree vertical FOV, the bottom edge cuts the station at
## camera height minus distance. These heights reveal the tower alone,
## then the freight deck spotlight before the lower bay lights enter.
const APPROACH_DISTANCE := 320.0
const APPROACH_HEIGHTS := [180.0, 55.0]
var approach_camera: Camera3D
var approach_frame := 0

## Compatibility links different light variants inside and outside the bay.
## Forward+ also stalls on first use of the lit hull and departure views.
## Sample the pad, cut, bank and return with the actual hull and assigned berth.
const BAY_VIEWS := [0.0, BayDeparture.CUT, BayDeparture.CUT + 0.7, BayDeparture.DURATION - 0.35]
var bay_preview: BayDeparture
var bay_frame := 0
var dock_drawn := false

## Variants done and total while a preset sweep runs; emitted at its start, after
## each variant and at its end (done == total). A boot screen can follow this.
signal sweep_progressed(done: int, total: int)

## Extra content to draw during each pass, for materials that only exist on
## demand (combat effects, for example). Each Callable takes no arguments and
## returns a new Node3D; the pass places it in the camera's view next to the
## alien probes and frees it afterwards.
# Register built-in probes here. Cross-script static initializers can run
# before this array exists, silently dropping the first factory.
static var probe_factories: Array[Callable] = [CombatVfx.build_warm_probe, SectorBackdrop.works_probe]

var sector: Sector
var state: State = State.IDLE
## A pass is wanted: at start-up and when the first offline snapshot adds ships and aliens.
var requested: bool = false
## A frame has been drawn since start-up; the first draw shows only the menu.
var first_draw: bool = false
var passes: int = 0
var prepared := false
## Material groups already drawn by an earlier pass.
var seen: Dictionary = {}
## This pass: alien models it placed in view, every geometry instance it hid,
## and the groups still to reveal.
var probes: Array[Node3D] = []
var hidden: Array[GeometryInstance3D] = []
var groups: Array = []
var shown_groups: int = 0
var total_groups: int = 0
var drawn: bool = false
var requested_msec: int = 0
var finished_msec: int = -1
## Desktop: settings still to draw for a frame each in the first pass's sweep,
## whether that sweep has started, and how many variants it has drawn.
var sweep: Dictionary[String, GameSettings] = {}
var sweep_current: String = ""
var swept: bool = false
var swept_variants: int = 0
## Variants done / total of the running or last sweep; (0, 0) before any.
var sweep_progress: Vector2i = Vector2i.ZERO
## The next group the current variant reveals; -1 while the progress shown
## for the coming variant gets a frame on screen first.
var sweep_group: int = 0
## Show the built-in progress label during a sweep. A boot screen that shows
## sweep_progressed itself sets this to false.
var show_sweep_label: bool = true
var sweep_label: Label
## The last progress, readiness and game state reported to the page; tests read these.
var reported: Vector2i = Vector2i(-1, -1)
var reported_ready: bool = false
var reported_state: String = ""


func _ready() -> void:
	RenderingServer.frame_post_draw.connect(on_frame_drawn)


func request() -> void:
	if not requested:
		requested_msec = Time.get_ticks_msec()
	requested = true
	reported_ready = false


func busy() -> bool:
	return requested or state != State.IDLE or wants_docked_pass() or wants_bay()


func docked() -> bool:
	return is_instance_valid(sector) and sector.preflight and not sector.browser \
		and sector.main_menu.is_visible_in_tree() \
		and sector.session.received_snapshot and not sector.session.combat.inventory.is_empty() \
		and sector.player.get_meta("docked", false) and DisplayServer.get_name() != "headless"


func wants_docked_pass() -> bool:
	return not prepared and docked()


func wants_bay() -> bool:
	return bay_frame == 0 and docked() and not sector.settings.reduce_motion


func on_frame_drawn() -> void:
	first_draw = true
	drawn = true
	# Let the console draw the first snapshot before compiling the pad view.
	if not dock_drawn and wants_bay():
		dock_drawn = true


## The page's background compile has finished, failed, was stopped or never started.
func prelink_settled() -> bool:
	if not OS.has_feature("web") or Time.get_ticks_msec() - requested_msec > PRELINK_WAIT_MSEC:
		return true
	return bool(JavaScriptBridge.eval("(function (s) { return !s || !s.started || s.settled; })(window.dorbitShaders)", true))


func _process(_delta: float) -> void:
	report_state()
	if not sector.main_menu.is_visible_in_tree():
		cancel()
	match state:
		State.IDLE:
			if requested and first_draw and prelink_settled():
				begin()
			elif first_draw and wants_docked_pass():
				# Joining early can hide the console before its first draw.
				# Prepare just the active preset after login, even with motion off.
				swept = true
				begin()
			elif not requested and dock_drawn and wants_bay():
				begin_bay()
			elif not requested and passes > 0 and not reported_ready and settled():
				report_ready()
		State.BAY:
			if sector.settings.reduce_motion:
				finish()
			elif drawn:
				if bay_frame == BAY_VIEWS.size():
					finish()
				else:
					bay_preview.elapsed = BAY_VIEWS[bay_frame]
					bay_preview.frame(ShipExhaust.TRAIL_STEP)
					bay_frame += 1
					drawn = false
		State.DRAWING:
			if drawn:
				report_progress()
				if shown_groups < total_groups:
					reveal_next()
				else:
					# One full frame of everything, including anything added meanwhile.
					set_combat_light(false)
					restore()
					drawn = false
					state = State.FINAL
		State.FINAL:
			if drawn:
				if not sector.browser and not CombatVfx.cinematic() and sector.map_id == 0:
					begin_approach()
				else:
					end_pass()
		State.APPROACH:
			if drawn:
				# Follow the tower and deck samples with one open-space draw.
				if approach_frame < APPROACH_HEIGHTS.size() + 1:
					draw_approach()
				else:
					end_approach()
					end_pass()
		State.SWEEP:
			if drawn:
				if sweep_group < 0:
					sweep_next()
				elif sweep_group < groups.size():
					reveal_group(groups[sweep_group])
					sweep_group += 1
					drawn = false
				else:
					# Show the new count for a frame before the next variant's
					# first frame, which may block while it compiles.
					record_variants(PackedStringArray([sweep_current]))
					report_sweep(sweep_progress.x + 1)
					sweep_group = -1
					drawn = false


## A preview owns neither the HUD nor the pilot. Cancel it synchronously if
## START opens the flight view before the last sample has drawn.
func begin_bay() -> void:
	state = State.BAY
	sector.warming_flight_view = true
	sector.update_sector_rendering()
	bay_preview = BayDeparture.new()
	bay_preview.sector = sector
	bay_preview.process_mode = Node.PROCESS_MODE_DISABLED
	sector.add_child(bay_preview)
	sector.main_menu.hidden.connect(cancel)
	bay_frame = 1 # _ready positioned the camera on the pad.
	drawn = false


## Compatibility links different station shaders as the bay's lights
## enter the frustum. Looking straight at the outpost misses both cases.
func begin_approach() -> void:
	approach_camera = Camera3D.new()
	approach_camera.fov = 90.0
	sector.add_child(approach_camera)
	approach_camera.make_current()
	state = State.APPROACH
	approach_frame = 0
	draw_approach()


func draw_approach() -> void:
	if approach_frame == APPROACH_HEIGHTS.size():
		# The pilot's local light stays in view as the last station spotlight
		# leaves it. Prepare the open-space variant behind the menu.
		approach_camera.global_position = Sector.STATION_POSITION + Vector3(0, 4, -65)
		var fill := OmniLight3D.new()
		fill.name = "FlightLightWarmup"
		fill.position = Vector3(0, 0, -14)
		fill.omni_range = 10.0
		approach_camera.add_child(fill)
	else:
		approach_camera.global_position = Sector.STATION_POSITION + Vector3(
			0.0, APPROACH_DISTANCE + APPROACH_HEIGHTS[approach_frame], APPROACH_DISTANCE)
	approach_frame += 1
	drawn = false


func end_approach() -> void:
	if approach_camera.current:
		sector.player.camera.make_current()
	approach_camera.free()
	approach_camera = null


func end_pass() -> void:
	# Only a completed draw makes these groups safe to batch on later passes.
	prepared = true
	for group: Array in groups:
		if not group.is_empty() and is_instance_valid(group[0]):
			seen[material_key(group[0])] = true
	state = State.FINAL
	if wants_sweep():
		begin_sweep()
	else:
		finish()


func begin() -> void:
	requested = false
	sector.main_menu.hidden.connect(cancel)
	passes += 1
	# The wingman moves into view in its own _process once warming starts; it
	# shows up in whichever frame that happens.
	sector.warming_flight_view = true
	sector.update_sector_rendering()
	add_probes()
	collect()
	reveal_next()


## The first gate exposes a dust ring and extraction streams together. Use
## the existing hidden pass without instantiating the destination sector.
func add_gate_probes(view: Transform3D) -> void:
	var surfaces: Array[Material] = []
	for shader: Shader in [preload("res://shaders/planet_rings.gdshader"), preload("res://shaders/mining_stream.gdshader")]:
		var surface := ShaderMaterial.new()
		surface.shader = shader
		surfaces.append(surface)
	if not CombatVfx.cinematic():
		# M3's broken drive sees a local light on its triplanar panels.
		surfaces.append(SectorBackdrop.palette()[0])
	var quad := QuadMesh.new()
	for i in surfaces.size():
		var probe := SectorVisuals.mesh(sector, quad, Vector3.ZERO, surfaces[i])
		probe.name = "WarmupExtraGate%d" % i
		probe.global_transform = view.translated_local(PROBE_VIEW + Vector3(i * 2.0, PROBE_SPACING, 0))
		probe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		probes.append(probe)


## Aliens fly at random, so whether one is in view varies per visit. Draw one
## model of each kind on this map instead, which also keeps the page's record of
## programs complete (tools/web_shaders.mjs).
func add_probes() -> void:
	var kinds: Array[String] = []
	for kind: String in SectorMaps.MAPS[sector.map_id]["aliens"]:
		if not kind in kinds:
			kinds.append(kind)
	var view := sector.player.camera.global_transform
	if not sector.browser:
		add_gate_probes(view)
	for i in kinds.size():
		var probe := Alien.model_scene(kinds[i])
		# Keep the overrides alive until all child meshes have left the renderer,
		# just as the live alien does while holding its flight surfaces.
		probe.set_meta("flight_surfaces", Alien.prepare_flight_finish(probe, kinds[i]))
		probe.name = "WarmupProbe%d" % i
		sector.add_child(probe)
		probe.global_position = view * (PROBE_VIEW + Vector3((i - (kinds.size() - 1) * 0.5) * PROBE_SPACING, 0.0, 0.0))
		probes.append(probe)
		add_wreck_probe(probe, probe.global_position)
	add_wreck_probe(sector.player.model, view * PROBE_VIEW)
	for i in probe_factories.size():
		var extra := probe_factories[i].call() as Node3D
		if extra == null:
			continue
		extra.name = "WarmupExtra%d" % i
		sector.add_child(extra)
		extra.global_position = view * (PROBE_VIEW + Vector3((i - (probe_factories.size() - 1) * 0.5) * PROBE_SPACING * 0.5, PROBE_SPACING * 0.5, 0.0))
		probes.append(extra)
	# Forward+ can compile the emissive prism as soon as the first drop
	# enters the tree, even while the explosion hides it.
	if not sector.browser:
		var cargo := ResourceLoot.box_mesh(true)
		cargo.name = "WarmupExtraCargo"
		sector.add_child(cargo)
		cargo.global_position = view * (PROBE_VIEW + Vector3(0, -PROBE_SPACING, 0))
		probes.append(cargo)


## Finds the break lines of a hull and draws it in the wreck shader, so its first kill
## needs neither a mesh readback nor a pipeline.
func add_wreck_probe(model: Node3D, location: Vector3) -> void:
	HullFracture.prepare(model)
	var wreck := HullFracture.rehearsal(model)
	wreck.name = "WarmupExtraWreck%d" % probes.size()
	sector.add_child(wreck)
	wreck.global_position = location
	probes.append(wreck)


## Compatibility links different shaders for the first hit and for the
## instant the last impact light fades. Use the existing final draw for both
## the debris and the cargo box without that light.
func set_combat_light(enabled: bool) -> void:
	if sector.browser or CombatVfx.cinematic():
		return
	for probe in probes:
		if not is_instance_valid(probe):
			continue
		var light := probe.get_node_or_null("EffectLightWarmup") as OmniLight3D
		if light != null:
			light.visible = enabled


func free_probes() -> void:
	for probe in probes:
		if is_instance_valid(probe):
			probe.queue_free()
	probes.clear()


## Hides every visible geometry instance in the flight world, grouped by the
## materials it draws with, so frames can reveal them one group at a time.
func collect() -> void:
	hidden.clear()
	groups.clear()
	var early: Array[GeometryInstance3D] = []
	var index: Dictionary = {}
	var world := sector.get_world_3d()
	for node in sector.find_children("*", "GeometryInstance3D", true, false):
		var instance := node as GeometryInstance3D
		if not instance.is_visible_in_tree() or instance.get_world_3d() != world:
			continue
		hidden.append(instance)
		RenderingServer.instance_set_visible(instance.get_instance(), false)
		var key := material_key(instance)
		if seen.has(key):
			early.append(instance)
		elif index.has(key):
			groups[index[key]].append(instance)
		else:
			index[key] = groups.size()
			groups.append([instance])
	# Groups an earlier pass drew are cheap; show them in the first frame.
	if not early.is_empty():
		if groups.is_empty():
			groups.append(early)
		else:
			groups[0].append_array(early)
	shown_groups = 0
	total_groups = groups.size()
	report_progress()


static func material_key(instance: GeometryInstance3D) -> String:
	var ids: PackedStringArray = [instance.get_class()]
	for material: Material in [instance.material_override, instance.material_overlay]:
		if material != null:
			ids.append(str(material.get_instance_id()))
	var mesh: Mesh = null
	if instance is MeshInstance3D:
		var mesh_instance := instance as MeshInstance3D
		mesh = mesh_instance.mesh
		if mesh != null:
			for surface in mesh.get_surface_count():
				var material := mesh_instance.get_active_material(surface)
				if material != null:
					ids.append(str(material.get_instance_id()))
			mesh = null
	elif instance is MultiMeshInstance3D and (instance as MultiMeshInstance3D).multimesh != null:
		mesh = (instance as MultiMeshInstance3D).multimesh.mesh
	elif instance is GPUParticles3D:
		var particles := instance as GPUParticles3D
		if particles.process_material != null:
			ids.append(str(particles.process_material.get_instance_id()))
		mesh = particles.draw_pass_1
	if mesh != null:
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface)
			if material != null:
				ids.append(str(material.get_instance_id()))
	return ",".join(ids)


## Reveals one group per frame. Most cost a few milliseconds once the page has
## compiled their shaders, but one model can still cost several hundred, so
## revealing several at once risked frames long enough to look like a stall.
func reveal_next() -> void:
	if shown_groups < total_groups:
		reveal_group(groups[shown_groups])
		shown_groups += 1
	drawn = false
	state = State.DRAWING


func wants_sweep() -> bool:
	if swept or sector.browser or OS.has_feature("web"):
		return false
	return not pending_variants().is_empty()


## The highest preset a start sweeps: this machine's recommendation, or the
## player's own preset if higher.
func sweep_ceiling() -> int:
	return sector.settings.warmup_ceiling()


func pending_variants() -> Dictionary[String, GameSettings]:
	var variants := RenderPipeline.warmup_variants(sweep_ceiling())
	for name in recorded_variants():
		variants.erase(name)
	return variants


## Variants already compiled for this game version, renderer and driver.
static func recorded_variants() -> PackedStringArray:
	var record := ConfigFile.new()
	if record.load(SWEEP_PATH) != OK or record.get_value("warmup", "key", "") != sweep_key():
		return PackedStringArray()
	var names: Variant = record.get_value("warmup", "variants", PackedStringArray())
	return PackedStringArray(names) if names is PackedStringArray or names is Array else PackedStringArray()


static func record_variants(names: PackedStringArray) -> void:
	var recorded := recorded_variants()
	for name in names:
		if not name in recorded:
			recorded.append(name)
	var record := ConfigFile.new()
	record.load(SWEEP_PATH)
	record.set_value("warmup", "key", sweep_key())
	record.set_value("warmup", "variants", recorded)
	record.save(SWEEP_PATH)


## Changes whenever the cached shaders and pipelines may no longer apply.
static func sweep_key() -> String:
	return ShaderPump.cache_key()


func begin_sweep() -> void:
	set_combat_light(true)
	swept = true
	sweep = pending_variants()
	state = State.SWEEP
	if show_sweep_label:
		var layer := CanvasLayer.new()
		layer.name = "SweepProgress"
		layer.layer = 100
		sweep_label = Label.new()
		sweep_label.add_theme_font_size_override("font_size", 15)
		sweep_label.add_theme_color_override("font_color", Color("ffb15c"))
		sweep_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		sweep_label.position += Vector2(24, -40)
		layer.add_child(sweep_label)
		add_child(layer)
	report_sweep(0)
	sweep_group = -1
	drawn = false


func report_sweep(done: int) -> void:
	sweep_progress = Vector2i(done, done + sweep.size() if done == 0 else sweep_progress.y)
	if is_instance_valid(sweep_label):
		sweep_label.text = "Preparing graphics... %d/%d (a step can take a few seconds)" % [sweep_progress.x, sweep_progress.y]
	sweep_progressed.emit(sweep_progress.x, sweep_progress.y)


## Applies the next preset variant and hides the scene again, so the following
## frames reveal it one material group at a time; then restores the player's settings.
func sweep_next() -> void:
	drawn = false
	if sweep.is_empty():
		finish()
		return
	sweep_current = sweep.keys()[0]
	# The player's soft-shadow filter stays: changing it would drop every
	# pipeline compiled so far (RenderPipeline.apply).
	RenderPipeline.apply_view(sector, sweep[sweep_current], false)
	sweep.erase(sweep_current)
	swept_variants += 1
	restore()
	for group: Array in groups:
		# Untyped: a group can hold an instance freed since the pass began.
		for instance: Variant in group:
			if is_instance_valid(instance):
				hidden.append(instance)
				RenderingServer.instance_set_visible(instance.get_instance(), false)
	sweep_group = 0


func reveal_group(group: Array) -> void:
	# Untyped: models replaced since the pass began (the pilot's own ship
	# once its save arrives) are freed here.
	for instance: Variant in group:
		if is_instance_valid(instance):
			RenderingServer.instance_set_visible(instance.get_instance(), instance.is_visible_in_tree())


func restore() -> void:
	for instance in hidden:
		if is_instance_valid(instance):
			RenderingServer.instance_set_visible(instance.get_instance(), instance.is_visible_in_tree())
	hidden.clear()


## A disconnect can hide and reopen the menu within one frame. Release the
## camera and geometry as soon as the menu hides, before flight can draw.
func cancel() -> void:
	requested = false
	if state != State.IDLE:
		restore()
		finish()


func finish() -> void:
	sector.main_menu.hidden.disconnect(cancel)
	if state == State.APPROACH:
		end_approach()
	if state == State.BAY:
		if bay_preview.current:
			sector.player.camera.make_current()
		bay_preview.free()
		bay_preview = null
	if state == State.SWEEP:
		restore()
		sweep.clear()
		if is_instance_valid(sweep_label):
			sweep_label.get_parent().queue_free()
		sweep_label = null
		RenderPipeline.apply_view(sector, sector.settings)
	groups.clear()
	free_probes()
	state = State.IDLE
	finished_msec = Time.get_ticks_msec()
	sector.warming_flight_view = false
	sector.update_sector_rendering()


## Ready once no pass is pending and the offline session's ships and aliens,
## which arrive with its first snapshot, have been drawn too. The session may
## not have started yet: it waits for the browser's answer about the save, and
## launching before its snapshot would compile those ships in flight.
func settled() -> bool:
	if not sector.offline or not is_instance_valid(sector.session) or sector.session.received_snapshot:
		return true
	return Time.get_ticks_msec() - finished_msec > SNAPSHOT_WAIT_MSEC


## "flying", "start" when START would launch with the offline session's world
## in place, or "menu". tools/web_shaders.mjs presses START and records flight by it.
func game_state() -> String:
	var menu := sector.main_menu
	if not sector.preflight and not menu.is_visible_in_tree():
		return "flying"
	var start := menu.start_button
	var launchable := sector.preflight and menu.is_visible_in_tree() and is_instance_valid(start) and start.is_visible_in_tree() and not start.disabled
	var world_ready := not sector.offline or (is_instance_valid(sector.session) and sector.session.received_snapshot)
	if launchable and world_ready:
		return "start"
	return "menu"


func report_state() -> void:
	var state_name := game_state()
	if state_name == reported_state:
		return
	reported_state = state_name
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.dorbitGraphics && window.dorbitGraphics.state && window.dorbitGraphics.state('%s')" % state_name, true)


func report_progress() -> void:
	var progress := Vector2i(shown_groups, total_groups)
	if progress == reported:
		return
	reported = progress
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.dorbitGraphics && window.dorbitGraphics.progress(%d, %d)" % [progress.x, progress.y], true)


func report_ready() -> void:
	reported_ready = true
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.dorbitGraphics && window.dorbitGraphics.ready()", true)
