class_name BayDeparture
extends Camera3D
## A local departure shot over live flight. The server has already released
## the pilot at the normal spawn. Only a visual hull travels from the pad to
## that position, so the first control input can go straight to the pilot.

# Station-local points. PAD is on the deck, EXIT off its open starboard edge.
const PAD := Vector3(-12.0, -6.0, 0.8)
const EXIT := Vector3(9.0, -3.0, -16.0)
const CUT := 2.1
const DURATION := 4.25
const RELEASE := Vector3(15, 4, -10)

var pad_height: float
var turn_radius: float
var sector: Sector
var hull: Node3D
var drive: ShipExhaust
var service: BayService
var elapsed := 0.0
var destination: Vector3
var escort: Pilot
var escort_model: Node3D
var escort_drive: ShipExhaust
var escort_spawn: Transform3D
var escort_rest: Transform3D


static func play(client: Sector) -> void:
	if client.settings.reduce_motion or client.browser or client.departure != null:
		return
	client.departure = BayDeparture.new()
	client.departure.sector = client
	client.player.model.hide()
	client.hud.hide()
	client.add_child(client.departure)


func _ready() -> void:
	var pilot := sector.player
	destination = pilot.global_position
	turn_radius = outer_turn_radius(destination)
	far = pilot.camera.far
	process_priority = 10
	hull = ShipCatalog.model_scene(pilot.ship_model)
	hull.top_level = true
	add_child(hull)
	SectorVisuals.configure_texture_filtering(hull, SectorVisuals.texture_filtering_enabled(sector))
	pad_height = 0.18 - SectorVisuals.hull_bounds(hull).position.y
	drive = ShipExhaust.attach(hull, pilot)
	drive.set_process(false)
	drive.tracking = true
	service = BayService.new()
	service.top_level = true
	add_child(service)
	# Raking light keeps the dorsal panels readable through the turn.
	var fill := OmniLight3D.new()
	fill.position = Vector3(-2.8, 3.6, -2.0)
	fill.omni_range = 9.0
	fill.light_color = Color("bfdcff")
	fill.light_energy = 2.4
	fill.light_specular = 0.3
	fill.light_volumetric_fog_energy = 0.0
	hull.add_child(fill)
	make_current()
	frame(0.0)


func _input(event: InputEvent) -> void:
	# Don't consume the event. The normal flight bindings get this same press.
	if event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		finish()


func _process(delta: float) -> void:
	elapsed += delta
	var pilot := sector.player
	if elapsed >= DURATION or sector.paused or sector.preflight or not pilot.alive or pilot.map_id != 0 \
			or MenuMotion.reduced or not sector.session.active or not current \
			or not pilot.read_movement().is_zero_approx() or pilot.steering or GamepadInput.look() != Vector2.ZERO or pilot.boosting \
			or pilot.global_position.distance_to(destination) > 0.5:
		finish()
		return
	frame(delta)


## Enter the turn beyond the last reserved berth in our row, so the
## visual hull does not fly through a pilot already parked next door.
static func outer_turn_radius(berth: Vector3) -> float:
	var radius := 8.0
	for index in FlightSession.MAX_PLAYERS:
		for other: Vector3 in [FlightSession.station_berth(index + 1), FlightSession.alternate_berth(index)]:
			if is_equal_approx(other.y, berth.y):
				radius = maxf(radius, (other.x + 8.0 - berth.x) * 0.5)
	return radius


func frame(delta: float) -> void:
	var spool := smoothstep(0.12, 0.85, elapsed)
	if elapsed < CUT:
		lift_off()
	else:
		fly_to_berth()
	if is_instance_valid(escort):
		present_escort(delta)
	service.present(spool, hull.global_position - Sector.STATION_POSITION, drive.ion_color)
	drive.throttle = lerpf(ShipExhaust.IDLE_THROTTLE, 0.92, spool * (1.0 - smoothstep(CUT, DURATION, elapsed)))
	drive.record_trail(delta)
	drive.present()


func lift_off() -> void:
	var origin := Sector.STATION_POSITION
	var rise := smoothstep(0.1, 1.2, elapsed)
	var run := clampf((elapsed - 0.45) / (CUT - 0.45), 0.0, 1.0)
	var point := PAD.lerp(EXIT, run * run)
	point.y = lerpf(PAD.y + pad_height, EXIT.y, rise)
	# Crest over the sightline to the amber guide as we clear the rail.
	point.y += 1.75 * smoothstep(0.78, 1.25, elapsed) * (1.0 - smoothstep(1.48, CUT, elapsed))
	# Roll right after the wings clear the shoulder traffic.
	var bank := smoothstep(0.57, CUT, elapsed)
	var pitch := asin(RELEASE.normalized().y) * rise
	var yaw := atan2(-RELEASE.x, -RELEASE.z) * bank
	hull.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, -0.32 * bank)), origin + point)

	# An off-axis lens slides from the workshop to open space while keeping
	# the two towers upright. Raise the opening eye for taller hulls.
	var crane := run * run
	global_basis = Basis.IDENTITY
	global_position = origin + Vector3(-8.8, -4.18, 8.6).lerp(Vector3(0, -4.65, -1.2), crane)
	global_position.x -= 8.8 * crane * (1.0 - run)
	global_position.y += (pad_height - 0.7) * (1.0 - rise)
	global_position.z += maxf(0.0, pad_height - 0.7) * 3.2 * (1.0 - rise)
	var pan := smoothstep(0.0, 1.0, run)
	var width := 36.0 * 0.1 / lerpf(22.2, 17.0, pan)
	var shift := Vector2(-0.177, 0.063).lerp(Vector2(0.05, -0.01), pan)
	# Keep both pilots in frame on narrower windows and the full height
	# of the taller tower on ultrawide displays.
	var aspect := get_viewport().get_visible_rect().size.aspect()
	set_frustum(width * maxf(9.0 / 16.0, 1.0 / aspect), shift * width, 0.1, far)


func fly_to_berth() -> void:
	# Round the end of the apron, then make a level half turn above
	# the crossbeam. Both arcs meet heading +Z at the same speed.
	var t := (elapsed - CUT) / (DURATION - CUT)
	var point: Vector3
	var tangent: Vector3
	var radius := turn_radius
	var turn := destination + Vector3.RIGHT * radius
	var start := Sector.STATION_POSITION + EXIT
	var entry := turn + Vector3.RIGHT * radius
	var leg := 1.3
	if elapsed < CUT + leg:
		var u := (elapsed - CUT) / leg
		var a := start + RELEASE
		var b := entry + Vector3.FORWARD * 21.0
		point = start.bezier_interpolate(a, b, entry, u)
		tangent = start.bezier_derivative(a, b, entry, u).normalized()
	else:
		var u := (elapsed - CUT - leg) / (DURATION - CUT - leg)
		# Match the incoming Bezier speed, then coast to rest at the
		# authoritative spawn, facing down the flight axis.
		var speed := 3.0 * 21.0 / leg
		var arc := PI * smoothstep(0.0, 1.0, u) + speed / radius * (DURATION - CUT - leg) * u * (1.0 - u) * (1.0 - u)
		point = turn + radius * Vector3(cos(arc), 0, sin(arc))
		tangent = Vector3(-sin(arc), 0.0, cos(arc))
	var bank := lerpf(-0.32, 0.4, smoothstep(0.16, 0.72, t)) * (1.0 - smoothstep(0.75, 1.0, t))
	hull.global_transform = Transform3D(Basis.looking_at(tangent) * Basis(Vector3.BACK, bank), point)

	var chase := sector.player.camera
	var pan := smoothstep(0.0, 1.0, t)
	# Frame the turn with the workshop and guide still in view. Ease the
	# lateral pan ahead of the ship to clear the starboard habitat.
	var offset := Vector3(2, 4.5, 17).lerp(chase.global_position - destination, pan)
	global_position = point + offset
	look_at(point + tangent * 0.95 + Vector3.UP * 0.65)
	global_basis = global_basis.slerp(chase.global_basis, smoothstep(0.5, 1.0, t))
	set_perspective(lerpf(55.0, chase.fov, pan), chase.near, chase.far)


## Only stage a newly launched neighbor in the outside lane. Established
## traffic and pilots already flying must stay at their replicated poses.
func join_launch(peer: Pilot) -> void:
	if elapsed >= 1.0 or is_instance_valid(escort) or peer == sector.player \
			or not is_instance_valid(peer.model) or not peer.model.is_visible_in_tree() \
			or not peer.global_position.is_equal_approx(destination + Vector3.RIGHT * 6.0):
		return
	escort = peer
	escort_spawn = peer.global_transform
	stage_escort_model()


func stage_escort_model() -> void:
	escort_model = escort.model
	escort_rest = escort_model.transform
	escort_drive = escort.exhaust
	escort_drive.set_process(false)
	escort_drive.tracking = true
	escort_model.hide()


func present_escort(delta: float) -> void:
	if not escort.alive or not is_instance_valid(escort.model) \
			or not escort.is_visible_in_tree() or not escort.global_transform.is_equal_approx(escort_spawn):
		release_escort()
		return
	# Spawn precedes the public fitting snapshot. The pilot replaces and
	# frees the placeholder model when its equipped hull arrives.
	if escort.model != escort_model:
		stage_escort_model()
	# The second pilot enters above and ahead on the open side. Preserve
	# at least the berth separation while both hulls bank toward chase.
	var t := smoothstep(CUT, DURATION, elapsed)
	var spread := lerpf(15.0, 7.0, smoothstep(0.45, CUT, elapsed))
	var offset := Vector3(spread, 3.0, -5.0).lerp(escort_spawn.origin - destination, t)
	escort_model.global_transform = Transform3D(hull.global_basis, hull.global_position + offset) * escort_rest
	escort_model.show()
	escort_drive.throttle = lerpf(0.78, ShipExhaust.IDLE_THROTTLE, smoothstep(0.12, 0.94, t))
	escort_drive.record_trail(delta)
	escort_drive.present()


func release_escort() -> void:
	if is_instance_valid(escort_model):
		escort_model.transform = escort_rest
		escort_model.show()
	if is_instance_valid(escort_drive):
		escort_drive.tracking = false
		escort_drive.throttle = ShipExhaust.IDLE_THROTTLE
		escort_drive.clear_trail()
		if escort_drive.is_inside_tree():
			escort_drive.present()
		escort_drive.set_process(true)
	escort_drive = null
	escort_model = null
	escort = null


func _exit_tree() -> void:
	release_escort()


func finish() -> void:
	if is_queued_for_deletion():
		return
	release_escort()
	sector.player.model.show()
	sector.player.camera.make_current()
	sector.departure = null
	sector.hud.resume_from_bay()
	sector.main_menu.fx.end_launch()
	hide()
	queue_free()
