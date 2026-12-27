class_name Pilot
extends SpaceShip

const INERTIA_REFERENCE_SPEED: float = 41.0 # Starter Waymark with its Ion engine.
const INERTIA_FALLOFF_SPEED: float = 40.0
const MIN_INERTIA_RATIO: float = 0.3
const DRIVE_ACCELERATION := 115.0
const DRIVE_BRAKING := 300.0
const DRIVE_LOCKOUT := 5.0
## Evasive burst: a short sideways slide on its own cooldown, paid from boost
## energy. Counted in flight inputs, so prediction replays it exactly.
const EVADE_GAIN := 55.0 # m/s above fitted cruise speed.
const EVADE_TICKS := 18
const EVADE_COOLDOWN := 150 # From the start of the burst, 2.5 s.
const EVADE_ENERGY := 25.0
# Servers turn remote ships toward commanded angles no faster than this. Mouse
# easing completes ~95% of a turn in 0.2 s; 720°/s plus the allowance covers a
# 180° flick in that time, so honest steering is not visibly delayed.
const MAX_TURN_RATE: float = TAU * 2.0
const TURN_LATENCY_ALLOWANCE: float = 0.05 # One command interval absorbs jittered packets.
# Look past the port shoulder. The starter hull clears the launch pier and
# sits below the aiming line without rotating the pilot or the firing axis.
const ARM_POSITION := Vector3(-2.2, 3.0, 0.0)
# Vertical degrees. 65 is about 97 across at 16:9; wider lenses shrink ships and
# stretch planets near the frame edges.
const CHASE_FOV: float = 65.0
const BOOST_FOV: float = 73.0

@export var cruise_speed: float = 41.0
@export var boost_speed: float = 83.0
@export var acceleration: float = 40.0
@export var braking: float = 60.0
@export var counter_thrust: float = 80.0
@export_range(0.01, 0.2) var steering_response: float = 0.065
@export var mouse_sensitivity: float = 0.003

var energy: float = 100.0
var boosting: bool = false
var cruising := false
var cruise_braking := false
var evade_ticks := 0
var evade_cooldown := 0
var evade_shown := 0 # Cooldown last presented; a jump up means a new burst.
var attack_locked := false # Owner snapshot of the server's outbound combat timer.
var steering: bool = false
var camera: Camera3D
var arm: SpringArm3D
var station_walls: Array[AABB] = []
var station_camera_bounds: AABB
var chase_correction := Vector3.ZERO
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
var turn_budget: float = 0.0
## Facing used by simulate_input(). The server copies it to `rotation`; the
## owning client keeps its view in `rotation` instead.
var sim_rotation: Vector3 = Vector3.ZERO
## World-space render offset of the model and camera; see set_visual_offset().
var visual_offset: Vector3 = Vector3.ZERO


func firing_blocker(target: SpaceShip) -> String:
	if cruising or cruise_braking:
		return "DISENGAGE CRUISE"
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
		remove_child(model)
		model.queue_free()
		attach_model()


func attach_model() -> void:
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
	arm.spring_length = 14.0
	arm.margin = 0.5
	arm.collision_mask = 1
	arm.add_excluded_object(get_rid())
	add_child(arm)
	camera = Camera3D.new()
	camera.fov = CHASE_FOV
	camera.far = SectorBackdrop.camera_far(map_id)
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
		# The far tower is hundreds of metres from the service anchor.
		# Include the whole footprint, shoulder, arm and boost look-ahead.
		for wall in station_walls:
			station_camera_bounds = station_camera_bounds.merge(wall) if station_camera_bounds.has_volume() else wall
		station_camera_bounds = station_camera_bounds.grow(arm.spring_length + 16.0)


func _process(delta: float) -> void:
	if render_enabled and camera.current:
		arm.position = chase_position() + model.position
		if not station_walls.is_empty() and camera.get_parent() == arm:
			clear_station_camera(delta, get_real_velocity())
	if render_enabled and robot_repairing and not is_instance_valid(repair_visual):
		repair_visual = RepairBotVisual.new()
		add_child(repair_visual)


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
	var near_station := map_id == 0 and station_camera_bounds.has_point(origin)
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


func chase_position() -> Vector3:
	# Clear the pier in the launch shot, then ease back towards centre
	# with distance travelled. Standing still never moves the camera.
	if map_id != 0:
		return ARM_POSITION
	var departure := smoothstep(5.0, 110.0, position.distance_to(Sector.SPAWN_POSITION))
	return ARM_POSITION + Vector3.LEFT * 3.6 * (1.0 - departure)


func reset_health() -> void:
	super.reset_health()
	cruising = false
	cruise_braking = false
	evade_ticks = 0
	evade_cooldown = 0
	attack_locked = false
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
		turn(event.screen_relative * mouse_sensitivity)


## Queue a turn in radians, right and down positive, for apply_look() to ease in.
func turn(amount: Vector2) -> void:
	pending_look -= amount
	pending_look.y = clampf(rotation.x + pending_look.y, -1.48, 1.48) - rotation.x


func release_mouse() -> void:
	steering = false
	pending_look = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func fly(delta: float) -> void:
	fly_command(delta, read_movement(), Input.is_action_pressed("boost"))


func read_movement() -> Vector3:
	return (Vector3(
		Input.get_axis("strafe_left", "strafe_right"),
		Input.get_axis("move_down", "move_up"),
		Input.get_axis("forward", "backward")
	) + GamepadInput.movement()).limit_length()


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


func drive_speed() -> float:
	return 240.0 + cruise_speed


func drive_available() -> bool:
	return alive and not GalaxyGates.is_arena(map_id) and not attack_locked and time_since_hit >= DRIVE_LOCKOUT and time_since_attack >= DRIVE_LOCKOUT


func evade_available() -> bool:
	return alive and evade_cooldown == 0 and energy >= EVADE_ENERGY and not cruising and not cruise_braking


## Slides along the held strafe direction, or to starboard without one. Forward
## thrust never picks the direction: it leaves the ship on the line of fire.
func start_evade(movement: Vector3, facing: Basis) -> void:
	var side := Vector3(movement.x, movement.y, 0.0)
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var direction := facing * side.normalized()
	velocity = velocity.slide(direction) + direction * (cruise_speed + EVADE_GAIN)
	energy -= EVADE_ENERGY
	evade_ticks = EVADE_TICKS
	evade_cooldown = EVADE_COOLDOWN


func fly_command(delta: float, movement: Vector3, boost: bool, cruise: bool = false, evade: bool = false) -> void:
	apply_look(delta)
	thrust(delta, movement, boost, global_basis, cruise, evade)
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
func simulate_input(delta: float, movement: Vector3, boost: bool, facing: Vector3, cruise: bool = false, evade: bool = false) -> void:
	sim_rotation = bounded_turn(sim_rotation, facing, delta)
	var view := rotation
	rotation = sim_rotation
	thrust(delta, movement, boost, Basis.from_euler(sim_rotation), cruise, evade)
	rotation = view


func thrust(delta: float, movement: Vector3, boost: bool, facing: Basis, cruise: bool = false, evade: bool = false) -> void:
	movement = movement.limit_length()
	evade_cooldown = maxi(0, evade_cooldown - 1)
	if evade and evade_available():
		start_evade(movement, facing)
	var was_driving := cruising or cruise_braking
	cruising = cruise and not boost and movement.length() > 0.1 and drive_available()
	cruise_braking = was_driving and not cruising and velocity.length() > cruise_speed + 0.01
	boosting = boost and not cruise_braking and movement.length() > 0.1 and energy > 1.0
	if boosting:
		energy = maxf(0.0, energy - 28.0 * delta)
	else:
		energy = minf(100.0, energy + 18.0 * delta)
	if evade_ticks > 0:
		# The burst keeps its velocity; ordinary braking recovers from it.
		evade_ticks -= 1
		move_and_slide()
		return
	var speed := boost_speed if boosting else cruise_speed
	if cruising or cruise_braking:
		# Shed excess drive speed before handing control back to normal flight.
		var target := facing * movement * (drive_speed() if cruising else cruise_speed)
		var rate := DRIVE_ACCELERATION if cruising else DRIVE_BRAKING
		velocity = velocity.move_toward(target, rate * delta)
		move_and_slide()
		return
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


## Cosmetic banking and boost field of view; never part of the simulation.
func present_motion(delta: float, movement: Vector3) -> void:
	if render_enabled:
		if evade_cooldown > evade_shown + 30: # Reconciling moves it by a few ticks only.
			CombatVfx.evade(self)
		evade_shown = evade_cooldown
		model.rotation.z = lerp_angle(model.rotation.z, -movement.limit_length().x * 0.23, delta * 5.0)
		camera.fov = lerpf(camera.fov, BOOST_FOV if boosting or cruising else CHASE_FOV, delta * 3.0)


## Draws the model and camera `offset` (world space) away from the simulated
## position. Owner prediction uses it to hide reconciliation corrections.
func set_visual_offset(offset: Vector3) -> void:
	visual_offset = offset
	if not render_enabled or not is_instance_valid(model):
		return
	var local := global_basis.inverse() * offset
	model.position = local
	if is_instance_valid(arm):
		arm.position = chase_position() + local
