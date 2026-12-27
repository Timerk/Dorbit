class_name StorySites
extends Node3D
## Client-only presentation of the pilot's story chapter: the current objective site,
## the approach beacon and contact transmissions when the saved step changes.
## The server decides progress; the local scan timer only drives the display.

const GOLD := Color("ffd36b")
const COMM_SECONDS := 26.0
const OPENING_SECONDS := 8.0
const Relay := preload("res://scripts/approach_relay.gd")
const GATE_SHADER := preload("res://shaders/objective_gate.gdshader")
const BEAM_SHADER := preload("res://shaders/objective_beam.gdshader")
const FIELD_SHADER := preload("res://shaders/objective_field.gdshader")
const BURST_SECONDS := 0.9
# Gate quads extend past the hoop, which sits at 72% of the quad's radius.
const GATE_SCALE := 1.0 / 0.72
const RECORDER_GATE_RADIUS := 7.0
const BEAM_HALF_HEIGHT := 260.0
# Contact portraits for the dialogue box and Story tab, loaded on first use.
const PORTRAITS := {
	"vale": "res://assets/ui/portraits/vale.png",
	"vance": "res://assets/ui/portraits/vance.png",
	"brell": "res://assets/ui/portraits/brell.png",
	"sato": "res://assets/ui/portraits/sato.png",
}
static var portraits: Dictionary[String, Texture2D] = {}
# The controls pop-up lingers briefly after every row has been tried.
const TIPS_LINGER := 1.5
const LESSON_SECONDS := 12.0

var sector: Sector
var radio := StoryRadio.new()
var side := preload("res://scripts/side_flight.gd").new()
# The current objective: a waypoint gate or scan field, plus a locator beam.
var site: Node3D
var gate: MeshInstance3D
var field: MeshInstance3D
var field_material: ShaderMaterial
var survey: MeshInstance3D
var memory: Node3D
var beam: MeshInstance3D
var recorder: Node3D
var capsule: Node3D
var beacon: Node3D
var beacon_lamp: ShaderMaterial
var beacon_light: OmniLight3D
var beacon_lit := false
var seen_step := -1
var seen_progress := 0
var scan_seconds := 0.0
var channel := ""
var spores: Node3D
var comm := ""
# The current transmission as [contact, text] lines for the portrait dialogue box.
var comm_lines: Array = []
var comm_time := 0.0
# Transmissions waiting behind a speaker or a menu, as [text, lines, clips].
var comm_queue: Array = []
# Whether the transmission arrived behind a menu and has not been on screen yet.
var comm_unseen := false
# Rows of the current step's controls pop-up and whether each has been pressed.
var tips: Array = []
var tips_used: Array[bool] = []
var tips_linger := -1.0
var lesson := ""
var lesson_time := 0.0
var shown_lessons: Dictionary[String, bool] = {}


func _ready() -> void:
	add_child(radio)
	radio.setup(sector.audio)
	site = Node3D.new()
	add_child(site)
	gate = effect(GATE_SHADER)
	field = MeshInstance3D.new()
	field.mesh = SphereMesh.new()
	# Both scan shells scale a unit-radius sphere by the gameplay range.
	(field.mesh as SphereMesh).radius = 1.0
	(field.mesh as SphereMesh).height = 2.0
	(field.mesh as SphereMesh).radial_segments = 64
	(field.mesh as SphereMesh).rings = 32
	field_material = ShaderMaterial.new()
	field_material.shader = FIELD_SHADER
	field.material_override = field_material
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	site.add_child(field)
	survey = MeshInstance3D.new()
	survey.mesh = field.mesh
	survey.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tint := ShaderMaterial.new()
	tint.shader = FIELD_SHADER
	tint.set_shader_parameter("tint", Color("da9ef9"))
	survey.material_override = tint
	survey.scale = Vector3.ONE * ExpeditionSites.SAMPLE_RANGE
	survey.hide()
	add_child(survey)
	side.sites = self
	add_child(side)
	memory = Node3D.new()
	add_child(memory)
	memory.hide()
	SurveyArt.memory(memory)
	beam = effect(BEAM_SHADER)
	beam.scale = Vector3(2.4, BEAM_HALF_HEIGHT, 1.0)
	recorder = Node3D.new()
	var shell := MeshInstance3D.new()
	shell.mesh = BoxMesh.new()
	(shell.mesh as BoxMesh).size = Vector3(1.6, 1.0, 2.2)
	var casing := StandardMaterial3D.new()
	casing.albedo_color = Color("3a4048")
	casing.metallic = 0.85
	casing.roughness = 0.35
	shell.material_override = casing
	recorder.add_child(shell)
	var strip := MeshInstance3D.new()
	strip.mesh = BoxMesh.new()
	(strip.mesh as BoxMesh).size = Vector3(1.7, 0.16, 2.3)
	strip.material_override = glow(Color("ff9a3c"), 1.0)
	recorder.add_child(strip)
	var light := OmniLight3D.new()
	light.light_color = Color("ff9a3c")
	light.omni_range = 14.0
	light.light_energy = 2.0
	recorder.add_child(light)
	site.add_child(recorder)
	beacon = Node3D.new()
	beacon_light = OmniLight3D.new()
	beacon_lamp = Relay.new().install(beacon, beacon_light)
	beacon.position = Story.site_position(Story.STEPS[Story.BEACON_STEP])
	add_child(beacon)
	set_lit(false)
	hide_sites()


# Camera-facing shader quad. Its vertex shader turns the quad, so the cull
# bounds must cover every orientation.
func effect(shader: Shader, parent: Node3D = site) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	quad.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	var instance := MeshInstance3D.new()
	instance.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = shader
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func portrait(contact: String) -> Texture2D:
	if not portraits.has(contact):
		portraits[contact] = load(PORTRAITS[contact])
	return portraits[contact]


static func glow(color: Color, alpha: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(color, alpha)
	material.emission_enabled = true
	material.emission = color
	if alpha < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func set_lit(lit: bool) -> void:
	beacon_lit = lit
	beacon_lamp.set_shader_parameter("online", lit)
	beacon_light.visible = lit


## A compact pressure hull with window band, paired floats and a locator lamp.
## Build on first rendezvous so onboarding never pays for a later chapter.
func build_capsule() -> void:
	capsule = Node3D.new()
	site.add_child(capsule)
	var kit := ExpeditionLandmarks.new()
	kit._part(Vector3.ZERO, Vector3(5, 5, 5), kit.IVORY, kit.SHOULDER)
	kit._part(Vector3.DOWN * 2.5, Vector3(5.2, 1, 5.2), kit.RUST, kit.BARREL)
	kit._part(Vector3.UP * 2.6, Vector3(3.6, 0.6, 3.6), kit.STEEL, kit.BARREL)
	kit._part(Vector3.UP * 3.1, Vector3(1.2, 0.5, 1.2), kit.LAMP, kit.BARREL)
	for side in [-1, 1]:
		kit._part(Vector3(side * 2.4, -0.5, 0), Vector3(1, 4, 1.4), kit.BRASS, kit.SHOULDER)
	for i in 8:
		var turn := Basis(Vector3.UP, i * TAU / 8.0)
		var port := turn * Vector3(0, 1.2, 1.85)
		kit._part(port, Vector3(1.2, 1.0, 0.4), kit.VOID, kit.BLOCK, turn)
		kit._part(port + turn.z * 0.22, Vector3(0.9, 0.4, 0.1), kit.ICE, kit.BLOCK, turn)
	kit._finish(capsule)


func hide_sites() -> void:
	site.hide()
	beacon.hide()


# A short flash and expanding ring where a completed objective stood.
func burst(location: Vector3, radius: float) -> void:
	var flash := effect(GATE_SHADER, self)
	flash.position = location
	flash.scale = Vector3.ONE * radius * GATE_SCALE
	flash.set_instance_shader_parameter("burst", 0.0)
	var tween := flash.create_tween()
	tween.tween_method(func(value: float): flash.set_instance_shader_parameter("burst", value), 0.0, 1.0, BURST_SECONDS)
	tween.tween_callback(flash.queue_free)


## The seal breaks at the first collar. Let the pilot see the contamination
## travel with the exhaust until the quarantine sample is collected.
func update_spores(story: Dictionary) -> void:
	var exhaust := sector.player.exhaust
	var active := sector.map_id == SectorMaps.LAST_LIGHT and sector.player.alive and not sector.preflight and is_instance_valid(exhaust)
	if active:
		var mission: String = Story.current(story).get("id", "")
		active = mission == "yellow_flag" or (mission == "pressure_test" and story["progress"] > 0)
	if is_instance_valid(spores):
		if active and spores.get_parent() == exhaust:
			return
		spores.queue_free()
		spores = null
	if not active:
		return
	spores = Node3D.new()
	spores.name = "OrchardSpores"
	exhaust.add_child(spores)
	var fleck := SphereMesh.new()
	fleck.radial_segments = 6
	fleck.rings = 2
	fleck.radius = 0.046
	fleck.height = 0.092
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	fleck.material = material
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1.0, 0.74, 0.18, 0.0), Color(1.8, 1.17, 0.24), Color(1.0, 0.6, 0.08, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.18, 1.0])
	for nozzle in exhaust.nozzles:
		var dust := CPUParticles3D.new()
		dust.mesh = fleck
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dust.local_coords = true
		dust.position = Vector3(nozzle.x, nozzle.y, nozzle.z)
		dust.amount = 22 if sector.settings.reduce_motion else 63
		dust.lifetime = 1.15
		dust.direction = Vector3.BACK
		dust.spread = 27.0
		dust.gravity = Vector3.UP * 0.6
		dust.initial_velocity_min = 2.8
		dust.initial_velocity_max = 6.5
		dust.scale_amount_min = 0.32
		dust.color_ramp = ramp
		spores.add_child(dust)


func _process(delta: float) -> void:
	var held := sector.paused or sector.departure != null or sector.preflight or not sector.player.alive
	# Hold transmissions while menus cover the HUD, such as a step finished in Skylab.
	if not held:
		comm_time = maxf(0.0, comm_time - delta)
		if not radio.transmission.is_empty():
			comm_time = maxf(comm_time, 0.4)
		comm_unseen = false
		if comm_time == 0.0 and not comm_queue.is_empty():
			var queued: Array = comm_queue.pop_front()
			show_comm(queued[0], queued[1], queued[2])
			# Protect it from a same-frame story update until it has been drawn.
			comm_unseen = true
	var story := sector.story_state()
	update_spores(story)
	if story.is_empty():
		# A session ended; drop transmissions so the next pilot starts clean.
		if seen_step >= 0:
			radio.clear()
		seen_step = -1
		comm_queue = []
		show_comm("", [], [])
		scan_seconds = 0.0
		lesson = ""
		tips = []
		shown_lessons.clear()
		hide_sites()
		return
	observe(story)
	radio.observe_cases(SideQuests.state(sector.session.combat.inventory))
	radio.observe_journal(Expedition.state(sector.session.combat.inventory))
	radio.tick(delta, held)
	if not comm_queue.is_empty() and radio.enabled() and radio.transmission.is_empty():
		comm_time = minf(comm_time, 0.4)
	track_tips(Story.current(story), delta)
	var step := sector.story_site()
	beacon.visible = sector.map_id == 0
	if beacon_lit != (int(story["step"]) > Story.BEACON_STEP):
		set_lit(not beacon_lit)
	site.visible = not step.is_empty()
	if step.is_empty():
		scan_seconds = 0.0
		return
	var location := Story.site_position(step)
	var player := sector.player
	var inside := Story.on_site(step, player)
	if step.has("choice"):
		var next := Story.channel(player)
		if next != channel:
			channel = next
			scan_seconds = 0.0
	var previous := scan_seconds
	scan_seconds = scan_seconds + delta if inside and step["type"] == "scan" else 0.0
	if not held and step["type"] == "scan":
		if previous == 0.0 and scan_seconds > 0.0:
			radio.cue("resonance" if step.get("quiet", false) else "scan")
		elif previous > 0.0 and scan_seconds == 0.0:
			radio.cue("signal_lost")
		elif floori(scan_seconds) > floori(previous) and scan_seconds < step["required"] and not step.get("quiet", false):
			radio.cue("trace", 0.8 + 0.5 * scan_seconds / step["required"])
	site.position = location
	var scanning: bool = step["type"] == "scan"
	var extent := RECORDER_GATE_RADIUS if step["type"] == "recover" else float(step["radius"])
	update_locator(step, extent)
	gate.visible = not scanning
	field.visible = scanning
	recorder.visible = step["type"] == "recover"
	var tracking: bool = scanning and step.get("drift", false)
	if tracking and capsule == null:
		build_capsule()
	if capsule != null:
		capsule.visible = tracking
		if tracking:
			capsule.rotate(Vector3(0.2, 0.4, 0.8).normalized(), delta * 0.45)
	if scanning:
		field.scale = Vector3.ONE * float(step["radius"])
		field_material.set_shader_parameter("progress", scan_seconds / float(step["required"]))
	else:
		gate.scale = Vector3.ONE * extent * GATE_SCALE
	if recorder.visible:
		recorder.rotate_y(delta * 1.2)


func update_locator(step: Dictionary, extent: float) -> void:
	# The opening ring sits ahead of the launch bay and is visible on its own.
	beam.visible = step["id"] != "comms_check"
	(beam.material_override as ShaderMaterial).set_shader_parameter("gap", extent * 1.1 / BEAM_HALF_HEIGHT)


## Keep one instruction on screen, only while the pilot can act on it.
## Changing a target or reopening a map must not restart a dismissed lesson.
func next_lesson(step: Dictionary) -> String:
	if step.is_empty() or step.get("map", sector.map_id) != sector.map_id:
		return ""
	var id: String = step["id"]
	match id:
		"survey_run":
			if sector.autopilot.enabled:
				return ""
			var navigation := sector.hud.navigation
			if navigation.manual_waypoint and navigation.waypoint_key == "story_survey_run":
				return "survey_course"
			return id
		"dead_air":
			return id if sector.player.drive_available() and not sector.autopilot.enabled else ""
		"comms_check", "ring_scan", "thread_the_eye":
			return id
	if id == "first_contact" or not (step["type"] == "kill" or step.has("intercept")) or not is_instance_valid(sector.target):
		return ""
	var rack := sector.player.rockets
	if rack.capacity > 0 and (rack.loaded > 0 or rack.available(rack.launcher_type) > 0):
		if not rack.loading and rack.launcher_cooldown <= 0.0 and rack.target_blocker(sector.target, rack.launcher_type).is_empty():
			return "fire_rack" if rack.loaded > 0 else "load_rack"
	elif id == "heavier_resistance" and rack.single_cooldown <= 0.0 and rack.available(rack.single_type) > 0:
		if rack.target_blocker(sector.target, rack.single_type).is_empty():
			return "single_rocket"
	# The Scouts' first charge is the moment this matters; it carries its own prompt.
	var enemy := sector.target as Alien
	if id == "heavier_resistance" and enemy != null and enemy.available() and enemy.engaged and sector.player.evade_available():
		return "evade"
	return ""


func track_tips(step: Dictionary, delta: float) -> void:
	if sector.paused or sector.preflight or sector.departure != null:
		return
	var next := next_lesson(step) if sector.player.alive and sector.hud.layout.shown("tutorial") else ""
	if next != lesson:
		set_lesson(next)
	if tips.is_empty():
		return
	if tips_linger >= 0.0:
		tips_linger -= delta
		if tips_linger < 0.0:
			tips = []
	elif not sector.hud.defer_controls():
		lesson_time -= delta
		if lesson_time <= 0.0:
			tips = []


# Events rather than polled state, so a quick tap between frames still counts.
func _input(event: InputEvent) -> void:
	if sector.paused or sector.preflight or tips.is_empty() or tips_linger >= 0.0 or event.is_echo():
		return
	for index in tips.size():
		for action: String in tips[index][0]:
			if not tips_used[index] and InputMap.has_action(action) and event.is_action_pressed(action):
				tips_used[index] = true
	if not tips_used.has(false):
		tips_linger = TIPS_LINGER


## Tick a row for a control that is not an input action, such as the HUD editor.
func use_tip(action: String) -> void:
	# The step may have changed since the last frame; teach the current lesson.
	var story := sector.story_state()
	if not story.is_empty():
		observe(story)
		# The editor may open between the step update and the next flight frame.
		if lesson.is_empty() and action == HudLayout.ACTION:
			var next := next_lesson(Story.current(story))
			if next == "ring_scan":
				set_lesson(next)
	if tips.is_empty() or tips_linger >= 0.0:
		return
	for index in tips.size():
		if action in tips[index][0]:
			tips_used[index] = true
	if not tips_used.has(false):
		tips_linger = TIPS_LINGER


func set_lesson(id: String) -> void:
	lesson = id
	tips = []
	if id.is_empty() or shown_lessons.has(id):
		return
	shown_lessons[id] = true
	# Loading and firing are two states of the same lesson.
	if id in ["load_rack", "fire_rack"]:
		shown_lessons["load_rack"] = true
		shown_lessons["fire_rack"] = true
	tips = Story.CONTROLS[id]
	tips_used.clear()
	tips_used.resize(tips.size())
	tips_used.fill(false)
	tips_linger = -1.0
	lesson_time = LESSON_SECONDS


func show_comm(text: String, lines: Array, clips: Array[String]) -> void:
	comm = text
	comm_lines = lines
	if radio.enabled():
		radio.transmission = clips
	# Give longer exchanges their full reading time. A short acknowledgement
	# should release the Operations column as soon as the pilot can read it.
	comm_time = clampf(2.0 + text.length() / 15.0, OPENING_SECONDS, COMM_SECONDS) if not text.is_empty() else 0.0
	comm_unseen = sector.paused and not comm.is_empty()


func observe(story: Dictionary) -> void:
	var step := int(story["step"])
	var progress := int(story["progress"])
	if step == seen_step:
		if progress != seen_progress and site.visible and Story.current(story).get("type") == "route":
			burst(site.position, Story.current(story)["radius"])
			radio.cue("link", 1.0 + 0.08 * progress)
		seen_progress = progress
		return
	var text := ""
	var lines: Array = []
	var clips: Array[String] = []
	if seen_step >= 0 and step == seen_step + 1:
		var finished: Dictionary = Story.STEPS[seen_step]
		clips.append(StoryRadio.line(finished, "done"))
		text = Story.completion_notice(finished, story)
		lines = Story.completion_lines(finished, story)
		if finished["type"] in Story.POSITIONAL and finished["map"] == sector.map_id:
			burst(site.position, RECORDER_GATE_RADIUS if finished["type"] == "recover" else float(finished["radius"]))
		radio.cue("salvage" if finished["type"] == "recover" else "complete")
	elif not Story.complete(story):
		if seen_step >= 0: # A chapter skip supersedes the skipped objectives.
			radio.clear()
			comm_queue.clear()
			comm_unseen = false
		var next := Story.current(story)
		text = Story.transmission(next)
		lines = [[next["contact"], next["briefing"]]]
	if not Story.complete(story):
		clips.append(StoryRadio.line(Story.current(story), "briefing"))
	# Steps finished behind a menu, such as Skylab then Research, wait their turn
	# instead of replacing a transmission the pilot has not seen yet.
	if comm_time > 0.0 and not text.is_empty() and (comm_unseen or not comm_queue.is_empty() or not radio.transmission.is_empty()):
		comm_queue.append([text, lines, clips])
	elif text.is_empty() and (comm_unseen or not comm_queue.is_empty()):
		pass  # Nothing new to say, such as a skip that completes the story; keep unseen ones.
	else:
		comm_queue = []
		show_comm(text, lines, clips)
		if step == 0:
			comm_time = OPENING_SECONDS
	seen_step = step
	set_lesson("")
	seen_progress = progress
	scan_seconds = 0.0
