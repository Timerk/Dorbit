extends "res://tests/shop_test.gd"
## Docked console motion: page entrances, the gliding rail and hover glow,
## wallet count-up, idle hangar orbit, launch transition and boot screen, and
## the Reduce motion setting that turns all of them off. Run with -- --offline.


func hover(client: Sector, control: Control) -> void:
	var event := InputEventMouseMotion.new()
	event.position = control.get_global_rect().get_center()
	client.get_viewport().push_input(event)
	await process_frame
	await process_frame


## Once settled, only the open page's rail entry is pressed and carries the rail
## glow, and the hover/focus glow sits only on what the pointer or focus is on.
func check_single_active(client: Sector, page: String) -> void:
	var menu := client.main_menu
	var pressed: Array[String] = []
	for entry: String in menu.navigation:
		if menu.navigation[entry].button_pressed:
			pressed.append(entry)
	check(pressed == [page], "Only %s is marked active on the rail (got %s)" % [page, pressed])
	check(menu.rail_glow.visible and is_equal_approx(menu.rail_glow.position.y, menu.navigation[page].position.y), "The rail glow sits on %s alone" % page)
	var fx := menu.fx
	var viewport := client.get_viewport()
	var expected := fx.resolve(viewport.gui_get_hovered_control()) if fx.pointer_mode else fx.resolve(viewport.gui_get_focus_owner())
	var rail_target := fx.target != null and fx.target in menu.navigation.values()
	check(not rail_target or fx.target == expected, "The hover/focus glow is not left on a stale rail entry on %s" % page)


func run() -> void:
	MenuMotion.reduced = false
	var client := make_sector("MotionPilot")
	client.get_viewport().size = Vector2i(1440, 900)
	var menu := client.main_menu
	var fx := menu.fx
	await settle(0.6)
	check(client.preflight and menu.home.visible and is_instance_valid(fx), "Offline start opens the console with its effects layer")
	check(not fx.boot.visible, "Tests in sub-viewports skip the window's boot screen")

	# Page entrance: fade, slide and staggered cards, without blocking input.
	menu.select_page("shop")
	await process_frame
	await process_frame
	var shop := client.shop
	check(shop.visible and shop.modulate.a < 1.0 and menu.page_slide > 0.0, "Shop enters with a fade and slide")
	check(menu.stagger_items.size() > 3, "Shop catalog cards enter staggered (%d)" % menu.stagger_items.size())
	var model: String = shop.cards.keys()[1]
	await click(client, shop.cards[model])
	check(shop.selected_model == model, "A card can be selected while the page is still entering")
	await settle(0.7)
	check(is_equal_approx(shop.modulate.a, 1.0) and menu.page_slide == 0.0, "The entrance settles fully opaque in place")
	for card: Control in menu.stagger_items:
		if not is_equal_approx(card.modulate.a, 1.0):
			check(false, "Every staggered card finishes opaque")
			break
	check(is_equal_approx(menu.rail_y, menu.navigation["shop"].position.y), "The rail glow rests on the open page")
	check_single_active(client, "shop")
	# Opening pages from code, without pointer or key input, marks only the new page.
	for page: String in ["overview", "quests", "cargo", "shop"]:
		menu.select_page(page)
		await settle(0.5)
		check_single_active(client, page)
	menu.select_page("hangar")
	await process_frame
	await process_frame
	var hangar_y: float = menu.navigation["hangar"].position.y
	check(not is_equal_approx(menu.rail_y, hangar_y), "The rail glow glides rather than jumps")
	await settle(0.5)
	check(is_equal_approx(menu.rail_y, hangar_y), "The rail glow arrives at Hangar")

	# Hover glow follows menu buttons.
	await hover(client, menu.navigation["quests"])
	await settle(0.3)
	check(fx.target == menu.navigation["quests"] and fx.glow.modulate.a > 0.9, "The hover glow lights the hovered rail entry")
	check(fx.glow.get_global_rect().grow(2).encloses(menu.navigation["quests"].get_global_rect()), "The glow surrounds the hovered entry")

	# The wallet counts toward a new balance but always holds the exact text.
	menu.show_home()
	await settle(0.2)
	var before := client.credits
	client.credits = before + 5000
	await process_frame
	await process_frame
	check(menu.wallet.text == StationShop.credits_text(before + 5000) + " CR", "The wallet label holds the exact balance at once")
	check(menu.wallet_ticker.visible and menu.wallet_ticker.text != menu.wallet.text, "A ticker rolls through intermediate balances")
	await settle(0.8)
	check(not menu.wallet_ticker.visible and menu.wallet.self_modulate.a == 1.0, "The ticker hands back to the exact wallet")

	# The Overview hull orbits slowly while idle.
	var yaw := menu.ship_art.yaw
	await settle(0.5)
	check(menu.ship_art.yaw > yaw, "The Overview hull orbits while idle")

	# Reduce motion: switch it on through Settings.
	menu.select_page("settings")
	await settle(0.3)
	var toggle := client.settings_menu.reduce_motion
	check(toggle != null and toggle.is_inside_tree() and not toggle.button_pressed, "Settings offers Reduce motion, off by default")
	toggle.button_pressed = true
	check(MenuMotion.reduced and client.settings.reduce_motion, "Reduce motion applies immediately")
	var saved := GameSettings.new()
	saved.load_from()
	check(saved.reduce_motion, "Reduce motion is saved on this device")
	check(MenuMotion.tween(menu) == null, "Reduce motion creates no tweens")
	check(StationUi.glass().get_shader_parameter("motion") == 0.0, "Reduce motion freezes the card glass")
	menu.select_page("shop")
	await process_frame
	await process_frame
	check(is_equal_approx(shop.modulate.a, 1.0) and menu.page_slide == 0.0 and menu.stagger_items.is_empty(), "Pages appear instantly with Reduce motion")
	menu.select_page("research")
	await process_frame
	check(is_equal_approx(menu.rail_y, menu.navigation["research"].position.y), "The rail glow snaps with Reduce motion")
	await hover(client, menu.navigation["quests"])
	await settle(0.1)
	check(fx.glow.modulate.a == 0.0, "No hover glow with Reduce motion")
	menu.show_home()
	await process_frame
	check(is_equal_approx(menu.ship_title.modulate.a, 1.0) and menu.intro == 1.0, "Overview appears instantly with Reduce motion")
	before = client.credits
	client.credits = before - 1000
	await process_frame
	check(not menu.wallet_ticker.visible and menu.wallet.self_modulate.a == 1.0, "Credits change without a count-up")
	yaw = menu.ship_art.yaw
	await settle(0.3)
	check(menu.ship_art.yaw == yaw, "The hull stays still with Reduce motion")
	fx.boot.start()
	await settle(0.1)
	check(fx.boot.brand.modulate.a == 1.0 and fx.boot.brand_font.spacing_glyph == 12, "The boot brand appears without animation")
	fx.boot.finish(0.5)
	check(not fx.boot.visible, "The boot screen closes at once")
	client.session.launch()
	await wait_until(func(): return not client.preflight, 8.0, "Offline launch with Reduce motion")
	check(not client.get_viewport().disable_3d, "Launch restores flight at once")
	await process_frame
	check(fx.launch == 1.0, "No launch flash with Reduce motion")
	client.session.quit_to_menu()
	await wait_until(func(): return client.preflight and not client.main_menu.start_button.disabled, 8.0, "Return to the console")
	await settle(0.2)
	toggle.button_pressed = false
	check(not MenuMotion.reduced, "Reduce motion can be turned off again")

	# Launch transition plays over live flight and never delays it.
	menu.show_home()
	await settle(0.3)
	client.session.launch()
	await wait_until(func(): return not client.preflight, 8.0, "Offline launch", true)
	check(not client.get_viewport().disable_3d, "Start enters flight as soon as it is confirmed")
	await process_frame
	check(fx.launch < 1.0 and fx.overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "The launch doors play without taking input")
	await settle(1.3)
	check(fx.launch == 1.0, "The launch transition finishes")
	client.session.quit_to_menu()
	await wait_until(func(): return client.preflight and not client.main_menu.start_button.disabled, 8.0, "Return to the console")
	await settle(0.2)

	# Boot screen: completes on its own and lets input through.
	var boot := fx.boot
	boot.start()
	await process_frame
	check(boot.visible and boot.running and boot.mouse_filter == Control.MOUSE_FILTER_IGNORE, "The boot screen starts without taking mouse input")
	var deadline := Time.get_ticks_msec() + 12000
	while boot.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(boot.finished and boot.shown_progress >= 0.999, "The boot progress completes once the console is ready")
	await settle(0.7)
	check(not boot.visible, "The boot screen fades into the console")
	boot.start()
	await process_frame
	var key := InputEventKey.new()
	key.keycode = KEY_A
	key.pressed = true
	client.get_viewport().push_input(key)
	await process_frame
	check(boot.finished, "Any key skips the boot screen")
	await settle(0.4)
	check(not boot.visible and menu.home.visible, "Skipping leaves the console in place")
	finish()
