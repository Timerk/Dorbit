class_name AccessibilitySettings
extends RefCounted
## The Accessibility page in Settings. Changes apply and save at once.

const VISION_HELP := "Changes the colors of hostile, friendly, station and objective markers, the radar, and the shield and hull bars. Station pages follow at the next start."
const SYMBOL_HELP := "Adds the radar's shapes to markers, edge arrows and the sector map: a diamond for hostiles, a dot for pilots, a square for the station, a ring for gates and a hollow diamond for objectives. Also labels shield and hull with symbols and percentages, and marks urgent alerts."

var menu: SettingsMenu
var vision: OptionButton
var symbols: CheckButton
var text_scale: OptionButton
var solid_messages: CheckButton
var shake: HSlider
var shake_label: Label
var samples: Array[Control] = []


func _init(owner_menu: SettingsMenu, page_rows: VBoxContainer) -> void:
	menu = owner_menu
	var rows := menu.section(page_rows, "COLOR AND SYMBOLS")
	vision = choice(rows, "Color vision", AccessibilityOptions.VISION_LABELS,
		"Adjust markers, radar, shield and hull colors. Station pages update on restart.", func(index: int):
		options().vision = index
		# Shapes help most here. They stay a separate choice below.
		if index != HudPalette.STANDARD:
			options().symbols = true
		apply())
	vision.tooltip_text = VISION_HELP
	symbols = menu.checkbox(rows, "Symbols beside colors", func(value: bool):
		options().symbols = value
		apply(), "Add shapes to contacts and alerts, plus symbols and percentages to shield and hull bars.")
	symbols.tooltip_text = SYMBOL_HELP
	var legend := HBoxContainer.new()
	rows.add_child(legend)
	var roles := {"hostile": "Hostile", "friend": "Pilot", "base": "Outpost", "gate": "Gate", "goal": "Objective"}
	for role: String in roles:
		var sample := Control.new()
		sample.custom_minimum_size = Vector2(36, 36)
		sample.draw.connect(draw_sample.bind(sample, role))
		samples.append(sample)
		legend.add_child(sample)
		var caption := StationUi.text(legend, roles[role], 17)
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows = menu.section(page_rows, "RADIO AND MESSAGES")
	var sizes: Array[String] = []
	for step in AccessibilityOptions.TEXT_SCALES:
		sizes.append("%d%%" % roundi(step * 100.0))
	text_scale = choice(rows, "Text size", sizes, "Scale story radio subtitles, notifications and the sector edge warning.", func(index: int):
		options().text_scale = AccessibilityOptions.TEXT_SCALES[index]
		apply())
	solid_messages = menu.checkbox(rows, "Solid background", func(value: bool):
		options().solid_messages = value
		apply(), "Put an opaque panel behind radio subtitles and messages.")
	rows = menu.section(page_rows, "MOTION")
	shake = menu.slider_row(rows, "Camera shake", "Zero turns shake off. Low combat effects halve it, and Off removes it.")
	shake_label = menu.slider_values[shake]
	shake.step = 5.0
	shake.value_changed.connect(func(value: float):
		options().shake = value / 100.0
		apply())
	StationUi.text(rows, "HUD scale and Reduce motion are under Graphics.", 16, StationUi.MUTED)


func draw_sample(sample: Control, role: String) -> void:
	var color: Color = HudPalette.PALETTES[options().vision]["base" if role == "gate" else role]
	if role == "gate" and options().vision == HudPalette.STANDARD:
		color = SectorMaps.MAPS[1].color
	var center := sample.size * 0.5
	if options().symbols:
		HudPalette.symbol(sample, role, center, 10, color)
	else:
		sample.draw_rect(Rect2(center - Vector2(12, 6), Vector2(24, 12)), color)


func options() -> AccessibilityOptions:
	return menu.sector.settings.accessibility


func choice(rows: VBoxContainer, title: String, entries: Array[String], help: String, action: Callable) -> OptionButton:
	var result := OptionButton.new()
	for entry in entries:
		result.add_item(entry)
	menu.field(rows, title, result, help)
	result.item_selected.connect(action)
	return result


func apply() -> void:
	HudPalette.apply(options())
	# Contacts carry their colour, so the cached list must be rebuilt.
	menu.sector.hud.navigation.contact_cache_map = -1
	menu.sector.settings.save()
	sync()


func sync() -> void:
	vision.select(options().vision)
	symbols.set_pressed_no_signal(options().symbols)
	text_scale.select(AccessibilityOptions.TEXT_SCALES.find(options().text_scale))
	solid_messages.set_pressed_no_signal(options().solid_messages)
	shake.set_value_no_signal(options().shake * 100.0)
	shake_label.text = "%d%%" % roundi(shake.value)
	for sample in samples:
		sample.queue_redraw()
