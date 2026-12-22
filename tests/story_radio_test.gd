extends "res://tests/hunting_contracts_test.gd"
## Run with -- --mix-audio so a silent client exercises real stream playback.
const Dialogue := preload("res://scripts/side_dialogue.gd")


func recording(path: String) -> void:
	var stream := load(path) as AudioStreamOggVorbis
	check(stream != null and stream.get_length() > 0.1 and not stream.loop, "Playable, finite recording " + path)


func heard(radio: StoryRadio, path: String) -> bool:
	return await wait_until(func(): return radio.playing and radio.stream.resource_path == path, 3.0)


func run() -> void:
	for job in SideQuests.JOBS.size():
		recording(Dialogue.contact(job, "brief"))
		recording(Dialogue.contact(job, "decision"))
		for ending in [1, 2]:
			recording(Dialogue.contact(job, "after", ending))
		for leg in SideQuests.LENGTH[job]:
			recording(Dialogue.flight(job, leg))
	for a in [1, 2]:
		for b in [1, 2]:
			for c in [1, 2]:
				recording(Dialogue.outcome(0, {"endings": [a, b, c]})[1])
	for step: Dictionary in Story.STEPS:
		for part in ["briefing", "done"]:
			recording(StoryRadio.line(step, part))
		if step.has("warning"):
			recording(StoryRadio.line(step, "warning"))
	for map in ExpeditionSites.HUBS.size():
		for slot in ExpeditionSites.SLOTS:
			recording(StoryRadio.record(map, slot))
		recording(StoryRadio.record(map, Expedition.SEARCH))
	for id in ["scan", "trace", "link", "signal_lost", "complete", "salvage", "resonance"]:
		recording(StoryRadio.BANK + id + ".ogg")
	var server := make_sector("RadioServer", true, CONTRACT_PORT)
	var pilot := make_sector("RadioPilot")
	check(server.story_sites == null, "Dedicated server has no radio")
	await connect_pilot(pilot, 0)
	if not pilot.session.active:
		finish()
		return
	var sites := pilot.story_sites
	var radio := sites.radio
	var opening := StoryRadio.line(Story.STEPS[0], "briefing")
	check(await heard(radio, opening), "First flight plays Vance's briefing")
	if radio.stream == null:
		finish()
		return
	pilot.set_paused(true)
	await settle(0.1)
	check(radio.stream_paused, "A menu holds the current line")
	pilot.set_paused(false)
	await settle(0.12)
	check(radio.playing and not radio.stream_paused, "Resume keeps the same speaker")
	# Stage several replicated inventory changes without changing any saved pilot.
	var inventory := pilot.session.combat.inventory
	inventory["story"] = {"step": 1, "progress": 0}
	await process_frame
	await process_frame
	check(sites.comm_queue.size() == 1 and radio.stream.resource_path == opening, "Quick completion cannot cut off the first line")
	radio.seek(radio.stream.get_length() - 0.08)
	check(await heard(radio, StoryRadio.line(Story.STEPS[0], "done")), "Closing line follows briefing")
	radio.seek(radio.stream.get_length() - 0.08)
	check(await heard(radio, StoryRadio.line(Story.STEPS[1], "briefing")), "Next briefing follows the closing line")
	pilot.set_paused(true)
	pilot.hud.quests.story_selected = 0
	pilot.hud.quests.story_listen.pressed.emit()
	check(await heard(radio, opening) and radio.replay.size() == 2, "Menu replay includes the unlocked closing line")
	pilot.hud.quests.story_listen.pressed.emit()
	check(not radio.playing and radio.replay.is_empty(), "Stop cancels the entire replay")
	pilot.hud.quests.story_selected = 1
	pilot.hud.quests.story_listen.pressed.emit()
	await settle(0.08)
	check(radio.replay.size() == 1 and radio.transmission.is_empty(), "Current mission replay has no spoiler or duplicate on resume")
	pilot.settings_menu.dialogue.value = 0
	await process_frame
	await process_frame
	check(not radio.playing and not sites.comm.is_empty(), "Text remains when dialogue is disabled")
	pilot.settings_menu.dialogue.value = 65
	var saved := ConfigFile.new()
	check(saved.load(StoryRadio.PREFS) == OK and is_equal_approx(saved.get_value("radio", "level"), 0.65), "Dialogue volume saves independently")
	pilot.set_paused(false)
	await settle(0.1)
	inventory["expedition"] = Expedition.BLANK.duplicate(true)
	inventory["expedition"]["archive"] = 1
	inventory["expedition"]["memories"] = 1
	await settle(0.1)
	check(radio.playing and radio.stream.resource_path == StoryRadio.record(0, 0) and radio.discoveries.size() == 2, "New archive and memory queue exactly once")
	var journal := pilot.hud.navigation.journal
	journal.open_sector(0)
	journal.select(Expedition.SEARCH)
	journal.listen.pressed.emit()
	await settle(0.1)
	check(journal.listen.visible and radio.stream.resource_path == StoryRadio.record(0, Expedition.SEARCH), "The recovered memory can be replayed")
	journal.select(1)
	check(not journal.listen.visible, "Unknown records stay hidden")
	pilot.audio.muted = true
	await settle(0.1)
	check(not radio.playing and radio.discoveries.is_empty(), "Master mute cancels current and pending audio")
	pilot.audio.muted = false
	await settle(0.1)
	check(not radio.playing, "Restoring audio does not announce old journal records")
	await roll_call(pilot, radio, inventory)
	inventory["story"]["step"] = 10
	await settle(0.1)
	check(radio.playing and radio.stream.resource_path == StoryRadio.line(Story.STEPS[10], "briefing"), "A chapter skip goes straight to the new chapter")
	var dish: Dictionary = Story.STEPS[Story.index("first_light")]
	inventory["story"]["step"] = Story.index("first_light")
	check(await heard(radio, StoryRadio.line(dish, "briefing")), "Brell briefs the pilot at the dish")
	var briefing := radio.stream as AudioStreamOggVorbis
	var pauses := str(briefing.tags.get("radio_pauses", "")).split_floats(",", false)
	check(not pauses.is_empty(), "Brell's briefing marks a natural pause for re-entry")
	if pauses.is_empty():
		finish()
		return
	var restart := pauses[0]
	radio.seek(restart + 0.65)
	await settle(0.12)
	pilot.session.combat.receive_message(dish["warning"])
	check(await heard(radio, StoryRadio.line(dish, "warning")), "A confirmed intercept immediately breaks into a briefing")
	radio.seek(radio.stream.get_length() - 0.08)
	check(await heard(radio, StoryRadio.line(dish, "briefing")), "Interrupted briefing resumes after the alert")
	await settle(0.08)
	var resumed := radio.get_playback_position()
	check(resumed >= restart - 0.1 and resumed < restart + 0.35, "Brell repeats the interrupted phrase from its natural pause")
	pilot.session.combat.inventory = {}
	await settle(0.1)
	check(not radio.playing and radio.transmission.is_empty(), "Leaving the session clears all dialogue")
	finish()


func roll_call(pilot: Sector, radio: StoryRadio, inventory: Dictionary) -> void:
	var cases := SideQuests.EMPTY.duplicate(true)
	inventory.side_quests = cases
	pilot.set_paused(true)
	var board := pilot.hud.quests.side
	board.open()
	board.select(2)
	pilot.hud.quests.story_listen.pressed.emit()
	check(await heard(radio, Dialogue.contact(2, "brief")), "An available case can be previewed")
	pilot.hud.quests.story_listen.pressed.emit()
	cases.tracked = 2
	await settle(0.1)
	check(radio.discoveries.is_empty(), "Tracking after a preview does not repeat it")
	cases.tracked = 1
	await settle(0.1)
	cases.tracked = 0
	await settle(0.1)
	var first := Dialogue.contact(0, "brief")
	check(not radio.playing and radio.discoveries == [first], "Only the selected case waits for launch")
	pilot.set_paused(false)
	check(await heard(radio, first), "Brell briefs the rescue in flight")
	cases.steps[0] = 1
	radio.seek(radio.stream.get_length() - 0.08)
	check(await heard(radio, Dialogue.flight(0, 0)), "A confirmed checkpoint plays over the radio")
	pilot.set_paused(true)
	board.open()
	board.flight_log.pressed.emit()
	await settle(0.1)
	check(radio.replay == [Dialogue.flight(0, 0)] and radio.discoveries.is_empty(), "Flight log only plays recovered audio and consumes the pending copy")
	board.flight_log.pressed.emit()
	cases.steps[0] = 2
	await settle(0.1)
	check(radio.discoveries == [Dialogue.flight(0, 1), Dialogue.contact(0, "decision")], "Mara speaks before the decision")
	pilot.hud.quests.story_listen.pressed.emit()
	check(await heard(radio, Dialogue.contact(0, "decision")) and radio.replay.size() == 1, "The board plays the decision without either ending")
	pilot.hud.quests.story_listen.pressed.emit()
	radio.clear()
	cases.tracked = -1
	cases.steps = SideQuests.LENGTH.duplicate()
	cases.endings = [0, 1, 2]
	await settle(0.1)
	check(radio.discoveries.is_empty(), "Reconnecting does not announce the saved cases")
	cases.endings[0] = 2
	await settle(0.1)
	var final := Dialogue.outcome(0, cases)
	check(radio.discoveries == final and final.size() == 2, "Settling the last case queues only the chosen outcome and matching log")
	pilot.hud.quests.story_listen.pressed.emit()
	check(await heard(radio, final[0]) and radio.discoveries.is_empty(), "Listen replays the chosen ending without a duplicate on resume")
	radio.seek(radio.stream.get_length() - 0.08)
	check(await heard(radio, final[1]), "The last entry follows the outcome")
	pilot.hud.quests.story_listen.pressed.emit()
	board.close()
	pilot.set_paused(false)
	await settle(0.1)
	check(not radio.playing, "Stop ends the side quest replay")
