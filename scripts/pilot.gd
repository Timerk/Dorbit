class_name Pilot
extends SpaceShip

const INERTIA_REFERENCE_SPEED: float = 41.0 # Starter Waymark with its Ion engine.
const INERTIA_FALLOFF_SPEED: float = 40.0
const MIN_INERTIA_RATIO: float = 0.3
# Servers turn remote ships toward commanded angles no faster than this. Mouse
# easing completes ~95% of a turn in 0.2 s; 720°/s plus the allowance covers a
# 180° flick in that time, so honest steering is not visibly delayed.
const MAX_TURN_RATE: float = TAU * 2.0
const TURN_LATENCY_ALLOWANCE: float = 0.05 # One command interval absorbs jittered packets.
# Look past the port shoulder. The starter hull clears the launch pier and
# sits below the aiming line without rotating the pilot or the firing axis.
const ARM_POSITION := Vector3(-2.2, 3.2, 0.0)
const ARM_LENGTH := 14.0

@export var cruise_speed: float = 41.0
@export var boost_speed: float = 83.0
@export var acceleration: float = 40.0
@export var braking: float = 60.0
@export var counter_thrust: float = 80.0
@export_range(0.01, 0.2) var steering_response: float = 0.065
@export var mouse_sensitivity: float = 0.003

var energy: float = 100.0
var boosting: bool = false
var steering: bool = false
var camera: Camera3D
var arm: SpringArm3D
var station_walls: Array[AABB] = []
var chase_correction := Vector3.ZERO
var launch_eye := Transform3D.IDENTITY
var launch_attitude := Basis.IDENTITY
var launch_translation := Vector3.ZERO
var launch_fov := 75.0
var launch_blend := 0.0
const LAUNCH_BLEND_TIME := 0.62
var pending_look: Vector2 = Vector2.ZERO
var ship_model: String = "liberator"
var radiation_exposure: float = 0.0
var ammo: Dictionary = Ammunition.starter()
var ammo_type: String = "x1"
var laser_count: int = 1 # Offline starter fitting; server fittings update this.
var ammo_debit: Callable # Dedicated server commits consumption before firing.

var resource_boosts: Dictionary = {}
var laser_loadout: Array = []
var rockets := RocketWeapons.new()
var repair_seconds: float = 0.0
var repair_auto: bool = false
var repair_requested: bool = false
var robot_repairing: bool = false
var time_since_attack: float = 100.0
var extras_clock: float = 0.0
var repair_visual: RepairBotVisual
var exhaust: ShipExhaust
var hull_angular_velocity := Vector3.ZERO
var hull_offset := Vector3.ZERO # Local displacement from pivoting the model alone.
var boom_velocity := 0.0
var turn_budget: float = 0.0
## Facing used by simulate_input(). The server copies it to `rotation`; the
## owning client keeps its view in `rotation` instead.
var sim_rotation: Vector3 = Vector3.ZERO
## World-space render offset of the model and camera; see set_visual_offset().
var visual_offset: Vector3 = Vector3.ZERO


func firing_blocker(target: SpaceShip) -> String:
	var reason := super.firing_blocker(target)
	if reason.is_empty() and int(ammo.get(ammo_type, 0)) < laser_count:
		return "OUT OF AMMO / NEED %d ROUNDS / SELECT ANOTHER TYPE" % laser_count
	return reason


func spend_ammo() -> bool:
	if laser_count <= 0 or int(ammo.get(ammo_type, 0)) < laser_count:
		return false
	if ammo_debit.is_valid() and not ammo_debit.call():
		return false
	ammo[ammo_type] -= laser_count
	time_since_attack = 0.0
	repair_requested = false
	return true


func shot_damage(target: SpaceShip) -> float:
	var damage := super.shot_damage(target)
	if ResourceBoosts.remaining(resource_boosts, "lasers") > 0:
		damage = ResourceBoosts.laser_damage(laser_loadout, target is Alien, resource_boosts)
	return damage * int(Ammunition.TYPES[ammo_type]["multiplier"])


func set_ship_model(value: String) -> void:
	value = ShipCatalog.canonical(value)
	if ship_model == value:
		return
	ship_model = value
	if render_enabled and is_instance_valid(model):
		# A remote hull can still be on its short visual return from launch.
		model.get_parent().remove_child(model)
		model.queue_free()
		attach_model()
		if is_instance_valid(arm):
			arm.spring_length = ARM_LENGTH * chase_scale()
			arm.position = chase_position()


func attach_model() -> void:
	hull_angular_velocity = Vector3.ZERO
	hull_offset = Vector3.ZERO
	boom_velocity = 0.0
	model = ShipCatalog.model_scene(ship_model)
	add_child(model)
	SectorVisuals.configure_texture_filtering(model, SectorVisuals.texture_filtering_enabled(self))
	exhaust = ShipExhaust.attach(model, self)
	# One short-range fill for the local hull. Attach it to the visual model
	# so it follows prediction smoothing and leaves with the old ship.
	var sector := get_parent() as Sector
	if sector != null and sector.player == self:
		var fill := OmniLight3D.new()
		fill.name = "HullFill"
		fill.position = Vector3(-3.2, 3.8, 2.8)
		fill.light_color = Color("a6d9ff")
		fill.light_energy = 1.15
		fill.light_specular = 0.45
		fill.light_volumetric_fog_energy = 0.0
		fill.omni_range = 9.0
		model.add_child(fill)


func _ready() -> void:
	rockets.ship = self
	super._ready()
	if not render_enabled:
		return
	remove_child(model)
	model.queue_free()
	attach_model()
	arm = SpringArm3D.new()
	arm.position = chase_position()
	arm.rotation.x = -0.12
	arm.spring_length = ARM_LENGTH * chase_scale()
	arm.margin = 0.5
	arm.collision_mask = 1
	arm.add_excluded_object(get_rid())
	add_child(arm)
	camera = Camera3D.new()
	camera.fov = 75.0
	camera.far = 8500.0 # Distant campaign landmarks remain visible across the sector.
	# Only the local hull owns the chase view. A remote pilot or wingman
	# entering the tree must leave the active camera (including launch) alone.
	var sector := get_parent() as Sector
	camera.current = sector == null or sector.player == self
	arm.add_child(camera)
	if camera.current and get_parent().has_node("Outpost01"):
		for body in get_parent().get_node("Outpost01").get_children():
			if body is StaticBody3D:
				var box := body.get_child(0).shape as BoxShape3D
				# Only the hull cast handles this station. Mixing two different
				# pivots would snap back to a compressed arm on release.
				arm.add_excluded_object(body.get_rid())
				# Reserve space for the lens, shake and raised surface details.
				station_walls.append(AABB(body.global_position - box.size * 0.5, box.size).grow(0.7))


func _process(delta: float) -> void:
	if render_enabled and camera.current:
		arm.position = chase_position() + (model.position - hull_offset)
		if launch_blend > 0.0:
			# Restore the normal spring arm before solving this frame's collision.
			camera.transform = Transform3D(Basis.IDENTITY, Vector3.BACK * arm.get_hit_length())
			chase_correction = Vector3.ZERO
		if not station_walls.is_empty() and camera.get_parent() == arm:
			clear_station_camera(delta, get_real_velocity())
		if launch_blend > 0.0:
			settle_launch_eye(delta)
	if render_enabled and robot_repairing and not is_instance_valid(repair_visual):
		repair_visual = RepairBotVisual.new()
		add_child(repair_visual)


## Match the last shot's projected hull position and scale. The live pilot
## owns the camera immediately, so the first steering input turns both ends
## of the short arc and the last frame uses the ordinary chase solver.
func leave_launch_shot(shot: Camera3D, hull: Node3D, inside: bool) -> void:
	var view := global_basis.inverse() * shot.global_basis
	launch_attitude = global_basis.inverse() * hull.global_basis
	# Outside the bay carry the eye and hull together. Otherwise the sky
	# matches but the nearby pier jumps when the chase arm takes over.
	launch_translation = Vector3.ZERO if inside else hull.global_position - model.global_position
	if inside:
		# The model in the bay points away from the station. Preserve its
		# camera-relative pose without spinning the live hull through 180°.
		view = hull.global_basis.inverse() * shot.global_basis
		launch_attitude = Basis.IDENTITY
	var offset := shot.global_basis.inverse() * (shot.global_position - hull.global_position)
	launch_fov = shot.fov
	launch_eye = Transform3D(view, offset)
	launch_blend = LAUNCH_BLEND_TIME
	settle_launch_eye(0.0)


func settle_launch_eye(delta: float) -> void:
	launch_blend = maxf(0.0, launch_blend - delta)
	if MenuMotion.reduced or map_id != 0 or not alive:
		launch_blend = 0.0
	var weight := smoothstep(0.0, LAUNCH_BLEND_TIME, launch_blend)
	set_visual_offset(visual_offset)
	model.basis = Basis.IDENTITY.slerp(launch_attitude, weight)
	camera.fov = lerpf(75.0, launch_fov, weight)
	if launch_blend == 0.0:
		return
	var origin := model.global_position
	var chase := camera.global_basis
	var offset := chase.inverse() * (camera.global_position - origin)
	var view := chase.slerp(global_basis * launch_eye.basis, weight)
	var wanted := view * offset.lerp(launch_eye.origin, weight)
	var actual := slide_eye(origin, wanted)
	if not actual.is_equal_approx(wanted):
		view = Basis(Quaternion(wanted.normalized(), actual.normalized())) * view
	camera.global_transform = Transform3D(view, origin + actual)


## The shoulder pivot can start inside a bay wall, so a spring cast from
## there alone cannot protect the sightline. Slide the eye from the actual
## rendered hull along the nearest wall, preserving room to see the ship.
func slide_eye(origin: Vector3, offset: Vector3) -> Vector3:
	for step in 3:
		var nearest := INF
		var obstacle: AABB
		for wall in station_walls:
			var hit: Variant = wall.intersects_segment(origin, origin + offset)
			if hit != null and origin.distance_squared_to(hit) < nearest and not wall.has_point(origin):
				nearest = origin.distance_squared_to(hit)
				obstacle = wall
		if nearest == INF:
			return offset
		offset = clear_box(obstacle, origin, offset)
	# In a pocket the last extension may meet another wall. Prefer a
	# closer view to losing the hull, and never extend again here.
	for wall in station_walls:
		var hit: Variant = wall.intersects_segment(origin, origin + offset)
		if hit != null and not wall.has_point(origin):
			offset = (hit - origin) * 0.99
	return offset


## Either slide along the near face or just past a visible edge. In the
## latter case the plane through the edge and hull gives the smallest
## lateral correction, even when only grazing a corner.
static func clear_box(wall: AABB, origin: Vector3, offset: Vector3) -> Vector3:
	var shortest := INF
	var normal := Vector3.ZERO
	var plane := 0.0
	for i in 3:
		var face := clampf(origin[i], wall.position[i], wall.end[i]) - origin[i]
		if is_zero_approx(face):
			continue
		var outward := -signf(face)
		var penetration := (face - offset[i]) * outward
		if penetration < shortest:
			normal = Vector3.ZERO
			normal[i] = outward
			plane = -absf(face)
			shortest = penetration
		for j in 3:
			if j == i:
				continue
			for side in [-1.0, 1.0]:
				var edge := (wall.end[j] if side > 0 else wall.position[j]) - origin[j]
				if edge * side < 0:
					continue
				var n := Vector3.ZERO
				n[i] = outward * absf(edge)
				n[j] = side * absf(face)
				n = n.normalized()
				var slide := -offset.dot(n)
				if slide < shortest:
					normal = n
					plane = 0.0
					shortest = slide
	var tangent := offset.slide(normal)
	var depth := plane + 0.01
	if tangent.length() > 0.5 and tangent.length_squared() + depth * depth < 100.0:
		tangent = tangent.normalized() * sqrt(100.0 - depth * depth)
	return normal * depth + tangent


func clear_station_camera(delta: float, travel: Vector3) -> void:
	var origin := model.global_position
	var near_station := map_id == 0 and origin.distance_squared_to(Sector.STATION_POSITION) < 250.0 * 250.0
	if not near_station and chase_correction.is_zero_approx():
		return
	var ideal := arm.global_position + arm.global_basis.z * arm.get_hit_length() - origin
	var offset := ideal
	if near_station:
		# Start the turn before passing the edge of a pier at boost speed.
		# The final slide always uses the current pose, even after a correction.
		var desired := slide_eye(origin, ideal)
		if desired == ideal:
			desired = slide_eye(origin + (travel * 0.22).limit_length(8.0), ideal)
		offset += chase_correction.move_toward(desired - ideal, 50.0 * delta)
		offset = slide_eye(origin, offset)
	if offset.distance_squared_to(ideal) < 0.0001:
		if not chase_correction.is_zero_approx():
			camera.position = Vector3.BACK * arm.get_hit_length()
			camera.rotation = Vector3(0, 0, camera.rotation.z)
			chase_correction = Vector3.ZERO
		return
	chase_correction = offset - ideal
	camera.global_position = origin + offset
	var local := arm.global_basis.inverse() * offset
	var turn := Basis(Quaternion((arm.global_basis.inverse() * ideal).normalized(), local.normalized()))
	var angles := turn.get_euler()
	camera.rotation = Vector3(angles.x, angles.y, camera.rotation.z)


## Pinhole's narrow fuselage and paired drives need a closer eye. Move
## along the same sight line so the hull stays below and right of aim.
func chase_scale() -> float:
	return 0.73 if ship_model == "phoenix" else 1.0


func chase_position() -> Vector3:
	# Clear the pier in the launch shot, then ease back towards centre
	# with distance travelled. Standing still never moves the camera.
	if map_id != 0:
		return ARM_POSITION * chase_scale()
	var departure := smoothstep(5.0, 110.0, position.distance_to(Sector.SPAWN_POSITION))
	return (ARM_POSITION + Vector3.LEFT * 3.6 * (1.0 - departure)) * chase_scale()


func reset_health() -> void:
	super.reset_health()
	hull_angular_velocity = Vector3.ZERO
	boom_velocity = 0.0
	if is_instance_valid(arm):
		arm.spring_length = ARM_LENGTH * chase_scale()
	if is_instance_valid(model):
		model.position -= hull_offset
		hull_offset = Vector3.ZERO
		model.rotation = Vector3.ZERO
	repair_requested = false
	robot_repairing = false
	time_since_attack = 100.0
	pending_look = Vector2.ZERO
	radiation_exposure = 0.0
	rockets.unload()


func tick_combat(delta: float) -> void:
	super.tick_combat(delta)
	rockets.tick(delta)


func handle_mouse(event: InputEvent) -> void:
	if event.is_action("steer"):
		steering = event.is_action_pressed("steer")
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if steering else Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseMotion and steering:
		# Screen-relative motion is unaffected by viewport stretch or resolution.
		pending_look -= event.screen_relative * mouse_sensitivity
		pending_look.y = clampf(rotation.x + pending_look.y, -1.48, 1.48) - rotation.x


func release_mouse() -> void:
	steering = false
	pending_look = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func fly(delta: float) -> void:
	fly_command(delta, read_movement(), Input.is_action_pressed("boost"))


func read_movement() -> Vector3:
	return Vector3(
		Input.get_axis("strafe_left", "strafe_right"),
		Input.get_axis("move_down", "move_up"),
		Input.get_axis("forward", "backward")
	).limit_length()


func thrust_multiplier() -> float:
	# Fitted cruise speed gives braking and redirection consistent assistance
	# on clients and the server, including while boosting.
	var speed := maxf(cruise_speed, INERTIA_REFERENCE_SPEED)
	var inertia := MIN_INERTIA_RATIO + (1.0 - MIN_INERTIA_RATIO) * exp(
		-(speed - INERTIA_REFERENCE_SPEED) / INERTIA_FALLOFF_SPEED)
	return speed / INERTIA_REFERENCE_SPEED / inertia


func turn_toward(angles: Vector3, delta: float) -> void:
	# Clients predict their own facing; the server only follows it at a bounded rate.
	rotation = bounded_turn(rotation, angles, delta)


## Steps `from` toward `angles` within the turn budget, spending it.
func bounded_turn(from: Vector3, angles: Vector3, delta: float) -> Vector3:
	turn_budget = minf(turn_budget + MAX_TURN_RATE * delta, MAX_TURN_RATE * (delta + TURN_LATENCY_ALLOWANCE))
	var step := Vector2(angle_difference(from.y, angles.y), angles.x - from.x).limit_length(turn_budget)
	turn_budget -= step.length()
	return Vector3(clampf(from.x + step.y, -1.48, 1.48), wrapf(from.y + step.x, -PI, PI), 0.0)


func fly_command(delta: float, movement: Vector3, boost: bool) -> void:
	apply_look(delta)
	thrust(delta, movement, boost, global_basis)
	present_motion(delta, movement)


## Eases mouse motion over a few frames; remote ships receive the resulting angles.
func apply_look(delta: float) -> void:
	var look_step := pending_look * (1.0 - exp(-delta / steering_response))
	pending_look -= look_step
	rotation.y += look_step.x
	rotation.x = clampf(rotation.x + look_step.y, -1.48, 1.48)


## One networked input tick, run identically by the server and, when
## predicting and replaying, by the owning client: turn `sim_rotation` toward
## the requested facing within the turn limit, then thrust along it. The body
## moves with the simulation facing, so collision contacts match on both
## sides; the node's previous `rotation` is restored afterwards, so the
## owner's view can lead the turn-limited simulation facing during flicks.
func simulate_input(delta: float, movement: Vector3, boost: bool, facing: Vector3) -> void:
	sim_rotation = bounded_turn(sim_rotation, facing, delta)
	var view := rotation
	rotation = sim_rotation
	thrust(delta, movement, boost, Basis.from_euler(sim_rotation))
	rotation = view


func thrust(delta: float, movement: Vector3, boost: bool, facing: Basis) -> void:
	movement = movement.limit_length()
	boosting = boost and movement.length() > 0.1 and energy > 1.0
	if boosting:
		energy = maxf(0.0, energy - 28.0 * delta)
	else:
		energy = minf(100.0, energy + 18.0 * delta)
	var speed := boost_speed if boosting else cruise_speed
	var desired_velocity := facing * movement * speed
	var thrust_rate := acceleration
	# Keep world-space momentum through turns, with stronger assistance when stopping or reversing.
	if velocity.dot(desired_velocity) < 0.0:
		thrust_rate = counter_thrust
	elif desired_velocity.length_squared() < velocity.length_squared():
		thrust_rate = braking
	var next_velocity := velocity.move_toward(desired_velocity, thrust_rate * thrust_multiplier() * delta)
	# Assistance can shed or redirect momentum, but gaining speed retains the
	# original acceleration, including launch, boost and recovery after a turn.
	velocity = next_velocity.limit_length(velocity.length() + acceleration * delta)
	move_and_slide()


## Cosmetic banking, engine load and chase response. Never part of the simulation.
func present_motion(delta: float, movement: Vector3) -> void:
	# The skip arc owns the cosmetic attitude and lens only. The pilot's
	# transform, steering and thrust remain live for the entire handoff.
	if not render_enabled or launch_blend > 0.0:
		return
	camera.fov = lerpf(camera.fov, 83.0 if boosting else 75.0, delta * 3.0)
	movement = movement.limit_length()
	# The owner knows the speed error even on frames between physics ticks.
	# Cruise has no axial load. Assisted braking loads the opposite end.
	var travel := global_basis.transposed() * velocity
	var speed := boost_speed if boosting else cruise_speed
	var load_factor := clampf((travel.z - movement.z * speed) / 24.0, -1.0, 1.0)
	if camera.current:
		exhaust.drive_load = load_factor
		exhaust.yaw_load = 0.0
	var sector := get_parent() as Sector
	if not camera.current or (sector != null and sector.settings.reduce_motion):
		hull_angular_velocity = Vector3.ZERO
		model.position -= hull_offset
		hull_offset = Vector3.ZERO
		boom_velocity = 0.0
		arm.spring_length = ARM_LENGTH * chase_scale()
		model.rotation = Vector3(0, 0, lerp_angle(model.rotation.z, -movement.x * 0.23, delta * 5.0))
		return

	# The needle and slot drives lead the turn. On the broad hulls the
	# flight path still pulls the stern out after the pilot releases thrust.
	var drift := travel.x - movement.x * travel.length()
	var turn := clampf(pending_look.x / 0.09 - movement.z * drift / 26.0, -1.0, 1.0)
	var damping := 11.0
	var frequency := 10.0
	var boom_rate := 11.0
	var pivot := 0.8
	var bank := 0.48
	var pitch := 0.155
	var yaw := 0.095 * turn
	match exhaust.drive:
		ShipFinish.Drive.NEEDLE:
			damping = 16.5
			frequency = 26.0
			boom_rate = 21.0
			pivot = 0.58
			bank = 0.94
			pitch = 0.295
			yaw = 0.36 * turn
		ShipFinish.Drive.REACTOR, ShipFinish.Drive.TURBINE:
			var turbine := exhaust.drive == ShipFinish.Drive.TURBINE
			damping = (5.8 if turbine else 4.1) + 4.0 * (1.0 - smoothstep(0.0, 20.0, travel.length()))
			frequency = 4.7 if turbine else 5.2
			boom_rate = 5.5 if turbine else 7.5
			pivot = 1.0 if turbine else 1.32
			bank = 0.30 if turbine else 0.22
			pitch = 0.11 if turbine else 0.21
			# Carry the slip angle through braking. Below 31 m/s transfer
			# authority back to the steering jets as the ship comes to rest.
			var slip := drift / (0.36 * maxf(31.0, travel.length()))
			yaw = (-0.44 if turbine else -0.6) * clampf(pending_look.x / 0.13 + slip, -1.0, 1.0)
			turn += 0.49 * clampf(drift / 26.0, -1.0, 1.0)
	var roll := clampf(turn * bank - movement.x * 0.23, -bank, bank)
	var target := Vector3(load_factor * pitch, yaw, roll)
	swing_hull(delta, target, damping, frequency, pivot)
	# Change only the requested reach. The arm and station solver still
	# own clearance, with the same pivot, aim axis and unobstructed rest.
	var reach := (ARM_LENGTH + load_factor * 1.1) * chase_scale()
	var gap := arm.spring_length - reach
	var boom_slope := boom_velocity + gap * boom_rate
	var decay := exp(-boom_rate * delta)
	arm.spring_length = reach + (gap + boom_slope * delta) * decay
	boom_velocity = (boom_velocity - boom_slope * boom_rate * delta) * decay


## Exact underdamped response in radians. A needle crosses level and checks
## its roll once. A reactor swings around a point further forward, moving
## the heavy drive housings through a wider arc than the bridge.
func swing_hull(delta: float, target: Vector3, damping: float, frequency: float, pivot: float) -> void:
	var offset := model.rotation - target
	var initial := hull_angular_velocity
	var stiffness := damping * damping + frequency * frequency
	var decay := exp(-damping * delta)
	var c := decay * cos(frequency * delta)
	var s := decay * sin(frequency * delta) / frequency
	model.rotation = target + offset * c + (initial + damping * offset) * s
	hull_angular_velocity = initial * c - (damping * initial + stiffness * offset) * s
	var torque := (hull_angular_velocity.y - initial.y) / maxf(delta, 0.0001)
	exhaust.yaw_load = clampf(torque / (0.12 * stiffness), -1.0, 1.0)
	hull_offset = (model.basis.z - Vector3.BACK) * pivot
	model.position = global_basis.inverse() * visual_offset + hull_offset


## Draws the model and camera `offset` (world space) away from the simulated
## position. Owner prediction uses it to hide reconciliation corrections.
func set_visual_offset(offset: Vector3) -> void:
	visual_offset = offset
	if not render_enabled or not is_instance_valid(model):
		return
	var shift := launch_translation * smoothstep(0.0, LAUNCH_BLEND_TIME, launch_blend)
	var local := global_basis.inverse() * (offset + shift)
	model.position = local + hull_offset
	if is_instance_valid(arm):
		arm.position = chase_position() + local
