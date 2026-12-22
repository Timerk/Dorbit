extends Control
## Shared, non-interactive plate for the journal and the campaign briefing.
## Crop the artwork instead of stretching it as the parent panel changes shape.

const UI := preload("res://scripts/station_ui.gd")
const ATLAS := preload("res://assets/ui/maps/reclamation.png")
const LAST_LIGHT := preload("res://assets/ui/maps/m5.png")
const TINT := [Color("81deff"), Color("ffd481"), Color("ffac8c"), Color("dcafff"), Color("bcf584")]
var sector_id := -1
var category: Label
var headline: Label
var shade := GradientTexture2D.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size.y = 120
	clip_contents = true
	shade.gradient = Gradient.new()
	shade.gradient.offsets = PackedFloat32Array([0.0, 0.32, 0.68, 1.0])
	shade.gradient.colors = PackedColorArray([Color("040a10f5"), Color("040a10c9"), Color("040a101c"), Color("040a1000")])
	var stack := VBoxContainer.new()
	add_child(stack)
	stack.mouse_filter = MOUSE_FILTER_IGNORE
	stack.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	stack.offset_left = 20
	stack.offset_right = -12
	stack.offset_bottom = -13
	stack.alignment = BoxContainer.ALIGNMENT_END
	stack.add_theme_constant_override("separation", 0)
	category = UI.heading(stack, "", 15)
	headline = UI.text(stack, "", 32, Color.WHITE)
	headline.add_theme_font_override("font", UI.BOLD)
	for label in [category, headline]:
		label.add_theme_color_override("font_shadow_color", Color.BLACK)
		label.add_theme_constant_override("shadow_offset_y", 2)
		label.add_theme_constant_override("shadow_outline_size", 4)


func show_record(map: int, kicker: String, title: String) -> void:
	if sector_id == map and headline.text == title and category.text == kicker:
		return
	sector_id = map
	headline.text = title
	category.text = kicker
	category.add_theme_color_override("font_color", TINT[ExpeditionSites.ledger_slot(map)])
	MenuMotion.fade_in(self, MenuMotion.PAGE_FADE, 0.0, MenuMotion.CARD_ALPHA)
	queue_redraw()


func _draw() -> void:
	if sector_id < 0 or size.y <= 0.0:
		return
	var ark := sector_id == SectorMaps.LAST_LIGHT
	var texture := LAST_LIGHT if ark else ATLAS
	var band := texture.get_size() / Vector2(1, 1 if ark else 4)
	var source := Rect2(Vector2(0, 0 if ark else band.y * sector_id), band).grow(-5)
	var scale_to_fit := maxf(size.x / source.size.x, size.y / source.size.y)
	var crop := source.size - size / scale_to_fit
	source.position += crop * Vector2(0.65, 0.5)
	source.size -= crop
	var rect := Rect2(Vector2.ZERO, size)
	draw_texture_rect_region(texture, rect, source)
	draw_texture_rect(shade, rect, false)
	var tint: Color = TINT[ExpeditionSites.ledger_slot(sector_id)]
	draw_rect(rect, Color(tint, 0.28), false, 2)
	draw_rect(Rect2(0, size.y - 3, 64, 3), tint)
	for i in 4:
		draw_rect(Rect2(69 + i * 7, size.y - 3, 4, 3), Color(tint, 0.85 - i * 0.18))
