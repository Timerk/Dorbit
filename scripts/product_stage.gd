extends Control
## Shared light pool beneath station goods. The art retains its thumbnail material.

static var pool: GradientTexture2D
static var ships: Dictionary[String, AtlasTexture] = {}
var tint: Color:
	set(value):
		if tint != value:
			tint = value
			queue_redraw()


func _init(color: Color) -> void:
	tint = color
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if pool == null:
		pool = GradientTexture2D.new()
		pool.width = 256
		pool.height = 256
		pool.fill = GradientTexture2D.FILL_RADIAL
		pool.fill_from = Vector2(0.5, 0.5)
		pool.fill_to = Vector2(1, 0.5)
		pool.gradient = Gradient.new()
		pool.gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		pool.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.38), Color(1, 1, 1, 0)])


func _draw() -> void:
	var width := minf(size.x, size.y * 2.5)
	var origin := (size.x - width) * 0.5
	draw_texture_rect(pool, Rect2(origin, 0, width, size.y), false, Color(tint, 0.22))
	draw_texture_rect(pool, Rect2(origin, size.y * 0.74, width, size.y * 0.25), false, Color(tint, 0.18))
	draw_texture_rect(pool, Rect2(origin + width * 0.12, size.y * 0.79, width * 0.76, size.y * 0.2), false, Color(Color.BLACK, 0.9))


## Hull PNGs use the same camera distance. Retain some scale variation after
## removing the transparent surround, especially on the smallest hulls.
static func hull(model: String, source: Texture2D) -> AtlasTexture:
	if not ships.has(model):
		var texture := AtlasTexture.new()
		texture.atlas = source
		var used := Rect2(source.get_image().get_used_rect())
		texture.region = used.grow((source.get_width() - used.size.x) * 0.025)
		ships[model] = texture
	return ships[model]
