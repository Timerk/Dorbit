class_name AccessibilityOptions
extends RefCounted
## Device-local accessibility choices, saved in their own section of the
## settings file. The defaults are the approved look. GameSettings owns one;
## it stays free of HUD classes because start-up loads settings first.

const SECTION := "accessibility"
const VISION_LABELS: Array[String] = ["Standard", "Red-green friendly", "Blue-yellow friendly"]
const TEXT_SCALES: Array[float] = [1.0, 1.2, 1.4, 1.6]

## Index into VISION_LABELS and HudPalette.PALETTES.
var vision: int = 0
## Draws a shape beside colour-coded markers, bars and alerts.
var symbols: bool = false
## Multiplies radio subtitles and HUD messages, on top of the HUD scale.
var text_scale: float = 1.0
var solid_messages: bool = false
## Multiplies camera shake, on top of what the effects quality allows.
var shake: float = 1.0


func load_from(config: ConfigFile) -> void:
	var value: Variant = config.get_value(SECTION, "vision", vision)
	if value is int and value >= 0 and value < VISION_LABELS.size():
		vision = value
	value = config.get_value(SECTION, "symbols", symbols)
	if value is bool:
		symbols = value
	value = config.get_value(SECTION, "text_scale", text_scale)
	if value is float and value in TEXT_SCALES:
		text_scale = value
	value = config.get_value(SECTION, "solid_messages", solid_messages)
	if value is bool:
		solid_messages = value
	value = config.get_value(SECTION, "shake", shake)
	if (value is float or value is int) and is_finite(float(value)):
		shake = clampf(float(value), 0.0, 1.0)


func save_to(config: ConfigFile) -> void:
	for key: String in ["vision", "symbols", "text_scale", "solid_messages", "shake"]:
		config.set_value(SECTION, key, get(key))
