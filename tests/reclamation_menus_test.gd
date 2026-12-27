extends "res://tests/equipment_test.gd"
## Staged client inventory after login. Transactions and survey flight are
## exercised independently by engineering_test and expedition_playthrough.

var client: Sector
var viewport: SubViewport
var directory: String


func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await settle(0.26)
	await RenderingServer.frame_post_draw
	var filename := "%d-%s.jpg" % [viewport.size.x, label]
	check(viewport.get_texture().get_image().save_jpg(directory.path_join(filename), 0.96) == OK, "Save " + filename)


func fits(owner: Control, child: Control, message: String) -> void:
	check(child.is_visible_in_tree() and owner.get_global_rect().grow(1).encloses(child.get_global_rect()), message)
	var screen_rect := child.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, child.size)
	check(Rect2(Vector2.ZERO, viewport.size).grow(1).encloses(screen_rect), message + " on screen")


func layout_frames() -> void:
	for frame in 5:
		await process_frame


func check_glow(button: Button, message: String) -> void:
	await settle(MenuFx.GLIDE + 0.1)
	var fx := client.main_menu.fx
	var row := button.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, button.size)
	var glow := fx.glow.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, fx.glow.size)
	# The scroller clips fractional edges when a row ends at the viewport boundary.
	var outline := glow.grow(-1.0)
	check(fx.target == button and row.grow(1.0).encloses(outline) and outline.grow(1.0).encloses(row), message)


func activate(button: Button) -> void:
	button.grab_focus()
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ENTER
		event.pressed = down
		viewport.push_input(event)
		await process_frame


func run() -> void:
	var server := make_sector("MenuServer", true, 24781)
	client = make_sector("MenuClient")
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	client.session.join("127.0.0.1", test_port(24781))
	if not await wait_until(admitted.bind(client), 10.0, "Menu pilot admitted"):
		finish()
		return
	await replicate(server)
	viewport = client.get_viewport()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	directory = "res://build/validation/reclamation/" + RenderingServer.get_current_rendering_method()
	DirAccess.make_dir_recursive_absolute(directory)
	var hud := client.hud
	var menu := client.equipment_menu
	var engineering := menu.engineering
	var nav := hud.navigation
	var log := nav.journal
	client.main_menu.select_page("hangar")
	await station_settled(client)
	menu.toggle_engineering()
	await station_settled(client)
	await layout_frames()
	var stock := {"prometid": 104, "duranium": 63, "promerium": 7, "seprom": 1}
	for resolution in [Vector2i(960, 600), Vector2i(2560, 1440)]:
		viewport.size = resolution
		client.main_menu.select_page("hangar")
		# Opening Engineering refreshes both the fitting and Foundry snapshot.
		await station_settled(client)
		var inventory := client.session.combat.inventory
		var chart := Expedition.BLANK.duplicate(true)
		inventory["expedition"] = chart
		client.credits = 450000
		client.session.combat.lab_snapshot["inventory"] = stock
		menu.select_item("")
		await layout_frames()
		fits(engineering.panel, engineering.empty, "Unselected item guidance")
		await capture("select")
		menu.select_item("starter-laser")
		await layout_frames()
		await activate(engineering.paths[1])
		await layout_frames()
		check(engineering.paths[1].has_focus() and engineering.preview.text == "65.39", "Keyboard selection and comparison agree")
		fits(engineering.panel, engineering.buy, "Upgrade action")
		await capture("hunter")
		menu.select_item("starter-shield")
		var shield: Dictionary = inventory["items"]["starter-shield"]
		shield.merge({"level": 6, "specialization": "Recovery"}, true)
		inventory["revision"] += 1
		chart.merge({"archive": 15, "signals": 15, "intel": 4, "memories": 1}, true)
		await layout_frames()
		check(engineering.buy.disabled and engineering.required.back().text == "2", "Insufficient rare stock blocks purchase")
		fits(engineering.panel, engineering.required.back(), "Final cost row")
		fits(engineering.panel, engineering.buy, "Blocked purchase")
		await capture("shortfall")
		shield["level"] = 10
		inventory["revision"] += 1
		await layout_frames()
		check(not engineering.buy.visible and not engineering.costs.visible and engineering.hint.text.contains("Maximum"), "Max item hides stale bill")
		await capture("maximum")
		client.main_menu.select_page("quests")
		var quests := hud.quests
		quests.show_story()
		for step in [0, 10, 16, 22, 28, 34, 39, 46, 51, 56, 63, 45]:
			inventory["story"] = {"step": step, "progress": 0}
			quests.update_contract_panel()
			await layout_frames()
			fits(quests, quests.contract_reward, "Story reward %d" % step)
			fits(quests.story_scroll, quests.story_choices[step], "Current mission %d" % step)
			fits(quests.story_banner, quests.story_banner.title, "Story title %d" % step)
			check(quests.story_banner.picture == UiKit.sector_art(Story.STEPS[step].get("map", 0)), "Briefing follows the selected mission")
			if Story.STEPS[step].get("map", 0) == SectorMaps.LAST_LIGHT:
				check(quests.location_chip.text.begins_with("M5 "), "Last Light uses its chart code in the briefing")
			if step in [10, 22, 39, 45, 56, 63]:
				await capture("story-%d" % step)
		client.settings.hud_scale = 1.3
		await layout_frames()
		fits(quests, quests.contract_reward, "Enlarged HUD preserves briefing")
		fits(quests.story_scroll, quests.story_choices[45], "Enlarged HUD preserves mission")
		await capture("story-large-hud")
		client.settings.hud_scale = HudScale.AUTO
		for channel in ["private", "public"]:
			inventory["story"] = {"step": Story.STEPS.size(), "progress": 0, "channel": channel}
			quests.update_contract_panel()
			await layout_frames()
			check(quests.story_tip.text.contains("laughing" if channel == "private" else "roll call"), "The board shows the saved %s epilogue" % channel)
			fits(quests, quests.story_tip, "Saved epilogue")
			fits(quests, quests.contract_reward, "Completed chapter reward")
			await capture("ending-" + channel)
			fits(quests.story_scroll, quests.story_choices.back(), "Final mission visible with the %s ending" % channel)
			check(quests.story_choices.back().button_pressed and quests.story_states.back().text == "COMPLETE", "Saved ending highlights the completed finale")
		await activate(quests.story_choices[-2])
		check(quests.story_selected == Story.STEPS.size() - 2, "Previous mission remains available after completion")
		await activate(quests.story_choices.back())
		await layout_frames()
		fits(quests.story_scroll, quests.story_choices.back(), "Keyboard returns to the completed finale")
		check(quests.story_tip.text.contains("roll call"), "Reselecting the finale restores its saved outcome")
		var selected_hunt := quests.contract_selected
		quests.filter_contracts(false)
		check(quests.story_banner.visible and quests.contract_title.visible and quests.contract_preview.visible
			and quests.contract_title.text == selected_hunt.capitalize() + " hunt", "Hunting tab restores the selected hunt's title")
		await activate(quests.contract_choices["custodian"])
		await layout_frames()
		check(quests.contract_title.text == "Custodian hunt" and quests.location_chip.text.begins_with("M5 ") and quests.contract_choices["custodian"].count.text == "100,000 CR     6 RP", "Last Light hunt lists sector and rewards")
		check(quests.reward_title.text == "REWARD" and quests.contract_reward.text == "100,000 CR     6 RP", "Selected hunt confirms both rewards before acceptance")
		fits(quests, quests.contract_reward, "Hunt payout")
		fits(quests.story_scroll, quests.contract_choices["custodian"], "Final hunt reachable by keyboard")
		fits(quests.story_scroll, quests.contract_choices["grafter"], "Story scroll range does not hide neighboring hunts")
		await check_glow(quests.contract_choices["custodian"], "Glow aligns with the selected hunt")
		await activate(quests.contract_choices["grafter"])
		await check_glow(quests.contract_choices["grafter"], "Glow follows keyboard focus up the hunt list")
		await activate(quests.contract_choices["custodian"])
		await check_glow(quests.contract_choices["custodian"], "Glow returns to the last hunt")
		await capture("custodian-hunt")
		quests.show_story()
		await layout_frames()
		fits(quests.story_scroll, quests.story_choices.back(), "Returning from Hunting reveals the completed finale")
		await activate(quests.contract_tabs[0])
		await layout_frames()
		fits(quests.story_scroll, quests.contract_choices["custodian"], "Returning from Story reveals the selected hunt")
		client.main_menu.hide_pages()
		client.main_menu.hide()
		client.set_paused(false)
		nav.open_overview(true)
		chart.merge({"archive": 0, "signals": 0, "intel": 0, "memories": 0}, true)
		log.open_sector(0)
		await activate(log.rows[0])
		await layout_frames()
		check(log.current == 0 and log.rows[0].has_focus() and log.rows[1].disabled and not log.rows.back().visible, "Signal keeps focus and undiscovered leads stay hidden")
		await capture("signal")
		await settle(0.20)
		check(is_equal_approx(log.banner.modulate.a, 1.0), "Journal entrance resolves after selecting a signal")
		chart.merge({"archive": 1048575, "signals": 1048575, "intel": 20}, true)
		for map: int in SectorMaps.network_maps():
			client.set_construction(PackedByteArray([2, 2, 2, 3, 0, 0, 0, 2]))
			log.open_sector(map)
			log.rows[Expedition.HUB].grab_focus()
			await layout_frames()
			fits(nav.overview, log.rows.back(), "Memory lead")
			fits(nav.overview, log.action, "Hub action")
			if map == SectorMaps.LAST_LIGHT:
				await check_glow(log.rows[Expedition.HUB], "Glow aligns with the Orchard in the journal")
			await capture("hub-%d" % map)
			log.rows[3].grab_focus()
			log.rows[3].pressed.emit()
			await layout_frames()
			fits(log.banner, log.headline, "Archive title")
			fits(nav.overview, log.summary, "Archive text")
			if map == 3:
				await capture("archive")
			log.rows.back().grab_focus()
			log.rows.back().pressed.emit()
			await layout_frames()
			fits(nav.overview, log.action, "Trace action")
			if map == 2:
				await capture("trace")
		client.settings.hud_scale = 1.3
		await layout_frames()
		fits(nav.overview, log.action, "Enlarged HUD preserves waypoint action")
		fits(nav.overview, log.region, "Enlarged HUD preserves sector selector")
		await capture("journal-large-hud")
		client.settings.hud_scale = HudScale.AUTO
		MenuMotion.reduced = true
		log.select(0)
		check(log.banner.modulate.a == 1 and not log.banner.has_meta(MenuMotion.FADE), "Reduce motion settles artwork immediately")
		MenuMotion.reduced = false
		nav.close_overview()
	client.session.disconnect_session("Gallery complete")
	server.session.disconnect_session("Gallery complete")
	await settle()
	finish()
