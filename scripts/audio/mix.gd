extends RefCounted
## Each local client owns a bus tree. Bus indices shift when another client
## exits, so retain names and resolve them at the point of use.

var names: Array[StringName] = []
var output: StringName
var music: StringName
var effects: StringName
var engines: StringName
var background: StringName
var prefix: String


func _init() -> void:
	prefix = "Dorbit %d " % get_instance_id()
	output = _add("Mix", &"Master")
	music = _add("Music", output)
	effects = _add("Effects", output)
	engines = _add("Engines", effects)
	background = _add("Environment", effects)
	var index := AudioServer.get_bus_index(output)
	var compressor := AudioEffectCompressor.new()
	compressor.threshold = -23.0
	compressor.ratio = 3.0
	compressor.attack_us = 1800.0
	compressor.release_ms = 180.0
	compressor.gain = 3.0
	AudioServer.add_bus_effect(index, compressor)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -2.0
	AudioServer.add_bus_effect(index, limiter)


func _add(label: String, send: StringName) -> StringName:
	var bus := StringName(prefix + label)
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, bus)
	AudioServer.set_bus_send(index, send)
	names.append(bus)
	return bus


func apply(master_gain: float, effects_gain: float, music_gain: float, engine_gain: float, ambience_gain: float, muted: bool, compressed: bool) -> void:
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(output), 0, compressed)
	_fader(output, 0.0 if muted else master_gain)
	_fader(effects, effects_gain)
	_fader(engines, engine_gain)
	_fader(music, music_gain)
	_fader(background, ambience_gain)


func _fader(bus: StringName, value: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(0.0001, value)))
	AudioServer.set_bus_mute(index, value <= 0.0)


func close() -> void:
	while not names.is_empty():
		var index := AudioServer.get_bus_index(names.pop_back())
		if index > 0:
			AudioServer.remove_bus(index)
