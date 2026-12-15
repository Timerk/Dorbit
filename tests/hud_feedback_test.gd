extends "res://tests/encounter_test.gd"
## Flight HUD finish: pooled damage numbers, bar animation, edge-arrow math,
## glass plate pooling and the instrument entrance.


func run() -> void:
	check_edge_markers()
	check_scale()
	check_radar_crossing()
	check_meter()
	check_pool()
	check_merging()
	check_hit_threshold()
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	# Don't start WAV playback on the dummy mixer during the last synchronous
	# combat and radio checks. The HUD consumes events independently of audio.
	sector.audio.muted = true
	sector.set_physics_process(false)
	sector.settings.configure_input()
	await sync_physics()
	var hud := sector.hud
	check_speed_direction()
	check_lock_clearance(hud)
	check_alert_clearance(hud)
	var bounds := Rect2(38, 24, 1364, 630)
	var operations := Rect2(32, 24, 280, 160)
	hud.marker_labels.assign([operations])
	var arrow := hud.clear_edge_point(Vector2(312, 24), bounds)
	check(arrow.y == 24 and arrow.x >= operations.end.x + 26, "A chevron clears the Operations corner on the same edge")
	var next_arrow := hud.clear_edge_point(arrow, bounds)
	check(next_arrow.y == 24 and absf(next_arrow.x - arrow.x) >= 52, "Two chevrons reserve separate space")
	hud.marker_labels.clear()
	check_contact_captions(hud)
	check_crowded_captions(hud)
	check_crossing_diamonds(hud)
	check_tower_captions(hud)
	check_hull_projection(hud)
	check_contact_opacity(hud)
	check_damage_clearance(hud)
	hud.damage_labels.clear()
	var hit_point := Vector2(700, 300)
	var digits := Vector2(54, 24)
	check(hud.damage_position(hit_point, digits) == hit_point, "The newest hit keeps its projected position")
	var prior_hit := hud.damage_position(hit_point + Vector2(8, -4), digits)
	check(prior_hit.y <= hit_point.y - digits.y - 12, "Overlapping projected hits clear each other's outlines")
	check(hud.damage_position(hit_point + Vector2(120, 0), digits).y == hit_point.y, "Hits in another column rise independently")
	var alien: Alien = sector.aliens[1]
	alien.home_position = alien.position
	sector.player.position = alien.position + Vector3(0, 0, 80)
	sector.player.look_at(alien.position)
	sector.select_target(alien)
	for frame in range(3):
		await process_frame
	check_lock_guidance(hud, alien)
	check_combat_focus(hud, alien)

	var feedback := hud.feedback
	var before := feedback.spawned
	alien.take_damage(80.0, null)
	await process_frame
	await process_frame
	check(feedback.spawned == before + 1 and feedback.hit_time > 0.0, "A hit on the locked target spawns one damage number and a hit marker")
	check(feedback.hit_strength(alien) > 0.0 and feedback.hit_strength(sector.aliens[2]) == 0.0,
		"Hit confirmation belongs to the damaged lock and cannot flash a new target")
	var index := (feedback.next - 1 + HudFeedback.SIZE) % HudFeedback.SIZE
	check(feedback.texts[index] == "80", "The number shows the authoritative loss across shield and hull")
	alien.shield = alien.max_shield
	await process_frame
	check(feedback.spawned == before + 1, "Shield regeneration never spawns a number")
	var other := HudFeedback.new()
	other.remember(alien)
	alien.take_damage(alien.max_shield + alien.max_hull * 4.0, null)
	await process_frame
	await process_frame
	check(feedback.kill_time > 0.0 and not alien.alive, "A destroyed alien shows a kill confirmation")
	check(sector.target == null and feedback.confirmation_time > 0.0, "A lethal hit that clears the lock retains its destruction caption")
	other.observe(alien, false)
	check(other.kill_time > 0.0 and other.confirmation_time == 0.0, "An unrelated death shows only the ordinary kill mark")
	var neighbor: Alien = sector.aliens[2]
	sector.select_target(neighbor)
	sector.release_destroyed_target(alien)
	check(sector.target == neighbor and feedback.destroyed_lock == null, "A former target dying cannot claim the new lock")
	feedback.remember(neighbor)
	neighbor.alive = false
	feedback.observe(neighbor, false)
	neighbor.alive = true
	feedback.remember(neighbor)
	check(feedback.confirmation_world == alien.global_position and feedback.kill_world == neighbor.global_position,
		"Another death keeps its own mark without stealing the selected confirmation")
	check_rocket_focus(hud)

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
	# Check the default desktop canvas as well as native capture canvases.
	# The intermediate 115% step used to put the slots over the chase hull.
	sector.select_target(null)
	var layer := hud.get_parent() as CanvasLayer
	for window in [Vector2i(1440, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		for stretched in [true, false]:
			if not stretched and window == Vector2i(1440, 900):
				continue # The native canvas already matches the design canvas.
			for step: float in HudScale.STEPS:
				sector.settings.hud_scale = step
				root.content_scale_size = Vector2i(1440, 900) if stretched else window
				root.size = window
				await process_frame
				await process_frame
				var label := "%dp %s %s" % [window.y, "stretched" if stretched else "native", HudScale.LABELS[HudScale.STEPS.find(step)]]
				var stretch := root.get_final_transform().get_scale().y
				var on_screen := stretch * layer.scale.x
				check(is_equal_approx(layer.scale.x, hud.ui_scale) and (hud.size * on_screen).distance_to(Vector2(window)) < 2.0, "The scaled HUD fills the %s window" % label)
				var expected := HudScale.screen_scale(Vector2(window), step, float(root.content_scale_size.y))
				check(absf(on_screen - expected) < 0.01, "The %s HUD draws at %.2f screen pixels per unit (got %.2f)" % [label, expected, on_screen])
				var contact_size: float = window.y / 900.0 * step
				check(absf(hud.caption_pixels * on_screen - 16 * contact_size) <= 1.0, "Caption text scales once at %s" % label)
				check(absf(hud.contact_scale * on_screen - contact_size) < 0.01, "Brackets track the caption scale at %s" % label)
				var area := Rect2(Vector2.ZERO, hud.size)
				var cards: Array[Rect2] = [hud.objectives_rect(), hud.navigation.radar_rect(), hud.ship_rect(), hud.navigation.guidance_rect(), hud.target_rect(), hud.ammo_bar.get_rect(), hud.layout.rect_for("speed"), hud.layout.rect_for("controls")]
				var fits := cards.all(func(card: Rect2): return area.encloses(card))
				var apart := true
				for first in range(cards.size()):
					for second in range(first + 1, cards.size()):
						apart = apart and not cards[first].intersects(cards[second])
				check(fits and apart, "Flight cards fit without overlap at %s" % label)
				# Isolate the default cards from passing contacts and their captions.
				hud.marker_symbols.clear()
				hud.marker_labels.assign(cards)
				hud.damage_labels.clear()
				var warning := hud.defense_rect(hud.size)
				hud.marker_labels.clear()
				check(warning.has_area() and warning == hud.defense_rect(hud.size)
					and warning.position.y > hud.navigation.guidance_rect().end.y,
					"Destination leaves the same warning anchor free with or without a lock at %s" % label)
				var hull := hud.projected_hull(sector.player)
				check(hull.has_area() and not hud.ammo_bar.get_rect().intersects(hull.grow(6)), "Quickslots clear the player hull at %s" % label)
				if hud.size.y < 740 and hud.ammo_bar.size.y > 100:
					check(hud.ammo_bar.get_rect().end.y >= hud.size.y - 20, "Wrapped slots use the bottom gap at %s" % label)
				var keys := hud.ammo_bar.tiles.all(func(tile: QuickslotTile): return tile.key_label.size.x > 0.0 and tile.get_global_rect().grow(0.01).encloses(tile.key_label.get_global_rect()))
				check(keys, "Quickslot keys stay visible inside their tiles at %s" % label)
	sector.settings.hud_scale = HudScale.AUTO
	root.size = native
	root.content_scale_size = base
	await process_frame
	await check_withdrawal(hud)
	await check_radiation_clearance(hud)
	sector.preflight = true
	await process_frame
	await process_frame
	check(plates.used == 0 and plates.shown == 0, "Docked pilots see no flight plates")
	check_shield_recovery(hud)
	sector.preflight = false
	check_radio_focus(hud)
	check_station_recovery(hud)
	sector.queue_free()
	await process_frame
	print("HUD feedback: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_withdrawal(hud: FlightHud) -> void:
	var nav := hud.navigation
	var prompt := hud.bound("%s or %s to lock", "cycle_target", "select_target")
	check(hud.lock_prompt_height(prompt, "2 DESTROYED") < FlightHud.TARGET_PROMPT_HEIGHT,
		"The usual lock bindings and tally share one line")
	check(hud.lock_prompt_height("Page Down or Mouse Button 4 to lock", "1234 DESTROYED") == FlightHud.TARGET_PROMPT_HEIGHT,
		"Long remapped keys get a second line instead of overlapping the tally")
	var prior_waypoint := nav.waypoint_key
	nav.waypoint_key = "station"
	var prior_shield := sector.player.shield
	for recovering in [false, true]:
		hud.combat_remaining = 0.0
		sector.player.shield = 1.0 if recovering else 0.0
		await process_frame
		await process_frame
		check(hud.shield_recovery > 0.0 if recovering else hud.shield_depleted,
			"Withdrawal fixture witnesses the shield break and first recharge")
		var plates := hud.plates.drawn()
		check(plates.has(hud.ship_rect()) and not plates.has(hud.target_rect()) and not plates.has(hud.layout.rect_for("speed")),
			"Ship status retains the strong frame through withdrawal and recharge")
		check(nav.plates.drawn().is_empty() and hud.marker_labels.has(nav.radar_rect()) and hud.marker_labels.has(nav.route_rect()),
			"The compass and radar stay reserved without competing frames")
		check(nav.map_button.visible and nav.range_more.visible and nav.range_less.visible,
			"The map and both zoom controls stay accessible with the compass folded")
	hud.layout.entries["radar"] = {"visible": true}
	await process_frame
	await process_frame
	check(nav.plates.drawn().has(nav.radar_rect()), "A saved radar keeps its panel in combat")
	hud.layout.entries.erase("radar")
	sector.player.shield = prior_shield
	hud.shield_recovery = 0.0
	hud.combat_remaining = 0.0
	nav.waypoint_key = prior_waypoint


func check_shield_recovery(hud: FlightHud) -> void:
	hud.combat_remaining = 0.0
	hud.ship_shield.primed = false
	hud.update_ship_shield(0, 1000, 0.016, true)
	check(hud.ship_tag(false).is_empty(), "Starting empty is not a witnessed break")
	hud.update_ship_shield(20, 1000, 0.016, true)
	check(hud.ship_tag(false).is_empty(), "Starting empty and charging is quiet")
	hud.update_ship_shield(1000, 1000, 1.0, true)
	hud.update_ship_shield(800, 1000, 0.016, true)
	check(hud.ship_shield.ghost > hud.ship_shield.shown, "Partial shield damage keeps the recent loss visible")
	check(hud.update_ship_shield(0, 1000, 0.016, true), "Depletion still registers a hit")
	check(hud.ship_shield.shown == 0.0 and hud.ship_shield.ghost == 0.0, "Depletion immediately empties the shield bar")
	check(hud.ship_tag(false) == "SHIELDS DOWN", "Depletion still shows the break warning")
	check(hud.ship_tag(true) == "SHIELDS DOWN", "The initial break pulse takes priority over critical hull")
	check(hud.ship_tag_alpha(false, 0.0, false) < 1.0, "The initial break warning pulses")
	check(hud.ship_tag_alpha(false, 0.0, true) == 1.0, "Reduced motion keeps the break warning steady")
	hud.update_ship_shield(0, 1000, 6.0, true)
	check(hud.combat_focus(), "The approach route stays clear after the firing timer expires with shields down")
	var peer := Pilot.new()
	peer.render_enabled = false
	sector.add_child(peer)
	peer.global_position = sector.player.global_position + Vector3.RIGHT * 60
	check(hud.contact_detail(peer), "Nearby friendly traffic retains its identity during recovery")
	peer.global_position += Vector3.RIGHT * 600
	check(not hud.contact_detail(peer), "A distant pilot keeps a marker until the recovery cue ends")
	peer.free()
	check(hud.ship_tag(false) == "SHIELDS DOWN", "The warning persists until charge returns")
	check(hud.defense_label(0.7) == "SHIELDS DOWN", "An empty shield stays visible beside aim throughout the delay")
	check(hud.defense_label(0.299) == "HULL 29%", "Critical hull overrides depletion and never rounds health up")
	check(hud.ship_tag_alpha(false, 0.0, false) == 1.0, "The depleted warning stays steady after the pulse")
	check(hud.ship_tag(true) == "HULL CRITICAL", "Critical hull takes priority after the break pulse")
	hud.update_ship_shield(1, 1000, 0.016, true)
	check(hud.defense_label(0.7).is_empty() and hud.defense_label(0.2) == "HULL 20%",
		"Recharging retires the shield cue without hiding critical hull")
	hud.update_ship_shield(83, 1000, 1.0, true)
	check(hud.combat_focus(), "Distant captions and the control strip wait for the recovery cue")
	check(hud.ship_tag(false) == "SHIELD REGEN", "Recovery remains readable one second into recharge")
	check(hud.ship_tag(true) == "HULL CRITICAL", "Critical hull takes priority over recovery")
	hud.update_ship_shield(170, 1000, 1.1, true)
	check(not hud.combat_focus(), "Recovery returns to cruise without waiting for a full shield")
	check(hud.ship_tag(false).is_empty(), "Continued regeneration does not renew the cue")
	hud.update_ship_shield(0, 1000, 0.016, true)
	hud.update_ship_shield(10, 1000, 0.016, true)
	check(hud.ship_tag(false) == "SHIELD REGEN", "A fast recovery immediately replaces the break warning")
	check(hud.ship_shield.ghost == hud.ship_shield.shown, "A fast recovery does not restore the old trail")
	hud.update_ship_shield(5, 1000, 0.016, true)
	check(hud.ship_tag(false).is_empty(), "Fresh damage cancels recovery")
	hud.update_ship_shield(0, 1000, 0.016, true)
	hud.ship_shield.primed = false
	hud.update_ship_shield(50, 1000, 0.016, true)
	check(hud.ship_tag(false).is_empty(), "A new life forgets the previous break")
	hud.update_ship_shield(0, 1000, 0.016, true)
	hud.update_ship_shield(1000, 1000, 0.016, true)
	check(hud.ship_tag(false).is_empty(), "An instant refill skips the recovery cue")
	hud.update_ship_shield(0, 1000, 0.016, true)
	hud.update_ship_shield(10, 1000, 0.016, false)
	check(hud.ship_tag(false).is_empty(), "Leaving flight suppresses recovery")


func check_radio_focus(hud: FlightHud) -> void:
	var story := {"step": Story.index("heavier_resistance"), "progress": 0}
	sector.session.active = true
	sector.session.combat.inventory = {"story": story}
	var sites := sector.story_sites
	sites.observe(story)
	var target := sector.target
	sector.target = null
	var prior_velocity := sector.player.velocity
	sector.player.velocity = Vector3.ZERO
	hud.shield_depleted = true
	check(not hud.defer_controls(), "Stopping with empty shields keeps the weapon bindings available")
	sector.player.velocity = Vector3.FORWARD * 30.0
	check(hud.defer_controls(), "The rocket lesson yields while escaping without shields")
	hud.layout.entries["tutorial"] = {"visible": true}
	check(not hud.defer_controls(), "A saved lesson stays available during escape")
	hud.layout.entries.erase("tutorial")
	hud.shield_depleted = false
	hud.shield_recovery = 1.0
	check(hud.defer_controls(), "Recharging gets a clear beat before the rocket lesson returns")
	sector.target = sector.aliens[2]
	check(not hud.defer_controls(), "Locking again restores the rocket bindings immediately")
	sector.target = null
	hud.shield_recovery = 0.0
	check(not hud.defer_controls(), "The complete lesson returns on recovery")
	sector.player.velocity = prior_velocity
	sector.target = target
	var reading := sites.comm_time
	hud.combat_remaining = 3.0
	check(hud.hold_transmission(), "The mission order takes priority over dialogue in crossfire")
	sites._process(2.0)
	check(sites.comm_time == reading, "An interrupted transmission retains its reading time")
	sector.notify("Alien destroyed. Your share: +300 credits.")
	check(hud.mission_share(story).contains("+300 CR"), "The payment fits in the order header")
	sector.notify("Alien destroyed with your AI wingman. Your share: +1250 credits.")
	check(hud.mission_share(story).contains("+1250 CR") and hud.mission_share(story).contains("AI WINGMAN"),
		"The short receipt keeps the pilot's exact share and assist")
	hud.layout.entries["context"] = {"visible": true}
	check(not hud.hold_transmission() and hud.mission_share(story).is_empty(), "A custom notification panel keeps its full content")
	hud.layout.entries.erase("context")
	sector.toast += " Hunt complete. +500 credits."
	check(hud.mission_share(story).is_empty(), "Compound rewards retain the whole announcement")
	hud.combat_remaining = 0.0
	sites._process(1.0)
	check(sites.comm_time == reading - 1.0, "Reading resumes after the escape")
	hud.combat_remaining = 3.0
	sites.observe({"step": Story.index("black_box"), "progress": 0})
	check(sites.comm_hold == 0.0 and sites.comm_queue.is_empty(), "A new objective supersedes a held order without a stale queue")
	sector.session.combat.inventory.story = {"step": Story.index("black_box"), "progress": 0}
	sites._process(StorySites.MAX_COMM_HOLD)
	check(not hud.hold_transmission(), "Continuous fire cannot silence the radio indefinitely")
	sector.session.active = false
	sector.session.combat.inventory = {}


func check_station_recovery(hud: FlightHud) -> void:
	var player := sector.player
	player.global_position = Sector.STATION_POSITION + Vector3.BACK * 89.57
	check(hud.display_metres(Sector.STATION_POSITION) == 90, "Approach and world marker use the nearest metre at 89.57 m")
	player.velocity = Vector3.ZERO
	player.time_since_hit = 8.0
	player.hull = player.max_hull * 0.29
	player.shield = player.max_shield * 0.2
	sector.target = null
	hud._process(0.016)
	sector.paused = true
	player.shield = player.max_shield * 0.4
	hud._process(2.0)
	sector.paused = false
	hud._process(3.1)
	var story := {"step": Story.index("heavier_resistance"), "progress": 0}
	sector.session.active = true
	sector.session.combat.inventory = {"story": story}
	sector.story_sites.observe(story)
	var reading := sector.story_sites.comm_time
	sector.story_sites._process(1.0)
	check(hud.combat_remaining == 0.0 and hud.shield_recovery == 0.0 and hud.combat_focus() and hud.shield_charging,
		"Station recovery outlasts the first recharge sweep when returning from a menu")
	check(not hud.layout.shown("station") and hud.layout.shown("controls") and hud.repair_prompt().begins_with(GameSettings.binding_text("repair"))
		and hud.repair_prompt().ends_with("%d CR" % sector.repair_cost()), "The early control strip can offer a bound repair with its actual price")
	check(reading > 0.0 and sector.story_sites.comm_time == reading, "An interrupted station briefing keeps its reading time")
	player.velocity = Vector3.BACK * 9.0
	check(hud.repair_prompt() == "SLOW DOWN TO REPAIR", "Repair prompts explain excess speed")
	player.velocity = Vector3.ZERO
	player.time_since_hit = 3.5
	check(hud.repair_prompt() == "REPAIR IN 2 s", "Repair prompts count down the remaining delay")
	player.reset_health()
	hud._process(0.016)
	sector.story_sites._process(1.0)
	check(not hud.combat_focus() and not hud.shield_charging and sector.story_sites.comm_time == reading - 1.0,
		"Repair releases the briefing and normal instruments without a stale recharge label")
	sector.session.active = false
	sector.session.combat.inventory = {}


func check_lock_clearance(hud: FlightHud) -> void:
	var original := hud.contact_scale
	hud.contact_scale = 1.0
	var panel := Rect2(638, 355, 290, 175)
	hud.marker_labels.assign([panel])
	hud.cards_reserved = 1
	# The second lock in a 960 x 600 fight sits just above its target panel.
	var point := Vector2(725, 331)
	var clear := true
	for step in 41:
		var progress := step / 40.0
		var spin := (1.0 - progress) * PI * 0.5
		var radius := hud.lock_radius(point, progress)
		clear = clear and radius >= 12 and point.y + radius * (sin(spin) + cos(spin)) + 3 < panel.position.y
	check(clear, "The rotating lock clears the target name for the entire acquisition")
	check(hud.lock_radius(Vector2(400, 310), 0.0) == 64 and hud.lock_radius(Vector2(400, 310), 1.0) == 25,
		"Locks with open space keep the full acquisition and orbit")
	var scout := Rect2(393, 308, 14, 4)
	check(hud.lock_radius(scout.get_center(), 1.0, scout) == 16 and hud.lock_radius(scout.get_center(), 1.0, scout.grow(35)) == 25,
		"A distant Scout gets a tighter lock without making the close-range orbit larger")
	hud.cards_reserved = 0
	hud.marker_labels.clear()
	hud.contact_scale = original


func check_alert_clearance(hud: FlightHud) -> void:
	var view := Vector2(960, 600)
	var aim := Rect2(view * 0.5, Vector2.ZERO).grow(18)
	hud.marker_symbols.assign([aim])
	var first := hud.defense_rect(view)
	check(first.has_area() and not first.intersects(aim), "The shield warning clears the compact aiming crosshair")
	hud.marker_symbols.append(first)
	check(not hud.defense_rect(view).has_area(), "An incoming lock transfers the alert to the ship card")
	hud.marker_symbols.pop_back()
	check(not hud.defense_rect(view).has_area(), "A brief opening cannot flicker the alert back on")
	hud.clock += 0.65
	check(hud.defense_rect(view) == first, "A clear warning always returns to the same anchor")
	hud.marker_symbols.append(hud.contact_symbol(first.get_center(), Rect2(), true))
	check(not hud.defense_rect(view).has_area(), "An unselected threat can cross the warning without losing its marker")
	hud.clock += 0.65
	hud.marker_symbols.clear()
	hud.marker_labels.assign([Rect2(Vector2.ZERO, view)])
	check(not hud.defense_rect(view).has_area(), "An obstructed warning yields to custom instruments")
	hud.defense_blocked_until = 0.0
	hud.marker_labels.clear()
	hud.marker_symbols.clear()


func check_speed_direction() -> void:
	var facing := Basis.from_euler(Vector3(0.6, PI / 2, 0))
	for course: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.BACK + Vector3.RIGHT]:
		var velocity := facing * course * 67.0
		check(FlightHud.speed_direction(velocity, facing).is_equal_approx(course.normalized()), "Speed cue follows ship-relative travel %s" % course)
	for vertical: Vector3 in [Vector3.UP, Vector3.DOWN]:
		check(FlightHud.speed_direction(facing * (vertical * 5 + Vector3.LEFT), facing) == vertical, "Vertical flight stays distinct from forward and reverse")
	check(FlightHud.speed_direction(Vector3.BACK * 0.49, Basis.IDENTITY) == Vector3.ZERO, "No cue when speed rounds to zero")
	check(FlightHud.speed_direction(Vector3.BACK * 0.5, Basis.IDENTITY) == Vector3.BACK, "Reverse appears at the first displayed metre per second")


func check_scale() -> void:
	check(is_equal_approx(HudScale.auto(1080), 1.0) and is_equal_approx(HudScale.auto(1440), 4.0 / 3.0) and is_equal_approx(HudScale.auto(2160), 2.0), "Auto HUD size is 1.0 at 1080p, 1.33 at 1440p and 2.0 at 2160p")
	# The shipped 1440 x 900 canvas_items stretch already scales with height on 16:9.
	for height in [1080, 1440, 2160]:
		var window := Vector2(height * 16.0 / 9.0, height)
		check(is_equal_approx(HudScale.layer_scale(window, height / 900.0), 1.0), "Auto adds no layer scale over the stretch at %dp" % height)
		check(is_equal_approx(HudScale.layer_scale(window, height / 900.0, 1.15), 1.15), "A step scales the stretched HUD at %dp" % height)
	# A width-limited window (stretch below height / 900) still gets the height's size.
	check(is_equal_approx(HudScale.layer_scale(Vector2(1280, 1024), 1280.0 / 1440.0), 1.28), "Auto grows the HUD on a narrow 1280 x 1024 window")
	# Harnesses that make the UI base the window size keep 1:1 units at Auto.
	check(is_equal_approx(HudScale.layer_scale(Vector2(2560, 1440), 1.0, HudScale.AUTO, 1440), 1.0), "A 1:1 UI base keeps Auto at 1.0")
	check(is_equal_approx(HudScale.layer_scale(Vector2(960, 600), 1.0), 1.0), "Auto never shrinks a small window's HUD below its stretch")
	# Growth stops where the HUD would get less than 960 x 600 units of room.
	check(is_equal_approx(HudScale.layer_scale(Vector2(1280, 720), 1.0, 1.3, 720), 1.2), "Large steps stop at the minimum HUD area")
	check(is_equal_approx(HudScale.layer_scale(Vector2(1920, 1080), 1.2, 0.8), 0.8), "Small steps shrink the HUD")
	check(HudScale.valid_step(1.15) and not HudScale.valid_step(1.7) and not HudScale.valid_step("1"), "Only listed steps load from settings")
	var settings := GameSettings.new()
	var path := OS.get_user_data_dir().path_join("hud-scale-test.cfg")
	settings.hud_scale = 1.3
	settings.save(path)
	var loaded := GameSettings.new()
	loaded.load_from(path)
	DirAccess.remove_absolute(path)
	check(loaded.hud_scale == 1.3, "The HUD scale setting persists")


func check_combat_focus(hud: FlightHud, alien: Alien) -> void:
	var nav := hud.navigation
	var selected := nav.destination()
	check(not hud.combat_focus(), "Selecting without firing leaves the full HUD")
	sector.auto_fire = true
	hud._process(0.01)
	check(hud.combat_focus() and nav.fold_guidance(selected), "Firing folds guidance for a visible lock")
	check(hud.in_threat_range(alien, alien.laser_range) and not hud.in_threat_range(alien, alien.laser_range + 1),
		"Threat emphasis uses the alien's own range")
	var hull := Rect2(300, 240, 100, 60)
	var symbol := hud.contact_symbol(hull.get_center(), hull, true)
	var outline := 4.4 * hud.contact_scale
	for outward: Vector2 in FlightHud.DIAMOND_TIPS:
		var tip := hud.contact_tip(symbol, hull, outward, outline)
		var edge := hull.get_center() + outward * hull.size * 0.5
		check(outward.dot(tip[1] - tip[0]) > hud.contact_scale, "A nearby threat keeps a visible chevron")
		check(outward.dot(tip[0] - edge) >= outline * 0.5 - 0.001, "The threat outline clears the hull")
	var charge := alien.shield
	alien.shield = 0.0
	check(hud.hull_exposed(alien), "A depleted target gets filled lock corners")
	alien.returning = true
	check(not hud.hull_exposed(alien) and not hud.in_threat_range(alien, 10),
		"A returning alien is neither vulnerable nor threatening")
	alien.returning = false
	alien.shield = charge
	check(not hud.hull_exposed(alien), "Charge restores the open lock corners")
	var original := alien.global_position
	for panel in ["objectives", "radar"]:
		var center := hud.layout.rect_for(panel).get_center()
		alien.global_position = sector.player.camera.project_position(center * hud.ui_scale, 80)
		check(not nav.fold_guidance(selected), "A lock behind %s retains turn guidance" % panel)
	alien.global_position = original
	check(not nav.fold_guidance(nav.safe_contact), "Combat preserves radiation guidance")
	check(hud.contact_detail(alien) and not hud.contact_detail(sector.aliens[2]), "The lock takes priority over passing contacts")
	check(hud.primary_threat() == null, "A lock needs no second priority caption")
	var other := sector.aliens[2]
	var previous_position := other.global_position
	var camera := sector.player.camera
	var card := hud.target_rect()
	var station := hud.layout.rect_for("station")
	var home := nav.contacts()[0]
	check(not nav.route_strip(home), "A live lock keeps the existing bracket and turn guidance rules")
	sector.target = null
	check(nav.route_strip(home) and nav.route_rect().size.y < nav.guidance_rect().size.y,
		"After losing a lock the fallback destination leaves more space for threats")
	var gate := {"key": "gate1", "position": sector.player.global_position}
	check(not nav.route_strip(gate), "A gate in reach keeps the full jump binding")
	gate.position += Vector3.RIGHT * 300
	check(nav.route_strip(gate), "A distant exit folds like the station")
	for direction: Vector3 in [Vector3.BACK, Vector3.FORWARD, Vector3(1, -1, -1)]:
		var instruction := FlightNavigation.turn_hint(direction, true)
		var pixels := FlightHud.fit_pixels(instruction, 14, 132)
		check(StationUi.FONT.get_string_size(instruction, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x <= 132,
			"Escape instruction fits beside signed height: " + instruction)
	check(not nav.route_strip(nav.safe_contact), "Re-entry retains the full emergency destination")
	hud.layout.entries["guidance"] = {"visible": true}
	check(not nav.route_strip(home), "Saved guidance keeps its full presentation")
	hud.layout.entries.erase("guidance")
	sector.autopilot.enabled = true
	check(not nav.route_strip(home), "The active autopilot keeps its destination card")
	sector.autopilot.enabled = false
	var prompt := hud.target_rect()
	check(prompt.end == card.end and prompt.size.y < card.size.y, "Between locks only the next lock prompt remains at the foot of the target card")
	check(hud.layout.rect_for("station") == station, "Clearing a lock keeps repair controls still")
	var grace := hud.combat_remaining
	hud.combat_remaining = 0.0
	check(not nav.route_strip(home), "Cruise restores the full destination")
	check(hud.target_rect() == prompt and hud.layout.rect_for("station") == station,
		"The timer expiring between locks does not expand the idle target card or shift repair controls")
	hud.layout.editing = true
	check(hud.target_rect() == hud.target_slot() and hud.target_rect().size.y == FlightHud.CARD_HEIGHT,
		"The editor still exposes the full lock instrument")
	var placed := Rect2(Vector2(24, 132), hud.target_slot().size)
	hud.layout.store_rect("target", placed)
	hud.layout.editing = false
	hud.combat_remaining = grace
	check(hud.layout.rect_for("target").is_equal_approx(placed), "A target card moved in the editor keeps its full dimensions during recovery")
	hud.layout.entries.erase("target")
	alien.global_position = camera.project_position(hud.size * hud.ui_scale * 0.5, 65)
	other.global_position = camera.project_position(hud.size * hud.ui_scale * 0.5, 95)
	hud.combat_contact = hud.primary_threat()
	check(hud.combat_contact == alien and hud.contact_detail(alien) and not hud.contact_detail(other),
		"After destroying a lock, only the nearest visible threat gains a caption")
	other.global_position = camera.project_position(hud.size * hud.ui_scale * 0.5, 63)
	check(hud.primary_threat() == alien, "A near tie does not flicker between two threats")
	other.global_position = camera.project_position(hud.size * hud.ui_scale * 0.5, 35)
	check(hud.primary_threat() == other, "A closing threat can take priority")
	hud.layout.entries["ship"] = {"position": Vector2(0.5, 0.5), "scale": 1.5, "visible": true}
	hud.marker_labels.assign([hud.layout.rect_for("ship")])
	hud.cards_reserved = 1
	hud.combat_contact = other
	alien.global_position = camera.project_position(hud.size * hud.ui_scale * Vector2(0.8, 0.5), 65)
	check(hud.primary_threat() == alien, "A nearer threat behind enlarged Ship Status yields to a visible one")
	hud.layout.entries.erase("ship")
	hud.marker_labels.clear()
	hud.cards_reserved = 0
	check(hud.primary_threat() == other, "Clearing the obstructing card restores the nearer threat")
	other.global_position = previous_position
	alien.global_position = original
	sector.target = alien
	hud.combat_contact = null
	check(hud.target_rect() == card, "Reacquiring a lock immediately restores the meters")
	hud.layout.editing = true
	check(not hud.combat_focus() and not nav.fold_guidance(selected), "Layout editing restores the instruments")
	hud.layout.editing = false
	sector.auto_fire = false
	hud._process(0.5)
	check(hud.combat_focus(), "The layout holds through a brief target change")
	hud._process(4.0)
	check(not hud.combat_focus(), "Instruments return after disengagement")
	check(not hud.in_threat_range(alien, 10), "Cruise restores ordinary contact weights")
	var prior_waypoint := nav.waypoint_key
	var prior_position := sector.player.global_position
	nav.waypoint_key = "station"
	sector.player.global_position = Sector.STATION_POSITION + Vector3.BACK * 90
	check(hud.approaching_outpost(), "The bay approach quiets unrelated gate names after disengagement")
	nav.waypoint_key = "gate1"
	check(not hud.approaching_outpost(), "Selecting a gate restores its caption inside station range")
	nav.waypoint_key = prior_waypoint
	sector.player.global_position = prior_position
	var patrol := sector.aliens[2]
	var location := patrol.global_position
	var zoom := nav.range_index
	patrol.global_position = sector.player.global_position + Vector3.RIGHT * 1200
	nav.range_index = 1
	check(not hud.contact_detail(patrol), "Distant patrols keep just their diamonds at cruise range")
	nav.range_index = 3
	check(hud.contact_detail(patrol), "A wider radar range identifies distant patrols")
	nav.range_index = zoom
	patrol.global_position = location
	var near := FlightNavigation.radar_offset(Vector2(0, -50), 500)
	check(near.y < -15 and near.x == 0, "Close contacts clear the pilot while preserving bearing")
	check(FlightNavigation.radar_offset(Vector2.ZERO, 500) == Vector2.ZERO, "An overhead contact stays centered")
	check(FlightNavigation.radar_offset(Vector2(300, 400), 500).is_equal_approx(Vector2(0.6, 0.8) * 58), "The range boundary stays fixed")
	for span in FlightNavigation.RANGES:
		var ahead := FlightNavigation.radar_offset(Vector2.UP * span, span)
		check(ahead.y - 9 > FlightNavigation.HEADING_TIP.y + 6, "A pulsing lock directly ahead clears the heading cue at %d m" % span)


func check_rocket_focus(hud: FlightHud) -> void:
	sector.select_target(null)
	var rockets := sector.player.rockets
	var saved := rockets.state()
	var snapshot := saved.duplicate()
	snapshot["capacity"] = 3
	snapshot["loading"] = true
	rockets.apply_state(snapshot)
	sector.session.combat.request_rocket("single")
	hud._process(0.01)
	check(not hud.combat_focus(), "Loading and a rejected rocket request leave navigation open")
	# A lethal shot can lose its lock before the owner's next snapshot.
	snapshot["single_cooldown"] = 1.9
	rockets.apply_state(snapshot)
	hud._process(0.01)
	check(not sector.auto_fire and hud.combat_focus(), "A confirmed rocket starts focus even after the lock clears")
	hud._process(1.0)
	check(hud.combat_remaining == 2.0, "Seeing the same cooldown again does not restart focus")
	snapshot["single_cooldown"] = 0.9
	snapshot["loading"] = false
	snapshot["launcher_cooldown"] = 2.9
	rockets.apply_state(snapshot)
	hud._process(0.01)
	check(hud.combat_remaining == 3.0, "An independent launcher volley renews focus")
	rockets.apply_state(saved)
	hud._process(3.1)
	check(not hud.combat_focus(), "Rocket-only focus expires after disengagement")


func check_radar_crossing() -> void:
	var items: Array[FlightNavigation.RadarBlip] = []
	for i in 9:
		var item := FlightNavigation.RadarBlip.new()
		item.selected = i == 1
		item.radius = 9.0 if item.selected else 4.2
		item.ink_radius = 8.75 if item.selected else (3.0 if i < 5 else 2.5)
		items.append(item)
	var closest := INF
	var largest_move := 0.0
	var lock_error := 0.0
	var max_offset := 0.0
	for frame in 300:
		var t := frame / 60.0
		var previous := PackedVector2Array()
		for i in items.size():
			previous.append(items[i].point)
			var j := i - 5
			var ship := Vector2(24 * sin(0.95 * t + 1.4 * i), -33 - 10 * i)
			if i >= 5:
				ship = Vector2(32 * sin(1.2 * t + 2.5 * j), -22 - 9 * j)
			items[i].place(FlightNavigation.radar_offset(ship, 500), exp(-9.0 / 60))
		FlightNavigation.separate_blips(items)
		for i in items.size():
			var a := items[i]
			if a.selected:
				lock_error = maxf(lock_error, a.point.distance_to(a.anchor))
			max_offset = maxf(max_offset, a.point.distance_to(a.anchor))
			if frame:
				largest_move = maxf(largest_move, previous[i].distance_to(a.point))
			for j in i:
				var b := items[j]
				var ink := 8.75 + 3.0 if a.selected or b.selected else 6.0
				closest = minf(closest, a.point.distance_to(b.point) - ink)
	check(max_offset < 18.01, "Contacts stay within one ring diameter of their bearing")
	check(lock_error < 4.01, "The selected ring encloses the true projection")
	check(closest > 0.25, "Nine crossing symbols retain a gap between their painted edges (%f)" % closest)
	check(largest_move < 5.0, "Crossings do not swap symbols between frames (%f)" % largest_move)
	# In the longer replay the first ally passes through a cluster near the
	# bow at 7.7 s. Include the elevation offsets and the full lock pulse.
	closest = INF
	for frame in 540:
		var t := frame / 60.0
		for i in items.size():
			var j := i - 5
			var ship := Vector2(24 * sin(0.95 * t + 1.4 * i), -33 - 10 * i)
			var height := 10 * cos(0.92 * t + 2.3 * i)
			if j >= 0:
				ship = Vector2(32 * sin(1.2 * t + 2.5 * j), -22 - 9 * j)
				height = 11 * cos(1.48 * t - j)
			var anchor := FlightNavigation.radar_offset(ship, 500) + Vector2.UP * height * FlightNavigation.BLIP_LIMIT / 500.0
			items[i].place(anchor, 0.0 if frame == 0 else exp(-9.0 / 60))
		FlightNavigation.separate_blips(items)
		for i in items.size():
			var a := items[i]
			for j in i:
				var b := items[j]
				closest = minf(closest, a.point.distance_to(b.point) - a.ink_radius - b.ink_radius)
	check(closest > 0.25, "Elevated targets keep their ink clear of nearby allies (%f)" % closest)
	items.resize(2)
	for item in items:
		item.place(Vector2(0, -58), 0.0)
	FlightNavigation.separate_blips(items)
	check(items[0].point.length() <= 58.01 and items[0].point.distance_to(items[1].point) > 12, "Stacked contacts separate inside the range boundary")
	items[0].place(Vector2.ZERO, 0.0)
	FlightNavigation.separate_blips(items)
	check(items[0].point.length() >= 11, "An overhead contact clears the pilot arrow")
	items[0].place(Vector2(30, 0), 0.001)
	FlightNavigation.separate_blips(items)
	check(items[0].point == items[0].anchor, "An isolated blip returns to its precise anchor")

	# At wide range an isolated flyby passes through the pilot glyph.
	items.resize(1)
	items[0].selected = true
	items[0].radius = 9.0
	for frame in range(-18, 19):
		var anchor := FlightNavigation.radar_offset(Vector2(8, frame * 100.0 / 60.0), 2400)
		items[0].place(anchor, 0.0 if frame == -18 else exp(-9.0 / 60))
		FlightNavigation.separate_blips(items)
		if frame == 0:
			check(items[0].point.is_equal_approx(anchor), "An abeam lock stays centred on the bearing in a close pass")
	items[0].selected = false
	items[0].radius = 4.2
	items.append(FlightNavigation.RadarBlip.new())
	items[1].radius = 4.2
	items[0].place(FlightNavigation.radar_offset(Vector2(1.5, -45), 500), 0.0)
	items[1].place(FlightNavigation.radar_offset(Vector2(7.5, -45), 500), 0.0)
	FlightNavigation.separate_blips(items)
	check(items[0].point.x > 0 and items[1].point.x > 0, "Both allies stay to starboard when the nearer one is almost dead ahead")
	check(items[0].point.distance_to(items[1].point) > 6, "The two near-axis allies stay distinct")
	for i in 2:
		items.append(FlightNavigation.RadarBlip.new())
		items.back().radius = 4.2
	for item in items:
		item.place(Vector2(0, -2.32), 0.0)
	FlightNavigation.separate_blips(items)
	var nearest := INF
	for i in items.size():
		for j in i:
			nearest = minf(nearest, items[i].point.distance_to(items[j].point))
	check(nearest > 5.0, "Co-located allies above the pilot fan around its arrow")


func check_lock_guidance(hud: FlightHud, alien: Alien) -> void:
	var nav := hud.navigation
	nav.sync_waypoint()
	var selected := nav.destination()
	var camera := sector.player.camera
	var original := alien.global_position
	alien.global_position = camera.to_global(Vector3(0, 0, -80))
	check(nav.compact_guidance(selected), "An on-screen lock only needs bearing and height guidance")
	check(not nav.compact_guidance(nav.safe_contact), "Re-entry keeps full guidance even with a visible lock")
	hud.layout.editing = true
	check(not nav.compact_guidance(selected), "The editor keeps the full destination card")
	hud.layout.editing = false
	alien.global_position = camera.to_global(Vector3(200, 0, -40))
	check(not nav.compact_guidance(selected), "A target beyond the side edge restores full guidance")
	var edge := Vector2(hud.marker_bounds().end.x, hud.size.y * 0.5)
	alien.global_position = camera.project_position((edge - Vector2(2, 0)) * hud.ui_scale, 80)
	check(not nav.compact_guidance(selected), "A lock grazing the edge keeps the arrow and full guidance")
	alien.global_position = camera.project_position((edge - Vector2(60, 0)) * hud.ui_scale, 80)
	check(nav.compact_guidance(selected), "The compact card returns once the lock moves clear of the edge")
	alien.global_position = camera.project_position((edge - Vector2(2, 0)) * hud.ui_scale, 80)
	check(nav.compact_guidance(selected), "An approaching lock keeps its brackets until it actually leaves")
	alien.global_position = camera.to_global(Vector3(0, 0, 80))
	check(not nav.compact_guidance(selected), "A target behind the pilot restores full guidance")
	alien.global_position = original


func check_hull_projection(hud: FlightHud) -> void:
	var camera := sector.player.camera
	var ally := Pilot.new()
	sector.add_child(ally)
	ally.global_transform = camera.global_transform.translated_local(Vector3(0, 0, -14))
	var near_hull := hud.projected_hull(ally)
	check(near_hull.has_area() and near_hull.has_point(hud.project(ally.global_position)), "Brackets enclose a close pilot's rendered model")
	ally.global_transform = camera.global_transform.translated_local(Vector3(0, 0, -42))
	var far_hull := hud.projected_hull(ally)
	check(far_hull.has_area() and far_hull.size.x < near_hull.size.x * 0.5, "Cached hull bounds shrink in projection as a pilot pulls away")
	ally.model.position.x += 3.0
	check(hud.projected_hull(ally).get_center().x > far_hull.get_center().x, "A pilot's marker follows visual smoothing between snapshots")
	# A marker can leave the tracking area while its hull is still on screen.
	var edge := Vector2(hud.size.x * 0.5, hud.marker_bounds().end.y + 2)
	ally.global_position = camera.project_position(edge * hud.ui_scale, 42)
	var count := hud.marker_symbols.size()
	hud.marker(ally.global_position, "FRIEND 01", FlightHud.CYAN, false, ally, false)
	check(hud.marker_symbols.size() > count and not hud.clear_of_symbols(hud.projected_hull(ally)), "Captions avoid a visible ally below the marker boundary")
	hud.marker_symbols.resize(count)
	ally.global_transform = camera.global_transform
	check(not hud.projected_hull(ally).has_area(), "Hulls that straddle the camera cannot block the entire HUD")
	ally.free()


func check_contact_opacity(hud: FlightHud) -> void:
	var original := hud.player_hull
	var radius := FlightHud.CONTACT_RADIUS * hud.contact_scale
	var center := Vector2(700, 500)
	var extent := Vector2(9, 5) * radius
	hud.player_hull = Rect2(center - extent, extent * 2)
	var wing := Rect2(center + Vector2(4, 1) * radius, Vector2.ZERO).grow(radius)
	var distant := Rect2(wing.get_center(), Vector2.ZERO).grow(radius * 0.5)
	check(hud.contact_opacity(wing, distant) == 0.0, "A distant ship's brackets and dot disappear over wing armor")
	var corner := Rect2(hud.player_hull.position, Vector2.ZERO).grow(radius)
	check(hud.contact_opacity(corner, distant) == 1.0, "Empty sky in the bounding box corners stays usable")
	var edge := Rect2(center + Vector2.RIGHT * (extent.x + radius), Vector2.ZERO).grow(radius)
	check(is_zero_approx(hud.contact_opacity(edge, distant)), "The bracket edge clears the hull even when the dot is outside")
	edge.position.x += radius * 0.8
	var fade := hud.contact_opacity(edge, distant)
	check(fade > 0.0 and fade < 1.0, "A contact fades back in as the bracket clears the wing")
	edge.position.x += radius
	check(hud.contact_opacity(edge, distant) == 1.0, "Clear contacts retain full opacity")
	var close := wing.grow(radius * 1.5)
	check(hud.contact_opacity(close, close) == 1.0, "Nearby ships retain their targeting brackets")
	hud.player_hull = Rect2()
	check(hud.contact_opacity(wing, distant) == 1.0, "No hull projection leaves all contacts visible")
	hud.player_hull = original


func check_contact_captions(hud: FlightHud) -> void:
	# The Scout 3 caption normally falls across the gate bracket at 1440p.
	var scout := Rect2(600, 300, 24, 24)
	var gate := Rect2(594, 341, 24, 24)
	var below := Rect2(537, 328, 150, 24)
	hud.marker_symbols.assign([scout])
	check(hud.caption_rect(below, false) == below, "An isolated scout keeps its caption below")
	hud.damage_labels.assign([below])
	var clear_of_hit := hud.caption_rect(below, false)
	check(clear_of_hit.has_area() and clear_of_hit.end.y < scout.position.y, "An ordinary caption moves above its ship to leave a hit visible")
	hud.damage_labels.clear()
	hud.marker_symbols.append(gate)
	var above := hud.caption_rect(below, false)
	check(above.has_area() and above.end.y < scout.position.y, "A nearby gate moves the scout caption above its own bracket")
	hud.marker_labels.append(above)
	check(not hud.caption_rect(below, false).has_area(), "An ordinary caption with neither side clear yields to the markers")
	var locked := hud.caption_rect(below, true)
	check(locked.has_area() and not locked.intersects(gate) and not locked.intersects(above), "A priority caption finds a clear row past both obstacles")
	hud.marker_labels.clear()
	hud.reticle_bounds = Rect2(674, 340, 32, 32)
	hud.marker_symbols.assign([hud.reticle_bounds])
	var shifted := hud.caption_rect(below, false)
	check(shifted.has_area() and shifted.end.x < hud.reticle_bounds.position.x and shifted.position.y == below.position.y, "A wide gate label clears the reticle without leaving its bracket")
	hud.reticle_bounds = Rect2()
	# A pilot six metres away fills much more than the default 24 px bracket.
	var close_ship := Rect2(480, 210, 264, 114)
	hud.marker_symbols.assign([close_ship, gate])
	var high := hud.caption_rect(below, false, close_ship.size.y, 37)
	check(high.has_area() and high.end.y < close_ship.position.y, "A nearby pilot's alternate caption clears the entire visible hull")
	hud.marker_symbols.pop_back()
	hud.draw_pending_captions()
	check(hud.caption_rect(below, false, close_ship.size.y, 37) == high, "A passing gate does not bounce the pilot's caption straight back")
	check(hud.caption_rect(below, false, close_ship.size.y, 42) == below, "Another pilot has an independent caption preference")
	hud.draw_pending_captions()
	hud.draw_pending_captions()
	check(hud.caption_rect(below, false, close_ship.size.y, 37) == below, "A contact returning after leaving the view starts below")
	var own_ship := Rect2(360, 312, 230, 160)
	hud.marker_symbols.assign([scout, own_ship, Rect2(540, 230, 150, 69)])
	var tucked := hud.caption_rect(below, true, scout.size.y, 73)
	check(tucked.position.y == below.position.y and tucked.position.x > own_ship.end.x and tucked.position.x < scout.get_center().x, "The lock caption slides beside the player instead of jumping below the player's hull")
	hud.marker_symbols.clear()


func check_crossing_diamonds(hud: FlightHud) -> void:
	var saved_scale := hud.contact_scale
	for scale: float in [1.0, 1.15, 1.6]:
		hud.contact_scale = scale
		var width := 4.4 * scale
		var center := Vector2(456, 262)
		var scout := hud.contact_symbol(center, Rect2(), true)
		for offset: Vector2 in [Vector2(22, 0), Vector2(4, 4), Vector2.ZERO]:
			var sentinel := hud.contact_symbol(center + offset * scale, Rect2(), true)
			hud.hostile_symbols.assign([scout, sentinel])
			check(hud.diamond_neighbor(0).is_equal_approx(-hud.diamond_neighbor(1)), "Overlapping diamonds share one dividing line")
			for index in 2:
				var symbol := hud.hostile_symbols[index]
				var gap := hud.diamond_neighbor(index)
				var visible := 0
				var clear := true
				for outward: Vector2 in FlightHud.DIAMOND_TIPS:
					var tip := hud.contact_tip(symbol, Rect2(), outward, width)
					var apex := tip[1]
					if hud.trim_contact_tip(symbol.get_center(), tip, gap, width) <= 0.0:
						continue
					visible += 1
					clear = clear and tip[1] == apex
					for vertex in tip:
						clear = clear and (vertex - symbol.get_center()).dot(gap.normalized()) + width * 0.5 <= gap.length() * 0.5 + 0.001
				check(visible > 0 and clear, "Each contact keeps a tip at its own bearing without crossing the other at %s / %s" % [scale, offset])
		hud.hostile_symbols.assign([scout, hud.contact_symbol(center + Vector2(180, 0), Rect2(), true)])
		check(hud.diamond_neighbor(0) == Vector2.INF, "Separated ships regain all four untrimmed tips")
	hud.hostile_symbols.clear()
	hud.contact_scale = saved_scale


func check_crowded_captions(hud: FlightHud) -> void:
	var original := hud.contact_scale
	hud.contact_scale = 1.0
	# Another alien above the lock and the player's hull below it.
	var bracket := Rect2(520, 312, 64, 70)
	var old_time := hud.lock_time
	hud.lock_time = FlightHud.LOCK_TIME * (1.0 - pow(0.5, 0.35))
	check(hud.lock_bounds(bracket.get_center(), 45).size.x >= 2 * (45 * sqrt(2) + 2.9), "The rotating lock reserves its diagonal corners")
	var rotating_bars := hud.lock_meter_rect(bracket.get_center(), 45)
	check(rotating_bars.position.y > bracket.get_center().y + 45 * sqrt(2) + 3
			and rotating_bars.end.y + 5 <= hud.lock_bounds(bracket.get_center(), 45).end.y,
		"Both lock meters clear the rotating hit confirmation and stay within the reservation")
	hud.lock_time = old_time
	var bars := Rect2(528, 370, 48, 3)
	hud.marker_symbols.assign([bracket])
	check(hud.lock_bars_clear(bars, 0), "The lock's own symbol leaves its meters visible")
	hud.marker_symbols.append(Rect2(564, 376, 40, 20))
	check(not hud.lock_bars_clear(bars, 0), "A passing hull cannot inherit the selected ship's meters")
	var below := Rect2(442, 386, 220, 26)
	hud.marker_symbols.assign([bracket, Rect2(470, 258, 150, 50), Rect2(410, 364, 230, 124)])
	var side := hud.caption_rect(below, true, bracket.size.y, 73, bracket)
	check(side.has_area() and side.position.x > bracket.end.x and side.end.y == bracket.get_center().y,
		"A boxed-in lock stays beside its bracket instead of dropping below the player")
	hud.draw_pending_captions()
	hud.marker_symbols.assign([bracket])
	check(hud.caption_rect(below, true, bracket.size.y, 73, bracket) == side,
		"A momentary opening above or below the lock does not move its caption")
	hud.marker_labels.assign([side])
	hud.tower_bounds = Rect2(380, 312, 80, 40)
	check(hud.caption_rect(below, true, bracket.size.y, 73, bracket) == below,
		"An instrument and the tower close both sides and release the lock's row preference")
	hud.marker_labels.clear()
	hud.tower_bounds = Rect2()

	# Two overlapping diamonds between a hit and the reticle during boost.
	hud.contact_scale = 1.6
	var sentinel := Rect2(478, 240, 38, 38)
	var scout := Rect2(463, 267, 38, 38)
	hud.reticle_bounds = Rect2(480, 336, 4, 4)
	hud.marker_symbols.assign([sentinel, scout, hud.reticle_bounds])
	hud.damage_labels.assign([Rect2(483, 211, 28, 28)])
	check(not hud.caption_rect(Rect2(352, 282, 290, 40), false, sentinel.size.y).has_area(),
		"Both ordinary rows are blocked by the hit and the other diamond")
	var right := hud.beside_contact(sentinel, Vector2(190, 40), false)
	hud.marker_labels.append(right)
	var left := hud.beside_contact(scout, Vector2(170, 40), false)
	check(right.has_area() and right.position.x > sentinel.end.x and right.get_center().y == sentinel.get_center().y
		and left.has_area() and left.end.x < scout.position.x and left.get_center().y == scout.get_center().y,
		"Crowded hostiles use opposite sides level with their own diamonds")
	hud.marker_symbols.append(scout)
	check(not hud.beside_contact(scout, left.size, false).has_area(),
		"Coincident diamonds cannot claim the same tip even with room beside them")
	hud.marker_symbols.pop_back()
	hud.damage_labels.append(left)
	check(not hud.beside_contact(scout, left.size, false).has_area(),
		"A boxed-in hostile yields to damage and the other caption instead of drifting")
	hud.marker_labels.clear()
	hud.damage_labels.clear()
	hud.reticle_bounds = Rect2()
	var edge := Rect2(hud.size.x - 60, 200, 38, 38)
	hud.marker_symbols.assign([edge])
	var inner := hud.beside_contact(edge, Vector2(190, 40), false)
	check(inner.has_area() and inner.end.x < edge.position.x, "A scaled hostile near the edge uses the inner side")
	hud.marker_symbols.clear()
	hud.contact_scale = original


func check_tower_captions(hud: FlightHud) -> void:
	var player := sector.player
	var camera := player.camera
	var start := player.global_position
	var view := camera.global_transform
	check(not hud.projected_tower().has_area(), "Launch leaves the first-flight HUD clear of the tower reserve")
	var near_width := 0.0
	for distance in [900, 1500]:
		player.global_position = Sector.STATION_POSITION + Vector3(0, 0, distance)
		camera.global_transform = Transform3D(Basis.IDENTITY, player.global_position)
		var tower := hud.projected_tower()
		check(tower.has_point(hud.project(Sector.STATION_POSITION + Vector3.UP * 140)), "The projected habitat drum is reserved at %d m" % distance)
		check(near_width == 0.0 or tower.size.x < near_width, "The reserve shrinks as the tower recedes")
		near_width = tower.size.x
	camera.look_at(camera.global_position + Vector3.BACK)
	check(not hud.projected_tower().has_area(), "A tower behind the camera reserves no space")
	player.global_position = start
	camera.global_transform = view

	# Wingman just right of the service point, station caption below, objective to the right.
	hud.tower_bounds = Rect2(560, 180, 64, 144)
	var below := Rect2(522, 328, 180, 24)
	hud.marker_symbols.assign([Rect2(600, 300, 24, 24)])
	hud.marker_labels.assign([Rect2(510, 340, 160, 24), Rect2(680, 250, 160, 70)])
	var wingman := hud.caption_rect(below, true, 24, 91)
	check(wingman.has_area() and wingman.end.x < 560 and wingman.end.x >= 540 and wingman.end.y < 300, "The wingman stays beside the tower when guidance occupies the nearer side")
	hud.tower_bounds = Rect2(526, 180, 96, 165)
	var approach := hud.caption_rect(below, true, 24, 94)
	check(approach.has_area() and approach.end.x < 526, "A wingman on the far edge can still clear the approaching tower")
	hud.draw_pending_captions()
	hud.draw_priority_captions() # Second pass for the radiation warning.
	check(hud.above_last_frame.has(94), "The boundary alert preserves the wingman's clear row")
	hud.marker_labels.clear()
	hud.tower_bounds = Rect2(560, 180, 64, 144)
	hud.marker_symbols.append(Rect2(606, 350, 4, 4))
	var outpost := hud.caption_rect(below, true, 24)
	check(outpost.has_area() and outpost.position.y >= 356, "When the reticle blocks two rows the station name stays below the deck")
	hud.marker_symbols.pop_back()
	var previous := sector.target
	sector.target = sector.aliens[1]
	hud.tower_bounds = Rect2(560, 180, 64, 200)
	check(hud.caption_rect(below, true, 24, sector.target.get_instance_id()) == below, "The lock stays aligned with its bracket even when a side position is free")
	sector.target = previous
	hud.tower_bounds = Rect2(510, 180, 204, 200)
	check(hud.caption_rect(below, true, 24, 92) == below, "The wingman keeps its nearby row when both sides are too far away")
	check(hud.caption_rect(below, true) == below, "Priority guidance survives a crowded tower")
	check(not hud.caption_rect(below, false).has_area(), "A routine caption yields instead of crossing the spine or drifting away")
	hud.tower_bounds = Rect2(12, 180, 90, 200)
	var edge := hud.caption_rect(Rect2(12, 328, 150, 24), true, 24, 93)
	check(edge.position.x > hud.tower_bounds.end.x and edge.end.x < hud.size.x, "A caption beside the screen edge takes the inner side")
	hud.tower_bounds = Rect2()
	hud.marker_symbols.clear()
	hud.draw_pending_captions()


func check_radiation_clearance(hud: FlightHud) -> void:
	var original := sector.player.position
	var origin := SectorMaps.origin(sector.map_id)
	sector.player.position = origin + Vector3.RIGHT * (Sector.MAP_RADIUS + 286)
	hud.layout.entries["radiation"] = {"position": Vector2(0.5, 0.35), "scale": 1.25, "visible": true}
	await process_frame
	await process_frame
	var panel := hud.layout.rect_for("radiation")
	# The hostile diamond crosses the exposure line near the panel's lower edge.
	var diamond := Rect2(panel.position + Vector2(165, 52) * 1.25, Vector2.ZERO).grow(12)
	check(hud.over_card(diamond), "The radiation readout blocks contact symbols before captions draw")
	check(hud.marker_labels.count(panel) == 1, "The late warning pass does not reserve the panel twice")
	hud.layout.entries["radiation"]["visible"] = false
	await process_frame
	await process_frame
	check(not hud.over_card(diamond), "Hiding the warning releases the contact marker")
	hud.layout.entries.erase("radiation")
	sector.player.position = original


func check_damage_clearance(hud: FlightHud) -> void:
	# Recreate the Sentinel overlap and add a second hit in the same column.
	var digits := Vector2(48, 20)
	hud.marker_symbols.assign([Rect2(688, 294, 24, 24)])
	hud.marker_labels.assign([Rect2(610, 262, 180, 26)])
	hud.damage_labels.clear()
	var hit := hud.damage_position(Vector2(700, 294), digits)
	check(hit != Vector2.INF and hit.y + 16 < 262, "Damage clears both the bracket and the caption above it")
	var next := hud.damage_position(Vector2(700, 295), digits)
	check(next != Vector2.INF and next.y + 32 < hit.y, "Another hit clears the caption and the newer hit")
	hud.marker_labels.assign([Rect2(600, 0, 200, 320)])
	check(hud.damage_position(Vector2(700, 300), digits) == Vector2.INF, "A blocked column never sends damage above the screen")
	hud.marker_labels.clear()
	hud.marker_symbols.clear()
	hud.damage_labels.clear()
	var center := hud.size * 0.5
	var cue := hud.destruction_rect(center)
	check(cue.has_area() and cue.end.y < center.y, "The destruction caption clears the explosion")
	hud.marker_labels.append(cue)
	var number := hud.damage_position(cue.get_center(), digits)
	check(number != Vector2.INF and number.y < cue.position.y, "Older damage yields to the destruction caption")
	var alternate := hud.destruction_rect(center)
	check(alternate.has_area() and not alternate.intersects(cue), "A blocked caption uses the opposite side")
	check(not hud.destruction_rect(Vector2(-1, center.y)).has_area(), "An offscreen death keeps its caption offscreen")
	hud.marker_labels.clear()
	hud.damage_labels.clear()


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
	meter.update(1000, 1000, 0.01)
	check(meter.broken == 0.0, "Restoring shields immediately clears the break warning")
	meter.update_shield(0, 1000, 0.01)
	check(meter.broken > 0.0 and meter.ghost == 0.0 and meter.hold == 0.0,
		"A broken target shield retains the break cue without a false trail")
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
	check(pool.opacity(first) > 0.9, "The old hit stays readable while the new hit is transparent")
	pool.tick(0.08)
	check(pool.opacity(first) == 0.0 and pool.opacity(third) > 0.9 and pool.opacity(other) > 0.9, "Only the latest hit per ship remains after the handoff")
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
