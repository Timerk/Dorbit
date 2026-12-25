extends "res://tests/shop_test.gd"
## Docked console polish from the art-direction review: the grounded hero hull
## on Overview and Hangar, shop tiers, tabs, comparison and purchase lines,
## fitted capacity, flight hints held while docked, and the wingman caption.
## Run with -- --offline.


## WCAG contrast ratio between two opaque colours.
static func contrast(a: Color, b: Color) -> float:
	var light := maxf(a.srgb_to_linear().get_luminance(), b.srgb_to_linear().get_luminance())
	var dark := minf(a.srgb_to_linear().get_luminance(), b.srgb_to_linear().get_luminance())
	return (light + 0.05) / (dark + 0.05)


## Sets the offline balance through the authority's save and record, then waits
## for it to replicate. CI runs a suite group's checks in one profile, so an
## earlier check may leave any balance in the offline save.
func set_balance(client: Sector, value: int) -> void:
	var authority := client.session.local_authority.server.session
	var id: int = authority.combat.records.keys()[0]
	check(authority.store.commit({authority.pilot_ids[id]: value}), "The offline save takes the balance %d" % value)
	authority.combat.records[id]["credits"] = value
	await wait_until(func() -> bool: return client.credits == value, 3.0, "the balance %d replicates" % value, true)


func run() -> void:
	await check_flight_hints()
	var client := make_sector("PolishPilot")
	client.get_viewport().size = Vector2i(1440, 900)
	if DisplayServer.get_name() != "headless":
		client.get_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var menu := client.main_menu
	await settle(0.6)
	check(client.preflight and menu.home.visible, "Offline start opens the docked console")
	check(not (client.toast_time > 0.0 and client.toast.contains("Press")), "The docked console shows no flight key hints")
	check(client.flight_hint.contains("choose a destination") and client.flight_hint.contains(GameSettings.binding_text("sector_map")), "The sector map hint waits for launch, naming the bound key")

	check_hero(menu.ship_art, "Overview")
	await check_caption(menu)
	await check_shop(client)
	menu.select_page("hangar")
	await settle(0.6)
	var hangar := client.equipment_menu
	check(hangar.ship_choice.get_theme_stylebox("focus") is StationUi.InspectionCursor,
		"The Hangar selector uses the same corner cursor as the fitting cards")
	await capture(client, "hangar-service-lift")
	var art := hangar.ship_art
	check(art.is_visible_in_tree() and art.model_id == menu.ship_art.model_id and art.fitting_bay and is_instance_valid(art.berth.multimesh), "Hangar seats the selected live hull in its service berth")
	check(not art.stage.transparent_bg and art.plating.position.is_equal_approx(art.catcher.position) and art.berth.position.is_equal_approx(art.plating.position), "Lift, shadow and supports share a floor in the enclosed Hangar")
	var pads: Array = ShipHangarPreview.ServiceBerth.SADDLES[art.model_id]
	var contact := art.contact.material_override as ShaderMaterial
	check(contact.get_shader_parameter("saddles") == Vector4(pads[0].x, pads[0].z, pads[1].x, pads[1].z),
		"Contact shadows follow both pairs of shoes on the selected hull")
	check(menu.ship_art.stage.transparent_bg and menu.ship_art.berth == null, "Overview keeps the painted hangar behind its hull")
	check_hero(hangar.ship_art, "Hangar")
	check(hangar.browse_shop.is_visible_in_tree(), "The empty hangar links directly to the shop")
	check(art.size.x > hangar.size.x * .60 and art.size.y > hangar.size.y * .54,
		"The lift takes most of the empty-inventory page (%s in %s)" % [art.size, hangar.size])
	check(hangar.storage_panel.get_global_rect().position.y > hangar.slots["extra2"].get_global_rect().end.y
		and hangar.drop_strip.is_visible_in_tree(), "Empty storage accepts drops under the active fitting")
	check(is_equal_approx(hangar.retained_fraction, 1.0) and hangar.hull_meter.is_visible_in_tree(),
		"The condition bar shows the starter's full retained hull")
	var launcher: Label = hangar.slot_headers["launcher"]
	var lasers: Label = hangar.slot_headers["laser"]
	check(launcher.is_visible_in_tree() and launcher.get_parent().get_child(0).text == "LAUNCHER" and launcher.text == "0 / 1",
		"The starter shows one available launcher slot and none fitted (%s)" % launcher.text)
	check(lasers.is_visible_in_tree() and lasers.get_parent().get_child(0).text == "LASERS" and lasers.text == "1 / 4",
		"The starter shows its fitted laser against total capacity (%s)" % lasers.text)
	check(StationUi.count(1, "extra slot") == "1 extra slot" and StationUi.count(2, "extra slot") == "2 extra slots", "Counts pluralise their noun")

	hangar.browse_shop.pressed.emit()
	await settle(0.3)
	check(client.shop.is_visible_in_tree() and not hangar.visible, "Browse Shop leaves the hangar and opens the store")
	menu.show_home()
	await settle(0.4)
	client.session.launch()
	await wait_until(func() -> bool: return not client.preflight, 8.0, "Offline launch", true)
	await process_frame
	# A new pilot's first flight teaches navigation in its tutorial, so the hint
	# is dropped there; otherwise it follows the launch notice.
	var tutorial := client.hud.layout.shown("tutorial")
	check(client.flight_hint.is_empty() and client.toast.begins_with("Launched at Outpost 01.") and client.toast.contains("choose a destination") != tutorial, "Launch releases the held hint, except under the first-flight tutorial (%s)" % client.toast)
	menu.select_page("quests")
	var board := client.hud.quests
	board.filter_contracts(true)
	var browse := board.contract_empty.find_children("*", "Button", true, false)[0] as Button
	check(browse.is_visible_in_tree() and browse.text == "BROWSE HUNTS", "Empty My Hunts offers a route to available hunts")
	browse.pressed.emit()
	check(board.contract_tabs[0].button_pressed and board.body.visible, "Browse Hunts opens Hunting")
	board.show_story()
	check(board.story_waypoint.is_visible_in_tree(), "In flight the current story site offers a waypoint")
	board.story_waypoint.pressed.emit()
	check(not menu.visible and client.hud.navigation.manual_waypoint and client.hud.navigation.waypoint_key == "story_comms_check", "Story action selects the rendezvous through flight navigation")
	finish()


## A flight hint raised while docked waits for launch; in flight it shows at once.
func check_flight_hints() -> void:
	var probe := Sector.new()
	probe.preflight = true
	probe.toast = ""
	probe.notify_flight("Press M to choose a destination.")
	check(probe.toast.is_empty() and probe.flight_hint == "Press M to choose a destination.", "Docked, a flight hint is held")
	probe.preflight = false
	await process_frame
	check(probe.toast == "Press M to choose a destination." and probe.toast_time > 0.0 and probe.flight_hint.is_empty(), "Undocking releases the held hint")
	# A launch notice raised in the same step keeps its place, with the hint after it.
	probe.preflight = true
	probe.toast_time = 0.0
	probe.notify_flight("Press M to choose a destination.")
	probe.preflight = false
	probe.notify("Launched at Outpost 01.")
	await process_frame
	check(probe.toast == "Launched at Outpost 01. Press M to choose a destination.", "The held hint joins the launch notice (%s)" % probe.toast)
	# A launch notice raised just after the hint appears keeps the hint too.
	probe.preflight = true
	probe.toast_time = 0.0
	probe.notify_flight("Press M to choose a destination.")
	probe.preflight = false
	await process_frame
	probe.notify("Launched at Outpost 01.")
	check(probe.toast == "Launched at Outpost 01. Press M to choose a destination.", "A launch notice right after the hint keeps it (%s)" % probe.toast)
	probe.notify("Arrived at Map 2.")
	check(probe.toast == "Arrived at Map 2.", "Later notices replace it as usual")
	probe.notify_flight("Fly within 50 m of a gate.")
	check(probe.toast == "Fly within 50 m of a gate.", "In flight, a hint shows at once")
	probe.free()


func check_hero(art: ShipHangarPreview, page: String) -> void:
	check(art.hull_only and is_instance_valid(art.deck) and is_instance_valid(art.contact) and is_instance_valid(art.catcher), page + ": the hull stands on a deck with a contact shadow and a shadow catcher")
	var bounds := art.hull_bounds()
	check(art.floor_height < bounds.position.y and art.floor_height > bounds.position.y - 0.5, page + ": the deck sits just under the hull (%.2f under %.2f)" % [art.floor_height, bounds.position.y])
	check((art.catcher.material_override as BaseMaterial3D).shadow_to_opacity and art.catcher.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, page + ": the catcher shows only the hull's shadow")
	var window := art.light_rig.get_node("WindowKey") as DirectionalLight3D
	check(window.shadow_enabled and art.light_rig.get_node_or_null("AmberRim") is DirectionalLight3D and art.light_rig.get_node_or_null("DeckBounce") is OmniLight3D, page + ": a shadowed window key, an amber rim and a deck bounce light the hull")
	check(art.reflection.transform.basis.y.y < 0.0 and art.reflection.find_children("*", "Light3D", true, false).is_empty(), page + ": a mirrored, light-free copy reflects the hull")
	var reflected := true
	for node: GeometryInstance3D in art.reflection.find_children("*", "GeometryInstance3D", true, false):
		reflected = reflected and node.material_override is ShaderMaterial and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	check(reflected, page + ": the reflection draws as a faint sheen and casts no shadow")
	# The lights stay fixed to the painted backdrop as the view orbits.
	var yaw := art.yaw
	art.yaw = yaw + 1.1
	art.update_camera()
	check(absf(angle_difference(art.light_rig.rotation.y, art.yaw - ShipHangarPreview.DEFAULT_YAW)) < 0.001, page + ": the light rig turns with the view")
	art.yaw = yaw
	art.update_camera()


func check_caption(menu: MainMenu) -> void:
	check(menu.wingman_caption.text == "AI ESCORT FLIES AT YOUR SIDE" and not menu.wingman_caption.text.contains("BOT"), "The wingman caption speaks to the player")
	var button := menu.start_button
	for pending in [true, false]:
		menu.sector.session.combat.station_pending = pending
		await wait_until(func(): return button.disabled == pending)
		var state := "disabled" if pending else "normal"
		var style := button.get_theme_stylebox(state) as StyleBoxFlat
		var ink := button.get_theme_color("font_disabled_color" if pending else "font_color")
		check(contrast(ink, style.bg_color) >= 3.0, "START is legible when %s" % state)
		check(contrast(menu.start_caption.get_theme_color("font_color"), style.bg_color) >= 4.5, "Launch status is legible when %s" % state)


func press_key(view: Viewport, code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		view.push_input(event)
		await process_frame


func check_shop(client: Sector) -> void:
	var menu := client.main_menu
	var shop := client.shop
	menu.select_page("shop")
	await settle(0.8)
	var view := client.get_viewport()
	check(menu.navigation["shop"].has_focus() and shop.selected_model == "laser",
		"Shop opens on its sidebar entry with Tern I selected")
	var cursor: StyleBox = menu.navigation["shop"].get_theme_stylebox("focus")
	check(cursor is StationUi.InspectionCursor and cursor == shop.cards["mp-1"].get_theme_stylebox("focus")
		and cursor != menu.navigation["shop"].get_theme_stylebox("pressed"),
		"The keyboard cursor is distinct from the active page and follows focus into the catalog")
	await press_key(view, KEY_RIGHT)
	check(shop.cards["mp-1"].has_focus() and shop.selected_model == "laser",
		"Right from the sidebar browses Tern II without changing the comparison")
	await capture(client, "shop-keyboard-focus")
	await press_key(view, KEY_ENTER)
	check(shop.cards["mp-1"].has_focus() and shop.selected_model == "mp-1",
		"Enter compares Tern II without moving the cursor")
	await press_key(view, KEY_LEFT)
	check(shop.cards["laser"].has_focus() and shop.selected_model == "mp-1",
		"Left browses back to Tern I without switching the inspector")
	await press_key(view, KEY_LEFT)
	check(menu.navigation["shop"].has_focus(), "Left at the catalog edge returns to Shop")
	# Tabs: two even rows with real padding, no label squeezed.
	var tabs := shop.categories["all"].get_parent() as GridContainer
	check(tabs != null and tabs.columns == 4, "Shop categories sit in two rows of four")
	var roomy := true
	for id: String in shop.categories:
		var tab := shop.categories[id]
		roomy = roomy and tab.size.x >= tab.get_combined_minimum_size().x and tab.get_theme_stylebox("normal").content_margin_left >= 12
	check(roomy, "Every category tab keeps its padding")

	# Tiers that share one render read apart: glow and rank badge.
	check(StationUi.tier("laser") == 1 and StationUi.tier("lf-2") == 3 and StationUi.tier("sg3n-b02") == 6 and StationUi.tier("fs-01") == 0 and StationUi.tier("rep-1") == 0 and StationUi.tier("hst-1") == 0, "Tiers come from the closing numeral of shared-render items")
	var materials: Array = []
	for model: String in ["laser", "mp-1", "lf-2", "lf-3", "lf-4"]:
		var art := shop.cards[model].find_children("*", "TextureRect", true, false)[0] as TextureRect
		var badge := art.get_node_or_null("TierBadge")
		check(badge != null and badge.find_children("*", "ColorRect", true, false).size() == StationUi.tier(model), "%s carries %d rank pips" % [model, StationUi.tier(model)])
		materials.append(art.material)
	var distinct := true
	for index in materials.size():
		distinct = distinct and materials.find(materials[index]) == index
	check(distinct, "Each Tern tier has its own glow")
	for rank in range(1, 7):
		var finish := StationUi.thumbnail(rank)
		check(finish.get_shader_parameter("rank") == float(rank) and finish.get_shader_parameter("glow_tint") == StationUi.TIER_COLORS[rank - 1], "Tier %d has a matching stripe count and accent" % rank)
	check(StationUi.thumbnail().get_shader_parameter("rank") == 0.0, "Standalone renders have no tier markings")

	# Comparison with what is fitted on the active ship.
	var upgrade := shop.comparison("lf-3")
	check(upgrade.get("title", "") == "VS EQUIPPED  /  TERN I" and upgrade["rows"][0] == ["Damage / shot", 65.0, 175.0, ""] and upgrade["rows"][1] == ["Alien damage", 0.0, 15.0, "%"], "A laser compares with the fitted Tern I (%s)" % [upgrade])
	check(shop.comparison("lf-2")["rows"].size() == 1, "Statistics neither item has are left out")
	var hull := shop.comparison("phoenix")
	check(hull.get("title", "").begins_with("BASE HULL VALUES") and hull["rows"].size() == 6, "A hull compares with the active ship")
	check(shop.comparison("rep-1").is_empty() and shop.comparison("x2").is_empty(), "Extras and ammunition show their description instead")
	shop.select_model("lf-3")
	await settle(0.2)
	var cells: Array[String] = []
	for cell: Node in shop.compare_grid.get_children():
		cells.append((cell as Label).text)
	check(shop.compare_title.visible and cells.has("FITTED") and cells.has("175") and cells.has("+110"), "The pane shows the comparison with its change (%s)" % [cells])
	check(shop.summary.visible and shop.summary.text == shop.description and not shop.summary.text.is_empty(), "The pane describes the item")
	check(shop.compare_grid.get_parent() == shop.product_rows and shop.summary.get_index() < shop.compare_grid.get_index(), "The description precedes a full-width comparison")
	check(shop.fitting_note.visible and shop.fitting_note.text == shop.slot_hint and shop.fitting_note.text.contains("Laser slot"), "The selected laser shows its fitting guidance without a tooltip")
	check(shop.fitting_note.position.y >= shop.product_art.get_parent().get_rect().end.y and shop.fitting_note.get_rect().end.y <= shop.compare_title.position.y, "Fitting guidance fills the space between the preview and comparison")
	var tile := shop.cards["lf-3"].find_children("*", "TextureRect", true, false)[0] as TextureRect
	check(shop.product_art.texture.get_height() < tile.texture.get_height() and tile.texture.get_size() == StationUi.texture("lf-3").get_size(), "Only the detail preview trims the studio margins")
	shop.select_model("phoenix")
	var hull_art := shop.product_art.texture as AtlasTexture
	check(hull_art != null and hull_art.get_width() < hull_art.atlas.get_width(), "Small hull previews trim their transparent studio padding")
	var hull_card := shop.cards["phoenix"].find_children("*", "TextureRect", true, false)[0] as TextureRect
	check(hull_card.texture == hull_art, "Hull cards and detail reuse the cropped render")
	shop.select_model("x2")
	await settle(0.2)
	check(shop.fitting_note.text.contains("ammo bar") and not shop.compare_title.visible, "Ammunition replaces fitting guidance even without a comparison")

	# One shortfall line, and a disabled BUY that stays legible.
	shop.select_model("laser")
	var next_card := shop.cards["lf-2"]
	next_card.grab_focus()
	check(next_card.has_focus() and next_card.get_theme_stylebox("focus") is StationUi.InspectionCursor
		and shop.cards["laser"].button_pressed and not next_card.button_pressed and shop.selected_model == "laser",
		"Browsing Tern II keeps Tern I selected with a distinct keyboard cursor")
	await set_balance(client, 4000)
	await settle(0.2)
	check(shop.availability.visible and shop.availability.text == "Need 6,000 more CR" and not shop.balance.visible, "A shortfall is stated once (%s / %s)" % [shop.availability.text, shop.balance.text])
	check(shop.offer_prices["laser"].text == "10,000 CR" and shop.offer_prices["laser"].get_theme_color("font_color") == StationUi.MUTED and shop.offer_icons["laser"].modulate == StationUi.MUTED, "Unaffordable offers mute the price and wallet together")
	var buy := shop.buys["laser"]
	var fill := (buy.get_theme_stylebox("disabled") as StyleBoxFlat).bg_color
	check(buy.disabled and contrast(buy.get_theme_color("font_disabled_color"), fill) >= 4.5, "Disabled BUY text keeps at least 4.5:1 contrast (%.1f)" % contrast(buy.get_theme_color("font_disabled_color"), fill))
	# Affordable: the balance after purchase shows, and nothing is flagged.
	await set_balance(client, 50000)
	await settle(0.2)
	check(shop.offer_prices["laser"].get_theme_color("font_color") == StationUi.AMBER, "Affordable catalog prices turn amber")
	check(not buy.disabled and shop.balance.visible and shop.balance.text == "After: 40,000 CR" and not shop.availability.visible, "An affordable item shows the balance after purchase (%s)" % shop.balance.text)
