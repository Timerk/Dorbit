extends "res://tests/encounter_test.gd"
## Flight HUD finish: pooled damage numbers, bar animation, edge-arrow math,
## glass plate pooling and the instrument entrance.


func run() -> void:
	check_edge_markers()
	check_meter()
	check_pool()
	check_merging()
	check_hit_threshold()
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

	# Damage while paused updates the baseline instead of arriving as one lump.
	var paused_alien: Alien = sector.aliens[2]
	paused_alien.home_position = paused_alien.position
	var spawned := feedback.spawned
	sector.paused = true
	paused_alien.take_damage(60.0, null)
	await process_frame
	await process_frame
	sector.paused = false
	await process_frame
	await process_frame
	check(feedback.spawned == spawned, "Damage taken while paused shows no number on resume")

	# Notices keep their entrance while their text changes, keyed by a stable id.
	sector.client_only = true
	sector.session.status = "Reconnecting / attempt 1"
	await process_frame
	await process_frame
	var started: float = hud.notice_since["disconnected"].x
	for frame in range(4):
		await process_frame
	sector.session.status = "Reconnecting / attempt 2"
	await process_frame
	await process_frame
	check(hud.notice_since["disconnected"].x == started, "A notice whose text changes keeps its entrance state")
	sector.client_only = false
	sector.notify("First notice")
	await process_frame
	await process_frame
	var toast_start: float = hud.notice_since["toast"].x
	for frame in range(3):
		await process_frame
	sector.notify("Second notice")
	await process_frame
	await process_frame
	check(hud.notice_since["toast"].x > toast_start, "A new notification replays its entrance")
	sector.toast_time = 0

	# The local boost bar drains without damage effects.
	var boost := hud.ship_boost
	sector.player.energy = 100.0
	await process_frame
	sector.player.energy = 40.0
	await process_frame
	await process_frame
	check(boost.flash == 0.0 and boost.ghost == boost.shown and hud.hit_flash == 0.0, "Boost drain neither flashes nor leaves a damage trail")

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
	check(drawn.any(func(rect: Rect2): return rect.is_equal_approx(hud.layout.rect_for("speed"))), "The speed readout has a glass plate")
	hud.layout.entries["speed"] = {"position": Vector2(0.4, 0.3), "scale": 1.25, "visible": true}
	await process_frame
	await process_frame
	check(not hud.layout.rect_for("speed").is_equal_approx(hud.layout.speed_rect()) and plates.drawn().any(func(rect: Rect2): return rect.is_equal_approx(hud.layout.rect_for("speed"))), "The speed plate follows the readout's saved layout")
	hud.layout.entries.clear()
	# Under canvas_items stretch the plates stay in UI units, matching their cards.
	var native := root.size
	var base := root.content_scale_size
	root.content_scale_size = Vector2i(1440, 900)
	root.size = Vector2i(960, 600)
	await process_frame
	await process_frame
	check(hud.size.is_equal_approx(Vector2(1440, 900)) and plates.drawn().any(func(rect: Rect2): return rect.is_equal_approx(hud.ship_rect())), "Stretched to 960 x 600, plates keep the cards' UI rects")
	check(HudPlates.material.shader.code.contains("MODEL_MATRIX"), "The plate shader measures its rect in UI units")
	root.size = native
	root.content_scale_size = base
	await process_frame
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


func check_merging() -> void:
	var pool := HudFeedback.new()
	var first := pool.spawn(Vector3.ZERO, 40, Color.WHITE, 22, 7)
	pool.tick(0.1)
	var second := pool.spawn(Vector3.ZERO, 25, Color.WHITE, 22, 7)
	check(first == second and pool.active() == 1 and pool.texts[first] == "65" and pool.merged == 1, "Rapid hits on one alien merge into its newest number")
	check(is_equal_approx(pool.pop_scale(first), HudFeedback.POP_PEAK), "A merged number replays its pop")
	pool.tick(HudFeedback.MERGE_TIME)
	var third := pool.spawn(Vector3.ZERO, 30, Color.WHITE, 22, 7)
	check(third != first and pool.active() == 2, "A later hit starts its own number")
	check(pool.offset(third).x != pool.offset(first).x, "A new number takes another lane from its first frame")
	var other := pool.spawn(Vector3.ZERO, 10, Color.WHITE, 15, 8)
	check(other != third and pool.texts[other] == "10", "Another alien's hits never merge into this alien's numbers")
	# Sustained fire every 0.13 s: live numbers on one alien never overlap, also
	# for the largest heavy and killing numbers mid-pop. Sampled every 10 ms.
	for heavy in [false, true]:
		pool = HudFeedback.new()
		var overlap := false
		for shot in range(30):
			pool.spawn(Vector3.ZERO, 65, Color.WHITE, 22, 3, 150.0 if heavy else 0.0, heavy)
			for step in range(13):
				pool.tick(0.01)
				var boxes: Array[Rect2] = []
				for index in HudFeedback.SIZE:
					if pool.age[index] >= 0.0:
						boxes.append(pool.box(index))
				for a in boxes.size():
					for b in range(a + 1, boxes.size()):
						overlap = overlap or boxes[a].intersects(boxes[b])
		check(not overlap and pool.merged > 0, "Sustained %s fire merges or separates numbers instead of stacking them" % ("heavy" if heavy else "light"))
	# Weight, pop and fade.
	pool = HudFeedback.new()
	var light := pool.spawn(Vector3.ZERO, 10, Color.WHITE, 22, 1, 400.0)
	var big := pool.spawn(Vector3.ZERO, 140, Color.WHITE, 22, 2, 400.0)
	var killing := pool.spawn(Vector3.ZERO, 10, Color.WHITE, 22, 4, 400.0, true)
	check(pool.weight(light) < 0.1 and pool.weight(big) == 1.0 and pool.weight(killing) == 1.0, "Hit weight follows the share of the alien's health, and kills weigh fully")
	check(is_equal_approx(pool.scale(light), HudFeedback.POP_PEAK * (1.0 + HudFeedback.HEAVY_SCALE * pool.weight(light))), "A number spawns at its pop peak")
	check(pool.scale(killing) > pool.scale(big) and pool.scale(big) > pool.scale(light), "Heavy hits and kills draw larger")
	check(pool.opacity(light) == 0.0, "A number fades in from its first frame")
	pool.tick(0.05)
	var early := pool.scale(light)
	check(pool.opacity(light) == 1.0 and early < HudFeedback.POP_PEAK and early > 1.0, "The pop eases out while the number holds full opacity")
	pool.tick(HudFeedback.POP_TIME)
	check(is_equal_approx(pool.pop_scale(light), 1.0), "The pop settles to the number's size")
	pool.tick(HudFeedback.LIFE * 0.6)
	var fading := pool.opacity(light)
	pool.tick(HudFeedback.LIFE * 0.15)
	check(fading < 1.0 and pool.opacity(light) < fading and pool.opacity(light) > 0.0, "Numbers fade gently before they expire")


func check_hit_threshold() -> void:
	var hull := HudMeter.new()
	hull.update(1000, 1000, 0.016)
	var hits := 0
	var remaining := 1000.0
	for frame in range(120):
		# Radiation-like drain: about 1% of the bar per second.
		remaining -= 10.0 / 60.0
		if hull.update(remaining, 1000, 1.0 / 60.0):
			hits += 1
	check(hits == 0 and hull.flash == 0.0, "Small continuous losses never flash")
	var shots := 0
	for frame in range(60):
		remaining -= 20.0
		if hull.update(remaining, 1000, 1.0 / 60.0):
			shots += 1
	check(shots >= 3 and shots <= 5, "Repeated hits flash at most every %.2f s (%d flashes in 1 s)" % [HudMeter.HIT_INTERVAL, shots])
	var boost := HudMeter.new(false)
	boost.update(100, 100, 0.016)
	check(not boost.update(20, 100, 0.016) and boost.flash == 0.0 and boost.ghost == boost.shown and boost.broken == 0.0, "Spent resources show no damage effects")
