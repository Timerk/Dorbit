extends "res://tests/encounter_test.gd"
## Flight HUD finish: pooled damage numbers, bar animation, edge-arrow math,
## glass plate pooling and the instrument entrance.


func run() -> void:
	check_edge_markers()
	check_meter()
	check_pool()
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	sector.settings.configure_input()
	await sync_physics()
	var hud := sector.hud
	var alien: Alien = sector.aliens[1]
	alien.home_position = alien.position
	sector.player.position = alien.position + Vector3(0, 0, 80)
	sector.player.look_at(alien.position)
	sector.select_target(alien)
	for frame in range(3):
		await process_frame

	var feedback := hud.feedback
	var before := feedback.spawned
	alien.take_damage(80.0, null)
	await process_frame
	await process_frame
	check(feedback.spawned == before + 1 and feedback.hit_time > 0.0, "A hit on the locked target spawns one damage number and a hit marker")
	var index := (feedback.next - 1 + HudFeedback.SIZE) % HudFeedback.SIZE
	check(feedback.texts[index] == "80", "The number shows the authoritative loss across shield and hull")
	alien.shield = alien.max_shield
	await process_frame
	check(feedback.spawned == before + 1, "Shield regeneration never spawns a number")
	alien.take_damage(alien.max_shield + alien.max_hull * 4.0, null)
	await process_frame
	await process_frame
	check(feedback.kill_time > 0.0 and not alien.alive, "A destroyed alien shows a kill confirmation")

	# Bars: the target card animates the authoritative values.
	sector.select_target(sector.aliens[2])
	await process_frame
	await process_frame
	check(hud.metered_target == sector.aliens[2] and hud.lock_time < FlightHud.LOCK_TIME, "A new lock restarts the bracket animation")
	check(is_equal_approx(hud.target_hull.shown, HudMeter.fraction(sector.aliens[2].hull, sector.aliens[2].max_hull)), "A new target's bars start at its values without a damage trail")

	# Entrance: launch replays it; the editor always shows every panel.
	hud.intro_time = 0.0
	check(hud.reveal("objectives") < 0.05 and hud.reveal("controls") < 0.05, "Panels start hidden at the beginning of the entrance")
	check(hud.reveal_offset(hud.ship_rect(), 0.0).x < 0.0 and hud.reveal_offset(hud.target_rect(), 0.0).x > 0.0, "Side cards slide in from their own screen edge")
	check(hud.reveal_offset(hud.navigation.guidance_rect(), 0.0).y < 0.0, "The top-center card slides down from the top")
	hud.intro_time = FlightHud.INTRO_TIME
	check(hud.reveal("controls") == 1.0 and hud.reveal_offset(hud.ship_rect(), 1.0) == Vector2.ZERO, "Panels settle at their saved position")
	hud.intro_time = 0.0
	hud.layout.editing = true
	check(hud.reveal("ship") == 1.0, "The HUD editor shows every panel fully")
	hud.layout.editing = false
	hud.intro_time = FlightHud.INTRO_TIME

	# Plates: one pooled glass plate per card, reused every frame.
	await process_frame
	var plates := hud.plates
	var drawn := plates.drawn()
	check(drawn.any(func(rect: Rect2): return rect.is_equal_approx(hud.ship_rect())), "The ship card has a glass plate at its screen rect")
	var pool := plates.items.size()
	for frame in range(10):
		await process_frame
	check(plates.items.size() == pool and hud.navigation.plates.used >= 1, "Plates are reused across frames on both HUD canvases")
	hud.layout.entries["ship"] = {"position": Vector2(0.5, 0.5), "scale": 1.5, "visible": true}
	await process_frame
	await process_frame
	check(plates.drawn().any(func(rect: Rect2): return rect.is_equal_approx(hud.layout.rect_for("ship"))), "A moved and scaled card's plate follows its saved layout")
	hud.layout.entries.clear()
	sector.preflight = true
	await process_frame
	await process_frame
	check(plates.used == 0 and plates.shown == 0, "Docked pilots see no flight plates")
	sector.preflight = false
	sector.queue_free()
	await process_frame
	print("HUD feedback: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_edge_markers() -> void:
	var bounds := Rect2(38, 24, 1364, 631)
	var center := Vector2(720, 450)
	var right := HudFeedback.edge_marker(Vector2(3000, 450), false, center, bounds)
	check(is_equal_approx(right.x, bounds.end.x) and is_equal_approx(right.z, 1.0), "A contact far right sits on the right edge, pointing right")
	var behind := HudFeedback.edge_marker(Vector2(3000, 450), true, center, bounds)
	check(is_equal_approx(behind.x, bounds.position.x) and behind.z < 0.0, "A contact behind the camera points the mirrored way")
	var corner := HudFeedback.edge_marker(Vector2(-5000, -5000), false, center, bounds)
	check(bounds.grow(0.01).has_point(Vector2(corner.x, corner.y)) and corner.z < 0.0 and corner.w < 0.0, "Diagonal contacts stay on the bounds toward their corner")
	var still := HudFeedback.edge_marker(center, false, center, bounds)
	check(Vector2(still.z, still.w) == Vector2.DOWN, "A contact exactly ahead and behind points down instead of nowhere")
	for angle in range(0, 360, 15):
		var direction := Vector2.RIGHT.rotated(deg_to_rad(angle))
		var edge := HudFeedback.edge_marker(center + direction * 4000.0, false, center, bounds)
		var point := Vector2(edge.x, edge.y)
		var on_edge := is_equal_approx(point.x, bounds.position.x) or is_equal_approx(point.x, bounds.end.x) or is_equal_approx(point.y, bounds.position.y) or is_equal_approx(point.y, bounds.end.y)
		if not (on_edge and bounds.grow(0.01).has_point(point)):
			check(false, "Edge arrow at %d degrees lies on the bounds" % angle)
			return
	check(true, "Edge arrows lie on the bounds in every direction")


func check_meter() -> void:
	var meter := HudMeter.new()
	check(not meter.update(1000, 1000, 0.016) and meter.shown == 1.0 and meter.ghost == 1.0, "A bar's first value shows without feedback")
	check(meter.update(600, 1000, 0.016), "A loss is reported")
	check(is_equal_approx(meter.shown, 0.6) and is_equal_approx(meter.ghost, 1.0) and meter.flash > 0.0, "Losses show instantly, leaving a ghost and a flash")
	meter.update(600, 1000, HudMeter.GHOST_HOLD * 0.5)
	check(is_equal_approx(meter.ghost, 1.0), "The ghost holds briefly")
	for step in range(120):
		meter.update(600, 1000, 1.0 / 60.0)
	check(is_equal_approx(meter.ghost, meter.shown) and meter.flash == 0.0, "The ghost then drains to the fill")
	meter.update(1000, 1000, 1.0 / 60.0)
	check(meter.shown > 0.6 and meter.shown < 1.0, "Gains fill smoothly rather than jumping")
	for step in range(120):
		meter.update(1000, 1000, 1.0 / 60.0)
	check(is_equal_approx(meter.shown, 1.0), "Gains reach the value")
	meter.update(0, 1000, 1.0 / 60.0)
	check(meter.broken > 0.0, "Emptying the bar triggers the break pulse")
	meter.snap(500, 1000)
	check(meter.shown == 0.5 and meter.ghost == 0.5 and meter.broken == 0.0, "Snapping skips feedback")
	check(HudMeter.fraction(5, 0) == 1.0 and HudMeter.fraction(-5, 10) == 0.0, "Fractions stay within the bar")


func check_pool() -> void:
	var pool := HudFeedback.new()
	for index in range(HudFeedback.SIZE + 6):
		pool.spawn(Vector3(index, 0, 0), index, Color.WHITE, 20)
	check(pool.active() == HudFeedback.SIZE and pool.world.size() == HudFeedback.SIZE, "The number pool never grows past its fixed size")
	check(pool.world[5] == Vector3(HudFeedback.SIZE + 5, 0, 0), "A full pool reuses its oldest slot")
	pool.tick(HudFeedback.LIFE * 0.5)
	check(pool.active() == HudFeedback.SIZE, "Numbers stay up for their lifetime")
	pool.tick(HudFeedback.LIFE)
	check(pool.active() == 0, "Expired numbers free their slots")
	pool.hit_time = 1.0
	pool.reset()
	check(pool.hit_time == 0.0 and pool.health.is_empty(), "Reset clears markers and remembered health")
