extends "res://tests/encounter_test.gd"
## Rendered captures of every menu, in-flight panel and map screen for visual
## review, saved in build/validation/interface/<tag>. Requires a rendered window.
## godot --path . --script res://tests/interface_gallery.gd -- [options]
## --ui-tag=before      output folder
## --ui-size=1920x1080  window size; the 1440 x 900 UI base stretches as players see it
## --ui-only=shop,map   keeps captures whose name contains any of these
## --ui-pilot=starter   a new pilot instead of the established one
## --ui-part=menus|flight|maps   one part of the tour (default: all)

const OUTPUT := "res://build/validation/interface"

var tag := "review"
var pixels := Vector2i(1920, 1080)
var only: PackedStringArray = []
var starter := false
var part := ""


func option(label: String, fallback: String = "") -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--ui-%s=" % label):
			return argument.get_slice("=", 1)
	return fallback


func wanted(label: String) -> bool:
	if only.is_empty():
		return true
	for word in only:
		if label.contains(word):
			return true
	return false


## True when any capture in this block would be kept.
func any(labels: Array) -> bool:
	return labels.any(func(label: String) -> bool: return wanted(label))


func wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


func capture(label: String, settle: float = 0.7) -> void:
	if not wanted(label):
		return
	await wait(settle)
	await RenderingServer.frame_post_draw
	var directory := OUTPUT.path_join(tag)
	DirAccess.make_dir_recursive_absolute(directory)
	var frame := root.get_texture().get_image()
	# The boot screen starts before the window takes the requested size.
	check(frame.get_size() == pixels or label == "boot", "Expected %s for %s but captured %s" % [pixels, label, frame.get_size()])
	check(frame.save_png(directory.path_join(label + ".png")) == OK, "Save " + label)
	print("CAPTURED ", label)


## An established pilot: several hulls, mixed tiers, cargo, research, gates and
## a running campaign. Everything passes the same validation as a real save.
func write_pilot() -> void:
	var store := OfflineStore.new()
	check(store.open_pilot(OfflineAuthority.directory(), OfflineAuthority.PILOT, OfflineAuthority.token().sha256_text()), "Open the review pilot")
	var pilot: Dictionary = store.pilots[OfflineAuthority.PILOT]
	var equipment: Dictionary = pilot["equipment"]
	equipment["ships"]["piranha-1"] = "piranha"
	equipment["ships"]["bigboy-1"] = "bigboy"
	equipment["ships"]["vengeance-1"] = "vengeance"
	equipment["active_ship"] = "vengeance-1"
	equipment["items"].clear()
	var add := func(id: String, model: String, ship: String = "", slot: String = "") -> void:
		equipment["items"][id] = {"model": model, "ship": ship, "slot": slot}
	for i in 10:
		if i < 8:
			add.call("fit-laser-%d" % i, ["lf-3", "lf-2", "mp-1", "laser"][mini(i / 2, 3)], "vengeance-1", "laser%d" % (i + 1))
			add.call("fit-gen-%d" % i, ["sg3n-b02", "sg3n-b01", "fs-01", "g3n-7900", "g3n-6900"][i % 5], "vengeance-1", "generator%d" % (i + 1))
	add.call("fit-extra", "rep-2", "vengeance-1", "extra1")
	add.call("fit-launcher", "hst-1", "vengeance-1", "launcher1")
	for i in 3:
		add.call("old-laser-%d" % i, "laser", "starter", "laser%d" % (i + 1))
		add.call("store-%d" % i, ["lf-2", "sg3n-a03", "g3n-3310"][i])
		add.call("spare-%d" % i, ["mp-1", "sg3n-a02", "g3n-2010"][i])
	add.call("spare-extra", "cargo-expander")
	equipment["research"] = {"points": 4, "resets": 1, "skills": {"reinforced_plating": 5, "shield_capacitors": 3, "cargo_compression": 5, "salvage_drones": 2, "xeno_targeting": 2}}
	equipment["story"] = {"step": 24, "progress": 0}
	equipment["gates"] = {"vashar": {"parts": 41, "signal": "active", "progress": 3}, "korrath": {"parts": 12, "signal": "available", "progress": 0}}
	equipment["expedition"] = {"signals": 0b1111111, "archive": 0b111111, "intel": 6, "routes": [2, 0, 0, 0], "repairs": [1, 0, 0, 0]}
	check(Equipment.valid(equipment), "The review pilot's equipment is valid")
	pilot["credits"] = 3482650
	pilot["contracts"] = {"scout": HuntingContracts.accept("scout"), "heavy": HuntingContracts.accept("heavy")}
	pilot["contracts"]["scout"]["progress"] = 2
	pilot["cargo"] = CargoResources.empty_holds(equipment)
	pilot["cargo"]["vengeance-1"] = {"prometium": 214, "endurium": 168, "terbium": 96, "prometid": 72, "duranium": 58, "xenomit": 12, "promerium": 24, "seprom": 6}
	check(CargoResources.valid(pilot["cargo"], equipment), "The review pilot's cargo is valid")
	pilot["boosts"] = ResourceBoosts.empty_holds(equipment)
	pilot["ammo"].merge({"x1": 18400, "x2": 6200, "x3": 1500, "x4": 220, "r-310": 340, "plt-2026": 80, "eco-10": 120}, true)
	var at := Skylab.now()
	pilot["skylab"] = Skylab.bootstrap(at)
	var levels := {"basic": 9, "solar": 8, "storage": 8, "transport": 1, "prometiumCollector": 7, "enduriumCollector": 7, "terbiumCollector": 6, "prometidRefinery": 5, "duraniumRefinery": 5, "promeriumRefinery": 3, "xeno": 3, "sepromRefinery": 2}
	for id: String in levels:
		pilot["skylab"]["modules"][id]["level"] = levels[id]
	pilot["skylab"]["modules"]["promeriumRefinery"]["upgrade"] = {"targetLevel": 4, "startedAt": at - 1200, "finishesAt": at + 2400}
	pilot["skylab"]["inventory"].merge({"prometium": 8200, "endurium": 5400, "terbium": 2600, "prometid": 640, "duranium": 480, "xenomit": 20, "promerium": 60, "seprom": 4}, true)
	if not Skylab.valid(pilot["skylab"], equipment):
		push_warning("The Foundry fixture is invalid; using a new one")
		pilot["skylab"] = Skylab.bootstrap(at)
	check(store.persist(store.pilots), "Save the review pilot: " + store.error)
	check(OfflineStore.invalid_reason(FileAccess.get_file_as_string(store.path), OfflineAuthority.PILOT, OfflineAuthority.token().sha256_text()).is_empty(), "The review pilot reloads")
	store.close()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The interface gallery requires a rendered window")
		quit(1)
		return
	tag = option("tag", tag)
	only = option("only").split(",", false)
	starter = option("pilot") == "starter"
	part = option("part")
	var dimensions := option("size", "1920x1080").split("x")
	pixels = Vector2i(int(dimensions[0]), int(dimensions[1]))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(pixels)
	root.size = pixels
	if part in ["", "menus", "flight"]:
		if not starter:
			write_pilot()
		await tour_console()
	if part in ["", "maps"]:
		await tour_maps()
	print("Interface gallery: %d checks, %d failed" % [checks, failures])
	quit(0 if failures == 0 else 1)


func tour_console() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	current_scene = sector
	sector.show_performance = false
	await capture("boot", 1.6)
	var menu := sector.main_menu
	var limit := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < limit and (menu.fx.boot.running or sector.session.combat.inventory.is_empty() or not sector.session.received_snapshot):
		await process_frame
	check(not sector.session.combat.inventory.is_empty(), "The offline pilot loads")
	root.size = pixels
	DisplayServer.window_set_size(pixels)
	await wait(1.0)
	if part != "flight":
		await tour_pages(menu)
	sector.session.launch()
	limit = Time.get_ticks_msec() + 15000
	while sector.preflight and Time.get_ticks_msec() < limit:
		await process_frame
	await capture("launch", 0.4)
	if part != "menus":
		await tour_flight(menu)
	sector.queue_free()
	for authority in root.find_children("OfflineAuthority*", "SubViewport", false, false):
		(authority as OfflineAuthority).stop()
	await wait(0.5)


## Stage the private offer locally without sending a trade request.
func trade_preview() -> void:
	var combat := sector.session.combat
	var previous := combat.trade_state
	var trade := sector.equipment_menu.trade_menu
	combat.trade_state = {
		"partner": "Wingmate", "joined": true, "inviter": true, "other_confirmed": true,
		"own": {"items": [] if starter else ["store-0", "spare-2"], "credits": 0 if starter else 15000},
		"other": {"items": [{"model": "rep-1"}, {"model": "sg3n-b01"}], "credits": 2000},
	}
	trade.show()
	trade.refresh()
	await capture("player-trade")
	trade.hide()
	combat.trade_state = previous


func tour_pages(menu: MainMenu) -> void:
	menu.show_home()
	await capture("overview", 1.2)
	menu.select_page("hangar")
	await capture("hangar", 1.2)
	if wanted("player-trade"):
		await trade_preview()
	menu.select_page("quests")
	var board := sector.hud.quests
	board.show_story()
	await capture("quests-story")
	if not starter and wanted("quests-last-light"):
		var inventory := sector.session.combat.inventory
		var saved: Dictionary = inventory["story"]
		inventory["story"] = {"step": Story.index("old_orders"), "progress": 0}
		board.show_story()
		await capture("quests-last-light")
		check(board.location_chip.text.begins_with("M5 ") and board.story_portrait.texture == StorySites.portrait("vale"), "Last Light has Ana Vale's portrait and chart code")
		inventory["story"] = saved
		board.show_story()
	board.filter_contracts(false)
	await capture("quests-contracts")
	if wanted("quests-contracts"):
		var preview := board.contract_preview.viewport
		var stretch := Vector2(pixels) / root.get_visible_rect().size
		var display_size := board.preview_slot.size * board.preview_slot.get_global_transform_with_canvas().get_scale() * stretch
		check(Vector2(preview.size).distance_to(display_size) < 2, "Expected hunt target at %s screen pixels, got %s" % [display_size, preview.size])
		var aa := RenderPipeline.preview_msaa(board.get_viewport())
		check(preview.msaa_3d == (Viewport.MSAA_DISABLED if aa == Viewport.MSAA_DISABLED else Viewport.MSAA_4X), "The hunt target respects graphics quality")
		for entry: QuestBoard.Entry in board.contract_choices.values():
			if not board.story_scroll.get_global_rect().intersects(entry.get_global_rect()):
				continue
			check(entry.still != null and entry.still.render_target_update_mode in [SubViewport.UPDATE_ONCE, SubViewport.UPDATE_DISABLED], "Hunt cards reuse a still frame")
	board.filter_contracts(true)
	await capture("quests-my-hunts")
	board.filter_contracts(false)
	board.select_contract("heavy")
	await capture("quests-heavy")
	for offer: String in board.contract_choices:
		if offer in ["scout", "sentinel", "heavy"] or not wanted("quests-" + offer):
			continue
		board.select_contract(offer)
		var row := board.contract_choices[offer]
		board.story_scroll.ensure_control_visible(row)
		await capture("quests-" + offer)
		check(row.still != null and board.location_chip.text.begins_with(HuntingContracts.sector_code(offer) + " "), "The %s hunt has a thumbnail and sector" % offer)
	board.select_contract("scout")
	board.side.open()
	if wanted("quests-side"):
		await process_frame
		await process_frame
	await capture("quests-side")
	if wanted("quests-side"):
		check(board.contract_preview.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "A hidden hunt target stops rendering")
		check(board.story_scroll.get_v_scroll_bar().max_value <= maxf(board.story_scroll.size.y, board.offers.get_combined_minimum_size().y) + 1, "The side list clears the previous hunt scroll range")
	board.show_story()
	menu.select_page("shop")
	await capture("shop-weapons")
	for id: String in sector.shop.categories:
		sector.shop.select_category(id)
		await capture("shop-" + id)
		if id == "ammo" and wanted("shop-bulk"):
			sector.shop.select_model("x3")
			sector.shop.set_purchase_quantity(Ammunition.MAX_PURCHASE_BATCHES)
			await capture("shop-bulk")
		if id == "ships" and wanted("shop-owned"):
			sector.shop.select_model("liberator")
			await capture("shop-owned")
		if id == "ships" and wanted("shop-longwake"):
			sector.shop.select_model("piranha")
			await capture("shop-longwake")
		if id == "extras" and wanted("shop-controller"):
			sector.shop.select_model("ammo-cpu")
			await process_frame
			sector.shop.grid.get_parent().ensure_control_visible(sector.shop.cards["ammo-cpu"])
			await capture("shop-controller")
			sector.shop.select_model("rep-1")
		if id == "weapons" and wanted("shop-tier"):
			sector.shop.select_model("lf-3")
			await capture("shop-tier")
	sector.shop.select_category("all")
	menu.select_page("cargo")
	await capture("cargo")
	menu.select_page("refining")
	for tab: String in sector.resource_workshop.tabs:
		sector.resource_workshop.select_tab(tab)
		await capture("refining-" + tab)
		if tab == "refining" and wanted("refining-chain"):
			sector.resource_workshop.select_output("promerium")
			sector.resource_workshop.refine_amount.value = 6
			await capture("refining-chain")
			sector.resource_workshop.select_output("prometid")
		if tab == "update" and wanted("refining-engines"):
			sector.resource_workshop.select_group("engines")
			await capture("refining-engines")
			sector.resource_workshop.select_group("lasers")
	menu.select_page("skylab")
	await capture("foundry", 1.2)
	for id: String in ["promeriumRefinery", "storage", "transport"]:
		sector.skylab_menu.select_module(id)
		await capture("foundry-" + id)
	sector.skylab_menu.show_forecast()
	await capture("foundry-forecast")
	menu.select_page("research")
	await capture("research")
	sector.research_menu.selected = "shield_capacitors"
	await capture("research-capacitors")
	sector.research_menu.selected = "reinforced_plating"
	menu.select_page("gates")
	for gate: String in sector.gate_menu.tabs:
		sector.gate_menu.select(gate)
		await capture("gates-" + gate)
	if any(["gates-open", "gates-running"]):
		await gate_run_states()
	menu.select_page("settings")
	var tabs := sector.settings_menu.tabs
	for index in tabs.get_tab_count():
		if tabs.is_tab_hidden(index):
			continue
		tabs.current_tab = index
		await capture("settings-" + tabs.get_tab_title(index).to_lower())
	tabs.current_tab = 0
	menu.select_page("connection")
	await capture("connection")
	menu.show_home()


## Stage the client summary only. The offline pilot keeps their actual parts and operation.
func gate_run_states() -> void:
	var combat := sector.session.combat
	var saved := combat.gate_summary
	var gate: String = GalaxyGates.ORDER[0]
	var definition := GalaxyGates.info(gate)
	sector.gate_menu.select(gate)
	combat.gate_summary = {
		"active": true, "gate": gate, "map": definition.map, "open": true, "phase": "waiting",
		"wave": 0, "waves": definition.waves.size(), "lives": definition.lives, "entered": false,
		"builder": "Pilot 01", "pilots": 0, "countdown": GalaxyGates.FIRST_WAVE_DELAY,
		"paused": true, "received": Time.get_ticks_msec(),
	}
	await capture("gates-open")
	combat.gate_summary.merge({"phase": "fighting", "wave": 3, "pilots": 2, "countdown": -1.0, "paused": false}, true)
	await capture("gates-running")
	combat.gate_summary = saved


func tour_flight(menu: MainMenu) -> void:
	# The bay departure hands over the camera before the instruments slide in.
	await wait(9.0)
	sector.set_paused(false)
	await capture("flight-hud", 1.5)
	sector.set_paused(true)
	await capture("flight-menu")
	menu.show_home()
	await capture("flight-overview", 1.0)
	menu.select_page("quests")
	await capture("flight-quests")
	menu.select_page("shop")
	await capture("flight-shop")
	sector.set_paused(false)
	await wait(0.3)
	var navigation := sector.hud.navigation
	navigation.open_overview()
	await capture("map-local-flight")
	navigation.tabs.current_tab = 1
	await capture("map-network-flight")
	navigation.tabs.current_tab = 2
	await capture("map-journal")
	navigation.close_overview()
	await wait(0.2)
	sector.hud.layout.set_editing(true)
	await capture("hud-editor")
	sector.hud.layout.set_editing(false)


## Solo sector in every map, as map_layout_playthrough drives it.
func tour_maps() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.show_performance = false
	sector.main_menu.hide()
	sector.session.menu.hide()
	root.size = pixels
	DisplayServer.window_set_size(pixels)
	await wait(0.6)
	var navigation := sector.hud.navigation
	for map: int in SectorMaps.MAPS:
		var code := SectorMaps.code(map).to_lower()
		if not any(["map-local-" + code, "gate-prompt-" + code, "map-network-" + code]):
			continue
		sector.set_paused(false)
		sector.player.map_id = map
		sector.activate_map(map)
		for enemy: Alien in sector.aliens.values():
			enemy.set_physics_process(false)
		var origin := SectorMaps.origin(map)
		# Flying toward the first gate, close enough for the jump prompt.
		var destination: int = SectorMaps.endpoints(map).keys()[0]
		var gate := SectorMaps.gate_position(map, destination)
		sector.player.position = gate + (origin - gate).normalized() * 44.0
		sector.player.velocity = Vector3.ZERO
		sector.player.look_at(gate)
		navigation.waypoint_key = "gate%d" % destination
		navigation.manual_waypoint = true
		sector.toast_time = 0.0
		sector.hud.intro_time = FlightHud.INTRO_TIME
		await capture("gate-prompt-" + code, 1.2)
		sector.player.position = origin + Vector3(300, 60, 420)
		sector.player.look_at(origin)
		await wait(0.2)
		navigation.open_overview()
		navigation.tabs.current_tab = 0
		await capture("map-local-" + code)
		navigation.tabs.current_tab = 1
		await capture("map-network-" + code)
		navigation.close_overview()
	sector.queue_free()
	await process_frame
