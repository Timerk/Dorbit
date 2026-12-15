extends Node
## Two crossfading sector beds, an intermittent event, two station voices
## and two world emitters. No nodes are attached to ships or remote peers.

const BANK := "res://assets/audio/space/"
const SECTORS := ["home", "patrol", "debris", "frontier", "rift", "bastion", "hollow"]
const TRAFFIC := ["gantry", "dispatch", "shuttle", "handoff", "relay"]
const CALLS := ["chatter", "skitter", "forge", "siren", "fracture", "bellow", "veil"]
const REPLIES := ["cluck", "ratchet", "scrape", "keening", "shiver", "anvil", "vespers"]
const EVENTS := ["convoy", "beacon", "dust", "echoes", "glass", "foundry", "aurora"]

var bed := AudioStreamPlayer.new()
var outgoing := AudioStreamPlayer.new()
var hangar := AudioStreamPlayer.new()
var traffic := AudioStreamPlayer.new()
var event := AudioStreamPlayer.new()
var portal := AudioStreamPlayer3D.new()
var contact := AudioStreamPlayer3D.new()
var rng := RandomNumberGenerator.new()
var clips: Dictionary[String, AudioStream] = {}
var current_map := -1
var station_level := 0.0
var gate_level := 0.0
var traffic_delay := 3.2
var traffic_index := 0
var call_delay := 0.0
var event_delay := 0.0
var caller: Alien
var caller_life := -1
var reply := false
var duck := 1.0


func setup(bus: StringName) -> void:
	rng.randomize()
	for voice: Node in [bed, outgoing, hangar, traffic, event, portal, contact]:
		voice.bus = bus
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		voice.volume_linear = 0.0
		add_child(voice)
	for source: AudioStreamPlayer3D in [portal, contact]:
		source.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		source.panning_strength = 0.8
	portal.stream = load(BANK + "portal.wav")
	hangar.stream = load(BANK + "hangar.ogg")
	for id: String in SECTORS + TRAFFIC + CALLS + REPLIES + EVENTS:
		clips[id] = load(BANK + id + ".ogg")


func _change_map(map: int) -> void:
	current_map = map
	var swap := outgoing
	outgoing = bed
	bed = swap
	bed.stream = clips[SECTORS[map]]
	bed.volume_linear = 0.0
	bed.play(rng.randf_range(0.0, bed.stream.get_length() * 0.75))
	event.stop()
	event_delay = rng.randf_range(6.5, 14.0)
	contact.stop()
	caller = null
	reply = false
	portal.stop()
	gate_level = 0.0
	call_delay = 0.6


func update(delta: float, sector: Sector, docked: bool, busy: bool) -> void:
	var map := 0 if docked else sector.map_id
	if current_map != map:
		_change_map(map)
	duck = lerpf(duck, 0.48 if busy else 1.0, 1.0 - exp(-delta * (7.0 if busy else 1.1)))
	var distance := sector.player.position.distance_to(Sector.STATION_POSITION)
	var proximity := 1.0 if docked else (1.0 - smoothstep(42.0, 290.0, distance) if map == 0 else 0.0)
	station_level = lerpf(station_level, proximity, 1.0 - exp(-delta * 3.0))
	_station(delta)
	# Fade in under the arrival flash, preserving the tail of the last sector.
	if outgoing.playing:
		outgoing.volume_linear *= exp(-delta * 3.8)
		if outgoing.volume_linear < 0.001:
			outgoing.stop()
	var gain := (0.21 - station_level * 0.155) * duck
	bed.volume_linear = lerpf(bed.volume_linear, gain, 1.0 - exp(-delta * 2.4))
	_gate(delta, sector, docked)
	if not docked and sector.player.alive:
		_aliens(delta, sector)
		_event(delta, busy)
	else:
		event.stop()
		contact.stop()
		caller = null


func _event(delta: float, busy: bool) -> void:
	# Drift independently of the shorter bed and the alien call schedule.
	event_delay -= delta
	event.volume_linear = 0.34 * duck * (1.0 - station_level)
	if event_delay > 0.0 or busy or station_level > 0.2 or contact.playing:
		return
	event.stream = clips[EVENTS[current_map]]
	event.pitch_scale = rng.randf_range(0.88, 1.08)
	event.play()
	event_delay = rng.randf_range(33.0, 68.0)


func _station(delta: float) -> void:
	if station_level < 0.005:
		if hangar.playing:
			hangar.stop()
			traffic.stop()
		traffic_delay = 2.5
		return
	hangar.volume_linear = station_level * 0.22 * duck
	if not hangar.playing:
		hangar.play(rng.randf_range(0.0, 15.0))
	traffic.volume_linear = station_level * 0.29 * duck
	traffic_delay -= delta
	if traffic_delay <= 0.0 and station_level > 0.3:
		traffic_index = (traffic_index + rng.randi_range(1, TRAFFIC.size() - 1)) % TRAFFIC.size()
		traffic.stream = clips[TRAFFIC[traffic_index]]
		traffic.pitch_scale = rng.randf_range(0.9, 1.07)
		traffic.play()
		traffic_delay = rng.randf_range(10.0, 23.0)


func _gate(delta: float, sector: Sector, docked: bool) -> void:
	var nearest := 235.0
	if not docked:
		for destination: int in SectorMaps.links(sector.map_id, sector.open_rift):
			var point := SectorMaps.gate_position(sector.map_id, destination)
			var distance := point.distance_to(sector.player.position)
			if distance < nearest:
				nearest = distance
				portal.position = point
				portal.pitch_scale = 0.86 + 0.025 * maxi(destination, sector.map_id) + 0.17 * (1.0 - smoothstep(20.0, 160.0, distance))
	gate_level = lerpf(gate_level, 1.0 - smoothstep(18.0, 235.0, nearest), 1.0 - exp(-delta * 5.0))
	if gate_level < 0.005:
		if portal.playing:
			portal.stop()
		return
	portal.volume_linear = 0.33 * gate_level * duck
	if not portal.playing:
		portal.play()


func _aliens(delta: float, sector: Sector) -> void:
	call_delay -= delta
	if contact.playing:
		if not is_instance_valid(caller) or caller.life != caller_life or not caller.alive or not caller.visible or caller.map_id != current_map:
			contact.stop()
			caller = null
			return
		_track(sector)
		return
	if call_delay > 0.0 or event.playing:
		return
	# Only audible, presented contacts. Never disclose hidden server entities.
	var nearest := 340.0
	var source: Alien
	for enemy: Alien in sector.aliens.values():
		if not enemy.alive or not enemy.visible or enemy.map_id != current_map:
			continue
		var distance := sector.player.position.distance_to(enemy.position)
		if distance < nearest:
			source = enemy
			nearest = distance
	call_delay = 0.2
	if source == null:
		return
	caller = source
	caller_life = source.life
	contact.stream = clips[REPLIES[current_map] if reply else CALLS[current_map]]
	reply = not reply
	_track(sector)
	contact.pitch_scale = rng.randf_range(0.86, 1.13) * (0.82 if source.max_hull > 20000.0 else 1.0)
	contact.play()
	call_delay = rng.randf_range(14.0, 28.0)


func _track(sector: Sector) -> void:
	contact.position = caller.position
	var distance := sector.player.position.distance_to(caller.position)
	contact.volume_linear = 0.54 * (1.0 - smoothstep(45.0, 400.0, distance)) * duck
