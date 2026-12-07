class_name SkylabPreview
extends Control
## Approved original station illustration; live navigation is drawn separately.
## Module regions, leader endpoints and label anchors share the image's own
## normalized coordinates, so every window shape maps them through one rect.

const SCENE = preload("res://assets/ui/skylab/station.png")
## The fit may crop at most this share of the image width from each side, and
## never its height, so wide browser windows keep the solar wings and spire.
const SIDE_CROP := 0.03
const FEATHER := 64.0
## Clicks this close to a module's region still select it.
const PADDING := 4.0
## Matches the starfield at the image edges, so the side bars read as space.
const BACKDROP := Color("08121f")
const REGIONS := {
	"solar": Rect2(.23, .07, .53, .14), "basic": Rect2(.415, .63, .155, .26),
	"storage": Rect2(.25, .61, .15, .20), "transport": Rect2(.12, .76, .13, .15),
	"prometiumCollector": Rect2(.29, .21, .12, .11), "enduriumCollector": Rect2(.29, .34, .12, .11),
	"terbiumCollector": Rect2(.29, .47, .12, .115), "prometidRefinery": Rect2(.57, .23, .125, .12),
	"duraniumRefinery": Rect2(.57, .365, .125, .11), "promeriumRefinery": Rect2(.57, .49, .125, .12),
	"xeno": Rect2(.725, .49, .105, .15), "sepromRefinery": Rect2(.60, .64, .13, .125),
}
const POSITIONS := {
	"solar": Vector2(.69, .15), "basic": Vector2(.50, .75),
	"storage": Vector2(.32, .69), "transport": Vector2(.20, .84),
	"prometiumCollector": Vector2(.33, .275), "enduriumCollector": Vector2(.33, .405), "terbiumCollector": Vector2(.33, .535),
	"prometidRefinery": Vector2(.635, .30), "duraniumRefinery": Vector2(.635, .43),
	"promeriumRefinery": Vector2(.635, .57), "xeno": Vector2(.78, .565), "sepromRefinery": Vector2(.665, .72),
}
## Where each label's inner edge meets the image, and the side it extends to:
## -1 places the label left of the point, 1 to its right. Labels sit in empty
## space beside their module, clear of every other module.
const CAPTIONS := {
	"solar": [Vector2(.78, .12), 1], "basic": [Vector2(.53, .93), 1],
	"storage": [Vector2(.245, .64), -1], "transport": [Vector2(.30, .935), -1],
	"prometiumCollector": [Vector2(.27, .265), -1], "enduriumCollector": [Vector2(.27, .395), -1],
	"terbiumCollector": [Vector2(.27, .525), -1], "prometidRefinery": [Vector2(.71, .265), 1],
	"duraniumRefinery": [Vector2(.71, .375), 1], "promeriumRefinery": [Vector2(.71, .45), 1],
	"xeno": [Vector2(.745, .67), 1], "sepromRefinery": [Vector2(.745, .76), 1],
}
var texture: Texture2D = SCENE
var connectors: Dictionary = {}
var selected := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## The drawn image in local coordinates; it may extend past the edges.
func image_rect() -> Rect2:
	var source := texture.get_size()
	var factor := minf(size.y / source.y, size.x / (source.x * (1.0 - 2.0 * SIDE_CROP)))
	var fitted := source * factor
	return Rect2((size - fitted) / 2, fitted)


func to_local_point(normalized: Vector2) -> Vector2:
	var bounds := image_rect()
	return bounds.position + normalized * bounds.size


func point(id: String) -> Vector2:
	return to_local_point(POSITIONS[id])


func region(id: String) -> Rect2:
	var area: Rect2 = REGIONS[id]
	var start := to_local_point(area.position)
	return Rect2(start, to_local_point(area.end) - start)


## The module whose drawn machinery lies under a local position, if any. Exact
## regions win; a near miss within the padding goes to the closest region, so
## touching regions such as Solar and Prometium Collector never steal clicks.
func module_at(position: Vector2) -> String:
	var chosen := ""
	var nearest := PADDING
	for id: String in REGIONS:
		var area := region(id)
		if area.has_point(position):
			return id
		var distance := position.distance_to(position.clamp(area.position, area.end))
		if distance <= nearest:
			nearest = distance
			chosen = id
	return chosen


## A label of the given size beside its module, kept inside this control.
func caption_rect(id: String, dimensions: Vector2) -> Rect2:
	var anchor := to_local_point(CAPTIONS[id][0])
	var side: int = CAPTIONS[id][1]
	var start := anchor - Vector2(dimensions.x if side < 0 else 0.0, dimensions.y / 2)
	return Rect2(start.clamp(Vector2(3, 3), size - dimensions - Vector2(3, 3)), dimensions)


func set_connectors(value: Dictionary, module: String) -> void:
	if connectors == value and selected == module: return
	connectors = value
	selected = module
	queue_redraw()


func _draw() -> void:
	var bounds := image_rect()
	var view := Rect2(Vector2.ZERO, size)
	draw_rect(view, BACKDROP)
	var shown := bounds.intersection(view)
	if shown.has_area():
		var scale_factor := texture.get_size() / bounds.size
		draw_texture_rect_region(texture, shown, Rect2((shown.position - bounds.position) * scale_factor, shown.size * scale_factor))
		# Blend the image into the side or top bars instead of a hard seam.
		var clear := Color(BACKDROP, 0)
		if bounds.position.x > 0:
			feather(Vector2(shown.position.x, shown.position.y), Vector2(FEATHER, 0), Vector2(0, shown.size.y), clear)
			feather(Vector2(shown.end.x, shown.position.y), Vector2(-FEATHER, 0), Vector2(0, shown.size.y), clear)
		if bounds.position.y > 0:
			feather(Vector2(shown.position.x, shown.position.y), Vector2(0, FEATHER), Vector2(shown.size.x, 0), clear)
			feather(Vector2(shown.position.x, shown.end.y), Vector2(0, -FEATHER), Vector2(shown.size.x, 0), clear)
	for id: String in connectors:
		var start: Vector2 = connectors[id]
		var end := point(id)
		var direction := 1.0 if end.x > start.x else -1.0
		var elbow := Vector2(start.x + direction * 18, start.y)
		var tint := StationUi.AMBER if id == selected else Color("7d909d", .75)
		draw_polyline(PackedVector2Array([start, elbow, end]), tint, 1.0, true)
		draw_circle(end, 2.4, StationUi.AMBER)
		if id == selected: draw_arc(end, 16, 0, TAU, 48, StationUi.AMBER, 1.2, true)


## Fades from the bar colour at edge to transparent depth pixels inward.
func feather(edge: Vector2, depth: Vector2, length: Vector2, clear: Color) -> void:
	draw_polygon(PackedVector2Array([edge, edge + length, edge + length + depth, edge + depth]),
		PackedColorArray([BACKDROP, BACKDROP, clear, clear]))
