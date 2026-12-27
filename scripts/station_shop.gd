class_name StationShop
extends PanelContainer
## Catalog selection is local. Purchases use the authoritative station request.

const Stage := preload("res://scripts/product_stage.gd")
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
var cargo_meter: Control
var cargo_units: Label
var cargo_value: Label
var stacks: Dictionary[String, Control] = {}
var last_capacity := -1
var offer_counts: Dictionary[String, Label] = {}
var offer_prices: Dictionary[String, Label] = {}
var offer_icons: Dictionary[String, TextureRect] = {}
var catalog_count: Label
var last_offers := ""
var offer_inventory: Dictionary = {}
var product_stage: Stage
var product_kind: Label
var product_rank: Label
var stock: Label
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
var open_hangar: Button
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
	page_title = StationUi.header(rows, "SHOP", "SHIP")
	var notes := StationUi.header_notes(page_title)
	status = StationUi.header_reply(notes)
	catalog_count = StationUi.heading(notes, "", 17, StationUi.MUTED)
	cargo_summary = StationUi.heading(notes, "", 18, StationUi.MUTED)
	cargo_summary.hide()
	for note: Label in [catalog_count, cargo_summary]:
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
	cargo_meter = Control.new()
	cargo_meter.custom_minimum_size.y = 8
	cargo_meter.draw.connect(draw_hold)
	cargo_page.add_child(cargo_meter)
	build_resource_cards()
	var sale := HBoxContainer.new()
	sale.add_theme_constant_override("separation", 24)
	cargo_page.add_child(sale)
	cargo_units = UiKit.section(sale, "All cargo")
	cargo_units.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cargo_value = UiKit.section(sale, "Total value")
	cargo_value.add_theme_color_override("font_color", StationUi.AMBER)
	cargo_value.add_theme_font_size_override("font_size", 20)
	cargo_value.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_all = StationUi.button(sale, "SELL ALL", func(): sector.session.combat.request_station("sell", "all"))
	StationUi.primary(sell_all)
	sell_all.custom_minimum_size.x = 384
	cargo_page.hide()
	test_credits_button = button(rows, "Preview: +100,000,000 CR", func(): sector.session.combat.request_station("test_credits", ""))
	test_credits_button.tooltip_text = "Adds 100,000,000 saved test credits on an authorized preview server."
	test_credits_button.hide()
	get_viewport().size_changed.connect(layout)
	layout()
	select_category("all")
	hide()


func draw_hold() -> void:
	var size_px := cargo_meter.size
	cargo_meter.draw_rect(Rect2(Vector2.ZERO, size_px), StationUi.LINE)
	var x := 0.0
	for key: String in CargoResources.TYPES:
		var width := size_px.x * float(sector.cargo.get(key, 0)) / maxi(1, sector.cargo_capacity)
		if width > 0:
			cargo_meter.draw_rect(Rect2(x, 0, maxf(1, width - 2), size_px.y), CargoResources.TYPES[key]["color"])
			x += width


func build_resource_cards() -> void:
	var resources := GridContainer.new()
	resources.columns = 4
	resources.add_theme_constant_override("h_separation", 12)
	resources.add_theme_constant_override("v_separation", 12)
	resources.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cargo_page.add_child(resources)
	for resource: String in CargoResources.TYPES:
		var info: Dictionary = CargoResources.TYPES[resource]
		var card := StationUi.card(resources)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var content := StationUi.rows(card, 16)
		stacks[resource] = content
		UiKit.section(content, info["name"], "%d CR / UNIT" % info["price"], info["color"])
		var body := HBoxContainer.new()
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.add_child(body)
		var stage := Stage.new(info["color"])
		stage.custom_minimum_size = Vector2(92, 82)
		body.add_child(stage)
		var image := TextureRect.new()
		image.texture = load("res://assets/ui/resources/%s.png" % resource)
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(image)
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var figures := VBoxContainer.new()
		figures.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_child(figures)
		held[resource] = StationUi.heading(figures, "", 34)
		held[resource].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		StationUi.heading(figures, "HELD", 15, StationUi.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var controls := HBoxContainer.new()
		content.add_child(controls)
		decreases[resource] = quantity_button(controls, "-", func(): set_quantity(resource, selected[resource] - 1))
		var input := LineEdit.new()
		input.text = "0"
		input.alignment = HORIZONTAL_ALIGNMENT_CENTER
		input.custom_minimum_size.x = 62
		input.add_theme_constant_override("minimum_character_width", 2)
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.max_length = 4
		input.select_all_on_focus = true
		input.tooltip_text = "Quantity of %s to sell" % info["name"]
		controls.add_child(input)
		quantities[resource] = input
		selected[resource] = 0
		input.text_changed.connect(func(value: String): edit_quantity(resource, value))
		input.focus_exited.connect(func(): input.text = str(selected[resource]))
		increases[resource] = quantity_button(controls, "+", func(): set_quantity(resource, selected[resource] + 1))
		var sale := HBoxContainer.new()
		content.add_child(sale)
		totals[resource] = StationUi.heading(sale, "", 18, StationUi.AMBER)
		totals[resource].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sells[resource] = StationUi.button(sale, "SELL", func(): sector.session.combat.request_station("sell", "%s:%d" % [resource, selected[resource]]))
		sells[resource].add_theme_font_override("font", StationUi.tracked())
		sells[resource].custom_minimum_size = Vector2(88, 36)


func quantity_button(parent: Node, caption: String, action: Callable) -> Button:
	var button := StationUi.button(parent, caption, action)
	button.custom_minimum_size = Vector2(40, 34)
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
	var rows := column(parent, 540)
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
	scroll.resized.connect(func():
		var height := maxf(202, floorf((scroll.size.y - 8) * 0.5))
		for card: Button in cards.values():
			card.custom_minimum_size.y = height)
	for model: String in catalog():
		var info: Dictionary = catalog()[model]
		var card := button(grid, "", func(): select_model(model))
		card.custom_minimum_size = Vector2(230, 202)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.toggle_mode = true
		StationUi.inspection_cursor(card)
		var is_ammo := Ammunition.types().has(model)
		var offer := "%s CR" % credits_text(info["price"]) if supply_blocker(model).is_empty() else "Gate reward"
		if ShipCatalog.MODELS.has(model) and info["price"] == 0:
			offer = "Free hull"
		if is_ammo and model != "x4":
			offer += " / 100 shots"
		card.tooltip_text = "%s / %s\n%s" % [info["name"], offer, ammo_description(model) if is_ammo else (StationUi.bonus(model) if Equipment.MODELS.has(model) else "%s hull" % credits_text(int(info["hull"])))]
		var content := padded_rows(card, 16)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_theme_constant_override("separation", 2)
		var heading := HBoxContainer.new()
		heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(heading)
		var title := text(heading, info["name"], 20)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.add_theme_font_override("font", StationUi.BOLD)
		var stage := Stage.new(accent(model))
		content.add_child(stage)
		var art := StationUi.art(stage, model, Vector2.ZERO)
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if ShipCatalog.MODELS.has(model):
			art.texture = Stage.hull(model, art.texture)
		var footer := HBoxContainer.new()
		footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# An owned hull drops its price but keeps the line, so the art stays put.
		footer.custom_minimum_size.y = 26
		content.add_child(footer)
		var wallet := TextureRect.new()
		wallet.texture = preload("res://assets/ui/menu/wallet.svg")
		wallet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wallet.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		wallet.custom_minimum_size.x = 16
		wallet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wallet.visible = info["price"] > 0
		footer.add_child(wallet)
		offer_icons[model] = wallet
		var cost := text(footer, offer, 18)
		cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cost.add_theme_font_override("font", StationUi.BOLD)
		offer_prices[model] = cost
		if ShipCatalog.MODELS.has(model):
			offer_counts[model] = UiKit.chip(heading, "", Color.WHITE)
			offer_counts[model].mouse_filter = Control.MOUSE_FILTER_IGNORE
		else:
			offer_counts[model] = text(heading if is_ammo else footer, "", 16, StationUi.MUTED)
			offer_counts[model].autowrap_mode = TextServer.AUTOWRAP_OFF
		cards[model] = card
	empty_catalog = text(rows, "No items in this category.", 14, FlightHud.MUTED)
	empty_catalog.size_flags_vertical = Control.SIZE_EXPAND_FILL


func accent(model: String) -> Color:
	var tier := StationUi.tier(model)
	if tier > 0:
		return StationUi.TIER_COLORS[tier - 1]
	if Equipment.MODELS.has(model):
		return StationUi.accent(model)
	return catalog().get(model, {}).get("color", Color("9bb9d3"))


func update_offers(inventory: Dictionary) -> void:
	var signature := "%s|%s|%s|%s|%s" % [sector.credits, inventory.get("revision", -1), inventory.get("active_ship", ""), sector.player.ammo, FlightHud.GREEN]
	if signature == last_offers and is_same(inventory, offer_inventory):
		return
	offer_inventory = inventory
	last_offers = signature
	var owned := {}
	var owned_hulls := 0
	for item: Dictionary in inventory.get("items", {}).values():
		var id: String = item["model"]
		owned[id] = int(owned.get(id, 0)) + 1
	for id: String in cards:
		var cost := offer_prices[id]
		var unavailable := not supply_blocker(id).is_empty()
		var short := int(catalog()[id]["price"]) > sector.credits
		var color := StationUi.MUTED if unavailable or short else StationUi.AMBER
		cost.add_theme_color_override("font_color", color)
		offer_icons[id].modulate = color
		var count := offer_counts[id]
		if ShipCatalog.MODELS.has(id):
			var ship := ShipCatalog.owned_id(inventory, id)
			count.visible = not ship.is_empty()
			count.text = "" if ship.is_empty() else ("ACTIVE" if ship == inventory.get("active_ship", "") else "OWNED")
			count.modulate = FlightHud.GREEN
			cost.visible = ship.is_empty()
			offer_icons[id].visible = ship.is_empty() and int(catalog()[id]["price"]) > 0
			if not ship.is_empty():
				owned_hulls += 1
		elif Equipment.MODELS.has(id):
			count.text = "%s owned" % UiKit.number(owned.get(id, 0))
		else:
			count.text = "%s held" % UiKit.number(sector.player.ammo.get(id, 0))
	catalog_count.text = "%d OF %d OWNED" % [owned_hulls, ShipCatalog.MODELS.size()]


func build_product(parent: Node) -> void:
	product_rows = column(parent, 440)
	product_stage = Stage.new(StationUi.MUTED)
	product_stage.name = "Showcase"
	# Let the stage absorb changes in comparison height before the shell
	# has to rescale its header and catalog.
	product_stage.custom_minimum_size.y = 172
	product_rows.add_child(product_stage)
	product_art = StationUi.art(product_stage, "laser", Vector2.ZERO)
	product_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	product_art.offset_bottom = -4
	# Keep the stage full height behind the name and state, clear of the render.
	var heading := VBoxContainer.new()
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	product_stage.add_child(heading)
	heading.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	heading.add_child(chips)
	product_kind = UiKit.chip(chips, "")
	product_rank = UiKit.chip(chips, "")
	product_title = text(heading, "", 30)
	product_title.add_theme_font_override("font", StationUi.BOLD)
	stock = UiKit.chip(heading, "", Color.WHITE)
	ownership = text(heading, "", 16, StationUi.MUTED)
	bonus = text(product_rows, "", 19)
	bonus.add_theme_font_override("font", StationUi.BOLD)
	summary = text(product_rows, "", 17, StationUi.MUTED)
	fitting_note = text(product_rows, "", 16)
	compare_title = StationUi.heading(product_rows, "", 15, StationUi.AMBER)
	compare_grid = GridContainer.new()
	compare_grid.name = "Comparison"
	compare_grid.columns = 4
	compare_grid.add_theme_constant_override("h_separation", 14)
	compare_grid.add_theme_constant_override("v_separation", 1)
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
	var invoice := HBoxContainer.new()
	invoice.custom_minimum_size.y = StationUi.BOLD.get_height(28)
	parent.add_child(invoice)
	price = text(invoice, "", 28, StationUi.AMBER)
	price.autowrap_mode = TextServer.AUTOWRAP_OFF
	price.add_theme_font_override("font", StationUi.BOLD)
	balance = text(invoice, "", 18, StationUi.MUTED)
	balance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# The balance and a blocker replace each other on the price line, so running
	# out of credits or claiming a hull keeps the page still.
	availability = text(invoice, "", 17, StationUi.MUTED)
	availability.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	availability.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	availability.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	availability.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	open_hangar = StationUi.button(parent, "OPEN IN HANGAR", show_owned_ship)
	open_hangar.custom_minimum_size.y = 48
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


static func column(parent: Node, minimum: float) -> VBoxContainer:
	# A column groups offers. Let MenuMotion stagger each card inside it.
	var panel := PanelContainer.new()
	var frame := StationUi.chamfer(StationUi.CARD, StationUi.LINE, 0, 12)
	frame.set_content_margin_all(0)
	panel.add_theme_stylebox_override("panel", frame)
	panel.material = StationUi.glass()
	parent.add_child(panel)
	panel.custom_minimum_size.x = minimum
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return padded_rows(panel, 16)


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
	grid.get_parent().scroll_vertical = 0
	catalog_count.visible = id == "ships" and not cargo_page.visible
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
	if ShipCatalog.MODELS.has(model):
		product_art.texture = Stage.hull(model, product_art.texture)
	elif preview != null:
		var padding := floorf(preview.region.size.y * 0.09)
		preview.region = preview.region.grow_individual(0, -padding, 0, -padding)
	product_title.text = catalog()[model]["name"] if available else "No selection"
	var is_ship := ShipCatalog.MODELS.has(model)
	if Ammunition.ROCKETS.has(model):
		description = "Dedicated Rook launcher ammunition. Reserve rounds by loading the equipped launcher." if Ammunition.ROCKETS[model]["launcher"] else "One homing rocket per shot. Independent of lasers; shared by owned ships."
		bonus.text = ammo_description(model)
		slot_hint = "Select in the flight ammo bar. 100 rockets per batch."
	elif Ammunition.types().has(model):
		description = "Each installed laser consumes one round per volley."
		bonus.text = "%dx laser damage\n%s" % [Ammunition.types()[model]["multiplier"], "Special reward ammunition" if model == "x4" else "100 shots per batch"]
		slot_hint = "Select with keys 1-4 or the flight ammo bar."
	elif is_ship:
		description = "Each hull has its own fitting and cargo."
		var entry := ShipCatalog.info(model)
		bonus.text = "%s hull\n%d m/s base cruise\n%s cargo units" % [credits_text(int(entry["hull"])), entry["speed"] * ShipCatalog.SPEED_SCALE, UiKit.number(entry["cargo"])]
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
	product_stage.tint = accent(model)
	var extra: bool = Equipment.MODELS.get(model, {}).get("kind", "") == "extra"
	# Wide active hulls can otherwise touch the name and ownership chip.
	product_art.offset_left = 96 if is_ship else 152
	product_art.offset_top = 72 if extra else 0
	product_stage.art_offset = Vector2(product_art.offset_left, product_art.offset_top)
	var tier := StationUi.tier(model)
	product_rank.visible = tier > 0
	product_rank.text = "TIER %d" % tier
	product_rank.add_theme_color_override("font_color", product_stage.tint)
	product_kind.text = "BASE HULL" if is_ship else ("AMMO" if Ammunition.types().has(model) else role(model).to_upper())
	if product_kind.text.is_empty():
		product_kind.text = "EXTRA"
	summary.text = description
	fitting_note.text = slot_hint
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
	return {"title": ("BASE HULL VALUES  /  VS " if ShipCatalog.MODELS.has(model) else "VS EQUIPPED  /  ") + (fitted_name.to_upper() if not fitted_name.is_empty() else "NONE FITTED"), "fitted": not fitted_name.is_empty(), "rows": rows}


static func stat_text(value: float, unit: String) -> String:
	var whole := absf(value - roundf(value)) < 0.005
	return (credits_text(roundi(value)) if whole else ("%.2f" % value).rstrip("0").rstrip(".")) + unit


func update_comparison() -> void:
	var inventory := StationUi.inventory(sector)
	var key := "%s|%s|%s|%s" % [selected_model, inventory.get("revision", 0), inventory.get("active_ship", ""), inventory.get("items", {}).size()]
	if key == compared:
		return
	compared = key
	var result := comparison(selected_model)
	fitting_note.visible = not slot_hint.is_empty() and (result.is_empty() or not ShipCatalog.MODELS.has(selected_model))
	bonus.visible = result.is_empty() or role(selected_model) == "launcher"
	compare_title.visible = not result.is_empty()
	compare_grid.visible = not result.is_empty()
	if result.is_empty():
		return
	compare_title.text = result["title"]
	var hull := ShipCatalog.MODELS.has(selected_model)
	compare_row(0, ["", "ACTIVE" if hull else "FITTED", "THIS HULL" if hull else "THIS ITEM", "CHANGE"], StationUi.MUTED)
	var rows: Array = result["rows"]
	for index in rows.size():
		var row: Array = rows[index]
		var delta: float = row[2] - row[1]
		var change := "-" if is_zero_approx(delta) else ("+" if delta > 0 else "-") + stat_text(absf(delta), row[3])
		compare_row(index + 1, [row[0], stat_text(row[1], row[3]) if result["fitted"] else "-", stat_text(row[2], row[3]), change],
			FlightHud.GREEN if delta > 0.0 else (FlightHud.RED if delta < 0.0 else StationUi.MUTED))
	for index in compare_grid.get_child_count():
		(compare_grid.get_child(index) as Label).visible = index < (rows.size() + 1) * compare_grid.columns


## Fills one line of the comparison. Cells are kept and reused: replacing them
## after a purchase laid the whole pane out at a wrong height for a frame.
func compare_row(line: int, texts: Array, change_color: Color) -> void:
	for column_index in texts.size():
		var index := line * compare_grid.columns + column_index
		if index == compare_grid.get_child_count():
			var cell := Label.new()
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if line == 0:
				cell.add_theme_font_override("font", StationUi.tracked(true, 2))
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			elif column_index == 2:
				cell.add_theme_font_override("font", StationUi.BOLD)
			cell.add_theme_font_size_override("font_size", 14 if line == 0 else (17 if column_index < 2 else 18))
			if line == 0 or column_index > 0:
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			cell.add_theme_color_override("font_color", StationUi.MUTED if line == 0 or column_index == 0 else FlightHud.INK)
			compare_grid.add_child(cell)
		var label := compare_grid.get_child(index) as Label
		StationUi.set_text(label, texts[column_index])
		if column_index == 3 and label.get_theme_color("font_color") != change_color:
			label.add_theme_color_override("font_color", change_color)


func show_owned_ship() -> void:
	var id := ShipCatalog.owned_id(StationUi.inventory(sector), selected_model)
	if id.is_empty():
		return
	sector.main_menu.select_page("hangar")
	var hangar := sector.equipment_menu
	if not hangar.visible or not hangar.owned_ships.has(id):
		return
	if hangar.engineering.panel.visible:
		hangar.toggle_engineering()
	hangar.ship_choice.select(hangar.owned_ships.find(id))
	hangar.update_ship_preview()
	hangar.ship_choice.grab_focus()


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
	if model == "x4":
		return "Earn Pulse IV by winning Galaxy Gate encounters."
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
	if sector.session.combat.station_waiting():
		return StationUi.WAITING
	var reason := sector.menu_blocker()
	if not reason.is_empty():
		return reason
	if ShipCatalog.MODELS.has(model) and not ShipCatalog.owned_id(sector.session.combat.inventory, model).is_empty():
		return "Hull already owned."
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
	cargo_summary.visible = cargo
	catalog_count.visible = not cargo and category == "ships"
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
	sector.hud.quests.hide()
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
	update_offers(inventory)
	var reward_only := not selected_model.is_empty() and not supply_blocker(selected_model).is_empty()
	var extra: bool = Equipment.MODELS.get(selected_model, {}).get("kind", "") == "extra"
	purchase_controls.visible = not reward_only and not extra and (Equipment.MODELS.has(selected_model) or Ammunition.types().has(selected_model))
	purchase_quantity_label.text = "Batches" if Ammunition.types().has(selected_model) else "Quantity"
	purchase_input.tooltip_text = "Batches of 100 rounds (1-10,000); up to 1,000,000 rounds per order" if Ammunition.types().has(selected_model) else "Quantity to buy (1-999)"
	var can_edit := purchase_controls.visible and supply_blocker(selected_model).is_empty() and not combat.station_waiting()
	purchase_input.editable = can_edit
	purchase_decrease.disabled = not can_edit or purchase_quantity <= 1
	purchase_increase.disabled = not can_edit or purchase_quantity >= purchase_quantity_limit(selected_model)
	if not selected_model.is_empty():
		var for_sale := supply_blocker(selected_model).is_empty()
		var caption := "Total: %s CR" if purchase_controls.visible and purchase_quantity > 1 else "%s CR"
		price.text = caption % credits_text(purchase_total(selected_model)) if for_sale else "Not for sale"
		if ShipCatalog.MODELS.has(selected_model) and ShipCatalog.price(selected_model) == 0:
			price.text = "Free hull"
		price.tooltip_text = ("%s CR per 100 shots" if Ammunition.types().has(selected_model) else "%s CR per item") % credits_text(int(catalog()[selected_model]["price"])) if for_sale else ""
	else:
		price.text = ""
		price.tooltip_text = ""
	refresh_cargo(blocked)
	var ship_id := ShipCatalog.owned_id(inventory, selected_model) if ShipCatalog.MODELS.has(selected_model) else ""
	var owned_hull := not ship_id.is_empty()
	var active_hull: bool = owned_hull and ship_id == inventory.get("active_ship", "")
	open_hangar.visible = owned_hull and not active_hull
	var in_stock := false
	test_credits_button.visible = combat.preview_tools_available
	test_credits_button.disabled = not blocked.is_empty() or sector.credits >= PilotStore.MAX_CREDITS
	for model: String in buys:
		var reason := purchase_blocker(model)
		buys[model].visible = model == selected_model and not owned_hull and not reward_only
		buys[model].text = "BUY %s SHOTS" % credits_text(purchase_quantity * Ammunition.BATCH_SIZE) if Ammunition.types().has(model) and model != "x4" else "BUY"
		if ShipCatalog.MODELS.has(model) and ShipCatalog.price(model) == 0:
			buys[model].text = "CLAIM HULL"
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
		in_stock = sector.player.ammo.get(selected_model, 0) > 0
		ownership.text = "Shared across ships"
		delivery = "%s shots to ammunition inventory" % credits_text(purchase_quantity * Ammunition.BATCH_SIZE) if for_sale else supply_blocker(selected_model)
		var remaining := sector.credits - purchase_total(selected_model)
		balance.text = after_text(remaining) if for_sale else ""
		var reason := purchase_blocker(selected_model)
		availability.text = reason if not reason.is_empty() else "Ready to purchase"
		availability.add_theme_color_override("font_color", FlightHud.RED if not reason.is_empty() else FlightHud.GREEN)
	elif ShipCatalog.MODELS.has(selected_model):
		in_stock = owned_hull
		ownership.text = ""
		delivery = "" if owned_hull else "Empty hull to hangar\nActivate and fit it in the Hangar."
		var remaining := sector.credits - ShipCatalog.price(selected_model)
		balance.text = "" if owned_hull else after_text(remaining)
		var reason := purchase_blocker(selected_model)
		availability.text = reason if not reason.is_empty() else "Ready to purchase"
		availability.add_theme_color_override("font_color", FlightHud.MUTED if owned_hull else (FlightHud.RED if not reason.is_empty() else FlightHud.GREEN))
	else:
		var for_sale := Equipment.purchase_blocker(selected_model).is_empty()
		delivery = ("1 item to storage" if purchase_quantity == 1 else "%d items to storage" % purchase_quantity) if for_sale else supply_blocker(selected_model)
		var stored := 0
		var installed := 0
		for item: Dictionary in inventory.get("items", {}).values():
			if item["model"] == selected_model:
				if item["ship"].is_empty():
					stored += 1
				else:
					installed += 1
		in_stock = stored + installed > 0
		ownership.text = "%s in storage\n%s installed" % [UiKit.number(stored), UiKit.number(installed)]
		var remaining := sector.credits - purchase_total(selected_model)
		balance.text = after_text(remaining) if for_sale else ""
		var reason := purchase_blocker(selected_model)
		availability.text = reason if not reason.is_empty() else "Ready to purchase"
		availability.add_theme_color_override("font_color", FlightHud.RED if not reason.is_empty() else FlightHud.GREEN)
	var reply := blocked if not blocked.is_empty() else StationUi.message(sector)
	StationUi.set_text(status, reply if not StationUi.offline_preview(sector) or cargo_page.visible else "")
	availability.visible = not selected_model.is_empty() and not purchase_blocker(selected_model).is_empty()
	if owned_hull:
		availability.text = "Your active ship" if active_hull else "Ready in your Hangar"
	if reward_only:
		availability.text = supply_blocker(selected_model)
		availability.add_theme_color_override("font_color", StationUi.MUTED)
	# A label that wraps is laid out at zero width when it first appears, which
	# throws the pane out of place for a frame. Only the long blockers need it.
	availability.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if availability.text.length() > 50 else TextServer.AUTOWRAP_OFF
	balance.visible = not balance.text.is_empty()
	price.visible = not owned_hull and not reward_only
	if active_hull:
		stock.text = "ACTIVE SHIP"
	elif ShipCatalog.MODELS.has(selected_model) and not owned_hull:
		stock.text = "NOT OWNED"
	else:
		stock.text = offer_counts[selected_model].text.to_upper() if not selected_model.is_empty() else ""
	stock.modulate = FlightHud.GREEN if in_stock else StationUi.MUTED
	stock.visible = not stock.text.is_empty()
	ownership.visible = not ShipCatalog.MODELS.has(selected_model)
	product_title.tooltip_text = description + "\n" + bonus.text + "\n" + slot_hint + "\n" + delivery
	update_comparison()
	product_title.mouse_filter = Control.MOUSE_FILTER_PASS


func refresh_cargo(blocked: String) -> void:
	var total := CargoResources.value(sector.cargo)
	var units := CargoResources.units(sector.cargo)
	cargo_summary.text = "%s / %s UNITS    %s FREE" % [UiKit.number(units), UiKit.number(sector.cargo_capacity), UiKit.number(maxi(0, sector.cargo_capacity - units))]
	cargo_units.text = UiKit.number(units) + (" UNIT" if units == 1 else " UNITS")
	cargo_value.text = UiKit.credits(total)
	if last_cargo != sector.cargo or last_capacity != sector.cargo_capacity:
		last_capacity = sector.cargo_capacity
		cargo_meter.queue_redraw()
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
		held[resource].text = UiKit.number(amount)
		stacks[resource].modulate = Color.WHITE if amount > 0 else Color(0.625, 0.68, 0.73)
		totals[resource].text = UiKit.credits(proceeds)
		quantities[resource].editable = blocked.is_empty() and amount > 0
		decreases[resource].disabled = not blocked.is_empty() or selected[resource] == 0
		increases[resource].disabled = not blocked.is_empty() or selected[resource] >= amount
		sells[resource].disabled = not blocked.is_empty() or selected[resource] == 0 or proceeds > PilotStore.MAX_CREDITS - sector.credits
		sells[resource].tooltip_text = blocked if not blocked.is_empty() else ("Sale exceeds the credit limit." if proceeds > PilotStore.MAX_CREDITS - sector.credits else "Sell %d units of %s." % [selected[resource], info["name"]])
	sell_all.text = "SELL ALL" if total > 0 else "SELL ALL    /    HOLD EMPTY"
	if total > PilotStore.MAX_CREDITS - sector.credits:
		sell_all.text = "CREDIT LIMIT EXCEEDED"
	sell_all.disabled = not blocked.is_empty() or total == 0 or total > PilotStore.MAX_CREDITS - sector.credits
	sell_all.tooltip_text = blocked if not blocked.is_empty() else ("Sale exceeds the credit limit." if total > PilotStore.MAX_CREDITS - sector.credits else "Sell every resource in the active ship.")
