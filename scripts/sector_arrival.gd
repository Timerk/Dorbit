extends RefCounted
## Flight-only gate readouts. Travel stays authoritative in FlightSession.

const TITLE_TIME := 3.5
const FLASH_TIME := 0.36
const PROMPT_TIME := 0.19
const PROMPT_SIZE := Vector2(388, 64)

var age := TITLE_TIME
var destination := -1
var sealed := false
var stabilizing := false
var progress := 0.0
var title_rect := Rect2()
var prompt_rect := Rect2()
var threats: Dictionary[int, String] = {}


## Both rescues and local relays can play the warp effect. Only a crossing
## ends at the far end of a link, with the pilot alive on both sides.
func crossing(hud: FlightHud, from: Vector3i, to: Vector3i) -> void:
	age = TITLE_TIME
	progress = 0.0
	destination = -1
	stabilizing = false
	sealed = false
	if from.x != 1 or to.x != 1 or from.y == to.y:
		return
	if not SectorMaps.endpoints(to.y).has(from.y):
		return
	var gate := SectorMaps.gate_position(to.y, from.y)
	if hud.sector.player.position.distance_to(gate) <= SectorMaps.PROTECTION_RADIUS:
		age = -FLASH_TIME


func update(hud: FlightHud, delta: float, flying: bool) -> void:
	var sector := hud.sector
	title_rect = Rect2()
	prompt_rect = Rect2()
	if not flying or sector.paused or hud.layout.editing or hud.ammo_bar.slot_editing:
		age = TITLE_TIME
		progress = 0.0
		return
	if hud.combat_focus():
		age = TITLE_TIME
	else:
		age = minf(TITLE_TIME, age + delta)
	if age < TITLE_TIME or not hud.layout.shown("context") or sector.session.jump_pending:
		progress = 0.0
		return
	var nearby := -1
	for map: int in SectorMaps.links(sector.map_id, sector.open_rift):
		if sector.player.position.distance_to(SectorMaps.gate_position(sector.map_id, map)) > SectorMaps.JUMP_RADIUS:
			continue
		var prompt := hud.gate_prompt(map, true)
		stabilizing = Time.get_ticks_msec() < sector.session.prompt_after
		if not prompt.is_empty() or stabilizing:
			nearby = map
			destination = map
			sealed = prompt == "EXIT SEALED"
		break
	var goal := 1.0 if nearby >= 0 else 0.0
	progress = goal if sector.settings.reduce_motion else move_toward(progress, goal, delta / PROMPT_TIME)


func threat(map: int) -> String:
	if threats.has(map):
		return threats[map]
	var info: Dictionary = SectorMaps.MAPS[map]
	if map == 0:
		threats[map] = info["description"].get_slice(" / ", 0)
	elif GalaxyGates.is_arena(map):
		var kinds := PackedStringArray()
		for kind: String in info["aliens"]:
			if not kinds.has(kind):
				kinds.append(kind)
		threats[map] = "  /  ".join(kinds)
	else:
		threats[map] = info["description"].get_slice(" / ", 0) + "  /  " + info["description"].get_slice(" / ", 1)
	return threats[map]


## Find the highest clear row below the destination card and any tutorial.
## On a crowded custom layout the title yields to the instruments.
func upper_rect(hud: FlightHud, extent: Vector2) -> Rect2:
	var top := hud.size.y * 0.29 - extent.y * 0.5
	var rect := Rect2(Vector2((hud.size.x - extent.x) * 0.5, top).round(), extent)
	while rect.end.y <= hud.size.y * 0.5 - 64:
		if not hud.occupied(rect.grow(8)):
			return rect
		rect.position.y += 8
	return Rect2()


func draw_title(hud: FlightHud) -> void:
	if age < 0.0 or age >= TITLE_TIME:
		return
	var map := hud.sector.map_id
	var compact := hud.size.y < 740
	var room := hud.size.x - 2 * (FlightHud.DIAL_MARGIN + FlightNavigation.RADAR_SIZE.x + 10)
	var width := minf(340.0 if compact else 440.0, room)
	var rect := upper_rect(hud, Vector2(width, 96 if compact else 116))
	if not compact and not rect.has_area():
		compact = true
		rect = upper_rect(hud, Vector2(minf(340, room), 92))
	if not rect.has_area():
		# A custom layout can fill the whole upper lane. Let the existing
		# arrival notice through instead of fighting the pilot's placement.
		age = TITLE_TIME
		return
	title_rect = rect
	hud.marker_labels.append(rect)
	var reduced := hud.sector.settings.reduce_motion
	var reveal := 1.0 if reduced else ease(minf(age / 0.55, 1.0), 0.3)
	hud.fade = 1.0 if reduced else minf(reveal, smoothstep(0.0, 0.55, TITLE_TIME - age))
	var accent := HudPalette.tint("base", SectorMaps.MAPS[map]["color"])
	var center := rect.get_center()
	FlightHud.backing(hud, rect.grow_individual(64, 34, 64, 34), 0.88 * hud.fade)
	var code := SectorMaps.code(map)
	var name: String = SectorMaps.MAPS[map]["name"].get_slice(" / ", 1).to_upper()
	centered(hud, rect, 17, code, FlightHud.title_font, 20, accent)
	centered(hud, rect, rect.size.y - 40, name, FlightHud.title_font, 36 if compact else 48, FlightHud.INK)
	var y := rect.end.y - 29
	var span := rect.size.x * 0.41 * reveal
	hud.draw_line(Vector2(center.x - span, y), Vector2(center.x + span, y), hud.tone(accent), 1.0)
	hud.draw_line(Vector2(center.x - 20 * reveal, y), Vector2(center.x + 20 * reveal, y), hud.tone(StationUi.AMBER), 3.0)
	centered(hud, rect, rect.size.y - 5, threat(map), StationUi.FONT, 19, FlightHud.INK)
	hud.fade = 1.0


static func centered(hud: FlightHud, rect: Rect2, baseline: float, text: String, face: Font, pixels: int, color: Color) -> void:
	pixels = FlightHud.fit_font(face, text, pixels, rect.size.x)
	var width := face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var at := (rect.position + Vector2((rect.size.x - width) * 0.5, baseline)).round()
	hud.halo(face, at, text, -1, pixels)
	hud.draw_string(face, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, hud.tone(color))


func lower_rect(hud: FlightHud) -> Rect2:
	var bottom := hud.size.y - 94
	var x := (hud.size.x - PROMPT_SIZE.x) * 0.5
	var bar := hud.ammo_bar.get_global_rect()
	if hud.ammo_bar.visible and bar.position.y > hud.size.y * 0.5:
		bottom = minf(bottom, bar.position.y - 10)
		# A rebound or compact laser slot may put its leader under the prompt.
		var leader := hud.ammo_bar.laser_leader()
		if leader.has_area() and leader.end.x > x and leader.position.x < x + PROMPT_SIZE.x:
			bottom = minf(bottom, leader.position.y - 5)
	var rect := Rect2(Vector2(x, bottom - PROMPT_SIZE.y).round(), PROMPT_SIZE)
	if hud.layout.shown("ship") and rect.grow(6).intersects(hud.layout.rect_for("ship")):
		rect.position.y = hud.layout.rect_for("ship").position.y - rect.size.y - 8
	rect.position.y = maxf(hud.size.y * 0.5 + 50, rect.position.y)
	return rect


## The default prompt floats above the keys. A pilot-placed Notifications
## panel takes the same readout with it, including its saved scale.
func draw_prompt(hud: FlightHud, point: Vector2, width: float) -> float:
	if progress <= 0.0 or destination < 0:
		return 0.0
	var placed := hud.layout.placed("context")
	var rect := Rect2(point, Vector2(width, PROMPT_SIZE.y)) if placed else lower_rect(hud)
	var amount := smoothstep(0.0, 1.0, progress)
	var previous := hud.fade
	hud.fade = amount * previous
	rect.position.y += (1.0 - amount) * 8
	prompt_rect = hud.layout.to_screen(rect)
	hud.marker_labels.append(prompt_rect)
	var accent := HudPalette.tint("base", SectorMaps.MAPS[destination]["color"])
	var action := FlightHud.RED if sealed else StationUi.AMBER
	var pulse := 0.0 if hud.sector.settings.reduce_motion or not sealed else 0.25 * sin(hud.clock * TAU)
	hud.message_panel(rect, action, 0.85 + pulse)
	var left := rect.position.x + 14
	var top := rect.position.y
	if not sealed and not stabilizing:
		var key := GameSettings.binding_text("jump_gate")
		var key_width := clampf(StationUi.BOLD.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 16, 42, 94)
		var cap := Rect2(left, top + 11, key_width, 42)
		hud.draw_rect(cap, hud.tone(StationUi.AMBER))
		hud.draw_rect(Rect2(cap.position, Vector2(cap.size.x, 3)), hud.tone(Color("ffc580")))
		var pixels := FlightHud.fit_font(StationUi.BOLD, key, 23, key_width - 10)
		hud.draw_string(StationUi.BOLD, cap.position + Vector2(0, 21 + pixels * 0.33), key, HORIZONTAL_ALIGNMENT_CENTER, key_width, pixels, hud.tone(StationUi.DEEP))
		left = cap.end.x + 12
	var room := rect.end.x - left - 14
	var label := "EXIT SEALED" if sealed else ("GATE STABILIZING" if stabilizing else "JUMP TO")
	if sealed and HudPalette.symbols:
		label = "!  " + label
	var lead := FlightHud.title_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 12
	hud.title_at(Vector2(left, top + 28), label, 15, action)
	var name_room := room - lead
	var detail := "Clear the wave to leave" if sealed else threat(destination)
	if not GalaxyGates.is_arena(hud.sector.map_id):
		var safe := "GATE PROTECTED"
		var safe_width := FlightHud.label_font.get_string_size(safe, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		# Last Light and long bindings can need the entire second line.
		# Keep the gate state beside the name when the threat would clip.
		if FlightHud.fit_pixels(detail, 16, room - safe_width - 10) < 14:
			safe = "PROTECTED"
			safe_width = StationUi.FONT.get_string_size(safe, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			hud.text_at(Vector2(rect.end.x - 14 - safe_width, top + 28), safe, 13, FlightHud.GREEN)
			name_room -= safe_width + 10
		else:
			hud.label_at(Vector2(rect.end.x - 14 - safe_width, top + 50), safe, 12, FlightHud.GREEN)
			room -= safe_width + 10
	hud.title_at(Vector2(left + lead, top + 28), SectorMaps.MAPS[destination]["name"].to_upper(), 23, accent, name_room)
	hud.text_at(Vector2(left, top + 50), detail, 16, FlightHud.INK, room)
	hud.fade = previous
	return rect.size.y + 8 if placed else 0.0
