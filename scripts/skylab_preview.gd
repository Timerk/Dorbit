class_name SkylabPreview
extends Control
## Approved original station illustration; live navigation is drawn separately.
## Module regions, leader endpoints and label anchors share the image's own
## normalized coordinates, so every window shape maps them through one rect.

const SPACE = preload("res://assets/sector/nebula-panorama.png")
const SCENE = preload("res://assets/ui/skylab/station.png")
## The fit may crop at most this share of the image width from each side, and
## never its height, so wide browser windows keep the solar wings and spire.
const SIDE_CROP := 0.03
const FEATHER := 0.185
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
	"solar": Vector2(.31, .135), "basic": Vector2(.50, .75),
	"storage": Vector2(.32, .69), "transport": Vector2(.20, .84),
	"prometiumCollector": Vector2(.33, .275), "enduriumCollector": Vector2(.33, .405), "terbiumCollector": Vector2(.33, .535),
	"prometidRefinery": Vector2(.635, .30), "duraniumRefinery": Vector2(.635, .43),
	"promeriumRefinery": Vector2(.635, .57), "xeno": Vector2(.78, .565), "sepromRefinery": Vector2(.665, .72),
}
## Where each label's inner edge meets the image, and the side it extends to:
## -1 places the label left of the point, 1 to its right. Labels sit in empty
## space beside their module, clear of every other module.
const CAPTIONS := {
	"solar": [Vector2(.205, .128), -1], "basic": [Vector2(.595, .943), 1],
	"storage": [Vector2(.205, .685), -1], "transport": [Vector2(.26, .943), 1],
	"prometiumCollector": [Vector2(.205, .275), -1], "enduriumCollector": [Vector2(.205, .405), -1],
	"terbiumCollector": [Vector2(.205, .535), -1], "prometidRefinery": [Vector2(.777, .205), 1],
	"duraniumRefinery": [Vector2(.777, .322), 1], "promeriumRefinery": [Vector2(.777, .438), 1],
	"xeno": [Vector2(.777, .705), 1], "sepromRefinery": [Vector2(.777, .82), 1],
}
var texture: Texture2D = SCENE
var connectors: Dictionary = {}
var leader_alpha: Dictionary[String, float] = {}
var selected := ""


func _ready() -> void:
	var rings := ShaderMaterial.new()
	rings.shader = preload("res://shaders/foundry_rings.gdshader")
	rings.set_shader_parameter("jadesteel", CargoResources.TYPES["duranium"]["color"])
	rings.set_shader_parameter("sunsteel", CargoResources.TYPES["promerium"]["color"])
	material = rings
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
		if bounds.position.x > 0.5:
			blend_space(view, Vector2.RIGHT, bounds.position.x)
		if bounds.position.y > 0.5:
			blend_space(view, Vector2.DOWN, bounds.position.y)
	for id: String in connectors:
		var opacity := float(leader_alpha.get(id, 1.0))
		if opacity == 0:
			continue
		var start: Vector2 = connectors[id]
		var end := point(id)
		var direction := 1.0 if end.x > start.x else -1.0
		var elbow := Vector2(start.x + direction * 18, start.y)
		var tint := StationUi.AMBER if id == selected else Color("7d909d", .75)
		tint.a *= opacity
		draw_polyline(PackedVector2Array([start, elbow, end]), tint, 1.0, true)
		var accent: Color = CargoResources.TYPES[Skylab.OUTPUT[id]]["color"] if id in Skylab.OUTPUT else StationUi.AMBER
		draw_circle(end, 2.4, Color(accent, opacity))
		if id == selected: draw_arc(end, 16, 0, TAU, 48, accent, 1.2, true)


## Continue the sky across the margins, feathering over the painted edges.
## Sample one aspect-preserving crop so wide views never repeat the rocks.
func blend_space(view: Rect2, axis: Vector2, gap: float) -> void:
	var extent := SPACE.get_size()
	extent *= maxf(view.size.x / extent.x, view.size.y / extent.y)
	var origin := (view.size - extent) * 0.5
	var across := view.size * Vector2(axis.y, axis.x)
	var tint := Color("394452")
	var feather := (view.size.dot(axis) - 2 * gap) * FEATHER
	for side: float in [1.0, -1.0]:
		var edge := Vector2.ZERO if side > 0 else view.size * axis
		var seam := edge + axis * side * gap
		var outside := edge
		var from := tint
		# Ease the outer sky into the illustration before reaching the machinery.
		for index in 9:
			var t := index / 8.0
			var inside := seam + axis * side * feather * t
			var to := Color(tint, 1.0 - smoothstep(0, 1, t))
			var points := PackedVector2Array([outside, outside + across, inside + across, inside])
			var uv := PackedVector2Array()
			for point: Vector2 in points:
				uv.append((point - origin) / extent)
			draw_polygon(points, PackedColorArray([from, from, to, to]), uv, SPACE)
			from = to
			outside = inside
