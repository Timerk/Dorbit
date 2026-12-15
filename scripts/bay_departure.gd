class_name BayDeparture
extends Camera3D
## A local departure shot over live flight. The server has already released
## the pilot at the normal spawn. Only a visual hull travels from the pad to
## that position, so the first control input can go straight to the pilot.

const PAD := Vector3(0, -6.3, 1.0)
const EXIT := Vector3(0, -1.5, 23)
const CUT := 1.65
const DURATION := 3.65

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
var escort_ahead := false


## Carry the last visible pose across a skip. The replicated body still
## drives this pivot, so a moving neighbor responds to input throughout.
class EscortReturn extends Node3D:
	var peer: Pilot
	var attitude: Basis
	var translation: Vector3
	var formation: Vector3
	var berth: Vector3
	var elapsed := 0.0

	func begin(pilot: Pilot, pose: Transform3D, leader: Pilot) -> void:
		peer = pilot
		transform = peer.global_transform.affine_inverse() * pose
		attitude = basis
		translation = leader.launch_translation
		berth = peer.global_position - leader.global_position
		formation = pose.origin - leader.global_position - translation
		peer.add_child(self)
		peer.model.reparent(self, false)

	func _process(delta: float) -> void:
		if not is_instance_valid(peer.model) or peer.model.get_parent() != self:
			queue_free()
			return
		elapsed += delta
		if elapsed >= Pilot.LAUNCH_BLEND_TIME or not peer.alive or peer.map_id != 0 or MenuMotion.reduced:
			peer.model.reparent(peer, false)
			queue_free()
			return
		# Travel with the chase ship's launch offset. Rotate the formation
		# about that moving origin so the wing never has to catch up over
		# the bay. Only the visual offset follows this arc, in world space.
		var weight := smoothstep(0.0, Pilot.LAUNCH_BLEND_TIME, Pilot.LAUNCH_BLEND_TIME - elapsed)
		var shift := translation * weight + berth.slerp(formation, weight) - berth
		transform = Transform3D(Basis.IDENTITY.slerp(attitude, weight), peer.global_basis.inverse() * shift)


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
	far = pilot.camera.far
	process_priority = 10
	hull = ShipCatalog.model_scene(pilot.ship_model)
	hull.top_level = true
	add_child(hull)
	service = BayService.new()
	service.fit(hull, pilot.ship_model)
	SectorVisuals.configure_texture_filtering(hull, SectorVisuals.texture_filtering_enabled(sector))
	drive = ShipExhaust.attach(hull, pilot)
	drive.set_process(false)
	drive.tracking = true
	service.hull_size = SectorVisuals.destruction_size(pilot)
	service.top_level = true
	add_child(service)
	service.global_position = Sector.STATION_POSITION
	# Raking light from the bay mouth carries the hull detail through the turn.
	var fill := OmniLight3D.new()
	fill.position = Vector3(-2.8, 3.6, -2.0)
	fill.omni_range = 9.0
	fill.light_color = Color("bfdcff")
	fill.light_energy = 2.4
	fill.light_specular = 0.3
	fill.light_volumetric_fog_energy = 0.0
	hull.add_child(fill)
	for peer: Pilot in sector.session.ships.values():
		if Time.get_ticks_msec() - int(peer.get_meta("bay_launch_msec", -1000)) < 1000:
			join_launch(peer, true)
	make_current()
	frame(0.0)


func _input(event: InputEvent) -> void:
	# Don't consume the event. The normal flight bindings get this same press.
	if event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		finish(true)


func _process(delta: float) -> void:
	elapsed += delta
	var pilot := sector.player
	var steering := not pilot.read_movement().is_zero_approx() or pilot.steering or pilot.boosting
	if elapsed >= DURATION or sector.paused or sector.preflight or not pilot.alive or pilot.map_id != 0 \
			or MenuMotion.reduced or not sector.session.active or not current \
			or steering \
			or pilot.global_position.distance_to(destination) > 0.5:
		finish(steering and elapsed < DURATION)
		return
	frame(delta)


static func turn_progress(t: float) -> float:
	# Keep some approach speed through the last few metres of the bank.
	return t * (2.0 - t) - 0.14 * t * t * t * (1.0 - t)


static func lift_height(seconds: float) -> float:
	# A short hydraulic stroke takes the weight before thrust takes over.
	var stroke := smoothstep(0.06, 0.46, seconds)
	return PAD.y + 0.56 * stroke + (EXIT.y - PAD.y - 0.56) * smoothstep(0.41, CUT, seconds)


func frame(delta: float) -> void:
	if is_instance_valid(escort):
		present_escort(delta)
	var origin := Sector.STATION_POSITION
	var spool := smoothstep(0.12, 0.85, elapsed)
	var run := clampf((elapsed - 0.58) / (CUT - 0.58), 0.0, 1.0)
	if elapsed < CUT:
		# Lift off the lit pad, accelerating straight through the clear aperture.
		var point := origin + Vector3(0, lift_height(elapsed), lerpf(PAD.z, EXIT.z, run * run))
		# The nose lifts as the drives take the load, then levels out
		# before the exterior pass. The pad and exit poses stay fixed.
		var trim := smoothstep(0.41, 0.79, elapsed) * (1.0 - smoothstep(0.79, CUT, elapsed))
		hull.global_transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, 0.095 * trim), point)
		# Track toward the side wall as the ship accelerates. Establish its
		# rightward screen direction before cutting to the exterior broadside.
		var crane := smoothstep(0.0, 1.0, elapsed / CUT)
		var offset := Vector3(-4.4, 3.35, -7.6).lerp(Vector3(-11.4, 4.9, -8.0), crane)
		global_position = point + offset
		look_at(point + Vector3(0, 0.24 + 0.31 * crane, 0.38 + 1.27 * crane))
		fov = lerpf(53.0, 54.0, crane)
	else:
		# Cut on motion to the exterior. Leave along +Z and return along -Z,
		# matching the real ship and chase camera at the end of the turn.
		var t := (elapsed - CUT) / (DURATION - CUT)
		var u := turn_progress(t)
		var start := origin + EXIT
		var a := start + Vector3.BACK * 15.0
		var b := destination + Vector3.BACK * 15.0
		var point := start.bezier_interpolate(a, b, destination, u)
		var tangent := start.bezier_derivative(a, b, destination, u).normalized()
		var bank := sin(PI * u)
		hull.global_transform = Transform3D(Basis.looking_at(tangent).rotated(tangent, -0.32 * bank), point)
		var chase := sector.player.camera
		# Orbit independently of the accelerating ship's tangent. The camera
		# pans through the entire turn instead of catching up at the pier.
		var broadside := Vector3(-17, 8, 0)
		var lead := Vector3(0, 0.65, 1.8 if escort_ahead else -1.85)
		var opening := Basis.looking_at(lead - broadside)
		var pan := t * (1.5 - 0.5 * t * t)
		var angle := opening.slerp(chase.global_basis, pan)
		# Frame the formation in camera space. The lead climbs above the
		# second berth, so leave more headroom until the two drives level.
		var start_eye := opening.inverse() * broadside
		var end_eye := chase.global_basis.inverse() * (chase.global_position - destination)
		var eye := start_eye.lerp(end_eye, smoothstep(0.0, 1.0, t))
		if escort_ahead:
			eye.y += 0.9 * sin(PI * t) * (1.0 - t)
		global_transform = Transform3D(angle, point + angle * eye)
		fov = lerpf(46.0, chase.fov, smoothstep(0.0, 1.0, t))
	service.visible = elapsed < CUT
	if service.visible:
		service.present(elapsed, spool, hull.global_position - origin, drive.ion_color)
	drive.throttle = lerpf(ShipExhaust.IDLE_THROTTLE, 0.92, spool * (1.0 - smoothstep(CUT + 0.72, DURATION + 0.61, elapsed)))
	drive.record_trail(delta)
	drive.present()


## Only stage a newly launched neighbor in the adjacent lane. Established
## traffic and pilots already flying must stay at their replicated poses.
func join_launch(peer: Pilot, ahead := false) -> void:
	var berth := destination + Vector3.RIGHT * (-6.0 if ahead else 6.0)
	if elapsed >= 1.0 or is_instance_valid(escort) or peer == sector.player \
			or not is_instance_valid(peer.model) or not peer.model.is_visible_in_tree() \
			or not peer.global_position.is_equal_approx(berth):
		return
	escort = peer
	escort_ahead = ahead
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
	if elapsed < CUT:
		return
	# The second hull emerges behind and above the first, climbing over
	# its turn. The final tangent meets the resting pilot's forward axis.
	var t := clampf((elapsed - CUT) / (DURATION - CUT), 0.0, 1.0)
	var u := turn_progress(t)
	var start := Sector.STATION_POSITION + Vector3(5, 0.5, 9)
	# From the second seat the prior departure is already clear of the
	# sill. Keep its wing above the chase ship as the camera passes aft.
	if escort_ahead:
		start = Sector.STATION_POSITION + Vector3(5, 1.3, 29)
		u += 0.1 * u * (1.0 - u)
	var end := escort_spawn.origin
	var reach := 6.8 if escort_ahead else 21.0
	var a := start + Vector3.BACK * reach
	var b := end + Vector3.BACK * reach
	var arch := u * (1.0 - u)
	var climb := 66.0 if escort_ahead else 45.0
	var point := start.bezier_interpolate(a, b, end, u) + Vector3.UP * climb * arch * arch
	var tangent := start.bezier_derivative(a, b, end, u) + Vector3.UP * 2.0 * climb * arch * (1.0 - 2.0 * u)
	var direction := tangent.normalized()
	var turn := Basis.looking_at(direction).rotated(direction, -0.26 * sin(PI * u))
	escort_model.global_transform = Transform3D(turn, point) * escort_rest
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


func finish(skipped := false) -> void:
	if is_queued_for_deletion():
		return
	var pilot := sector.player
	if pilot.alive and pilot.map_id == 0 and not sector.paused and not sector.preflight \
			and not MenuMotion.reduced and current and sector.session.active:
		if skipped:
			pilot.leave_launch_shot(self, hull, elapsed < CUT)
			if elapsed >= CUT and is_instance_valid(escort) and is_instance_valid(escort_model) \
					and escort.model == escort_model and escort_model.is_visible_in_tree() and escort.alive:
				# The live camera is anchored to the real ship, metres from
				# the shot. Preserve the neighbor's camera-space transform too.
				var relative := global_transform.affine_inverse() * escort_model.global_transform
				var pose := pilot.camera.global_transform * relative * escort_rest.affine_inverse()
				EscortReturn.new().begin(escort, pose, pilot)
		# Let the drive cool in the live view instead of cutting to parked jets.
		pilot.exhaust.throttle = drive.throttle
		pilot.exhaust.present()
	release_escort()
	sector.player.model.show()
	sector.player.camera.make_current()
	sector.departure = null
	sector.hud.resume_from_bay()
	sector.main_menu.fx.end_launch()
	hide()
	queue_free()
