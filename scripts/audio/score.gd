extends Node
## Night Meridian. All three arrangements follow the same 224 bars, including
## their reverb tails. Keep them on one clock even during silence.

# Semitones from the D-A reward interval, one per bar of the five movements.
# Prefer common tones with the next bar so a late reply can ring across it.
const BAR_SECONDS := 4.0 * 60.0 / 96.0
const REPLY_TRANSPOSITION := [
	0, 0, 0, 0, 0, 5, 5, 0, 0, -2, 5, 0, 3, 3, -5, -5,
	0, 0, 0, 5, 0, 0, 0, 0, 5, 1, -4, 0, 0, 0, 0, -5,
	0, 3, 3, -4, 0, -2, 5, 0, 3, -2, 5, 0, 0, 0, 0, 0,
	3, 3, -2, 3, 3, 0, 0, 0, 3, -2, -2, 5, -4, -2, 3, 3,
	0, 3, -2, 5, 2, 5, -5, -5, 0, 5, -2, 3, -4, 5, 0, 0,
	3, 0, 3, -2, -2, 0, 0, 0, 0, 1, 5, 0, 0, 5, 5, 0,
	5, -4, -4, 0, 5, 1, 1, 0, 0, 0, 1, 5, 0, 0, 1, 1,
	1, -4, -4, -4, 1, 5, -5, -5, 5, 1, 0, 5, 5, 1, -4, 0,
	0, 0, 0, 0, 5, 5, 0, 0, 0, 2, 2, 2, 0, -2, 5, 2,
	-5, 2, 0, 0, 2, 5, -5, -5, 3, -5, -2, 0, 5, 5, 5, 2,
	0, 0, 5, -5, -5, 5, -5, -5, 0, 2, 3, 5, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 5, 5, 0, 0, -2, 5, 5, 0, 0, -5, -5,
	0, 0, 0, 5, 1, 5, 0, 0, 0, 3, -2, 5, 5, -4, 0, 0,
	0, 0, -2, 5, 0, 3, 2, -5, 0, 5, 0, -5, -5, 0, 0, 0,
]

var exploration := AudioStreamPlayer.new()
var battle := AudioStreamPlayer.new()
var pressure := AudioStreamPlayer.new()
var accent := AudioStreamPlayer.new()
var victory_cue: AudioStream
var replies: Array[AudioStream] = []
var next_reply := 0
var intensity := 0.0
var urgency := 0.0
var gain := 0.0
var cooldown := 0.0
var listening := false


func setup(bus: StringName) -> void:
	for player: AudioStreamPlayer in [exploration, battle, pressure, accent]:
		player.bus = bus
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		player.volume_db = -80.0
		add_child(player)
	exploration.stream = load("res://assets/audio/score/meridian.ogg")
	battle.stream = load("res://assets/audio/score/intercept.ogg")
	pressure.stream = load("res://assets/audio/score/redline.ogg")
	victory_cue = load("res://assets/audio/score/landfall.ogg")
	for reply in ["signal", "chime", "uplink"]:
		replies.append(load("res://assets/audio/score/%s.ogg" % reply))
	# Enqueue together so even the first attack falls in the same mix block.
	AudioServer.lock()
	exploration.play()
	battle.play()
	pressure.play()
	AudioServer.unlock()


func stop() -> void:
	for player: AudioStreamPlayer in [exploration, battle, pressure, accent]:
		player.stop()


func reward() -> void:
	if cooldown > 0.0 or accent.playing:
		return
	# Center the choice on the resolved note, about 300 ms after the attack.
	var bar := floori((exploration.get_playback_position() + 0.3) / BAR_SECONDS)
	var semitones: int = REPLY_TRANSPOSITION[bar % REPLY_TRANSPOSITION.size()]
	accent.stream = replies[next_reply]
	next_reply = (next_reply + 1) % replies.size()
	accent.pitch_scale = pow(2.0, semitones / 12.0)
	accent.volume_linear = 0.62
	accent.play()
	cooldown = 4.0


func update(delta: float, combat: float, danger: float, victory: bool, map_id: int, docked: bool) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	if victory:
		accent.stream = victory_cue
		accent.pitch_scale = 1.0
		accent.volume_linear = 1.0
		accent.play()
		cooldown = victory_cue.get_length()

	# The gate countdown hints at the pulse before contact. Hold the score
	# under the victory cadence, then let it return through the ringing tail.
	var quiet := docked or map_id < 0
	var energy := 0.0 if quiet else maxf(combat, 0.19 if map_id >= 4 else 0.0)
	var threat := 0.0 if quiet else danger
	var level := 0.75 if quiet else 1.0
	if listening and not quiet:
		# Let a passing contact through between fights. Fade this out as the
		# battle arrangement comes forward, including danger from radiation.
		level *= lerpf(0.79, 1.0, smoothstep(0.0, 0.4, maxf(energy, threat)))
	if accent.stream == victory_cue and accent.playing:
		level *= lerpf(0.035, 1.0, 1.0 - smoothstep(0.0, 2.5, cooldown))
		energy *= 0.4
		threat *= 0.4
	intensity = lerpf(intensity, energy, 1.0 - exp(-delta * (4.6 if energy > intensity else 0.79)))
	urgency = lerpf(urgency, threat, 1.0 - exp(-delta * (7.5 if threat > urgency else 1.35)))
	gain = lerpf(gain, level, 1.0 - exp(-delta * (12.0 if level < gain else 2.9)))

	# Energy crossfade with a little of the main melody still present at
	# peak intensity. Keep the low drums clear of the critical-hull rhythm.
	var drive := maxf(intensity, urgency * 0.55)
	exploration.volume_linear = gain * cos(drive * 1.14) * (1.0 - urgency * 0.59)
	battle.volume_linear = gain * sin(drive * 1.14) * (1.0 - urgency * 0.52)
	pressure.volume_linear = gain * urgency * 0.87
