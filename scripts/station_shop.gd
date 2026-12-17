class_name StationShop
extends PanelContainer
## Catalog selection is local. Purchases use the authoritative station request.

const CATEGORIES := {"all": "All equipment", "ships": "Ships", "ammo": "Ammo", "weapons": "Weapons", "generators": "Generators", "shields": "Shields", "engines": "Engines", "extras": "Extras"}
const DESCRIPTIONS := {
	"extras": "Ship utilities. Fit one item per type in a dedicated extra slot.",
	"weapons": "A tracking laser for alien hunting. Each installed laser adds damage to every shot.",
	"shields": "A defensive generator that adds shield capacity. Added capacity recharges through normal shield recovery.",
	"engines": "A drive that raises both cruise and boost speed. Acceleration stays the same.",
}

var sector: Sector
var status: Label
var test_credits_button: Button
var buys: Dictionary[String, Button] = {}
var equipment_page: HBoxContainer
var cargo_page: VBoxContainer
var cargo_summary: Label
var sell_all: Button
var sells: Dictionary[String, Button] = {}
var quantities: Dictionary[String, LineEdit] = {}
var selected: Dictionary[String, int] = {}
var held: Dictionary[String, Label] = {}
var totals: Dictionary[String, Label] = {}
var decreases: Dictionary[String, Button] = {}
var increases: Dictionary[String, Button] = {}
var last_cargo: Dictionary = {}
var categories: Dictionary[String, Button] = {}
var cards: Dictionary[String, Button] = {}
var category: String = "all"
var selected_model: String = "laser"
var empty_catalog: Label
var grid: GridContainer
var product_title: Label
var product_art: TextureRect
var description: String
var bonus: Label
var slot_hint: String
var fitting_note: Label
var price: Label
var ownership: Label
var balance: Label
var availability: Label
var delivery: String
var products: Dictionary = {}
var product_rows: VBoxContainer
var page_title: Label
var purchase_controls: HBoxContainer
var purchase_input: LineEdit
var purchase_decrease: Button
var purchase_increase: Button
var purchase_quantity: int = 1
var purchase_quantity_label: Label
var summary: Label
var compare_title: Label
var compare_grid: GridContainer
var compared := ""


static func ammo_description(kind: String) -> String:
	if Ammunition.ROCKETS.has(kind):
		var info: Dictionary = Ammunition.ROCKETS[kind]
		return "%s damage / rocket (%s)\n%d m range / %d%% accuracy" % [credits_text(int(info["damage"])), "average" if info["launcher"] else "maximum", info["range"], roundi(info["accuracy"] * 100)]
	return "%dx laser damage" % Ammunition.TYPES[kind]["multiplier"]


func catalog() -> Dictionary:
	if not products.is_empty():
		return products
	for model: String in Equipment.catalog_models():
		products[model] = Equipment.MODELS[model]
	for id: String in ShipCatalog.MODELS:
		products[id] = ShipCatalog.info(id).duplicate()
		products[id]["price"] = ShipCatalog.price(id)
	for kind: String in Ammunition.types():
		products[kind] = Ammunition.types()[kind]
	return products


func _ready() -> void:
	StationUi.frame(self, Vector2(1150, 690))
	var rows := padded_rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	page_title = StationUi.header(rows, "SHOP", "STATION")
	equipment_page = HBoxContainer.new()
	equipment_page.add_theme_constant_override("separation", 16)
	equipment_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(equipment_page)
	build_catalog(equipment_page)
	build_product(equipment_page)
	build_order(product_rows)
	cargo_page = VBoxContainer.new()
	cargo_page.add_theme_constant_override("separation", 14)
	cargo_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(cargo_page)
	cargo_summary = StationUi.heading(cargo_page, "", 18, StationUi.MUTED)
	build_resource_cards()
	sell_all = StationUi.button(cargo_page, "", func(): sector.session.combat.request_station("sell", "all"))
	StationUi.primary(sell_all)
	cargo_page.hide()
	status = text(rows, "", 16, StationUi.AMBER)
	test_credits_button = button(rows, "Preview: +100,000,000 CR", func(): sector.session.combat.request_station("test_credits", ""))
	test_credits_button.tooltip_text = "Adds 100,000,000 saved test credits on an authorized preview server."
	test_credits_button.hide()
	get_viewport().size_changed.connect(layout)
	layout()
	select_category("all")
	hide()


func build_resource_cards() -> void:
	var catalog := HBoxContainer.new()
	catalog.add_theme_constant_override("separation", 6)
	catalog.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cargo_page.add_child(catalog)
	for resource: String in CargoResources.TYPES:
		var info: Dictionary = CargoResources.TYPES[resource]
		var card := StationUi.card(catalog)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var frame := StationUi.chamfer(StationUi.CARD, StationUi.LINE, 0, 12)
		frame.border_width_top = 2
		frame.border_color = StationUi.LINE
		frame.set_content_margin_all(6)
		card.add_theme_stylebox_override("panel", frame)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 4)
		card.add_child(content)
		var unit_price := trade_readout(content, "%d CR / unit" % info["price"], 16)
		unit_price.add_theme_color_override("font_color", StationUi.MUTED)
		var name_label := StationUi.heading(content, info["name"].to_upper(), 17, info["color"])
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		var image := TextureRect.new()
		image.texture = load("res://assets/ui/resources/%s.png" % resource)
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.custom_minimum_size = Vector2(88, 72)
		image.size_flags_vertical = Control.SIZE_EXPAND_FILL
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(image)
		held[resource] = StationUi.text(content, "", 18, StationUi.MUTED)
		held[resource].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var controls := HBoxContainer.new()
		controls.add_theme_constant_override("separation", 2)
		content.add_child(controls)
		decreases[resource] = quantity_button(controls, "-", func(): set_quantity(resource, selected[resource] - 1))
		var input := LineEdit.new()
		input.text = "0"
		input.alignment = HORIZONTAL_ALIGNMENT_CENTER
		input.custom_minimum_size.x = 38
		input.add_theme_constant_override("minimum_character_width", 2)
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.add_theme_font_size_override("font_size", 14)
		var input_frame := StationUi.chamfer(StationUi.DEEP, StationUi.LINE, 0, 0)
		input_frame.set_content_margin_all(3)
		input.add_theme_stylebox_override("normal", input_frame)
		input.add_theme_stylebox_override("read_only", input_frame)
		input.max_length = 4
		input.select_all_on_focus = true
		input.tooltip_text = "Quantity of %s to sell" % info["name"]
		controls.add_child(input)
		quantities[resource] = input
		selected[resource] = 0
		input.text_changed.connect(func(value: String): edit_quantity(resource, value))
		input.focus_exited.connect(func(): input.text = str(selected[resource]))
		increases[resource] = quantity_button(controls, "+", func(): set_quantity(resource, selected[resource] + 1))
		totals[resource] = trade_readout(content, "0 CR", 22)
		totals[resource].add_theme_font_override("font", StationUi.BOLD)
		totals[resource].add_theme_color_override("font_color", StationUi.AMBER)
		sells[resource] = StationUi.button(content, "SELL", func(): sector.session.combat.request_station("sell", "%s:%d" % [resource, selected[resource]]))
		sells[resource].custom_minimum_size.y = 42


func trade_readout(parent: Node, content: String, font_size: int) -> Label:
	var panel := PanelContainer.new()
	var frame := StationUi.chamfer(Color(StationUi.DEEP, 0.7), Color(StationUi.LINE, 0.6), 0, 0)
	frame.set_content_margin_all(3)
	panel.add_theme_stylebox_override("panel", frame)
	parent.add_child(panel)
	var label := StationUi.text(panel, content, font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	return label


func quantity_button(parent: Node, caption: String, action: Callable) -> Button:
	var button := StationUi.button(parent, caption, action)
	button.custom_minimum_size = Vector2(22, 28)
	for state in ["normal", "hover", "disabled", "focus"]:
		var frame := StationUi.chamfer(Color("111a20") if state != "hover" else Color("2e2216"), StationUi.LINE if state != "hover" else StationUi.AMBER, 0, 0)
		frame.set_content_margin_all(2)
		button.add_theme_stylebox_override(state, frame)
	return button


func set_quantity(resource: String, amount: int) -> void:
	selected[resource] = clampi(amount, 0, int(sector.cargo.get(resource, 0)))
	quantities[resource].text = str(selected[resource])


func edit_quantity(resource: String, value: String) -> void:
	selected[resource] = clampi(value.to_int() if value.is_valid_int() else 0, 0, int(sector.cargo.get(resource, 0)))
	# Leave an empty field editable so clearing and typing a new number works normally.
	if not value.is_empty() and value != str(selected[resource]):
		var caret := quantities[resource].caret_column
		quantities[resource].text = str(selected[resource])
		quantities[resource].caret_column = mini(caret, quantities[resource].text.length())


## Eight filters in two even rows of four, so every label keeps its padding and
## tracking at the console's narrowest width instead of crowding one row.
func build_categories(parent: Node) -> void:
	var tabs := GridContainer.new()
	tabs.name = "Categories"
	tabs.columns = 4
	tabs.add_theme_constant_override("h_separation", 6)
	tabs.add_theme_constant_override("v_separation", 4)
	parent.add_child(tabs)
	for id: String in CATEGORIES:
		var entry := button(tabs, "All" if id == "all" else CATEGORIES[id], func(): select_category(id))
		entry.add_theme_font_size_override("font_size", 16)
		entry.custom_minimum_size.y = 34
		entry.toggle_mode = true
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		StationUi.tab(entry)
		entry.add_theme_font_override("font", StationUi.tracked(true, 2))
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var roomy := entry.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			roomy.content_margin_left = 12
			roomy.content_margin_right = 12
			entry.add_theme_stylebox_override(state, roomy)
		categories[id] = entry


func build_catalog(parent: Node) -> void:
	var rows := column(parent, 540, true)
	build_categories(rows)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(scroll)
	grid = GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)
	for model: String in catalog():
		var info: Dictionary = catalog()[model]
		var card := button(grid, "", func(): select_model(model))
		card.custom_minimum_size = Vector2(230, 190)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.toggle_mode = true
		StationUi.inspection_cursor(card)
		var is_ammo := Ammunition.types().has(model)
		var offer := "%s CR" % credits_text(info["price"]) if supply_blocker(model).is_empty() else "Unavailable"
		if is_ammo and model != "x4":
			offer += " / 100 shots"
		card.tooltip_text = "%s / %s\n%s" % [info["name"], offer, ammo_description(model) if is_ammo else (StationUi.bonus(model) if Equipment.MODELS.has(model) else "%s hull" % credits_text(int(info["hull"])))]
		# Leave the price and title inside the keyboard cursor at compact scale.
		var content := padded_rows(card, 13)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var title := text(content, info["name"], 20)
		title.add_theme_font_override("font", StationUi.tracked(true, 1))
		title.custom_minimum_size.y = 34
		var art := StationUi.art(content, model, Vector2(0, 60))
		art.size_flags_vertical = Control.SIZE_EXPAND_FILL
		text(content, offer, 20, StationUi.AMBER).add_theme_font_override("font", StationUi.BOLD)
		cards[model] = card
	empty_catalog = text(rows, "No items in this category.", 14, FlightHud.MUTED)
	empty_catalog.size_flags_vertical = Control.SIZE_EXPAND_FILL


func build_product(parent: Node) -> void:
	product_rows = column(parent, 360, true)
	product_title = text(product_rows, "", 32)
	product_title.add_theme_font_override("font", StationUi.tracked(true, 2))
	summary = text(product_rows, "", 18, StationUi.MUTED)
	# The product sits beside its numbers and a comparison with what is fitted.
	var showcase := HBoxContainer.new()
	showcase.name = "Showcase"
	showcase.add_theme_constant_override("separation", 16)
	showcase.size_flags_vertical = Control.SIZE_EXPAND_FILL
	product_rows.add_child(showcase)
	product_art = StationUi.art(showcase, "laser", Vector2(150, 108))
	product_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var facts := VBoxContainer.new()
	facts.name = "Facts"
	facts.add_theme_constant_override("separation", 8)
	facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.alignment = BoxContainer.ALIGNMENT_CENTER
	showcase.add_child(facts)
	bonus = text(facts, "", 20)
	bonus.add_theme_font_override("font", StationUi.BOLD)
	# Make the fitting guidance available without hovering the title.
	fitting_note = text(product_rows, "", 17, StationUi.MUTED)
	var strip := StationUi.chamfer(StationUi.SURFACE.lightened(0.035), StationUi.LINE, 0, 6)
	strip.set_border_width_all(0)
	strip.border_width_left = 2
	strip.set_content_margin_all(6)
	strip.content_margin_left = 10
	fitting_note.add_theme_stylebox_override("normal", strip)
	compare_title = StationUi.heading(product_rows, "", 15, StationUi.AMBER)
	compare_grid = GridContainer.new()
	compare_grid.name = "Comparison"
	compare_grid.columns = 3
	compare_grid.add_theme_constant_override("h_separation", 14)
	compare_grid.add_theme_constant_override("v_separation", 3)
	product_rows.add_child(compare_grid)


func build_order(parent: Node) -> void:
	parent.add_child(HSeparator.new())
	purchase_controls = HBoxContainer.new()
	purchase_controls.add_theme_constant_override("separation", 6)
	parent.add_child(purchase_controls)
	purchase_quantity_label = text(purchase_controls, "Quantity", 16, StationUi.MUTED)
	purchase_quantity_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	purchase_quantity_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	purchase_decrease = quantity_button(purchase_controls, "-", func(): set_purchase_quantity(purchase_quantity - 1))
	purchase_decrease.tooltip_text = "Decrease purchase quantity by one"
	purchase_input = LineEdit.new()
	purchase_input.text = "1"
	purchase_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	purchase_input.add_theme_constant_override("minimum_character_width", 3)
	purchase_input.custom_minimum_size.x = 116
	purchase_input.max_length = 10
	purchase_input.select_all_on_focus = true
	purchase_input.tooltip_text = "Quantity to buy (1–%d)" % Equipment.MAX_PURCHASE_QUANTITY
	purchase_controls.add_child(purchase_input)
	purchase_input.text_changed.connect(edit_purchase_quantity)
	purchase_input.focus_exited.connect(func(): set_purchase_quantity(maxi(1, purchase_quantity)))
	purchase_increase = quantity_button(purchase_controls, "+", func(): set_purchase_quantity(purchase_quantity + 1))
	purchase_increase.tooltip_text = "Increase purchase quantity by one"
	for stepper: Button in [purchase_decrease, purchase_increase]:
		stepper.custom_minimum_size = Vector2(40, 36)
		stepper.add_theme_font_size_override("font_size", 22)
		stepper.add_theme_color_override("font_color", StationUi.AMBER)
		stepper.add_theme_color_override("font_disabled_color", StationUi.MUTED)
	price = text(parent, "", 30, StationUi.AMBER)
	price.add_theme_font_override("font", StationUi.BOLD)
	ownership = text(parent, "", 16, StationUi.MUTED)
	balance = text(parent, "", 18, StationUi.MUTED)
	availability = text(parent, "", 16, StationUi.MUTED)
	for model: String in catalog():
		var buy := button(parent, "BUY", func(): purchase(model))
		StationUi.primary(buy)
		buys[model] = buy


func layout() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(self, Vector2(1150, 690))
		return
	StationUi.centered(self, Vector2(1150, 690))



static func padded_rows(parent: Node, padding: int) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, padding)
	parent.add_child(margin)
	if not parent is Container:
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	margin.add_child(rows)
	return rows


static func column(parent: Node, minimum: float, expand: bool = false) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = minimum
	if expand:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", StationUi.chamfer(StationUi.CARD, StationUi.LINE, 0, 12))
	parent.add_child(panel)
	return padded_rows(panel, 10)


static func text(parent: Node, content: String, font_size: int = 14, color: Color = FlightHud.INK) -> Label:
	var result := Label.new()
	result.text = content
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(result)
	return result


static func button(parent: Node, content: String, action: Callable) -> Button:
	var result := Button.new()
	result.text = content
	result.custom_minimum_size.y = 32
	result.add_theme_font_size_override("font_size", 18)
	result.pressed.connect(action)
	parent.add_child(result)
	return result


static func credits_text(value: int) -> String:
	var digits := str(value)
	var result := ""
	for index in range(digits.length()):
		if index > 0 and (digits.length() - index) % 3 == 0:
			result += ","
		result += digits[index]
	return result


func models_in_category(id: String) -> Array[String]:
	var result: Array[String] = []
	if id == "ships":
		for model: String in ShipCatalog.MODELS:
			result.append(model)
		return result
	for model: String in Equipment.catalog_models():
		if id == "all" or id == Equipment.category(model) or (id == "generators" and Equipment.MODELS[model]["kind"] == "generator"):
			result.append(model)
	if id == "ammo":
		for kind: String in Ammunition.types():
			result.append(kind)
	return result


func select_category(id: String) -> void:
	category = id
	var models := models_in_category(id)
	for key: String in categories:
		categories[key].set_pressed_no_signal(key == id)
	for model: String in cards:
		cards[model].visible = model in models
	grid.visible = not models.is_empty()
	empty_catalog.visible = models.is_empty()
	select_model(selected_model if selected_model in models else (models[0] if not models.is_empty() else ""))


func select_model(model: String) -> void:
	if selected_model != model:
		purchase_quantity = 1
		purchase_input.text = "1"
	selected_model = model
	for key: String in cards:
		cards[key].set_pressed_no_signal(key == model)
	if is_visible_in_tree() and is_instance_valid(sector.main_menu):
		link_catalog_focus()
	var available := not model.is_empty()
	StationUi.show_art(product_art, model if available else "ship", false)
	# The equipment atlas has studio padding above and below each item.
	# Trim only the detail preview's region, leaving the catalog tiles intact.
	var preview := product_art.texture as AtlasTexture
	if preview != null:
		var padding := floorf(preview.region.size.y * 0.09)
		preview.region = preview.region.grow_individual(0, -padding, 0, -padding)
	product_title.text = catalog()[model]["name"] if available else "No selection"
	var is_ship := ShipCatalog.MODELS.has(model)
	if Ammunition.ROCKETS.has(model):
		description = "Dedicated Rook launcher ammunition. Reserve rounds by loading the equipped launcher." if Ammunition.ROCKETS[model]["launcher"] else "One homing rocket per shot. Independent of lasers; shared by owned ships."
		bonus.text = ammo_description(model)
		slot_hint = "Select in the flight ammo bar. 100 rockets per batch."
	elif Ammunition.types().has(model):
		description = "Each installed laser consumes one round per volley. Shared by your owned ships."
		bonus.text = "%dx laser damage\n%s" % [Ammunition.types()[model]["multiplier"], "Special reward ammunition" if model == "x4" else "100 shots per batch"]
		slot_hint = "Select with keys 1-4 or the flight ammo bar."
	elif is_ship:
		description = "An owned hull with its own fitting and cargo. Purchases do not switch your active ship."
		var entry := ShipCatalog.info(model)
		bonus.text = "%s hull\n%d m/s base cruise\n%d cargo units" % [credits_text(int(entry["hull"])), entry["speed"] * ShipCatalog.SPEED_SCALE, entry["cargo"]]
		slot_hint = "%d laser / %d shared generator / %s" % [entry["lasers"], entry["generators"], StationUi.count(int(entry["extras"]), "extra slot")]
	elif available:
		description = "A rocket launcher for dedicated Rook ammunition. Loads one rocket per second and fires all loaded rounds together." if Equipment.MODELS[model]["kind"] == "launcher" else DESCRIPTIONS[Equipment.category(model)]
		bonus.text = StationUi.bonus(model)
		slot_hint = "Laser slot. Bonuses stack per installed item." if Equipment.MODELS[model]["kind"] == "laser" else ("Launcher slot. Uses Rook ammunition." if Equipment.MODELS[model]["kind"] == "launcher" else "Generator slot. Shields and engines share these slots.")
		if Equipment.MODELS[model]["kind"] == "extra":
			slot_hint = "Extra slot. One per type; repair robots share one type."
			description = Equipment.MODELS[model]["description"]
	else:
		description = ""
		bonus.text = ""
		slot_hint = ""
	summary.text = description
	fitting_note.text = slot_hint
	fitting_note.visible = not slot_hint.is_empty()
	refresh()


## The role an item fills on a ship; items of one role compare with each other.
static func role(model: String) -> String:
	if not Equipment.MODELS.has(model):
		return ""
	var info: Dictionary = Equipment.MODELS[model]
	if info["kind"] == "generator":
		return "shield" if info["shield"] > 0.0 else "engine"
	return info["kind"] if info["kind"] in ["laser", "launcher"] else ""


## [label, value, unit] for each compared statistic of an item or hull.
static func stat_rows(model: String) -> Array:
	if ShipCatalog.MODELS.has(model):
		var entry := ShipCatalog.info(model)
		return [["Hull", float(entry["hull"]), ""], ["Cruise", entry["speed"] * ShipCatalog.SPEED_SCALE, " m/s"], ["Cargo", float(entry["cargo"]), ""],
			["Laser slots", float(entry["lasers"]), ""], ["Generator slots", float(entry["generators"]), ""], ["Extra slots", float(entry["extras"]), ""]]
	var info: Dictionary = Equipment.MODELS.get(model, {})
	match role(model):
		"laser":
			return [["Damage / shot", info["damage"], ""], ["Alien damage", info.get("npc_bonus", 0.0) * 100.0, "%"]]
		"shield":
			return [["Shield", info["shield"], ""], ["Absorption", info["absorption"] * 100.0, "%"], ["Regeneration", info.get("regen_bonus", 0.0) * 100.0, "%"]]
		"engine":
			return [["Speed", info["speed"], " m/s"]]
		"launcher":
			return [["Rockets / volley", float(info["capacity"]), ""]]
	return []


## Compares the selection with the active ship, or with its weakest fitted item
## of the same role (the one an upgrade would replace). Empty when there is
## nothing meaningful to compare, such as ammunition, extras or the active hull.
func comparison(model: String) -> Dictionary:
	var inventory := StationUi.inventory(sector)
	var proposed := stat_rows(model)
	if proposed.is_empty() or inventory.is_empty() or not inventory.get("ships", {}).has(inventory.get("active_ship", "")):
		return {}
	var against := ""
	var current: Array = []
	if ShipCatalog.MODELS.has(model):
		against = ShipCatalog.canonical(inventory["ships"][inventory["active_ship"]])
		if against == model:
			return {}
		current = stat_rows(against)
	else:
		for item: Dictionary in inventory.get("items", {}).values():
			var fitted: String = item["model"]
			if item["ship"] == inventory["active_ship"] and role(fitted) == role(model) and (against.is_empty() or stat_rows(fitted)[0][1] < stat_rows(against)[0][1]):
				against = fitted
		current = stat_rows(against) if not against.is_empty() else []
	var rows: Array = []
	for index in proposed.size():
		var now: float = current[index][1] if not current.is_empty() else 0.0
		# Rows where neither side has the statistic would only add noise.
		if is_zero_approx(now) and is_zero_approx(proposed[index][1]) and index > 0:
			continue
		rows.append([proposed[index][0], now, proposed[index][1], proposed[index][2]])
	var fitted_name: String = "" if against.is_empty() else (ShipCatalog.info(against)["name"] if ShipCatalog.MODELS.has(against) else Equipment.MODELS[against]["name"])
	return {"title": ("VS ACTIVE  /  " if ShipCatalog.MODELS.has(model) else "VS EQUIPPED  /  ") + (fitted_name.to_upper() if not fitted_name.is_empty() else "NONE FITTED"), "fitted": not fitted_name.is_empty(), "rows": rows}


static func stat_text(value: float, unit: String) -> String:
	var whole := absf(value - roundf(value)) < 0.005
	return (credits_text(roundi(value)) if whole else ("%.2f" % value).rstrip("0").rstrip(".")) + unit


func update_comparison() -> void:
	var inventory := StationUi.inventory(sector)
	var key := "%s|%s|%s|%s" % [selected_model, inventory.get("revision", 0), inventory.get("active_ship", ""), inventory.get("items", {}).size()]
	if key == compared:
		return
	compared = key
	for child in compare_grid.get_children():
		compare_grid.remove_child(child)
		child.queue_free()
	var result := comparison(selected_model)
	compare_title.visible = not result.is_empty()
	compare_grid.visible = not result.is_empty()
	if result.is_empty():
		return
	compare_title.text = result["title"]
	for caption: String in ["", "FITTED" if not ShipCatalog.MODELS.has(selected_model) else "ACTIVE", "THIS ITEM" if not ShipCatalog.MODELS.has(selected_model) else "THIS HULL"]:
		var head := StationUi.heading(compare_grid, caption, 14, StationUi.MUTED)
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for row: Array in result["rows"]:
		text(compare_grid, row[0], 17, StationUi.MUTED).autowrap_mode = TextServer.AUTOWRAP_OFF
		var now := text(compare_grid, stat_text(row[1], row[3]) if result["fitted"] else "-", 17, FlightHud.INK)
		now.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		now.autowrap_mode = TextServer.AUTOWRAP_OFF
		var delta: float = row[2] - row[1]
		var change := "" if is_zero_approx(delta) else "  %s%s" % ["+" if delta > 0 else "-", stat_text(absf(delta), row[3])]
		var value := text(compare_grid, stat_text(row[2], row[3]) + change, 18, FlightHud.GREEN if delta > 0.0 else (FlightHud.RED if delta < 0.0 else FlightHud.INK))
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.add_theme_font_override("font", StationUi.BOLD)
		value.autowrap_mode = TextServer.AUTOWRAP_OFF


func purchase(model: String) -> void:
	if not purchase_blocker(model).is_empty():
		return
	var is_ship := ShipCatalog.MODELS.has(model)
	var action := "buy_ammo" if Ammunition.types().has(model) else ("buy_ship" if is_ship else "buy")
	sector.session.combat.request_station(action, model if is_ship else "%s:%d" % [model, purchase_quantity])
	refresh()


func set_purchase_quantity(amount: int) -> void:
	purchase_quantity = clampi(amount, 1, purchase_quantity_limit(selected_model))
	purchase_input.text = str(purchase_quantity)
	refresh()


func edit_purchase_quantity(value: String) -> void:
	# Empty or noninteger input stays editable, but cannot submit a purchase.
	if value.is_empty() or not value.is_valid_int():
		purchase_quantity = 0
		refresh()
	else:
		var caret := purchase_input.caret_column
		set_purchase_quantity(value.to_int())
		purchase_input.caret_column = mini(caret, purchase_input.text.length())


func purchase_total(model: String) -> int:
	return int(catalog()[model]["price"]) * (1 if ShipCatalog.MODELS.has(model) else purchase_quantity)


func purchase_quantity_limit(model: String) -> int:
	return Ammunition.MAX_PURCHASE_BATCHES if Ammunition.types().has(model) else Equipment.MAX_PURCHASE_QUANTITY


func supply_blocker(model: String) -> String:
	return Ammunition.purchase_blocker(model) if Ammunition.types().has(model) else ("" if ShipCatalog.MODELS.has(model) else Equipment.purchase_blocker(model))


func purchase_blocker(model: String) -> String:
	if model.is_empty():
		return "Select a product to preview it."
	if StationUi.offline_preview(sector):
		return StationUi.offline_blocker()
	var supply := supply_blocker(model)
	if not supply.is_empty():
		return supply
	if not sector.session.active or sector.session.combat.inventory.is_empty():
		return "Connect to a persistent server."
	if sector.session.combat.station_pending:
		return "Waiting for server..."
	var reason := sector.repair_blocker()
	if not reason.is_empty():
		return reason
	if ShipCatalog.MODELS.has(model) and not ShipCatalog.owned_id(sector.session.combat.inventory, model).is_empty():
		return "Already owned. Activate in Ship equipment."
	if not ShipCatalog.MODELS.has(model) and purchase_quantity < 1:
		return "Enter a whole quantity from 1 to %d." % purchase_quantity_limit(model)
	if Ammunition.types().has(model) and purchase_quantity * Ammunition.BATCH_SIZE > Ammunition.MAX_SHOTS - int(sector.player.ammo[model]):
		return "Ammunition limit reached."
	var shortfall := purchase_total(model) - sector.credits
	return "Need %s more CR" % credits_text(shortfall) if shortfall > 0 else ""


## The balance after an affordable purchase. A shortfall is shown once, by the
## red availability line ("Need N more CR"), so this stays empty then.
static func after_text(remaining: int) -> String:
	return "After: %s CR" % credits_text(remaining) if remaining >= 0 else ""


func select_cargo(cargo: bool) -> void:
	equipment_page.visible = not cargo
	cargo_page.visible = cargo
	page_title.text = "CARGO TRADE" if cargo else "SHOP"
	if not cargo:
		link_catalog_focus()


func link_catalog_focus() -> void:
	# Sidebar and catalog live on separate canvas layers. Right enters the
	# selected row at the next offer, leaving Enter to change the comparison.
	var sidebar: Button = sector.main_menu.navigation["shop"]
	var offers := models_in_category(category)
	var index := offers.find(selected_model)
	if index < 0:
		sidebar.focus_neighbor_right = sidebar.get_path_to(categories[category])
		return
	for i in offers.size():
		var card := cards[offers[i]]
		card.focus_neighbor_left = card.get_path_to(sidebar) if i % grid.columns == 0 else NodePath()
	if index % grid.columns == 0 and index + 1 < offers.size():
		index += 1
	sidebar.focus_neighbor_right = sidebar.get_path_to(cards[offers[index]])


func open() -> void:
	if not StationUi.can_open(sector):
		return
	if sector.main_menu.route_page("shop"):
		return
	sector.equipment_menu.hide()
	sector.session.menu.hide()
	sector.hud.contract_panel.hide()
	sector.set_paused(true)
	layout()
	show()
	refresh()


func close() -> void:
	hide()
	sector.set_paused(false)


func _process(_delta: float) -> void:
	if not visible:
		return
	if (not sector.session.active and not StationUi.offline_preview(sector)) or sector.session.menu.visible or StationUi.inventory(sector).is_empty():
		hide()
		return
	layout()
	refresh()


func refresh() -> void:
	var combat := sector.session.combat
	var blocked := StationUi.blocker(sector)
	var inventory := StationUi.inventory(sector)
	purchase_controls.visible = Equipment.MODELS.has(selected_model) or (Ammunition.types().has(selected_model) and selected_model != "x4")
	purchase_quantity_label.text = "Batches" if Ammunition.types().has(selected_model) else "Quantity"
	purchase_input.tooltip_text = "Batches of 100 rounds (1-10,000); up to 1,000,000 rounds per order" if Ammunition.types().has(selected_model) else "Quantity to buy (1-999)"
	var can_edit := purchase_controls.visible and supply_blocker(selected_model).is_empty() and not combat.station_pending
	purchase_input.editable = can_edit
	purchase_decrease.disabled = not can_edit or purchase_quantity <= 1
	purchase_increase.disabled = not can_edit or purchase_quantity >= purchase_quantity_limit(selected_model)
	if not selected_model.is_empty():
		var for_sale := supply_blocker(selected_model).is_empty()
		var caption := "Total: %s CR" if purchase_controls.visible and purchase_quantity > 1 else "%s CR"
		price.text = caption % credits_text(purchase_total(selected_model)) if for_sale else "Not for sale"
		price.tooltip_text = ("%s CR per 100 shots" if Ammunition.types().has(selected_model) else "%s CR per item") % credits_text(int(catalog()[selected_model]["price"])) if for_sale else ""
	else:
		price.text = ""
		price.tooltip_text = ""
	cargo_summary.text = "CARGO %d / %d units / %d CR" % [CargoResources.units(sector.cargo), sector.cargo_capacity, CargoResources.value(sector.cargo)]
	if last_cargo != sector.cargo:
		for resource: String in selected:
			var amount := int(sector.cargo.get(resource, 0))
			# Default new cargo to a full sale; preserve a pilot's smaller selection.
			set_quantity(resource, amount if not last_cargo.has(resource) or selected[resource] == int(last_cargo.get(resource, 0)) else selected[resource])
		last_cargo = sector.cargo.duplicate()
	for resource: String in sells:
		var info: Dictionary = CargoResources.TYPES[resource]
		var amount := int(sector.cargo.get(resource, 0))
		var proceeds := selected[resource] * int(info["price"])
		held[resource].text = "%d held" % amount
		totals[resource].text = "%d CR" % proceeds
		quantities[resource].editable = blocked.is_empty() and amount > 0
		decreases[resource].disabled = not blocked.is_empty() or selected[resource] == 0
		increases[resource].disabled = not blocked.is_empty() or selected[resource] >= amount
		sells[resource].disabled = not blocked.is_empty() or selected[resource] == 0 or proceeds > PilotStore.MAX_CREDITS - sector.credits
		sells[resource].tooltip_text = blocked if not blocked.is_empty() else ("Sale exceeds the credit limit." if proceeds > PilotStore.MAX_CREDITS - sector.credits else "Sell %d units of %s." % [selected[resource], info["name"]])
	var total := CargoResources.value(sector.cargo)
	sell_all.text = "Sell all cargo / +%d CR" % total
	sell_all.disabled = not blocked.is_empty() or total == 0 or total > PilotStore.MAX_CREDITS - sector.credits
	sell_all.tooltip_text = blocked if not blocked.is_empty() else ("Sale exceeds the credit limit." if total > PilotStore.MAX_CREDITS - sector.credits else "Sell every resource in the active ship.")
	test_credits_button.visible = combat.preview_tools_available
	test_credits_button.disabled = not blocked.is_empty() or sector.credits >= PilotStore.MAX_CREDITS
	for model: String in buys:
		var reason := purchase_blocker(model)
		buys[model].visible = model == selected_model
		buys[model].text = "BUY %s SHOTS" % credits_text(purchase_quantity * Ammunition.BATCH_SIZE) if Ammunition.types().has(model) and model != "x4" else "BUY"
		buys[model].disabled = not reason.is_empty()
		buys[model].tooltip_text = reason if not reason.is_empty() else "Buy %d × %s" % [1 if ShipCatalog.MODELS.has(model) else purchase_quantity, catalog()[model]["name"]]
	if selected_model.is_empty():
		ownership.text = ""
		balance.text = ""
		delivery = "Not available"
		availability.text = "Select a product to preview it."
		availability.add_theme_color_override("font_color", FlightHud.MUTED)
	elif Ammunition.types().has(selected_model):
		var for_sale := supply_blocker(selected_model).is_empty()
		ownership.text = "%s shots held / shared across ships" % credits_text(int(sector.player.ammo[selected_model]))
		delivery = "%s shots to ammunition inventory" % credits_text(purchase_quantity * Ammunition.BATCH_SIZE) if for_sale else "Future quests and special rewards"
		var remaining := sector.credits - purchase_total(selected_model)
		balance.text = after_text(remaining) if for_sale else ""
		var reason := purchase_blocker(selected_model)
		availability.text = reason if not reason.is_empty() else "Ready to purchase"
		availability.add_theme_color_override("font_color", FlightHud.RED if not reason.is_empty() else FlightHud.GREEN)
	elif ShipCatalog.MODELS.has(selected_model):
		var owned := ShipCatalog.owned_id(inventory, selected_model)
		ownership.text = "Not owned" if owned.is_empty() else ("Active ship" if owned == inventory.get("active_ship") else "Owned / available to activate")
		delivery = "Empty hull to hangar\nActivate and fit in Ship equipment."
		var remaining := sector.credits - ShipCatalog.price(selected_model)
		balance.text = "" if not owned.is_empty() else after_text(remaining)
		var reason := purchase_blocker(selected_model)
		availability.text = reason if not reason.is_empty() else "Ready to purchase"
		availability.add_theme_color_override("font_color", FlightHud.MUTED if not owned.is_empty() else (FlightHud.RED if not reason.is_empty() else FlightHud.GREEN))
	else:
		var for_sale := Equipment.purchase_blocker(selected_model).is_empty()
		delivery = ("1 item to storage" if purchase_quantity == 1 else "%d items to storage" % purchase_quantity) if for_sale else "Not available"
		var stored := 0
		var installed := 0
		for item: Dictionary in inventory.get("items", {}).values():
			if item["model"] == selected_model:
				if item["ship"].is_empty():
					stored += 1
				else:
					installed += 1
		ownership.text = "Owned %d   /   %d in storage   /   %d installed" % [stored + installed, stored, installed]
		var remaining := sector.credits - purchase_total(selected_model)
		balance.text = after_text(remaining) if for_sale else ""
		var reason := purchase_blocker(selected_model)
		availability.text = reason if not reason.is_empty() else "Ready to purchase"
		availability.add_theme_color_override("font_color", FlightHud.RED if not reason.is_empty() else FlightHud.GREEN)
	status.text = blocked if not blocked.is_empty() else combat.station_message
	status.visible = not status.text.is_empty() and (not StationUi.offline_preview(sector) or cargo_page.visible)
	availability.visible = not selected_model.is_empty() and not purchase_blocker(selected_model).is_empty()
	balance.visible = not balance.text.is_empty()
	product_title.tooltip_text = description + "\n" + slot_hint + "\n" + delivery
	update_comparison()
	product_title.mouse_filter = Control.MOUSE_FILTER_PASS
