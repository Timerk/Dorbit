extends PanelContainer
## The strip under a map: what the highlighted contact or sector is, what it
## holds and the figures that decide whether to go there.

const FIGURES := 5
## Below this width there is room for two figures and a two-line note.
const WIDE := 900.0
var icon: Control
var kind := "gate"
var tint := Color.WHITE
var kicker: Label
var title: Label
var note: Label
var names: Array[Label] = []
var values: Array[Label] = []
var boxes: Array[Control] = []
var shown_figures: Array = []
## Space under the note that puts its last line on the title's baseline.
var lift := StyleBoxEmpty.new()


func build(parent: Node) -> void:
	add_theme_stylebox_override("panel", StationUi.chamfer(StationUi.CARD, StationUi.LINE, 0, 12))
	parent.add_child(self)
	resized.connect(refresh_figures)
	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 4)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	margin.add_child(row)
	icon = Control.new()
	icon.custom_minimum_size = Vector2(52, 52)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.draw.connect(draw_icon)
	row.add_child(icon)
	# The note ends on the title's baseline; a second line goes above it.
	var words := HBoxContainer.new()
	words.add_theme_constant_override("separation", 16)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(words)
	var names_column := VBoxContainer.new()
	names_column.add_theme_constant_override("separation", -3)
	names_column.size_flags_vertical = Control.SIZE_SHRINK_END
	words.add_child(names_column)
	kicker = StationUi.heading(names_column, "", 14, StationUi.AMBER)
	title = StationUi.text(names_column, "", 24, Color.WHITE)
	title.add_theme_font_override("font", StationUi.BOLD)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	note = StationUi.text(words, "", 16, FlightHud.LABEL)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.size_flags_vertical = Control.SIZE_SHRINK_END
	note.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	note.max_lines_visible = 2
	note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	note.add_theme_constant_override("line_spacing", -1)
	note.add_theme_stylebox_override("normal", lift)
	lift_note(24, 16)
	for index in FIGURES:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", -3)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(box)
		names.append(StationUi.heading(box, "", 14, StationUi.MUTED))
		values.append(StationUi.text(box, "", 22))
		values[index].autowrap_mode = TextServer.AUTOWRAP_OFF
		for label: Label in [names[index], values[index]]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		boxes.append(box)


func lift_note(large: int, small: int) -> void:
	lift.content_margin_bottom = StationUi.BOLD.get_descent(large) - StationUi.FONT.get_descent(small)
	# A trimmed label only asks for one line; keep room for both.
	note.custom_minimum_size.y = ceilf(StationUi.FONT.get_height(small) * 2.0 + lift.content_margin_bottom)


## `figures` holds [name, value] or [name, value, colour] entries, most
## important first; those a narrow strip has no room for are left out.
func present(role: String, color: Color, small: String, large: String, text: String, figures: Array, ink := StationUi.AMBER) -> void:
	if role != kind or color != tint:
		kind = role
		tint = color
		icon.queue_redraw()
	StationUi.set_text(kicker, small)
	if kicker.get_theme_color("font_color") != ink:
		kicker.add_theme_color_override("font_color", ink)
	StationUi.set_text(title, large)
	StationUi.set_text(note, text)
	note.tooltip_text = text
	shown_figures = figures
	refresh_figures()


func refresh_figures() -> void:
	var shown := mini(shown_figures.size(), FIGURES if size.x >= WIDE else 2)
	for index in FIGURES:
		boxes[index].visible = index < shown
		if index >= shown:
			continue
		var figure: Array = shown_figures[index]
		StationUi.set_text(names[index], figure[0])
		StationUi.set_text(values[index], figure[1])
		var tone: Color = figure[2] if figure.size() > 2 else FlightHud.INK
		if values[index].get_theme_color("font_color") != tone:
			values[index].add_theme_color_override("font_color", tone)


func resize_type(pixels: Callable) -> void:
	kicker.add_theme_font_size_override("font_size", pixels.call(14))
	title.add_theme_font_size_override("font_size", pixels.call(24))
	note.add_theme_font_size_override("font_size", pixels.call(16))
	lift_note(pixels.call(24), pixels.call(16))
	for index in FIGURES:
		names[index].add_theme_font_size_override("font_size", pixels.call(14))
		values[index].add_theme_font_size_override("font_size", pixels.call(22))


func draw_icon() -> void:
	var area := Rect2(Vector2.ZERO, icon.size)
	icon.draw_rect(area, Color(tint, 0.1))
	icon.draw_rect(area, Color(tint, 0.45), false, 1)
	HudPalette.symbol(icon, kind, area.get_center(), 11, tint)
