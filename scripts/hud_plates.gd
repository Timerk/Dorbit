class_name HudPlates
extends RefCounted
## Pooled glass backplates for immediate-mode HUD panels. Each plate is a raw
## canvas item drawn behind its canvas, so panel text and meters stay on top.
## A frame calls begin(), add() per panel and finish(); unused plates hide.
## Plates are created once and reused, so steady frames allocate nothing.

const SHADER := preload("res://shaders/hud_panel.gdshader")
## Screen pixels of glow and backdrop dim around each panel; matches the shader.
const MARGIN := 14.0
const LIMIT := 48

static var material: ShaderMaterial

var canvas: RID
var items: Array[RID] = []
var colors: PackedColorArray = []
var rects: Array[Rect2] = []
var used := 0
var shown := 0


func _init(target: CanvasItem) -> void:
	canvas = target.get_canvas_item()
	if material == null:
		material = ShaderMaterial.new()
		material.shader = SHADER


func begin() -> void:
	used = 0


## Encodes the accent hue, glow strength (0 to 2) and opacity for the shader.
static func tint(accent: Color, glow: float, opacity: float) -> Color:
	var peak := maxf(accent.r, maxf(accent.g, accent.b))
	var scale := clampf(glow, 0.02, 2.0) * 0.5 / maxf(peak, 0.001)
	return Color(accent.r * scale, accent.g * scale, accent.b * scale, clampf(opacity, 0.0, 1.0))


## Adds a plate behind a panel's screen rect.
func add(screen_rect: Rect2, accent: Color, glow: float = 0.5, opacity: float = 1.0) -> void:
	if used >= LIMIT or opacity <= 0.01:
		return
	var screen := screen_rect.grow(MARGIN)
	if used == items.size():
		var created := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(created, canvas)
		RenderingServer.canvas_item_set_draw_behind_parent(created, true)
		RenderingServer.canvas_item_set_material(created, material.get_rid())
		items.append(created)
		colors.append(Color(0, 0, 0, 0))
		rects.append(Rect2())
	var item := items[used]
	var color := tint(accent, glow, opacity)
	if not colors[used].is_equal_approx(color):
		colors[used] = color
		RenderingServer.canvas_item_clear(item)
		RenderingServer.canvas_item_add_rect(item, Rect2(0, 0, 1, 1), color)
	if rects[used] != screen:
		rects[used] = screen
		RenderingServer.canvas_item_set_transform(item, Transform2D(0.0, screen.size, 0.0, screen.position))
	if used >= shown:
		RenderingServer.canvas_item_set_visible(item, true)
	used += 1


func finish() -> void:
	for index in range(used, shown):
		RenderingServer.canvas_item_set_visible(items[index], false)
	shown = used


## Screen rects of the plates drawn this frame, without the glow margin; for tests.
func drawn() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for index in used:
		result.append(rects[index].grow(-MARGIN))
	return result


func release() -> void:
	for item: RID in items:
		RenderingServer.free_rid(item)
	items.clear()
	colors.clear()
	rects.clear()
	used = 0
	shown = 0
