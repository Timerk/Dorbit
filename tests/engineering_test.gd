extends "res://tests/equipment_test.gd"
## Engineering rules, authenticated station purchase, upgrade visibility and trade.

const Rules := Equipment.Engineering
const Plan := preload("res://scripts/engineering_plan.gd")


func check_plans() -> void:
	var fitting := Equipment.starter()
	fitting["research"] = Research.empty()
	fitting["research"]["skills"] = {"xeno_targeting": 3, "reinforced_plating": 5, "shield_capacitors": 4}
	fitting["expedition"] = Expedition.BLANK.duplicate(true)
	fitting["expedition"].merge({"intel": 3, "archive": 7, "signals": 7, "memories": 1}, true)
	fitting["items"]["second"] = {"model": "lf-3", "ship": "starter", "slot": "laser2"}
	fitting["items"]["flux"] = {"model": "fs-01", "ship": "starter", "slot": "generator3"}
	var boosts := {"lasers": {"resource": "promerium", "remaining": 1}, "engines": {"resource": "duranium", "remaining": 30}}
	var original := fitting.duplicate(true)
	for id: String in ["starter-laser", "second", "flux", "starter-engine"]:
		var plan := Plan.project(fitting, id, 10, boosts)
		check(plan["columns"].size() == 3 and plan["gate"].is_empty(), "Both paths for " + id)
		for path: String in Rules.choices(fitting["items"][id]):
			var pilot := {"equipment": fitting.duplicate(true), "credits": 1000000, "skylab": {"inventory": {"prometid": 500, "duranium": 500, "promerium": 500, "seprom": 500}}}
			var tail: Dictionary
			for step in range(1, 11):
				check(Rules.upgrade(pilot, id, path, str(step)).is_empty(), "Reach " + path)
				if step == 4:
					tail = Plan.project(pilot["equipment"], id, 10, boosts)
					check(tail["columns"].keys() == ["Now", path] and tail["bill"]["prometid"] == 90, "Only future levels of the chosen specialization")
					check(tail["bill"]["credits"] == plan["bill"]["credits"] - (1000000 - pilot["credits"]), "Remaining fees use per-rank rounding")
			check(plan["bill"]["credits"] == 1000000 - pilot["credits"], "Discounted credits match ten purchases")
			for key: String in pilot["skylab"]["inventory"]:
				check(plan["bill"][key] == 500 - pilot["skylab"]["inventory"][key], "Exact cumulative " + key)
			var stats := ResourceBoosts.stats(Equipment.stats(pilot["equipment"]), boosts)
			var values: Dictionary = plan["columns"][path]
			check(values == tail["columns"][path], "Same target from partially upgraded copy")
			if values.has("Damage"):
				check(is_equal_approx(values["Ship vs aliens"], ResourceBoosts.laser_damage(stats["lasers"], true, boosts)), "Alien damage includes research and partial boosts")
			elif values.has("Capacity"):
				check(values["Ship capacity"] == stats["shield"] and values["Ship absorption"] == 100 * stats["absorption"], "Mixed shields include research and weighted absorption")
				var ship := SpaceShip.new()
				ship.simulation_authority = true
				ship.max_shield = stats["shield"]
				ship.shield_regen_bonus = stats["regen_bonus"]
				ship.shield = 0
				ship.time_since_hit = 10
				ship.tick_combat(1.0)
				check(is_equal_approx(ship.shield, values["Ship regen / s"]), "Projected shield per second matches combat")
				ship.free()
			else:
				check(values["Ship boost · m/s"] == stats["boost"] and values["Ship cruise · m/s"] == stats["speed"], "Boost and cruise use the fitted engine")
			check(Plan.project(pilot["equipment"], id, 10, boosts).is_empty(), "Max rank has no further plan")
	check(fitting == original, "Plans leave the pilot unchanged")
	Equipment.move(fitting, "second", "", "")
	check(Plan.project(fitting, "second", 7, boosts)["columns"]["Hunter"].size() == 2, "Stored copies cannot change ship totals")
	check(Plan.project(fitting, "missing", 10, boosts).is_empty() and Plan.project(fitting, "flux", 11, boosts).is_empty(), "Stale and impossible plans rejected")
	fitting.erase("expedition")
	check(Plan.project(fitting, "flux", 5, boosts)["gate"].is_empty(), "No survey prerequisite through +5")
	fitting["items"]["second"].merge({"level": 8, "specialization": "Power"})
	check(Plan.project(fitting, "second", 9, boosts)["gate"].contains("Survey 3"), "A traded high-rank item still requires the buyer's own surveys")


func pointer(control: Control, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = control.get_global_transform_with_canvas() * (control.size / 2)
	control.get_viewport().push_input(event)


func click(control: Control) -> void:
	pointer(control, true)
	pointer(control, false)
	await settle()


func enter(button: Button) -> void:
	button.grab_focus()
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ENTER
		key.pressed = down
		button.get_viewport().push_input(key)
		await process_frame
	await settle()


func visible_labels(section: Control) -> String:
	var labels: PackedStringArray = []
	for label: Label in section.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			labels.append(label.text)
	return " ".join(labels)


func check_updates(client: Sector) -> void:
	# Stage server snapshots locally. Restore the authenticated copy before buying.
	var menu := client.equipment_menu
	var panel := menu.engineering
	var planner := panel.planner
	var combat := client.session.combat
	var original := combat.inventory
	var stock: Dictionary = combat.lab_snapshot["inventory"]
	var saved := stock.duplicate()
	combat.inventory = original.duplicate(true)
	var items: Dictionary = combat.inventory["items"]
	items["stored"] = {"model": "g3n-7900", "ship": "", "slot": "", "specialization": "Sprint", "level": 5}
	await settle()
	await click(menu.stored["stored"])
	await click(panel.plan_button)
	await enter(planner.ranks[5])
	check(visible_labels(planner.gains) == "SPRINT +0.2 m/s Boost speed only", "Stored Sprint shows only the remaining boost gain")
	check(planner.context.text.contains("Stored") and planner.comparison.columns == 3 and planner.ranks[4].disabled, "Stored Sprint shows only its permanent path and future ranks")
	check(panel.buy.disabled and panel.notice.text.contains("Survey 3"), "Survey lock also applies to the actual next rank")
	combat.lab_snapshot["inventory"] = {}
	await settle()
	check(visible_labels(planner.totals).contains("Emberglass 12 Unknown") and panel.buy.disabled, "A missing Foundry snapshot cannot be mistaken for an empty store")
	combat.lab_snapshot["inventory"] = stock
	combat.inventory["expedition"] = Expedition.BLANK.duplicate(true)
	combat.inventory["expedition"].merge({"intel": 3, "signals": 7, "archive": 7, "memories": 1}, true)
	stock.merge({"prometid": 12, "duranium": 6, "promerium": 3, "seprom": 1}, true)
	await settle()
	check(planner.ranks[5].has_focus() and planner.fees.text.contains("5%") and planner.gate.text.is_empty(), "Incoming survey and discount clear the lock and preserve focus")
	check(visible_labels(planner.totals).contains("Credits 11,400 1,400 Emberglass 12 Ready"), "Summary separates missing credits from covered stock")
	check(panel.required[0].text == "11,400" and planner.advice.text.contains("covered") and panel.buy.disabled, "Stock can cover the plan while credits still fall short")
	items["stored"]["level"] = 6
	combat.inventory["revision"] += 1
	await settle()
	check(planner.ranks[6].has_focus() and planner.rank == 7 and panel.target == "7", "Advancing past the focused preview selects the next valid rank")
	await screenshot(client, "engineering-stored-2560")
	items.erase("stored")
	combat.inventory["revision"] += 1
	await settle()
	check(not planner.panel.visible and menu.equipment_panels.visible and not panel.buy.visible and menu.engineering_button.has_focus(), "Removing the selected copy closes its plan and restores focus")
	combat.inventory = original
	combat.lab_snapshot["inventory"] = saved
	await settle()


func exercise_planner(client: Sector) -> void:
	var menu := client.equipment_menu
	var panel := menu.engineering
	var planner := panel.planner
	var combat := client.session.combat
	var original := combat.inventory.duplicate(true)
	var stock: Dictionary = combat.lab_snapshot["inventory"]
	for size in [Vector2i(960, 600), Vector2i(2560, 1440)]:
		client.get_viewport().size = size
		await settle(0.35)
		await click(menu.slots["laser1"])
		await screenshot(client, "engineering-gear-%d" % size.x)
		await click(panel.plan_button)
		check(planner.panel.is_visible_in_tree() and planner.ranks.back().has_focus() and planner.gate.text.contains("0 of 3"), "Mouse opens +10 with the survey gate")
		check(planner.summary.is_visible_in_tree() and not planner.details.visible and not panel.notice.visible, "Default preview shows the overview and only one survey prompt")
		check(planner.lock.is_visible_in_tree() and panel.rank.text.contains("RANK +0"), "The lock belongs to the preview while the item shows its current rank")
		check(panel.panel.get_global_rect().encloses(panel.art.get_global_rect()) and panel.art.size.x > 150, "The item uses the space available beside the planner")
		for button in planner.ranks:
			check(planner.panel.get_global_rect().encloses(button.get_global_rect()), "Rank %s fits the preview strip" % button.text)
		var gains := visible_labels(planner.gains)
		check(gains.contains("POWER +2.6") and gains.contains("HUNTER +3.9"), "Compare only the defining gain of each laser path")
		await click(planner.ranks[0])
		check(visible_labels(planner.totals).contains("Credits 250 Ready Emberglass 2 Ready Jadesteel 1 Ready"), "At +1 all three resources are covered")
		await enter(planner.ranks[3])
		check(planner.rank == 4 and planner.gate.text.is_empty() and not planner.lock.visible and planner.ranks[3].has_focus() and not panel.buy.disabled, "Keyboard previews +4 without blocking +1 or showing a later lock")
		check(visible_labels(planner.totals).contains("Credits 2,500 Ready"), "Summary refreshes costs when the target changes")
		await click(planner.ranks[9])
		check(planner.rank == 10 and panel.required[0].text == "250" and panel.target == "1", "Mouse rank changes leave the next price alone")
		check(visible_labels(planner.totals).contains("Credits 13,750 3,750 Emberglass 110 108"), "Summary shows the full cost and subtracts owned credits and materials")
		await screenshot(client, "engineering-plan-%d" % size.x)
		await enter(planner.toggle)
		check(planner.toggle.has_focus() and planner.details.is_visible_in_tree() and not planner.summary.visible and planner.rank == 10, "Details keep keyboard focus and the target rank")
		var bill := visible_labels(planner.costs)
		check(bill.contains("Credits (CR) 10,000 13,750 3,750") and bill.contains("Emberglass 2 110 108"), "Cumulative shortages include CR and held Emberglass")
		check(bill.contains("10 Sunsteel") and planner.advice.text.contains("Chalksalt"), "Foundry recipes explain Violetite and catalyst")
		await screenshot(client, "engineering-details-%d" % size.x)
		await enter(panel.plan_button)
		check(panel.plan_button.has_focus() and menu.equipment_panels.visible and not planner.panel.visible, "Keyboard returns to equipment")
		await click(menu.slots["generator1"])
		await enter(panel.plan_button)
		check(menu.detail.text.contains("0% regen bonus") and panel.next_cost.text == "COST TO +1", "The gear summary distinguishes the recharge bonus and the next step from ship totals and target rank")
		gains = visible_labels(planner.gains)
		check(gains.contains("CAPACITY +40") and gains.contains("RECOVERY +4%"), "Reopening on a shield starts with capacity and regeneration gains")
		await screenshot(client, "engineering-shield-%d" % size.x)
		var rank_position: Vector2 = planner.ranks.back().get_global_rect().get_center()
		await click(planner.toggle)
		check(planner.comparison.is_visible_in_tree() and planner.comparison.columns == 4 and planner.panel.get_global_rect().encloses(planner.toggle.get_global_rect()), "Both shield outcomes and sourcing advice fit above the toggle")
		check(rank_position.distance_to(planner.ranks.back().get_global_rect().get_center()) < 2, "Opening shield details keeps rank buttons in place")
		await screenshot(client, "engineering-shield-details-%d" % size.x)
		await click(planner.toggle)
		check(planner.summary.is_visible_in_tree() and planner.rank == 10 and panel.target == "1", "Returning to the summary keeps the preview and purchase ranks separate")
		await click(panel.plan_button)
	check(combat.inventory == original and client.credits == 10000 and stock["prometid"] == 2 and not combat.station_pending, "Previewing leaves the ledger alone")
	pointer(panel.buy, true)
	menu.select_item("starter-engine")
	await settle()
	pointer(panel.buy, false)
	check(not combat.station_pending and panel.path == "Cruise", "Selection change cancels a held purchase")
	await click(panel.plan_button)
	await click(menu.engineering_button)
	check(not planner.panel.visible and menu.equipment_panels.visible and panel.buy.disabled, "Show ship closes planner safely")
	await click(menu.engineering_button)
	await station_settled(client)
	await settle()
	check(not planner.panel.visible and panel.current_id == "starter-engine", "Reopening Engineering resets preview")
	await click(panel.plan_button)
	client.main_menu.select_page("quests")
	check(not planner.panel.visible and menu.equipment_panels.visible and panel.buy.disabled, "Leaving Hangar clears the quote and planner")
	client.main_menu.select_page("hangar")
	await station_settled(client)
	await settle(0.35)
	check(not planner.panel.visible and not panel.buy.has_focus(), "Returning to the Hangar never focuses a purchase")
	await check_updates(client)
	await click(menu.slots["laser1"])
	await click(panel.plan_button)
	await click(panel.paths[1])


func check_rules() -> void:
	var inventory := Equipment.starter()
	var stock := {"prometid": 500, "duranium": 500, "promerium": 500, "seprom": 500}
	var pilot := {"equipment": inventory, "credits": 1000000, "skylab": {"inventory": stock}}
	var item: Dictionary = inventory["items"]["starter-laser"]
	var explorer := pilot.duplicate(true)
	explorer["equipment"]["expedition"] = Expedition.BLANK.duplicate(true)
	explorer["equipment"]["expedition"]["memories"] = 15
	check(Rules.upgrade(explorer, "starter-laser", "Hunter", "1").is_empty() and explorer["credits"] == 999800, "Four memory fragments cut the actual Engineering fee by 20 percent")
	for invalid in [0, -1, 1.5, 11, INF, "1", true, null]:
		check(not Rules.valid({"model": "laser", "specialization": "Power", "level": invalid}), "Invalid level rejected")
	for model in ["shield", "engine", "hst-1", "rep-1"]:
		check(not Rules.valid({"model": model, "specialization": "Hunter", "level": 1}), "Wrong specialization rejected")
	check(not Rules.valid({"model": "laser", "specialization": "Hunter"}) and not Rules.valid({"model": "laser", "level": 1}), "Missing upgrade fields rejected")
	check(not Rules.upgrade(pilot, "starter-laser", "Hunter", "2").is_empty(), "A request cannot skip levels")
	check(not Rules.upgrade(pilot, "missing", "Hunter", "1").is_empty(), "An unowned item cannot be upgraded")
	check(not Rules.upgrade(pilot, "starter-engine", "Hunter", "1").is_empty(), "An invalid path cannot be purchased")
	pilot["credits"] = 249
	check(not Rules.upgrade(pilot, "starter-laser", "Power", "1").is_empty() and stock["prometid"] == 500, "Insufficient credits leave stock untouched")
	pilot["credits"] = 1000000
	for level in range(1, 11):
		if level == 6:
			inventory["expedition"] = Expedition.BLANK.duplicate(true)
			inventory["expedition"].merge({"intel": 2, "signals": 3, "archive": 3}, true)
			var before := pilot.duplicate(true)
			check(Rules.upgrade(pilot, "starter-laser", "Power", "6").contains("Survey 3 hidden sites") and before == pilot, "Advanced levels require personal surveys without spending")
			inventory["expedition"].merge({"intel": 3, "signals": 7, "archive": 7}, true)
			check(Equipment.valid(inventory), "Three archived sites unlock a valid advanced fitting")
		check(Rules.upgrade(pilot, "starter-laser", "Power", str(level)).is_empty(), "Guaranteed upgrade to +%d" % level)
	check(not Rules.upgrade(pilot, "starter-laser", "Power", "11").is_empty(), "Level capped at ten")
	check(stock == {"prometid": 390, "duranium": 445, "promerium": 472, "seprom": 485} and pilot["credits"] == 986250, "All four Foundry materials and credits spent exactly once per level")
	check(is_equal_approx(Equipment.stats(inventory)["damage"], 67.6) and Equipment.MODELS["laser"]["damage"] == 65.0, "Per-copy bonus preserves base catalog and tier gap")
	inventory.erase("expedition")
	check(Equipment.valid(JSON.parse_string(JSON.stringify(inventory))), "Upgraded copy remains valid on a recipient without intel")
	Equipment.move(inventory, "starter-laser", "", "")
	inventory["ships"]["second"] = "pathfinder"
	Equipment.move(inventory, "starter-laser", "second", "laser1")
	check(Equipment.stats(inventory)["damage"] == 0 and is_equal_approx(Equipment.stats(inventory, "second")["damage"], 67.6), "Bonus follows the item onto another ship")
	item["level"] = 11
	check(not Equipment.valid(inventory), "Invalid upgraded save rejected")
	for path in ["Capacity", "Recovery", "Cruise", "Sprint"]:
		var fitting := Equipment.starter()
		var base := Equipment.stats(fitting)
		var id := "starter-shield" if path in ["Capacity", "Recovery"] else "starter-engine"
		fitting["items"][id].merge({"level": 10, "specialization": path})
		var stats := Equipment.stats(fitting)
		var key: String = {"Capacity": "shield", "Recovery": "regen_bonus", "Cruise": "speed", "Sprint": "boost"}[path]
		check(stats[key] > base[key] and Equipment.valid(fitting), path + " changes fitted stats")
		if path == "Sprint":
			check(stats["speed"] == base["speed"], "Sprint changes boost only")


func run() -> void:
	check_rules()
	check_plans()
	var server := make_sector("EngineeringServer", true, 24781)
	var store := server.session.store
	var seed := store.pilots.duplicate(true)
	seed["pilot0"]["credits"] = 10000
	seed["pilot0"]["skylab"]["inventory"]["prometid"] = 2
	seed["pilot0"]["skylab"]["inventory"]["duranium"] = 1
	check(store.persist(seed), "Seed exact Foundry stock")
	var client := make_sector("EngineeringClient")
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	client.session.join("127.0.0.1", test_port(24781))
	await wait_until(admitted.bind(client), 8.0, "Engineering client admitted")
	await replicate(server)
	client.get_viewport().size = Vector2i(960, 600)
	client.get_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var menu := client.equipment_menu
	menu.open()
	await settle()
	await click(menu.engineering_button)
	await station_settled(client)
	await settle()
	var panel := menu.engineering
	check(not menu.detail.text.contains("rotate") and not panel.warning.visible, "Empty engineering hides ship controls and the choice warning")
	await exercise_planner(client)
	check(panel.warning.is_visible_in_tree() and panel.warning.get_index() + 1 == panel.buy.get_index(), "Permanent choice warning sits directly above the first upgrade")
	check(panel.preview.text.contains("65.39") and not panel.buy.disabled, "Selected Hunter preview and cost allow a purchase")
	await screenshot(client, "engineering-preview")
	await click(panel.buy)
	await station_settled(client)
	await replicate(server)
	var ship := server.session.ships[client.multiplayer.get_unique_id()]
	check(is_equal_approx(ship.npc_laser_damage, 0.39) and is_equal_approx(ship.laser_loadout[0]["npc_damage"], 0.39), "Hunter reaches authoritative per-round and summary damage")
	check(client.credits == 9750 and client.session.combat.lab_snapshot["inventory"]["prometid"] == 0, "Credits and materials charged together")
	check(menu.slots["laser1"].rank_badge.text == "+1" and panel.buy.disabled and not panel.warning.visible, "Rank updates and depleted materials block next upgrade")
	check(panel.planner.panel.visible and panel.planner.rank == 10 and panel.planner.comparison.columns == 3 and panel.target == "2", "Only Hunter remains after buying one level from the +10 preview")
	await request(client, 1, "engineer", "starter-laser", "Hunter", "1")
	await request(client, 2, "engineer", "starter-laser", "Power", "2")
	await request(client, 2, "engineer", "starter-laser", "Hunter", "2")
	check(store.pilots["pilot0"]["equipment"]["revision"] == 1 and client.credits == 9750, "Replay, path changes and insufficient stock are rejected")
	await request(client, 2, "fit", "starter-laser")
	var offers := [{"items": ["starter-laser"], "credits": 0}, {"items": [], "credits": 0}]
	check(store.complete_trade("pilot0", "pilot1", offers, [2, 0]).begins_with("Trade completed"), "Trade upgraded stored item")
	check(store.complete_trade("pilot0", "pilot1", offers, [2, 0]).contains("changed"), "Replay cannot duplicate item")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store.path))["pilots"]
	var received: Dictionary = saved["pilot1"]["equipment"]["items"]["trade-1-1"]
	check(not saved["pilot0"]["equipment"]["items"].has("starter-laser") and menu.trade_menu.item_text(received) == "Tern I +1 / Hunter", "Trade and disk retain visible specialization on one copy")
	client.session.disconnect_session("Engineering complete")
	server.session.disconnect_session("Engineering complete")
	await settle()
	finish()
