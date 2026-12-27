extends Node
## Two crossfading beds, an independent regional layer, passing traffic,
## an intermittent event and two world emitters.

const BANK := "res://assets/audio/space/"
const SECTORS := ["home", "patrol", "debris", "frontier", "rift", "bastion", "hollow", "hollow"]
const LAYERS := ["corridor", "ranging", "salvage", "undertow", "constellation", "press", "whisper", "rainpipes"]
const TRAFFIC := ["gantry", "dispatch", "shuttle", "handoff", "relay"]
const PASSING := ["freighter", "courier"]
const CALLS := ["chatter", "skitter", "forge", "siren", "fracture", "bellow", "veil", "skitter"]
const REPLIES := ["cluck", "ratchet", "scrape", "keening", "shiver", "anvil", "vespers", "vespers"]
const APPROACH := ["trill", "clatter", "gnash", "moan", "splinter", "roar", "spiral", "trill"]
const RETREAT := ["coo", "rattle", "clink", "fathom", "tinkle", "grunt", "sigh", "clink"]
const EVENTS := ["convoy", "beacon", "dust", "echoes", "glass", "foundry", "aurora", "glass"]

var bed := AudioStreamPlayer.new()
var outgoing := AudioStreamPlayer.new()
var layer := AudioStreamPlayer.new()
var traffic := AudioStreamPlayer2D.new()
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
var traffic_side := 0.0
var flyby := false
var call_delay := 0.0
var event_delay := 0.0
var caller: Alien
var caller_life := -1
var last_call := ""
var call_pitch := 1.0
var duck := 1.0


func setup(bus: StringName) -> void:
	rng.randomize()
	for voice: Node in [bed, outgoing, layer, traffic, event, portal, contact]:
		voice.bus = bus
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		voice.volume_linear = 0.0
		add_child(voice)
	for source: AudioStreamPlayer3D in [portal, contact]:
		source.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		source.panning_strength = 0.8
	portal.stream = load(BANK + "portal.wav")
	traffic.max_distance = 100000.0
	traffic.panning_strength = 2.0
	for id: String in SECTORS + LAYERS + TRAFFIC + PASSING + CALLS + REPLIES + APPROACH + RETREAT + EVENTS + ["hangar"]:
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
	last_call = ""
	traffic_delay = rng.randf_range(2.4, 5.2) if map == 0 else rng.randf_range(12.0, 29.0)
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
	_region(delta, sector.player.velocity.length())
	_traffic(delta, busy)
	# Fade in under the arrival flash, preserving the tail of the last sector.
	if outgoing.playing:
		outgoing.volume_linear *= exp(-delta * 3.8)
		if outgoing.volume_linear < 0.001:
			outgoing.stop()
	var gain := (0.14 - station_level * 0.085) * duck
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


func _region(delta: float, speed: float) -> void:
	# Machinery replaces the regional layer inside the hangar. Fade the
	# previous layer away before reusing its decoder on jumps and approaches.
	var inside := current_map == 0 and station_level > 0.25
	var clip := clips["hangar" if inside else LAYERS[current_map]]
	if layer.stream != clip:
		layer.volume_linear *= exp(-delta * 9.0)
		if layer.volume_linear > 0.001:
			return
		layer.stream = clip
		layer.play(rng.randf_range(0.0, clip.get_length() * 0.9))
	var rate := 1.0 if inside else lerpf(0.88, 1.12, smoothstep(0, 80, speed))
	layer.pitch_scale = lerpf(layer.pitch_scale, rate, 1.0 - exp(-delta * 0.9))
	var level := station_level * 0.22 if inside else 0.32
	layer.volume_linear = lerpf(layer.volume_linear, level * duck, 1.0 - exp(-delta * 2.6))


func _traffic(delta: float, busy: bool) -> void:
	traffic_delay -= delta
	if traffic.playing:
		var progress := traffic.get_playback_position() / traffic.stream.get_length()
		var pan := traffic_side * (1.0 - 2.0 * smoothstep(0.12, 0.82, progress)) if flyby else traffic_side
		traffic.position = get_viewport().get_visible_rect().size * Vector2(0.5 + pan, 0.5)
		var level := 0.2 if flyby else 0.29 * station_level
		if current_map >= 4:
			level = 0.0
		traffic.volume_linear = lerpf(traffic.volume_linear, level * duck, 1.0 - exp(-delta * 9.0))
		return
	if traffic_delay > 0.0 or busy or current_map >= 4:
		return
	var port := station_level > 0.3
	flyby = not port or rng.randf() < 0.33
	if flyby:
		traffic.stream = clips[PASSING[rng.randi_range(0, PASSING.size() - 1)]]
	else:
		traffic_index = (traffic_index + rng.randi_range(1, TRAFFIC.size() - 1)) % TRAFFIC.size()
		traffic.stream = clips[TRAFFIC[traffic_index]]
	traffic_side = rng.randf_range(0.18, 0.38) * (-1.0 if rng.randf() < 0.5 else 1.0)
	traffic.pitch_scale = rng.randf_range(0.9, 1.07)
	traffic.volume_linear = 0.0
	traffic.play()
	traffic_delay = rng.randf_range(9.0, 17.0) if port else rng.randf_range(31.0, 68.0)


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
	var closure := _closure(sector)
	var options := [CALLS[current_map], REPLIES[current_map]]
	if closure > 8.0 or nearest < 140.0:
		options.append(APPROACH[current_map])
	if closure < -8.0 or nearest >= 140.0:
		options.append(RETREAT[current_map])
	options.erase(last_call)
	var preferred: String = APPROACH[current_map] if closure > 8.0 else RETREAT[current_map]
	if absf(closure) > 8.0 and preferred in options:
		options.append_array([preferred, preferred])
	last_call = options[rng.randi_range(0, options.size() - 1)]
	contact.stream = clips[last_call]
	call_pitch = rng.randf_range(0.89, 1.09) * (0.82 if source.max_hull > 20000.0 else 1.0)
	_track(sector)
	contact.play()
	call_delay = rng.randf_range(11.0, 23.0) if closure > 8.0 else rng.randf_range(17.0, 32.0)


func _closure(sector: Sector) -> float:
	var bearing := sector.player.position.direction_to(caller.position)
	return bearing.dot(sector.player.velocity - caller.velocity)


func _track(sector: Sector) -> void:
	contact.position = caller.position
	contact.pitch_scale = call_pitch * (1.0 + clampf(_closure(sector) * 0.0016, -0.095, 0.095))
	var distance := sector.player.position.distance_to(caller.position)
	contact.volume_linear = 0.54 * (1.0 - smoothstep(45.0, 400.0, distance)) * duck
