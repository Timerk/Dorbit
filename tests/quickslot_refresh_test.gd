extends "res://tests/encounter_test.gd"
## Quickslot tiles re-apply theme overrides and text only when their shown state changes.


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	await sync_physics()
	var bar := sector.hud.ammo_bar
	bar.config.save_path = "user://quickslot-refresh-test.cfg"
	bar.config.reset_slots()
	bar.set_process(false)
	var player := sector.player
	player.ammo["x2"] = 5000
	bar.refresh_tiles()
	var tile := bar.tiles[1]
	var original := tile.get_rect()
	check(not tile.folded and bar.tiles[9].folded and bar.tiles[8].folded, "Only live items use the full tile height in flight")
	check(bar.rail_visible and bar.items_button.self_modulate.a == 0.0 and not bar.items_button.disabled,
		"The resting plus shares the low rail and retains its button")
	check(bar.tiles[9].title.text == "—" and not bar.tiles[9].key_label.text.is_empty(), "An unassigned flight slot marks its binding as vacant")
	check(bar.tiles[8].amount.text.is_empty(), "An idle unload action does not advertise zero rounds")
	check(bar.tiles[9].get_tooltip(Vector2.ZERO).is_empty(), "Vacant shortcuts do not promise a flight action")
	var notices := [0]
	tile.amount.theme_changed.connect(func(): notices[0] += 1)
	var styles := [0]
	tile.theme_changed.connect(func(): styles[0] += 1)
	for frame in 5:
		bar.refresh_tiles()
	check(notices[0] == 0 and styles[0] == 0, "Unchanged state does not re-apply the tile's theme overrides")
	check(tile.amount.text == "5,000" and tile.amount.get_theme_color("font_color") == FlightHud.INK, "Unchanged tile keeps its count and colour")

	player.ammo["x2"] = 4000
	bar.refresh_tiles()
	check(tile.amount.text == "4,000" and notices[0] == 0, "Count change with the same colour leaves the override alone")
	player.ammo["x2"] = 0
	bar.refresh_tiles()
	check(tile.amount.text == "0" and tile.amount.get_theme_color("font_color") == FlightHud.RED and notices[0] == 1, "Running out updates the count and colour once")
	check(tile.art.self_modulate.a < 0.5 and not tile.disabled, "Spent ammo recedes without disabling selection")
	check(tile.folded and not tile.art.visible and tile.header.visible and tile.amount.visible and tile.get_rect() == original,
		"Spent ammunition folds below the active art while preserving key, quantity and hit area")
	check(tile.self_modulate.a < 0.7 and tile.amount.modulate.a == 1, "Spent slot glass recedes without dimming the count")
	sector.hud.combat_remaining = 2.0
	bar.refresh_tiles()
	var primary := bar.tiles[0]
	check(primary.folded and not primary.binding_only and primary.amount.visible and primary.last_selected,
		"Combat keeps the equipped stack and quantity on the rail")
	check(tile.binding_only and not tile.title.visible and not tile.amount.visible and tile.key_label.visible and not tile.disabled and tile.get_rect() == original,
		"An unselected empty stack retains its binding and selection area")
	check(bar.tiles[5].binding_only and bar.tiles[9].binding_only, "Unfitted launcher ammunition and an unassigned slot keep only their keys")
	check(bar.open_bindings and tile.key_label.get_theme_constant("outline_size") >= 3 and not bar.items_button.disabled,
		"Idle bindings keep contrast and access to the picker without a full-width rail")
	sector.hud.layout.entries["ammo"] = {"visible": true}
	bar.refresh_tiles()
	check(not bar.open_bindings and tile.key_label.get_theme_constant("outline_size") == 0 and tile.get_rect() == original,
		"A customized bar keeps its backing and slot positions")
	sector.hud.layout.entries.erase("ammo")
	player.ammo_type = "x2"
	bar.refresh_tiles()
	check(not tile.binding_only and tile.title.visible and tile.amount.visible and tile.amount.text == "0",
		"Selecting an empty stack exposes its name and red zero")
	check(bar.open_bindings and tile.key_label.get_theme_constant("outline_size") == 0,
		"Selecting a binding restores the readable slot style")
	player.ammo_type = "x1"
	player.rockets.single_cooldown = 1.23
	bar.refresh_tiles()
	check(bar.tiles[6].folded and bar.tiles[6].amount.visible and bar.tiles[6].amount.text == "1.2s",
		"Rocket cooldown remains readable during combat")
	player.rockets.single_cooldown = 0.0
	bar.begin_editing()
	check(not bar.open_bindings and bar.tiles[9].key_label.get_theme_constant("outline_size") == 0,
		"Slot editing removes the combat treatment")
	check(not bar.rail_visible and bar.items_button.self_modulate.a == 1.0, "Editing restores the full toolbar")
	check(not tile.folded and tile.art.visible and tile.rows.offset_top == 2, "The picker restores full-height drag contents")
	check(tile.self_modulate.a == 1, "Editing restores an opaque slot control")
	check(tile.art.self_modulate == Color.WHITE, "Editing restores full item art even for an empty stack")
	bar.close_picker()
	sector.hud.combat_remaining = 0.0
	bar.refresh_tiles()
	check(not primary.folded and primary.art.visible and not tile.binding_only and tile.amount.visible,
		"Disengagement restores inventory art and empty stack details")
	check(tile.art.self_modulate.a < 0.5, "Closing the picker restores flight contrast")

	player.ammo_type = "x2"
	bar.refresh_tiles()
	check(tile.button_pressed and tile.get_theme_stylebox("normal") == tile.selected_style, "Selected ammunition highlights its tile")
	player.ammo_type = "x1"
	bar.refresh_tiles()
	check(not tile.button_pressed and tile.get_theme_stylebox("normal") == tile.normal_style, "Deselected ammunition clears its highlight")
	tile.set_pressed_no_signal(true)
	bar.refresh_tiles()
	check(not tile.button_pressed, "A click toggle is corrected even when the shown state is unchanged")

	var single := bar.single_fire as QuickslotTile
	var cooldown_notices := [0]
	single.amount.theme_changed.connect(func(): cooldown_notices[0] += 1)
	player.rockets.single_cooldown = 1.23
	bar.refresh_tiles()
	check(single.amount.text == "1.2s", "Cooldown shows its remaining time")
	player.rockets.single_cooldown = 0.51
	bar.refresh_tiles()
	check(single.amount.text == "0.5s" and cooldown_notices[0] == 0, "Cooldown updates text without theme changes")
	player.rockets.single_cooldown = 0.0
	player.ammo[player.rockets.single_type] = 1
	bar.refresh_tiles()
	check(single.amount.text == "Ready", "Finished cooldown shows rocket readiness")
	player.ammo[player.rockets.single_type] = 0
	bar.refresh_tiles()
	check(single.amount.text == "Empty", "An empty rocket slot never reports ready")

	sector.settings.rebind("quickslot_2", KEY_H)
	bar.refresh_tiles()
	check(tile.key_label.text == "H", "Rebinding updates the key label")
	check(tile.get_tooltip(Vector2.ZERO).contains("rounds per volley") and tile.get_tooltip(Vector2.ZERO).contains("Press H"), "Tooltip is built on demand with the current binding")
	sector.settings.reset_controls()
	bar.refresh_tiles()

	var picker_tile: QuickslotTile = bar.picker_tiles.filter(func(entry: QuickslotTile): return entry.action_id == "ammo:x2")[0]
	var shown_before := picker_tile.amount.text
	player.ammo["x2"] = 777
	bar.refresh_tiles()
	check(tile.art.self_modulate == Color.WHITE, "Restocking restores the icon in flight")
	check(not tile.folded and tile.art.visible and tile.get_rect() == original, "Restocking restores the full tile in place")
	check(picker_tile.amount.text == shown_before, "Hidden picker tiles are not refreshed")
	bar.begin_editing()
	check(bar.tiles[9].title.text == "Empty", "Editing identifies the free slot")
	var empty_help := bar.tiles[9].get_tooltip(Vector2.ZERO)
	check(empty_help.contains("assign") and not empty_help.contains("Press"), "Vacant slots explain assignment while editing")
	check(picker_tile.amount.text == "777" and tile.amount.text == "777", "Opening the picker refreshes its tiles")
	bar.close_picker()
	bar.config.reset_slots()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bar.config.save_path))
	print("Quickslot refresh: %d passed, %d failed" % [checks - failures, failures])
	quit(1 if failures else 0)
