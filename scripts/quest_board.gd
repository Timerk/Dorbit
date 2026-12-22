class_name QuestBoard
extends PanelContainer
## The station quest board: hunting contracts, side quests and the story chapters. The
## flight HUD owns it so it shares the HUD layer's scale, and refreshes it
## each HUD frame while it is open.

var sector: Sector
var contract_status: Label
var contract_choices: Dictionary[String, Button] = {}
var contract_tabs: Array[Button] = []
var contract_selected := "scout"
var contract_active_only := false
var contract_title: Label
var contract_objective: Label
var contract_progress: ProgressBar
var contract_reward: Label
var contract_slots: Label
var contract_empty: Label
var contract_accept: Button
var contract_abandon: Button
var contract_preview: ContractPreview
var contract_back: Button
var story_tab: Button
var story_view := false
var side := preload("res://scripts/side_board.gd").new()
var story_choices: Array[Button] = []
var story_states: Array[Label] = []
# One heading per chapter in the Story list, before that chapter's first step.
var story_headers: Array[Label] = []
var story_scroll: ScrollContainer
var offers: VBoxContainer
var story_selected := 0
# The step the Story tab last showed as current; progress moves the selection with it.
var story_seen := -1
const SectorBanner := preload("res://scripts/sector_banner.gd")
var story_banner: SectorBanner
var story_contact: Label
var story_listen: Button
var story_briefing: Label
var story_speaker: HBoxContainer
var story_portrait: TextureRect
var story_tip: Label
var story_deliver: Button
var story_skip: Button
# The chapter the armed skip confirmation applies to, or -1 when unarmed.
var story_skip_chapter := -1


func _ready() -> void:
	StationUi.frame(self, Vector2(1150, 690))
	var rows := StationUi.rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	StationUi.header(rows, "QUESTS", "OPERATIONS")
	# Development listen-host fixtures can open contracts without a persistent inventory.
	contract_back = StationUi.button(rows, "Back [C / Esc]", toggle_contracts)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)
	var sidebar := StationUi.card(body)
	sidebar.custom_minimum_size.x = 400
	var left := StationUi.rows(sidebar, 14)
	var tabs := HBoxContainer.new()
	left.add_child(tabs)
	story_tab = StationUi.button(tabs, "Story", show_story)
	story_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_tab.toggle_mode = true
	StationUi.tab(story_tab)
	for active_only: bool in [false, true]:
		var tab := StationUi.button(tabs, "My hunts" if active_only else "Hunting", func(): filter_contracts(active_only))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		StationUi.tab(tab)
		contract_tabs.append(tab)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	story_scroll = scroll
	scroll.follow_focus = true
	offers = VBoxContainer.new()
	offers.add_theme_constant_override("separation", 12)
	offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(offers)
	for offer: String in HuntingContracts.OFFERS:
		var button := StationUi.button(offers, "", func(): select_contract(offer))
		button.custom_minimum_size.y = 110
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.add_theme_font_size_override("font_size", 22)
		contract_choices[offer] = button
	contract_empty = StationUi.text(offers, "No active hunts", 20, StationUi.MUTED)
	for index in Story.STEPS.size():
		var number := Story.chapter(index)
		if index == Story.chapter_start(number):
			var heading := StationUi.text(offers, Story.CHAPTERS[number]["title"].to_upper(), 16, StationUi.AMBER)
			heading.add_theme_font_override("font", StationUi.BOLD)
			story_headers.append(heading)
		var button := StationUi.button(offers, "", func(): select_story(index))
		StationUi.record_entry(button)
		button.custom_minimum_size.y = 49
		var badge := StationUi.heading(button, "", 14)
		badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		badge.offset_right = -14
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		story_states.append(badge)
		story_choices.append(button)
	var detail := StationUi.card(body)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := StationUi.rows(detail, 18)
	contract_title = StationUi.heading(right, "", 32)
	story_banner = SectorBanner.new()
	right.add_child(story_banner)
	story_banner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contract_preview = ContractPreview.new()
	right.add_child(contract_preview)
	contract_objective = StationUi.text(right, "", 22)
	contract_progress = ProgressBar.new()
	contract_progress.custom_minimum_size.y = 8
	contract_progress.show_percentage = false
	right.add_child(contract_progress)
	story_speaker = HBoxContainer.new()
	story_speaker.add_theme_constant_override("separation", 16)
	right.add_child(story_speaker)
	story_portrait = TextureRect.new()
	story_portrait.custom_minimum_size = Vector2(112, 112)
	story_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	story_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	story_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	story_speaker.add_child(story_portrait)
	var transmission := VBoxContainer.new()
	transmission.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transmission.alignment = BoxContainer.ALIGNMENT_CENTER
	story_speaker.add_child(transmission)
	var speaker_row := HBoxContainer.new()
	transmission.add_child(speaker_row)
	story_contact = StationUi.heading(speaker_row, "", 16, FlightHud.CYAN)
	story_contact.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_contact.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	story_listen = StationUi.button(speaker_row, "Listen", listen_to_story)
	story_briefing = StationUi.text(transmission, "", 19)
	story_tip = StationUi.text(right, "", 17, Color("b0c1ce"))
	right.add_child(HSeparator.new())
	contract_reward = StationUi.text(right, "", 26, StationUi.AMBER)
	contract_reward.add_theme_font_override("font", StationUi.BOLD)
	contract_slots = StationUi.text(left, "", 16, StationUi.MUTED)
	contract_slots.tooltip_text = "Hunts pay automatically. Finish side quests at the station to choose a reward."
	contract_accept = StationUi.button(right, "ACCEPT", func(): act_on_contract("accept"))
	StationUi.primary(contract_accept)
	contract_abandon = StationUi.button(right, "ABANDON", func(): act_on_contract("abandon"))
	contract_abandon.custom_minimum_size.y = 48
	story_deliver = StationUi.button(right, "DELIVER", func(): act_on_story("story_deliver"))
	StationUi.primary(story_deliver)
	story_skip = StationUi.button(right, "SKIP PROLOGUE", func(): act_on_story("story_skip"))
	story_skip.custom_minimum_size.y = 48
	story_skip.tooltip_text = "Completes the chapter and pays every remaining step reward."
	contract_status = StationUi.text(rows, "", 16, FlightHud.RED)
	side.build(self, tabs, offers, right)
	hidden.connect(side.disarm)
	hide()


func select_contract(offer: String) -> void:
	contract_selected = offer
	update_contract_panel()


func filter_contracts(active_only: bool) -> void:
	side.close()
	story_view = false
	contract_active_only = active_only
	update_contract_panel()
	reveal_selection()


func show_story() -> void:
	side.close()
	story_view = true
	story_skip_chapter = -1
	story_selected = mini(int(sector.story_state().get("step", 0)), Story.STEPS.size() - 1)
	update_contract_panel()
	reveal_selection()


# Switching tabs replaces the visible rows. Let the row positions settle.
func reveal_selection() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not visible:
		return
	# After a HUD scale change the scrollbar can still have the previous
	# chapter's range. Sync it before Godot clamps the new scroll position.
	story_scroll.get_v_scroll_bar().max_value = offers.get_combined_minimum_size().y
	if story_view:
		# Use one scroll change. Until the next layout, ensure_control_visible
		# would calculate its correction from the previous chapter's offset.
		var heading := story_headers[Story.chapter(story_selected)]
		var mission := story_choices[story_selected]
		story_scroll.scroll_vertical = ceili(maxf(heading.position.y, mission.get_rect().end.y - story_scroll.size.y))
	elif contract_choices.has(contract_selected):
		var focus := get_viewport().gui_get_focus_owner()
		var row := focus if focus != null and story_scroll.is_ancestor_of(focus) else contract_choices[contract_selected]
		story_scroll.ensure_control_visible(row)


func select_story(index: int) -> void:
	story_selected = index
	story_skip_chapter = -1
	update_contract_panel()


# Skipping needs a second press; both actions use the station transaction rules.
func act_on_story(action: String) -> void:
	var button := story_deliver if action == "story_deliver" else story_skip
	if not visible or not story_view or not button.visible or button.disabled:
		return
	if action == "story_deliver":
		sector.session.combat.request_station(action, "")
		return
	# A confirmation armed for an earlier chapter only re-arms for the current one.
	var chapter := Story.chapter(int(sector.story_state().get("step", 0)))
	if story_skip_chapter != chapter:
		story_skip_chapter = chapter
		update_contract_panel()
		return
	story_skip_chapter = -1
	sector.session.combat.request_station(action, str(chapter))


func act_on_contract(action: String) -> void:
	var button := contract_accept if action == "accept" else contract_abandon
	if visible and button.visible and not button.disabled and not contract_selected.is_empty():
		sector.session.combat.request_contract(action, contract_selected)


func toggle_contracts() -> void:
	if visible:
		hide()
		sector.set_paused(false)
		return
	var blocker := sector.repair_blocker()
	if not StationUi.offline_preview(sector) and not blocker.is_empty():
		sector.notify(blocker)
		return
	if sector.main_menu.route_page("quests"):
		return
	sector.session.menu.hide()
	sector.shop.hide()
	sector.equipment_menu.hide()
	sector.set_paused(true)
	# Open on the tracked side quest, or on the story when its step is handed in here.
	if side.state().tracked >= 0:
		side.open()
	elif Story.current(sector.story_state()).get("type", "") == "deliver":
		show_story()
	story_skip_chapter = -1
	scale = Vector2.ONE
	StationUi.frame(self, Vector2(1150, 690))
	show()
	update_contract_panel()


func hunt_reward(terms: Dictionary) -> String:
	return "%s CR   +   %d RP" % [StationShop.credits_text(terms["reward"]), HuntingContracts.research_reward(terms)]


func update_contract_panel() -> void:
	if not visible:
		return
	if not sector.session.active and not StationUi.offline_preview(sector):
		hide()
		return
	contract_back.visible = not sector.main_menu.visible
	if not sector.main_menu.visible:
		StationUi.centered(self, Vector2(1150, 690))
	var blocker := StationUi.offline_blocker() if StationUi.offline_preview(sector) else sector.repair_blocker()
	contract_status.text = blocker.replace("to repair.", "to manage contracts.").replace("Repairs available", "Contract actions available")
	contract_status.visible = not blocker.is_empty()
	contract_slots.text = "%d / %d active" % [sector.active_contracts.size(), HuntingContracts.MAX_ACTIVE]
	story_tab.set_pressed_no_signal(story_view)
	contract_tabs[0].set_pressed_no_signal(not story_view and not contract_active_only and not side.visible)
	contract_tabs[1].set_pressed_no_signal(not story_view and contract_active_only)
	contract_title.visible = not story_view and not side.visible
	story_banner.visible = story_view or side.visible
	contract_preview.custom_minimum_size.y = 132 if story_view else 200
	story_speaker.visible = story_view or side.visible
	story_tip.visible = story_view or side.visible
	if story_view:
		update_story_panel(blocker)
		return
	story_deliver.hide()
	story_skip.hide()
	for button: Button in story_choices:
		button.hide()
	for heading: Label in story_headers:
		heading.hide()
	if side.visible:
		side.refresh(blocker)
		return
	var visible_offers: Array[String] = []
	for offer: String in HuntingContracts.OFFERS:
		var current: Dictionary = sector.active_contracts.get(offer, {})
		var listed_terms: Dictionary = current if not current.is_empty() else HuntingContracts.OFFERS[offer]
		var button := contract_choices[offer]
		button.visible = not contract_active_only or not current.is_empty()
		if button.visible:
			visible_offers.append(offer)
		var state := "Available"
		if not current.is_empty():
			state = "Reward pending" if HuntingContracts.ready(current) else "Active / %d of %d" % [current["progress"], current["required"]]
		button.text = "%s  /  %s\n%s\n%s" % [HuntingContracts.sector_code(offer), offer.capitalize(), hunt_reward(listed_terms), state]
	if not visible_offers.has(contract_selected):
		contract_selected = visible_offers[0] if not visible_offers.is_empty() else ""
	for offer: String in contract_choices:
		contract_choices[offer].set_pressed_no_signal(offer == contract_selected)
	contract_empty.visible = visible_offers.is_empty()
	contract_progress.visible = not contract_selected.is_empty()
	contract_preview.visible = not contract_selected.is_empty()
	if contract_selected.is_empty():
		contract_accept.hide()
		contract_abandon.hide()
		contract_title.text = "No active contracts"
		contract_objective.text = "No hunt selected."
		contract_reward.text = "Reward / --"
		return
	var current: Dictionary = sector.active_contracts.get(contract_selected, {})
	var terms: Dictionary = current if not current.is_empty() else HuntingContracts.OFFERS[contract_selected]
	contract_preview.show_kind(contract_selected.capitalize())
	contract_title.text = HuntingContracts.sector_code(contract_selected) + "  /  " + contract_selected.capitalize() + " hunt"
	contract_objective.text = "Destroy %s%s    /    %d / %d" % [contract_selected.capitalize(), "s" if terms["required"] > 1 else "", terms.get("progress", 0), terms["required"]]
	contract_progress.max_value = terms["required"]
	contract_progress.value = terms.get("progress", 0)
	contract_reward.text = "Reward    " + hunt_reward(terms)
	if HuntingContracts.ready(current):
		contract_reward.text += "\nReward pending: wallet full"
	contract_accept.visible = current.is_empty()
	contract_abandon.visible = not current.is_empty()
	if current.is_empty() and blocker.is_empty() and sector.active_contracts.size() >= HuntingContracts.MAX_ACTIVE:
		blocker = "Complete or abandon an active hunt to free a slot."
		contract_status.text = blocker
		contract_status.show()
	contract_accept.disabled = not blocker.is_empty()
	contract_abandon.disabled = not blocker.is_empty()
	contract_accept.tooltip_text = contract_status.text
	contract_abandon.tooltip_text = contract_status.text


func listen_to_story() -> void:
	if side.visible:
		side.listen()
		return
	var live := sector.story_state()
	if live.is_empty() or story_selected < 0 or story_selected > int(live["step"]) or story_selected >= Story.STEPS.size():
		return
	var step: Dictionary = Story.STEPS[story_selected]
	var clips: Array[String] = [StoryRadio.line(step, "briefing")]
	if story_selected < int(live["step"]):
		clips.append(StoryRadio.line(step, "done"))
	sector.story_sites.radio.listen(clips)


func update_story_panel(blocker: String) -> void:
	var live := sector.story_state()
	var story := Story.empty() if live.is_empty() else live
	var reached := int(story["step"])
	var chapter := Story.chapter(reached)
	var start := Story.chapter_start(chapter)
	var finish := Story.chapter_end(chapter)
	if story_skip_chapter != chapter:
		story_skip_chapter = -1
	if reached != story_seen:
		story_seen = reached
		story_selected = mini(reached, Story.STEPS.size() - 1)
		reveal_selection()
	contract_slots.text = "%s / %d of %d complete" % [Story.CHAPTERS[chapter]["title"], mini(reached, finish) - start, finish - start]
	for offer: String in contract_choices:
		contract_choices[offer].hide()
	contract_empty.hide()
	contract_accept.hide()
	contract_abandon.hide()
	story_selected = clampi(story_selected, 0, mini(reached, Story.STEPS.size() - 1))
	# Earlier chapters stay listed for review; later chapters stay hidden.
	for number in story_headers.size():
		story_headers[number].visible = number <= chapter
	for index in story_choices.size():
		story_choices[index].visible = index < finish
		if index >= finish:
			continue
		var state := "COMPLETE" if index < reached else ("CURRENT" if index == reached else "LOCKED")
		if story_states[index].text != state:
			story_states[index].text = state
			story_states[index].add_theme_color_override("font_color", FlightHud.CYAN if index < reached else (FlightHud.AMBER if index == reached else StationUi.MUTED))
		story_choices[index].text = "%d. %s" % [index - Story.chapter_start(Story.chapter(index)) + 1, Story.STEPS[index]["title"]]
		story_choices[index].disabled = index > reached
		story_choices[index].set_pressed_no_signal(index == story_selected)
	var step: Dictionary = Story.STEPS[story_selected]
	var current := story_selected == reached
	contract_title.text = step["title"]
	var section := Story.chapter(story_selected)
	var location: int = step.get("map", 0)
	story_banner.show_record(location, "%s   /   %s   /   %02d" % [SectorMaps.code(location),
		str(Story.CHAPTERS[section]["label"]).to_upper(), story_selected - Story.chapter_start(section) + 1], step["title"])
	contract_preview.visible = step["type"] == "kill"
	if contract_preview.visible:
		contract_preview.show_kind(step["kind"])
	contract_progress.visible = true
	contract_progress.max_value = step["required"]
	if current:
		var scan := sector.story_sites.scan_seconds if is_instance_valid(sector.story_sites) else 0.0
		contract_objective.text = Story.objective(story, scan)
		contract_progress.value = minf(scan, step["required"]) if step["type"] == "scan" else story["progress"]
	else:
		contract_objective.text = step["objective"] + "  /  COMPLETE"
		contract_progress.value = step["required"]
	story_contact.text = Story.CONTACTS[step["contact"]]["name"].to_upper()
	story_listen.text = "Stop" if sector.story_sites.radio.replay_id == StoryRadio.line(step, "briefing") else "Listen"
	story_listen.disabled = live.is_empty() or not sector.story_sites.radio.enabled()
	story_listen.tooltip_text = "Enable story dialogue in Audio settings" if story_listen.disabled else "Replay this mission's radio messages"
	story_briefing.text = step["briefing"]
	story_portrait.texture = StorySites.portrait(step["contact"])
	story_tip.text = "TIP: " + Story.hint(step, sector.map_id) if current else Story.debrief(step, story)
	contract_reward.text = "Reward    " + Story.reward_text(step["credits"], step["research"])
	if step.has("lab"):
		contract_reward.text += "\nFoundry    " + CargoResources.describe(step["lab"])
	var pending := sector.session.combat.station_pending
	story_deliver.visible = current and step["type"] == "deliver"
	var status := blocker
	if story_deliver.visible:
		var needed := CargoResources.describe({step["resource"]: step["required"]})
		story_deliver.text = "DELIVER " + needed.to_upper()
		if status.is_empty() and int(sector.cargo.get(step["resource"], 0)) < int(step["required"]):
			status = "Need %s in your active ship's cargo." % needed
	story_deliver.disabled = not status.is_empty() or pending
	story_skip.visible = Story.can_skip(story)
	story_skip.text = "CONFIRM SKIP / PAY REMAINING REWARDS" if story_skip_chapter == chapter else "SKIP " + str(Story.CHAPTERS[chapter]["label"]).to_upper()
	story_skip.disabled = not blocker.is_empty() or pending
	contract_status.text = status.replace("to repair.", "to manage quests.").replace("Repairs available", "Quest actions available")
	contract_status.visible = not status.is_empty()
	story_deliver.tooltip_text = contract_status.text
