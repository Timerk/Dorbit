class_name ContractPreview
extends SubViewportContainer
## Isolated preview sharing the textured encounter model.

var viewport: SubViewport
var model: Node3D
var camera: Camera3D
var selected_kind := ""


func _ready() -> void:
	stretch = true
	custom_minimum_size = Vector2(0, 200)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.TRANSPARENT
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("b8c9dc")
	environment.environment.ambient_light_energy = 0.7
	viewport.add_child(environment)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 12
	camera.position = Vector3(8, 7, -10)
	viewport.add_child(camera)
	camera.look_at(Vector3.ZERO)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -30, 0)
	light.light_energy = 1.35
	viewport.add_child(light)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, 147, 0)
	rim.light_color = Color("acddff")
	rim.light_energy = 0.62
	viewport.add_child(rim)
	show_kind("Scout")


func show_kind(kind: String) -> void:
	if kind == selected_kind:
		return
	selected_kind = kind
	var measured := float(Alien.VISUAL_DIAMETERS[kind])
	var diameter := measured * float(Alien.VISUAL_SCALE[kind])
	var framing := float({"Scout": 5.5, "Sentinel": 7.0, "Heavy": 10.0}.get(kind, measured * 0.83))
	camera.size = framing * float(Alien.VISUAL_SCALE[kind])
	camera.position = Vector3(8, 7, -10).normalized() * maxf(15.0, diameter * 1.5)
	camera.look_at(Vector3.ZERO)
	if is_instance_valid(model):
		viewport.remove_child(model)
		model.queue_free()
	model = Alien.model_scene(kind)
	SectorVisuals.configure_texture_filtering(model, SectorVisuals.texture_filtering_enabled(self))
	viewport.add_child(model)
