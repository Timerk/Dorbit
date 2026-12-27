class_name UiKit
extends RefCounted
## Shared composition parts for menus and maps, built on StationUi's materials.
## docs/menu-design/composition.md explains where each part belongs.


static func number(value: int) -> String:
	return ("-" if value < 0 else "") + StationShop.credits_text(absi(value))


static func credits(value: int) -> String:
	return number(value) + " CR"


## A tracked section title on a hairline, with an optional value at the right.
## Returns the value label; the title is its first sibling.
static func section(parent: Node, title: String, value: String = "", color: Color = StationUi.MUTED) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	StationUi.heading(row, title.to_upper(), 15, color)
	var rule := ColorRect.new()
	rule.color = StationUi.LINE
	rule.custom_minimum_size.y = 1
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rule)
	return StationUi.heading(row, value, 15, FlightHud.INK)


## A muted name and a right-aligned value on one line. Returns the value label.
static func stat(parent: Node, name: String, value: String, color: Color = FlightHud.INK, pixels: int = 18) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	var label := StationUi.text(row, name, pixels, StationUi.MUTED)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var figure := StationUi.text(row, value, pixels, color)
	figure.autowrap_mode = TextServer.AUTOWRAP_OFF
	figure.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return figure


## A small outlined state such as LOCKED, FITTED or TIER 2.
static func chip(parent: Node, content: String, color: Color = StationUi.MUTED) -> Label:
	var value := StationUi.heading(parent, content.to_upper(), 14, color)
	var surface := StationUi.chamfer(Color(color, 0.1), Color(color, 0.55), 0, 5)
	surface.content_margin_left = 9
	surface.content_margin_right = 9
	surface.content_margin_top = 1
	surface.content_margin_bottom = 1
	value.add_theme_stylebox_override("normal", surface)
	value.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return value


static func meter(parent: Node, color: Color = StationUi.AMBER, height: float = 6.0) -> Meter:
	var value := Meter.new()
	value.color = color
	value.custom_minimum_size.y = height
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(value)
	return value


static func plate(parent: Node, height: float = 180.0) -> Plate:
	var value := Plate.new()
	value.custom_minimum_size.y = height
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(value)
	return value


## The sector's own view, captured in the game by tests/sector_plates.gd.
static func sector_art(map: int) -> Texture2D:
	return load("res://assets/ui/maps/plates/%s.webp" % SectorMaps.code(map).to_lower())


## What to do when a list has nothing in it. Never leave a bare panel.
static func empty(parent: Node, title: String, hint: String) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 6)
	parent.add_child(stack)
	StationUi.heading(stack, title.to_upper(), 20).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	StationUi.text(stack, hint, 17, StationUi.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return stack


## A slim bar. With `steps` it splits into segments for countable progress.
class Meter extends Control:
	var share := 0.0:
		set(value):
			value = clampf(value, 0.0, 1.0)
			if value != share:
				share = value
				queue_redraw()
	var steps := 0:
		set(value):
			if value != steps:
				steps = value
				queue_redraw()
	var color := StationUi.AMBER:
		set(value):
			if value != color:
				color = value
				queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var parts := maxi(steps, 1)
		var gap := 3.0 if parts > 1 else 0.0
		var width := (size.x - gap * (parts - 1)) / parts
		for index in parts:
			var cell := Rect2(index * (width + gap), 0, width, size.y)
			draw_rect(cell, Color(StationUi.LINE, 0.65))
			var filled := clampf(share * parts - index, 0.0, 1.0)
			if filled > 0.0:
				draw_rect(Rect2(cell.position, Vector2(width * filled, size.y)), color)


## Artwork cropped to fill, under a left-hand scrim that carries a kicker and a
## title. The hero of a page, a card or a map; the art is never stretched.
class Plate extends Control:
	var picture: Texture2D
	var region := Rect2()
	var tint := StationUi.AMBER
	## Which part survives the crop: 0.5 keeps the middle.
	var focus := Vector2(0.5, 0.5)
	var kicker: Label
	var title: Label
	var column: VBoxContainer
	var side_scrim := GradientTexture2D.new()
	var floor_scrim := GradientTexture2D.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		for scrim: GradientTexture2D in [side_scrim, floor_scrim]:
			scrim.gradient = Gradient.new()
			scrim.gradient.offsets = PackedFloat32Array([0.0, 0.35, 0.75])
		side_scrim.gradient.colors = PackedColorArray([Color("040a10ea"), Color("040a109e"), Color("040a1000")])
		floor_scrim.gradient.colors = PackedColorArray([Color("040a10e6"), Color("040a1070"), Color("040a1000")])
		floor_scrim.fill_from = Vector2(0, 1)
		floor_scrim.fill_to = Vector2.ZERO
		column = VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_END
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		add_child(column)
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		column.offset_left = 20
		column.offset_right = -16
		column.offset_bottom = -14
		kicker = StationUi.heading(column, "", 15)
		title = StationUi.text(column, "", 32, Color.WHITE)
		title.add_theme_font_override("font", StationUi.BOLD)
		for label: Label in [kicker, title]:
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.add_theme_color_override("font_shadow_color", Color.BLACK)
			label.add_theme_constant_override("shadow_offset_y", 2)
			label.add_theme_constant_override("shadow_outline_size", 4)

	func show_art(art: Texture2D, small: String, large: String, color: Color = StationUi.AMBER, part := Rect2()) -> void:
		picture = art
		region = part
		tint = color
		kicker.text = small
		kicker.visible = not small.is_empty()
		kicker.add_theme_color_override("font_color", color)
		title.text = large
		title.visible = not large.is_empty()
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, StationUi.DEEP)
		if picture != null and size.y > 0.0:
			var source := region if region.has_area() else Rect2(Vector2.ZERO, picture.get_size())
			var fit := maxf(size.x / source.size.x, size.y / source.size.y)
			var spare := source.size - size / fit
			draw_texture_rect_region(picture, rect, Rect2(source.position + spare * focus, size / fit))
		if kicker.visible or title.visible:
			draw_texture_rect(side_scrim, rect, false)
			draw_texture_rect(floor_scrim, rect, false)
		draw_rect(rect, Color(tint, 0.3), false, 1)
		draw_rect(Rect2(0, size.y - 3, 64, 3), tint)
