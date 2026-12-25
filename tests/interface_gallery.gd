extends "res://tests/encounter_test.gd"
## Rendered captures of every menu, in-flight panel and map screen for visual
## review, saved in build/validation/interface/<tag>. Requires a rendered window.
## godot --path . --script res://tests/interface_gallery.gd -- [options]
## --ui-tag=before      output folder
## --ui-size=1920x1080  window size; the 1440 x 900 UI base stretches as players see it
## --ui-only=shop,map   keeps captures whose name contains any of these
## --ui-pilot=starter   a new pilot instead of the established one
## --ui-part=menus|flight|maps   one part of the tour (default: all)
## --ui-vision=1|2      a color-vision palette with symbols on the maps

const OUTPUT := "res://build/validation/interface"
const ENCOUNTERS := ["arrival-title", "arrival-title-reduced", "arrival-title-home-reduced", "arrival-title-m5",
		"combat-hud", "combat-hud-stacked", "gate-arena", "gate-arena-sealed", "rescue"]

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
	if part in ["", "maps"] or (part == "flight" and any(ENCOUNTERS)):
		await tour_maps()
	print("Interface gallery: %d checks, %d failed" % [checks, failures])
	quit(0 if failures == 0 else 1)


func tour_console() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	current_scene = sector
	sector.show_performance = false
	var menu := sector.main_menu
	if wanted("boot"):
		# Let the underline settle even on slow shader-compilation frames.
		await process_frame
		root.size = pixels
		DisplayServer.window_set_size(pixels)
		menu.fx.boot.snap_motion()
		await capture("boot", 0.25)
	# A slow preset sweep can outlive the boot screen and cover the menu footer.
	var limit := Time.get_ticks_msec() + 240000
	while menu.fx.boot.running or sector.session.combat.inventory.is_empty() or not sector.session.received_snapshot or sector.browser_warmup.busy():
		if Time.get_ticks_msec() >= limit:
			check(false, "Timed out waiting for offline graphics and pilot before menu captures")
			return
		await process_frame
	check(not sector.session.combat.inventory.is_empty(), "The offline pilot loads")
	root.size = pixels
	DisplayServer.window_set_size(pixels)
	await wait(1.0)
	if part != "flight":
		await tour_pages(menu)
		# A filtered tour may visit every station page in one frame. Let
		# outstanding station requests finish before launch is available.
		limit = Time.get_ticks_msec() + 15000
		while sector.session.combat.station_pending and Time.get_ticks_msec() < limit:
			await process_frame
	sector.session.launch()
	limit = Time.get_ticks_msec() + 15000
	while sector.preflight and Time.get_ticks_msec() < limit:
		await process_frame
	check(not sector.preflight, "The review pilot launched before the flight captures")
	await capture("launch", 0.4)
	if part == "menus" and any(["flight-gates-open", "flight-story"]):
		await wait(9.0)
		menu.select_page("gates")
		await gate_run_states(true)
		menu.select_page("quests")
		sector.hud.quests.show_story()
		await capture("flight-story")
		sector.set_paused(false)
	if part != "menus":
		await tour_flight(menu)
	if part != "flight" and wanted("hangar-away"):
		await away_hangar(menu)
	sector.queue_free()
	for authority in root.find_children("OfflineAuthority*", "SubViewport", false, false):
		(authority as OfflineAuthority).stop()
	await wait(0.5)


## Move the disposable pilot outside service range after the flight captures.
func away_hangar(menu: MainMenu) -> void:
	var server := sector.session.local_authority.server
	var ship := server.session.ships[sector.multiplayer.get_unique_id()]
	ship.position = Sector.STATION_POSITION + Vector3.UP * 400
	ship.velocity = Vector3.ZERO
	ship.hull = ship.max_hull * 0.72
	await wait(0.6)
	menu.select_page("hangar")
	var hangar := sector.equipment_menu
	var tile := hangar.slots["laser1"]
	hangar.select_item(tile.item_id)
	tile.grab_focus()
	await capture("hangar-away", 1.2)
	check(hangar.fitting_lock.is_visible_in_tree() and hangar.remove_button.disabled and not hangar.trade_button.disabled, "Flight browsing keeps trade available but requires the outpost to refit")


## Stage the private offer locally without sending a trade request.
func trade_preview() -> void:
	var combat := sector.session.combat
	var previous := combat.trade_state
	var trade := sector.equipment_menu.trade_menu
	combat.trade_state = {
		"partner": "Wingmate", "joined": true, "inviter": true, "other_confirmed": true,
		"own": {"items": [] if starter else ["store-0", "spare-2"], "credits": 0 if starter else 15000},
		"other": {"items": [{"model": "mp-1"}, {"model": "lf-2"}, {"model": "rep-1"}, {"model": "sg3n-b01"}], "credits": 2000},
	}
	trade.show()
	trade.refresh()
	await capture("player-trade")
	trade.hide()
	combat.trade_state = previous


func tour_pages(menu: MainMenu) -> void:
	menu.show_home()
	await capture("overview", 1.2)
	check(menu.research_pip.visible == (not starter), "The rail marks only unspent research points")
	if wanted("overview-wingman-off"):
		var wingman := sector.settings.offline_wingman
		sector.settings.offline_wingman = false
		await capture("overview-wingman-off")
		check(not menu.wingman_toggle.button_pressed, "Wingman switch reflects the offline preference")
		sector.settings.offline_wingman = wingman
	menu.select_page("hangar")
	await capture("hangar", 1.2)
	var hangar := sector.equipment_menu
	if wanted("hangar-ships") and not starter:
		# A filtered tour may have skipped the Hangar capture. The embedded
		# list takes its scale from the selector when it opens.
		if not wanted("hangar"):
			await wait(1.2)
		hangar.ship_choice.show_popup()
		await capture("hangar-ships")
		hangar.ship_choice.get_popup().hide()
	if any(["hangar-picker", "hangar-picker-fitted"]) and not starter:
		hangar.ship_choice.select(hangar.owned_ships.find("bigboy-1"))
		await capture("hangar-picker")
		hangar.ship_choice.select(hangar.owned_ships.find("starter"))
		await capture("hangar-picker-fitted")
		hangar.ship_choice.select(hangar.owned_ships.find("vengeance-1"))
		hangar.update_ship_preview()
	if wanted("hangar-proposal") and not starter:
		hangar.select_item("store-1")
		hangar.slots["generator9"].grab_focus()
		await capture("hangar-proposal")
		hangar.slots["generator9"].release_focus()
		hangar.select_item("")
	if any(["engineering", "engineering-empty", "engineering-planner", "engineering-details"]):
		hangar.toggle_engineering()
		await capture("engineering-empty")
		hangar.select_item(hangar.slots["laser1"].item_id)
		hangar.engineering.refresh()
		await capture("engineering")
		hangar.engineering.toggle_plan()
		await capture("engineering-planner")
		hangar.engineering.planner.show_details(true)
		await capture("engineering-details")
		hangar.toggle_engineering()
		hangar.select_item("")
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
		if id == "weapons" and wanted("shop-tern-reward"):
			sector.shop.select_model("lf-4")
			await capture("shop-tern-reward")
		if id == "ammo" and wanted("shop-reward"):
			sector.shop.select_model("x4")
			await capture("shop-reward")
		if id == "ships" and wanted("shop-active"):
			var data := StationUi.inventory(sector)
			sector.shop.select_model(ShipCatalog.canonical(data["ships"][data["active_ship"]]))
			await capture("shop-active")
		if id == "ships" and wanted("shop-owned") and not starter:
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
		if id == "transport" and not starter:
			sector.skylab_menu.amounts["prometium"].value = 250
		await capture("foundry-" + id)
		if id == "promeriumRefinery":
			sector.skylab_menu.tabs.current_tab = 1
			await capture("foundry-upgrade")
	sector.skylab_menu.show_forecast()
	# The forecast is worked out on another thread; show the finished page.
	var forecast_started := Time.get_ticks_msec()
	while sector.skylab_menu.forecast.result == null and Time.get_ticks_msec() - forecast_started < 20000:
		await process_frame
	check(sector.skylab_menu.forecast.result != null, "the production forecast finishes")
	print("Forecast ready after %d ms" % (Time.get_ticks_msec() - forecast_started))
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
		if tabs.get_tab_title(index) == "CONTROLS" and wanted("settings-listening"):
			sector.settings_menu.begin_binding("fire")
			await capture("settings-listening")
			sector.settings_menu.pending_action = ""
			sector.settings_menu.sync_controls()
		if tabs.get_tab_title(index) == "GRAPHICS" and wanted("settings-advanced"):
			# Filtered tours may skip the first capture and its layout pass.
			await wait(0.3)
			var scroll := tabs.get_tab_control(index) as ScrollContainer
			scroll.ensure_control_visible(sector.settings_menu.graphics_toggles.film_effects)
			scroll.scroll_vertical += 28
			await capture("settings-advanced")
			scroll.scroll_vertical = 0
		if tabs.get_tab_title(index) in ["GRAPHICS", "CONTROLS"] and wanted("settings-" + tabs.get_tab_title(index).to_lower() + "-end"):
			await wait(0.3)
			var scroll := tabs.get_tab_control(index) as ScrollContainer
			scroll.scroll_vertical = ceili(scroll.get_v_scroll_bar().max_value)
			await capture("settings-" + tabs.get_tab_title(index).to_lower() + "-end")
			check(not sector.settings_menu.scroll_fade.visible, "No lower fade at the end of a tab")
			scroll.scroll_vertical = 0
		if tabs.get_tab_title(index) == "ACCESSIBILITY" and wanted("settings-symbols"):
			var options := sector.settings.accessibility
			var previous := Vector2i(options.vision, int(options.symbols))
			options.vision = HudPalette.RED_GREEN
			options.symbols = true
			sector.settings_menu.accessibility.sync()
			await capture("settings-symbols")
			options.vision = previous.x
			options.symbols = bool(previous.y)
			sector.settings_menu.accessibility.sync()
	tabs.current_tab = 0
	menu.select_page("connection")
	await capture("connection")
	if wanted("connection-server") or wanted("connection-advanced"):
		sector.session.show_online_options()
		await capture("connection-server")
		if sector.session.advanced_button.visible:
			sector.session.advanced_button.pressed.emit()
			await capture("connection-advanced")
	menu.show_home()


## Stage the client summary and its local navigation contact only. The offline pilot keeps their actual parts and operation.
func gate_run_states(in_flight := false) -> void:
	var previous_rift := sector.open_rift
	var combat := sector.session.combat
	var saved := combat.gate_summary
	var gate: String = GalaxyGates.ORDER[0]
	var definition := GalaxyGates.info(gate)
	sector.gate_menu.select(gate)
	sector.open_rift = definition.map
	combat.gate_summary = {
		"active": true, "gate": gate, "map": definition.map, "open": true, "phase": "waiting",
		"wave": 0, "waves": definition.waves.size(), "lives": definition.lives, "entered": false,
		"builder": "Pilot 01", "pilots": 0, "countdown": GalaxyGates.FIRST_WAVE_DELAY,
		"paused": true, "received": Time.get_ticks_msec(),
	}
	if in_flight:
		await capture("flight-gates-open")
	else:
		await capture("gates-open")
		combat.gate_summary.merge({"phase": "fighting", "wave": 3, "pilots": 2, "countdown": -1.0, "paused": false}, true)
		await capture("gates-running")
	sector.open_rift = previous_rift
	combat.gate_summary = saved


func tour_flight(menu: MainMenu) -> void:
	# The bay departure hands over the camera before the instruments slide in.
	var limit := Time.get_ticks_msec() + 60000
	while sector.departure != null and Time.get_ticks_msec() < limit:
		await process_frame
	await wait(3.0)
	sector.set_paused(false)
	await capture("flight-hud", 1.5)
	sector.set_paused(true)
	await capture("flight-menu")
	menu.show_home()
	await capture("flight-overview", 1.0)
	menu.select_page("quests")
	await capture("flight-quests")
	sector.hud.quests.show_story()
	await capture("flight-story")
	menu.select_page("gates")
	await gate_run_states(true)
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
	check(sector.hud.layout.editing, "The HUD editor opened in flight")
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
	var options := AccessibilityOptions.new()
	options.vision = int(option("vision", "0"))
	options.symbols = options.vision > 0
	HudPalette.apply(options)
	for map: int in SectorMaps.MAPS:
		if part == "flight":
			break
		var code := SectorMaps.code(map).to_lower()
		var menu_m5 := map == SectorMaps.LAST_LIGHT and wanted("flight-menu-m5")
		var bright := "flight-hud-" + code
		var backdrop := map in [0, 1, 3] and wanted(bright)
		var last_light := map == 3 and wanted("gate-prompt-m4-to-m5")
		if not menu_m5 and not last_light and not backdrop and not any(["map-local-" + code, "gate-prompt-" + code, "map-network-" + code, "map-hover-" + code, "map-route-" + code, "map-rift-" + code]):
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
		await process_frame
		await process_frame
		sector.hud.intro_time = FlightHud.INTRO_TIME
		sector.hud.arrival.age = sector.hud.arrival.TITLE_TIME
		await capture("gate-prompt-" + code, 0.6)
		if menu_m5:
			sector.set_paused(true)
			await capture("flight-menu-m5")
			check(sector.settings_menu.flight_plate.title.text == "Last Light", "Flight menu uses the M5 plate")
			sector.set_paused(false)
		if backdrop:
			sector.player.position = gate + (origin - gate).normalized() * 430.0
			sector.player.look_at(gate if map != 1 else origin)
			await capture(bright)
		if last_light:
			gate = SectorMaps.gate_position(map, SectorMaps.LAST_LIGHT)
			sector.player.position = gate + (origin - gate).normalized() * 44.0
			sector.player.look_at(gate)
			navigation.waypoint_key = "gate%d" % SectorMaps.LAST_LIGHT
			await capture("gate-prompt-m4-to-m5")
			check(sector.hud.arrival.destination == SectorMaps.LAST_LIGHT and sector.hud.arrival.prompt_rect.has_area(), "The M4 gate offers Last Light")
			navigation.waypoint_key = "gate%d" % destination
		sector.player.position = origin + Vector3(300, 60, 420)
		sector.player.look_at(origin)
		await wait(0.2)
		navigation.open_overview()
		navigation.tabs.current_tab = 0
		await capture("map-local-" + code)
		navigation.tabs.current_tab = 1
		await capture("map-network-" + code)
		if any(["map-hover-" + code, "map-route-" + code, "map-rift-" + code]):
			await tour_map_states(navigation, code)
		navigation.close_overview()
	if any(ENCOUNTERS):
		await tour_encounters()
	sector.queue_free()
	await process_frame


## Pointer states, the route preview and an open galaxy gate.
func tour_map_states(navigation: FlightNavigation, code: String) -> void:
	navigation.network_plot.hovered_map = 2 if sector.map_id == 3 else 3
	await capture("map-route-" + code)
	navigation.network_plot.hovered_map = -1
	if sector.map_id == 0:
		sector.open_rift = 6
		navigation.contact_cache_map = -1
		await capture("map-rift-" + code)
		sector.open_rift = -1
		navigation.contact_cache_map = -1
	navigation.tabs.current_tab = 0
	var foes := navigation.contacts().filter(func(contact: Dictionary): return contact["ship"] is Alien)
	navigation.plot.hovered_key = foes[-1]["key"] if not foes.is_empty() else ""
	await capture("map-hover-" + code)
	navigation.plot.hovered_key = ""


func tour_encounters() -> void:
	var player := sector.player
	var hud := sector.hud
	sector.set_paused(false)
	player.map_id = 0
	sector.activate_map(0)
	player.position = Sector.SPAWN_POSITION
	await process_frame
	await process_frame
	sector.toast_time = 0.0
	var fov := player.camera.fov
	for enemy: Alien in sector.world_aliens.values():
		enemy.set_physics_process(false)
	if any(["combat-hud", "combat-hud-stacked", "rescue"]):
		var enemy := sector.aliens[1]
		player.position = Vector3(500, 350, 600)
		enemy.position = player.position + Vector3(14, 5, -78)
		player.look_at(enemy.position + Vector3(-30, -14, 0))
		enemy.look_at(player.position)
		sector.select_target(enemy)
		sector.auto_fire = true
		player.shield = 0.0
		player.hull = player.max_hull * 0.24
		sector.cargo = {"prometium": sector.cargo_capacity}
		await wait(1.5)
		enemy.take_damage(player.laser_damage, player)
		SectorVisuals.laser(sector, player.global_position, enemy.global_position, false)
		await capture("combat-hud", 0.12)
		if wanted("combat-hud-stacked"):
			# Check the two alerts together on a pilot's centered notification stack.
			var options := AccessibilityOptions.new()
			options.symbols = true
			options.vision = HudPalette.RED_GREEN
			HudPalette.apply(options)
			hud.layout.entries["context"] = {"position": Vector2(0.5, 0.31), "scale": 0.85}
			await capture("combat-hud-stacked")
			hud.layout.entries.erase("context")
			HudPalette.apply(sector.settings.accessibility)
		sector.select_target(null)
		sector.auto_fire = false
		sector.cargo.clear()
		player.alive = false
		sector.player_respawn = Sector.RESPAWN_SECONDS * 0.6
		await capture("rescue")
		player.reset_health()
		sector.objective_stage = 1
		await process_frame
		await process_frame
	for label: String in ["arrival-title", "arrival-title-reduced", "arrival-title-home-reduced", "arrival-title-m5"]:
		if not wanted(label):
			continue
		var source := 3 if label.ends_with("m5") else (1 if label.contains("home") else 0)
		player.map_id = source
		sector.activate_map(source)
		await process_frame
		await process_frame
		var reduced := sector.settings.reduce_motion
		sector.settings.reduce_motion = label.ends_with("reduced")
		player.map_id = SectorMaps.LAST_LIGHT if source == 3 else 1 - source
		player.position = SectorMaps.arrival(player.map_id, source)
		sector.session.finish_local_jump()
		player.camera.fov = fov
		await wait(1.4)
		hud.arrival.age = hud.arrival.TITLE_TIME * 0.5
		await capture(label, 0.05)
		check(hud.arrival.title_rect.has_area() and hud.arrival.progress == 0, "Arrival occupies its own moment in " + label)
		sector.settings.reduce_motion = reduced
		player.map_id = 0
		sector.activate_map(0)
		await process_frame
		await process_frame
	if any(["gate-arena", "gate-arena-sealed"]):
		var gate := GalaxyGates.info("vashar")
		player.map_id = gate["map"]
		player.position = SectorMaps.arrival(player.map_id, 0)
		sector.session.finish_local_jump()
		player.camera.fov = fov
		var run := {"active": true, "gate": "vashar", "map": player.map_id, "phase": "interval",
				"wave": 2, "waves": gate["waves"].size(), "lives": gate["lives"],
				"countdown": GalaxyGates.WAVE_DELAY, "received": Time.get_ticks_msec()}
		sector.session.combat.gate_summary = run
		await capture("gate-arena", 4.5)
		run["phase"] = "fighting"
		run["wave"] = 3
		run["countdown"] = -1.0
		sector.session.prompt_after = 0
		hud.arrival.age = hud.arrival.TITLE_TIME
		await capture("gate-arena-sealed")
		sector.session.combat.gate_summary = {}
