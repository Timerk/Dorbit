class_name FilmPost
extends CanvasLayer
## Client-only lens/film layer (vignette, edge chromatic aberration, grain)
## between the 3D view and the HUD. Desktop only; the browser build skips it.

var overlay := ColorRect.new()
var surface := ShaderMaterial.new()
var enabled: bool = true:
	set(value):
		enabled = value
		_update_visibility()


static func attach(parent: Node3D) -> FilmPost:
	var post := FilmPost.new()
	post.name = "FilmPost"
	# Above the sun flare (-2), below the HUD and menus.
	post.layer = -1
	parent.add_child(post)
	return post


func _ready() -> void:
	surface.shader = RenderPipeline.POST_SHADER
	overlay.material = surface
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	_update_visibility()


func _process(_delta: float) -> void:
	_update_visibility()
	if overlay.visible:
		var size := get_viewport().get_visible_rect().size
		surface.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))


func _update_visibility() -> void:
	# Opaque menus disable the 3D pass; the film layer has nothing to treat then.
	overlay.visible = enabled and is_inside_tree() and not get_viewport().disable_3d
