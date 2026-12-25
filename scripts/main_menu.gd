class_name MainMenu
extends Control
## Shared docked and flight menus. Transactions and launch remain server-authoritative.

const HEADER_HEIGHT := 78.0
const SIDEBAR_WIDTH := 220.0
const DESIGN_SIZE := Vector2(1440, 900)
const AMBER := Color("ff880b")
const INK := Color("e0e5ec")
const MUTED := Color("93a5b5")
const LINE := Color("34434b")
# Shared with StationUi, which gives them their symbol fallback.
const BOLD = StationUi.BOLD
const REGULAR = StationUi.FONT

var sector: Sector
var start_button: Button
var navigation: Dictionary[String, Button] = {}
var wallet: Label
var home: Control
var ship_art: ShipHangarPreview
var ship_title: Label
var notice: Label
var selected_page := "overview"
var last_model := ""
var canvas: Control
var header: Panel
var sidebar: Panel
var background: TextureRect
var brand: Label
var wallet_icon: TextureRect
var ship_status: Label
var ship_ready: Label
var ship_shadow: TextureRect
var ship_accent: ColorRect
var specifications: Panel
var stat_values: Dictionary[String, Label] = {}
var stat_cells: Array[Control] = []
var start_caption: Label
## Offline only: brings the AI wingman bot along when the pilot launches.
var wingman_toggle: Button
var wingman_caption: Label
var exit_buttons: Array[Button] = []
var resume_button: Button
var opening_page := false
var page_scrim: TextureRect
var hints: HBoxContainer
var hint_action: Label
var brand_slash: Label
var page_name: Label
var header_accent: ColorRect
var wallet_chip: Panel
var sidebar_rule: ColorRect
var rail_groups: Dictionary[String, Label] = {}
var research_pip: ColorRect
var shown_points := -1
var stat_dividers: Array[ColorRect] = []
var home_shade: TextureRect
var title_shade: TextureRect
var fitting_stats := Equipment.StatsCache.new()
## Front-end motion: effects layer, rail glow, page entrances and wallet count-up.
var fx: MenuFx
var rail_glow: Panel
var rail_y := -1.0
var rail_goal := -1.0
var rail_tween: Tween
var page_slide := 0.0
var shown_page := ""
var stagger_items: Array[Control] = []
var intro := 1.0
var wallet_ticker: Label
var shown_credits := 0.0
var credit_goal := -1
var credit_tween: Tween
var chip_tween: Tween
var was_pending := false
var pending_state := 0
var slide_tween: Tween
var intro_tween: Tween
var entered_panel: Control
var backdrop_material: ShaderMaterial
var vignette: TextureRect
var drift := Vector2.ZERO
var drift_time := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var backdrop := ColorRect.new()
	backdrop.color = Color("091015")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var menu_theme := Theme.new()
	menu_theme.default_font = REGULAR
	menu_theme.default_font_size = 18
	StationUi.tooltip(menu_theme)
	theme = menu_theme
	MenuMotion.reduced = sector.settings.reduce_motion
	StationUi.set_glass_motion(not MenuMotion.reduced)
	canvas = Control.new()
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	header = Panel.new()
	header.add_theme_stylebox_override("panel", edge(Color("0c1217"), "bottom"))
	canvas.add_child(header)
	brand = label(header, "DORBIT", 52, INK, true)
	brand.add_theme_font_override("font", StationUi.tracked(true, 4))
	brand_slash = label(header, "\\", 34, AMBER)
	# The header names the open page beside the brand.
	page_name = label(header, "", 22, INK, true)
	page_name.add_theme_font_override("font", StationUi.tracked(true, 3))
	header_accent = ColorRect.new()
	header_accent.color = AMBER
	header_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_accent)
	wallet_chip = Panel.new()
	var chip := StationUi.chamfer(Color("111a20"), LINE, 0, 10)
	chip.border_width_left = 3
	wallet_chip.add_theme_stylebox_override("panel", chip)
	wallet_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(wallet_chip)
	wallet_icon = icon(header, "wallet", AMBER)
	wallet = label(header, "", 26, AMBER, true)
	wallet.add_theme_font_override("font", StationUi.tracked(true, 1))
	wallet.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Rolls through intermediate balances while the wallet label holds the exact one.
	wallet_ticker = label(header, "", 26, AMBER, true)
	wallet_ticker.add_theme_font_override("font", StationUi.tracked(true, 1))
	wallet_ticker.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet_ticker.hide()
	sidebar = Panel.new()
	sidebar.add_theme_stylebox_override("panel", edge(Color("0a1014"), "right"))
	canvas.add_child(sidebar)
	var groups := {"overview": "SHIP", "refining": "INDUSTRY", "quests": "OPERATIONS", "settings": "SYSTEM"}
	for group: String in groups:
		var kicker := label(sidebar, groups[group], 14, MUTED, true)
		kicker.add_theme_font_override("font", StationUi.tracked(true, 3))
		rail_groups[group] = kicker
	# The open page's amber edge glow glides between rail entries.
	rail_glow = Panel.new()
	rail_glow.name = "RailGlow"
	rail_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail_glow.add_theme_stylebox_override("panel", rail_style("pressed"))
	sidebar.add_child(rail_glow)
	build_navigation()
	sidebar_rule = ColorRect.new()
	sidebar_rule.color = LINE
	sidebar_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar.add_child(sidebar_rule)
	resume_button = rail_button("Resume flight", "quit", func(): sector.set_paused(false))
	resume_button.add_theme_font_size_override("font_size", 14)
	resume_button.add_theme_constant_override("icon_max_width", 16)
	resume_button.add_theme_constant_override("h_separation", 12)
	# Resuming is the main action in flight, so it reads as an amber outline.
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var lit := state != "normal"
		var outline := StationUi.chamfer(Color(AMBER, 0.16 if lit else 0.07), AMBER if lit else Color(AMBER, 0.6), 0, 8)
		outline.content_margin_left = 16
		resume_button.add_theme_stylebox_override(state, outline)
	resume_button.add_theme_color_override("font_color", AMBER)
	resume_button.add_theme_color_override("icon_normal_color", AMBER)
	exit_buttons.append(rail_button("Disconnect", "disconnect", func(): sector.session.disconnect_session("Disconnected. You can connect again when ready.")))
	exit_buttons.append(rail_button("Quit to desktop", "quit", func(): get_tree().quit()))
	for button in exit_buttons:
		# A page can neither disconnect from a server nor quit to a desktop.
		button.visible = not Sector.browser
		button.add_theme_font_size_override("font_size", 14)
		button.add_theme_constant_override("icon_max_width", 16)
		button.add_theme_constant_override("h_separation", 12)
		button.add_theme_color_override("font_color", MUTED)
		for state: String in ["normal", "hover", "disabled", "focus"]:
			var compact := button.get_theme_stylebox(state).duplicate() as StyleBox
			compact.content_margin_left = 16
			button.add_theme_stylebox_override(state, compact)
	build_home()
	fx = MenuFx.new()
	fx.name = "MenuFx"
	fx.sector = sector
	sector.add_child(fx)
	# Every time the console opens, its page plays its entrance again.
	visibility_changed.connect(func(): shown_page = "")
	hide()
	# Only a desktop window's own game plays the boot screen; the browser page
	# shows its own loading screen, and tests drive sectors in sub-viewports.
	if not Sector.browser and sector.get_viewport() == sector.get_tree().root:
		fx.boot.completed.connect(func(): shown_page = "")
		fx.boot.start()


func surface(background_color: Color, border: Color = LINE) -> StyleBoxFlat:
	var value := StationUi.style(background_color, border)
	value.set_corner_radius_all(2)
	return value


func edge(background_color: Color, side: String) -> StyleBoxFlat:
	# Shell panels meet the hangar view with a single hairline.
	var value := StationUi.style(background_color, LINE)
	value.set_corner_radius_all(0)
	value.set_border_width_all(0)
	value.set("border_width_" + side, 1)
	return value


func shade(parent: Node, from: Vector2, to: Vector2, strength: float) -> TextureRect:
	# Gradients keep overlaid text readable against the bright hangar art.
	var value := TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.027, 0.043, 0.055, 0))
	gradient.set_color(1, Color(0.027, 0.043, 0.055, strength))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = from
	texture.fill_to = to
	value.texture = texture
	value.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(value)
	return value


func label(parent: Node, text: String, font_size: int, color: Color = INK, bold: bool = false) -> Label:
	var value := Label.new()
	value.text = text
	value.add_theme_font_size_override("font_size", font_size)
	value.add_theme_color_override("font_color", color)
	if bold:
		value.add_theme_font_override("font", BOLD)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(value)
	return value


func icon(parent: Node, name: String, color: Color = INK) -> TextureRect:
	var value := TextureRect.new()
	value.texture = load("res://assets/ui/menu/%s.svg" % name)
	value.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	value.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	value.modulate = color
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(value)
	return value


func rail_style(state: String) -> StyleBox:
	var key := "rail:" + state
	if StationUi.cached.has(key):
		return StationUi.cached[key]
	var value: StyleBox
	if state == "pressed":
		# The open page glows from an amber edge, fading toward the hangar view.
		var glow := Gradient.new()
		glow.offsets = PackedFloat32Array([0.0, 0.016, 0.02, 1.0])
		glow.colors = PackedColorArray([AMBER, AMBER, Color(AMBER, 0.24), Color(AMBER, 0.02)])
		var texture := GradientTexture2D.new()
		texture.gradient = glow
		texture.width = 256
		texture.height = 4
		var fill := StyleBoxTexture.new()
		fill.texture = texture
		value = fill
	else:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color(1, 1, 1, 0.04) if state == "hover" else Color.TRANSPARENT
		flat.border_color = Color(AMBER, 0.45) if state == "hover" else Color("172229")
		flat.border_width_left = 3 if state == "hover" else 0
		flat.border_width_bottom = 1
		value = flat
	value.content_margin_left = 34
	StationUi.cached[key] = value
	return value


func rail_button(text: String, icon_name: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text.to_upper()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.icon = load("res://assets/ui/menu/%s.svg" % icon_name)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 26)
	button.add_theme_constant_override("h_separation", 22)
	button.add_theme_font_override("font", StationUi.tracked(true, 1))
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", Color("b4c1cc"))
	for state: String in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color("4f5f6b"))
	button.add_theme_color_override("icon_normal_color", MUTED)
	button.add_theme_color_override("icon_hover_color", INK)
	button.add_theme_color_override("icon_focus_color", INK)
	button.add_theme_color_override("icon_pressed_color", AMBER)
	button.add_theme_color_override("icon_hover_pressed_color", AMBER)
	button.add_theme_color_override("icon_disabled_color", Color("3d4b55"))
	for state: String in ["normal", "disabled"]:
		button.add_theme_stylebox_override(state, rail_style("normal"))
	button.add_theme_stylebox_override("hover", rail_style("hover"))
	# Follow the same cursor from the active page into the equipment grid.
	StationUi.inspection_cursor(button)
	for state: String in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, rail_style("pressed"))
	button.pressed.connect(action)
	sidebar.add_child(button)
	return button


func build_navigation() -> void:
	for entry: Array in [["overview", "OVERVIEW"], ["hangar", "HANGAR"], ["shop", "SHOP"], ["cargo", "CARGO TRADE"], ["refining", "REFINING"], ["skylab", "FOUNDRY"], ["research", "RESEARCH"], ["quests", "QUESTS"], ["gates", "GALAXY GATES"], ["settings", "SETTINGS"], ["connection", "CONNECTION"]]:
		var page: String = entry[0]
		# The browser build only plays offline and cannot reach a server.
		if page == "connection" and Sector.browser:
			continue
		var button := rail_button(entry[1], page, func(): select_page(page))
		button.toggle_mode = true
		# Page entries leave their highlight to the shared, gliding rail glow.
		button.add_theme_stylebox_override("pressed", rail_style("selected"))
		button.add_theme_stylebox_override("hover_pressed", rail_style("hover"))
		navigation[page] = button
	research_pip = ColorRect.new()
	research_pip.hide()
	research_pip.color = AMBER
	research_pip.size = Vector2(6, 6)
	research_pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	navigation.research.add_child(research_pip)


func build_home() -> void:
	home = Control.new()
	home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(home)
	background = TextureRect.new()
	background.texture = preload("res://assets/ui/menu/hangar-background.png")
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_material = ShaderMaterial.new()
	backdrop_material.shader = preload("res://shaders/menu_backdrop.gdshader")
	background.material = backdrop_material
	canvas.add_child(background)
	canvas.move_child(background, 0)
	# A soft edge vignette; the centre and the lit bays keep full exposure.
	vignette = TextureRect.new()
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	falloff.colors = PackedColorArray([Color(0.02, 0.03, 0.04, 0.0), Color(0.02, 0.03, 0.04, 0.0), Color(0.02, 0.03, 0.04, 0.34)])
	var falloff_texture := GradientTexture2D.new()
	falloff_texture.gradient = falloff
	falloff_texture.fill = GradientTexture2D.FILL_RADIAL
	falloff_texture.fill_from = Vector2(0.5, 0.45)
	falloff_texture.fill_to = Vector2(1.05, 1.05)
	vignette.texture = falloff_texture
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(vignette)
	canvas.move_child(vignette, 1)
	# Pages dim the hangar so dense station data stays readable.
	page_scrim = TextureRect.new()
	var dim := Gradient.new()
	dim.set_color(0, Color(0.027, 0.043, 0.055, 0.93))
	dim.set_color(1, Color(0.027, 0.043, 0.055, 0.8))
	var dim_texture := GradientTexture2D.new()
	dim_texture.gradient = dim
	dim_texture.fill_to = Vector2(1, 0)
	page_scrim.texture = dim_texture
	page_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	page_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(page_scrim)
	canvas.move_child(page_scrim, 1)
	hints = HBoxContainer.new()
	hints.alignment = BoxContainer.ALIGNMENT_END
	hints.add_theme_constant_override("separation", 10)
	hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(hints)
	var keycap := PanelContainer.new()
	var cap := StationUi.chamfer(Color("111a20"), Color("4a5a64"), 0, 0)
	cap.border_width_bottom = 2
	cap.content_margin_left = 8
	cap.content_margin_right = 8
	cap.content_margin_top = 1
	cap.content_margin_bottom = 1
	keycap.add_theme_stylebox_override("panel", cap)
	keycap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints.add_child(keycap)
	label(keycap, "ESC", 14, INK, true)
	hint_action = label(hints, "BACK", 15, MUTED, true)
	hint_action.add_theme_font_override("font", StationUi.tracked(true, 2))
	home_shade = shade(home, Vector2(0, 0.45), Vector2(0, 1), 0.9)
	title_shade = shade(home, Vector2(0.5, 0), Vector2(0, 0), 0.75)
	ship_shadow = TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0, 0, 0, 0.65))
	gradient.set_color(1, Color(0, 0, 0, 0))
	var shadow := GradientTexture2D.new()
	shadow.gradient = gradient
	shadow.fill = GradientTexture2D.FILL_RADIAL
	shadow.fill_from = Vector2(0.5, 0.5)
	shadow.fill_to = Vector2(0.5, 1)
	ship_shadow.texture = shadow
	ship_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ship_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.add_child(ship_shadow)
	ship_art = ShipHangarPreview.new()
	ship_art.hull_only = true
	ship_art.idle_orbit = true
	home.add_child(ship_art)
	ship_art.hide()
	ship_title = label(home, "SYNCING PILOT", 48, INK, true)
	ship_title.add_theme_font_override("font", StationUi.tracked(true, 4))
	ship_title.add_theme_constant_override("outline_size", 4)
	ship_title.add_theme_color_override("font_outline_color", Color("091016"))
	ship_status = label(home, "", 14, AMBER, true)
	ship_status.add_theme_font_override("font", StationUi.tracked(true, 4))
	ship_ready = label(home, "READY IN HANGAR", 14, Color("a7e277"), true)
	ship_ready.add_theme_font_override("font", StationUi.tracked(true, 2))
	var ready_chip := StyleBoxFlat.new()
	ready_chip.bg_color = Color(Color("a7e277"), 0.1)
	ready_chip.border_color = Color("a7e277")
	ready_chip.border_width_left = 3
	ready_chip.content_margin_left = 10
	ready_chip.content_margin_right = 10
	ready_chip.content_margin_top = 2
	ready_chip.content_margin_bottom = 2
	ship_ready.add_theme_stylebox_override("normal", ready_chip)
	ship_accent = ColorRect.new()
	ship_accent.color = AMBER
	ship_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.add_child(ship_accent)
	specifications = Panel.new()
	var card := StationUi.chamfer(Color(0.035, 0.055, 0.065, 0.94), LINE, 0, 16)
	card.shadow_color = Color(0, 0, 0, 0.35)
	card.shadow_size = 16
	specifications.add_theme_stylebox_override("panel", card)
	specifications.material = StationUi.glass()
	home.add_child(specifications)
	var specs_heading := label(specifications, "SHIP SPECIFICATIONS", 14, MUTED, true)
	specs_heading.add_theme_font_override("font", StationUi.tracked(true, 3))
	specs_heading.position = Vector2(18, 13)
	var seam := ColorRect.new()
	seam.color = LINE
	seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	specifications.add_child(seam)
	seam.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	seam.offset_left = 18
	seam.offset_right = -18
	seam.offset_top = 42
	seam.offset_bottom = 43
	var seam_accent := ColorRect.new()
	seam_accent.color = AMBER
	seam_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seam_accent.position = Vector2(18, 41)
	seam_accent.size = Vector2(56, 3)
	specifications.add_child(seam_accent)
	for entry: Array in [["hull", "Hull"], ["shield", "Shield"], ["damage", "Damage"], ["speed", "Cruise"], ["cargo", "Cargo"]]:
		if not stat_cells.is_empty():
			var divider := ColorRect.new()
			divider.color = Color(LINE, 0.7)
			divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
			specifications.add_child(divider)
			stat_dividers.append(divider)
		var cell := Control.new()
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		specifications.add_child(cell)
		stat_cells.append(cell)
		var artwork := icon(cell, entry[0], MUTED)
		artwork.position = Vector2(12, 18)
		artwork.size = Vector2(28, 28)
		var value := label(cell, "—", 22 if entry[0] == "cargo" else 24, INK, true)
		value.position = Vector2(50, 9)
		stat_values[entry[0]] = value
		var caption := label(cell, entry[1].to_upper(), 14, MUTED, true)
		caption.add_theme_font_override("font", StationUi.tracked(true, 2))
		caption.position = Vector2(50, 39)
	start_button = Button.new()
	start_button.text = "START  →"
	start_button.add_theme_font_override("font", StationUi.tracked(true, 6))
	start_button.add_theme_font_size_override("font_size", 52)
	start_button.add_theme_color_override("font_focus_color", Color("090e11"))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var fill: Color = {"normal": AMBER, "hover": Color("ffa32b"), "pressed": Color("e97600"), "hover_pressed": Color("e97600"), "disabled": Color("5a3f25")}[state]
		var style := StationUi.chamfer(fill, fill.lightened(0.15), 18, 18)
		style.content_margin_bottom = 26
		if state != "disabled":
			style.shadow_color = Color(AMBER, 0.45 if state == "hover" else 0.22)
			style.shadow_size = 24 if state == "hover" else 14
		start_button.add_theme_stylebox_override(state, style)
		start_button.add_theme_color_override("font_" + ("color" if state == "normal" else state + "_color"), Color("090e11"))
	start_button.add_theme_color_override("font_disabled_color", Color("ffe1a3"))
	var focus := StationUi.chamfer(Color.TRANSPARENT, Color("ffe1a3"), 18, 18)
	focus.set_border_width_all(2)
	start_button.add_theme_stylebox_override("focus", focus)
	start_button.pressed.connect(sector.session.launch)
	home.add_child(start_button)
	start_caption = label(start_button, "LAUNCH FROM OUTPOST 01", 14, Color("14120b"), true)
	start_caption.add_theme_font_override("font", StationUi.tracked(true, 3))
	start_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	build_wingman_toggle()
	notice = label(home, "", 16, Color("ffcf89"))
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_constant_override("outline_size", 4)
	notice.add_theme_color_override("font_outline_color", Color("091016"))


func hide_pages() -> void:
	sector.hud.navigation.close_overview(false)
	sector.shop.hide()
	sector.equipment_menu.hide()
	sector.resource_workshop.hide()
	sector.research_menu.hide()
	sector.hud.quests.hide()
	sector.settings_menu.dismiss()
	sector.gate_menu.hide()
	sector.skylab_menu.hide()
	home.hide()


func show_home() -> void:
	# Discard stale flight greetings when entering the console.
	if not visible:
		sector.toast_time = 0.0
	hide_pages()
	sector.session.menu.hide()
	selected_page = "overview"
	show()
	home.show()
	sector.set_paused(true)
	layout()
	if sector.preflight:
		start_button.grab_focus()
	else:
		resume_button.grab_focus()


func route_page(page: String) -> bool:
	# Page open methods also serve shortcuts; selection calls them once inside the shell.
	if opening_page or not (sector.preflight or visible or StationUi.offline_preview(sector) or (sector.session.active and not sector.session.combat.inventory.is_empty())):
		return false
	# F7 opens directly on the connection action. A rail click keeps rail focus.
	select_page(page, page != "connection")
	return true


func select_page(page: String, focus_rail: bool = true) -> void:
	if page == "overview":
		show_home()
		return
	var offline := StationUi.offline_preview(sector)
	if not offline and page in ["shop", "hangar", "cargo", "quests", "refining", "research"] and (not sector.session.received_snapshot or sector.session.combat.inventory.is_empty()):
		return
	if not offline and page in ["shop", "hangar", "cargo", "quests"]:
		var blocker := sector.repair_blocker()
		if not blocker.is_empty():
			sector.notify(blocker)
			fx.audio_cue("ui_error")
			show_home()
			return
	hide_pages()
	sector.session.menu.hide()
	show()
	sector.set_paused(true)
	layout()
	selected_page = page
	opening_page = true
	match page:
		"skylab": sector.skylab_menu.open()
		"shop", "cargo":
			sector.shop.open()
			sector.shop.select_cargo(page == "cargo")
		"hangar": sector.equipment_menu.open()
		"refining": sector.resource_workshop.open()
		"research": sector.research_menu.open()
		"quests": sector.hud.quests.toggle_contracts()
		"settings": sector.settings_menu.open()
		"connection": sector.session.open_menu()
		"gates": sector.gate_menu.open()
	opening_page = false
	if focus_rail and not home.visible and navigation.has(page):
		navigation[page].grab_focus()


func content_rect() -> Rect2:
	var factor := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	return Rect2(Vector2(SIDEBAR_WIDTH, HEADER_HEIGHT) * factor, size - Vector2(SIDEBAR_WIDTH, HEADER_HEIGHT) * factor)


func page_area() -> Rect2:
	# Pages fill the content area above the shared hint bar.
	var factor := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	var area := content_rect()
	return Rect2(area.position + Vector2(28, 18) * factor, area.size - Vector2(56, 70) * factor)


func fit_panel(panel: Control, _preferred: Vector2) -> void:
	StationUi.set_panel_style(panel, StationUi.shell_style())
	var factor := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	var area := page_area()
	var minimum := panel.get_combined_minimum_size()
	var scale_factor := minf(factor, minf(area.size.x / minimum.x, area.size.y / minimum.y))
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	panel.size = (area.size / scale_factor).max(minimum)
	# Quests lives on the flight HUD layer. Its user scale must not magnify
	# the console's page rectangle a second time.
	var to_panel := get_canvas_transform().get_scale() / panel.get_canvas_transform().get_scale()
	panel.scale = to_panel * scale_factor
	# Entering pages slide in from the right; modulation carries the fade.
	panel.position = to_panel * (area.position + Vector2(page_slide * factor, 0))


func build_wingman_toggle() -> void:
	wingman_toggle = Button.new()
	wingman_toggle.toggle_mode = true
	wingman_toggle.add_theme_font_override("font", StationUi.tracked(true, 3))
	wingman_toggle.add_theme_font_size_override("font_size", 18)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var on := state in ["pressed", "hover_pressed"]
		# A graphite card with a slate border; on, an amber edge marks the active wingman.
		var style := StationUi.chamfer(Color(0.035, 0.055, 0.065, 0.94), AMBER.darkened(0.3) if state.begins_with("hover") else LINE, 0, 12)
		if state == "focus":
			style.bg_color = Color.TRANSPARENT
			style.border_color = Color("ffe1a3")
		style.set_border_width_all(2 if state == "focus" else 1)
		if on:
			style.bg_color = Color(0.07, 0.07, 0.06, 0.94)
			style.border_width_left = 3
			style.border_color = AMBER if state == "hover_pressed" else Color(AMBER, 0.55)
		style.content_margin_bottom = 18
		wingman_toggle.add_theme_stylebox_override(state, style)
	for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
		wingman_toggle.add_theme_color_override(state, INK)
	for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
		wingman_toggle.add_theme_color_override(state, AMBER)
	wingman_toggle.tooltip_text = "An AI escort launches with you, holds formation and engages aliens near you.\nIt is a bot. Connect to a server to fly with other pilots."
	wingman_toggle.toggled.connect(set_wingman)
	home.add_child(wingman_toggle)
	wingman_caption = label(wingman_toggle, "AI ESCORT FLIES AT YOUR SIDE", 14, MUTED, true)
	wingman_caption.add_theme_font_override("font", StationUi.tracked(true, 2))
	wingman_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## Saves the switch; the wingman tells the offline server on its next frame.
func set_wingman(on: bool) -> void:
	sector.settings.offline_wingman = on
	sector.settings.save()


func layout() -> void:
	var factor := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	canvas.scale = Vector2.ONE * factor
	canvas.size = size / factor
	header.size = Vector2(canvas.size.x, HEADER_HEIGHT)
	brand.position = Vector2(40, 6)
	brand_slash.position = Vector2(brand.position.x + brand.get_minimum_size().x + 18, 17)
	page_name.position = Vector2(brand_slash.position.x + 34, 24)
	header_accent.position = Vector2(40, HEADER_HEIGHT - 3)
	header_accent.size = Vector2(brand.get_minimum_size().x, 3)
	var wallet_width := wallet.get_minimum_size().x
	wallet.position = Vector2(canvas.size.x - wallet_width - 40, 19)
	wallet.size = Vector2(wallet_width, 40)
	wallet_icon.position = Vector2(wallet.position.x - 30, 29)
	wallet_icon.size = Vector2(18, 18)
	wallet_chip.position = Vector2(wallet_icon.position.x - 18, 16)
	wallet_chip.size = Vector2(canvas.size.x - 20 - wallet_chip.position.x, HEADER_HEIGHT - 32)
	sidebar.position = Vector2(0, HEADER_HEIGHT)
	sidebar.size = Vector2(SIDEBAR_WIDTH, canvas.size.y - HEADER_HEIGHT)
	resume_button.visible = not sector.preflight
	# The browser has no exit buttons, so the rail reclaims their two rows.
	var exit_space := 0.0 if Sector.browser else 64.0
	resume_button.position = Vector2(18, sidebar.size.y - 60 - exit_space)
	sidebar_rule.position = Vector2(18, sidebar.size.y - (70 if resume_button.visible else 38) - exit_space)
	sidebar_rule.size = Vector2(SIDEBAR_WIDTH - 36, 1)
	resume_button.size = Vector2(SIDEBAR_WIDTH - 36, 32)
	var group_height := 32.0
	var row_height := (sidebar_rule.position.y - group_height * rail_groups.size() - 12) / navigation.size()
	var top := 0.0
	for page: String in navigation:
		if rail_groups.has(page):
			rail_groups[page].position = Vector2(34, top + 8)
			top += group_height
		navigation[page].position = Vector2(1, top)
		navigation[page].size = Vector2(SIDEBAR_WIDTH - 2, row_height)
		top += row_height
	research_pip.position = Vector2(SIDEBAR_WIDTH - 26, row_height * 0.5 - 3)
	for i in exit_buttons.size():
		var button := exit_buttons[i]
		button.position = Vector2(18, sidebar.size.y - 92 + i * 32)
		button.size = Vector2(SIDEBAR_WIDTH - 36, 32)
	home.position = Vector2(SIDEBAR_WIDTH, HEADER_HEIGHT)
	# A subpixel inset avoids extending beyond the viewport after scaling.
	home.size = canvas.size - home.position - Vector2(0.1, 0.1)
	background.position = home.position
	background.size = home.size
	page_scrim.position = home.position
	page_scrim.size = home.size
	page_scrim.visible = selected_page != "overview"
	# Connection has a single opaque form. Leave the hangar visible beside it.
	page_scrim.self_modulate.a = 0.38 if selected_page == "connection" else 1.0
	hints.visible = page_scrim.visible and selected_page != "skylab"
	hints.position = Vector2(SIDEBAR_WIDTH + 28, canvas.size.y - 44)
	hints.size = Vector2(canvas.size.x - SIDEBAR_WIDTH - 56, 28)
	StationUi.set_text(hint_action, "BACK" if sector.preflight else "RESUME FLIGHT")
	var footer_y := home.size.y - 170
	ship_art.position = Vector2(home.size.x * 0.17, 140)
	ship_art.size = Vector2(home.size.x * 0.73, footer_y - 165)
	ship_shadow.position = Vector2(home.size.x * 0.24, footer_y - 115)
	ship_shadow.size = Vector2(home.size.x * 0.61, 100)
	home_shade.size = home.size
	title_shade.size = Vector2(home.size.x * 0.5, home.size.y)
	ship_title.position = Vector2(60 - 30 * (1.0 - intro), home.size.y * 0.25)
	ship_status.position = ship_title.position + Vector2(3, -18)
	ship_ready.position = ship_title.position + Vector2(3, 62)
	ship_accent.position = ship_title.position - Vector2(20, 14)
	ship_accent.size = Vector2(3, 104)
	var footer_width := home.size.x - 44
	var specs_width := footer_width * 0.68 - 12 if sector.preflight else footer_width
	specifications.position = Vector2(22, footer_y)
	specifications.size = Vector2(specs_width, 124)
	for i in stat_cells.size():
		var cell_width := (specs_width - 28) / stat_cells.size()
		stat_cells[i].position = Vector2(14 + i * cell_width, 51)
		stat_cells[i].size = Vector2(cell_width, 68)
		if i > 0:
			stat_dividers[i - 1].position = stat_cells[i].position + Vector2(-1, 14)
			stat_dividers[i - 1].size = Vector2(1, 40)
	start_button.position = Vector2(34 + specs_width, footer_y)
	start_button.size = Vector2(maxf(1, footer_width - specs_width - 12), 124)
	start_button.visible = sector.preflight
	start_caption.position = Vector2(0, 83)
	start_caption.size = Vector2(start_button.size.x, 26)
	wingman_toggle.visible = sector.preflight and sector.wingman != null and sector.wingman.available()
	wingman_toggle.position = start_button.position - Vector2(0, 66)
	wingman_toggle.size = Vector2(start_button.size.x, 56)
	wingman_caption.position = Vector2(0, 30)
	wingman_caption.size = Vector2(wingman_toggle.size.x, 18)
	notice.position = Vector2(24, home.size.y - 38)
	notice.size = Vector2(home.size.x - 48, 36)
	vignette.position = home.position
	vignette.size = home.size
	wallet_ticker.position = wallet.position
	wallet_ticker.size = wallet.size
	layout_rail()


func _process(delta: float) -> void:
	if not visible:
		return
	layout()
	if sector.shop.visible:
		selected_page = "cargo" if sector.shop.cargo_page.visible else "shop"
	elif sector.equipment_menu.visible:
		selected_page = "hangar"
	elif sector.resource_workshop.visible:
		selected_page = "refining"
	elif sector.research_menu.visible:
		selected_page = "research"
	elif sector.gate_menu.visible:
		selected_page = "gates"
	elif sector.hud.quests.visible:
		selected_page = "quests"
	elif sector.settings_menu.panel.visible:
		selected_page = "settings"
	elif sector.session.menu.visible:
		selected_page = "connection"
	elif sector.skylab_menu.visible:
		selected_page = "skylab"
	# Keyboard shortcuts and the existing panels' links also switch pages.
	if selected_page != "overview":
		home.hide()
	if selected_page != shown_page:
		play_entrance()
	update_drift(delta)
	var offline := StationUi.offline_preview(sector)
	var ready := offline or (sector.session.received_snapshot and not sector.session.combat.inventory.is_empty())
	exit_buttons[0].disabled = not sector.session.active
	# The offline pilot stays connected to its own server.
	exit_buttons[0].visible = not Sector.browser and not sector.session.local
	if wingman_toggle.visible:
		if wingman_toggle.button_pressed != sector.settings.offline_wingman:
			wingman_toggle.set_pressed_no_signal(sector.settings.offline_wingman)
		var caption := "AI WINGMAN: ON" if sector.settings.offline_wingman else "AI WINGMAN: OFF"
		if wingman_toggle.text != caption:
			wingman_toggle.text = caption
	start_button.disabled = not ready or not sector.player.alive or sector.session.combat.station_pending
	# An open tooltip keeps its original text until the pointer moves.
	var launch_caption := "SOLO ENCOUNTER" if offline else "LAUNCH FROM OUTPOST 01"
	if not sector.player.alive:
		launch_caption = "AWAITING RESCUE"
	elif start_button.disabled:
		launch_caption = "WAITING FOR SERVER"
	if start_caption.text != launch_caption:
		start_caption.text = launch_caption
		var ink := "font_disabled_color" if start_button.disabled else "font_color"
		start_caption.add_theme_color_override("font_color", start_button.get_theme_color(ink))
	start_button.tooltip_text = "Fly the starter ship without saving progress." if offline else ""
	start_button.accessibility_description = start_button.tooltip_text if offline and not start_button.disabled else launch_caption
	for page: String in navigation:
		if navigation[page].button_pressed != (selected_page == page):
			navigation[page].set_pressed_no_signal(selected_page == page)
		if page in ["shop", "hangar", "cargo", "quests", "refining", "research"]:
			navigation[page].disabled = not ready or (not offline and not sector.player.alive)
	update_wallet()
	watch_station()
	StationUi.set_text(page_name, "PREFLIGHT" if sector.preflight else "IN FLIGHT")
	var inventory := sector.session.combat.inventory
	var points := int(inventory.research.points) if ready and not offline and inventory.has("research") else 0
	if shown_points != points:
		shown_points = points
		research_pip.visible = points > 0
		navigation.research.tooltip_text = StationUi.count(points, "unspent research point") if points > 0 else ""
	StationUi.set_text(ship_status, ("OFFLINE PREVIEW" if offline else "ACTIVE SHIP") if ready and sector.player.alive else ("RESCUE IN %d s" % ceili(sector.player_respawn) if ready else ("LOADING PILOT" if sector.session.local else "WAITING FOR SERVER")))
	ship_ready.visible = ready and sector.player.alive
	StationUi.set_text(ship_ready, "READY IN HANGAR" if sector.preflight else str(SectorMaps.MAPS[sector.map_id].name).to_upper())
	StationUi.set_text(notice, sector.toast if sector.toast_time > 0 else sector.session.combat.station_message)
	notice.visible = not notice.text.is_empty()
	ship_art.visible = ready
	ship_shadow.visible = ready
	if ready:
		var data := StationUi.inventory(sector)
		var model: String = ShipCatalog.canonical(data["ships"][data["active_ship"]])
		if last_model != model:
			last_model = model
			ship_art.set_model(model)
			ship_title.text = ShipCatalog.info(model)["name"].to_upper()
		var stats := ResourceBoosts.stats(fitting_stats.get_stats(data), sector.player.resource_boosts)
		StationUi.set_text(stat_values["hull"], StationShop.credits_text(int(sector.player.hull)))
		StationUi.set_text(stat_values["shield"], StationShop.credits_text(int(stats["shield"])))
		StationUi.set_text(stat_values["damage"], preload("res://scripts/engineering_panel.gd").number(stats["damage"]))
		StationUi.set_text(stat_values["speed"], "%s m/s" % preload("res://scripts/engineering_panel.gd").number(stats["speed"]))
		StationUi.set_text(stat_values["cargo"], "%s / %s" % [UiKit.number(CargoResources.units(sector.cargo)), UiKit.number(sector.cargo_capacity)])
	for panel: Control in [sector.gate_menu, sector.shop, sector.equipment_menu, sector.resource_workshop, sector.research_menu, sector.hud.quests]:
		if panel.visible:
			fit_panel(panel, Vector2(1150, 690))


func layout_rail() -> void:
	var current := navigation.get(selected_page) as Button
	rail_glow.visible = current != null
	if current == null:
		return
	rail_glow.size = current.size
	if not is_equal_approx(rail_goal, current.position.y):
		var first := rail_y < 0.0
		rail_goal = current.position.y
		if rail_tween != null:
			rail_tween.kill()
		rail_tween = null if first else MenuMotion.tween(self)
		if rail_tween == null:
			rail_y = rail_goal
		else:
			# Glide into the active row without lighting unrelated pages on the way.
			var travel := current.size.y * 0.2
			rail_y = clampf(rail_y, rail_goal - travel, rail_goal + travel)
			rail_tween.tween_property(self, "rail_y", rail_goal, MenuMotion.RAIL_GLIDE)
	rail_glow.position = Vector2(current.position.x, rail_y)


## The panel that draws the given page, or null for Overview.
func page_node(page: String) -> Control:
	match page:
		"shop", "cargo": return sector.shop
		"hangar": return sector.equipment_menu
		"refining": return sector.resource_workshop
		"research": return sector.research_menu
		"quests": return sector.hud.quests
		"settings": return sector.settings_menu.panel
		"connection": return sector.session.menu
		"gates": return sector.gate_menu
		"skylab": return sector.skylab_menu
	return null


## Pages cross-fade and slide in with staggered cards; Overview brings in the
## ship title, specifications and Start in sequence. Input is never blocked:
## only modulation and a short slide change while controls stay clickable.
func play_entrance() -> void:
	var previous := shown_page
	shown_page = selected_page
	# The shop and cargo pages share one panel; switching between them is a tab change.
	if previous in ["shop", "cargo"] and selected_page in ["shop", "cargo"]:
		return
	if fx.boot.running:
		return
	# One tween per property group: a quick switch replaces the running entrance.
	slide_tween = MenuMotion.stop(slide_tween)
	intro_tween = MenuMotion.stop(intro_tween)
	page_slide = 0.0
	intro = 1.0
	var panel := page_node(selected_page)
	if entered_panel != null and is_instance_valid(entered_panel) and entered_panel != panel:
		MenuMotion.finish_fade(entered_panel)
	entered_panel = panel
	if panel != null:
		MenuMotion.fade_in(panel, MenuMotion.PAGE_FADE, 0.0, MenuMotion.PAGE_ALPHA)
		slide_tween = MenuMotion.tween(self)
		if slide_tween != null:
			page_slide = MenuMotion.PAGE_SLIDE
			slide_tween.set_trans(Tween.TRANS_QUART)
			slide_tween.tween_property(self, "page_slide", 0.0, MenuMotion.PAGE_FADE + 0.06)
		# Settings and Connection do their own layout before the shell processes.
		# Apply this entrance's offset on the first frame, even on a rapid switch.
		if panel == sector.settings_menu.panel or panel == sector.session.menu:
			fit_panel(panel, panel.size)
		MenuMotion.stagger(panel, stagger_items)
	else:
		MenuMotion.settle(stagger_items)
		var delay := 0.0
		for part: CanvasItem in home_parts():
			MenuMotion.fade_in(part, MenuMotion.CARD_FADE, delay, MenuMotion.CARD_ALPHA)
			delay += MenuMotion.CARD_STAGGER
		intro_tween = MenuMotion.tween(self)
		if intro_tween != null:
			intro = 0.0
			intro_tween.set_trans(Tween.TRANS_QUART)
			intro_tween.tween_property(self, "intro", 1.0, 0.26)
	fx.page_sweep(content_rect())


func home_parts() -> Array[CanvasItem]:
	return [ship_art, ship_shadow, ship_status, ship_title, ship_ready, ship_accent, specifications, start_button, wingman_toggle]


## Ends every running console animation in its final state. Reduce motion
## calls this so nothing keeps moving, or counting toward an old balance,
## after it is switched on.
func snap_motion() -> void:
	slide_tween = MenuMotion.stop(slide_tween)
	intro_tween = MenuMotion.stop(intro_tween)
	rail_tween = MenuMotion.stop(rail_tween)
	credit_tween = MenuMotion.stop(credit_tween)
	chip_tween = MenuMotion.stop(chip_tween)
	page_slide = 0.0
	intro = 1.0
	if rail_goal >= 0.0:
		rail_y = rail_goal
	shown_credits = maxf(credit_goal, 0)
	wallet_chip.self_modulate = Color.WHITE
	MenuMotion.settle(stagger_items)
	for part in home_parts():
		MenuMotion.finish_fade(part)
	if entered_panel != null and is_instance_valid(entered_panel):
		MenuMotion.finish_fade(entered_panel)
	update_wallet()
	if is_instance_valid(fx):
		fx.snap_motion()


## The header wallet always holds the exact balance; changes seen in the
## console roll through a ticker toward the latest balance and pulse the chip.
func update_wallet() -> void:
	var exact := StationShop.credits_text(sector.credits) + " CR"
	if wallet.text != exact:
		var previous := credit_goal
		credit_goal = sector.credits
		wallet.text = exact
		# A running count continues from where it is, toward the newest balance.
		var from := shown_credits if credit_tween != null and credit_tween.is_running() else float(previous)
		credit_tween = MenuMotion.stop(credit_tween)
		shown_credits = credit_goal
		if previous >= 0 and previous != credit_goal and is_visible_in_tree():
			credit_tween = MenuMotion.tween(self)
			if credit_tween != null:
				shown_credits = from
				credit_tween.tween_property(self, "shown_credits", float(credit_goal), MenuMotion.COUNT_UP)
			pulse_chip(Color(1.9, 1.35, 0.8) if credit_goal < previous else Color(1.0, 1.7, 1.0))
	var counting := credit_tween != null and credit_tween.is_running() and not MenuMotion.reduced
	wallet_ticker.visible = counting
	wallet.self_modulate.a = 0.0 if counting else 1.0
	if counting:
		StationUi.set_text(wallet_ticker, StationShop.credits_text(roundi(shown_credits)) + " CR")


func pulse_chip(color: Color) -> void:
	chip_tween = MenuMotion.stop(chip_tween)
	chip_tween = MenuMotion.tween(wallet_chip)
	if chip_tween == null:
		wallet_chip.self_modulate = Color.WHITE
		return
	wallet_chip.self_modulate = color
	chip_tween.tween_property(wallet_chip, "self_modulate", Color.WHITE, 0.7)


## Only the authority's purchase message plays a receipt. A wallet change
## during a pending request can come from an unrelated reward.
func watch_station() -> void:
	var combat := sector.session.combat
	var pending := combat.station_pending
	if pending and not was_pending:
		pending_state = station_state()
	elif was_pending and not pending and station_state() != pending_state:
		fx.pulse(1.2)
	was_pending = pending


## Revision, credits, cargo and ammunition: what a completed action changes.
func station_state() -> int:
	var combat := sector.session.combat
	return hash([combat.inventory.get("revision", -1), sector.credits, sector.cargo, sector.player.ammo])


## The hangar backdrop floats slowly and leans a little toward the pointer.
func update_drift(delta: float) -> void:
	var goal := Vector2.ZERO
	if not MenuMotion.reduced:
		drift_time += delta
		var pointer := get_viewport().get_mouse_position() / maxf(1.0, size.x) - Vector2(0.5, 0.5 * size.y / maxf(1.0, size.x))
		goal = Vector2(sin(drift_time * 0.11), sin(drift_time * 0.07 + 1.3)) * 0.004 + pointer.clamp(Vector2(-0.5, -0.5), Vector2(0.5, 0.5)) * -0.01
	var next := goal if MenuMotion.reduced else drift.lerp(goal, 1.0 - exp(-delta * 2.5))
	if not next.is_equal_approx(drift):
		drift = next
		backdrop_material.set_shader_parameter("drift", drift)
