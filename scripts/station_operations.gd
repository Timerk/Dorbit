class_name StationOperations
extends Node
## Client presentation only. The physics manifest uses station-relative metres.
## The source geometry keeps its original units for the deck's surface finish.

const ORIGIN := Vector3(0, -6, -282)
const SCALE := 0.4
# Each group contains complete fittings. Structural sections and guide lights
# stay visible all the way to the map boundary. Ranges are in world metres.
const DISTANCES := [0.0, 525.0, 205.0, 105.0, 58.0]
const FREIGHT_RANGE := 260.0
# Authored berth Z -> first stop, second stop, travel seconds, start offset.
# Each bidirectional sled has an exclusive stretch of shoulder. It backs
# out of its loading stop without swinging its tail into the launch lane.
const RUNS := {
	# Rail side
	695: Vector4(704, 676, 3.8, 1.45),
	660: Vector4(633, 667, 5.2, 3.7),
	612: Vector4(624, 597, 4.1, 0.1),
	576: Vector4(515, 586, 8.3, 10.1),
	468: Vector4(502, 382, 13.5, 4.8),
	300: Vector4(230, 367, 16.8, 8.5),
	# Workshop side
	662: Vector4(648, 676, 4.7, 2.4),
	630: Vector4(637, 610, 3.9, 5.2),
	587: Vector4(536, 599, 7.6, 9.8),
	507: Vector4(523, 412, 14.4, 3.2),
}
const LOAD_TIME := 1.6
const HOVER_HEIGHT := 0.061

var sector: Sector
var elapsed := 0.0
var reduce_motion := false
var haulers: Array[Hauler] = []


class Hauler:
	var batch: MultiMesh
	var index: int
	var pose: Transform3D
	var run: Vector4

	func _init(fleet: MultiMesh, slot: int, berth: Transform3D) -> void:
		batch = fleet
		index = slot
		run = RUNS[roundi(berth.origin.z)]
		# Square the parked sleds up with the rails before dispatch.
		pose.basis = Basis.from_scale(berth.basis.get_scale())
		pose.origin.x = -15.3 if berth.origin.x > -20 else -34.3
		present(0.0)

	func swept_bounds() -> AABB:
		var stop := pose
		stop.origin.y = 0.0
		stop.origin.z = run.x
		var first := stop * batch.mesh.get_aabb()
		stop.origin.z = run.y
		return first.merge(stop * batch.mesh.get_aabb()).grow(HOVER_HEIGHT)

	func present(time: float) -> void:
		var leg := run.z + LOAD_TIME
		var t := fposmod(time + run.w, 2.0 * leg)
		var travel := smoothstep(0.0, run.z, fposmod(t, leg))
		pose.origin.z = lerpf(run.x, run.y, travel if t < leg else 1.0 - travel)
		pose.origin.y = HOVER_HEIGHT * sin(time * 2.7 + run.x)
		batch.set_instance_transform(index, pose)


func _process(delta: float) -> void:
	if reduce_motion or (sector and (sector.paused or sector.preflight)):
		return
	elapsed += delta
	for hauler in haulers:
		hauler.present(elapsed)


func dispatch(part: MultiMeshInstance3D) -> void:
	var source := part.multimesh
	var bounds := source.get_instance_transform(0) * source.mesh.get_aabb()
	for i in source.instance_count:
		var pose := source.get_instance_transform(i)
		var berth := roundi(pose.origin.z)
		if not RUNS.has(berth):
			bounds = bounds.merge(pose * source.mesh.get_aabb())
			continue # Heavy freight and the transfer yard remain at their loading stations.
		if part.multimesh == source:
			# Keep the packed scene pristine and share the underlying mesh.
			part.multimesh = source.duplicate()
		var hauler := Hauler.new(part.multimesh, i, pose)
		haulers.append(hauler)
		bounds = bounds.merge(hauler.swept_bounds())
	if part.multimesh != source:
		part.multimesh.custom_aabb = bounds.grow(0.1)


static func install(parent: Node3D) -> void:
	var docks := (load("res://assets/sector/tidal/docks.scn") as PackedScene).instantiate() as Node3D
	docks.position = ORIGIN
	docks.scale = Vector3.ONE * SCALE
	var operations := StationOperations.new()
	operations.name = "StationOperations"
	operations.sector = parent.get_parent() as Sector
	var hull := ShaderMaterial.new()
	hull.shader = preload("res://shaders/station_operations.gdshader")
	SurfaceKit.apply(hull)
	hull.set_shader_parameter("dust", preload("res://assets/sector/tidal/dust.webp"))
	hull.set_shader_parameter("mirror", preload("res://assets/sector/tidal/mirror.png"))
	hull.set_shader_parameter("sun_axis", Basis.from_euler(SectorVisuals.OUTPOST_SUN_ROTATION * (PI / 180.0)).z)
	var planet: Vector3 = SectorBackdrop.THEMES[0]["planet"]
	hull.set_shader_parameter("planet_axis", (planet - parent.position).normalized())
	var frame := hull.duplicate() as ShaderMaterial
	frame.set_shader_parameter("structural", true)
	for part: GeometryInstance3D in docks.get_children():
		var band: int = part.get_meta("band")
		var moving := part is MultiMeshInstance3D
		part.material_override = frame if band == 0 else hull
		if moving:
			operations.dispatch(part)
		part.visibility_range_end = FREIGHT_RANGE if moving else DISTANCES[band]
		part.visibility_range_end_margin = part.visibility_range_end * 0.08
		# Tiny fittings are expensive in each sun cascade and flicker in
		# motion. Only the structure, larger equipment and sleds cast.
		if band >= 2 and not moving:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(docks)
	var fittings := Node3D.new()
	fittings.name = "StationFittings"
	fittings.transform = docks.transform
	fittings.add_child(StationMarkings.build())
	parent.add_child(fittings)
	parent.add_child(operations)
	# Cool pad spill, tungsten work bays and reflected light at the drop-off.
	work_light(parent, Vector3(-28, 9, 701), Color("abdfff"), 2.8, 11)
	work_light(parent, Vector3(-41, 6, 685), Color("ffac60"), 4.0, 14)
	work_light(parent, Vector3(-39, 6, 715), Color("ff9c46"), 2.3, 10)
	work_light(parent, Vector3(-8, 10, 641), Color("ffcf8e"), 8.0, 22)
	work_light(parent, Vector3(25, 16, 660), Color("a7d4ff"), 7.0, 20)


static func work_light(parent: Node3D, at: Vector3, color: Color, power: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = ORIGIN + at * SCALE
	lamp.light_color = color
	lamp.light_energy = power
	lamp.omni_range = reach
	lamp.omni_attenuation = 1.6
	lamp.light_specular = 0.65
	lamp.light_volumetric_fog_energy = 0.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 65.0
	lamp.distance_fade_length = 65.0
	parent.add_child(lamp)
