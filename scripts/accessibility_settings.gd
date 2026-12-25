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


func _init(owner_menu: SettingsMenu, page_rows: VBoxContainer) -> void:
	menu = owner_menu
	var rows := menu.section(page_rows, "COLOR AND SYMBOLS")
	vision = choice(rows, "Color vision", AccessibilityOptions.VISION_LABELS, func(index: int):
		options().vision = index
		# Shapes help most here. They stay a separate choice below.
		if index != HudPalette.STANDARD:
			options().symbols = true
		apply())
	menu.label(rows, VISION_HELP, 14)
	symbols = menu.checkbox(rows, "Symbols beside colors", func(value: bool):
		options().symbols = value
		apply())
	menu.label(rows, SYMBOL_HELP, 14)
	rows = menu.section(page_rows, "RADIO AND MESSAGES")
	var sizes: Array[String] = []
	for step in AccessibilityOptions.TEXT_SCALES:
		sizes.append("%d%%" % roundi(step * 100.0))
	text_scale = choice(rows, "Text size", sizes, func(index: int):
		options().text_scale = AccessibilityOptions.TEXT_SCALES[index]
		apply())
	menu.label(rows, "Sizes story radio subtitles, notifications and the sector edge warning.", 14)
	solid_messages = menu.checkbox(rows, "Solid background", func(value: bool):
		options().solid_messages = value
		apply())
	menu.label(rows, "Puts an opaque panel behind radio subtitles and messages.", 14)
	rows = menu.section(page_rows, "MOTION")
	var row := HBoxContainer.new()
	rows.add_child(row)
	shake_label = menu.label(row, "")
	shake_label.custom_minimum_size.x = 300
	shake_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	shake = menu.volume_slider(row)
	shake.step = 5.0
	shake.accessibility_name = "Camera shake"
	shake.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shake.value_changed.connect(func(value: float):
		options().shake = value / 100.0
		apply())
	menu.label(rows, "Zero turns shake off. Low combat effects halve it, and Off removes it. HUD scale and Reduce motion are under Graphics.", 14)


func options() -> AccessibilityOptions:
	return menu.sector.settings.accessibility


func choice(rows: VBoxContainer, title: String, entries: Array[String], action: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	rows.add_child(row)
	var caption := menu.label(row, title)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var result := OptionButton.new()
	result.custom_minimum_size = Vector2(240, 36)
	result.accessibility_name = title
	for entry in entries:
		result.add_item(entry)
	row.add_child(result)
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
	shake_label.text = "Camera shake  /  %d%%" % roundi(shake.value)
