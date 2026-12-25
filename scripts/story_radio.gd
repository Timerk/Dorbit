class_name StoryRadio
extends AudioStreamPlayer
## One receiver per local pilot. The server never sends sound or file names.
## Automatic dialogue follows the flight HUD. Requested replays also work in menus.

const PREFS := "user://story_radio.cfg"
const BANK := "res://assets/audio/radio/"
const Dialogue := preload("res://scripts/side_dialogue.gd")

var level := 0.9
var save_failed := false
var transmission: Array[String] = []
var discoveries: Array[String] = []
var replay: Array[String] = []
var replay_id := ""
var _archive := -1
var _memories := -1
var _cases := {}
var _previewed := ""
var _current := ""
var _resume := 0.0
var _interrupted := ""
var _manual := false
var _duck: AudioEffectAmplify
var _listener: FeedbackAudio
var _cue := AudioStreamPlayer.new()
var _last_cue := -1000
var _audible := false


static func clip(id: String, speaker: String, text: String) -> String:
	# Don't speak an outdated take after a script edit. The subtitle still works.
	var version := (speaker + "|" + text).sha256_text().left(10)
	return BANK + id + "_" + version + ".ogg"


static func line(step: Dictionary, part: String) -> String:
	return clip(step["id"] + "_" + part, step["contact"], step[part])


static func record(map: int, slot: int) -> String:
	if slot == Expedition.SEARCH:
		return clip("memory_%d" % map, "memory", ExpeditionSites.MEMORIES[map][4])
	var index := map * ExpeditionSites.SLOTS + slot
	return clip("archive_%d" % index, "archive", ExpeditionSites.CATALOG[map][slot][3])


func setup(listener: FeedbackAudio) -> void:
	_listener = listener
	_audible = AudioServer.get_driver_name() != "Dummy" or "--mix-audio" in OS.get_cmdline_user_args()
	add_child(_cue)
	_cue.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	var config := ConfigFile.new()
	if config.load(PREFS) == OK:
		var saved := float(config.get_value("radio", "level", level))
		if is_finite(saved):
			level = clampf(saved, 0.0, 1.0)
	# Standalone campaign builds have no music bus. On the full mixer use
	# the pilot's own output limiter and ease only their score under speech.
	var mix: Variant = listener.get("mix")
	if mix != null:
		bus = mix.output
		_cue.bus = mix.effects
		_duck = AudioEffectAmplify.new()
		AudioServer.add_bus_effect(AudioServer.get_bus_index(mix.music), _duck)


func set_level(value: float) -> void:
	level = clampf(value, 0.0, 1.0)
	var config := ConfigFile.new()
	config.set_value("radio", "level", level)
	save_failed = config.save(PREFS) != OK


func enabled() -> bool:
	return _audible and level > 0.0 and not _listener.muted and _listener.master > 0.0


func cue(id: String, pitch: float = 1.0) -> void:
	if not _audible or _listener.muted or _listener.master * _listener.effects <= 0.0:
		return
	var now := Time.get_ticks_msec()
	if id in ["scan", "signal_lost", "trace"] and now - _last_cue < 320:
		return
	_last_cue = now
	_cue.stream = load(BANK + id + ".ogg")
	_cue.pitch_scale = pitch
	_cue.play()


func clear() -> void:
	_cue.stop()
	stop()
	stream = null
	_current = ""
	_resume = 0.0
	_interrupted = ""
	_manual = false
	replay_id = ""
	replay.clear()
	transmission.clear()
	discoveries.clear()
	_archive = -1
	_memories = -1
	_cases = {}
	_previewed = ""
	if _duck != null:
		_duck.volume_db = 0.0


func observe_journal(data: Dictionary) -> void:
	var archive := int(data.get("archive", 0))
	var memories := int(data.get("memories", 0))
	if _archive >= 0 and (_archive != archive or _memories != memories) and enabled():
		for map: int in ExpeditionSites.HUBS:
			for slot in ExpeditionSites.SLOTS:
				if (archive & ~_archive) & ExpeditionSites.bit(map, slot):
					discoveries.append(record(map, slot))
			if (memories & ~_memories) & (1 << ExpeditionSites.ledger_slot(map)):
				discoveries.append(record(map, Expedition.SEARCH))
	_archive = archive
	_memories = memories


func observe_cases(data: Dictionary) -> void:
	# Compare confirmed snapshots. The first one is saved history, and a
	# pilot can settle a case without making it the tracked one again.
	if data == _cases:
		return
	var previous := _cases
	_cases = data.duplicate(true)
	if previous.is_empty() or not enabled():
		return
	if data.tracked != previous.tracked:
		if previous.tracked >= 0:
			var stale := Dialogue.contact(previous.tracked, "brief")
			discoveries.erase(stale)
			if _interrupted == stale:
				_interrupted = ""
			if _current == stale and not _manual:
				stop()
				_current = ""
		if data.tracked >= 0 and data.steps[data.tracked] == 0:
			var briefing := Dialogue.contact(data.tracked, "brief")
			if briefing != _previewed and briefing not in replay:
				discoveries.append(briefing)
	for job in SideQuests.JOBS.size():
		for leg in range(previous.steps[job], data.steps[job]):
			discoveries.append(Dialogue.flight(job, leg))
			if leg + 1 == SideQuests.LENGTH[job]:
				discoveries.append(Dialogue.contact(job, "decision"))
		if previous.endings[job] == 0 and data.endings[job] != 0:
			discoveries.append_array(Dialogue.outcome(job, data))


func warn(step: Dictionary) -> void:
	if not enabled():
		return
	var warning := line(step, "warning")
	if warning not in replay:
		_interrupt()
		replay.push_front(warning)


func _interrupt() -> void:
	if not _manual and not _current.is_empty():
		# A combat warning can land mid-word. Re-enter at the last quiet gap
		# marked in the recording, or repeat the short opening phrase.
		var position := get_playback_position()
		var take := stream as AudioStreamOggVorbis
		_resume = 0.0
		for seconds in str(take.tags.get("radio_pauses", "")).split_floats(",", false):
			if seconds > position:
				break
			_resume = seconds
		_interrupted = _current
	stop()
	_current = ""
	_manual = true


func listen(paths: Array[String]) -> void:
	if not enabled():
		return
	# An explicit replay can briefly take the channel away from a paused
	# transmission. Don't repeat that same line again when the menu closes.
	_interrupt()
	if replay_id == paths[0]:
		replay.clear()
		replay_id = ""
		return
	replay_id = paths[0]
	# A pilot can listen before committing to a case on the same station visit.
	_previewed = replay_id
	for path in paths:
		transmission.erase(path)
		discoveries.erase(path)
		if path == _interrupted:
			_interrupted = ""
	replay = paths.duplicate()


func tick(delta: float, held: bool) -> void:
	if not held:
		_previewed = ""
	if _cue.bus == &"Master":
		_cue.volume_linear = 0.0 if _listener.muted else _listener.master * _listener.effects
	if not enabled():
		if not _current.is_empty() or not transmission.is_empty() or not replay.is_empty() or not discoveries.is_empty():
			clear()
		return
	volume_linear = level * (_listener.master if bus == &"Master" else 1.0)
	if _duck != null:
		var speaking := playing and (not held or _manual)
		_duck.volume_db = move_toward(_duck.volume_db, -6.0 if speaking else 0.0, delta * (48.0 if speaking else 12.0))
	if not _current.is_empty():
		if stream_paused != (held and not _manual):
			stream_paused = held and not _manual
		if playing or stream_paused:
			return
		if _manual:
			replay.erase(_current)
		else:
			transmission.erase(_current)
			discoveries.erase(_current)
		_current = ""
	_manual = not replay.is_empty()
	if not _manual:
		replay_id = ""
	if held and not _manual:
		return
	var queue := replay if _manual else (transmission if not transmission.is_empty() else discoveries)
	if queue.is_empty():
		return
	_current = queue.front()
	if not ResourceLoader.exists(_current):
		queue.pop_front()
		_current = ""
		return
	stream = load(_current)
	play(_resume if _current == _interrupted else 0.0)
	if _current == _interrupted:
		_interrupted = ""
