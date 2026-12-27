extends RefCounted
## Shares the station's briefing surface with campaign missions.
const Q := preload("res://scripts/side_quests.gd")
const UI := preload("res://scripts/station_ui.gd")
const Dialogue := preload("res://scripts/side_dialogue.gd")
var flight_log: Button
var board: QuestBoard
var tab: Button
var rows: Array[QuestBoard.Entry] = []
var choices: Array[Button] = []
var action: Button
var visible := false
var selected := 0
var armed := 0
var waiting := false
var requested_revision := 0


func build(owner: QuestBoard, tabs: HBoxContainer, offers: VBoxContainer, right: VBoxContainer) -> void:
	board = owner
	flight_log = UI.button(board.story_listen.get_parent(), "Flight log", listen.bind(true))
	board.style_audio(flight_log)
	tab = UI.button(tabs, "Side quests", open)
	tabs.move_child(tab, 1)
	tab.toggle_mode = true
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.tab(tab)
	for i in Q.JOBS.size():
		var job: Dictionary = Q.JOBS[i]
		rows.append(board.add_entry(offers, job.title, select.bind(i), StorySites.portrait(job.contact)))
	action = UI.button(right, "", manage)
	UI.primary(action)
	for i in [1, 2]:
		var button := UI.button(right, "", decide.bind(i))
		button.custom_minimum_size.y = 44
		choices.append(button)
	close()


func disarm() -> void:
	armed = 0
	waiting = false


func close() -> void:
	visible = false
	disarm()
	board.reward_row.show()
	tab.set_pressed_no_signal(false)
	for button in rows + choices:
		button.hide()
	action.hide()
	flight_log.hide()


func state() -> Dictionary:
	return Q.state(board.sector.session.combat.inventory)


func open() -> void:
	visible = true
	board.story_view = false
	board.contract_active_only = false
	var data := state()
	select(int(data.tracked) if data.tracked >= 0 else selected)
	board.story_scroll.scroll_vertical = 0
	board.reveal_selection()


func select(index: int) -> void:
	selected = index
	disarm()
	board.update_contract_panel()


func manage() -> void:
	if visible and action.visible and not action.disabled:
		submit("pause" if state().tracked == selected else "track")


func decide(choice: int) -> void:
	if not visible or not choices[choice - 1].visible or choices[choice - 1].disabled:
		return
	if armed == choice:
		armed = 0
		submit(str(choice))
	else:
		armed = choice
		waiting = false
		board.update_contract_panel()


func submit(command: String) -> void:
	waiting = true
	requested_revision = int(board.sector.session.combat.inventory.revision)
	board.sector.session.combat.request_station("side_quest", str(selected), command)
	board.update_contract_panel()


static func payment(job: int, choice: int) -> String:
	var reward := Q.reward(job, choice)
	return QuestBoard.payout(reward.x, reward.y)


func refresh(blocker: String) -> void:
	var combat := board.sector.session.combat
	var data := state()
	var entry: Dictionary = Q.JOBS[selected]
	var ending := int(data.endings[selected])
	var ready: bool = data.steps[selected] == Q.LENGTH[selected] and ending == 0
	var tracked: bool = data.tracked == selected
	tab.set_pressed_no_signal(true)
	for button: Button in board.contract_choices.values():
		button.hide()
	board.contract_empty.hide()
	board.contract_preview.hide()
	board.contract_accept.hide()
	board.contract_abandon.hide()
	var radio := board.sector.story_sites.radio
	var current := Dialogue.panel(selected, data)
	board.story_listen.text = "STOP" if radio.replay_id == current[0] else "LISTEN"
	board.story_listen.disabled = combat.inventory.is_empty() or not radio.enabled()
	board.story_listen.tooltip_text = "Enable story dialogue in Audio settings" if board.story_listen.disabled else "Play this message"
	flight_log.visible = data.steps[selected] > 0
	flight_log.disabled = board.story_listen.disabled
	flight_log.text = "STOP" if radio.replay_id == Dialogue.flight(selected, 0) else "FLIGHT LOG"
	flight_log.tooltip_text = board.story_listen.tooltip_text if flight_log.disabled else "Replay recovered transmissions"
	var done := 0
	for i in rows.size():
		var status := "Available"
		if data.endings[i] != 0:
			status = "Resolved"
			done += 1
		elif data.steps[i] == Q.LENGTH[i]:
			status = "Decision pending"
		elif data.tracked == i:
			status = "Tracking"
		elif data.steps[i] > 0:
			status = "Paused"
		rows[i].show()
		rows[i].update(status, SectorMaps.MAPS[i]["name"], "%d / %d" % [data.steps[i], Q.LENGTH[i]])
		rows[i].set_pressed_no_signal(i == selected)
	board.contract_slots.text = "ROLL CALL     /     %d of 3 resolved" % done
	board.show_plate(selected, "ROLL CALL   /   " + entry.type, entry.title)
	board.objective_state.text = "%d / %d" % [data.steps[selected], Q.LENGTH[selected]]
	board.contract_progress.visible = ending == 0 and not ready
	board.contract_progress.steps = Q.LENGTH[selected]
	board.contract_progress.share = float(data.steps[selected]) / Q.LENGTH[selected]
	board.story_contact.text = Story.CONTACTS[entry.contact].name.to_upper()
	board.story_portrait.texture = StorySites.portrait(entry.contact)
	if ready and blocker.is_empty():
		blocker = board.sector.station_blocker("to choose an outcome")
	var blocked := not blocker.is_empty() or combat.station_waiting() or combat.inventory.is_empty()
	action.visible = ending == 0 and not ready
	action.disabled = blocked
	action.text = "PAUSE QUEST" if tracked else ("TRACK QUEST" if data.tracked < 0 else "SWITCH QUEST  /  KEEP PROGRESS")
	for i in choices.size():
		var button := choices[i]
		button.visible = ready
		button.disabled = blocked
		var verb: String = entry.choices[i]
		button.text = "%s%s    /    %s" % ["Confirm   ·   " if armed == i + 1 else "", verb, payment(selected, i + 1)]
	if ready:
		board.contract_objective.text = "Debrief   /   Choose an outcome"
		board.story_briefing.text = entry.decision
		board.story_tip.text = "Select an option twice to make it permanent."
	elif ending != 0:
		board.contract_objective.text = "Resolved   /   " + entry.choices[ending - 1]
		board.story_briefing.text = entry.after[ending - 1]
		board.story_tip.text = Dialogue.epilogue(data) if done == Q.JOBS.size() else "Roll Call   /   Resolve all three cases to read the last entry."
		board.reward_title.text = "PAID"
		board.contract_reward.text = payment(selected, ending)
	else:
		board.contract_objective.text = entry.task
		board.story_briefing.text = entry.brief
		board.story_tip.text = entry.tip
		board.reward_title.text = "REWARD AT DEBRIEF"
		board.contract_reward.text = payment(selected, 1) + "      or      " + payment(selected, 2)
	board.reward_row.visible = not ready
	if waiting and int(combat.inventory.get("revision", 0)) > requested_revision:
		waiting = false
	board.contract_status.text = blocker if not blocker.is_empty() else (combat.station_message if waiting and not combat.station_pending else "")
	board.contract_status.visible = not board.contract_status.text.is_empty()


func listen(log_only := false) -> void:
	var data := state()
	var paths: Array[String] = []
	if log_only:
		for i in data.steps[selected]:
			paths.append(Dialogue.flight(selected, i))
	else:
		paths = Dialogue.panel(selected, data)
	if not paths.is_empty():
		board.sector.story_sites.radio.listen(paths)
