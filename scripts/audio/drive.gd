extends Node
## The local pilot's engine. The four layers share a fader but spool at
## different speeds. All motion is observed, including autopilot and braking.

const DRIVE_NAMES := ["slot", "turbine", "needle", "reactor"]
const VALVE_END := 9600 # 400 ms valve opening at 24 kHz, played just once.
# The WAVs end with eight extra frames copied from the loop's start.
# Give the resampler valid samples beyond the wrap to avoid a short click.
const GUARD_FRAMES := 8

var core := AudioStreamPlayer.new()
var thrust := AudioStreamPlayer.new()
var jets := AudioStreamPlayer2D.new()
var burn := AudioStreamPlayer.new()
var loops: Dictionary[String, AudioStreamWAV] = {}
var hull := ""
var mass := 0.0
var envelope := 0.0
var speed := 0.0
var power := 0.0
var steering := 0.0
var brake := 0.0
var pan := 0.0
var boost := 0.0
var spool := 0.0
var running_time := 0.0
var lag_velocity := Vector3.ZERO
var lag_forward := Vector3.ZERO


func setup(bus: StringName) -> void:
	# Load the small bank during client setup. Switching hulls or resuming
	# flight should never wait for disk I/O, even on the first launch.
	for id: String in ShipCatalog.MODELS:
		loops[id] = _loop(id)
		loops["burn_" + id] = _loop("burn_" + id, VALVE_END)
	for id: String in DRIVE_NAMES:
		loops[id] = _loop(id)
		loops["jet_" + id] = _loop("jet_" + id, VALVE_END)
	for voice: Node in [core, thrust, jets, burn]:
		voice.bus = bus
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(voice)
	jets.max_distance = 100000.0
	jets.panning_strength = 2.3


func stop() -> void:
	hull = ""
	envelope = 0.0
	for voice: Node in [core, thrust, jets, burn]:
		voice.stop()


static func _loop(id: String, start: int = 0) -> AudioStreamWAV:
	var sample := load("res://assets/audio/drive/%s.wav" % id) as AudioStreamWAV
	var stream := sample.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = start
	stream.loop_end = roundi(stream.get_length() * stream.mix_rate) - GUARD_FRAMES
	return stream


func _start(pilot: Pilot) -> void:
	hull = ShipCatalog.canonical(pilot.ship_model)
	# Heavy haulers wind up more slowly and vent through deeper nozzles.
	mass = smoothstep(100000.0, 375000.0, float(ShipCatalog.info(hull)["hull"]))
	var family: String = DRIVE_NAMES[ShipFinish.DRIVES[hull]]
	core.stream = loops[hull]
	thrust.stream = loops[family]
	jets.stream = loops["jet_" + family]
	burn.stream = loops["burn_" + hull]
	lag_velocity = pilot.velocity
	lag_forward = pilot.basis.z
	speed = 0.0
	power = 0.0
	steering = 0.0
	brake = 0.0
	pan = 0.0
	boost = 0.0
	spool = 0.0
	running_time = 0.0


func update(delta: float, pilot: Pilot, active: bool) -> void:
	if not active or not is_instance_valid(pilot) or (
			hull != "" and hull != ShipCatalog.canonical(pilot.ship_model)):
		if hull != "":
			envelope *= exp(-delta * 27.0)
			_mix()
			if envelope < 0.001:
				hull = ""
				envelope = 0.0
		return
	if hull == "":
		_start(pilot)

	# Measure over a short trailing window. Differencing individual render
	# frames gives alternating spikes and silence above the physics tick rate.
	var response := 1.0 - exp(-delta / 0.085)
	var acceleration := (pilot.velocity - lag_velocity) / 0.085
	# Only lost speed opens the reversing valves. A turn at constant speed
	# changes the velocity vector but should not sound like assisted braking.
	var deceleration := (lag_velocity.length() - pilot.velocity.length()) / 0.085
	var turn := (pilot.basis.z - lag_forward) / 0.085
	lag_velocity = lag_velocity.lerp(pilot.velocity, response)
	lag_forward = lag_forward.lerp(pilot.basis.z, response)
	var cruise := maxf(pilot.cruise_speed, 1.0)
	var travel := pilot.velocity.length()
	var forward := -pilot.basis.z.dot(pilot.velocity)
	var slip := pilot.velocity.slide(pilot.basis.z)
	var load_factor := minf(1.0, acceleration.length() / maxf(pilot.acceleration, 1.0))
	var turn_factor := minf(1.0, turn.length() * 0.44 + slip.length() / cruise)
	var reverse := clampf(-forward / cruise, 0.0, 1.0)
	var side := pilot.basis.x.dot(turn * 0.42 + pilot.velocity / cruise)
	envelope = lerpf(envelope, 1.0, 1.0 - exp(-delta * 11.0))
	speed = lerpf(speed, minf(travel / cruise, 1.0), response)
	power = lerpf(power, load_factor, 1.0 - exp(-delta * 20.0))
	steering = lerpf(steering, maxf(turn_factor, reverse * 0.68), response)
	pan = lerpf(pan, clampf(side, -1.0, 1.0), response)
	var vent := smoothstep(0.13, 0.95, deceleration / maxf(pilot.braking, 1.0))
	brake = lerpf(brake, vent, 1.0 - exp(-delta * (21.0 if vent > brake else 7.0)))
	# At depletion the simulation can alternate boost and recharge every
	# physics tick. Let the valve close smoothly instead of rattling.
	var pressure := smoothstep(1.0, 5.0, pilot.energy) if pilot.boosting else 0.0
	var boost_rate := 32.0 if pressure > boost else 5.0
	boost = lerpf(boost, pressure, 1.0 - exp(-delta * boost_rate))
	var overspeed := clampf((travel - cruise) / maxf(1.0, pilot.boost_speed - cruise), 0.0, 1.0)
	var rpm := speed + power * 0.28 + overspeed * 0.46 + boost * 0.18 - reverse * 0.38 - brake * 0.34
	spool = lerpf(spool, rpm, 1.0 - exp(-delta * lerpf(7.5, 3.8, mass)))
	running_time += delta
	_mix()


func _mix() -> void:
	# Two slow, independent pressure cycles shift the balance of machinery
	# and exhaust without restarting a loop during long, steady flights.
	var breath := sin(running_time * 0.37) * 0.62 + sin(running_time * 0.819) * 0.38
	var drift := speed * breath * (1.0 - boost)
	core.pitch_scale = 0.74 + spool * 0.29 + drift * 0.012
	thrust.pitch_scale = 0.66 + speed * 0.38 + power * 0.21 + boost * 0.2 - mass * 0.17 - brake * 0.2 - drift * 0.05
	jets.pitch_scale = 0.87 + steering * 0.35 + pan * 0.13 - mass * 0.23 + brake * (speed * 0.47 - 0.16)
	burn.pitch_scale = 0.96 + spool * 0.145 - mass * 0.04
	jets.position = get_viewport().get_visible_rect().size * Vector2(0.5 + pan * 0.33, 0.5)
	var torque := power * (1.0 - brake)
	_gain(core, 0.069 + speed * 0.16 + torque * 0.075 + boost * 0.115 + steering * 0.052 + drift * 0.021)
	_gain(thrust, (speed * 0.12 + torque * 0.135 - drift * 0.034) * (1.0 - steering * 0.49))
	_gain(jets, maxf(steering * 0.218, brake * 0.294))
	_gain(burn, boost * 0.315)


func _gain(voice: Node, level: float) -> void:
	var gain := level * envelope
	if gain < 0.001:
		if voice.playing:
			voice.stop()
		return
	voice.volume_linear = gain
	if not voice.playing:
		voice.play()
