class_name AssaultHud
extends RefCounted
## The station assault's flight HUD: one status plate at the top centre, the
## emitter markers and their radar contacts. Stateless; FlightHud owns the canvas.

const WIDTH := 440.0
const RED := AssaultView.CRIMSON


static func state(sector: Sector) -> Dictionary:
	return sector.session.combat.assault_summary if is_instance_valid(sector.session) else {}


## Wrecked emitters stay marked while pilots can repair them.
static func recovering(data: Dictionary) -> bool:
	return not data.get("active", false) and float(data.get("setback", -1.0)) > 0.0 and not data.get("recruit", true)


static func headline(data: Dictionary) -> String:
	if data.get("frozen", false):
		return "HOLDING"
	match data["phase"]:
		"warning":
			return "LAUNCH TO DEFEND" if data["holding"] else "FIRST WAVE IN %s" % StationAssault.clock_text(StationAssault.countdown(data))
		"interval":
			return "%s IN %s" % [StationAssault.WAVES[data["wave"]]["title"], StationAssault.clock_text(StationAssault.countdown(data))]
		"fighting":
			match int(data.get("boss", {}).get("stage", 0)):
				1: return "BREAK THE HARBINGER'S SHIELD"
				2: return "BARRIER UP / DESTROY %d DRONE%s" % [data["boss"]["drones"], "" if data["boss"]["drones"] == 1 else "S"]
				3: return "HARBINGER EXPOSED / FINISH IT"
			return "%s / %d LEFT" % [StationAssault.WAVES[int(data["wave"]) - 1]["title"], data["left"]]
		"victory":
			return "OUTPOST 01 HELD"
		"defeat":
			return "DEFENSE LINE LOST"
	return "FLEET WITHDRAWN"


## The plate takes the destination card's place at Outpost 01. The waypoint
## keeps its radar mark and edge arrow.
static func showing(sector: Sector) -> bool:
	var data := state(sector)
	return sector.map_id == 0 and (recovering(data) or StationAssault.involved(data))


## A line for defenders on other maps.
static func away_notice(sector: Sector) -> String:
	var data := state(sector)
	if sector.map_id == 0 or not StationAssault.involved(data) or data["phase"] not in ["warning", "fighting", "interval"]:
		return ""
	return "OUTPOST 01 / " + ("ASSAULT IN " + StationAssault.clock_text(StationAssault.countdown(data)) if data["phase"] == "warning" else "UNDER ATTACK, WAVE %d OF %d" % [data["wave"], StationAssault.WAVES.size()])


static func draw(hud: FlightHud) -> void:
	var sector := hud.sector
	if not showing(sector) or hud.layout.editing:
		return
	var data := state(sector)
	var rescue := recovering(data)
	var phase: String = data["phase"]
	var boss: Alien = sector.aliens.get(StationAssault.FIRST_SLOT) if data.has("boss") else null
	var outcome := phase in ["victory", "defeat", "withdrawn"]
	var tint := FlightHud.GREEN if phase == "victory" else (FlightHud.AMBER if rescue or phase == "withdrawn" else RED)
	var rect := Rect2((hud.size.x - WIDTH) * 0.5, FlightHud.TOP_MARGIN, WIDTH, 100.0 if boss == null else 122.0)
	hud.panel(rect, tint, 0.9)
	var left := rect.position.x + 18.0
	var y := rect.position.y
	var note := "WAVE %d OF %d" % [maxi(1, data["wave"]), StationAssault.WAVES.size()] if phase == "fighting" else ""
	hud.label_at(Vector2(left, y + 20), "STATION ASSAULT" if not rescue else "RELAY JAMMED", 13, tint)
	if rescue:
		note = StationAssault.clock_text(StationAssault.countdown(data, "setback"))
	if not note.is_empty():
		hud.value_at(Vector2(rect.end.x - 18, y + 21), note, 15, FlightHud.INK)
	hud.title_at(Vector2(left, y + 47), headline(data) if not rescue else "REPAIR THE EMITTERS", 21, FlightHud.INK, WIDTH - 36)
	if outcome:
		var share: String = data["reward"]
		hud.text_at(Vector2(left, y + 74), "YOUR SHARE  " + share if not share.is_empty() else "No wave contribution logged", 16, tint, WIDTH - 36)
	else:
		var column := (WIDTH - 36.0) / 3.0
		var under_attack: PackedByteArray = data.get("lanes", PackedByteArray())
		for lane in StationAssault.EMITTERS.size():
			var level: float = data["repaired"][lane] if rescue else data["emitters"][lane]
			var color := emitter_color(level, rescue)
			var x := left + lane * column
			var marked: bool = lane in under_attack
			hud.label_at(Vector2(x, y + 71), StationAssault.EMITTERS[lane]["name"], 13, RED if marked else FlightHud.MUTED)
			hud.value_at(Vector2(x + column - 14.0, y + 71), "%d%%" % ceili(level * 100.0), 13, RED if marked else FlightHud.MUTED)
			var bar := Rect2(x, y + 78, column - 14.0, 6)
			hud.draw_rect(bar, hud.tone(Color(FlightHud.LINE, 0.9)))
			hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * level, bar.size.y)), hud.tone(color))
	if boss != null:
		var bar := Rect2(left, y + 102, WIDTH - 36, 5)
		var stage := int(data["boss"]["stage"])
		var fill := boss.hull / maxf(1.0, boss.max_hull) if stage == 3 else boss.shield / maxf(1.0, boss.max_shield)
		hud.draw_rect(bar, hud.tone(Color(FlightHud.LINE, 0.9)))
		hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(fill, 0.0, 1.0), bar.size.y)), hud.tone(RED if stage == 3 else FlightHud.CYAN))
	hud.marker_labels.append(rect)


static func emitter_color(level: float, rescue: bool) -> Color:
	if rescue:
		return FlightHud.GREEN
	return FlightHud.CYAN if level > 0.4 else (FlightHud.AMBER if level > 0.0 else RED)


## Threatened emitters keep an edge arrow, so every attack direction is marked.
static func draw_markers(hud: FlightHud) -> void:
	var data := state(hud.sector)
	if hud.sector.map_id != 0:
		return
	var rescue := recovering(data)
	if not rescue and (not StationAssault.involved(data) or data["phase"] not in ["warning", "interval", "fighting"]):
		return
	for lane in StationAssault.EMITTERS.size():
		var spec: Dictionary = StationAssault.EMITTERS[lane]
		if rescue:
			if data["repaired"][lane] < 1.0:
				hud.marker(spec["position"], "REPAIR %s %d%%" % [spec["name"], roundi(data["repaired"][lane] * 100.0)], FlightHud.AMBER, false)
			continue
		var level: float = data["emitters"][lane]
		if lane in data["lanes"]:
			hud.marker(spec["position"], "ATTACK / %s %d%%" % [spec["name"], ceili(level * 100.0)], RED, false)
		elif level > 0.0:
			hud.marker(spec["position"], "EMITTER " + spec["name"], FlightHud.CYAN, false, null, false)


static func emitter_note(sector: Sector) -> String:
	if recovering(state(sector)):
		return "Slow down within %d m to repair it and restore the relay." % StationAssault.REPAIR_RADIUS
	return "Shields Outpost 01. Destroy the aliens attacking it."


static func emitter_strength(sector: Sector, key: String) -> String:
	var data := state(sector)
	for lane in StationAssault.EMITTERS.size():
		if key == "emitter" + str(StationAssault.EMITTERS[lane]["name"]):
			return "%d%%" % ceili(float((data["repaired"] if recovering(data) else data["emitters"])[lane]) * 100.0)
	return ""


static func append_contacts(sector: Sector, contacts: Array[Dictionary]) -> int:
	var data := state(sector)
	if sector.map_id != 0 or not (recovering(data) or StationAssault.involved(data)):
		return 0
	for spec: Dictionary in StationAssault.EMITTERS:
		contacts.append({"key": "emitter" + spec["name"], "name": "Emitter " + str(spec["name"]).capitalize(), "position": spec["position"], "color": FlightHud.GOLD, "ship": null})
	return StationAssault.EMITTERS.size()
