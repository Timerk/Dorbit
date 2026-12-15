class_name ShipHangarPreview
extends TextureRect
## An isolated, on-demand view of the same hull and PBR materials used in flight.

var stage: SubViewport
var room: Node3D
var hull: Node3D
var camera: Camera3D
var model_id := ""
var hull_only := false
var yaw := -2.48
var pitch := 0.55
var distance := 9.2
## Where double-click returns the zoom; each preview keeps its own framing.
var rest_distance := 9.2
var dragging := false
var frames_pending := 0
var slow_preview_frames := 0
var fast_preview_frames := 0
var last_preview_msec := 0
var slow_draw_msec := 0
## Overview: a slow orbit and gentle float, like a hangar display. Pauses for a
## few seconds after the player rotates or zooms, and stops with Reduce motion.
var idle_orbit := false
var idle_time := 0.0
var idle_hold := 0.0
const IDLE_SPEED := 0.09
const IDLE_HOLD := 5.0
const DEFAULT_YAW := -2.48
## Over the painted backdrop (hull_only), the hull stands on an invisible deck:
## lights matched to the painting turn with the view, and a contact shadow,
## an occlusion pool and a faint reflection tie it to the floor.
var light_rig: Node3D
var deck: Node3D
var contact: MeshInstance3D
var catcher: MeshInstance3D
var reflection: Node3D
## On a plain card there is no painted floor, so a soft light pool stands in.
var spotlight := false
var light_pool: MeshInstance3D
var floor_height := -1.0


func _ready() -> void:
	rest_distance = distance
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "Drag to rotate your ship. Scroll to zoom. Double-click to reset the view."
	stage = SubViewport.new()
	stage.name = "HangarViewport"
	stage.own_world_3d = true
	stage.size = Vector2i(640, 360)
	stage.msaa_3d = RenderPipeline.preview_msaa(get_viewport())
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(stage)
	texture = stage.get_texture()
	room = Node3D.new()
	room.name = "Hangar"
	stage.add_child(room)
	build_room()
	camera = Camera3D.new()
	camera.fov = 38
	camera.near = .1
	camera.far = 80
	camera.current = true
	room.add_child(camera)
	update_camera()
	resized.connect(update_size)
	update_size()
	visibility_changed.connect(update_visibility)
	add_to_group("graphics_previews")


func surface(color: Color, metallic: float, roughness: float, emissive: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	if emissive:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 3.0
	return material


func box(position: Vector3, dimensions: Vector3, material: Material) -> MeshInstance3D:
	return SectorVisuals.box(room, position, dimensions, material)


func build_room() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("101823")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("aec3db")
	environment.ambient_light_energy = .38
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.sky = Sky.new()
	environment.sky.radiance_size = Sky.RADIANCE_SIZE_256
	var sky := ShaderMaterial.new()
	sky.shader = preload("res://shaders/hangar_reflections.gdshader")
	environment.sky.sky_material = sky
	world.environment = environment
	room.add_child(world)
	var dark := surface(Color("18232f"), .7, .42)
	var steel := surface(Color("34414d"), .8, .32)
	var floor_material := ShaderMaterial.new()
	floor_material.shader = preload("res://shaders/hangar_floor.gdshader")
	box(Vector3(0, -1.25, 0), Vector3(20, .2, 22), floor_material)
	box(Vector3(0, 3, 7), Vector3(20, 8, .3), dark)
	for side in [-1, 1]:
		box(Vector3(side * 9, 3, 0), Vector3(.3, 8, 14), dark)
		for z in [-5, 0, 5]:
			box(Vector3(side * 8.7, 2.6, z), Vector3(.4, 7.5, .45), steel)
		box(Vector3(side * 7.9, 5.3, .5), Vector3(.12, .12, 12), surface(Color("cfdded"), 0, .5, true))
		box(Vector3(side * 6.3, -.75, 3), Vector3(3, .08, .09), surface(Color("ff9d35"), 0, .5, true))
	for x in [-6, -3, 0, 3, 6]:
		box(Vector3(x, 2.6, 6.75), Vector3(2.7, 6.6, .13), steel)
		box(Vector3(x, 1.6, 6.60), Vector3(.10, 2.5, .04), surface(Color("ffad50"), 0, .5, true))
	# The cradle and actual directional shadow ground the hull above the deck.
	for side in [-1, 1]:
		box(Vector3(side * 1.05, -.91, .9), Vector3(.38, .5, 1.5), dark)
		box(Vector3(side * 1.05, -.61, .9), Vector3(.55, .10, 1.65), steel)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-52, -28, 0)
	key.light_color = Color("e6efff")
	key.light_energy = 1.1
	key.shadow_enabled = true
	key.shadow_blur = 2.0
	key.shadow_opacity = .7
	key.directional_shadow_max_distance = 30
	room.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18, 130, 0)
	fill.light_color = Color("a7caff")
	fill.light_energy = .4
	room.add_child(fill)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-3, 3, 4)
	rim.light_color = Color("ffd6a2")
	rim.light_energy = 1.8
	rim.omni_range = 12
	room.add_child(rim)
	if hull_only:
		# Keep the approved menu backdrop behind the live, separately lit hull.
		stage.transparent_bg = true
		environment.background_mode = Environment.BG_CLEAR_COLOR
		for node: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
			node.hide()
		for light: Light3D in [key, fill, rim]:
			room.remove_child(light)
			light.queue_free()
		environment.ambient_light_energy = .22
		build_stage_lights()
		build_deck()


## Lights placed to match the painted hangar as seen from the default view:
## cool window light high on the right, amber wall lights behind on the left,
## a soft front fill and a warm bounce off the deck. The rig turns with the
## camera, so the painting and the hull always agree as the view orbits.
func build_stage_lights() -> void:
	light_rig = Node3D.new()
	light_rig.name = "StageLights"
	room.add_child(light_rig)
	var ahead := Vector3(-sin(DEFAULT_YAW), 0, -cos(DEFAULT_YAW))
	var right := ahead.cross(Vector3.UP)
	var window := stage_light(right * 0.7 + ahead * 0.15 + Vector3.UP * 3.0, Color("d6e4ff"), 1.55)
	window.name = "WindowKey"
	window.shadow_enabled = true
	window.shadow_blur = 2.5
	window.shadow_opacity = 1.0
	window.directional_shadow_max_distance = 30
	stage_light(ahead * 1.0 - right * 0.9 + Vector3.UP * 0.5, Color("ffa64d"), 1.7).name = "AmberRim"
	stage_light(-ahead - right * 0.5 + Vector3.UP * 0.4, Color("a9c4e6"), 0.35).name = "FrontFill"
	var bounce := OmniLight3D.new()
	bounce.name = "DeckBounce"
	bounce.light_color = Color("ff9a4a")
	bounce.light_energy = 0.55
	bounce.omni_range = 6.0
	bounce.position = Vector3(0, -1.5, 0) - ahead * 1.5
	light_rig.add_child(bounce)


func stage_light(source: Vector3, color: Color, energy: float) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.basis = Basis.looking_at(-source.normalized(), Vector3.UP)
	light.light_color = color
	light.light_energy = energy
	light_rig.add_child(light)
	return light


func build_deck() -> void:
	deck = Node3D.new()
	deck.name = "Deck"
	room.add_child(deck)
	# Transparent except where the hull shades it: a real, soft contact shadow.
	catcher = MeshInstance3D.new()
	catcher.name = "ShadowCatcher"
	var plane := PlaneMesh.new()
	plane.size = Vector2(16, 16)
	catcher.mesh = plane
	var shade := StandardMaterial3D.new()
	shade.shadow_to_opacity = true
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.albedo_color = Color(0, 0, 0, 0.9)
	catcher.material_override = shade
	catcher.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	deck.add_child(catcher)
	contact = MeshInstance3D.new()
	contact.name = "ContactShadow"
	contact.mesh = PlaneMesh.new()
	var pool := ShaderMaterial.new()
	pool.shader = preload("res://shaders/hangar_contact.gdshader")
	contact.material_override = pool
	contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if spotlight:
		light_pool = MeshInstance3D.new()
		light_pool.name = "LightPool"
		light_pool.mesh = PlaneMesh.new()
		var light := ShaderMaterial.new()
		light.shader = preload("res://shaders/hangar_pool.gdshader")
		light.render_priority = -1
		light_pool.material_override = light
		light_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		deck.add_child(light_pool)
	deck.add_child(contact)


## Sits the deck just under the hull and mirrors the hull into it.
func ground_hull() -> void:
	if not hull_only or not is_instance_valid(deck):
		return
	var bounds := hull_bounds()
	floor_height = bounds.position.y - (0.05 if spotlight else 0.16)
	catcher.position = Vector3(bounds.get_center().x, floor_height, bounds.get_center().z)
	contact.position = catcher.position + Vector3(0, 0.01, 0)
	(contact.mesh as PlaneMesh).size = Vector2(bounds.size.x, bounds.size.z) * (1.75 if spotlight else 1.45)
	if is_instance_valid(light_pool):
		light_pool.position = catcher.position + Vector3(0, 0.005, 0)
		# Same marked bay for every ship so a small hull still reads as small.
		(light_pool.mesh as PlaneMesh).size = Vector2(10, 10)
	if is_instance_valid(reflection):
		room.remove_child(reflection)
		reflection.queue_free()
	reflection = hull.duplicate()
	reflection.name = "HullReflection"
	for node: Node in reflection.find_children("*", "", true, false):
		if node is Light3D or node is GPUParticles3D or node is CPUParticles3D:
			node.get_parent().remove_child(node)
			node.queue_free()
	var sheen := ShaderMaterial.new()
	sheen.shader = preload("res://shaders/hangar_reflection.gdshader")
	sheen.set_shader_parameter("floor_height", floor_height)
	for node: GeometryInstance3D in reflection.find_children("*", "GeometryInstance3D", true, false):
		node.material_override = sheen
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	room.add_child(reflection)
	sync_reflection()


func sync_reflection() -> void:
	if is_instance_valid(reflection) and is_instance_valid(hull):
		reflection.transform = Transform3D(Basis.from_scale(Vector3(1, -1, 1)), Vector3(0, 2.0 * floor_height, 0)) * hull.transform


## The hull's bounds in room space, from every visual mesh in its scene.
func hull_bounds() -> AABB:
	var bounds := AABB()
	var first := true
	for mesh: VisualInstance3D in hull.find_children("*", "VisualInstance3D", true, false):
		if mesh is Light3D:
			continue
		var local := mesh.transform
		var node := mesh.get_parent()
		while node != hull and node is Node3D:
			local = (node as Node3D).transform * local
			node = node.get_parent()
		var box := hull.transform * local * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds if not first else AABB(Vector3(-2, -0.8, -3), Vector3(4, 1.6, 6))


func set_model(value: String) -> void:
	value = ShipCatalog.canonical(value)
	if value == model_id:
		return
	model_id = value
	if is_instance_valid(hull):
		room.remove_child(hull)
		hull.queue_free()
	hull = ShipCatalog.model_scene(value)
	hull.name = "PreviewHull"
	room.add_child(hull)
	ground_hull()
	apply_graphics()


func apply_graphics() -> void:
	stage.msaa_3d = RenderPipeline.preview_msaa(get_viewport())
	if is_instance_valid(hull):
		SectorVisuals.configure_texture_filtering(hull, SectorVisuals.texture_filtering_enabled(self))
	request_render()


func update_size() -> void:
	stage.size = Vector2i(size.clamp(Vector2(240, 160), Vector2(1280, 900)))
	request_render()


func update_visibility() -> void:
	dragging = false
	slow_preview_frames = 0
	fast_preview_frames = 0
	last_preview_msec = 0
	if is_visible_in_tree():
		request_render()
	else:
		frames_pending = 0
		stage.render_target_update_mode = SubViewport.UPDATE_DISABLED


func request_render() -> void:
	if not is_visible_in_tree() or not is_instance_valid(stage):
		return
	# Allow the sky radiance and first shadow frame to settle, then cache the view.
	frames_pending = 2 if slow_preview_frames >= 3 else 12
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _process(delta: float) -> void:
	# WebGL and the Web mixer share one thread. If consecutive frames with
	# an idle turntable exceed the refill window, cache its last image
	# until the user moves it. Re-evaluate the next time this page opens.
	if OS.has_feature("web") and idle_orbit and not dragging and frames_pending > 0 and slow_preview_frames < 3:
		var now := Time.get_ticks_msec()
		if last_preview_msec and now - last_preview_msec >= 80:
			fast_preview_frames = 0
			slow_preview_frames += 1
			if slow_preview_frames == 3:
				# Remember the measured cost when Settings temporarily hides us.
				slow_draw_msec = now - last_preview_msec
				frames_pending = 1
		else:
			slow_preview_frames = 0
			# A single quick frame may just enqueue work. A fast orbit
			# requests a render every frame, so it never drains frames_pending.
			if last_preview_msec and slow_draw_msec > 0:
				fast_preview_frames += 1
				if fast_preview_frames == 3:
					slow_draw_msec = 0
		last_preview_msec = now
	if idle_orbit and slow_preview_frames < 3 and not dragging and not MenuMotion.reduced and is_visible_in_tree() and is_instance_valid(hull):
		idle_hold -= delta
		if idle_hold <= 0.0:
			idle_time += delta
			yaw += delta * IDLE_SPEED
			if not spotlight:
				hull.position.y = sin(idle_time * 0.8) * 0.06
				hull.rotation.z = sin(idle_time * 0.55) * 0.015
				sync_reflection()
			update_camera()
	if frames_pending > 0:
		frames_pending -= 1
		if frames_pending == 0:
			stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
		elif slow_draw_msec > 0:
			# Only a previously slow turntable about to draw needs extra audio.
			JavaScriptBridge.eval("window.dorbitGraphics?.previewAudio?.(%d,%s)" % [
				slow_draw_msec, str(slow_preview_frames < 3)], true)


func update_camera() -> void:
	var target := Vector3(0, -.12, 0)
	camera.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.look_at(target)
	if is_instance_valid(light_rig):
		light_rig.rotation.y = yaw - DEFAULT_YAW
	request_render()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		idle_hold = IDLE_HOLD
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			if event.double_click:
				yaw = -2.48
				pitch = .55
				distance = rest_distance
				update_camera()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance + (-.6 if event.button_index == MOUSE_BUTTON_WHEEL_UP else .6), 7.5, 16)
			update_camera()
		accept_event()
	elif event is InputEventMouseMotion and dragging:
		idle_hold = IDLE_HOLD
		yaw -= event.relative.x * .009
		pitch = clampf(pitch + event.relative.y * .006, .10, 1.45)
		update_camera()
		accept_event()
