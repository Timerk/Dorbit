class_name StationOperations
extends RefCounted
## Client presentation only. The physics manifest uses station-relative metres.
## The source geometry keeps its original units for the deck's surface finish.

const ORIGIN := Vector3(0, -6, -282)
const SCALE := 0.4
# Each group contains complete fittings. Structural sections and guide lights
# stay visible all the way to the map boundary. Ranges are in world metres.
const DISTANCES := [0.0, 525.0, 205.0, 105.0, 58.0]
const FREIGHT_RANGE := 260.0


static func install(parent: Node3D) -> void:
	var docks := (load("res://assets/sector/tidal/docks.scn") as PackedScene).instantiate() as Node3D
	docks.position = ORIGIN
	docks.scale = Vector3.ONE * SCALE
	var hull := finish(false)
	var freight := finish(true)
	for part: GeometryInstance3D in docks.get_children():
		var band: int = part.get_meta("band")
		var moving := part is MultiMeshInstance3D
		part.material_override = freight if moving else hull
		part.visibility_range_end = FREIGHT_RANGE if moving else DISTANCES[band]
		part.visibility_range_end_margin = part.visibility_range_end * 0.08
		# Tiny fittings are expensive in each sun cascade and flicker in
		# motion. Only the structure, larger equipment and sleds cast.
		if band >= 2 and not moving:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(docks)
	# Cool pad spill, tungsten work bays and reflected light at the drop-off.
	work_light(parent, Vector3(-28, 9, 701), Color("abdfff"), 2.8, 11)
	work_light(parent, Vector3(-41, 6, 685), Color("ffac60"), 4.0, 14)
	work_light(parent, Vector3(-39, 6, 715), Color("ff9c46"), 2.3, 10)
	work_light(parent, Vector3(-8, 10, 641), Color("ffcf8e"), 8.0, 22)
	work_light(parent, Vector3(25, 16, 660), Color("a7d4ff"), 7.0, 20)


static func finish(moving: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/station_operations.gdshader")
	material.set_shader_parameter("freight", moving)
	return material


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
