class_name AttackHud
extends RefCounted
## HUD feedback for telegraphed attacks and the evasive burst. AttackWarning owns
## the timing; this only reads the warnings aimed at the local pilot.

const PROMPT_PIXELS := 18
## Half the evade gauge's arc, centred under the aim point between shield and hull.
const GAUGE_SPAN := 0.42


## Warnings that still endanger the local pilot, the most urgent first.
static func threats(sector: Sector) -> Array[AttackWarning]:
	var result: Array[AttackWarning] = []
	for warning: AttackWarning in sector.attack_warnings.values():
		if warning.threatens(sector.player):
			result.append(warning)
	result.sort_custom(func(a: AttackWarning, b: AttackWarning) -> bool: return a.urgency() > b.urgency())
	return result


static func prompt(hud: Control, warning: AttackWarning) -> String:
	if not warning.locked:
		return "INCOMING CHARGE" if warning.attack == Alien.Attacks.CHARGE else "INCOMING SHOT"
	if hud.sector.player.evade_available():
		return "%s  [%s]" % [warning.prompt(), GameSettings.binding_text("evade")]
	return warning.prompt()


## The prompt sits under the evade gauge, clear of a target near the aim point.
## Reserved before captions are placed.
static func prompt_rect(hud: Control, text: String) -> Rect2:
	var extent: Vector2 = hud.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PROMPT_PIXELS) + Vector2(24, 8)
	return Rect2(hud.size * 0.5 + Vector2(-extent.x * 0.5, hud.CORE_RADIUS + 27.0), extent)


static func reserve(hud: Control) -> void:
	var active := threats(hud.sector)
	if not active.is_empty() and hud.sector.player.alive:
		hud.marker_symbols.append(prompt_rect(hud, prompt(hud, active[0])))


static func draw(hud: Control) -> void:
	var player: Pilot = hud.sector.player
	if not player.alive or hud.sector.paused:
		return
	var active := threats(hud.sector)
	var bounds: Rect2 = hud.marker_bounds()
	for warning in active:
		var color: Color = hud.RED if warning.locked else hud.AMBER
		var at := warning.source()
		var point: Vector2 = hud.project(at)
		var behind := player.camera.is_position_behind(at)
		if behind or not bounds.has_point(point):
			var edge := HudFeedback.edge_marker(point, behind, hud.size * 0.5, bounds)
			var tip := Vector2(edge.x, edge.y)
			var direction := Vector2(edge.z, edge.w)
			hud.draw_edge_arrow(tip, direction, color, true)
			gauge(hud, tip - direction * 34.0, 13.0, warning, color)
		else:
			gauge(hud, point, 30.0 * hud.contact_scale, warning, color)
	if not active.is_empty():
		var text := prompt(hud, active[0])
		var rect := prompt_rect(hud, text)
		var accent: Color = hud.RED if active[0].locked else hud.AMBER
		hud.draw_rect(rect, Color(hud.DAMAGE_OUTLINE, 0.82))
		hud.draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), accent)
		hud.text_at(rect.position + Vector2(14, 4 + hud.font.get_ascent(PROMPT_PIXELS)), text, PROMPT_PIXELS, accent.lerp(Color.WHITE, 0.25))
	draw_evade(hud, not active.is_empty())


## A ring that closes while the attack winds up and stays whole once locked.
static func gauge(hud: Control, at: Vector2, radius: float, warning: AttackWarning, color: Color) -> void:
	hud.draw_arc(at, radius, 0, TAU, 40, Color(hud.DAMAGE_OUTLINE, 0.6), 6.0, true)
	hud.draw_arc(at, radius, -PI * 0.5, -PI * 0.5 + TAU * maxf(0.02, warning.progress()), 40, color, 3.0, true)


## Evade readiness beneath the aim point: refills over the cooldown, turns amber
## without enough boost energy, and names its key when it can be used.
static func draw_evade(hud: Control, threatened: bool) -> void:
	var player: Pilot = hud.sector.player
	var alpha: float = 1.0 if threatened or player.evade_cooldown > 0 else hud.core_alpha
	if alpha <= 0.01:
		return
	var center: Vector2 = hud.size * 0.5
	var ready := player.evade_available()
	var charge := 1.0 - player.evade_cooldown / float(Pilot.EVADE_COOLDOWN)
	var color: Color = hud.CYAN if ready else hud.AMBER if player.energy < Pilot.EVADE_ENERGY else hud.MUTED
	var from := PI * 0.5 + GAUGE_SPAN
	hud.draw_arc(center, hud.CORE_RADIUS, from, from - GAUGE_SPAN * 2.0, 24, hud.tone(Color(hud.DAMAGE_OUTLINE, 0.5 * alpha)), 6.5, true)
	hud.draw_arc(center, hud.CORE_RADIUS, from, from - GAUGE_SPAN * 2.0, 24, hud.tone(Color(hud.LINE, 0.85 * alpha)), 3.5, true)
	if charge > 0.0:
		hud.draw_arc(center, hud.CORE_RADIUS, from, from - GAUGE_SPAN * 2.0 * charge, 24, hud.tone(Color(color, alpha)), 3.5, true)
	if hud.ship_obscured():
		return # The boost figure already uses the space below the arc.
	var key := GameSettings.binding_text("evade")
	var width: float = hud.font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	hud.text_at(center + Vector2(-width * 0.5, hud.CORE_RADIUS + 19.0), key, 13, Color(color, alpha * (1.0 if ready else 0.6)))
