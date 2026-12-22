class_name AssaultView
extends Node3D
## Client-only presentation of the station assault: the defense emitters, the
## marked attack lanes, the command ship's crimson livery and barrier, and the
## radio traffic. It draws only what the server published in assault_state.

const Kit := preload("res://scripts/expedition_landmarks.gd")
const FIELD_SHADER := preload("res://shaders/objective_field.gdshader")
const CRIMSON := Color("ff4d5e")
const ONLINE := Color("6be8ff")
const STRAINED := Color("ffb44d")
const CHEVRONS := 7
## Lane markers fade once a wave has arrived, so they never clutter the fight.
const LANE_SECONDS := 8.0
const BARRIER_RADIUS := 58.0
## Radio lines have no recordings yet, so they appear as subtitles.
const LINES := {
	"warning": ["vance", "Alien fleet inbound. They are after the defense emitters. Resupply while you can, then take up station on the marked approach."],
	"wave1": ["vance", "Second group on the scopes. Sentinels go for the emitters, Scouts go for you."],
	"wave2": ["vance", "Heavies this time. An emitter will not last long under those guns. Pull them off it."],
	"wave3": ["vance", "That is their command ship. Bring its shield down and stay clear of the bow."],
	"stage2": ["sato", "The barrier draws its power from those drones. Destroy them and it collapses."],
	"stage3": ["brell", "Barrier is gone and so are its shields. Pour everything you have into that hull."],
	"victory": ["vance", "Command ship destroyed. The rest are running. Outpost 01 is still ours, pilots. Good work."],
	"defeat": ["brell", "All three emitters are down and our relay is jammed. The station is safe. Hold beside each wreck and my drones will patch it up."],
	"withdrawn": ["vance", "The fleet has moved on. Stand down."],
}

var sector: Sector
var emitters: Array[Dictionary] = []
var chevrons: Array[MeshInstance3D] = []
var chevron_mesh: ArrayMesh
var lane_time := 0.0
var barrier: MeshInstance3D
var tethers: Array[MeshInstance3D] = []
var boss_light: OmniLight3D
var boss_glow: MeshInstance3D
var dressed: Alien
var last := {}
var clock := 0.0


func state() -> Dictionary:
	return sector.session.combat.assault_summary if is_instance_valid(sector.session) else {}


## Reacts to each published state; everything continuous happens in _process.
func observe(data: Dictionary) -> void:
	var previous := last
	last = data
	sector.hud.navigation.contact_cache_map = -1
	if (data["active"] or data["setback"] > 0.0) and emitters.is_empty():
		for spec: Dictionary in StationAssault.EMITTERS:
			emitters.append(build_emitter(spec))
	if not StationAssault.involved(data) or previous.is_empty():
		return
	var changed: bool = data["phase"] != previous.get("phase", "")
	if changed:
		lane_time = 0.0
	if data["phase"] in ["defeat", "withdrawn"] and changed:
		jump_out()
	var stage := int(data.get("boss", {}).get("stage", 0))
	if changed and data["phase"] == "fighting":
		say("wave%d" % (int(data["wave"]) - 1))
	elif changed:
		say(data["phase"])
	elif stage > 1 and stage != int(previous.get("boss", {}).get("stage", 0)):
		say("stage%d" % stage)


func say(id: String) -> void:
	if not LINES.has(id) or sector.preflight:
		return
	var line: Array = LINES[id]
	var sites := sector.story_sites
	# A story transmission finishes first. Newer battle traffic replaces older.
	sites.comm_queue = sites.comm_queue.filter(func(queued: Array) -> bool: return not ours(queued[1]))
	if sites.comm_time > 0.0 and not ours(sites.comm_lines):
		sites.comm_queue.append([line[1], [line], [] as Array[String]])
	else:
		sites.show_comm(line[1], [line], [])


static func ours(lines: Array) -> bool:
	return lines.size() == 1 and LINES.values().has(lines[0])


## Survivors leave in a flash rather than blinking out.
func jump_out() -> void:
	if sector.map_id != 0:
		return
	for enemy: Alien in sector.aliens.values():
		if StationAssault.owns(enemy) and enemy.alive and enemy.visible:
			SectorVisuals.glow(self, enemy.global_position, Vector2.ONE * minf(90.0, SectorVisuals.destruction_size(enemy) * 2.0), CRIMSON, 0.7)


func build_emitter(spec: Dictionary) -> Dictionary:
	var root := Node3D.new()
	root.name = "Emitter" + str(spec["name"]).capitalize()
	root.position = spec["position"]
	add_child(root)
	var models: Array[Node3D] = []
	for wrecked: bool in [false, true]:
		var model := Node3D.new()
		root.add_child(model)
		build_model(model, wrecked)
		models.append(model)
	models[1].rotation = Vector3(0.35, 0.2, 0.5)
	var halo := light_quad(root, ONLINE)
	halo.scale = Vector3(70, 70, 1)
	halo.set_instance_shader_parameter("star", true)
	# A faint power feed ties each emitter to the station it shields.
	var feed := light_quad(self, ONLINE)
	stretch(feed, root.position, Sector.STATION_POSITION + (root.position - Sector.STATION_POSITION).normalized() * 70.0, 5.0)
	return {"root": root, "whole": models[0], "wreck": models[1], "halo": halo, "feed": feed, "shown": 0.0}


func build_model(parent: Node3D, wrecked: bool) -> void:
	var kit := Kit.new()
	var lamp: Color = Kit.FIRE if wrecked else Kit.ICE
	kit._part(Vector3.ZERO, Vector3(7, 22, 7), Kit.VOID, Kit.BARREL)
	for y: float in [-8.0, -3.0, 2.0, 9.0]:
		kit._part(Vector3.UP * y, Vector3(8.4, 1.4, 8.4), Kit.STEEL, Kit.BARREL)
	kit._part(Vector3.UP * 13.0, Vector3(7.4, 4.0, 7.4), Kit.IVORY, Kit.SHOULDER)
	kit._part(Vector3.UP * 5.6, Vector3(7.3, 2.4, 7.3), lamp, Kit.BARREL)
	kit._beam(Vector3.DOWN * 11, Vector3.DOWN * 23, 1.3, Kit.STEEL, Kit.BARREL)
	for index in 4:
		var turn := Basis(Vector3.UP, index * TAU / 4.0 + 0.2)
		kit._beam(turn.z * 3.0, turn.z * 15.0, 1.3, Kit.FRAME)
		kit._beam(turn.z * 3.0 + Vector3.DOWN * 9, turn.z * 14.0, 0.7, Kit.BRASS)
		kit._part(turn.z * 4.2 + Vector3.DOWN * 6, Vector3(2.6, 7.0, 0.8), Kit.IVORY, Kit.BLOCK, turn)
	for index in 20:
		if wrecked and index in [2, 3, 4, 5, 11, 12, 17]:
			continue
		var turn := Basis(Vector3.UP, index * TAU / 20.0)
		kit._part(turn.z * 16.0, Vector3(4.7, 3.6, 2.0), Kit.RUST if index % 5 == 0 else Kit.IVORY, Kit.BLOCK, turn)
		kit._part(turn.z * 17.1, Vector3(3.8, 0.9, 0.4), lamp, Kit.BLOCK, turn)
	kit._finish(parent)


func light_quad(parent: Node3D, tint: Color) -> MeshInstance3D:
	var quad := SectorVisuals.effect_mesh(parent, "glow", "glow_material", Vector3.ZERO, Vector3.ONE)
	quad.set_instance_shader_parameter("tint", tint)
	return quad


## Lays a beam quad between two points.
func stretch(beam: MeshInstance3D, from: Vector3, to: Vector3, width: float) -> void:
	var along := from.direction_to(to)
	var side := along.cross(Vector3.UP if absf(along.y) < 0.95 else Vector3.RIGHT).normalized()
	beam.set_instance_shader_parameter("beam", true)
	beam.extra_cull_margin = from.distance_to(to)
	beam.transform = Transform3D(Basis(side * width, along * from.distance_to(to), side.cross(along)), (from + to) * 0.5)


func _process(delta: float) -> void:
	var data := state()
	var present: bool = data.get("active", false) or float(data.get("setback", -1.0)) > 0.0
	visible = present and sector.map_id == 0
	if not visible:
		if not present and not emitters.is_empty():
			retire()
		undress()
		return
	var still: bool = sector.settings.reduce_motion
	lane_time += delta
	if not still:
		clock += delta
	var levels: PackedFloat32Array = data["emitters"]
	var marked: PackedByteArray = data.get("lanes", PackedByteArray())
	for lane in emitters.size():
		var emitter := emitters[lane]
		var online := levels[lane] > 0.0
		emitter["whole"].visible = online
		emitter["wreck"].visible = not online
		emitter["feed"].visible = online
		if online and not still:
			emitter["whole"].rotate_y(delta * 0.35)
		# New emitters unfold at the start of a warning.
		emitter["shown"] = 1.0 if still else move_toward(emitter["shown"], 1.0, delta * 0.6)
		emitter["root"].scale = Vector3.ONE * maxf(0.02, ease(emitter["shown"], 0.4))
		var tint := ONLINE if levels[lane] > 0.4 else STRAINED
		var beat := 1.0 if still else 0.8 + 0.2 * sin(clock * (2.0 if online else 5.0) + lane)
		emitter["halo"].set_instance_shader_parameter("tint", Color(tint if online else CRIMSON, 0.55 if online else 0.4))
		emitter["halo"].set_instance_shader_parameter("opacity", beat)
		emitter["feed"].set_instance_shader_parameter("tint", Color(tint, 0.3))
	var strength := 1.0 if data["phase"] in ["warning", "interval"] else 0.0
	if data["phase"] == "fighting":
		strength = clampf(LANE_SECONDS - lane_time, 0.0, 1.0)
	draw_lanes(marked if strength > 0.0 else PackedByteArray(), still, strength)
	draw_flagship(data)


## Chevrons point down each marked approach towards its emitter.
func draw_lanes(marked: PackedByteArray, still: bool, strength: float) -> void:
	while chevrons.size() < marked.size() * CHEVRONS:
		var chevron := MeshInstance3D.new()
		chevron.mesh = chevron_shape()
		var light := StorySites.glow(CRIMSON, 0.5)
		light.cull_mode = BaseMaterial3D.CULL_DISABLED
		chevron.material_override = light
		chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(chevron)
		chevrons.append(chevron)
	for index in chevrons.size():
		var chevron := chevrons[index]
		var slot := index / CHEVRONS
		chevron.visible = slot < marked.size()
		if not chevron.visible:
			continue
		var spec: Dictionary = StationAssault.EMITTERS[marked[slot]]
		var inward: Vector3 = -(spec["outward"] as Vector3).normalized()
		var step := index % CHEVRONS
		var side := inward.cross(Vector3.UP).normalized()
		chevron.transform = Transform3D(Basis(side, inward, side.cross(inward)), spec["position"] - inward * (70.0 + step * 62.0))
		# A pulse runs towards the emitter; reduced motion keeps a steady fade.
		var run := 0.5 if still else fposmod(clock * 0.9 + step / float(CHEVRONS), 1.0)
		# Markers the pilot flies through fade before they fill the view.
		var near := smoothstep(45.0, 120.0, chevron.global_position.distance_to(sector.player.camera.global_position))
		(chevron.material_override as StandardMaterial3D).albedo_color.a = (0.2 + 0.6 * pow(run, 3.0)) * near * strength


func chevron_shape() -> ArrayMesh:
	if chevron_mesh == null:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var vertices := PackedVector3Array()
		var indices := PackedInt32Array()
		# Two crossed arrowheads, so a lane also reads from its own end.
		for turn: Basis in [Basis.IDENTITY, Basis(Vector3.UP, PI / 2.0)]:
			for index: int in [0, 3, 1, 1, 3, 2, 0, 1, 5, 1, 4, 5]:
				indices.append(vertices.size() + index)
			for point: Vector3 in [Vector3(0, 9, 0), Vector3(0, 3, 0), Vector3(14, -9, 0), Vector3(14, -3, 0), Vector3(-14, -9, 0), Vector3(-14, -3, 0)]:
				vertices.append(turn * point)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		chevron_mesh = ArrayMesh.new()
		chevron_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return chevron_mesh


func draw_flagship(data: Dictionary) -> void:
	var enemy: Alien = sector.aliens.get(StationAssault.FIRST_SLOT)
	if enemy == null or not enemy.alive or not enemy.visible or not data.has("boss"):
		undress()
		return
	if dressed != enemy:
		dress(enemy)
	var stage := int(data["boss"]["stage"])
	barrier.visible = stage == 2
	barrier.position = enemy.global_position
	boss_light.position = enemy.global_position + enemy.global_basis.y * 34.0
	boss_glow.position = enemy.global_position + enemy.global_basis.z * 40.0
	boss_glow.set_instance_shader_parameter("tint", Color(STRAINED if stage == 3 else CRIMSON, 0.75))
	var used := 0
	if stage == 2 and SectorVisuals.effects_quality(self) > 0:
		for id in StationAssault.slots(StationAssault.DRONE):
			var drone: Alien = sector.aliens.get(id)
			if drone == null or not drone.alive or not drone.visible:
				continue
			if used >= tethers.size():
				tethers.append(light_quad(self, Color(CRIMSON, 0.7)))
			tethers[used].show()
			stretch(tethers[used], drone.global_position, enemy.global_position, 4.0)
			used += 1
	for index in range(used, tethers.size()):
		tethers[index].hide()


## The Overlord hull in the invasion fleet's colours. Materials are copied, so
## ordinary Overlords and the contract preview keep theirs.
func dress(enemy: Alien) -> void:
	undress()
	dressed = enemy
	for part: MeshInstance3D in enemy.model.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(index) as BaseMaterial3D
			var paint := source.duplicate() as BaseMaterial3D
			if source.resource_name.ends_with("coated armor"):
				paint.albedo_color = Color("d8323c")
				paint.emission = Color("ff8a80")
				paint.emission_energy_multiplier = 0.55
			elif source.resource_name.ends_with("sensor emission"):
				paint.emission = Color("ffb03a")
			else:
				paint.albedo_color = Color("5a4650")
			part.set_surface_override_material(index, paint)
	if barrier == null:
		barrier = MeshInstance3D.new()
		var shell := SphereMesh.new()
		shell.radius = 1.0
		shell.height = 2.0
		barrier.mesh = shell
		var field := ShaderMaterial.new()
		field.shader = FIELD_SHADER
		field.set_shader_parameter("tint", CRIMSON)
		barrier.material_override = field
		barrier.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		barrier.scale = Vector3.ONE * BARRIER_RADIUS
		add_child(barrier)
		boss_light = OmniLight3D.new()
		boss_light.light_color = CRIMSON
		boss_light.omni_range = 130.0
		boss_light.light_energy = 6.0
		add_child(boss_light)
		boss_glow = light_quad(self, Color(CRIMSON, 0.75))
		boss_glow.scale = Vector3(75, 75, 1)
	boss_light.visible = SectorVisuals.effects_quality(self) > 0
	boss_glow.show()


func undress() -> void:
	if dressed == null:
		return
	dressed = null
	barrier.hide()
	boss_light.hide()
	boss_glow.hide()
	for tether in tethers:
		tether.hide()


func retire() -> void:
	for emitter in emitters:
		emitter["root"].queue_free()
		emitter["feed"].queue_free()
	emitters.clear()
