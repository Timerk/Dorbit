extends "res://tests/shop_test.gd"
## Docked console motion: page entrances, the gliding rail and hover glow,
## wallet count-up, idle hangar orbit, launch transition and boot screen, and
## the Reduce motion setting that turns all of them off. Run with -- --offline.


## The offline authority's pilot id and record behind this client.
func authority_id(client: Sector) -> int:
	return client.session.local_authority.server.session.combat.records.keys()[0]


func authority_record(client: Sector) -> Dictionary:
	return client.session.local_authority.server.session.combat.records[authority_id(client)]


## Offline snapshots from the local authority rewrite the client balance, so a
## new balance goes through the authority's save and record. Waiting for a
## snapshot that carries it means no older snapshot in flight can roll it back.
func set_balance(client: Sector, value: int) -> void:
	var authority := client.session.local_authority.server.session
	check(authority.store.commit({authority.pilot_ids[authority_id(client)]: value}), "The offline save takes the balance %d" % value)
	authority_record(client)["credits"] = value
	await wait_until(func() -> bool: return client.credits == value, 3.0, "the balance %d replicates" % value, true)
	client.main_menu.update_wallet()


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


## Sample the actual entrance before idle tweens run, then advance only the
## fades so the 100 ms check is independent of the test machine's frame rate.
func check_shop_entrance(client: Sector) -> void:
	var menu := client.main_menu
	var fx := menu.fx
	var shop := client.shop
	fx.pointer_mode = false
	menu.start_button.grab_focus()
	await settle(0.3)
	check(fx.target == menu.start_button and fx.glow.modulate.a > 0.9, "Keyboard focus starts on Overview")
	menu.select_page("shop")
	menu._process(0.0)
	fx._process(0.0)
	var entry: Button = menu.navigation["shop"]
	check(entry.button_pressed and entry.has_focus() and fx.target == entry and fx.rect.is_equal_approx(fx.target_rect()), "Shop focus never outlines the hidden Start button")
	check(menu.rail_glow.get_rect().has_point(entry.get_rect().get_center()), "The active glow already covers Shop on entry")
	check(shop.visible and shop.modulate.a >= 0.85 and shop.modulate.a < 1.0 and menu.page_slide > 0.0, "Shop opens readable with a fade and slide")
	check(menu.stagger_items.size() > 3, "Shop catalog cards enter staggered (%d)" % menu.stagger_items.size())
	for product: Control in shop.cards.values():
		check(shop.modulate.a * product.modulate.a >= 0.7, "Shop products are visible before the first tween step")
	var fades: Array[Tween] = [shop.get_meta(MenuMotion.FADE)]
	for item in menu.stagger_items:
		check(shop.modulate.a * item.modulate.a >= 0.7, "Every card starts readable, including delayed products")
		fades.append(item.get_meta(MenuMotion.FADE))
	for fade in fades:
		fade.custom_step(0.1)
	for item in menu.stagger_items:
		check(shop.modulate.a * item.modulate.a >= 0.85, "Every card is bright by 100 ms")
	check(menu.stagger_items.front().modulate.a > menu.stagger_items.back().modulate.a, "The first card leads the last")
	for fade in fades:
		fade.custom_step(0.2)
		check(not fade.is_running(), "Even the last fade ends within 300 ms")
	for item in menu.stagger_items:
		check(is_equal_approx(shop.modulate.a * item.modulate.a, 1.0), "All products are opaque by 300 ms")


## Sample the panel itself. Its own layout can run before the console starts
## the slide, so a smooth page_slide tween alone doesn't guarantee smooth motion.
func check_panel_slide(client: Sector, page: String) -> void:
	var menu := client.main_menu
	var panel := menu.page_node(page)
	var goal := menu.page_area().position.x
	await process_frame
	menu.select_page(page)
	await process_frame
	var previous := panel.position.x
	check(panel.visible and previous > goal, "%s starts offset on its first frame" % page)
	var reversed := false
	var deadline := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < deadline and (menu.page_slide > 0.0 or not is_equal_approx(previous, goal)):
		await process_frame
		reversed = reversed or panel.position.x > previous + 0.01
		previous = panel.position.x
	check(not reversed and is_equal_approx(previous, goal), "%s moves directly to its final position" % page)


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
	var model: String = shop.cards.keys()[1]
	await click(client, shop.cards[model])
	check(shop.selected_model == model, "A card can be selected while the page is still entering")
	await settle(0.3)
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
	fx.pointer_mode = false
	client.equipment_menu.slots["laser1"].grab_focus()
	await process_frame
	await process_frame
	var next_tile := client.equipment_menu.slots["generator1"]
	next_tile.grab_focus()
	await process_frame
	await process_frame
	check(fx.target == next_tile and fx.rect.is_equal_approx(fx.target_rect()), "The glow follows equipment focus without gliding across other tiles")
	next_tile.release_focus()

	# Hover glow follows menu buttons.
	await hover(client, menu.navigation["quests"])
	await settle(0.3)
	check(fx.target == menu.navigation["quests"] and fx.glow.modulate.a > 0.9, "The hover glow lights the hovered rail entry")
	check(fx.glow.get_global_rect().grow(2).encloses(menu.navigation["quests"].get_global_rect()), "The glow surrounds the hovered entry")

	# Return from pointer navigation, then switch pages with keyboard focus.
	menu.show_home()
	menu._process(0.0)
	check(menu.start_button.modulate.a >= 0.7 and menu.ship_title.modulate.a >= 0.7, "Overview title and Start are readable immediately")
	await check_shop_entrance(client)
	await settle(0.3)
	await check_panel_slide(client, "settings")
	await check_panel_slide(client, "connection")

	# The wallet counts toward a new balance but always holds the exact text.
	menu.show_home()
	await settle(0.2)
	var before := client.credits
	await set_balance(client, before + 5000)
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
	# The glow lights the hovered tab of a tab bar, not the whole bar.
	var bar := client.settings_menu.tabs.get_tab_bar()
	var tab_event := InputEventMouseMotion.new()
	tab_event.position = bar.get_global_transform() * bar.get_tab_rect(1).get_center()
	client.get_viewport().push_input(tab_event)
	await wait_until(func() -> bool: return fx.target == bar, 2.0, "the glow targets the settings tab bar", true)
	check(fx.target == bar and fx.target_tab == 1, "The hover glow lights the hovered settings tab (%d)" % fx.target_tab)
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
	await set_balance(client, before - 1000)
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
	check_boot_handoff(boot)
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
	# A controller button skips it too.
	boot.start()
	await process_frame
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	client.get_viewport().push_input(pad)
	await process_frame
	check(boot.finished, "A controller button skips the boot screen")
	await settle(0.4)

	# READY is never latched: Start becoming unavailable brings back a waiting state.
	# Hold the authority's rescue timer, or it revives the ship on its next tick.
	boot.start()
	await process_frame
	var authority := client.session.local_authority.server.session
	authority_record(client)["respawn"] = 30.0
	authority.ships[authority_id(client)].alive = false
	await wait_until(func() -> bool: return boot.phase == "WAITING FOR RESCUE", 3.0, "the boot screen waits for rescue", true)
	check(boot.running and not boot.done and boot.phase == "WAITING FOR RESCUE" and boot.status.text != "READY", "Boot waits instead of reporting READY while Start is unavailable (%s)" % boot.phase)
	authority_record(client)["respawn"] = 0.0
	await wait_until(func() -> bool: return client.player.alive, 3.0, "the rescue completes", true)
	deadline = Time.get_ticks_msec() + 12000
	while boot.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(boot.finished and boot.phase == "READY", "Boot reports READY once Start is available again")
	await settle(0.7)

	await check_rapid_entry(client)
	await check_reduce_mid_motion(client)
	await check_warmup_sweep(client)

	# A fresh offline start shows its real progress while the session is pending.
	var fresh := make_sector("BootPilot")
	await process_frame
	var pending := fresh.main_menu.fx.boot
	pending.start()
	await process_frame
	await process_frame
	check(not pending.done and pending.phase != "READY" and pending.progress < 1.0, "Boot does not report READY before the offline session exists (%s)" % pending.phase)
	deadline = Time.get_ticks_msec() + 12000
	var phases: Array[String] = []
	while pending.running and Time.get_ticks_msec() < deadline:
		if phases.is_empty() or phases.back() != pending.phase:
			phases.append(pending.phase)
		await process_frame
	check(pending.finished and pending.phase == "READY" and fresh.session.active and fresh.session.received_snapshot, "Boot completes once the offline pilot is docked (%s)" % [phases])
	check(phases.find("READY") == phases.size() - 1, "READY comes only after the pending steps (%s)" % [phases])
	await check_hidden_console()
	finish()


## A graphics warm-up that reports a preset sweep, as BrowserWarmup does on
## builds that compile every preset before the first launch.
class SweepWarmup extends Node:
	signal sweep_progressed(done: int, total: int)
	var sweep_progress := Vector2i.ZERO
	var show_sweep_label := true
	var sweeping := false
	var due := true

	func busy() -> bool:
		return sweeping

	func wants_sweep() -> bool:
		return due

	func report(done: int, total: int) -> void:
		sweep_progress = Vector2i(done, total)
		sweep_progressed.emit(done, total)


## A warm-up without a sweep, as on builds before it existed.
class PlainWarmup extends Node:
	func busy() -> bool:
		return true


func check_boot_handoff(boot: MenuBoot) -> void:
	# The console is ready. Simulate a short load, then the final staged handoff.
	Engine.set_meta(MenuBoot.HANDOFF, {"first_draw_ms": Time.get_ticks_msec() - 150, "progress": 0.2})
	boot.start()
	boot.shown_progress = 1.0
	boot._process(0.01)
	check(boot.done and boot.running, "A short desktop load still gets the rest of the reveal")
	var start := Time.get_ticks_msec() - 2000
	Engine.set_meta(MenuBoot.HANDOFF, {"first_draw_ms": start, "progress": 0.2})
	boot._process(0.01)
	check(boot.finished and boot.elapsed < 0.1, "The final handoff counts visible time without advancing the timeout")
	Engine.set_meta(MenuBoot.HANDOFF, {"first_draw_ms": start, "progress": 0.2})
	boot.start()
	boot._process(0.01)
	check(boot.running and boot.shown_progress < 1.0, "A long load still waits for the progress bar")
	boot.shown_progress = 1.0
	boot._process(0.01)
	check(boot.finished, "The initial handoff counts the same loading screen once")
	boot.start()
	boot.shown_progress = 1.0
	boot._process(0.01)
	check(boot.running, "Starting without a handoff gets a fresh minimum")
	boot.finish(0.0)


## The boot screen shows a cold profile's preset sweep as a readiness step,
## outlasts LIMIT while the sweep progresses, lets a stalled one go, and ignores
## warm-ups that have no sweep.
func check_warmup_sweep(client: Sector) -> void:
	var boot := client.main_menu.fx.boot
	var warmup := SweepWarmup.new()
	client.add_child(warmup)
	boot.start()
	check(boot.use_warmup(warmup) and not warmup.show_sweep_label, "The boot screen takes over the sweep's progress label")
	await settle(MenuBoot.MINIMUM + 0.4)
	check(boot.running and not boot.done and boot.phase == "PREPARING GRAPHICS...", "A sweep that is due holds the boot screen before it starts (%s)" % boot.phase)
	warmup.due = false
	warmup.sweeping = true
	warmup.report(0, 3)
	await process_frame
	await process_frame
	check(boot.status.text == "PREPARING GRAPHICS... 0/3" and boot.progress < 1.0, "The sweep's first step is shown (%s)" % boot.status.text)
	var before := boot.progress
	warmup.report(2, 3)
	await process_frame
	await process_frame
	check(boot.status.text == "PREPARING GRAPHICS... 2/3" and boot.progress > before, "The bar follows the sweep (%s, %.2f)" % [boot.status.text, boot.progress])
	# Past LIMIT a progressing sweep still holds the boot screen.
	boot.elapsed = MenuBoot.LIMIT + 4.0
	await settle(0.3)
	warmup.report(2, 3)
	await process_frame
	await process_frame
	check(boot.running and not boot.done, "A progressing sweep outlasts the time limit")
	warmup.report(3, 3)
	warmup.sweeping = false
	var deadline := Time.get_ticks_msec() + 4000
	while boot.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(boot.finished and boot.phase == "READY", "The console takes over once the sweep is done (%s)" % boot.phase)
	await settle(0.7)

	# A stalled warm-up never traps the player: past LIMIT it holds only until
	# it has reported nothing for STALL.
	warmup.sweeping = true
	boot.start()
	boot.use_warmup(warmup)
	warmup.report(1, 4)
	boot.elapsed = MenuBoot.LIMIT + 1.0
	await settle(0.3)
	check(boot.running and boot.phase == "PREPARING GRAPHICS... 1/4", "A sweep step in progress holds the boot screen past the limit")
	boot.stall = MenuBoot.STALL - 0.05
	await settle(0.3)
	check(boot.finished, "A stalled sweep releases the boot screen")
	await settle(0.7)
	# Skipping still works mid-sweep, and a sweep the boot screen did not show
	# keeps its own label for the console.
	warmup.sweeping = false
	warmup.due = true
	warmup.sweep_progress = Vector2i.ZERO
	boot.start()
	boot.use_warmup(warmup)
	await process_frame
	var key := InputEventKey.new()
	key.keycode = KEY_A
	key.pressed = true
	client.get_viewport().push_input(key)
	await process_frame
	check(boot.finished and warmup.show_sweep_label, "Skipping before the sweep starts hands the label back to the warm-up")
	await settle(0.4)
	check(not boot.use_warmup(null) and boot.warmup == null, "The boot screen lets go of the warm-up")
	warmup.queue_free()

	# Without a sweep signal (builds before the sweep), boot is unchanged.
	var plain := PlainWarmup.new()
	client.add_child(plain)
	boot.start()
	check(not boot.use_warmup(plain) and boot.warmup == null, "A warm-up without sweep progress is ignored")
	deadline = Time.get_ticks_msec() + 4000
	while boot.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(boot.finished and boot.phase == "READY", "Boot completes as before without a sweep (%s)" % boot.phase)
	plain.queue_free()
	await settle(0.7)


## Shop -> Hangar -> Shop before the stagger finishes: each card fades in once,
## never backwards, and everything settles opaque.
func check_rapid_entry(client: Sector) -> void:
	var menu := client.main_menu
	menu.select_page("shop")
	await process_frame
	await process_frame
	menu.select_page("hangar")
	await process_frame
	await process_frame
	menu.select_page("shop")
	await process_frame
	await process_frame
	var card: Control = client.shop.cards.values()[3]
	var last := card.modulate.a
	var backwards := false
	for frame in 30:
		await process_frame
		if card.modulate.a + 0.0001 < last:
			backwards = true
		last = card.modulate.a
	check(not backwards, "A re-entered card fades in one direction only")
	await settle(0.6)
	var opaque := is_equal_approx(client.shop.modulate.a, 1.0) and menu.page_slide == 0.0
	for item: Control in client.shop.cards.values():
		opaque = opaque and is_equal_approx(item.modulate.a, 1.0)
	check(opaque, "Rapid page switches settle with every card opaque and the page in place")
	check(is_equal_approx(client.equipment_menu.modulate.a, 1.0), "The page left mid-fade is not left translucent")


## Reduce motion switched on while things move: everything ends in its final
## state, and the wallet shows the newest balance.
func check_reduce_mid_motion(client: Sector) -> void:
	var menu := client.main_menu
	menu.show_home()
	await settle(0.6)
	var toggle := client.settings_menu.reduce_motion
	await set_balance(client, client.credits + 7000)
	menu.select_page("cargo")
	await process_frame
	await process_frame
	check(menu.wallet_ticker.visible and menu.page_slide > 0.0, "A count-up and a page entrance are running")
	var entering := menu.stagger_items.duplicate()
	toggle.button_pressed = true
	check(not menu.wallet_ticker.visible and menu.wallet.self_modulate.a == 1.0 and is_equal_approx(menu.shown_credits, client.credits), "Reduce motion ends a running count-up on the exact balance")
	check(menu.page_slide == 0.0 and is_equal_approx(client.shop.modulate.a, 1.0) and menu.fx.sweep == 1.0, "Reduce motion ends a running page entrance")
	for item: Control in entering:
		check(is_equal_approx(item.modulate.a, 1.0), "Reduce motion finishes staggered cards")
	await set_balance(client, client.credits + 1234)
	await process_frame
	check(menu.wallet.text == StationShop.credits_text(client.credits) + " CR" and not menu.wallet_ticker.visible, "The wallet shows the newest balance at once with Reduce motion")
	# Sounds follow hover without the glow.
	await hover(client, menu.navigation["quests"])
	await process_frame
	check(menu.fx.target == menu.navigation["quests"] and menu.fx.glow.modulate.a == 0.0, "Hover is still tracked for sounds with Reduce motion, without the glow")
	# A key rebind receives the wheel itself.
	var settings := client.settings_menu
	menu.select_page("settings")
	await settle(0.2)
	settings.begin_binding("forward")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = settings.binding_buttons["forward"].get_global_rect().get_center()
	toggle.button_pressed = false
	menu.fx.smooth_scroll_count = 0
	client.get_viewport().push_input(wheel)
	await process_frame
	check(menu.fx.smooth_scroll_count == 0 and settings.binding_help.text.contains("reserved"), "Smooth scrolling leaves the wheel to a pending rebind, which receives it")
	settings.pending_action = ""
	settings.sync_controls()
	menu.show_home()
	await settle(0.3)


## Rendered review scripts put a sector in the root window and hide the console
## (tests/visual_gallery.gd); the boot screen must never cover their frames.
func check_hidden_console() -> void:
	var gallery: Sector = preload("res://scenes/sector.tscn").instantiate()
	gallery.name = "GallerySector"
	root.add_child(gallery)
	var boot := gallery.main_menu.fx.boot
	check(boot.running, "A sector in the root window starts the boot screen")
	gallery.main_menu.hide()
	gallery.preflight = false
	await process_frame
	await process_frame
	check(boot.finished and not boot.visible, "The boot screen ends at once when the console is hidden")
	# Hiding the console mid-boot also ends it at once, without a fade.
	gallery.main_menu.show()
	boot.start()
	await process_frame
	gallery.main_menu.hide()
	await process_frame
	await process_frame
	check(not boot.visible and not boot.running, "Hiding the console mid-boot removes the boot screen immediately")
	gallery.queue_free()
	await process_frame
