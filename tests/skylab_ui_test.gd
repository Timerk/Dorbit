extends "res://tests/shop_test.gd"
## Module clicks, authoritative controls and rendered 960/1440 layouts.


func run() -> void:
	var server := make_sector("IndustryServer", true, 24745)
	var client := make_sector("IndustryPilot")
	client.client_only = true
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	client.session.join("127.0.0.1", test_port(24745))
	await wait_until(admitted.bind(client), 8.0, "client is admitted")
	var id := client.multiplayer.get_unique_id()
	server.session.store.commit({"pilot0": 1000000})
	server.session.combat.sync_lab_accounts()
	server.session.combat.publish_inventory(id)
	await settle()
	check(client.session.active, "Skylab UI authenticates with the existing session")
	if not client.session.active:
		finish()
		return
	var menu := client.skylab_menu
	if DisplayServer.get_name() != "headless":
		client.get_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var screen := TextureRect.new()
		screen.texture = client.get_viewport().get_texture()
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.add_child(screen)
	for dimensions in [Vector2i(2560, 1440), Vector2i(1920, 1080), Vector2i(1440, 900), Vector2i(960, 600)]:
		client.get_viewport().size = dimensions
		root.size = dimensions
		await click(client, client.main_menu.navigation["skylab"])
		await settle(.3)
		check(menu.visible and not client.gate_menu.visible, "Skylab replaces the Galaxy Gates page")
		check(menu.buttons.size() == 12 and menu.ore_labels.size() == 8 and menu.ore_labels.has("xenomit"), "All modules and eight separate resource capacities are displayed")
		check(client.main_menu.content_rect().grow(1).encloses(menu.get_global_rect()), "Industry screen fits %s" % dimensions)
		check(menu.get_global_rect().position.distance_to(client.main_menu.content_rect().position) < 1 and menu.get_global_rect().size.distance_to(client.main_menu.content_rect().size) < 1, "Skylab fills the entire navigation content area at %s" % dimensions)
		for button: Button in menu.buttons.values(): check(menu.canvas.get_global_rect().grow(1).encloses(button.get_global_rect()), "Module button fits the station canvas")
		await capture(client, "skylab-%d" % dimensions.x)
		for pressed: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			event.position = menu.canvas.get_global_transform() * menu.art.point("enduriumCollector")
			client.get_viewport().push_input(event)
			await process_frame
		check(menu.detail.visible and menu.selected == "enduriumCollector", "The station machinery itself opens the corresponding module at %s" % dimensions)
		menu.detail.hide()
		await click(client, menu.buttons["promeriumRefinery"])
		await settle(.35)
		check(menu.detail.visible and menu.info.text.contains("Chalksalt"), "Clicking a module opens recipe info with the real/virtual catalyst distinction")
		check(menu.canvas.get_global_rect().grow(1).encloses(menu.detail.get_global_rect()), "Detail panel fits %s" % dimensions)
		for plate: Button in menu.buttons.values():
			if plate.visible:
				check(not menu.detail.get_global_rect().intersects(plate.get_global_rect()), "The detail panel leaves no partially hidden plates at %s" % dimensions)
		check(menu.buttons["promeriumRefinery"].visible, "The selected plate remains visible")
		await capture(client, "skylab-detail-%d" % dimensions.x)
		menu.detail.hide()
		if dimensions.x in [960, 2560]:
			await check_forecast(client, dimensions.x)
	menu.select_module("basic")
	menu.tabs.current_tab = 1
	await settle()
	await click(client, menu.build)
	check(server.session.store.pilots["pilot0"]["skylab"]["modules"]["basic"]["upgrade"] != null, "Upgrade button saves a real server job")
	check(menu.progress.visible and menu.upgrade_info.text.contains("Target: 2"), "Construction shows completed and target levels separately")
	var basic := menu.buttons["basic"]
	check(basic.status.text == "UPGRADING" and basic.progress.visible, "The selected plate also shows a live construction meter")
	await capture(client, "skylab-upgrade-960")
	menu.select_module("prometiumCollector")
	menu.tabs.current_tab = 2
	await settle()
	await click(client, menu.credit_robot)
	check(server.session.store.pilots["pilot0"]["skylab"]["robots"]["prometiumCollector"]["active"].size() == 1, "Productivity purchase creates an authoritative robot")
	check(menu.robot_summary.text.contains("+1%") and menu.robot_info.tooltip_text.contains("Standard"), "Collector bonus is shown once and individual lifetimes remain in the tooltip")
	menu.robot_amount.value = 24
	await click(client, menu.advanced_robot)
	check(menu.robot_summary.text.contains("12 / 12") and menu.robot_info.tooltip_text.split("\n").size() == 12, "Full robot slots retain individual expiry details without a visible list")
	var robot_page := menu.tabs.get_child(2) as ScrollContainer
	check(robot_page.get_child(0).get_combined_minimum_size().y <= robot_page.size.y, "All robot controls fit without scrolling even with full slots and queued robots")
	await capture(client, "skylab-robots-960")
	menu.select_module("storage")
	await settle()
	for resource: String in menu.overview_values:
		var figures: Array = menu.overview_values[resource]
		check(figures[0].get_global_rect().get_center().y == figures[1].get_global_rect().get_center().y and menu.stock_meters[resource].get_global_rect().position.y >= figures[0].get_global_rect().end.y - 1, "Storage quantities align above the %s meter" % resource)
	menu.select_module("transport")
	menu.amounts["prometium"].text = "1.5"
	await settle()
	check(menu.send.disabled and menu.instant_send.disabled, "Transport fields block fractional cargo before requesting payment")
	menu.amounts["prometium"].value = 10
	await settle()
	var manifest := menu.tabs.get_child(0) as ScrollContainer
	check(manifest.get_global_rect().grow(1).encloses(menu.send.get_global_rect()) and manifest.scroll_vertical == 0, "The complete transport form fits before dispatch at minimum size")
	for pair: Array in [[menu.fee, menu.instant_send], [menu.transport_duration, menu.send]]:
		var label: Rect2 = pair[0].get_global_rect()
		var action: Rect2 = pair[1].get_global_rect()
		check(label.position.x == action.position.x and label.position.y >= action.end.y - 1, "Each shipping quote sits below its action")
	check(menu.cargo_meter.share > 0 and menu.cargo_amount.text.contains("10 /"), "Transport previews the manifest against cargo capacity")
	await click(client, menu.forecast_button)
	await click(client, menu.forecast.back_button)
	check(menu.amounts["prometium"].value == 10 and server.session.store.pilots["pilot0"]["skylab"]["shipment"] == null, "Leaving a pending forecast preserves the manifest without sending")
	(menu.tabs.get_child(0) as ScrollContainer).ensure_control_visible(menu.send)
	await process_frame
	await click(client, menu.send)
	check(server.session.store.pilots["pilot0"]["skylab"]["shipment"] != null and menu.transport_info.text.contains("In flight"), "Transport fields dispatch and display the existing shipment (%s)" % client.session.combat.station_message)
	(menu.tabs.get_child(0) as ScrollContainer).scroll_vertical = 0
	await process_frame
	await capture(client, "skylab-transport-960")
	check(menu.instant_send.visible and not menu.finish_send.disabled, "Both direct instant send and active-flight acceleration are visible")
	var balance_before: int = server.session.store.pilots["pilot0"]["credits"]
	(menu.tabs.get_child(0) as ScrollContainer).ensure_control_visible(menu.finish_send)
	await process_frame
	await click(client, menu.finish_send)
	check(server.session.store.pilots["pilot0"]["skylab"]["shipment"] == null and server.session.store.pilots["pilot0"]["credits"] == balance_before - 125000, "Visible delivery action uses the flat credit price")
	menu.amounts["prometium"].value = 5
	await settle()
	await click(client, menu.instant_send)
	check(server.session.store.pilots["pilot0"]["cargo"]["starter"].get("prometium", 0) == 15, "Direct instant-send control delivers the entered manifest")
	var delivered: Dictionary = server.session.store.pilots["pilot0"].duplicate(true)
	client.session.combat.skylab_request.rpc_id(1, int(delivered["equipment"]["revision"]), "ship_instant", {"manifest": {"prometium": 5}})
	await settle()
	check(server.session.store.pilots["pilot0"]["credits"] == delivered["credits"] and server.session.store.pilots["pilot0"]["cargo"] == delivered["cargo"], "Retrying an instant-send request cannot charge or deliver twice")
	for module_id: String in ["basic", "solar", "storage", "xeno", "prometiumCollector", "prometidRefinery", "promeriumRefinery", "transport"]:
		menu.select_module(module_id)
		await settle()
		check(menu.canvas.get_global_rect().encloses(menu.detail.get_global_rect()), "Reference-style %s window fits the canvas" % module_id)
		await capture(client, "skylab-%s-info-960" % module_id)
		menu.tabs.current_tab = 1
		await settle()
		await capture(client, "skylab-%s-upgrade-960" % module_id)
	menu.detail.hide()
	# Check the widest stock counts on the narrowest screen using a private copy.
	var max_pilot := delivered.duplicate(true)
	Skylab.preview_max(max_pilot["skylab"])
	menu.snapshot = Skylab.snapshot(max_pilot, Skylab.now())
	menu.refresh_clock = 0
	await settle()
	check(menu.stock_bars["prometium"].ratio == 1.0, "Full storage fills the matching meter")
	await click(client, menu.forecast_button)
	await wait_until(func(): return menu.forecast.result != null, 5, "Max Foundry forecast loads")
	await check_forecast_focus(client)
	for ore: String in Skylab.RESOURCES:
		var row: Button = menu.forecast.buttons[ore]
		for cell: Label in menu.forecast.cells[ore]:
			check(row.get_global_rect().grow(1).encloses(cell.get_global_rect()), "Large stock counts fit the %s row" % ore)
	await capture(client, "foundry-full-960")
	await click(client, menu.forecast.back_button)
	menu.snapshot = Skylab.screenshot_snapshot(Skylab.now())
	menu.received_at = Time.get_ticks_msec()
	menu.refresh_clock = 0
	client.get_viewport().size = Vector2i(1440, 900)
	root.size = Vector2i(1440, 900)
	await settle()
	check(menu.power_label.text.contains("454 / 870") and menu.ore_labels["prometium"].text.contains("4,018,569"), "Screenshot fixture displays historical reference values separately from balance")
	await capture(client, "skylab-screenshot-fixture-1440")
	menu.hide()
	await settle()
	check(menu.art.texture != null and menu.art.get_child_count() == 0, "Detailed station art needs no continuously rendered 3D viewport")
	server.session.disconnect_session("Finished")
	finish()


func send_key(client: Sector, code: Key) -> void:
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = pressed
		client.get_viewport().push_input(key)
		await process_frame


func check_forecast_focus(client: Sector) -> void:
	var view := client.skylab_menu.forecast
	var fx := client.main_menu.fx
	var sun: Button = view.buttons[SkylabForecast.SUN]
	var chalk: Button = view.buttons[SkylabForecast.CHALK]
	await click(client, sun)
	await settle(.4)
	check(sun.has_focus() and sun.button_pressed and fx.target == sun and fx.rect.is_equal_approx(fx.target_rect()), "Glow settles on the selected Sunsteel row")
	await capture(client, "foundry-focus-row-960")
	var motion := InputEventMouseMotion.new()
	motion.position = view.details_button.get_global_rect().get_center()
	client.get_viewport().push_input(motion)
	await process_frame
	await process_frame
	await capture(client, "foundry-focus-transition-960")
	await settle(.4)
	check(fx.target == view.details_button and fx.rect.is_equal_approx(fx.target_rect()) and sun.button_pressed, "Hover moves to Details without changing resource selection")
	await capture(client, "foundry-focus-hover-960")
	await click(client, view.details_button)
	await settle(.4)
	check(view.details_button.has_focus() and view.details_button.button_pressed and fx.target == view.details_button and fx.rect.is_equal_approx(fx.target_rect()), "Details opens on the same target and offers Summary")
	sun.grab_focus()
	await send_key(client, KEY_UP)
	await settle(.4)
	check(chalk.has_focus() and fx.target == chalk and fx.rect.is_equal_approx(fx.target_rect()) and sun.button_pressed, "Keyboard focus on Chalksalt is separate from Sunsteel selection")
	await capture(client, "foundry-focus-keyboard-960")
	await send_key(client, KEY_ENTER)
	await settle(.4)
	check(view.selected == SkylabForecast.CHALK and chalk.button_pressed and not sun.button_pressed and fx.target == chalk, "Enter activates the outlined resource")
	await capture(client, "foundry-focus-enter-960")
	await send_key(client, KEY_DOWN)
	await send_key(client, KEY_ENTER)
	await settle(.4)
	check(view.selected == SkylabForecast.SUN and sun.has_focus() and fx.target == sun and fx.rect.is_equal_approx(fx.target_rect()), "Down and Enter restore Sunsteel")


func check_forecast(client: Sector, width: int) -> void:
	var menu := client.skylab_menu
	var view := menu.forecast
	if width == 960:
		await click(client, menu.buttons["enduriumCollector"])
		await click(client, menu.enable)
		await wait_until(func(): return not menu.snapshot["modules"]["enduriumCollector"]["enabled"], 5, "Collector switches off")
		menu.detail.hide()
	await click(client, menu.buttons["prometidRefinery"])
	await settle(.3)
	for ore: String in ["prometium", "endurium", "prometid"]:
		var title: Label = menu.flow_cards[ore]["label"].get_parent().get_child(1)
		check(title.text == CargoResources.TYPES[ore]["name"], "Emberglass recipes use the cargo catalog")
	await capture(client, "foundry-emberglass-%d" % width)
	var revision: int = menu.snapshot["revision"]
	await click(client, menu.forecast_button)
	if not await wait_until(func(): return view.result != null, 5, "Forecast loads from the live snapshot"): return
	await settle()
	check(view.selected == "prometid" and not menu.detail.is_visible_in_tree(), "Planning starts with the open refinery and hides its actions")
	check(view.outlooks["prometid"].is_visible_in_tree() and not view.cells["prometid"][1].is_visible_in_tree(), "Forecast opens on the stock outlook")
	if width == 960:
		check(view.result.advice("prometid").contains("Switch on Frostspar Collector"), "Planner responds to disabling a shared input")
		# A settlement before the toggle can leave less than a batch in the bin.
		var warning := "Empty in" if view.result.rows["endurium"]["stock"] == 0 else "Low in"
		check(view.outlooks["endurium"].text.begins_with(warning) and view.outlooks["prometid"].text == "Needs Frostspar", "Rows distinguish a depleted bin from a partial batch")
		check(view._advice.text == "Switch on Frostspar Collector." and view._reason.text.contains("below 10"), "The remedy leads the shortage explanation")
		await capture(client, "foundry-shortage-960")
	await click(client, view.details_button)
	await settle(.4)
	check(view.cells["prometid"][1].is_visible_in_tree() and not view.outlooks["prometid"].visible and view.selected == "prometid", "Details retain the active selection and show production")
	await capture(client, "foundry-details-%d" % width)
	await click(client, view.details_button)
	await click(client, view.cells["prometium"][4])
	check(view.selected == "prometium" and view.buttons["prometium"].has_focus(), "The whole forecast row is a target")
	await click(client, view.buttons["prometid"])
	await click(client, view.links["endurium"])
	check(view.selected == "endurium" and view.links.has("prometid") and view.links.has("duranium"), "Shared Frostspar leads to both consumers")
	await click(client, view.links["duranium"])
	check(view.selected == "duranium", "Click follows a downstream link")
	view.links["promerium"].grab_focus()
	await send_key(client, KEY_ENTER)
	check(view.selected == "promerium" and view.buttons["promerium"].has_focus(), "Keyboard follows the chain and focuses the selected row")
	await settle(.4)
	check(client.main_menu.content_rect().grow(1).encloses(view.get_global_rect()), "Forecast fits the navigation area at %d" % width)
	for link: Button in view.links.values():
		check(view.get_global_rect().encloses(link.get_global_rect()), "All chain links stay accessible")
	await capture(client, "foundry-forecast-%d" % width)
	await click(client, view.links["xenomit"])
	await click(client, view.details_button)
	check(view.selected == "xenomit" and view.cells["xenomit"][1].text == "0", "Virtual support never fills physical stock")
	var prior := view.result
	client.session.combat.request_lab()
	await wait_until(func(): return view.result != prior, 5, "Server updates refresh estimates")
	check(view.selected == "xenomit" and view.details_button.button_pressed and menu.snapshot["revision"] == revision, "Refresh keeps the view and selection without an economy command")
	await click(client, view.back_button)
	check(menu.detail.is_visible_in_tree() and menu.selected == "prometidRefinery" and menu.forecast_button.has_focus(), "Back restores the original module and safe focus")
	menu.detail.hide()
	if width == 960:
		await click(client, menu.buttons["enduriumCollector"])
		await click(client, menu.enable)
		await wait_until(func(): return menu.snapshot["modules"]["enduriumCollector"]["enabled"], 5, "Manual control restores the collector")
		menu.detail.hide()
