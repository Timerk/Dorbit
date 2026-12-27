extends Node3D
## The Orchard, in flight metres. The three load rings carry a central
## evacuation lane and two combs of suspended lifeboats. No gameplay state.

const Geometry = SectorBackdrop.Geometry
enum { PEARL, COPPER, STEEL, GUIDE }

var sap: ShaderMaterial
var settings: GameSettings
var phase := 0.0


static func build(parent: Node3D) -> void:
	var ark := new()
	ark.name = "Orchard"
	ark.position = ExpeditionSites.HUBS[SectorMaps.LAST_LIGHT]
	parent.add_child(ark)
	var flight: Node = parent
	while flight and not flight is Sector:
		flight = flight.get_parent()
	if flight:
		ark.settings = flight.settings
	var hull := Geometry.new(true)
	spine(hull)
	for side: float in [-1, 1]:
		cradle(hull, side)
	var finishes := SectorBackdrop.palette()
	var pearl := finishes[PEARL] as StandardMaterial3D
	pearl.albedo_color = Color("ede6d4")
	pearl.albedo_texture = preload("res://assets/sector/freighter-panel-albedo.png")
	pearl.metallic = 0.32
	pearl.roughness = 0.53
	pearl.uv1_scale = Vector3.ONE / 81.0
	var copper := finishes[COPPER] as StandardMaterial3D
	copper.albedo_color = Color("cc6937")
	copper.roughness = 0.62
	copper.roughness_texture = preload("res://assets/sector/gantry-roughness.png")
	var steel := finishes[STEEL] as StandardMaterial3D
	steel.albedo_color = Color("485365")
	steel.albedo_texture = preload("res://assets/sector/gantry-panel-albedo.png")
	steel.uv1_triplanar = true
	steel.uv1_scale = Vector3.ONE / 40.0
	finishes[GUIDE] = SectorVisuals.material(Color("51c9e8"), true)
	hull.finish(ark, "Ark", Vector3.ZERO, Vector3.ZERO, finishes)
	ark.overgrow()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or (settings and settings.reduce_motion):
		return
	phase = fmod(phase + delta * 0.87, TAU)
	sap.set_shader_parameter("phase", phase)


func overgrow() -> void:
	var crown := Crown.new()
	# One taproot follows the central spine. The two principal stems feed
	# fans above the starboard lifeboats and trail back below the keel.
	crown.sweep(Vector3(185, 73, 412), Vector3(280, 21, 223),
		Vector3(271, -152, -188), Vector3(200, -85, -400), 48)
	# Young buds are growing through the starboard maintenance channel.
	# Keep them outside the flight lane even at full extension.
	for j in 2:
		var rail := Vector3(210, 0, 405 - 405 * j)
		var hold := rail + Vector3(-28, 62, -197)
		crown.sweep(rail, rail + Vector3(-65, 110, -128),
			rail + Vector3(0, 69, -295), rail + Vector3.FORWARD * 405, 15)
		crown.fan(hold, Vector3(-0.2, 0.81, -0.5), 57)
		crown.sweep(hold, hold + Vector3(0, -33, -74), hold + Vector3(8, -119, 41),
			rail + Vector3(0, -104, -95), 6)
	for end: float in [-1, 1]:
		var anchor := Vector3(205, 56, end * 398)
		var fork := Vector3(531, 303, end * 207)
		var heart := Vector3(90, -231, end * 414)
		crown.sweep(anchor, Vector3(249, 304, end * 517), Vector3(490, 101, end * 245), fork, 53)
		crown.sweep(anchor, Vector3(240, 392, end * 325), Vector3(500, 60, end * 389), fork, 23)
		crown.sweep(fork, Vector3(495, 252, end * 290), Vector3(642, 101, end * 361),
			Vector3(719, 185, end * 258), 14)
		crown.sweep(anchor, Vector3(282, -146, end * 533), Vector3(138, -246, end * 448), heart, 28)
		crown.sweep(heart, Vector3(-84, -328, end * 395), Vector3(-181, -149, end * 513),
			Vector3(-211, -8, end * 419), 25)
		crown.sweep(anchor, Vector3(470, -352, end * 417),
			Vector3(739, 202, end * 134), Vector3(855, 183, end * 270), 30)
		crown.sweep(Vector3(205, 109, end * 431), Vector3(128, 293, end * 494),
			Vector3(-51, 152, end * 500), Vector3(-181, 111, end * 411), 24)
		crown.fan(fork, Vector3(0.55, 1.0, end * 0.26), 484 if end > 0 else 328)
		crown.fan(Vector3(695, 139 + (96 if end < 0 else 0), end * 270), Vector3(1, 0.3, end * 0.25), 395)
		crown.fan(Vector3(78, -270, end * 350), Vector3(0.56, -1.0, end * 0.39), 337)
		crown.fan(Vector3(257, -20, end * 86), Vector3(0.44, -0.93, end * 0.24), 244)
		crown.fan(Vector3(-145, -160, end * 414), Vector3(-0.75, -0.57, end * 0.55), 118)
		crown.fan(Vector3(191, 110, end * 430), Vector3(0.7, 0.57, end * 0.87), 126)
	for i in 6:
		var foot := Vector3(316 + 82 * i, 160, 280)
		var point := foot + Vector3(52, -314 + 66 * sin(i * 3.8), 70 + 37 * cos(i * 2.4))
		crown.sweep(foot, foot + Vector3(16, 0, 183), point + Vector3(-97, 0, 30), point, 12)
		crown.fan(point, Vector3(0.36 + sin(i) * 0.42, -1.0, 0.31), 89 + i * 9)
	sap = ShaderMaterial.new()
	sap.shader = preload("res://shaders/orchard.gdshader")
	sap.set_shader_parameter("cuticle", preload("res://assets/sector/rock-albedo.png"))
	var tree := SectorVisuals.mesh(self, crown.mesh.commit(), Vector3.ZERO, sap)
	tree.name = "Crown"
	tree.extra_cull_margin = 18.0
	tree.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


class Crown:
	enum { STEM, FROND, SEED }
	const SIDES := 10
	var mesh := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)

	func fan(root: Vector3, direction: Vector3, reach: float) -> void:
		var axis := direction.normalized()
		var right := axis.cross(Vector3.BACK).normalized()
		var lift := right.cross(axis)
		for i in 7:
			var angle := TAU * i / 7.0 + root.y
			var outward := (right * cos(angle) + lift * sin(angle)) * reach
			var bend := axis * reach * (0.72 + 0.26 * cos(angle * 3.0))
			var tip := root + bend + outward * 0.54
			sweep(root, root + bend * 0.46 + outward * 0.15,
				tip - bend * 0.1 - outward * 0.34, tip, reach * 0.087, FROND, outward)
		var stalk := reach * axis
		sweep(root - stalk * 0.07, root + stalk * 0.18, root + stalk * 0.48, root + stalk * 0.62, reach * 0.063)
		sweep(root + stalk * 0.27, root + stalk * 0.30, root + stalk * 0.65,
			root + stalk * 0.79, reach * 0.115, SEED)

	# Sweep elliptical sections along a cubic. Carry a local frame along
	# the path so even a stem doubled back on itself has continuous veins.
	func sweep(a: Vector3, b: Vector3, c: Vector3, d: Vector3, width: float,
			kind := STEM, flex := Vector3.ZERO) -> void:
		var steps := 18 if kind == STEM else 9
		var axis := (b - a).normalized()
		var side := axis.cross(Vector3.RIGHT if absf(axis.z) > 0.95 else Vector3.BACK).normalized()
		var thin := 0.24 if kind == FROND else 1.0
		var delay := a.x * 0.014 + d.z * 0.007
		# Pack the signed opening direction and reach for the vertex shader.
		mesh.set_color(Color(0.5 + flex.x / 1000, 0.5 + flex.y / 1000, 0.5 + flex.z / 1000))
		for step in steps + 1:
			var t := float(step) / steps
			var center := a.bezier_interpolate(b, c, d, t)
			var forward := a.bezier_derivative(b, c, d, t).normalized()
			side = (Basis(Quaternion(axis, forward)) * side).normalized()
			axis = forward
			var u := side.rotated(axis, t * 1.8)
			var v := axis.cross(u)
			var radius := width * (1.0 - t * 0.49) * (0.92 + 0.095 * sin(t * 25.0))
			if kind == FROND:
				radius = width * sin(PI * t) * (1.35 - t * 0.8)
			elif kind == SEED:
				radius = width * sin(PI * t)
			if step == 0 or step == steps:
				radius = 0.0
			for i in SIDES + 1:
				var angle := TAU * i / SIDES
				var normal := (u * cos(angle) + v * sin(angle) / thin).normalized()
				if step == 0:
					normal = -axis
				elif step == steps:
					normal = axis
				mesh.set_normal(normal)
				mesh.set_uv(Vector2(float(i) / SIDES, t))
				mesh.set_uv2(Vector2(kind, delay))
				var flute := 1.0 + 0.105 * cos(angle * 5.0)
				mesh.add_vertex(center + radius * flute * (u * cos(angle) + v * sin(angle) * thin))
				if step > 0 and i > 0:
					var prev := count - SIDES - 1
					if step > 1:
						mesh.add_index(prev - 1)
						mesh.add_index(count - 1)
						mesh.add_index(prev)
					if step < steps:
						mesh.add_index(prev)
						mesh.add_index(count - 1)
						mesh.add_index(count)
				count += 1


static func spine(hull: Geometry) -> void:
	# Open, stepped compression rings with split inner runway lamps.
	for bay in 3:
		var z := float(bay - 1) * 405.0
		var radius := 240.0 if bay == 1 else 208.0
		for i in 20:
			var angle := TAU * i / 20
			var turn := Vector3(0, 0, angle)
			var radial := Vector3(-sin(angle), cos(angle), 0)
			var tangent := Vector3(radial.y, -radial.x, 0)
			var center := radial * radius + Vector3.BACK * z
			hull.box(center, Vector3(radius * 0.33, 54, 72), STEEL, turn)
			hull.box(center + radial * 26, Vector3(radius * 0.296, 30, 84), PEARL if i % 5 else COPPER, turn)
			hull.box(center - radial * 27, Vector3(radius * 0.305, 11, 85), COPPER, turn)
			hull.box(center - radial * 34, Vector3(radius * 0.25, 6, 9), GUIDE, turn)
			for end: float in [-1, 1]:
				var face := center + Vector3.BACK * end * 38
				hull.box(face, Vector3(40, 13, 11), PEARL, turn)
				hull.box(face - radial * 17, Vector3(55, 5, 6), GUIDE, turn)
			if i % 5 == 0:
				continue
			if bay == 1 and i % 5 in [2, 3]:
				for end: float in [-1, 1]:
					hull.tube(center, radial * 208 + Vector3.BACK * 405 * end, 12, STEEL)
					hull.tube(center - radial * 16, radial * 192 + Vector3.BACK * 405 * end, 4, COPPER)
			elif bay == 1:
				for end: float in [-1, 1]:
					hull.tube(center, radial * 208 + tangent * 62 * signf(sin(angle * 4)) + Vector3.BACK * 405 * end, 6, STEEL)

	# Continuous keel and command gallery, breaking the circular silhouette.
	for side: float in [-1, 1]:
		hull.box(Vector3(0, 251 * side, 0), Vector3(153, 85, 1000), STEEL)
		# Coaming and bands of small inspection windows on the bow.
		var bow := Vector3(0, 254 * side, 505)
		hull.box(bow, Vector3(166, 78, 62), PEARL)
		hull.box(bow + Vector3.BACK * 31, Vector3(138, 50, 16), STEEL)
		hull.box(bow + Vector3.BACK * 40, Vector3(124, 9, 6), COPPER)
		for row: float in [-1, 1]:
			for port in 12:
				if port in [3, 8]:
					continue
				hull.box(bow + Vector3((port - 5.5) * 10, row * 13, 40), Vector3(7, 3, 2), GUIDE)
		# Drive nozzles at the opposite end of the lane.
		for x: float in [-1, 1]:
			var mount := Vector3(x * 47, side * 265, -485)
			hull.tube(mount, mount + Vector3.FORWARD * 102, 39, PEARL)
			for ring: float in [21, 65, 98]:
				hull.tube(mount + Vector3.FORWARD * (ring - 9), mount + Vector3.FORWARD * ring, 43, COPPER)
			hull.tube(mount + Vector3.FORWARD * 101, mount + Vector3.FORWARD * 106, 34, STEEL)
			hull.tube(mount + Vector3.FORWARD * 105, mount + Vector3.FORWARD * 109, 21, GUIDE)
			hull.tube(mount + Vector3.FORWARD * 108, mount + Vector3.FORWARD * 113, 15, STEEL)
		for i in 7:
			var deck := Vector3(0, side * 290, (i - 3) * 140)
			hull.box(deck, Vector3(174, 49, 132), COPPER if i == 5 else PEARL)
			hull.box(deck + Vector3.UP * side * 26, Vector3(119, 8, 94), STEEL)
			for vent in 5:
				hull.box(deck + Vector3(0, side * 32, (vent - 2) * 16), Vector3(97, 6, 8), PEARL)
			var walkway := deck - Vector3.UP * side * 87
			hull.box(walkway, Vector3(100, 19, 122), STEEL)
			hull.box(walkway - Vector3.UP * side * 11, Vector3(49, 5, 96), PEARL)
			for mark in 3:
				hull.box(walkway + Vector3(0, -side * 15, (mark - 1) * 22), Vector3(36 - mark * 7, 4, 9), COPPER)
			for x: float in [-1, 1]:
				hull.box(deck + Vector3(x * 65, -side * 43, 0), Vector3(75, 38, 72), STEEL)
				hull.box(deck + Vector3(x * 68, -side * 78, 0), Vector3(21, 28, 134), PEARL)
				hull.box(deck + Vector3(x * 68, -side * 94, 0), Vector3(9, 6, 110), GUIDE)
				hull.box(deck + Vector3(x * 104, -side * 43, 0), Vector3(5, 6, 40), GUIDE)
	hull.box(Vector3(0, 344, 153), Vector3(122, 91, 359), PEARL)
	hull.box(Vector3(0, 394, 207), Vector3(201, 57, 134), STEEL)
	hull.box(Vector3(0, 423, 209), Vector3(220, 22, 146), COPPER)
	for window in 9:
		hull.box(Vector3((window - 4) * 19, 402, 275), Vector3(15, 8, 4), GUIDE)
	for x: float in [-40, 28, 52]:
		var antenna := Vector3(x, 430, 206)
		var tip := antenna + Vector3.UP * (85 + x)
		hull.tube(antenna, tip, 3, PEARL)
		hull.ball(tip, 4, GUIDE)


static func cradle(hull: Geometry, side: float) -> void:
	# Stringers connect both davits to each other and the centre hoop.
	hull.tube(Vector3(side * 210, 0, 405), Vector3(side * 210, 0, -405), 21, STEEL)
	for z in [-329, -197, -118, 118, 197, 329]:
		var joint := Vector3(side * 210, 0, z)
		hull.tube(joint - Vector3.BACK * 12, joint + Vector3.BACK * 12, 27, PEARL)
		hull.tube(joint - Vector3.BACK * 3, joint + Vector3.BACK * 3, 29, COPPER)
	hull.tube(Vector3(side * 833, 147, 263), Vector3(side * 833, 243, -263), 14, STEEL)
	# Forward and aft davits. Consecutive rows are staggered in height and depth.
	for row in 2:
		var root := Vector3(157 * side, 147 + row * 96, 263 - 526 * row)
		hull.tube(root, Vector3(113 * side, 183, 405 - 810 * row), 38, STEEL)
		hull.box(root + Vector3(side * 321, 0, 0), Vector3(763, 59, 85), STEEL)
		hull.tube(Vector3(0, 285, root.z), root + Vector3(side * 341, 0, 0), 16, COPPER)
		hull.tube(Vector3(side * 210, 0, root.z), root + Vector3(side * 79, 0, 0), 17, PEARL)
		hull.box(Vector3(side * 210, 0, root.z), Vector3(71, 68, 96), COPPER)
		for slot in 7:
			var socket := root + Vector3(side * (157 + slot * 82), 0, 0)
			hull.box(socket, Vector3(78, 39, 98), COPPER if slot % 3 == 0 else PEARL)
			hull.box(socket + Vector3.UP * 38, Vector3(61, 23, 55), PEARL)
			for face: float in [-1, 1]:
				hull.box(socket + Vector3(0, 0, 50 * face), Vector3(54, 17, 5), STEEL)
				for strip in 3:
					hull.box(socket + Vector3(14 * (strip - 1), 1, 53 * face), Vector3(9, 4, 3), GUIDE)
			if row == 0 and slot == (5 if side > 0 else 2):
				continue
			lifeboat(hull, socket, 65.0 + 34.0 * ((slot + row) % 3))
		var tip := root + Vector3(side * 702, 0, 0)
		hull.box(tip, Vector3(45, 99, 123), COPPER)
		hull.box(tip + Vector3.UP * 78, Vector3(18, 110, 30), STEEL)
		for i in 4:
			var pad := tip + Vector3(0, 73 + i * 19, 0)
			hull.box(pad, Vector3(69, 7, 102), PEARL)
		hull.ball(tip + Vector3.UP * 141, 6, GUIDE)
		hull.tube(tip, tip + Vector3.RIGHT * side * 134, 6, PEARL)
		hull.ball(tip + Vector3.RIGHT * side * 134, 8, GUIDE)


static func lifeboat(hull: Geometry, socket: Vector3, drop: float) -> void:
	var head := socket + Vector3.DOWN * drop
	for side: float in [-1, 1]:
		var hook := Vector3(side * 14, 0, 0)
		hull.tube(socket + hook, head + hook, 4, STEEL)
	hull.tube(head, head + Vector3.DOWN * 160, 25, STEEL)
	hull.tube(head, head + Vector3.DOWN * 22, 34, COPPER)
	hull.tube(head + Vector3.DOWN * 25, head + Vector3.DOWN * 31, 26, GUIDE)
	hull.ball(head + Vector3.DOWN * 155, 25, PEARL)
	for i in 4:
		var angle := i * PI * 0.5
		var radial := Vector3(sin(angle), 0, cos(angle))
		var plate := head + Vector3.DOWN * 90 + radial * 24
		hull.box(plate, Vector3(34, 111, 19), PEARL, Vector3(0, angle, 0))
		hull.box(plate + radial * 10, Vector3(17, 73, 4), STEEL, Vector3(0, angle, 0))
		for port in 6:
			hull.box(plate + radial * 13 + Vector3.UP * (port - 2.5) * 10,
				Vector3(9, 5, 3), GUIDE, Vector3(0, angle, 0))
	hull.tube(head + Vector3.DOWN * 143, head + Vector3.DOWN * 154, 30, COPPER)
