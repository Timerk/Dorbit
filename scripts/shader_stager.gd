class_name ShaderStager
extends Node
## Spreads Forward+ shader compilation over frames behind the boot screen.
##
## Forward+ compiles a material's shader variants on the render thread the
## first time a 3D render processes geometry that uses it, whether or not that
## geometry is visible. The staged sector setup keeps its 3D view off, so on a
## cold shader cache every material of the sector used to compile in the first
## frame that drew 3D: about 24 s on an integrated GPU with TAA, with Windows
## marking the window "Not responding".
##
## GameBoot's ShaderPump renders a tiny empty 3D view every frame. While the
## sector sets up, this node:
## - parks the geometry each setup step adds on one shared material, so the
##   pump's render compiles nothing new during the steps (a late step,
##   apply_graphics, still changes every material's texture filter, which
##   would make shaders compiled earlier obsolete);
## - after the last step, draws a proxy of each material group in the pump
##   and then gives the group back its own materials. A draw waits for its
##   shaders, so each frame compiles a batch of groups instead of queueing
##   everything on the worker threads, where the next main-thread wait for
##   any shader paid for all of it. The sector's setup ends when every group
##   is back.
##
## Parking sets the renderer's material override and overlay only. Nodes keep
## their own material_override and material_overlay, which restore() reapplies,
## so game code never sees the parking material.

## Groups whose proxies one frame draws. On a cold cache an integrated GPU
## spent about 1.5 s on a frame whether it drew 1 or 12 new shaders (32 took
## about 3 s), so frames draw several: one at a time took five times as long.
const START_GROUPS_PER_FRAME := 12
const MIN_GROUPS_PER_FRAME := 6
## Groups whose shaders are already cached are cheap, so batches can grow.
const MAX_GROUPS_PER_FRAME := 64
## Fewer groups follow a frame slower than this, more FAST_STREAK frames in a
## row faster than FAST. One fast frame said little: a batch after one took
## 4.7 s, close to the 5 s after which Windows calls the window unresponsive.
const SLOW_FRAME_MSEC := 2500
const FAST_FRAME_MSEC := 500
const FAST_STREAK := 2

## Tests force the stager in headless runs, which normally skip it.
static var forced: bool = false
## Shared and never freed: freeing a material whose pipelines are still
## compiling waits for them on the main thread.
static var parking: StandardMaterial3D

var sector: Node
## Instance ids of geometry already parked.
var known: Dictionary = {}
## Parked geometry, grouped by the materials it draws with, oldest first.
var groups: Array[Array] = []
var group_index: Dictionary = {}
var restored_groups: int = 0
var per_frame: int = START_GROUPS_PER_FRAME
## Groups whose proxies the pump draws this frame, and those proxies.
var staged: Array[Array] = []
var proxies: Array[Node] = []
## A frame has been drawn since the proxies were added.
var drawn: bool = false
var last_drawn_usec: int = 0
var slowest_frame_usec: int = 0
var fast_frames: int = 0
## The finished staging has been recorded for later starts.
var recorded: bool = false


## Rendered Forward+ desktop starts whose boot screen runs a ShaderPump: none
## on Compatibility, which compiles at draw time only, or once a staged setup
## has filled the shader cache (see ShaderPump).
static func wanted() -> bool:
	return forced or (RenderPipeline.cinematic() and DisplayServer.get_name() != "headless"
		and not OS.has_feature("web") and is_instance_valid(ShaderPump.current))


static func parking_material() -> StandardMaterial3D:
	if parking == null:
		parking = StandardMaterial3D.new()
		parking.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return parking


func _init(owner_sector: Node = null) -> void:
	sector = owner_sector
	name = "ShaderStager"


func _enter_tree() -> void:
	RenderingServer.frame_post_draw.connect(on_frame_drawn)


func _exit_tree() -> void:
	RenderingServer.frame_post_draw.disconnect(on_frame_drawn)
	for proxy in proxies:
		if is_instance_valid(proxy):
			proxy.queue_free()
	proxies.clear()


## Parks the geometry added since the last call. Call it after each setup step.
func capture() -> void:
	var material := parking_material().get_rid()
	for node in sector.find_children("*", "GeometryInstance3D", true, false):
		var instance := node as GeometryInstance3D
		var id := instance.get_instance_id()
		if known.has(id):
			continue
		known[id] = true
		var key := BrowserWarmup.material_key(instance)
		if not group_index.has(key):
			group_index[key] = groups.size()
			groups.append([])
		groups[group_index[key]].append(instance)
		RenderingServer.instance_geometry_set_material_override(instance.get_instance(), material)
		RenderingServer.instance_geometry_set_material_overlay(instance.get_instance(), RID())


## Gives the next material groups back their materials. With a pump, each
## group's proxy is drawn in the pump first: that draw waits for the group's
## shaders, so their compilation lands in that frame instead of piling up on
## the worker threads, and the group comes back once it has been drawn. The
## number of groups per frame halves after a frame slower than SLOW_FRAME_MSEC
## and doubles after FAST_STREAK frames faster than FAST_FRAME_MSEC.
func advance() -> void:
	var pump := ShaderPump.current
	if not staged.is_empty():
		if is_instance_valid(pump) and not drawn:
			return
		for group: Array in staged:
			restore(group)
		staged.clear()
		for proxy in proxies:
			if is_instance_valid(proxy):
				proxy.queue_free()
		proxies.clear()
	if restored_groups >= groups.size() and not groups.is_empty() and is_instance_valid(pump) and not recorded:
		# Every material of this sector has been drawn with these effects.
		recorded = true
		ShaderPump.record_compiled(pump.effects)
	if slowest_frame_usec > 0 and slowest_frame_usec < FAST_FRAME_MSEC * 1000:
		fast_frames += 1
	elif slowest_frame_usec > 0:
		fast_frames = 0
	if slowest_frame_usec > SLOW_FRAME_MSEC * 1000:
		per_frame = maxi(per_frame / 2, MIN_GROUPS_PER_FRAME)
	elif fast_frames >= FAST_STREAK:
		per_frame = mini(per_frame * 2, MAX_GROUPS_PER_FRAME)
		fast_frames = 0
	slowest_frame_usec = 0
	for i in per_frame:
		if restored_groups >= groups.size():
			break
		var group: Array = groups[restored_groups]
		groups[restored_groups] = []
		restored_groups += 1
		staged.append(group)
		if is_instance_valid(pump):
			for instance: Variant in group:
				var proxy := proxy_for(instance)
				if proxy != null:
					pump.stage.add_child(proxy)
					proxies.append(proxy)
					break
	drawn = false
	if not is_instance_valid(pump):
		# Nothing to wait for: the groups come back now.
		for group: Array in staged:
			restore(group)
		staged.clear()


## Tracks the slowest frame since the current groups were staged.
func on_frame_drawn() -> void:
	var now := Time.get_ticks_usec()
	if last_drawn_usec > 0:
		slowest_frame_usec = maxi(slowest_frame_usec, now - last_drawn_usec)
	last_drawn_usec = now
	drawn = true


## A mesh with an instance's mesh and materials, scaled to fit in front of the
## pump's camera; null when the instance draws no mesh of its own.
static func proxy_for(instance: Variant) -> MeshInstance3D:
	if not is_instance_valid(instance):
		return null
	var geometry := instance as GeometryInstance3D
	var mesh: Mesh = null
	var materials: Array[Material] = []
	if geometry is MeshInstance3D:
		mesh = (geometry as MeshInstance3D).mesh
		if mesh != null:
			for surface in mesh.get_surface_count():
				materials.append((geometry as MeshInstance3D).get_active_material(surface))
	elif geometry is MultiMeshInstance3D and (geometry as MultiMeshInstance3D).multimesh != null:
		mesh = (geometry as MultiMeshInstance3D).multimesh.mesh
	elif geometry is GPUParticles3D:
		mesh = (geometry as GPUParticles3D).draw_pass_1
	elif geometry is CPUParticles3D:
		mesh = (geometry as CPUParticles3D).mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var proxy := MeshInstance3D.new()
	proxy.name = "Proxy"
	proxy.mesh = mesh
	for surface in materials.size():
		if materials[surface] != null:
			proxy.set_surface_override_material(surface, materials[surface])
	proxy.material_override = geometry.material_override
	proxy.material_overlay = geometry.material_overlay
	var bounds := mesh.get_aabb()
	var extent := maxf(bounds.get_longest_axis_size(), 0.001)
	proxy.scale = Vector3.ONE / extent
	proxy.position = -bounds.get_center() / extent
	return proxy


func pending() -> bool:
	return restored_groups < groups.size() or not staged.is_empty()


## Groups restored and groups parked so far.
func progress() -> Vector2i:
	return Vector2i(restored_groups, groups.size())


## Restores everything still parked at once.
func release() -> void:
	for group: Array in staged:
		restore(group)
	staged.clear()
	while pending():
		restore(groups[restored_groups])
		groups[restored_groups] = []
		restored_groups += 1


static func restore(group: Array) -> void:
	# Untyped: geometry freed since it was parked is skipped.
	for instance: Variant in group:
		if not is_instance_valid(instance):
			continue
		var geometry := instance as GeometryInstance3D
		var override := geometry.material_override
		var overlay := geometry.material_overlay
		RenderingServer.instance_geometry_set_material_override(geometry.get_instance(), override.get_rid() if override != null else RID())
		RenderingServer.instance_geometry_set_material_overlay(geometry.get_instance(), overlay.get_rid() if overlay != null else RID())
