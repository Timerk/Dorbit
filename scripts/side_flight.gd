extends Node3D
## Local instruments and scenery. Only a published checkpoint can change a leg.
const Q := preload("res://scripts/side_quests.gd")
const Kit := preload("res://scripts/expedition_landmarks.gd")
const LINES := [
	["BRELL   /   There! A heartbeat under the carrier. Follow the pulse.",
	 "MARA   /   You can cut the sleeve now. Please, don’t put my name on the radio."],
	["TUG   /   Tank one sealed. Someone take a head count.",
	 "TUG   /   Twenty-one. Count again.",
	 "TUG   /   Anyone checked the engineer’s locker?",
	 "TUG   /   Twenty-two. Kid’s got his father’s boots on.",
	 "TUG   /   All hands, feet against the bulkhead. See you at Ashfall."],
	["A hammer strikes the inside of the hull.", "Two knocks. A pause. Someone draws breath.",
	 "A woman whispers, “Once more. Start where you started.”", "Twenty-two voices answer at once. “Present.”"],
]
var sites: StorySites
var job := -1
var step := 0
var map := -1
var objective := ""
var hint := ""
var hold := 0.0
var ping := 0.0
var tuning := -1
var field: MeshInstance3D
var memorial: Node3D
var bell_ending := 0


func _process(delta: float) -> void:
	var sector := sites.sector
	var data := Q.state(sector.session.combat.inventory)
	var ending := int(data.endings[Q.BELLS]) if sector.map_id == Q.BELLS and sector.session.active else 0
	if ending != bell_ending:
		update_memorial(ending)
	var active := int(data.tracked) if sector.session.active else -1
	if active < 0 and job < 0:
		return
	var current := int(data.steps[active]) if active >= 0 else 0
	if active != job or current != step or map != sector.map_id:
		if active == job and current == step + 1 and map == job:
			sector.notify(LINES[job][step])
			sites.burst(point(job, step), Q.RADIUS if job == Q.RUN else 18.0)
			sites.radio.cue("complete" if current == Q.LENGTH[job] else "link", 1.0 + step * 0.09)
		job = active
		step = current
		map = sector.map_id
		rebuild()
	if job < 0:
		return
	var destination := Q.destination(data)
	if destination != map:
		objective = "Gate to " + SectorMaps.code(SectorMaps.first_hop(map, destination))
		hint = "Set course for " + SectorMaps.MAPS[destination].name + "."
	elif step == Q.LENGTH[job]:
		objective = "Return to Outpost 01"
		hint = "Open Quests [%s] and choose an outcome in Side quests." % GameSettings.binding_text("contracts")
	else:
		instruments(sector.player, delta, not sector.paused and sector.player.alive and not sector.preflight)


static func point(index: int, leg: int) -> Vector3:
	match index:
		Q.RUN: return SectorMaps.origin(index) + Q.RINGS[leg]
		Q.BELLS: return SectorMaps.origin(index) + Q.TOWERS[Q.CHORD[leg]]
	return Q.TRANSPONDER if leg == 0 else Q.LIFEBOAT


static func append_contacts(sector: Sector, contacts: Array[Dictionary]) -> int:
	var data := Q.state(sector.session.combat.inventory)
	var index := int(data.tracked)
	if index < 0 or index != sector.map_id or data.steps[index] == Q.LENGTH[index]:
		return 0
	var leg := int(data.steps[index])
	var count := 3 if index == Q.BELLS else 1
	for i in count:
		var location := Q.TRANSPONDER
		var label := "Ferry transponder" if leg == 0 else "Search origin"
		if index == Q.RUN:
			label = "Sling ring %d" % (leg + 1)
			location = point(index, leg)
		elif index == Q.BELLS:
			label = Q.NOTES[i] + " bell"
			location = SectorMaps.origin(index) + Q.TOWERS[i]
		contacts.append({"key": "side%d_%d_%d" % [index, leg, i], "name": label,
			"position": location, "color": Q.TINT, "ship": null, "sling": index == Q.RUN,
			"unguided": index == Q.BELLS or (index == Q.RESCUE and leg == 1)})
	return count


func markers(hud: FlightHud) -> void:
	if job != map or job < 0 or step >= Q.LENGTH[job]:
		return
	if job == Q.RESCUE and step == 1:
		var distance := hud.sector.player.position.distance_to(Q.LIFEBOAT)
		if distance < 85:
			hud.marker(Q.LIFEBOAT, "LIFEBOAT", Q.TINT, false)
		elif distance > 420:
			hud.marker(Q.TRANSPONDER, "SEARCH ORIGIN", Q.TINT, false)
		return
	for contact in hud.navigation.contacts():
		if str(contact.key).begins_with("side"):
			hud.marker(contact.position, contact.name.to_upper(), Q.TINT, false)


func instruments(ship: Pilot, delta: float, audible: bool) -> void:
	if job == Q.RUN:
		objective = "Sling ring %d of 5   /   %d m/s" % [step + 1, ship.velocity.length()]
		hint = "Cross the blue ring at 50 m/s or more. Boost [%s] on approach." % GameSettings.binding_text("boost")
		return
	var note := Q.bell_at(ship.position) if job == Q.BELLS else -1
	if note != tuning:
		tuning = note
		hold = 0.0
		if note >= 0 and audible:
			sites.radio.cue("resonance", [0.7, 1.0, 1.4][note])
	var waiting: bool = job == Q.BELLS and step > 0 and note == Q.CHORD[step - 1]
	var lock := not waiting and ship.alive and Q.in_range(job, step, ship)
	hold = minf(hold + delta, Q.hold_time(job, step)) if lock else 0.0
	var progress := hold / Q.hold_time(job, step)
	field.visible = job != Q.BELLS or note >= 0
	if note >= 0:
		field.position = SectorMaps.origin(job) + Q.TOWERS[note]
	(field.material_override as ShaderMaterial).set_shader_parameter("progress", progress)
	if job == Q.BELLS:
		var played := PackedStringArray()
		for i in step:
			played.append(Q.NOTES[Q.CHORD[i]])
		objective = "All three bells   /   Four notes" if step == 0 else "  ·  ".join(played) + "  ·  ?"
		hint = "Use all three. First and last match. Keel is second. Crown never starts. Slow to 10 m/s within 36 m."
		if note >= 0 and not waiting:
			hint = "%s   /   Hold below 10 m/s   ·   %d%%" % [Q.NOTES[note], progress * 100]
			if progress >= 1 and note != Q.CHORD[step]:
				hint = "Hollow note. Try another bell. Keel is second. First and last match."
		return
	objective = "Wake the transponder" if step == 0 else "Seal the rescue sleeve"
	hint = "Stay within 32 m at 10 m/s or less.\nHold for %d s   /   %d%%" % [Q.hold_time(job, step), progress * 100]
	if step == 1:
		var offset := ship.basis.inverse() * (Q.LIFEBOAT - ship.position)
		var distance := offset.length()
		field.visible = distance < 85
		if distance >= 85:
			objective = "Pulse range   /   %d m" % distance
			var direction := "ahead" if offset.z < 0 else "behind"
			if absf(offset.y) > 0.2 * distance:
				direction += " and above" if offset.y > 0 else " and below"
			if absf(offset.x) > 0.2 * distance:
				direction += " to port" if offset.x < 0 else " to starboard"
			hint = "Signal %s. Follow the faster pulses until you get a lock." % direction
		if distance < 420 and audible:
			ping -= delta
			if ping <= 0:
				ping = clampf(distance / 260, 0.36, 1.5)
				sites.radio.cue("trace", 1.45 - ping * 0.5)


func rebuild() -> void:
	for child in get_children():
		if child != memorial:
			child.queue_free()
	hold = 0
	ping = 0
	tuning = -1
	if job < 0 or job != map or step == Q.LENGTH[job]:
		return
	var kit := Kit.new()
	if job == Q.RUN:
		for i in range(step, Q.RINGS.size()):
			kit.mount = Transform3D(Basis(Quaternion(Vector3.BACK, Q.ring_normal(i))), point(job, i))
			ring(kit, i == step)
	else:
		field = sites.survey.duplicate() as MeshInstance3D
		field.material_override = sites.survey.material_override.duplicate()
		(field.material_override as ShaderMaterial).set_shader_parameter("tint", Q.TINT)
		field.position = point(job, step)
		field.scale = Vector3.ONE * (36 if job == Q.BELLS else 32)
		add_child(field)
		if job == Q.BELLS:
			for i in Q.TOWERS.size():
				kit.mount.origin = SectorMaps.origin(job) + Q.TOWERS[i] + Vector3.DOWN * 36
				bell(kit, i)
		else:
			kit.mount.origin = point(job, step)
			rescue(kit)
	kit._finish(self)


func ring(kit: ExpeditionLandmarks, live: bool) -> void:
	for i in 32:
		var turn := Basis(Vector3.BACK, TAU * i / 32)
		var radial := turn.y
		kit._part(radial * 41, Vector3(8.2, 4, 5), Kit.STEEL, Kit.BLOCK, turn)
		kit._part(radial * 38.6, Vector3(7.5, 1.2, 6), Kit.ICE if live else Kit.BRASS, Kit.BLOCK, turn)
		if i % 4 == 0:
			kit._part(radial * 44, Vector3(6, 9, 10), Kit.FRAME, Kit.SHOULDER, turn)
			kit._part(radial * 49, Vector3(4, 2, 7), Kit.ICE if live else Kit.LAMP, Kit.BLOCK, turn)


# The pilot can return to the yard after the decision. A lit line for each
# miner spans the bells on an open channel. The silent instruments stay dark.
func update_memorial(ending: int) -> void:
	bell_ending = ending
	if is_instance_valid(memorial):
		memorial.queue_free()
	if ending == 0:
		return
	memorial = Node3D.new()
	add_child(memorial)
	memorial.position = SectorMaps.origin(Q.BELLS)
	var kit := Kit.new()
	for i in Q.TOWERS.size():
		kit.mount.origin = Q.TOWERS[i] + Vector3.DOWN * 36
		bell(kit, i, ending == 1)
	if ending == 1:
		kit.mount = Transform3D.IDENTITY
		for i in 2:
			var start: Vector3 = Q.TOWERS[i] + Vector3.DOWN * 36
			var finish: Vector3 = Q.TOWERS[i + 1] + Vector3.DOWN * 36
			for j in 11:
				var where := start.lerp(finish, (j + 1) / 12.0)
				kit._part(where, Vector3(3, 10, 3), Kit.LAMP, Kit.SHOULDER)
				kit._part(where, Vector3(6, 1, 6), Kit.ICE, Kit.BARREL)
	kit._finish(memorial)


func bell(kit: ExpeditionLandmarks, index: int, powered := true) -> void:
	var width := 28 - index * 6
	var lamp := Kit.ICE if powered else Kit.VOID
	kit._part(Vector3.ZERO, Vector3(width, 22, width), Kit.BRASS, Kit.SHOULDER)
	kit._part(Vector3.DOWN * 11, Vector3(width + 4, 2, width + 4), Kit.LAMP if powered else Kit.FRAME, Kit.BARREL)
	kit._part(Vector3.DOWN * 14, Vector3(6, 10, 6), Kit.STEEL, Kit.BARREL)
	kit._part(Vector3.DOWN * 8, Vector3(width + 1, 1, width + 1), Kit.FRAME, Kit.BARREL)
	kit._part(Vector3.UP * 8, Vector3(width * 0.8, 2, width * 0.8), Kit.STEEL, Kit.BARREL)
	for i in index + 1:
		kit._part(Vector3.UP * (12 + 3*i), Vector3(width * 0.6, 1, width * 0.6), lamp, Kit.BARREL)
	for side in [-1, 1]:
		kit._part(Vector3(side * 18, -6, 0), Vector3(3, 52, 4), Kit.FRAME)
		kit._part(Vector3(side * 18, 19, 0), Vector3(4, 3, 5), lamp)
		kit._part(Vector3(side * 16, 5, 0), Vector3(7, 7, 7), Kit.STEEL, Kit.BARREL, Basis(Vector3.BACK, PI/2))
		kit._part(Vector3(side * 10, 5, 0), Vector3(14, 2, 2), Kit.FRAME)
		kit._beam(Vector3(side * 18, -13, 0), Vector3(side * 5, -31, 0), 2, Kit.STEEL)
	kit._part(Vector3.DOWN * 31, Vector3(44, 5, 6), Kit.STEEL)


func rescue(kit: ExpeditionLandmarks) -> void:
	if step == 0:
		kit._part(Vector3.ZERO, Vector3(9, 16, 9), Kit.STEEL, Kit.BARREL)
		kit._part(Vector3.UP * 9, Vector3(14, 3, 14), Kit.LAMP, Kit.SHOULDER)
		for side in [-1, 1]:
			kit._part(Vector3.RIGHT * side * 13, Vector3(18, 1, 8), Kit.GLASS)
			kit._part(Vector3.RIGHT * side * 22, Vector3(1, 2, 9), Kit.FIRE)
		return
	kit.mount.basis = Basis(Vector3.FORWARD, 0.7)
	kit._part(Vector3.ZERO, Vector3(8, 11, 8), Kit.IVORY, Kit.SHOULDER)
	kit._part(Vector3.UP * 6, Vector3(5, 2, 5), Kit.JADE, Kit.BARREL)
	kit._part(Vector3.DOWN * 5, Vector3(9, 2, 9), Kit.RUST, Kit.BARREL)
	for i in 6:
		var turn := Basis(Vector3.UP, TAU * i / 6)
		kit._part(turn.z * 3.8, Vector3(1, 7, 1), Kit.FIRE, Kit.BLOCK, turn)
