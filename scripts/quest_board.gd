class_name QuestBoard
extends PanelContainer
## The station quest board: hunting contracts, side quests and the story chapters. The
## flight HUD owns it so it shares the HUD layer's scale, and refreshes it
## each HUD frame while it is open.

var sector: Sector
var contract_status: Label
var contract_choices: Dictionary[String, Entry] = {}
var contract_tabs: Array[Button] = []
var contract_selected := "scout"
var contract_active_only := false
var contract_title: Label
var contract_objective: Label
var contract_progress: UiKit.Meter
var hunt_maps: Dictionary[String, int] = {}
var location_chip: Label
var threat: Label
var objective_state: Label
var body: HBoxContainer
var reward_row: HBoxContainer
var reward_title: Label
var contract_reward: Label
var contract_slots: Label
var contract_empty: PanelContainer
var contract_accept: Button
var contract_abandon: Button
var preview_slot: Control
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
var story_banner: UiKit.Plate
var story_contact: Label
var story_listen: Button
var story_briefing: Label
var speaker_gap: Control
var story_speaker: HBoxContainer
var story_portrait: TextureRect
var story_tip: Label
var story_deliver: Button
var story_waypoint: Button
var story_skip: Button
# The chapter the armed skip confirmation applies to, or -1 when unarmed.
var story_skip_chapter := -1


## The hero renders at display resolution. Cards keep their first frame on the GPU.
class TargetPreview extends ContractPreview:
	static func quality(source: Viewport) -> Viewport.MSAA:
		return Viewport.MSAA_DISABLED if RenderPipeline.preview_msaa(source) == Viewport.MSAA_DISABLED else Viewport.MSAA_4X

	func _ready() -> void:
		super()
		custom_minimum_size = Vector2.ZERO
		visibility_changed.connect(sync_rendering)
		sync_rendering()

	func sync_rendering() -> void:
		if not is_visible_in_tree():
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			return
		viewport.msaa_3d = quality(get_viewport())
		viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


## The hunt and side lists share a state chip, location and count.
class Entry extends Button:
	var state: Label
	var description: Label
	var count: Label
	var emblem: TextureRect
	var still: SubViewport

	func _init(title: String, portrait: Texture2D) -> void:
		toggle_mode = true
		custom_minimum_size.y = 132 if portrait == null else 116
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		StationUi.inspection_cursor(self)
		var row := HBoxContainer.new()
		add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
		row.add_theme_constant_override("separation", 12)
		if portrait == null:
			row.offset_top = 10
			row.offset_bottom = -10
		emblem = TextureRect.new()
		emblem.texture = portrait
		emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		emblem.custom_minimum_size = Vector2(108, 88) if portrait == null else Vector2(80, 80)
		emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(emblem)
		var content := VBoxContainer.new()
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(content)
		content.add_theme_constant_override("separation", 4)
		var name_label := StationUi.text(content, title, 22)
		name_label.add_theme_font_override("font", StationUi.BOLD)
		description = StationUi.text(content, "", 17, StationUi.DISABLED_INK)
		var bottom: BoxContainer = content
		if portrait != null:
			bottom = HBoxContainer.new()
			content.add_child(bottom)
		state = UiKit.chip(bottom, "", Color.WHITE)
		state.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		count = StationUi.text(bottom, "", 18)
		count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if portrait != null:
			count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		for child: Control in find_children("*", "Control", true, false):
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_target(kind: String) -> void:
		if still != null or not is_visible_in_tree() or DisplayServer.get_name() == "headless":
			return
		var scene := ContractPreview.new()
		emblem.add_child(scene)
		scene.show_kind(kind)
		# A SubViewportContainer resets the update mode on draw. Let the
		# thumbnail own the viewport directly so it renders just once.
		still = scene.viewport
		still.reparent(emblem)
		scene.queue_free()
		still.size = Vector2i(emblem.custom_minimum_size * 2)
		still.process_mode = Node.PROCESS_MODE_DISABLED
		still.msaa_3d = TargetPreview.quality(get_viewport())
		still.render_target_update_mode = SubViewport.UPDATE_ONCE
		emblem.texture = still.get_texture()

	func update(status: String, line: String, figure: String) -> void:
		StationUi.set_text(state, status.to_upper())
		state.self_modulate = StationUi.DISABLED_INK
		if status in ["Active", "Tracking", "Resolved"]:
			state.self_modulate = FlightHud.GREEN
		elif status in ["Reward pending", "Decision pending"]:
			state.self_modulate = StationUi.AMBER
		StationUi.set_text(description, line)
		StationUi.set_text(count, figure)
		accessibility_description = "%s, %s, %s" % [status, line, figure]


func add_entry(parent: Node, title: String, action: Callable, portrait: Texture2D = null) -> Entry:
	var entry := Entry.new(title, portrait)
	entry.accessibility_name = title
	entry.pressed.connect(action)
	parent.add_child(entry)
	return entry


func show_target(kind: String) -> void:
	contract_preview.show_kind(kind)
	var display_scale := preview_slot.get_global_transform_with_canvas().get_scale() * get_viewport().get_final_transform().get_scale()
	var pixels := (preview_slot.size * display_scale).round().max(Vector2(2, 2))
	contract_preview.size = pixels
	contract_preview.scale = preview_slot.size / pixels


static func payout(credits: int, points: int) -> String:
	return UiKit.credits(credits) + ("     %s RP" % UiKit.number(points) if points > 0 else "")


func show_plate(map: int, kicker: String, title: String) -> void:
	if story_banner.title.text == title and story_banner.kicker.text == kicker:
		return
	var tint: Color = SectorMaps.MAPS[map]["color"]
	story_banner.show_art(UiKit.sector_art(map), kicker, title, tint)
	# The Orchard shares its green and gold with the ships in front of it.
	var orchard := map == SectorMaps.LAST_LIGHT and contract_preview.visible
	story_banner.self_modulate = Color("808080") if orchard else Color.WHITE
	location_chip.text = SectorMaps.MAPS[map]["name"].to_upper()
	location_chip.self_modulate = tint
	MenuMotion.fade_in(story_banner, MenuMotion.PAGE_FADE, 0.0, MenuMotion.CARD_ALPHA)


func _ready() -> void:
	StationUi.frame(self, Vector2(1150, 690))
	var rows := StationUi.rows(self, 16)
	rows.add_theme_constant_override("separation", 10)
	var header := StationUi.header_row(StationUi.header(rows, "QUESTS", "OPERATIONS"))
	contract_slots = StationUi.heading(header, "", 17, StationUi.MUTED)
	contract_slots.size_flags_vertical = Control.SIZE_SHRINK_END
	contract_slots.uppercase = true
	# Development listen-host fixtures can open contracts without a persistent inventory.
	contract_back = StationUi.button(rows, "", toggle_contracts)
	GamepadPrompts.track(contract_back, "Back [C / Esc]", "Back [B]")
	var tabs := HBoxContainer.new()
	rows.add_child(tabs)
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
	body = HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 384
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	story_scroll = scroll
	scroll.follow_focus = true
	offers = VBoxContainer.new()
	offers.add_theme_constant_override("separation", 8)
	offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	offers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(offers)
	for offer: String in HuntingContracts.OFFERS:
		contract_choices[offer] = add_entry(offers, offer.capitalize() + " hunt", select_contract.bind(offer))
		for map: int in SectorMaps.GATES:
			if offer.capitalize() in SectorMaps.MAPS[map]["aliens"]:
				hunt_maps[offer] = map
				break
	contract_empty = StationUi.card(rows)
	contract_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var empty := UiKit.empty(contract_empty, "No active hunts", "Choose a contract to start a hunt.")
	var browse := StationUi.button(empty, "BROWSE HUNTS", func():
		filter_contracts(false)
		contract_tabs[0].grab_focus())
	browse.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	StationUi.primary(browse)
	for index in Story.STEPS.size():
		var number := Story.chapter(index)
		if index == Story.chapter_start(number):
			var section := UiKit.section(offers, Story.CHAPTERS[number]["title"], Story.CHAPTERS[number]["label"].to_upper())
			story_headers.append(section.get_parent().get_child(0))
		var button := StationUi.button(offers, "", func(): select_story(index))
		StationUi.record_entry(button)
		StationUi.inspection_cursor(button)
		button.add_theme_color_override("font_color", StationUi.DISABLED_INK)
		button.custom_minimum_size.y = 49
		var badge := StationUi.heading(button, "", 14)
		badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		badge.offset_right = -14
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		story_states.append(badge)
		story_choices.append(button)
	scroll.resized.connect(fit_chapter)
	scroll.resized.connect(fit_hunts)
	var detail := StationUi.card(body)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := StationUi.rows(detail, 16)
	story_banner = UiKit.plate(right, 144)
	story_banner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contract_title = story_banner.title
	preview_slot = Control.new()
	preview_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	story_banner.add_child(preview_slot)
	preview_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_slot.anchor_left = 0.28
	story_banner.move_child(preview_slot, 0)
	contract_preview = TargetPreview.new()
	preview_slot.add_child(contract_preview)
	location_chip = UiKit.chip(story_banner, "", Color.WHITE)
	location_chip.position = Vector2(20, 16)
	threat = StationUi.text(story_banner.column, "", 18)
	threat.add_theme_color_override("font_shadow_color", Color.BLACK)
	threat.add_theme_constant_override("shadow_outline_size", 4)
	objective_state = UiKit.section(right, "Objective")
	contract_objective = StationUi.text(right, "", 22)
	contract_progress = UiKit.meter(right, StationUi.AMBER, 8)
	speaker_gap = Control.new()
	right.add_child(speaker_gap)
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
	story_contact = StationUi.heading(speaker_row, "", 16, Color.WHITE)
	story_contact.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_contact.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	story_listen = StationUi.button(speaker_row, "Listen", listen_to_story)
	style_audio(story_listen)
	story_briefing = StationUi.text(transmission, "", 19)
	story_tip = StationUi.text(right, "", 17, Color("b0c1ce"))
	right.add_child(HSeparator.new())
	reward_row = HBoxContainer.new()
	reward_row.add_theme_constant_override("separation", 16)
	right.add_child(reward_row)
	reward_title = StationUi.heading(reward_row, "REWARD", 15, StationUi.MUTED)
	contract_reward = StationUi.text(reward_row, "", 20, StationUi.AMBER)
	contract_reward.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contract_reward.add_theme_font_override("font", StationUi.BOLD)
	contract_slots.tooltip_text = "Hunts pay automatically. Finish side quests at the station to choose a reward."
	contract_accept = StationUi.button(right, "ACCEPT HUNT", func(): act_on_contract("accept"))
	StationUi.primary(contract_accept)
	contract_abandon = StationUi.button(right, "ABANDON HUNT", func(): act_on_contract("abandon"))
	contract_abandon.custom_minimum_size = Vector2(220, 48)
	contract_abandon.size_flags_horizontal = Control.SIZE_SHRINK_END
	contract_abandon.add_theme_font_override("font", StationUi.tracked())
	story_deliver = StationUi.button(right, "DELIVER", func(): act_on_story("story_deliver"))
	StationUi.primary(story_deliver)
	story_waypoint = StationUi.button(right, "SET WAYPOINT", plot_story)
	StationUi.primary(story_waypoint)
	story_skip = StationUi.button(right, "SKIP PROLOGUE", func(): act_on_story("story_skip"))
	story_skip.custom_minimum_size.y = 48
	story_skip.tooltip_text = "Completes the chapter and pays every remaining step reward."
	contract_status = StationUi.text(rows, "", 16, FlightHud.RED)
	side.build(self, tabs, offers, right)
	hidden.connect(side.disarm)
	hide()


func style_audio(button: Button) -> void:
	button.add_theme_font_override("font", StationUi.tracked())
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_disabled_color", StationUi.DISABLED_INK)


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
	if not visible:
		return
	fit_chapter()
	await get_tree().process_frame
	if not visible:
		return
	# After a HUD scale change the scrollbar can still have the previous
	# chapter's range. Sync it before Godot clamps the new scroll position.
	story_scroll.get_v_scroll_bar().max_value = offers.get_combined_minimum_size().y
	if story_view:
		# Use one scroll change. Until the next layout, ensure_control_visible
		# would calculate its correction from the previous chapter's offset.
		var heading := story_headers[Story.chapter(story_selected)].get_parent() as HBoxContainer
		var mission := story_choices[story_selected]
		story_scroll.scroll_vertical = ceili(maxf(heading.position.y, mission.get_rect().end.y - story_scroll.size.y))
	elif side.visible:
		story_scroll.ensure_control_visible(side.rows[side.selected])
	elif contract_choices.has(contract_selected):
		var focus := get_viewport().gui_get_focus_owner()
		var row := focus if focus != null and story_scroll.is_ancestor_of(focus) else contract_choices[contract_selected]
		story_scroll.ensure_control_visible(row)


func fit_hunts() -> void:
	var gap := offers.get_theme_constant("separation")
	var available := story_scroll.size.y + gap
	var count := maxi(1, floori(available / (132 + gap)))
	for row: Entry in contract_choices.values():
		row.custom_minimum_size.y = maxf(132, floorf(available / count) - gap)
		# One or two accepted hunts keep their row height instead of splitting the column.
		row.size_flags_vertical = Control.SIZE_FILL


func fit_chapter() -> void:
	if not story_view or story_seen < 0:
		return
	var chapter := Story.chapter(story_seen)
	var count := Story.chapter_end(chapter) - Story.chapter_start(chapter)
	# Fill the visible list with the current chapter, without cutting off a previous step.
	var heading := story_headers[chapter].get_parent() as HBoxContainer
	var gap := (heading.get_parent() as VBoxContainer).get_theme_constant("separation")
	var available := story_scroll.size.y - heading.get_combined_minimum_size().y
	var height := floorf(available / count) - gap
	for index in story_choices.size():
		story_choices[index].custom_minimum_size.y = maxf(42, height) if Story.chapter(index) == chapter else 49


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
	var blocker := sector.menu_blocker()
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
	return payout(terms["reward"], HuntingContracts.research_reward(terms))


func update_contract_panel() -> void:
	if not visible:
		return
	if not sector.session.active and not StationUi.offline_preview(sector):
		hide()
		return
	contract_back.visible = not sector.main_menu.visible
	if not sector.main_menu.visible:
		StationUi.centered(self, Vector2(1150, 690))
	var blocker := StationUi.blocker(sector)
	contract_status.text = blocker
	contract_status.visible = not blocker.is_empty()
	story_tab.set_pressed_no_signal(story_view)
	contract_tabs[0].set_pressed_no_signal(not story_view and not contract_active_only and not side.visible)
	contract_tabs[1].set_pressed_no_signal(not story_view and contract_active_only)
	if story_view or side.visible:
		body.show()
	threat.visible = not story_view and not side.visible
	story_contact.self_modulate = FlightHud.CYAN
	story_speaker.visible = story_view or side.visible
	speaker_gap.visible = story_speaker.visible
	story_tip.visible = story_view or side.visible
	objective_state.self_modulate = Color.WHITE
	if story_view:
		update_story_panel(blocker)
		return
	story_deliver.hide()
	story_waypoint.hide()
	story_skip.hide()
	for button: Button in story_choices:
		button.hide()
	for heading: Label in story_headers:
		heading.get_parent().hide()
	if side.visible:
		side.refresh(blocker)
		return
	contract_slots.text = "%d / %d active hunts" % [sector.active_contracts.size(), HuntingContracts.MAX_ACTIVE]
	var visible_offers: Array[String] = []
	for offer: String in HuntingContracts.OFFERS:
		var current: Dictionary = sector.active_contracts.get(offer, {})
		var listed_terms: Dictionary = current if not current.is_empty() else HuntingContracts.OFFERS[offer]
		var button := contract_choices[offer]
		button.visible = not contract_active_only or not current.is_empty()
		if button.visible:
			visible_offers.append(offer)
			if button.still == null and story_scroll.get_global_rect().intersects(button.get_global_rect()):
				button.show_target(offer.capitalize())
		var status := "Available"
		var kills := UiKit.number(listed_terms["required"]) + (" kill" if listed_terms["required"] == 1 else " kills")
		if not current.is_empty():
			status = "Reward pending" if HuntingContracts.ready(current) else "Active"
			kills = "%s / %s" % [UiKit.number(current["progress"]), kills]
		button.update(status, SectorMaps.code(hunt_maps[offer]) + "    /    " + kills, hunt_reward(listed_terms))
	if not visible_offers.has(contract_selected):
		contract_selected = visible_offers[0] if not visible_offers.is_empty() else ""
	for offer: String in contract_choices:
		contract_choices[offer].set_pressed_no_signal(offer == contract_selected)
	contract_empty.visible = visible_offers.is_empty()
	body.visible = not visible_offers.is_empty()
	if contract_selected.is_empty():
		contract_accept.hide()
		contract_abandon.hide()
		contract_preview.hide()
		return
	var current: Dictionary = sector.active_contracts.get(contract_selected, {})
	var terms: Dictionary = current if not current.is_empty() else HuntingContracts.OFFERS[contract_selected]
	var kind := contract_selected.capitalize()
	var target: Dictionary = Alien.TYPES[kind]
	contract_preview.show()
	show_target(kind)
	show_plate(hunt_maps[contract_selected], "HUNTING CONTRACT", kind + " hunt")
	threat.text = "%s damage per shot   /   %d m range" % [UiKit.number(target["damage"]), target["range"]]
	var required := int(terms["required"])
	var progress := int(terms.get("progress", 0))
	objective_state.text = "%s / %s" % [UiKit.number(progress), UiKit.number(required)]
	var plural := "Heavies" if kind == "Heavy" else kind + "s"
	contract_objective.text = "Destroy %s %s" % [UiKit.number(required), kind if required == 1 else plural]
	contract_progress.show()
	contract_progress.steps = required if required <= 50 else 0
	contract_progress.share = float(progress) / required
	reward_title.text = "REWARD"
	contract_reward.text = hunt_reward(terms)
	if HuntingContracts.ready(current):
		contract_reward.text += "    /    Reward pending: wallet full"
	contract_accept.visible = current.is_empty()
	contract_abandon.visible = not current.is_empty()
	if current.is_empty() and blocker.is_empty() and sector.active_contracts.size() >= HuntingContracts.MAX_ACTIVE:
		blocker = "Complete or abandon an active hunt to free a slot."
		contract_status.text = blocker
		contract_status.show()
	contract_accept.disabled = not blocker.is_empty()
	contract_abandon.disabled = not blocker.is_empty()
	contract_accept.tooltip_text = contract_status.text if not blocker.is_empty() else "Hunt rewards pay automatically on completion."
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


# A tracked side quest can override automatic guidance. Only offer a contact
# that belongs to the displayed story step, never navigation's fallback.
func story_contact_key(step: Dictionary) -> String:
	if sector.preflight or step.is_empty():
		return ""
	var key := ""
	var destination := int(step.get("map", 0 if step["type"] == "deliver" else -1))
	if destination >= 0 and destination != sector.map_id:
		key = "gate%d" % SectorMaps.first_hop(sector.map_id, destination)
	elif step["type"] in Story.POSITIONAL:
		key = "story_" + step["id"]
	elif step["type"] == "deliver" and sector.player.position.distance_to(Sector.STATION_POSITION) > Sector.REPAIR_RADIUS:
		key = "station"
	return key if not key.is_empty() and sector.hud.navigation.has_contact(key) else ""


func plot_story() -> void:
	var live := sector.story_state()
	if not story_view or story_selected != live.get("step", -1):
		return
	var key := story_contact_key(Story.current(live))
	if not key.is_empty():
		sector.hud.navigation.sync_waypoint()
		sector.hud.navigation.choose_contact(key)
		sector.set_paused(false)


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
		story_headers[number].get_parent().visible = number <= chapter
	for index in story_choices.size():
		story_choices[index].visible = index < finish
		if index >= finish:
			continue
		var state := "COMPLETE" if index < reached else ("CURRENT" if index == reached else "LOCKED")
		StationUi.set_text(story_states[index], state)
		var ink := FlightHud.GREEN if index < reached else (StationUi.AMBER if index == reached else StationUi.MUTED)
		if story_states[index].get_theme_color("font_color") != ink:
			story_states[index].add_theme_color_override("font_color", ink)
		story_choices[index].text = "%d. %s" % [index - Story.chapter_start(Story.chapter(index)) + 1, Story.STEPS[index]["title"]]
		story_choices[index].disabled = index > reached
		story_choices[index].set_pressed_no_signal(index == story_selected)
	var step: Dictionary = Story.STEPS[story_selected]
	var current := story_selected == reached
	var section := Story.chapter(story_selected)
	var location: int = step.get("map", 0)
	contract_preview.visible = step["type"] == "kill"
	show_plate(location, "%s   /   %s   /   %02d" % [str(Story.CHAPTERS[section]["label"]).to_upper(),
		str(Story.CHAPTERS[section]["title"]).to_upper(), story_selected - Story.chapter_start(section) + 1], step["title"])
	if contract_preview.visible:
		show_target(step["kind"])
	contract_progress.visible = true
	contract_progress.steps = step["required"] if step["type"] != "scan" and step["required"] <= 50 else 0
	contract_objective.text = step["objective"]
	if current:
		var scan := sector.story_sites.scan_seconds if is_instance_valid(sector.story_sites) else 0.0
		var progress := minf(scan, step["required"]) if step["type"] == "scan" else float(story["progress"])
		contract_progress.share = progress / step["required"]
		objective_state.text = "%d / %d%s" % [floori(progress), step["required"], " S" if step["type"] == "scan" else ""]
	else:
		objective_state.text = "COMPLETE"
		objective_state.self_modulate = FlightHud.GREEN
		contract_progress.share = 1.0
	story_contact.text = Story.CONTACTS[step["contact"]]["name"].to_upper()
	story_listen.text = "STOP" if sector.story_sites.radio.replay_id == StoryRadio.line(step, "briefing") else "LISTEN"
	story_listen.disabled = live.is_empty() or not sector.story_sites.radio.enabled()
	story_listen.tooltip_text = "Enable story dialogue in Audio settings" if story_listen.disabled else "Replay this mission's radio messages"
	story_briefing.text = step["briefing"]
	story_portrait.texture = StorySites.portrait(step["contact"])
	story_tip.text = "TIP: " + Story.hint(step, sector.map_id) if current else Story.debrief(step, story)
	reward_title.text = "REWARD" if current else "PAID"
	contract_reward.text = payout(step["credits"], step["research"])
	if step.has("lab"):
		contract_reward.text += "\nFoundry    " + CargoResources.describe(step["lab"])
	var pending := sector.session.combat.station_waiting()
	story_waypoint.visible = current and not live.is_empty() and not story_contact_key(step).is_empty()
	story_deliver.visible = current and step["type"] == "deliver" and not story_waypoint.visible
	var status := blocker
	if story_deliver.visible:
		if status.is_empty():
			status = sector.station_blocker("to deliver cargo")
		var needed := CargoResources.describe({step["resource"]: step["required"]})
		story_deliver.text = "DELIVER " + needed.to_upper()
		if status.is_empty() and int(sector.cargo.get(step["resource"], 0)) < int(step["required"]):
			status = "Need %s in your active ship's cargo." % needed
	story_deliver.disabled = not status.is_empty() or pending
	story_skip.visible = Story.can_skip(story)
	story_skip.text = "CONFIRM SKIP / PAY REMAINING REWARDS" if story_skip_chapter == chapter else "SKIP " + str(Story.CHAPTERS[chapter]["label"]).to_upper()
	story_skip.disabled = not blocker.is_empty() or pending
	contract_status.text = status
	contract_status.visible = not status.is_empty()
	story_deliver.tooltip_text = contract_status.text
