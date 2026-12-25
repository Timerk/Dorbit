class_name ResourceWorkshop
extends PanelContainer
## Ship refining and station equipment boosts share a console and cargo artwork.

const Stage := preload("res://scripts/product_stage.gd")
const TREE_ROWS := [["prometium", "endurium", "terbium"], ["prometid", "duranium"], ["promerium"]]
const SIZE := Vector2(1150, 690)
const BOOST_TEXT := {
	"prometid": "Lasers / rockets +15%",
	"duranium": "Shields +10% / engines +10%",
	"promerium": "Lasers / rockets +30%\nShields +20% / engines +20%",
	"seprom": "Lasers / rockets +60%\nShields +40% / no engine boost",
}
var sector: Sector
var tabs: Dictionary[String, Button] = {}
var pages: Dictionary[String, Control] = {}
var page := "refining"
var output := "prometid"
var group := "lasers"
var resource := "prometid"
var resource_cards: Dictionary[String, Button] = {}
var counts: Dictionary[String, Label] = {}
var upgrade_cards: Dictionary[String, Button] = {}
var groups: Dictionary[String, Button] = {}
var reserve_labels: Dictionary[String, Label] = {}
var boost_icons: Dictionary[String, TextureRect] = {}
var drop_highlight := ""
var refine_title: Label
var recipe: Label
var tree: Control
var auto_refined: Dictionary = {}
var output_stage: Stage
var output_art: TextureRect
var maximum_label: Label
var ingredient_counts: Dictionary[String, Label] = {}
var current_reserve: Label
var new_reserve: Label
var boost_stage: Stage
var boost_art: TextureRect
var boost_resource: TextureRect
var systems: Dictionary[String, TextureRect] = {}
var boost_name: Label
var effect_labels: Dictionary[String, Label] = {}
var boost_blocker: Label
var refine_amount: SpinBox
var refine_button: Button
var upgrade_title: Label
var upgrade_description: Label
var upgrade_amount: SpinBox
var upgrade_button: Button
var replace_warning: CheckButton
var status: Label
var cargo_summary: Label
var last_replacement := ""


func _ready() -> void:
	StationUi.frame(self, SIZE)
	var rows := StationUi.rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	var header := StationUi.header_row(StationUi.header(rows, "REFINING & UPGRADES", "STATION"))
	cargo_summary = StationUi.heading(header, "", 17, StationUi.MUTED)
	cargo_summary.size_flags_vertical = Control.SIZE_SHRINK_END
	var tab_row := HBoxContainer.new()
	rows.add_child(tab_row)
	for entry: Array in [["refining", "REFINING"], ["update", "UPDATE"]]:
		var key: String = entry[0]
		tabs[key] = StationUi.button(tab_row, entry[1], func(): select_tab(key))
		tabs[key].toggle_mode = true
		tabs[key].custom_minimum_size.x = 150
		StationUi.tab(tabs[key])
	build_refining(rows)
	build_update(rows)
	status = StationUi.text(rows, "", 16, StationUi.AMBER)
	status.custom_minimum_size.y = 26
	get_viewport().size_changed.connect(fit_window)
	select_tab("refining")
	fit_window()
	hide()


func art(parent: Node, key: String, minimum: Vector2) -> TextureRect:
	var image := TextureRect.new()
	image.texture = load("res://assets/ui/resources/%s.png" % key)
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = minimum
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	return image


## The tree divides each row across its inputs. Keep the mineral and its
## counts side by side so the art can use the entire row height.
func tree_node(key: String) -> Button:
	var button := StationUi.button(tree, "", func(): select_output(key))
	button.toggle_mode = true
	var info: Dictionary = CargoResources.TYPES[key]
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -12
	row.offset_top = 8
	row.offset_bottom = -8
	if key == "promerium":
		var costs := VBoxContainer.new()
		costs.mouse_filter = Control.MOUSE_FILTER_IGNORE
		costs.alignment = BoxContainer.ALIGNMENT_CENTER
		costs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(costs)
		StationUi.heading(costs, "PER UNIT", 14, StationUi.MUTED).mouse_filter = Control.MOUSE_FILTER_IGNORE
		for ingredient: String in ResourceBoosts.RECIPES[key]:
			StationUi.text(costs, "%d × %s" % [ResourceBoosts.RECIPES[key][ingredient], CargoResources.TYPES[ingredient]["name"]], 17).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stage := Stage.new(info["color"])
	row.add_child(stage)
	art(stage, key, Vector2.ZERO).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var labels := VBoxContainer.new()
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(labels)
	if ResourceBoosts.RECIPES.has(key):
		labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := StationUi.heading(labels, info["name"].to_upper(), 16, info["color"])
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var count := StationUi.text(labels, "", 20)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counts["RefiningTree:" + key] = count
	return button


func card(parent: Node, key: String, action: Callable, minimum: Vector2) -> Button:
	var button := StationUi.button(parent, "", action)
	button.custom_minimum_size = minimum
	button.toggle_mode = true
	var rows := card_rows(button)
	var name_label := StationUi.heading(rows, CargoResources.TYPES[key]["name"].to_upper(), 16, CargoResources.TYPES[key]["color"])
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stage := Stage.new(CargoResources.TYPES[key]["color"])
	rows.add_child(stage)
	art(stage, key, Vector2.ZERO).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var count := StationUi.text(rows, "", 17, StationUi.MUTED)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counts["%s:%s" % [parent.name, key]] = count
	return button


func card_rows(button: Button) -> VBoxContainer:
	var rows := VBoxContainer.new()
	button.add_child(rows)
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rows.offset_left = 8
	rows.offset_right = -8
	rows.offset_top = 8
	rows.offset_bottom = -8
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rows


func amount_control(parent: Node, caption: String, maximum: Callable) -> SpinBox:
	UiKit.section(parent, caption)
	var row := HBoxContainer.new()
	parent.add_child(row)
	var spin := SpinBox.new()
	spin.min_value = 1
	spin.max_value = 9999
	spin.step = 1
	spin.value = 1
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.get_line_edit().select_all_on_focus = true
	row.add_child(spin)
	StationUi.button(row, "MAX", func(): spin.value = maxi(1, maximum.call()))
	return spin


func build_refining(parent: Node) -> void:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(body)
	pages["refining"] = body
	var tree_card := StationUi.card(body)
	tree_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tree_rows := StationUi.rows(tree_card, 16)
	UiKit.section(tree_rows, "Raw ore → Refined resources", "HELD / REQUIRED")
	tree = Control.new()
	tree.name = "RefiningTree"
	tree.custom_minimum_size = Vector2(636, 422)
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree_rows.add_child(tree)
	for layer: Array in TREE_ROWS:
		for key: String in layer:
			var button := tree_node(key)
			resource_cards[key] = button
			button.tooltip_text = "Select to refine " + CargoResources.TYPES[key]["name"] if ResourceBoosts.RECIPES.has(key) else "Raw ore collected from alien cargo."
	tree.resized.connect(layout_tree)
	tree.draw.connect(draw_tree)
	StationUi.text(tree_rows, "Produce Violetite in the Foundry and transfer it to cargo for equipment boosts.", 16, StationUi.MUTED)
	var detail := StationUi.card(body)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_stretch_ratio = 0.55
	detail.custom_minimum_size.x = 372
	var rows := StationUi.rows(detail, 16)
	rows.add_theme_constant_override("separation", 6)
	maximum_label = UiKit.section(rows, "Output")
	refine_title = StationUi.text(rows, "", 28)
	refine_title.add_theme_font_override("font", StationUi.BOLD)
	output_stage = Stage.new(StationUi.AMBER)
	output_stage.custom_minimum_size.y = 68
	rows.add_child(output_stage)
	output_art = art(output_stage, output, Vector2.ZERO)
	output_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiKit.section(rows, "Ingredients", "HELD / REQUIRED")
	for layer: Array in TREE_ROWS.slice(0, 2):
		for key: String in layer:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			rows.add_child(row)
			art(row, key, Vector2(32, 32))
			var label := StationUi.text(row, CargoResources.TYPES[key]["name"], 18)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ingredient_counts[key] = StationUi.heading(row, "", 16)
	recipe = StationUi.text(rows, "", 16, Color.WHITE)
	refine_amount = amount_control(rows, "UNITS TO PRODUCE", func(): return ResourceBoosts.maximum(sector.cargo, output))
	refine_button = StationUi.button(rows, "REFINE", refine)
	StationUi.primary(refine_button)


func layout_tree() -> void:
	var height := (tree.size.y - 64) / 3.0
	for index in TREE_ROWS.size():
		var layer: Array = TREE_ROWS[index]
		var column := (tree.size.x + 12) / layer.size()
		for i in layer.size():
			var button := resource_cards[layer[i]]
			button.position = Vector2(i * column, index * (height + 32)).round()
			button.size = Vector2(column - 12, height).floor()
	tree.queue_redraw()


func draw_tree() -> void:
	for product: String in ResourceBoosts.RECIPES:
		var target := resource_cards[product]
		var end := target.position + Vector2(target.size.x / 2, 0)
		var color := StationUi.AMBER if product == output or auto_refined.has(product) else StationUi.LINE.lightened(0.25)
		for key: String in ResourceBoosts.RECIPES[product]:
			var source := resource_cards[key]
			var start := source.position + source.size * Vector2(0.5, 1)
			tree.draw_polyline(PackedVector2Array([start, start + Vector2(0, 14), end - Vector2(0, 18), end]), color, 2, true)
		tree.draw_colored_polygon(PackedVector2Array([end, end + Vector2(-6, -8), end + Vector2(6, -8)]), color)


func build_update(parent: Node) -> void:
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(body)
	pages["update"] = body
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	var resources := VBoxContainer.new()
	resources.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(resources)
	UiKit.section(resources, "Boost resource", "IN CARGO")
	var cards := HBoxContainer.new()
	cards.name = "UpgradeCards"
	cards.add_theme_constant_override("separation", 8)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	resources.add_child(cards)
	for key: String in ResourceBoosts.BONUSES:
		upgrade_cards[key] = card(cards, key, func(): select_resource(key), Vector2(144, 156))
		upgrade_cards[key].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		upgrade_cards[key].tooltip_text = BOOST_TEXT[key] + "\nDrag onto compatible equipment, or select a resource and equipment card."
		upgrade_cards[key].set_drag_forwarding(func(position: Vector2): return resource_drag(position, key), Callable(), Callable())
	UiKit.section(resources, "Ship systems", "EFFECT / CURRENT RESERVE")
	var equipment_row := HBoxContainer.new()
	equipment_row.add_theme_constant_override("separation", 8)
	equipment_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	resources.add_child(equipment_row)
	for key: String in ["lasers", "rockets", "engines", "shields"]:
		build_equipment_card(equipment_row, key)
	StationUi.text(resources, "Drag or select both cards. 1 unit = 10 rounds, 10 rockets or 10 min. Timers pause offline.", 15, StationUi.MUTED)
	var detail := StationUi.card(columns)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_stretch_ratio = 0.55
	detail.custom_minimum_size.x = 372
	var rows := StationUi.rows(detail, 16)
	rows.add_theme_constant_override("separation", 6)
	boost_name = UiKit.section(rows, "Boost")
	upgrade_title = StationUi.heading(rows, "", 26)
	boost_stage = Stage.new(StationUi.AMBER)
	boost_stage.custom_minimum_size.y = 72
	rows.add_child(boost_stage)
	boost_art = TextureRect.new()
	boost_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	boost_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	boost_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boost_stage.add_child(boost_art)
	boost_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var inset := StationUi.card(boost_stage)
	inset.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	inset.offset_left = -72
	inset.offset_top = -72
	boost_resource = art(StationUi.rows(inset, 6), resource, Vector2(60, 60))
	current_reserve = UiKit.stat(rows, "Current reserve", "")
	new_reserve = UiKit.stat(rows, "After boost", "", FlightHud.GREEN)
	upgrade_description = StationUi.text(rows, "", 17, Color.WHITE)
	upgrade_amount = amount_control(rows, "RESOURCE UNITS TO APPLY", func(): return int(sector.cargo.get(resource, 0)))
	upgrade_amount.get_line_edit().text_changed.connect(clamp_upgrade_input)
	replace_warning = CheckButton.new()
	replace_warning.text = "Replace remaining boost"
	replace_warning.tooltip_text = "The current resource's remaining rounds or time will be discarded."
	rows.add_child(replace_warning)
	boost_blocker = StationUi.text(rows, "", 16, FlightHud.RED)
	upgrade_button = StationUi.button(rows, "APPLY BOOST", upgrade)
	StationUi.primary(upgrade_button)


func build_equipment_card(parent: Node, key: String) -> void:
	var button := StationUi.button(parent, "", func(): select_group(key))
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(144, 180)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	groups[key] = button
	button.set_drag_forwarding(Callable(), func(position: Vector2, data: Variant): return can_drop_resource(position, data, key), func(position: Vector2, data: Variant): drop_resource(position, data, key))
	var rows := card_rows(button)
	var title := StationUi.heading(rows, ResourceBoosts.GROUPS[key].to_upper(), 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var picture := Stage.new(FlightHud.CYAN)
	picture.custom_minimum_size.y = 62
	picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(picture)
	var model: String = {"lasers": "laser", "engines": "engine", "shields": "shield", "rockets": "r-310"}[key]
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.add_child(image)
	StationUi.show_art(image, model, false)
	systems[key] = image
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var badge := Control.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.add_child(badge)
	badge.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	badge.offset_right = 34
	badge.offset_top = -34
	boost_icons[key] = art(badge, "prometid", Vector2(30, 30))
	boost_icons[key].set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	boost_icons[key].texture = null
	effect_labels[key] = StationUi.heading(rows, "", 16)
	effect_labels[key].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	effect_labels[key].mouse_filter = Control.MOUSE_FILTER_IGNORE
	reserve_labels[key] = StationUi.text(rows, "", 17, StationUi.MUTED)
	reserve_labels[key].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reserve_labels[key].mouse_filter = Control.MOUSE_FILTER_IGNORE
	reserve_labels[key].custom_minimum_size.y = 40


func resource_drag(_position: Vector2, key: String) -> Variant:
	if not StationUi.blocker(sector).is_empty() or int(sector.cargo.get(key, 0)) <= 0:
		return null
	select_resource(key)
	var preview := TextureRect.new()
	preview.texture = load("res://assets/ui/resources/%s.png" % key)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.custom_minimum_size = Vector2(64, 64)
	upgrade_cards[key].set_drag_preview(preview)
	return {"boost_resource": key, "workshop": self}


func can_drop_resource(_position: Vector2, data: Variant, target: String) -> bool:
	if not data is Dictionary or data.get("workshop") != self or not data.get("boost_resource") is String:
		return false
	var key: String = data["boost_resource"]
	return page == "update" and StationUi.blocker(sector).is_empty() and int(sector.cargo.get(key, 0)) > 0 and ResourceBoosts.BONUSES.get(key, {}).has(target)


func drop_resource(position: Vector2, data: Variant, target: String) -> void:
	if not can_drop_resource(position, data, target):
		return
	select_group(target)
	select_resource(data["boost_resource"])
	upgrade_amount.get_line_edit().grab_focus()
	upgrade_amount.get_line_edit().select_all()


func highlight_drop_targets() -> void:
	var data: Variant = get_viewport().gui_get_drag_data() if get_viewport().gui_is_dragging() else null
	var signature := str(data) + StationUi.blocker(sector) + str(sector.cargo)
	if signature == drop_highlight:
		return
	drop_highlight = signature
	for key: String in groups:
		for state: String in ["normal", "pressed"]:
			if can_drop_resource(Vector2.ZERO, data, key):
				groups[key].add_theme_stylebox_override(state, StationUi.style(Color("122128"), FlightHud.CYAN))
			else:
				groups[key].remove_theme_stylebox_override(state)


func select_tab(key: String) -> void:
	page = key
	for entry: String in pages:
		pages[entry].visible = entry == key
	for entry: String in tabs:
		tabs[entry].set_pressed_no_signal(entry == key)
	fit_window()


func select_output(key: String) -> void:
	if ResourceBoosts.RECIPES.has(key):
		output = key
		tree.queue_redraw()
		refine_amount.value = 1


func select_group(key: String) -> void:
	group = key
	if not ResourceBoosts.BONUSES[resource].has(key):
		for candidate: String in ResourceBoosts.BONUSES:
			if ResourceBoosts.BONUSES[candidate].has(key):
				resource = candidate
				break
	replace_warning.button_pressed = false
	update_upgrade_limit()


func select_resource(key: String) -> void:
	resource = key
	update_upgrade_limit()
	upgrade_amount.value = 1
	replace_warning.button_pressed = false


func refine() -> void:
	refine_amount.apply()
	if not refine_button.disabled:
		sector.session.combat.request_station("refine", "%s:%d" % [output, int(refine_amount.value)])


func upgrade() -> void:
	update_upgrade_limit()
	upgrade_amount.apply()
	if not upgrade_button.disabled:
		sector.session.combat.request_station("replace_boost" if replace_warning.button_pressed else "boost", "%s:%d" % [resource, int(upgrade_amount.value)], group)


func update_upgrade_limit() -> void:
	var held := int(sector.cargo.get(resource, 0))
	upgrade_amount.min_value = mini(1, held)
	upgrade_amount.max_value = held
	upgrade_amount.editable = held > 0
	var input := upgrade_amount.get_line_edit()
	if input.text.is_valid_int() and input.text.to_int() > held:
		clamp_upgrade_input(input.text)


func clamp_upgrade_input(text: String) -> void:
	if text.is_empty():
		return # Allow clearing the field while entering a new amount.
	var input := upgrade_amount.get_line_edit()
	var caret := input.caret_column
	var amount := clampi(text.to_int(), int(upgrade_amount.min_value), int(upgrade_amount.max_value)) if text.is_valid_int() else int(upgrade_amount.value)
	upgrade_amount.set_value_no_signal(amount)
	input.text = str(amount)
	input.caret_column = mini(caret, input.text.length())


func fit_window() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(self, SIZE)
	else:
		StationUi.centered(self, SIZE)


func open() -> void:
	if not StationUi.can_open(sector, false):
		return
	if sector.main_menu.route_page("refining"):
		return
	sector.shop.hide()
	sector.equipment_menu.hide()
	sector.hud.quests.hide()
	sector.session.menu.hide()
	sector.set_paused(true)
	replace_warning.button_pressed = false
	fit_window()
	show()


func close() -> void:
	hide()
	sector.set_paused(false)


func _process(_delta: float) -> void:
	if not visible:
		return
	update_upgrade_limit()
	var blocked := StationUi.blocker(sector)
	var refining_blocked := StationUi.blocker(sector, false)
	cargo_summary.text = "CARGO  %s / %s" % [UiKit.number(CargoResources.units(sector.cargo)), UiKit.number(sector.cargo_capacity)]
	refresh_recipe(refining_blocked)
	refresh_boosts(blocked)
	var page_blocker := refining_blocked if page == "refining" else blocked
	status.text = page_blocker if not page_blocker.is_empty() else sector.session.combat.station_message
	status.visible = not status.text.is_empty()


func refresh_recipe(refining_blocked: String) -> void:
	var quantity := int(refine_amount.value)
	var plan := ResourceBoosts.refining_plan(sector.cargo, output, quantity)
	if auto_refined != plan["intermediates"]:
		auto_refined = plan["intermediates"]
		tree.queue_redraw()
	for key: String in resource_cards:
		resource_cards[key].set_pressed_no_signal(key == output)
		var count := counts["RefiningTree:" + key]
		var held := int(sector.cargo.get(key, 0))
		var needed := int(plan["consumed"].get(key, 0))
		var color := StationUi.MUTED if needed == 0 else (FlightHud.GREEN if held >= needed else FlightHud.RED)
		count.text = "%s / %s" % [UiKit.number(held), UiKit.number(needed)] if needed > 0 else UiKit.number(held) + " held"
		if count.get_theme_color("font_color") != color:
			count.add_theme_color_override("font_color", color)
		if ingredient_counts.has(key):
			var figure := ingredient_counts[key]
			figure.get_parent().visible = needed > 0
			figure.text = count.text
			if figure.get_theme_color("font_color") != color:
				figure.add_theme_color_override("font_color", color)
	refine_title.text = "%s × %s" % [UiKit.number(quantity), CargoResources.TYPES[output]["name"]]
	show_resource(output_stage, output_art, output)
	var intermediates: PackedStringArray = []
	for key: String in auto_refined:
		intermediates.append("%s %s" % [UiKit.number(auto_refined[key]), CargoResources.TYPES[key]["name"]])
	var maximum := ResourceBoosts.maximum(sector.cargo, output)
	maximum_label.text = "MAX  " + UiKit.number(maximum)
	var note := "AUTO-REFINES   " + " + ".join(intermediates) if not intermediates.is_empty() else ""
	if quantity > maximum:
		note += ("\n" if not note.is_empty() else "") + "Not enough ingredients."
	recipe.text = note
	recipe.modulate = FlightHud.RED if quantity > maximum else StationUi.MUTED
	recipe.visible = not recipe.text.is_empty()
	refine_button.text = "REFINE %s %s" % [UiKit.number(quantity), "UNIT" if quantity == 1 else "UNITS"]
	refine_button.disabled = not refining_blocked.is_empty() or int(refine_amount.value) > maximum
	refine_button.tooltip_text = refining_blocked if not refining_blocked.is_empty() else ("Not enough ingredients." if refine_button.disabled else "Consume these ingredients and add the selected output to cargo.")


func refresh_boosts(blocked: String) -> void:
	var boosts := sector.player.resource_boosts
	highlight_drop_targets()
	for key: String in groups:
		groups[key].set_pressed_no_signal(key == group)
		var effect := float(ResourceBoosts.BONUSES[resource].get(key, 0.0))
		effect_labels[key].text = "+%d%%" % roundi(effect * 100) if effect > 0 else "INCOMPATIBLE"
		effect_labels[key].modulate = FlightHud.GREEN if effect > 0 else StationUi.MUTED
	for key: String in upgrade_cards:
		upgrade_cards[key].set_pressed_no_signal(key == resource)
		counts["UpgradeCards:" + key].text = UiKit.number(sector.cargo.get(key, 0)) + " held"
	for key: String in reserve_labels:
		var left := ResourceBoosts.remaining(boosts, key)
		var entry: Dictionary = boosts.get(key, {})
		var remaining_text := reserve_text(key, left)
		reserve_labels[key].text = remaining_text + "\n+%d%% boost" % roundi(ResourceBoosts.bonus(boosts, key) * 100) if left > 0 else remaining_text
		var active_resource: String = entry.get("resource", "") if left > 0 else ""
		var icon_path := "res://assets/ui/resources/%s.png" % active_resource
		if active_resource.is_empty():
			boost_icons[key].texture = null
		elif boost_icons[key].texture == null or boost_icons[key].texture.resource_path != icon_path:
			boost_icons[key].texture = load(icon_path)
		groups[key].tooltip_text = "%s +%d%% · %s" % [CargoResources.TYPES[active_resource]["name"], roundi(ResourceBoosts.bonus(boosts, key) * 100), remaining_text] if left > 0 else "Drop a compatible resource here, then confirm an amount."
	var percent: float = ResourceBoosts.BONUSES[resource].get(group, 0.0)
	var replacement: bool = ResourceBoosts.remaining(boosts, group) > 0 and boosts[group]["resource"] != resource
	var signature := "%s:%s:%s" % [group, resource, boosts.get(group, {}).get("resource", "")]
	if signature != last_replacement:
		replace_warning.button_pressed = false
		last_replacement = signature
	replace_warning.visible = replacement
	upgrade_title.text = ResourceBoosts.GROUPS[group].to_upper() + "  +%d%%" % roundi(percent * 100)
	var amount := int(upgrade_amount.value)
	var current := ResourceBoosts.remaining(boosts, group)
	var added := amount * (ResourceBoosts.ROUNDS_PER_UNIT if group in ["lasers", "rockets"] else ResourceBoosts.SECONDS_PER_UNIT)
	current_reserve.text = reserve_text(group, current)
	new_reserve.text = reserve_text(group, added + (0.0 if replacement else current)) if percent > 0 and amount > 0 else "-"
	if boost_art.texture != systems[group].texture:
		boost_art.texture = systems[group].texture
		boost_art.material = systems[group].material
		# The equipment atlas has studio padding that the rocket PNG lacks.
		boost_art.offset_top = 0 if group == "rockets" else -20
		boost_art.offset_bottom = 0 if group == "rockets" else 14
	show_resource(boost_stage, boost_resource, resource)
	boost_name.text = CargoResources.TYPES[resource]["name"].to_upper()
	var usage := "Timed boosts pause while offline."
	if group == "lasers":
		usage = "Each installed laser uses one round per shot. A final volley may be partly boosted."
	elif group == "rockets":
		usage = "Single and launcher shots use boosted rockets even on misses. A final volley may be partly boosted."
	upgrade_description.modulate = StationUi.MUTED if not replacement else FlightHud.RED
	upgrade_description.text = usage + "\n" + ("WARNING: Applying this resource discards the remaining boost." if replacement else "The same resource extends the reserve without increasing the bonus.")
	if percent <= 0:
		upgrade_title.text = ResourceBoosts.GROUPS[group].to_upper()
		upgrade_description.text = "%s cannot boost %s. Drag onto compatible equipment or choose another resource." % [CargoResources.TYPES[resource]["name"], ResourceBoosts.GROUPS[group].to_lower()]
	var reason := blocked
	if reason.is_empty() and percent <= 0:
		reason = "That resource cannot boost this equipment."
	if reason.is_empty() and (amount < 1 or amount > int(sector.cargo.get(resource, 0))):
		reason = "Not enough of this resource in cargo."
	if reason.is_empty() and replacement and not replace_warning.button_pressed:
		reason = "Confirm replacement to discard the current boost."
	boost_blocker.text = reason
	boost_blocker.visible = not reason.is_empty() and blocked.is_empty() and percent > 0 and (not replacement or amount < 1)
	upgrade_button.disabled = not reason.is_empty()
	upgrade_button.tooltip_text = reason
	upgrade_button.text = "REPLACE BOOST" if replacement else "APPLY BOOST"


func show_resource(stage: Stage, image: TextureRect, key: String) -> void:
	stage.tint = CargoResources.TYPES[key]["color"]
	var path := "res://assets/ui/resources/%s.png" % key
	if image.texture.resource_path != path:
		image.texture = load(path)


func reserve_text(key: String, remaining: float) -> String:
	if key in ["lasers", "rockets"]:
		return UiKit.number(int(remaining)) + (" round" if remaining == 1 else " rounds")
	var seconds := ceili(remaining)
	return "%s:%02d min" % [UiKit.number(seconds / 60), seconds % 60]
