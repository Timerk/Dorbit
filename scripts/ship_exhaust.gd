class_name ShipExhaust
extends Node3D
## Presentation-only ion drive plumes. The local pilot supplies axial load.
## Remote pilots infer thrust from rendered motion without extra network state.
## Each nozzle has a short hot plume at the nozzle plus a short, faint trail ribbon of
## the gas it left behind, which bends along the arc just flown, tapers and frays.

const PLUME_SHADER := preload("res://shaders/ion_exhaust.gdshader")
const TRAIL_SHADER := preload("res://shaders/engine_trail.gdshader")
const THROAT_SHADER := preload("res://shaders/drive_throat.gdshader")
const IDLE_THROTTLE: float = 0.12 # Nozzles keep a faint glow while drifting or parked.
const CRUISE_THROTTLE: float = 0.3 # Holding cruise speed sustains a short plume.
const FULL_THRUST_ACCELERATION: float = 30.0 # Flight acceleration is 40 m/s².
const BOOST_RISE_RATE: float = 12.0
const BOOST_FALL_RATE: float = 3.0
const BOOST_HOLD: float = 0.25 # Remote energy only updates with each snapshot.
const REVERSE_FADE_START: float = 1.0 # Ignore small rendered drift near rest (m/s).
const REVERSE_FADE_END: float = 10.0 # Keep only a hot nozzle glow in sustained reverse.
const TELEPORT_SPEED: float = 400.0 # Rescues, jumps and corrections reset tracking.
const BOOST_GLOW_TINT := Color(0.62, 0.9, 1.0) # Hotter, whiter blue; stays in the engine's family.
const MAX_BEND: float = 0.3 # Plume tail offset limit, as a fraction of plume length.
const TRAIL_STEP: float = 1.0 / 30.0 # History spacing; the trail head always sits on the nozzle.
const TRAIL_POINTS: int = 24 # History samples kept per nozzle.
# Trail length in nozzle radii at idle and full thrust; boost lengthens it further. About
# 10 m on a boosting Driftward: a short wisp from the chase camera, not a beam.
const TRAIL_IDLE_LENGTH: float = 6.0
const TRAIL_THRUST_LENGTH: float = 48.0
const TRAIL_BOOST_SCALE: float = 0.6
const TRAIL_WIDTH: float = 1.4 # Half width at the nozzle, in nozzle radii.
# Most of the screen height a trail may cover from its nozzle; see build_trail().
const TRAIL_SCREEN_REACH: float = 0.3
# Starboard collar position, gas displacement at full load and port radius
# in metres. Mirror across the hull, including Parallax's single upper pod.
const BRAKE_PORTS := {
	"phoenix": [Vector3(0.45, -0.55, 1.04), Vector3(0.64, -0.24, -0.78), 0.065],
	"liberator": [Vector3(1.34, 0.11, 2.56), Vector3(1.22, 0.0, -0.96), 0.115],
	"piranha": [Vector3(0.70, -0.18, 2.67), Vector3(1.14, -0.32, -0.91), 0.085],
	"nostromo": [Vector3(1.33, 0.29, 2.40), Vector3(1.46, 0.08, -1.32), 0.18],
	"bigboy": [Vector3(0.72, 0.18, 2.21), Vector3(1.52, -0.13, -1.12), 0.145],
	"leonov": [Vector3(0.77, -0.51, 2.71), Vector3(1.47, 0.0, -1.10), 0.12],
	"vengeance": [Vector3(2.00, -0.78, 2.30), Vector3(1.02, -0.18, -1.12), 0.105],
	"spearhead": [Vector3(0.26, 0.85, 2.33), Vector3(1.16, 0.14, -1.24), 0.12],
	"goliath": [Vector3(0.33, -0.41, 2.26), Vector3(1.73, -0.36, -0.95), 0.105],
	"aegis": [Vector3(1.05, -0.64, 2.62), Vector3(1.32, 0.36, -1.32), 0.17],
	"defcom": [Vector3(0.70, -0.32, 2.10), Vector3(1.27, 0.22, -1.22), 0.125],
	"yamato": [Vector3(1.80, 0.72, 2.08), Vector3(1.24, 0.13, -1.08), 0.13],
}

static var _trail_surface: ShaderMaterial
static var _throat_surface: ShaderMaterial

var ship: Pilot
var drive: ShipFinish.Drive
var ion_color: Color
var lens_color: Color
var jet_scale: Vector3 # Width, length and height relative to the round jet.
var ribbon_width: float
var core_spacing: float # Offset from ribbon centre to either bright streamline.
# Rates in inverse seconds. Heat at the lens responds to boost independently.
var rise_rate: float
var fall_rate: float
var boost_rise := BOOST_RISE_RATE
var boost_fall := BOOST_FALL_RATE
var boost_hold := BOOST_HOLD
var bend_rate: float
var gas_speed: float # Metres per second through the hot neck.
var trail_life: float # Seconds of attitude history visible in a turn.
var trail_taper: float # Fraction of head width left at the tip.
var trail_reach: float = 1.0
var core_length: float = 0.38 # Fraction of the wake occupied by the hot stream.
var throttle: float = IDLE_THROTTLE
var boost: float = 0.0
var drive_load: float = NAN # Signed speed error from the local pilot only.
var yaw_load := 0.0 # Signed torque requested by the cosmetic attitude controller.
var differential := 0.0 # Share of thrust redirected into the opposite collar.
var brake: float = 0.0
var brake_mount: Vector3
var brake_throw: Vector3
var brake_jets: Array[MeshInstance3D] = []
var nozzles: Array[Vector4] = [] # Model-space position and nozzle radius.
var plumes: Array[MeshInstance3D] = []
var flares: Array[MeshInstance3D] = []
var engine_light: OmniLight3D # Lights the aft hull on High effects.
var plume_surface := ShaderMaterial.new()
var tracking: bool = false
var last_position: Vector3
var last_energy: float
var boost_clock: float = 0.0
var forward_speed: float = 0.0
var forward_acceleration: float = 0.0
var last_basis: Basis
var turn: Vector2 = Vector2.ZERO # Smoothed turn rate swinging the plume, exhaust-local x and y, rad/s.
var slip: Vector2 = Vector2.ZERO # Smoothed sideways velocity, exhaust-local x and y, m/s.
var trail: MeshInstance3D
var trail_mesh := ArrayMesh.new()
var trail_clock: float = 0.0
## Per nozzle: the gas drift (world, aft) at emission, emission times and (throttle, boost).
var histories: Array[Dictionary] = []
## The last built trail per nozzle: centreline from the nozzle back, and half widths.
var centerlines: Array[PackedVector3Array] = []
var half_widths: Array[PackedFloat32Array] = []


static func attach(model: Node3D, pilot: Pilot) -> ShipExhaust:
	var exhaust := ShipExhaust.new()
	exhaust.ship = pilot
	exhaust.drive = ShipFinish.DRIVES[ShipCatalog.canonical(pilot.ship_model)]
	exhaust.name = "Exhaust"
	for entry: Array in ShipCatalog.info(pilot.ship_model).get("exhausts", []):
		exhaust.nozzles.append(Vector4(entry[0], entry[1], entry[2], entry[3]))
	model.add_child(exhaust)
	return exhaust


## Every ship shares the trail and throat materials. Drive settings travel
## with the instances so other pilots cannot recolor a live trail.
static func trail_material() -> ShaderMaterial:
	if _trail_surface == null:
		_trail_surface = ShaderMaterial.new()
		_trail_surface.shader = TRAIL_SHADER
		CombatVfx.tune_material("trail_material", _trail_surface)
	return _trail_surface


static func throat_material() -> ShaderMaterial:
	if _throat_surface == null:
		_throat_surface = ShaderMaterial.new()
		_throat_surface.shader = THROAT_SHADER
		_throat_surface.render_priority = -1 # Under the additive gas and combat flashes.
	return _throat_surface


func configure_drive() -> void:
	var neck_power := 0.75
	match drive:
		ShipFinish.Drive.SLOT:
			# A broad, flat jet between Waymark's horizontal exhaust petals.
			ion_color = Color("30baff")
			jet_scale = Vector3(1.13, 1.0, 0.56)
			rise_rate = 15.0
			fall_rate = 4.0
			bend_rate = 9.0
			gas_speed = 45.0
			trail_life = 0.38
			trail_taper = 0.31
			ribbon_width = 1.05
			core_spacing = 0.0
		ShipFinish.Drive.TURBINE:
			# A hollow annulus leaves two bright edges that converge downstream.
			ion_color = Color("538aff")
			jet_scale = Vector3(1.12, 0.84, 1.12)
			# The heavy rotor spools down slowly and leaves the longest turn arc.
			rise_rate = 8.0
			fall_rate = 2.5
			bend_rate = 4.5
			gas_speed = 30.0
			trail_life = 0.5
			trail_taper = 0.39
			core_length = 0.46
			neck_power = 1.55
			ribbon_width = 1.28
			core_spacing = 0.34
		ShipFinish.Drive.NEEDLE:
			if ship.ship_model == "yamato":
				# Driftward's diamond apertures feed a broader, divided amber wake.
				rise_rate = 10.0
				fall_rate = 2.8
				bend_rate = 5.5
				gas_speed = 36.0
				trail_life = 0.48
				trail_taper = 0.35
				neck_power = 1.1
				ion_color = Color("ff922c")
				jet_scale = Vector3(0.86, 0.88, 1.04)
				ribbon_width = 1.16
				core_spacing = 0.27
			else:
				# Narrow independent jets leave space between stacked nacelles.
				rise_rate = 24.0
				fall_rate = 7.0
				boost_rise = rise_rate
				boost_fall = fall_rate
				boost_hold = 0.08
				bend_rate = 16.0
				gas_speed = 68.0
				trail_life = 0.26
				trail_taper = 0.17
				core_length = 0.5
				neck_power = 0.48
				ion_color = Color("777fff")
				jet_scale = Vector3(0.66, 1.17, 0.87)
				ribbon_width = 0.72
				if ship.ship_model == "phoenix":
					# Give the two 6 cm ports a readable wake without enlarging the lenses.
					jet_scale = Vector3(0.82, 1.27, 0.96)
					ribbon_width = 1.08
					trail_reach = 1.25
					core_length = 0.65
				core_spacing = 0.0
		ShipFinish.Drive.REACTOR:
			# The green reactor feeds a compact mint-cyan wash.
			ion_color = Color("24e7cb")
			jet_scale = Vector3(1.05, 0.73, 0.93)
			# Fast ignition followed by a broad, slowly cooling wash.
			rise_rate = 19.0
			fall_rate = 2.7
			boost_rise = 7.0
			boost_fall = fall_rate
			bend_rate = 7.0
			gas_speed = 33.0
			trail_life = 0.43
			trail_taper = 0.37
			trail_reach = 0.82
			core_length = 0.28
			neck_power = 2.1
			ribbon_width = 1.19
			core_spacing = 0.19
	# Only Havenframe has a green reactor lens. Watchpost has blue optics.
	lens_color = Color("78ff67") if ship.ship_model == "aegis" else ion_color
	plume_surface.set_shader_parameter("neck_power", neck_power)
	plume_surface.set_shader_parameter("plume_color", ion_color)
	plume_surface.set_shader_parameter("boost_color", ion_color.lerp(BOOST_GLOW_TINT, 0.38))


func _ready() -> void:
	plume_surface.shader = PLUME_SHADER
	configure_drive()
	var cone := CylinderMesh.new()
	cone.top_radius = 1.0
	cone.bottom_radius = 1.0 # ion_exhaust.gdshader tapers and bends the tube.
	cone.height = 1.0
	cone.radial_segments = 12
	cone.rings = 10
	cone.cap_top = false
	cone.cap_bottom = false
	var sector := ship.get_parent() as Sector
	if ship.model == get_parent() and (sector == null or sector.player == ship):
		fit_brake_jets(cone)
	for nozzle in nozzles:
		var plume := SectorVisuals.mesh(self, cone, Vector3.ZERO, plume_surface)
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plume.rotation.x = -PI / 2.0 # The cone's wide +Y end sits on the nozzle; the tail extends aft (+Z).
		plume.set_instance_shader_parameter("seed", plumes.size() * 0.37)
		plumes.append(plume)
		# The flare quad sits just clear of the imported lens. Its
		# aperture banks with the housing and stays fixed as the gas expands.
		var lens := Vector3(nozzle.x, nozzle.y, nozzle.z + nozzle.w * 0.2)
		var flare := SectorVisuals.mesh(self, SectorVisuals.effect_resource("glow"), lens, throat_material())
		flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flare.scale = Vector3.ONE * nozzle.w * 4.0
		flare.set_instance_shader_parameter("drive", drive)
		flares.append(flare)
		histories.append({})
	clear_trail()
	if not nozzles.is_empty():
		var center := Vector3.ZERO
		var radius := 0.0
		for nozzle in nozzles:
			center += Vector3(nozzle.x, nozzle.y, nozzle.z)
			radius = maxf(radius, nozzle.w)
		engine_light = OmniLight3D.new()
		engine_light.name = "EngineLight"
		engine_light.position = center / nozzles.size() + Vector3(0, 0, radius * 2.0)
		engine_light.omni_range = maxf(radius * 14.0, 3.2)
		engine_light.omni_attenuation = 1.6
		engine_light.light_specular = 0.12
		engine_light.light_volumetric_fog_energy = 0.0
		add_child(engine_light)
		# The trail lives in world space: it is drawn where the gas was left, not
		# where the ship is now.
		trail = MeshInstance3D.new()
		trail.name = "Trail"
		trail.mesh = trail_mesh
		trail.material_override = trail_material()
		trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		trail.extra_cull_margin = 4.0
		trail.top_level = true
		add_child(trail)
		trail.global_transform = Transform3D.IDENTITY
		trail.set_instance_shader_parameter("seed", randf() * 10.0)
		trail.set_instance_shader_parameter("ion_color", ion_color)
		trail.set_instance_shader_parameter("core_spacing", core_spacing)
		trail.set_instance_shader_parameter("core_decay", 1.0 / core_length)
	present()


## These short forward-canted ports share the ion shader but leave no wake.
func fit_brake_jets(cone: CylinderMesh) -> void:
	var port: Array = BRAKE_PORTS[ShipCatalog.canonical(ship.ship_model)]
	brake_mount = port[0]
	brake_throw = port[1]
	var radius: float = port[2]
	for side: float in [-1.0, 1.0]:
		var mirror := Vector3(side, 1.0, 1.0)
		var jet := SectorVisuals.mesh(self, cone, brake_mount * mirror, plume_surface)
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.quaternion = Quaternion(Vector3.DOWN, brake_throw.normalized() * mirror)
		jet.scale = Vector3(radius, 1.0, radius)
		jet.set_instance_shader_parameter("seed", side * 0.73)
		jet.set_instance_shader_parameter("retro", true)
		brake_jets.append(jet)


func _process(delta: float) -> void:
	if delta > 0.0 and is_instance_valid(ship):
		track(delta)
		present()


func track(delta: float) -> void:
	# The drawn position, so hidden reconciliation corrections never pulse the plume.
	var location := ship.global_position + ship.visual_offset
	# One rendered frame can contain a whole physics step even on a fast display.
	# Only the discontinuity check needs this floor. Gas still ages in render time.
	var motion_window := maxf(delta, 1.0 / Engine.physics_ticks_per_second)
	if not tracking or location.distance_to(last_position) > TELEPORT_SPEED * motion_window:
		tracking = true
		drive_load = NAN
		yaw_load = 0.0
		differential = 0.0
		brake = 0.0
		last_position = location
		last_energy = ship.energy
		forward_speed = 0.0
		forward_acceleration = 0.0
		last_basis = global_basis.orthonormalized()
		turn = Vector2.ZERO
		slip = Vector2.ZERO
		clear_trail()
		return
	var speed := (location - last_position).dot(-ship.global_basis.z) / delta
	var smoothed := lerpf(forward_speed, speed, 1.0 - exp(-delta * 10.0))
	forward_acceleration = lerpf(forward_acceleration, (smoothed - forward_speed) / delta, 1.0 - exp(-delta * 8.0))
	forward_speed = smoothed
	# Turning and sideways drift, in this node's frame so model banking counts too.
	var current := global_basis.orthonormalized()
	var rotation_step := Quaternion(last_basis.inverse() * current)
	var spin := rotation_step.get_axis() * rotation_step.get_angle() / delta if rotation_step.get_angle() > 0.0001 else Vector3.ZERO
	var velocity := current.inverse() * (location - last_position) / delta
	var settle := 1.0 - exp(-delta * bend_rate)
	turn = turn.lerp(Vector2(spin.y, -spin.x), settle)
	slip = slip.lerp(Vector2(velocity.x, velocity.y), settle)
	last_basis = current
	last_position = location
	var was_boosting := boost_clock > 0.0
	# The pilot's own needle jets can cut promptly. Preserve the full hold
	# for remote drives, where snapshot gaps must not look like a release.
	var hold := boost_hold if is_instance_valid(ship.camera) and ship.camera.current else BOOST_HOLD
	boost_clock = hold if ship.boosting or ship.energy < last_energy - 0.001 else maxf(0.0, boost_clock - delta)
	last_energy = ship.energy
	var cruise := IDLE_THROTTLE + (CRUISE_THROTTLE - IDLE_THROTTLE) * clampf(forward_speed / maxf(ship.cruise_speed, 1.0), 0.0, 1.0)
	var target := maxf(cruise, clampf(forward_acceleration / FULL_THRUST_ACCELERATION, 0.0, 1.0))
	var boost_target := 1.0 if boost_clock > 0.0 else 0.0
	if boost_target > 0.0 and not was_boosting:
		CombatVfx.boost_burst(self)
	if boost_target > 0.0:
		# Use filtered travel, since remote velocity can be stale and fast displays
		# repeat poses between physics ticks. Boost heat stays independent of thrust.
		var reverse := smoothstep(REVERSE_FADE_START, REVERSE_FADE_END, -forward_speed)
		target = lerpf(1.0, IDLE_THROTTLE, reverse)
	# Keep reverse boost smooth even on fast-cutting drives at low frame rates.
	var release := minf(fall_rate, BOOST_FALL_RATE) if boost_target > 0.0 else fall_rate
	if not is_nan(drive_load):
		differential = lerpf(differential, yaw_load, 1.0 - exp(-delta * bend_rate * 2.0))
		# Transfer thrust to the collars as soon as the pilot brakes. The
		# lens and the gas already in the wake retain their own boost heat.
		var braking := smoothstep(0.05, 0.8, -drive_load)
		brake = lerpf(brake, braking, 1.0 - exp(-delta * (rise_rate if braking > brake else fall_rate * 2.0)))
		if not ship.boosting or braking > 0.0:
			target = maxf(lerpf(cruise, IDLE_THROTTLE, braking), drive_load)
			release = fall_rate * (1.0 + 2.5 * braking)
	throttle = lerpf(throttle, target, 1.0 - exp(-delta * (rise_rate if target > throttle else release)))
	boost = lerpf(boost, boost_target, 1.0 - exp(-delta * (boost_rise if boost_target > boost else boost_fall)))
	record_trail(delta)


## Positive yaw fires the port collar and the starboard main. Parallax
## steers on its collars alone since both main jets sit on its centreline.
func nozzle_power(nozzle: Vector4) -> float:
	var divert := maxf(0.0, -signf(nozzle.x) * differential)
	return lerpf(throttle, IDLE_THROTTLE, divert * 0.85)


func present() -> void:
	for jet in brake_jets:
		var side := signf(jet.position.x)
		var pressure := clampf(brake - side * differential, 0.0, 1.0)
		jet.visible = pressure > 0.025
		if jet.visible:
			var reach := brake_throw * (0.25 + 0.75 * pressure)
			jet.position = (brake_mount + reach * 0.5) * Vector3(side, 1.0, 1.0)
			jet.scale.y = reach.length()
			jet.set_instance_shader_parameter("throttle", pressure)
	var heat := 0.18 + 0.28 * boost
	var lens_tint := lens_color.lerp(BOOST_GLOW_TINT, heat)
	if engine_light != null:
		engine_light.visible = SectorVisuals.effects_quality(self) > 1
		engine_light.light_color = ion_color.lerp(BOOST_GLOW_TINT, heat)
		engine_light.light_energy = (0.23 + 1.6 * maxf(throttle, brake * 0.4)) * (1.0 + 0.45 * boost)
	for index in nozzles.size():
		var nozzle := nozzles[index]
		var power := nozzle_power(nozzle)
		# The cone is only the hot, collimated neck; the trail ribbon carries the length.
		var length := nozzle.w * (2.5 + 9.5 * power) * (1.0 + 0.3 * boost) * jet_scale.y
		var width := nozzle.w * (0.54 + 0.19 * power) * (1.0 + 0.12 * boost)
		plumes[index].position = Vector3(nozzle.x, nozzle.y, nozzle.z + length * 0.5)
		var radii := Vector2(jet_scale.x, jet_scale.z) * width
		plumes[index].scale = Vector3(radii.x, length, radii.y)
		plumes[index].set_instance_shader_parameter("bend", tail_offset(length) / radii)
		plumes[index].set_instance_shader_parameter("throttle", power)
		plumes[index].set_instance_shader_parameter("boost", boost)
		flares[index].set_instance_shader_parameter("tint", lens_tint)
		flares[index].set_instance_shader_parameter("opacity", lerpf(0.07, 0.47, power) + 0.16 * boost)
		flares[index].set_instance_shader_parameter("energy", lerpf(0.55, 0.93, power) + 0.15 * boost)
	build_trail()


## Where the tail of a plume `length` metres long has drifted from the nozzle axis,
## in this node's x and y. Gas leaves at gas_speed and keeps going where it was aimed,
## so turning swings the far end out and sideways motion leaves it behind.
func tail_offset(length: float) -> Vector2:
	var age := length / gas_speed
	return (-(turn * length + slip) * age * 0.5).limit_length(length * MAX_BEND)


## Trail length in metres for a nozzle at the current throttle and boost.
func trail_length(radius: float, power: float = throttle) -> float:
	var reach := lerpf(1.0, trail_reach, inverse_lerp(IDLE_THROTTLE, 1.0, power))
	return radius * reach * lerpf(TRAIL_IDLE_LENGTH, TRAIL_THRUST_LENGTH, power) * (1.0 + TRAIL_BOOST_SCALE * boost)


## Velocity of trail gas leaving a nozzle of `radius`, relative to the ship.
func gas_drift(radius: float, power: float) -> Vector3:
	return global_basis.z.normalized() * trail_length(radius, power) / trail_life


func clear_trail() -> void:
	for history in histories:
		history["drifts"] = PackedVector3Array()
		history["births"] = PackedFloat32Array()
		history["states"] = PackedVector2Array()
	trail_mesh.clear_surfaces()


## Samples each nozzle into its history: the direction gas left the nozzle in, at the
## speed that spreads it over trail_length() in trail_life.
func record_trail(delta: float) -> void:
	if histories.is_empty():
		return
	trail_clock += delta
	for index in nozzles.size():
		var history: Dictionary = histories[index]
		var drifts: PackedVector3Array = history["drifts"]
		var births: PackedFloat32Array = history["births"]
		var states: PackedVector2Array = history["states"]
		if births.is_empty() or trail_clock - births[births.size() - 1] >= TRAIL_STEP:
			var power := nozzle_power(nozzles[index])
			drifts.append(gas_drift(nozzles[index].w, power))
			births.append(trail_clock)
			states.append(Vector2(power, boost))
		# Drop gas older than the current lifetime, keeping one point past it to clip against.
		var expired := 0
		while expired + 1 < births.size() and (trail_clock - births[expired + 1] >= trail_life or births.size() - expired > TRAIL_POINTS):
			expired += 1
		if expired > 0:
			drifts = drifts.slice(expired)
			births = births.slice(expired)
			states = states.slice(expired)
		# Packed arrays copy on write, so store them back.
		history["drifts"] = drifts
		history["births"] = births
		history["states"] = states


## Rebuilds the trail ribbons: one camera-facing strip per nozzle from the live nozzle
## position back through its history. The shader turns each strip to face the camera.
## The trail travels with the ship: from the nozzle it steps back along the direction
## each sample of gas left in. Straight flight gives a straight trail; a turn gives a
## scaled-down copy of the arc just flown, in line with the nozzle and bending to the
## inside of the turn by the turn rate times trail_life. It depends only on the ship's
## attitude history, so speed estimates and snapshot corrections never distort it.
func build_trail() -> void:
	if trail == null:
		return
	trail_mesh.clear_surfaces()
	centerlines.clear()
	half_widths.clear()
	if not tracking or not is_inside_tree():
		return
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var camera := get_viewport().get_camera_3d()
	var screen_span := get_viewport().get_visible_rect().size.y * TRAIL_SCREEN_REACH
	for index in nozzles.size():
		var nozzle := nozzles[index]
		var history: Dictionary = histories[index]
		var drifts: PackedVector3Array = history["drifts"]
		var count := drifts.size()
		if count == 0:
			continue
		var births: PackedFloat32Array = history["births"]
		var states: PackedVector2Array = history["states"]
		# The head sits on the nozzle now; history runs newest to oldest behind it.
		var points := PackedVector3Array([to_global(Vector3(nozzle.x, nozzle.y, nozzle.z + nozzle.w * 0.3))])
		var ages := PackedFloat32Array([0.0])
		var power := nozzle_power(nozzle)
		var heats := PackedVector2Array([Vector2(power, boost)])
		var later_drift := gas_drift(nozzle.w, power)
		var later_age := 0.0
		for back in range(count - 1, -1, -1):
			var age := trail_clock - births[back]
			if age <= 0.0:
				continue
			# Trapezoid step along the drift directions; the last one stops at trail_life.
			var reached := minf(age, trail_life)
			var end_drift := later_drift.lerp(drifts[back], (reached - later_age) / maxf(age - later_age, 0.0001))
			points.append(points[points.size() - 1] + (later_drift + end_drift) * 0.5 * (reached - later_age))
			ages.append(reached)
			heats.append(states[back])
			if age >= trail_life:
				break
			later_drift = drifts[back]
			later_age = age
		# From the chase camera, a trail swinging out in a turn or running back towards
		# the lens sweeps across the frame. On screen, gas fades out by TRAIL_SCREEN_REACH
		# of the screen height from its nozzle, so the trail dissolves well before the edge.
		if camera != null and screen_span > 0.0 and not camera.is_position_behind(points[0]):
			var head := camera.unproject_position(points[0])
			var before := 0.0
			for step in range(1, points.size()):
				var behind := camera.is_position_behind(points[step])
				var reach := 1.0 if behind else head.distance_to(camera.unproject_position(points[step])) / screen_span
				if reach >= 1.0:
					var share := 0.0 if behind else clampf((1.0 - before) / maxf(reach - before, 0.0001), 0.0, 1.0)
					points[step] = points[step - 1].lerp(points[step], share)
					ages[step] = trail_life
					points.resize(step + 1)
					ages.resize(step + 1)
					heats.resize(step + 1)
					break
				ages[step] = maxf(maxf(ages[step], reach * trail_life), ages[step - 1])
				before = reach
		if points.size() < 2:
			continue
		var start := vertices.size()
		var widths := PackedFloat32Array()
		var last := points.size() - 1
		for step in points.size():
			var toward := (points[maxi(step - 1, 0)] - points[mini(step + 1, last)])
			if toward.length_squared() < 0.000001:
				toward = -global_basis.z
			var along := clampf(ages[step] / trail_life, 0.0, 1.0)
			var state := heats[step]
			var half_width := nozzle.w * TRAIL_WIDTH * ribbon_width * lerpf(1.0, trail_taper, along) * (0.7 + 0.3 * state.x) * (1.0 + 0.2 * state.y)
			widths.append(half_width)
			var heat := 0.25 + 0.75 * state.x
			for side in [-1.0, 1.0]:
				vertices.append(points[step])
				normals.append(toward.normalized())
				uvs.append(Vector2(along, side))
				uv2s.append(Vector2(half_width, heat))
				colors.append(Color(state.y, 0.0, 0.0))
			if step < last:
				var a := start + step * 2
				indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
		centerlines.append(points)
		half_widths.append(widths)
	if indices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	trail_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

