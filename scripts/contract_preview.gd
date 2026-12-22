class_name ContractPreview
extends SubViewportContainer
## Isolated preview sharing the textured encounter model.

const PLACEHOLDER_DIAMETER := 10.0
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
	light.light_energy = 1.8
	viewport.add_child(light)
	show_kind("Scout")


func show_kind(kind: String) -> void:
	if kind == selected_kind:
		return
	selected_kind = kind
	# Placeholder-model aliens have no measured diameter; frame them like a mid-size hull.
	var measured := float(Alien.VISUAL_DIAMETERS.get(kind, PLACEHOLDER_DIAMETER))
	var diameter := measured * float(Alien.VISUAL_SCALE[kind])
	# Tall hulls need nearly their full diagonal; the rest are wide and low.
	var framing := float({"Scout": 5.5, "Sentinel": 7.0, "Heavy": 10.0, "Veilcaster": 10.8, "Ascendant": 11.2}.get(kind, measured * 0.75))
	camera.size = framing * float(Alien.VISUAL_SCALE[kind])
	camera.position = Vector3(8, 7, -10).normalized() * maxf(15.0, diameter * 1.5)
	camera.look_at(Vector3.ZERO)
	if is_instance_valid(model):
		viewport.remove_child(model)
		model.queue_free()
	model = Alien.model_scene(kind)
	SectorVisuals.configure_texture_filtering(model, SectorVisuals.texture_filtering_enabled(self))
	viewport.add_child(model)
