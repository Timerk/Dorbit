extends "res://tests/dedicated_server_test.gd"
## Catalog navigation, real purchases and rendered layout at supported window sizes.


func press(client: Sector, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	client._unhandled_input(event)
	await process_frame
	await process_frame


func capture(client: Sector, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://build/validation")
	check(client.get_viewport().get_texture().get_image().save_png("res://build/validation/" + label + ".png") == OK, "Save rendered " + label)


func click(client: Sector, control: Control) -> void:
	# Route real mouse events through the card's image and nested controls.
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = control.get_global_rect().get_center()
		event.pressed = pressed
		client.get_viewport().push_input(event)
		await process_frame
	await process_frame
	await process_frame


func type_quantity(client: Sector, value: String) -> void:
	await click(client, client.shop.purchase_input)
	client.shop.purchase_input.select_all()
	var erase := InputEventKey.new()
	erase.keycode = KEY_BACKSPACE
	erase.pressed = true
	client.get_viewport().push_input(erase)
	for character in value:
		var event := InputEventKey.new()
		event.unicode = character.unicode_at(0)
		event.pressed = true
		client.get_viewport().push_input(event)
	await settle()


func check_bulk_purchase(server: Sector, client: Sector) -> void:
	var shop := client.shop
	var combat := client.session.combat
	client.session.menu.hide()
	await press(client, KEY_B)
	shop.select_category("engines")
	shop.select_model("g3n-1010")
	check(server.session.store.commit({"pilot0": 100000}), "Fund bulk purchase checks")
	server.session.combat.records[client.multiplayer.get_unique_id()]["credits"] = 100000
	await replicate(server)
	await click(client, shop.purchase_increase)
	check(shop.purchase_quantity == 2 and shop.price.text == "Total: 4,000 CR", "Plus increments quantity and total by one item")
	await click(client, shop.purchase_decrease)
	check(shop.purchase_quantity == 1 and shop.purchase_decrease.disabled, "Minus decrements by one and stops at one")
	await type_quantity(client, "")
	check(shop.purchase_quantity == 0 and shop.buys["g3n-1010"].disabled, "Clearing the field permits editing and blocks buying")
	await type_quantity(client, "0")
	check(shop.purchase_quantity == 1 and shop.purchase_input.text == "1", "Zero normalizes to the minimum quantity")
	for value: String in ["abc", "1.5"]:
		await type_quantity(client, value)
		check(shop.purchase_quantity == 0 and shop.buys["g3n-1010"].disabled, "Noninteger input cannot submit a purchase: " + value)
	await type_quantity(client, "1000")
	check(shop.purchase_quantity == 999 and shop.purchase_input.text == "999", "Oversized input clamps to the maximum without truncating digits")
	await type_quantity(client, "999")
	check(shop.purchase_quantity == 999 and shop.purchase_increase.disabled and shop.buys["g3n-1010"].disabled and shop.availability.text == "Need 1,898,000 more CR", "Maximum quantity and full-batch affordability are enforced")
	await type_quantity(client, "3")
	check(shop.purchase_quantity == 3 and shop.price.text == "Total: 6,000 CR" and shop.balance.text == "After: 94,000 CR", "Typing a quantity updates total and remaining balance")
	shop.purchase_input.release_focus()
	await settle()
	for dimensions in [Vector2i(960, 600), Vector2i(1440, 900)]:
		client.get_viewport().size = dimensions
		await settle()
		check(shop.get_global_rect().encloses(shop.purchase_controls.get_global_rect()) and shop.get_global_rect().encloses(shop.buys["g3n-1010"].get_global_rect()), "Quantity and buy controls fit at %s" % dimensions)
		check(shop.purchase_controls.size.y <= 40 and shop.purchase_input.size.x >= 60, "Quantity label and input remain readable in a compact row at %s" % dimensions)
		await capture(client, "shop-quantity-%d" % dimensions.x)
	var before := combat.inventory.duplicate(true)
	var sequence: int = before["revision"] + 1
	shop.buys["g3n-1010"].pressed.emit()
	check(combat.station_pending and shop.purchase_input.editable and not shop.buys["g3n-1010"].disabled, "A bulk purchase does not flash a lock while its reply is quick")
	shop.buys["g3n-1010"].pressed.emit()
	stall_station(client)
	shop.refresh()
	check(not shop.purchase_input.editable and shop.purchase_increase.disabled, "A slow bulk purchase locks quantity controls")
	await station_settled(client)
	await replicate(server)
	check(client.credits == 94000 and combat.inventory["revision"] == sequence and combat.inventory["items"].size() == before["items"].size() + 3, "Double click commits exactly three items and one total charge")
	for suffix: String in ["", "-2", "-3"]:
		check(combat.inventory["items"]["purchase-%d%s" % [sequence, suffix]] == {"model": "g3n-1010", "ship": "", "slot": ""}, "Each bulk item has a unique stored identity " + suffix)
	check(Equipment.stats(combat.inventory) == Equipment.stats(before), "Bulk buying preserves installed stats")
	var saved: Dictionary = server.session.store.pilots["pilot0"].duplicate(true)
	var disk_before := FileAccess.get_file_as_string(server.session.store.path)
	await station_reply(client, sequence, "buy", "g3n-1010:3")
	check(client.credits == 94000 and without_industry(server.session.store.pilots["pilot0"]) == without_industry(saved), "Duplicate batch request cannot charge or grant items again")
	for subject: String in ["g3n-1010:0", "g3n-1010:-1", "g3n-1010:1000", "g3n-1010:1.5", "g3n-1010:", "g3n-1010:2:3", "lf-4:3", "g3n-1010:999"]:
		await station_reply(client, sequence + 1, "buy", subject)
		check(without_industry(server.session.store.pilots["pilot0"]) == without_industry(saved) and conserved_ledger(FileAccess.get_file_as_string(server.session.store.path)) == conserved_ledger(disk_before), "Invalid or unaffordable batch preserves saved wallet, inventory, cargo and revision while industry advances: " + subject)
	shop.select_model("g3n-2010")
	check(shop.purchase_quantity == 1, "Selecting another item resets its quantity to one")
	shop.select_category("ships")
	check(not shop.purchase_controls.visible, "Ships retain single-hull purchasing")
	client.session.disconnect_session("Bulk restart check")
	await wait_until(func(): return server.session.ships.is_empty())
	server.session.disconnect_session("Bulk restart check")
	check(host_session(server, 24735) == OK, "Server reloads the bulk transaction")
	client.session.join("127.0.0.1", test_port(24735))
	await wait_until(admitted.bind(client), 8.0, "client is admitted")
	await replicate(server)
	await station_reply(client, sequence, "buy", "g3n-1010:3")
	check(client.credits == 94000 and combat.inventory == saved["equipment"], "Bulk ownership and duplicate protection survive restart and reconnect")
	check(server.session.store.commit({"pilot0": 2000000}), "Fund the maximum batch")
	server.session.combat.records[client.multiplayer.get_unique_id()]["credits"] = 2000000
	await station_reply(client, sequence + 1, "buy", "g3n-1010:999")
	check(client.credits == 2000 and combat.inventory["revision"] == sequence + 1 and combat.inventory["items"].size() == saved["equipment"]["items"].size() + 999 and combat.inventory["items"].has("purchase-%d-999" % (sequence + 1)), "Maximum batch grants 999 unique items through the real RPC and charges the exact total")


func check_flight_pages(client: Sector, prefix: String) -> void:
	var menu := client.main_menu
	var position := client.player.position
	var hull := client.player.hull
	var credits := client.credits
	var inventory := client.session.combat.inventory.duplicate(true)
	client.set_paused(true)
	await settle()
	await click(client, client.settings_menu.ship_menus_button)
	check(menu.home.visible and menu.visible and not client.settings_menu.pause_panel.visible and not client.preflight, "%s Esc menu opens the shared flight Overview without docking" % prefix)
	await click(client, menu.resume_button)
	for dimensions in [Vector2i(960, 600), Vector2i(1440, 900), Vector2i(1920, 1080)]:
		client.get_viewport().size = dimensions
		root.size = dimensions
		await press(client, KEY_B)
		check(menu.visible and client.shop.visible and menu.selected_page == "shop", "%s B opens the shared Shop header and sidebar at %s" % [prefix, dimensions])
		await press(client, KEY_I)
		check(menu.visible and client.equipment_menu.visible and menu.selected_page == "hangar", "%s I opens the shared Hangar" % prefix)
		await press(client, KEY_C)
		check(menu.visible and client.hud.quests.visible and menu.selected_page == "quests", "%s C opens the shared Quests" % prefix)
		await press(client, KEY_F7)
		check(client.session.menu.visible and menu.visible, "%s F7 opens Connection inside the shared shell" % prefix)
		for page: String in menu.navigation:
			await click(client, menu.navigation[page])
			var panel: Control
			match page:
				"overview": panel = menu.home
				"hangar": panel = client.equipment_menu
				"shop", "cargo": panel = client.shop
				"refining": panel = client.resource_workshop
				"research": panel = client.research_menu
				"quests": panel = client.hud.quests
				"settings": panel = client.settings_menu.panel
				"connection": panel = client.session.menu
				"skylab": panel = client.skylab_menu
				_: panel = client.gate_menu
			check(panel.is_visible_in_tree() and menu.selected_page == page and menu.resume_button.is_visible_in_tree(), "%s flight %s remains reachable at %s" % [prefix, page, dimensions])
			# Quests and the station rail can live on different CanvasLayers.
			var content := menu.get_global_transform_with_canvas() * menu.content_rect()
			var page_rect := panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, panel.size)
			check(content.grow(1).encloses(page_rect), "%s flight %s fits beside the navigation at %s" % [prefix, page, dimensions])
			check(not client.preflight and client.paused and not client.settings_menu.pause_panel.visible and not menu.start_button.is_visible_in_tree(), "%s flight %s does not dock, launch or overlay the pause menu" % [prefix, page])
			if StationUi.offline_preview(client):
				if page == "hangar":
					check(client.equipment_menu.activate_button.disabled and not client.equipment_menu.reason("starter-laser", "").is_empty(), "Offline flight cannot activate or fit equipment")
				elif page == "shop":
					check(client.shop.buys[client.shop.selected_model].disabled, "Offline flight cannot purchase equipment")
				elif page == "cargo":
					check(client.shop.sell_all.disabled and client.shop.sells.values().all(func(button: Button): return button.disabled), "Offline flight cannot sell cargo")
				elif page == "quests":
					check(client.hud.quests.contract_accept.disabled, "Offline flight cannot accept hunts")
				elif page == "refining":
					check(client.resource_workshop.refine_button.disabled and client.resource_workshop.upgrade_button.disabled, "Offline flight cannot refine or apply resource boosts")
			if page in ["hangar", "cargo"]:
				await capture(client, "%s-flight-%s-%d" % [prefix, page, dimensions.x])
		await click(client, menu.resume_button)
		check(not menu.visible and not client.paused and not client.session.menu.visible and not client.gate_menu.visible, "%s Resume closes the shell and its pages" % prefix)
		await press(client, KEY_I)
		await press(client, KEY_ESCAPE)
		check(not menu.visible and not client.equipment_menu.visible and not client.paused, "%s Esc closes the flight Hangar and resumes" % prefix)
	await press(client, KEY_F7)
	client.settings_menu.open(true)
	await settle()
	client.settings_menu.close()
	await settle()
	check(menu.visible and client.session.menu.visible and client.paused, "%s Connection Settings Back restores the shared Connection page" % prefix)
	check(not client.session.connection_footer.is_visible_in_tree(), "%s console hides redundant session navigation" % prefix)
	await press(client, KEY_ESCAPE)
	check(not client.paused and not menu.visible and not client.session.menu.visible, "%s Escape from Connection resumes flight" % prefix)
	check(client.player.position == position and client.player.hull == hull and client.credits == credits and client.session.combat.inventory == inventory and not client.session.combat.station_pending, "%s flight browsing preserves position, health, wallet and fitting without a station request" % prefix)


func run() -> void:
	var server := make_sector("ShopServer", true, 24735)
	check(server.session.store.commit({"pilot0": 12000}), "Seed a purchase budget")
	var client := make_sector("ShopPilot")
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	client.session.join("127.0.0.1", test_port(24735))
	await wait_until(admitted.bind(client), 8.0, "client is admitted")
	await replicate(server)
	check(client.session.active, "Pilot authenticates")
	if not client.session.active:
		finish()
		return
	var combat := client.session.combat
	var shop := client.shop
	client.get_viewport().size = Vector2i(960, 600)
	client.get_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if DisplayServer.get_name() != "headless":
		var screen := TextureRect.new()
		screen.texture = client.get_viewport().get_texture()
		root.add_child(screen)
		root.size = Vector2i(960, 600)
	await press(client, KEY_B)
	check(shop.visible and client.paused and not client.settings_menu.pause_panel.visible, "B opens the shop and suppresses flight and pause controls")
	check(shop.selected_model == "laser" and shop.cards.keys().filter(func(model: String): return shop.cards[model].visible) == Equipment.catalog_models(), "All equipment opens with equipment only and the laser selected")
	await click(client, client.main_menu.navigation["cargo"])
	check(shop.cargo_page.visible and not shop.equipment_page.visible and shop.sells.size() == 8, "Trading navigation opens all eight ore cards without overlapping the equipment catalog")
	check(Rect2(Vector2.ZERO, Vector2(960, 600)).encloses(shop.get_global_rect()), "Trading fits the minimum viewport with category-shop navigation")
	await capture(client, "shop-cargo")
	await click(client, client.main_menu.navigation["shop"])
	check(shop.equipment_page.visible and not shop.cargo_page.visible and shop.selected_model == "laser", "Equipment navigation restores the selected catalog item")
	check(client.credits == 12000 and combat.inventory["revision"] == 0, "Switching shop pages sends no purchase or sale")
	for dimensions in [Vector2i(960, 600), Vector2i(1440, 900)]:
		client.get_viewport().size = dimensions
		await settle()
		check(Rect2(Vector2.ZERO, Vector2(dimensions)).encloses(shop.get_global_rect()), "Shop stays inside %s" % dimensions)
		var catalog_scroll := shop.grid.get_parent() as ScrollContainer
		check(shop.grid.size.x <= catalog_scroll.size.x, "Catalog fits horizontally at %s" % dimensions)
		catalog_scroll.scroll_vertical = 10000
		await settle()
		check(catalog_scroll.scroll_vertical > 0 and catalog_scroll.get_global_rect().grow(0.5).encloses(shop.cards[Equipment.catalog_models().back()].get_global_rect()), "Catalog scroll reaches the last equipment item at %s" % dimensions)
		catalog_scroll.scroll_vertical = 0
		check(shop.get_global_rect().encloses(shop.buys[shop.selected_model].get_global_rect()), "Buy control fits at %s" % dimensions)
		if dimensions.x == 960:
			await capture(client, "shop-960")
	await capture(client, "shop-1440")
	client.get_viewport().size = Vector2i(960, 600)
	await settle()
	var tab_bounds := shop.categories["all"].get_global_rect()
	var title_bounds := shop.page_title.get_global_rect()
	for category: String in ["weapons", "generators", "shields", "engines"]:
		shop.categories[category].pressed.emit()
		await settle()
		check(shop.categories["all"].get_global_rect().is_equal_approx(tab_bounds) and shop.page_title.get_global_rect().is_equal_approx(title_bounds),
			"Shop tabs and title stay fixed at 960 x 600 for %s (%s vs %s)" % [category, tab_bounds, shop.categories["all"].get_global_rect()])
		var expected: Array = {
			"weapons": ["laser", "mp-1", "lf-2", "lf-3", "lf-4", "hst-1", "hst-2"],
			"shields": ["shield", "sg3n-a02", "fs-01", "sg3n-a03", "sg3n-b00", "sg3n-b01", "sg3n-b02"],
			"engines": ["g3n-1010", "g3n-2010", "g3n-3210", "g3n-3310", "g3n-6900", "g3n-7900"],
			"generators": ["shield", "sg3n-a02", "fs-01", "sg3n-a03", "sg3n-b00", "sg3n-b01", "sg3n-b02", "g3n-1010", "g3n-2010", "g3n-3210", "g3n-3310", "g3n-6900", "g3n-7900"],
		}[category]
		check(shop.cards.keys().filter(func(model: String): return shop.cards[model].visible) == expected, "Category %s filters the catalog" % category)
		check(shop.selected_model in expected and shop.buys[shop.selected_model].visible, "Category %s selects a purchasable item" % category)
	shop.select_category("extras")
	check(not shop.purchase_controls.visible and shop.purchase_quantity == 1, "One-per-type items use a single purchase")
	shop.categories["generators"].pressed.emit()
	await settle()
	await click(client, shop.cards["shield"])
	await settle()
	check(shop.product_title.text == "Ward I" and shop.price.text == "8,000 CR" and shop.bonus.text.contains("1000") and shop.bonus.text.contains("40%"), "Selecting a shield shows capacity and absorption with its price")
	await capture(client, "shop-generators")
	await press(client, KEY_I)
	check(client.equipment_menu.visible and not shop.visible and client.paused, "I switches to the separate equipment screen")
	await press(client, KEY_B)
	check(shop.visible and not client.equipment_menu.visible and shop.selected_model == "shield", "B returns to the selected shop item")
	await click(client, client.main_menu.navigation["hangar"])
	await settle()
	check(client.equipment_menu.visible and not shop.visible, "Shop navigation opens equipment without overlapping panels")
	await press(client, KEY_B)
	var before: Dictionary = combat.inventory.duplicate(true)
	shop.buys["shield"].pressed.emit()
	check(combat.station_pending and not shop.buys["shield"].disabled, "Buying keeps the button steady while the reply is quick")
	shop.buys["shield"].pressed.emit()
	stall_station(client)
	shop.refresh()
	check(shop.buys["shield"].disabled and shop.availability.text == StationUi.WAITING, "A slow purchase disables buying and says why")
	await station_settled(client)
	await replicate(server)
	check(client.credits == 4000 and combat.inventory["items"].size() == before["items"].size() + 1, "A double click sends one committed purchase")
	check(combat.inventory["items"]["purchase-1"] == {"model": "shield", "ship": "", "slot": ""}, "Bought equipment goes into storage")
	check(Equipment.stats(combat.inventory) == Equipment.stats(before), "Buying never installs equipment or changes ship stats")
	check(shop.stock.text == "2 OWNED" and shop.ownership.text.contains("1 in storage"), "Server inventory refreshes the displayed ownership count")
	shop.categories["ships"].pressed.emit()
	await settle()
	check(shop.models_in_category("ships").size() == 12 and shop.grid.visible and not shop.empty_catalog.visible, "Ships lists all twelve purchasable hulls")
	check(shop.catalog_count.visible and shop.catalog_count.text == "1 OF 12 OWNED", "Ships reports the owned hull count")
	shop.select_model("phoenix")
	check(shop.compare_title.text.contains("BASE HULL VALUES"), "Hull comparisons identify base values")
	check(shop.price.text == "Free hull" and shop.buys["phoenix"].text == "CLAIM HULL" and not shop.buys["phoenix"].disabled, "Pinhole can be claimed without spending credits")
	shop.select_model("liberator")
	check(shop.product_title.text == "Waymark" and shop.bonus.text.contains("116,000 hull") and shop.product_title.tooltip_text.contains("4 laser / 6 shared generator / 2 extra slots") and not shop.buys["liberator"].visible and not shop.open_hangar.visible and shop.stock.text == "ACTIVE SHIP", "Owned Waymark shows its model and stats and blocks another purchase")
	check(shop.offer_counts["liberator"].text == "ACTIVE" and not shop.offer_prices["liberator"].is_visible_in_tree() and not shop.price.is_visible_in_tree(), "Active hull has an ownership badge instead of a second purchase price")
	await capture(client, "shop-ships")
	shop.categories["weapons"].pressed.emit()
	check(server.session.store.commit({"pilot0": 500}), "Set a low wallet through persistence")
	server.session.combat.records[client.multiplayer.get_unique_id()]["credits"] = 500
	await replicate(server)
	await settle()
	check(shop.buys["laser"].disabled and shop.availability.text == "Need 9,500 more CR", "Insufficient funds disable buying and show the shortfall")
	shop.buys["laser"].pressed.emit()
	await settle()
	check(not combat.station_pending and combat.inventory["revision"] == 1, "A disabled purchase cannot send an intent")
	await capture(client, "shop-insufficient")
	combat.preview_tools_available = true
	await settle()
	check(Rect2(Vector2.ZERO, Vector2(960, 600)).encloses(shop.get_global_rect()) and shop.get_global_rect().encloses(shop.test_credits_button.get_global_rect()), "Low-funds shop and preview tools fit at the minimum window size")
	combat.preview_tools_available = false
	check(server.session.store.commit({"pilot0": 12000}), "Restore wallet for station blocker checks")
	server.session.combat.records[client.multiplayer.get_unique_id()]["credits"] = 12000
	await replicate(server)
	client.player.time_since_hit = 0
	await settle()
	check(not shop.buys["laser"].disabled, "Purchases stay available after damage")
	client.player.time_since_hit = 5
	client.player.position = Vector3(0, 0, 400)
	await settle()
	check(shop.visible and not shop.buys["laser"].disabled, "Purchases stay available away from the station")
	await press(client, KEY_I)
	var hangar := client.equipment_menu
	hangar.select_item("starter-laser")
	await settle()
	check(hangar.visible and hangar.remove_button.disabled and hangar.status.text == "Move within 120 m of Outpost 01 to refit.", "The hangar opens in flight but explains where equipment can change")
	await capture(client, "hangar-in-flight")
	await press(client, KEY_B)
	client.player.position = Sector.SPAWN_POSITION
	await press(client, KEY_C)
	check(client.hud.quests.visible and not shop.visible and client.paused, "C switches to contracts without overlapping screens")
	await press(client, KEY_B)
	check(shop.visible and not client.hud.quests.visible and client.paused, "B switches back to the shop")
	await press(client, KEY_ESCAPE)
	check(not shop.visible and not client.paused, "Esc resumes flight")
	await press(client, KEY_B)
	await press(client, KEY_F7)
	check(client.session.menu.visible and not shop.visible, "F7 closes the shop for the session menu")
	await check_bulk_purchase(server, client)
	client.session.disconnect_session("Shop test complete")
	await wait_until(func(): return not shop.visible)
	check(not shop.visible, "Disconnect closes the shop")
	finish()
