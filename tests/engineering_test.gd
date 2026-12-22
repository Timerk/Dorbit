extends "res://tests/equipment_test.gd"
## Engineering rules, authenticated station purchase, upgrade visibility and trade.

const Rules := Equipment.Engineering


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
	menu.select_item("starter-laser")
	menu.engineering_button.pressed.emit()
	await station_settled(client)
	await settle()
	var panel := menu.engineering
	panel.paths[1].pressed.emit()
	check(panel.preview.text.contains("65.39") and not panel.buy.disabled, "Selected Hunter preview and cost allow a purchase")
	await screenshot(client, "engineering-preview")
	panel.buy.pressed.emit()
	await station_settled(client)
	await replicate(server)
	var ship := server.session.ships[client.multiplayer.get_unique_id()]
	check(is_equal_approx(ship.npc_laser_damage, 0.39) and is_equal_approx(ship.laser_loadout[0]["npc_damage"], 0.39), "Hunter reaches authoritative per-round and summary damage")
	check(client.credits == 9750 and client.session.combat.lab_snapshot["inventory"]["prometid"] == 0, "Credits and materials charged together")
	check(menu.slots["laser1"].rank_badge.text == "+1" and panel.buy.disabled, "Rank updates and depleted materials block next upgrade")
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
