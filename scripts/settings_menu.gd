class_name SettingsMenu
extends Control
## Pause navigation and settings use normal Controls for mouse and keyboard access.

var sector: Sector
var panel: PanelContainer
var pause_panel: PanelContainer
var flight_scrim: ColorRect
var hud_was_visible := false
var flight_state: Label
var flight_plate: UiKit.Plate
var flight_map := -1
var flight_task: Label
var flight_objective: Label
var flight_ship: Label
var flight_values: Array[Label] = []
var flight_meters: Array[UiKit.Meter] = []
var tabs: TabContainer
var scroll_fade: TextureRect
var slider_values: Dictionary[HSlider, Label] = {}
var sensitivity: HSlider
var sensitivity_label: Label
var master: HSlider
var effects: HSlider
var music: HSlider
var ambience: HSlider
var engines: HSlider
var night_mode: CheckButton
var mute: CheckButton
var fullscreen: CheckButton
var vsync: CheckButton
var frame_rate_limit: LineEdit
var frame_rate_help: Label
var fullscreen_help: Label
var quality: OptionButton
var graphics_options: Dictionary[String, OptionButton] = {}
var filtering_status: Label
var bloom: CheckButton
var ssao: CheckButton
var renderer: OptionButton
var renderer_status: Label
var preset: OptionButton
## Shown while a preset change compiles its shaders.
var compile_status: Label
## Cinematic toggles by setting name: ssil, ssr, volumetric_fog, color_grade, film_effects.
var graphics_toggles: Dictionary[String, CheckButton] = {}
## Controls that only the Forward+ (Cinematic) renderer can apply.
var cinematic_controls: Array[Control] = []
var performance: CheckButton
var net_simulator: CheckButton
var resolution: OptionButton
var hud_scale: OptionButton
var resolutions: Array[Vector2i] = []
var binding_buttons: Dictionary[String, Button] = {}
var binding_help: Label
var controller: GamepadSettings
var quickslots_button: Button
var hud_editor_button: Button
var save_status: Label
var back_button: Button
var resume_button: Button
var main_menu_button: Button
var ship_menus_button: Button
var reset_button: Button
## Offline only: deletes the saved offline pilot after a second press.
var reset_progress_button: Button
var reset_progress_armed_msec: int = -1
var pilot_plate: UiKit.Plate
var pilot_save: Label
var pilot_art: TextureRect
var pilot_model := ""
var pilot_credits: Label
var pilot_sector: Label
var pilot_mission: Label
var pilot_ships: Label
var pilot_progress: Label
var pilot_meter: UiKit.Meter
## Desktop offline only, while another copy's lock keeps this one from saving:
## clears that lock after a second press.
var recovery_card: Control
var recover_lock_button: Button
var recover_lock_armed_msec: int = -1
var pending_action: String = ""
var from_connection: bool = false
var reduce_motion: CheckButton
var dialogue: HSlider
var accessibility: AccessibilitySettings


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = StationUi.page_theme()
	flight_scrim = ColorRect.new()
	flight_scrim.color = Color(0.006, 0.012, 0.025, 0.72)
	flight_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flight_scrim)
	flight_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flight_scrim.hide()
	pause_panel = make_panel(pause_size())
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	pause_panel.add_child(columns)
	var pause_rows := StationUi.rows(columns, 16)
	pause_rows.custom_minimum_size.x = 328
	pause_rows.add_theme_constant_override("separation", 8)
	var title := StationUi.header(pause_rows, "FLIGHT MENU", "PAUSED")
	flight_state = title.get_parent().get_child(0)
	resume_button = button(pause_rows, "RESUME FLIGHT", func(): sector.set_paused(false))
	StationUi.primary(resume_button)
	var brackets := StationUi.InspectionCursor.new()
	brackets.inset = -4
	resume_button.add_theme_stylebox_override("focus", brackets)
	ship_menus_button = entry(pause_rows, "All menus", func(): sector.main_menu.show_home())
	ship_menus_button.tooltip_text = "Every console page opens in flight. Change ships or equipment at Outpost 01."
	entry(pause_rows, "Settings", func(): open())
	# Shift-click and the Ctrl + Alt chord open these from the keyboard; a
	# controller reaches them here. They appear only while one is in use.
	quickslots_button = entry(pause_rows, "Quickslots", func(): sector.set_paused(false); sector.hud.ammo_bar.begin_editing())
	hud_editor_button = entry(pause_rows, "HUD layout", func(): sector.set_paused(false); sector.hud.layout.set_editing(true))
	sync_pause_entries()
	entry(pause_rows, "Multiplayer session", sector.session.open_menu).visible = not Sector.browser
	main_menu_button = entry(pause_rows, "Quit to main menu", sector.session.quit_to_menu, true)
	entry(pause_rows, "Quit to desktop", func(): get_tree().quit(), true).visible = not Sector.browser
	build_flight_summary(columns)
	pause_panel.tooltip_text = "In multiplayer, the world keeps running while menus are open."
	pause_panel.hide()
	# Hidden containers can retain an earlier text measurement. Recenter during
	# the layout pass that resolves it, before the first visible frame is drawn.
	pause_panel.minimum_size_changed.connect(layout_pause)
	pause_panel.visibility_changed.connect(toggle_flight_backdrop)
	panel = make_panel(Vector2(1050, 640))
	var rows := StationUi.rows(panel)
	StationUi.header(rows, "SETTINGS", "SYSTEM")
	tabs = TabContainer.new()
	tabs.theme = settings_theme()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	for state: String in ["selected", "unselected", "hovered", "focus"]:
		var style := StationUi.tab_style(state)
		style.content_margin_left = 36
		style.content_margin_right = 36
		tabs.add_theme_stylebox_override("tab_" + state, style)
	var viewport := PanelContainer.new()
	viewport.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(viewport)
	viewport.add_child(tabs)
	scroll_fade = TextureRect.new()
	scroll_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll_fade.size_flags_vertical = Control.SIZE_SHRINK_END
	scroll_fade.custom_minimum_size.y = 25
	scroll_fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var fade := GradientTexture2D.new()
	fade.width = 1
	fade.height = 32
	fade.fill_to = Vector2.DOWN
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(StationUi.SURFACE, 0))
	fade.gradient.set_color(1, StationUi.SURFACE)
	scroll_fade.texture = fade
	viewport.add_child(scroll_fade)
	tabs.tab_changed.connect(func(_index: int): update_scroll_fade.call_deferred())
	build_controls(page("Controls"))
	build_audio(page("Audio"))
	build_graphics(page("Graphics"))
	build_pilot(page("Pilot"))
	tabs.set_tab_hidden(tabs.get_tab_count() - 1, not sector.offline)
	accessibility = AccessibilitySettings.new(self, page("Accessibility"))
	for index in tabs.get_tab_count():
		tabs.set_tab_title(index, tabs.get_tab_title(index).to_upper())
	var footer := HBoxContainer.new()
	rows.add_child(footer)
	binding_help = StationUi.text(footer, "", 17, StationUi.AMBER)
	binding_help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	binding_help.hide()
	tabs.tab_changed.connect(func(_index: int): binding_help.hide())
	compile_status = StationUi.text(footer, "Preparing graphics...", 16)
	compile_status.add_theme_color_override("font_color", StationUi.AMBER)
	compile_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	compile_status.hide()
	save_status = StationUi.text(footer, "", 16)
	save_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	back_button = button(footer, "", close)
	GamepadPrompts.track(back_button, "Back  /  Esc", "Back  /  B")
	back_button.custom_minimum_size.x = 180
	panel.hide()
	get_viewport().gui_focus_changed.connect(reveal_setting, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(func():
		layout()
		if panel.visible:
			sync_resolution())
	layout()


func build_pilot(page_rows: VBoxContainer) -> void:
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 20)
	StationUi.card(page_rows).add_child(identity)
	pilot_plate = UiKit.plate(identity, 320)
	pilot_plate.focus.y = 0.8
	pilot_plate.show_art(preload("res://assets/ui/menu/hangar-background.png"), "", "Offline pilot")
	pilot_art = StationUi.art(pilot_plate, "ship", Vector2.ZERO)
	pilot_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pilot_art.anchor_left = 0.24
	pilot_art.anchor_bottom = 0.94
	pilot_plate.move_child(pilot_art, 0)
	var profile := StationUi.rows(identity, 16)
	profile.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile.add_theme_constant_override("separation", 10)
	UiKit.section(profile, "Offline pilot").hide()
	pilot_save = UiKit.stat(profile, "Progress", "")
	pilot_mission = UiKit.stat(profile, "Story mission", "")
	pilot_ships = UiKit.stat(profile, "Ships owned", "")
	pilot_credits = UiKit.stat(profile, "Credits", "")
	pilot_sector = UiKit.stat(profile, "Active sector", "")
	for value: Label in [pilot_save, pilot_mission, pilot_ships, pilot_credits, pilot_sector]:
		value.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.get_parent().get_child(0).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pilot_progress = UiKit.section(profile, "Campaign")
	pilot_meter = UiKit.meter(profile)
	profile.sort_children.connect(profile.queue_redraw)
	profile.draw.connect(draw_dividers.bind(profile, pilot_progress.get_parent()))
	recovery_card = StationUi.card(page_rows)
	var recovery := StationUi.rows(recovery_card)
	UiKit.section(recovery, "Save recovery").hide()
	StationUi.text(recovery, "Close any other copy of Dorbit first. Recovery reloads your last save and discards unsaved changes.", 17)
	var rows := StationUi.rows(StationUi.card(page_rows), 16)
	UiKit.section(rows, "Reset offline pilot", "", FlightHud.RED).hide()
	StationUi.text(rows, "Starting over permanently deletes your offline progress on this device. Online pilots are unaffected.", 18)
	var confirmation := HBoxContainer.new()
	rows.add_child(confirmation)
	var note := StationUi.text(confirmation, "Press twice within five seconds to confirm.", 16, StationUi.MUTED)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reset_progress_button = button(confirmation, RESET_PROGRESS, reset_progress)
	reset_progress_button.custom_minimum_size = Vector2(256, 44)
	reset_progress_button.add_theme_color_override("font_color", FlightHud.RED)
	reset_progress_button.tooltip_text = "Deletes the offline pilot saved on this device: credits, ships, equipment, cargo, contracts, story, Foundry and research. Online pilots are not affected."
	recover_lock_button = button(recovery, RECOVER_LOCK, recover_lock)
	recover_lock_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	recover_lock_button.tooltip_text = "Use only when no other copy of Dorbit is running, for example after a crash. This window then saves the offline pilot; changes made here without saving are replaced by the saved pilot."
	recover_lock_button.hide()
	recovery_card.hide()


func refresh_pilot() -> void:
	var session := sector.session
	var ready := session.local and session.received_snapshot and not session.combat.inventory.is_empty()
	var save := "Unavailable"
	if ready:
		save = "Saved on this device" if session.local_authority.saving() else "This session only"
	elif session.local or session.waiting_for_ownership:
		save = "Loading..."
	StationUi.set_text(pilot_save, save)
	if not ready and pilot_art.visible:
		pilot_model = ""
		pilot_art.hide()
		pilot_plate.show_art(pilot_plate.picture, "", "Offline pilot")
	for item: Control in [pilot_mission.get_parent(), pilot_ships.get_parent(), pilot_credits.get_parent(), pilot_sector.get_parent(), pilot_progress.get_parent(), pilot_meter]:
		item.visible = ready
	if ready:
		var data := session.combat.inventory
		var model := ShipCatalog.canonical(data.ships[data.active_ship])
		if model != pilot_model:
			pilot_model = model
			pilot_art.show()
			StationUi.show_art(pilot_art, model, false)
			pilot_plate.show_art(pilot_plate.picture, "ACTIVE SHIP", ShipCatalog.info(model).name)
		StationUi.set_text(pilot_ships, str(data.ships.size()))
		StationUi.set_text(pilot_credits, UiKit.credits(sector.credits))
		StationUi.set_text(pilot_sector, SectorMaps.MAPS[sector.map_id].name)
		var story := Story.state(data)
		StationUi.set_text(pilot_mission, Story.current(story).get("title", "Complete"))
		var step := int(story.step)
		var chapter := Story.chapter(step)
		var progress := "COMPLETE" if Story.complete(story) else str(Story.CHAPTERS[chapter].label).to_upper()
		StationUi.set_text(pilot_progress, progress)
		pilot_meter.share = float(step) / Story.STEPS.size()


const RESET_PROGRESS := "RESET PROGRESS"
const RESET_CONFIRM := "CONFIRM: DELETE PILOT"
const RESET_CONFIRM_MSEC := 5000
const RECOVER_LOCK := "RECOVER SAVE LOCK"
const RECOVER_CONFIRM := "CONFIRM: NO OTHER COPY RUNS"


## The first press arms the reset; a second press within five seconds deletes
## the offline pilot and docks a new one.
func reset_progress() -> void:
	if reset_progress_armed_msec < 0 or Time.get_ticks_msec() - reset_progress_armed_msec > RESET_CONFIRM_MSEC:
		reset_progress_armed_msec = Time.get_ticks_msec()
		reset_progress_button.text = RESET_CONFIRM
		return
	reset_progress_armed_msec = -1
	reset_progress_button.text = RESET_PROGRESS
	sector.session.reset_local_progress()


## Like reset_progress(): the second press within five seconds clears the lock.
func recover_lock() -> void:
	if recover_lock_armed_msec < 0 or Time.get_ticks_msec() - recover_lock_armed_msec > RESET_CONFIRM_MSEC:
		recover_lock_armed_msec = Time.get_ticks_msec()
		recover_lock_button.text = RECOVER_CONFIRM
		return
	recover_lock_armed_msec = -1
	recover_lock_button.text = RECOVER_LOCK
	sector.session.recover_save_lock()


static func pause_size() -> Vector2:
	return Vector2(1024, 404 if Sector.browser else 444)


func build_flight_summary(columns: HBoxContainer) -> void:
	var summary := StationUi.rows(columns, 16)
	summary.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.get_parent().add_theme_constant_override("margin_left", 0)
	flight_plate = UiKit.plate(summary, 144)
	flight_plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var mission := StationUi.rows(summary, 0)
	mission.get_parent().add_theme_constant_override("margin_top", 8)
	flight_task = UiKit.section(mission, "Objective", "", StationUi.AMBER)
	flight_objective = StationUi.text(mission, "", 20)
	flight_ship = UiKit.section(summary, "Active ship")
	for value: Label in [flight_task, flight_ship]:
		value.add_theme_font_override("font", StationUi.BOLD)
	var gauges := HBoxContainer.new()
	gauges.add_theme_constant_override("separation", 24)
	summary.add_child(gauges)
	for caption: String in ["Hull", "Shield", "Cargo"]:
		var gauge := VBoxContainer.new()
		gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gauges.add_child(gauge)
		flight_values.append(UiKit.stat(gauge, caption, "", FlightHud.INK, 17))
		flight_meters.append(UiKit.meter(gauge))


func refresh_flight_summary() -> void:
	var state := "PAUSED"
	if sector.session.active:
		state = "SOLO FLIGHT" if sector.session.local else "ONLINE  /  FLIGHT CONTINUES"
	StationUi.set_text(flight_state, state)
	if flight_map != sector.map_id:
		flight_map = sector.map_id
		var place: Dictionary = SectorMaps.MAPS[flight_map]
		flight_plate.show_art(UiKit.sector_art(flight_map), "SECTOR  /  " + SectorMaps.code(flight_map),
			str(place.name).get_slice(" / ", 1), place.color)
	var story := sector.story_state()
	var task := ""
	var objective := ""
	if sector.hud.tracking_side():
		var side := sector.story_sites.side
		task = SideQuests.JOBS[side.job].title
		objective = side.objective
	elif not story.is_empty() and not Story.complete(story):
		task = Story.current(story).title
		objective = sector.hud.story_card_objective(story, flight_map, sector.story_sites.scan_seconds)
	flight_objective.get_parent().get_parent().visible = not objective.is_empty()
	StationUi.set_text(flight_task, task.to_upper())
	StationUi.set_text(flight_objective, objective)
	var ship := sector.player
	StationUi.set_text(flight_ship, ShipCatalog.info(ship.ship_model).name.to_upper())
	flight_gauge(0, int(ship.hull), int(ship.max_hull), FlightHud.GREEN)
	flight_gauge(1, int(ship.shield), int(ship.max_shield), FlightHud.CYAN)
	var cargo := CargoResources.units(sector.cargo)
	flight_gauge(2, cargo, sector.cargo_capacity, StationUi.AMBER if cargo >= 0.9 * sector.cargo_capacity else StationUi.MUTED)


func flight_gauge(index: int, amount: int, capacity: int, color: Color) -> void:
	StationUi.set_text(flight_values[index], "%s / %s" % [UiKit.number(amount), UiKit.number(capacity)])
	flight_meters[index].color = color
	flight_meters[index].share = float(amount) / maxi(1, capacity)


## How browser fullscreen behaves right now. Escape reaches the game only while
## web/shell.html holds a Keyboard Lock for this fullscreen session.
func fullscreen_note() -> String:
	if not sector.browser_fullscreen:
		return "%s or the button at the page's right edge enters fullscreen. Some browsers use F11 for their own full screen instead." % GameSettings.binding_text("fullscreen")
	if sector.escape_locked:
		return "Esc opens the menu; hold Esc or press F11 to leave fullscreen."
	return "Esc leaves fullscreen and pauses the game."


func sync_fullscreen() -> void:
	fullscreen.set_pressed_no_signal(sector.fullscreen_enabled())
	fullscreen_help.text = fullscreen_note()


static func frame_rate_note() -> String:
	return "0 = unlimited. The browser also limits FPS to the display refresh rate." if Sector.browser else "Use 0 for no limit. VSync can still cap the frame rate."


static func settings_theme() -> Theme:
	# The group draws the separators. The switches only draw their hover and focus.
	var theme := StationUi.page_theme().duplicate() as Theme
	for state: String in ["normal", "pressed", "disabled", "hover", "hover_pressed", "focus"]:
		var style := theme.get_stylebox(state, "CheckButton").duplicate() as StyleBoxFlat
		style.content_margin_right = 0
		style.border_width_bottom = 0
		if state == "focus":
			style.set_border_width_all(1)
		theme.set_stylebox(state, "CheckButton", style)
	return theme


func layout() -> void:
	if is_instance_valid(sector.main_menu) and sector.main_menu.visible:
		sector.main_menu.fit_panel(panel, Vector2(1050, 640))
	else:
		StationUi.centered(panel, Vector2(1050, 640))
	layout_pause()


func sync_pause_entries() -> void:
	for extra: Button in [quickslots_button, hud_editor_button]:
		extra.visible = GamepadInput.active


## The HUD draws the radio and gate prompt too. Keep each child's visibility
## intact, including a HUD that was already hidden before the menu opened.
func toggle_flight_backdrop() -> void:
	if not is_instance_valid(sector.hud):
		return
	var layer := sector.hud.get_parent() as CanvasLayer
	if pause_panel.is_visible_in_tree():
		hud_was_visible = layer.visible
		layer.hide()
		flight_scrim.show()
		layout_pause()
	elif flight_scrim.visible:
		layer.visible = hud_was_visible
		flight_scrim.hide()


func layout_pause() -> void:
	if pause_panel.is_visible_in_tree():
		StationUi.centered(pause_panel, pause_size())


func make_panel(dimensions: Vector2) -> PanelContainer:
	var result := PanelContainer.new()
	result.add_theme_stylebox_override("panel", StationUi.window_style())
	add_child(result)
	result.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	result.offset_left = -dimensions.x / 2
	result.offset_right = dimensions.x / 2
	result.offset_top = -dimensions.y / 2
	result.offset_bottom = dimensions.y / 2
	return result


func update_scroll_fade() -> void:
	var current := tabs.get_current_tab_control() as ScrollContainer
	if current != null:
		var bar := current.get_v_scroll_bar()
		scroll_fade.visible = bar.value + bar.page < bar.max_value - 1.0


## Keep keyboard focus clear of the lower fade after native follow_focus
## scrolls. Its rounding can clip a pixel on a scaled window.
func reveal_setting(control: Control) -> void:
	if not panel.visible or not is_instance_valid(control) or not control.has_focus():
		return
	var scroll := tabs.get_current_tab_control() as ScrollContainer
	if scroll == null or not scroll.is_ancestor_of(control):
		return
	var rect := scroll.get_global_transform().affine_inverse() * control.get_global_rect()
	var bottom := scroll.size.y - scroll_fade.custom_minimum_size.y
	if rect.end.y > bottom:
		scroll.scroll_vertical += ceili(rect.end.y - bottom)
	elif rect.position.y < 4:
		scroll.scroll_vertical -= ceili(4 - rect.position.y)


func page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	var bar := scroll.get_v_scroll_bar()
	bar.changed.connect(update_scroll_fade)
	bar.value_changed.connect(func(_value: float): update_scroll_fade())
	tabs.add_child(scroll)
	var rows := StationUi.rows(scroll, 0)
	rows.add_theme_constant_override("separation", 12)
	rows.get_parent().add_theme_constant_override("margin_top", 12)
	rows.get_parent().add_theme_constant_override("margin_right", 8)
	rows.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return rows


func button(parent: Node, text: String, action: Callable) -> Button:
	var result := Button.new()
	result.text = text.to_upper()
	result.add_theme_font_override("font", StationUi.tracked(true, 1))
	result.custom_minimum_size.y = 36
	result.pressed.connect(action)
	parent.add_child(result)
	return result


func entry(parent: Node, text: String, action: Callable, secondary: bool = false) -> Button:
	# Pause entries read as a game menu list: left aligned with an accent on focus.
	var result := button(parent, text, action)
	result.custom_minimum_size.y = 44
	result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	StationUi.list_entry(result, secondary)
	return result


## A switch owns its entire row so a click on the name toggles the setting.
func field(rows: VBoxContainer, title: String, control: Control, help: String = "") -> Label:
	var labels := VBoxContainer.new()
	labels.add_theme_constant_override("separation", 0)
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var caption := StationUi.text(labels, title, 19)
	caption.add_theme_font_override("font", StationUi.BOLD)
	var note := StationUi.text(labels, help, 16, StationUi.MUTED)
	note.visible = not help.is_empty()
	control.accessibility_name = title
	if control is CheckButton:
		rows.add_child(control)
		control.add_child(labels)
		labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		labels.offset_right = -272
		labels.minimum_size_changed.connect(func():
			control.custom_minimum_size.y = maxf(48, labels.get_combined_minimum_size().y + 4))
		control.custom_minimum_size.y = 48
	else:
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 48
		row.add_theme_constant_override("separation", 16)
		rows.add_child(row)
		row.add_child(labels)
		row.add_child(control)
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		control.custom_minimum_size = Vector2(256, 38)
	return note


func slider_row(rows: VBoxContainer, title: String, help: String) -> HSlider:
	var track := HBoxContainer.new()
	track.add_theme_constant_override("separation", 16)
	field(rows, title, track, help)
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.get_parent().custom_minimum_size.y = 42
	var slider := HSlider.new()
	slider.max_value = 100.0
	slider.step = 1.0
	slider.accessibility_name = title
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.add_child(slider)
	var value := StationUi.heading(track, "", 19)
	value.custom_minimum_size.x = 76
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	slider_values[slider] = value
	return slider


func checkbox(parent: VBoxContainer, title: String, action: Callable, help: String = "") -> CheckButton:
	var result := CheckButton.new()
	result.toggled.connect(action)
	field(parent, title, result, help)
	return result


func build_dialogue(rows: VBoxContainer) -> void:
	var radio := sector.story_sites.radio
	dialogue = slider_row(rows, "Story dialogue", "Mission radio, logs and memories. Set to zero for text only.")
	var caption := slider_values[dialogue]
	dialogue.tooltip_text = "Mission radio, field logs and memories. Set to zero for text only."
	dialogue.value = radio.level * 100.0
	caption.text = "%d%%" % dialogue.value
	dialogue.value_changed.connect(func(value: float):
		radio.set_level(value / 100.0)
		caption.text = "%d%%" % value
		if radio.save_failed:
			caption.text += "  (unsaved)")


func build_controls(rows: VBoxContainer) -> void:
	sensitivity = slider_row(section(rows, "MOUSE"), "Mouse sensitivity", "Adjust how far the ship turns as you move the mouse.")
	sensitivity_label = slider_values[sensitivity]
	sensitivity.min_value = 0.1
	sensitivity.max_value = 3.0
	sensitivity.step = 0.05
	sensitivity.value_changed.connect(func(value: float):
		sector.settings.sensitivity = value * GameSettings.DEFAULT_SENSITIVITY
		sector.player.mouse_sensitivity = sector.settings.sensitivity
		sensitivity_label.text = "%.2fx" % value
		sector.settings.save())
	StationUi.text(rows, "Select a control, then press a key or mouse button. If it's already in use, the two actions swap.", 17, StationUi.MUTED)
	var columns := binding_grid(rows)
	var flight := section(columns, "MOVEMENT")
	var systems := section(columns, "SHIP SYSTEMS")
	for group: VBoxContainer in [flight, systems]:
		group.add_theme_constant_override("separation", 3)
	var slots := binding_grid(section(rows, "QUICKSLOTS"))
	slots.sort_children.connect(slots.queue_redraw)
	slots.draw.connect(draw_dividers.bind(slots))
	for action: String in GameSettings.ACTIONS:
		if action.begins_with("quickslot_"):
			add_binding(slots, action)
		elif action in ["forward", "backward", "strafe_left", "strafe_right", "move_down", "move_up", "boost", "steer"]:
			add_binding(flight, action)
		else:
			add_binding(systems, action)
	reset_button = button(rows, "Restore default controls", func():
		sector.settings.reset_controls()
		sector.player.mouse_sensitivity = sector.settings.sensitivity
		sector.settings.save()
		sync_controls())
	reset_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	controller = GamepadSettings.new(self, rows)


func binding_grid(parent: VBoxContainer) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	# Stack the cards before the keycaps crowd out the action captions.
	grid.resized.connect(func(): grid.columns = 2 if grid.size.x >= 840 else 1)
	return grid


func add_binding(group: Container, action: String) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.add_child(row)
	var caption := StationUi.text(row, GameSettings.ACTIONS[action], 18)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var binding := button(row, "", func(): begin_binding(action))
	binding.accessibility_name = GameSettings.ACTIONS[action]
	binding.custom_minimum_size.x = 132
	StationUi.inspection_cursor(binding)
	binding.add_theme_font_override("font", StationUi.BOLD)
	binding.add_theme_stylebox_override("normal", keycap())
	binding.tooltip_text = "Choose a key or mouse button. An occupied binding swaps actions; Esc cancels."
	binding_buttons[action] = binding


func build_audio(page_rows: VBoxContainer) -> void:
	var rows := section(page_rows, "VOLUME", 12)
	rows.add_theme_constant_override("separation", 4)
	master = audio_fader(rows, "Master volume", "master", "Overall level for all game audio.")
	music = audio_fader(rows, "Music", "music", "Background score.")
	effects = audio_fader(rows, "Effects volume", "effects", "Combat, interface, engines and environment.")
	engines = audio_fader(rows, "Engines", "engines", "Drive, steering jets and boost within the effects mix.")
	engines.tooltip_text = "Adjust your drive, steering jets and boost within the effects mix."
	ambience = audio_fader(rows, "Environment", "ambience", "Station, sector, gate and alien ambience.")
	ambience.tooltip_text = "Adjust station, sector, gate and alien ambience within the effects mix."
	build_dialogue(rows)
	rows = section(page_rows, "OUTPUT", 12)
	rows.add_theme_constant_override("separation", 4)
	night_mode = checkbox(rows, "Night mode", func(value: bool):
		sector.audio.night_mode = value
		sector.audio.save_preferences(), "Reduce the difference between quiet passages and loud combat.")
	night_mode.tooltip_text = "Reduce the difference between quiet passages and loud combat."
	mute = checkbox(rows, "Mute", func(value: bool):
		sector.audio.muted = value
		sector.audio.save_preferences(), "Silence all audio without changing the mix.")
	var test_sound := button(rows, "Test sound", func(): sector.audio.play_ui("ui_confirm"))
	test_sound.size_flags_horizontal = Control.SIZE_SHRINK_END
	test_sound.custom_minimum_size.x = 256


func audio_fader(rows: VBoxContainer, title: String, key: String, help: String) -> HSlider:
	var slider := slider_row(rows, title, help)
	var caption := slider_values[slider]
	slider.value_changed.connect(func(value: float):
		caption.text = "%d%%" % value
		sector.audio.set(key, value / 100.0)
		sector.audio.save_preferences())
	return slider


func build_graphics(page_rows: VBoxContainer) -> void:
	var rows := section(page_rows, "DISPLAY")
	preset = OptionButton.new()
	for title: String in GameSettings.PRESET_NAMES + ["Custom"]:
		preset.add_item(title)
	preset.set_item_disabled(GameSettings.PRESET_NAMES.size(), true)
	field(rows, "Quality preset", preset, "Choose a preset or fine-tune individual effects under Advanced graphics.")
	preset.item_selected.connect(select_preset)
	fullscreen = CheckButton.new()
	fullscreen.toggled.connect(func(value: bool):
		sector.set_fullscreen(value)
		if Sector.browser:
			# A browser may refuse; show the page's state once it has answered.
			get_tree().create_timer(1.0).timeout.connect(func(): fullscreen.set_pressed_no_signal(sector.fullscreen_enabled())))
	fullscreen_help = field(rows, "Fullscreen", fullscreen, fullscreen_note())
	fullscreen_help.add_theme_color_override("font_color", FlightHud.MUTED)
	fullscreen_help.visible = Sector.browser
	resolution = OptionButton.new()
	field(rows, "Window resolution", resolution, "Choosing a size switches to windowed mode.")
	resolution.tooltip_text = "Selecting a resolution switches to windowed mode. Fullscreen uses your desktop resolution."
	resolution.item_selected.connect(func(index: int):
		sector.settings.resolution = resolutions[index]
		sector.settings.fullscreen = false
		sector.apply_graphics()
		sector.settings.save()
		fullscreen.set_pressed_no_signal(false))
	vsync = checkbox(rows, "VSync", func(value: bool):
		sector.settings.vsync = value
		sector.apply_graphics(false)
		sector.settings.save(), "Sync frames to the screen to reduce tearing.")
	vsync.tooltip_text = "Sync frames to the screen to reduce tearing."
	# Browsers size the canvas to the page and always sync frames to the display.
	resolution.get_parent().visible = not Sector.browser
	vsync.visible = not Sector.browser
	frame_rate_limit = LineEdit.new()
	frame_rate_limit.select_all_on_focus = true
	frame_rate_limit.tooltip_text = "Type a whole number from 0 to %d. Press Enter or leave the field to apply." % GameSettings.MAX_FRAME_RATE
	frame_rate_help = field(rows, "Frame rate limit (FPS)", frame_rate_limit, frame_rate_note())
	frame_rate_limit.text_submitted.connect(func(_text: String): apply_frame_rate_limit())
	frame_rate_limit.focus_exited.connect(apply_frame_rate_limit)
	build_interface(page_rows)
	rows = section(page_rows, "ADVANCED GRAPHICS")
	rows.add_theme_constant_override("separation", 4)
	renderer = OptionButton.new()
	renderer.add_item("Cinematic (Forward+)")
	renderer.add_item("Compatibility")
	renderer.tooltip_text = "Cinematic uses Vulkan or Direct3D 12 for the full lighting and post-processing set. Compatibility uses OpenGL and suits older or integrated GPUs. Applies after a restart."
	renderer_status = field(rows, "Renderer", renderer)
	renderer.item_selected.connect(func(index: int):
		sector.settings.renderer = GameSettings.RENDERERS.keys()[index]
		save_graphics())
	# The browser build always uses Compatibility.
	renderer.get_parent().visible = not Sector.browser
	renderer_status.visible = not Sector.browser
	graphics_choice(rows, "msaa_3d", "Antialiasing", ["Off", "2x MSAA", "4x MSAA", "8x MSAA"],
		"Smooth jagged edges on ships and stations. FSR 2 replaces this setting when active.")
	quality = graphics_options.msaa_3d
	graphics_choice(rows, "render_scale", "3D render scale", ["Off / Native (100%)", "85%", "75%", "50%"],
		"Lower the scale for smoother flight. Menus and the HUD stay sharp.")
	var filtering := graphics_choice(rows, "anisotropic_filtering", "Anisotropic filtering", ["Off", "2x", "4x", "8x", "16x"],
		"Sharpens angled textures. Strength changes require a restart; Off applies immediately.")
	filtering_status = StationUi.text(filtering.get_parent(), "", 16, StationUi.MUTED)
	bloom = checkbox(rows, "Bloom / glow", func(value: bool):
		sector.settings.bloom = value
		save_graphics(), "Adds a soft halo around bright lights and lasers. Low to medium cost.")
	ssao = checkbox(rows, "Ambient occlusion (SSAO)", func(value: bool):
		sector.settings.ssao = value
		save_graphics(), "Shades corners and crevices on ships and structures. Low to medium cost.")
	graphics_choice(rows, "shadow_quality", "Shadows", ["Off", "Low", "Medium", "High"],
		"Low uses simpler shadows. On Cinematic, Medium and High soften shadow edges with distance.")
	graphics_choice(rows, "effects_quality", "Combat effects", ["Off", "Low", "High"],
		"Controls laser, impact and explosion visuals. Lower levels help in busy fights.")
	graphics_toggle(rows, "color_grade", "Cinematic color grade",
		"Cool shadows and warm highlights. No measurable cost.")
	rows = section(page_rows, "CINEMATIC EFFECTS")
	rows.add_theme_constant_override("separation", 4)
	graphics_choice(rows, "temporal_aa", "Temporal antialiasing", ["Off", "TAA", "FSR 2"],
		"Smooths shimmering edges and highlights over several frames. FSR 2 replaces MSAA and also upscales lower render scales.")
	cinematic_controls.append(graphics_options.temporal_aa)
	graphics_toggle(rows, "ssil", "Indirect light (SSIL)",
		"Lets lit hulls and station plating bounce color onto nearby surfaces. Medium cost.", true)
	graphics_toggle(rows, "ssr", "Screen-space reflections",
		"Polished hulls and station armour reflect the scene. Medium to high cost.", true)
	graphics_toggle(rows, "volumetric_fog", "Volumetric light shafts",
		"Faint nebula dust scatters sunlight into shafts around ships and rock. High cost.", true)
	graphics_toggle(rows, "film_effects", "Lens and film effects",
		"Subtle vignette, edge color fringing and film grain. Low cost.")
	graphics_toggles.film_effects.visible = not Sector.browser
	for control: Control in cinematic_controls:
		control.tooltip_text = "Requires the Cinematic renderer."
	if Sector.browser:
		# Browsers always use Compatibility, which cannot apply this section.
		rows.get_parent().get_parent().visible = false
	build_diagnostics(page_rows)


func build_diagnostics(page_rows: VBoxContainer) -> void:
	var rows := section(page_rows, "DIAGNOSTICS")
	performance = checkbox(rows, "Show performance overlay", func(value: bool):
		sector.settings.show_performance = value
		sector.apply_graphics(false)
		sector.settings.save(), "Show frame rate and rendering statistics during flight.")
	net_simulator = checkbox(rows, "Simulate network conditions", func(value: bool):
		sector.session.use_net_simulator = value,
		"Takes effect on your next connection and resets when you quit. Press F8 to adjust lag and packet loss.")
	net_simulator.visible = not Sector.browser


## A switch for a boolean graphics setting, with its help text below.
func graphics_toggle(rows: VBoxContainer, setting: String, title: String, help: String, cinematic_only: bool = false) -> void:
	var toggle := checkbox(rows, title, func(value: bool):
		sector.settings.set(setting, value)
		save_graphics(), help)
	graphics_toggles[setting] = toggle
	if cinematic_only:
		cinematic_controls.append(toggle)


func apply_frame_rate_limit() -> void:
	var text := frame_rate_limit.text.strip_edges()
	# Check the range before integer conversion so oversized pasted numbers cannot overflow.
	if not text.is_valid_int() or text.to_float() < 0 or text.to_float() > GameSettings.MAX_FRAME_RATE:
		frame_rate_help.text = "Enter a whole number from 0 to %d. 0 = unlimited." % GameSettings.MAX_FRAME_RATE
		frame_rate_help.add_theme_color_override("font_color", FlightHud.RED)
		return
	var value := int(text)
	frame_rate_limit.text = str(value)
	frame_rate_help.text = frame_rate_note()
	frame_rate_help.add_theme_color_override("font_color", FlightHud.MUTED)
	if value != sector.settings.frame_rate_limit:
		sector.settings.frame_rate_limit = value
		save_graphics()


func graphics_choice(rows: VBoxContainer, setting: String, title: String, choices: Array, help: String) -> Label:
	var choice := OptionButton.new()
	for text: String in choices:
		choice.add_item(text)
	graphics_options[setting] = choice
	choice.item_selected.connect(func(index: int):
		sector.settings.set(setting, GameSettings.GRAPHICS_LEVELS[setting][index])
		# Selecting FSR 2 turns MSAA off; the selector then shows that.
		sector.settings.normalize_antialiasing()
		save_graphics()
		graphics_options.msaa_3d.select(GameSettings.GRAPHICS_LEVELS.msaa_3d.find(sector.settings.msaa_3d)))
	return field(rows, title, choice, help)


func save_graphics() -> void:
	sector.apply_graphics(false)
	sector.settings.save()
	sync_filtering_status()
	sync_renderer()
	# Behind the opening menu the flight view is not drawn, so new effects would
	# compile at START; draw it once now. The browser keeps its loading-time pass.
	if not Sector.browser:
		sector.warm_flight_view()


## A preset can enable several effects at once, whose first frame compiles
## their shaders. Show that before the frame stalls, and keep the notice up
## until the menu's warm-up pass has drawn them.
func select_preset(index: int) -> void:
	if index >= GameSettings.PRESETS.size():
		return
	compile_status.show()
	await get_tree().process_frame
	await get_tree().process_frame
	sector.settings.apply_preset(index)
	save_graphics()
	sync_controls()
	await get_tree().process_frame
	await get_tree().process_frame
	while is_instance_valid(sector.browser_warmup) and sector.browser_warmup.busy():
		await get_tree().process_frame
	# The flight view or the warm-up pass has now drawn this preset; a later
	# start need not sweep it. In flight the view behind Settings draws it.
	if not sector.browser and not OS.has_feature("web"):
		BrowserWarmup.record_variants(PackedStringArray([GameSettings.PRESET_NAMES[index].to_lower()]))
	compile_status.hide()


func sync_renderer() -> void:
	var requested := sector.settings.renderer
	var active := GameSettings.active_renderer()
	renderer.select(GameSettings.RENDERERS.keys().find(requested))
	var preset_index := sector.settings.preset_index()
	preset.select(preset_index if preset_index >= 0 else GameSettings.PRESET_NAMES.size())
	var notice := GameSettings.renderer_notice(requested, GameSettings.startup_renderer(), active)
	renderer_status.text = notice
	if notice.begins_with("Active"):
		renderer_status.text = notice.trim_suffix(".") + ", %s." % RenderingServer.get_current_rendering_driver_name().capitalize()
	renderer_status.add_theme_color_override("font_color", FlightHud.RED if notice.begins_with("Cinematic could not") else (StationUi.AMBER if notice.begins_with("Restart") else FlightHud.MUTED))
	for control: Control in cinematic_controls:
		control.set("disabled", active != "cinematic")
	var msaa := graphics_options.msaa_3d
	msaa.disabled = sector.settings.fsr2_active()
	msaa.tooltip_text = "FSR 2 antialiases instead. Choose TAA or Off under Temporal antialiasing to use MSAA." if msaa.disabled else ""


func sync_filtering_status() -> void:
	var requested := sector.settings.anisotropic_filtering
	var active := GameSettings.startup_filtering_level()
	if requested == 0:
		filtering_status.text = "Filtering is off."
	elif requested == active:
		filtering_status.text = "Active filtering: %dx." % (1 << active)
	else:
		filtering_status.text = "Restart to apply %dx filtering (currently %dx)." % [1 << requested, 1 << active]


## Draw between visible settings, ignoring the section heading and hidden rows.
func draw_dividers(rows: Container, until: Control = null) -> void:
	var bottom := -1.0
	for child: Control in rows.get_children():
		if child == until:
			break
		if not child.visible or (rows is VBoxContainer and child.get_index() == 0):
			continue
		if rows is GridContainer and child.get_index() % rows.columns != 0:
			continue
		if bottom >= 0.0:
			var y := floorf((child.position.y + bottom) * 0.5)
			# Primitive hairlines remain a pixel wide on the 960 x 600 canvas.
			rows.draw_line(Vector2(0, y), Vector2(rows.size.x, y), Color(StationUi.LINE, 0.64))
		bottom = child.position.y + child.size.y


func section(parent: Node, title: String, padding: int = 16) -> VBoxContainer:
	var card := StationUi.card(parent)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := StationUi.rows(card)
	rows.get_parent().add_theme_constant_override("margin_top", padding)
	rows.get_parent().add_theme_constant_override("margin_bottom", padding)
	rows.add_theme_constant_override("separation", 6)
	UiKit.section(rows, title).hide()
	rows.sort_children.connect(rows.queue_redraw)
	rows.draw.connect(draw_dividers.bind(rows))
	return rows


func open(connection: bool = false) -> void:
	if not connection and sector.main_menu.route_page("settings"):
		return
	from_connection = connection
	sector.set_paused(true)
	sector.shop.hide()
	sector.equipment_menu.hide()
	sector.hud.quests.hide()
	sector.session.menu.hide()
	pause_panel.hide()
	back_button.visible = not sector.main_menu.visible or from_connection
	panel.show()
	layout()
	sync_controls()
	if back_button.visible:
		back_button.grab_focus()
	else:
		tabs.get_tab_bar().grab_focus()


func close() -> void:
	dismiss()
	if sector.preflight and not from_connection:
		sector.main_menu.show_home()
		return
	if from_connection:
		sector.session.open_menu()
	elif sector.main_menu.visible:
		sector.set_paused(false)
	else:
		pause_panel.show()
		resume_button.grab_focus()


func dismiss() -> void:
	if panel.visible:
		apply_frame_rate_limit()
	pending_action = ""
	reset_progress_armed_msec = -1
	reset_progress_button.text = RESET_PROGRESS
	recover_lock_armed_msec = -1
	recover_lock_button.text = RECOVER_LOCK
	panel.hide()
	pause_panel.hide()


func sync_controls() -> void:
	sensitivity.set_value_no_signal(sector.settings.sensitivity / GameSettings.DEFAULT_SENSITIVITY)
	sensitivity_label.text = "%.2fx" % sensitivity.value
	for action: String in binding_buttons:
		binding_buttons[action].text = GameSettings.key_label(action).to_upper()
		binding_buttons[action].add_theme_stylebox_override("normal", keycap())
	controller.sync()
	master.set_value_no_signal(sector.audio.master * 100.0)
	effects.set_value_no_signal(sector.audio.effects * 100.0)
	music.set_value_no_signal(sector.audio.music * 100.0)
	ambience.set_value_no_signal(sector.audio.ambience * 100.0)
	engines.set_value_no_signal(sector.audio.engines * 100.0)
	for slider: HSlider in [master, music, effects, engines, ambience]:
		slider_values[slider].text = "%d%%" % slider.value
	night_mode.set_pressed_no_signal(sector.audio.night_mode)
	mute.set_pressed_no_signal(sector.audio.muted)
	sync_fullscreen()
	vsync.set_pressed_no_signal(sector.settings.vsync)
	frame_rate_limit.text = str(sector.settings.frame_rate_limit)
	frame_rate_help.text = frame_rate_note()
	frame_rate_help.add_theme_color_override("font_color", FlightHud.MUTED)
	for setting: String in graphics_options:
		graphics_options[setting].select(GameSettings.GRAPHICS_LEVELS[setting].find(sector.settings.get(setting)))
	hud_scale.select(HudScale.STEPS.find(sector.settings.hud_scale))
	accessibility.sync()
	sync_filtering_status()
	bloom.set_pressed_no_signal(sector.settings.bloom)
	ssao.set_pressed_no_signal(sector.settings.ssao)
	for setting: String in graphics_toggles:
		graphics_toggles[setting].set_pressed_no_signal(sector.settings.get(setting))
	sync_renderer()
	performance.set_pressed_no_signal(sector.show_performance)
	net_simulator.set_pressed_no_signal(sector.session.use_net_simulator)
	sync_resolution()
	binding_help.text = ""
	binding_help.hide()


func sync_resolution() -> void:
	if Sector.browser:
		return
	resolutions = sector.available_resolutions()
	var current := DisplayServer.window_get_size()
	if current not in resolutions:
		resolutions.append(current)
	resolution.clear()
	for pixels in resolutions:
		resolution.add_item("%d x %d" % [pixels.x, pixels.y])
	resolution.select(resolutions.find(current))


static func keycap() -> StyleBoxFlat:
	if not StationUi.cached.has("keycap"):
		var value := StationUi.chamfer(StationUi.DEEP, StationUi.LINE, 0, 0)
		value.border_width_bottom = 3
		value.border_color = Color("3d4d57")
		StationUi.cached["keycap"] = value
	return StationUi.cached["keycap"]


func begin_binding(action: String) -> void:
	pending_action = action
	binding_help.show()
	binding_help.add_theme_color_override("font_color", StationUi.AMBER)
	binding_buttons[action].text = "PRESS A KEY..."
	binding_buttons[action].add_theme_stylebox_override("normal", StationUi.style(Color("30251a"), StationUi.AMBER))
	binding_help.text = "%s   /   Press a key or mouse button. Esc cancels." % GameSettings.ACTIONS[action]


func _input(event: InputEvent) -> void:
	if not panel.visible:
		return
	if not controller.pending.is_empty() and event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		controller.cancel()
	elif not pending_action.is_empty():
		get_viewport().set_input_as_handled()
		if event.is_action_pressed("pause_game"):
			pending_action = ""
			sync_controls()
		elif event.is_pressed() and not event.is_echo():
			var code := 0
			if event is InputEventKey:
				code = event.physical_keycode if event.physical_keycode != 0 else event.keycode
			elif event is InputEventMouseButton:
				code = -event.button_index
			if not GameSettings.valid_binding(code):
				binding_help.add_theme_color_override("font_color", FlightHud.RED)
				binding_help.text = "That input is reserved or unsupported. Choose another key or mouse button. Esc cancels."
				return
			var other: Variant = sector.settings.bindings.find_key(code)
			var action := pending_action
			sector.settings.rebind(pending_action, code)
			sector.settings.save()
			pending_action = ""
			sync_controls()
			if other != null and other != action:
				binding_help.text = "Swapped bindings for %s and %s." % [GameSettings.ACTIONS[action], GameSettings.ACTIONS[other]]
				binding_help.add_theme_color_override("font_color", FlightHud.GREEN)
				binding_help.show()
	elif event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		close()


func _process(_delta: float) -> void:
	main_menu_button.visible = sector.session.active or sector.session.offline_main_menu()
	main_menu_button.tooltip_text = "Stops the development host and disconnects its pilots." if sector.session.active and multiplayer.is_server() else ""
	var show_pause := sector.paused and not sector.hud.layout.editing and not sector.preflight and not sector.main_menu.visible and not sector.session.menu.visible and not panel.visible and not sector.shop.visible and not sector.equipment_menu.visible and not sector.hud.quests.visible and not sector.hud.navigation.overview.visible
	sync_pause_entries()
	if show_pause:
		refresh_flight_summary()
	if show_pause and not pause_panel.visible:
		pause_panel.show()
		resume_button.grab_focus()
	pause_panel.visible = show_pause
	if panel.visible:
		layout()
		save_status.text = "Could not save settings. Changes will last for this session." if sector.settings.save_failed or sector.audio.save_failed else "Saved on this device"
		save_status.visible = sector.settings.save_failed or sector.audio.save_failed
		if pilot_plate.is_visible_in_tree():
			refresh_pilot()
		reset_progress_button.visible = sector.offline
		var ownership := sector.session.ownership
		recovery_card.visible = sector.offline and ownership != null and ownership.lock_blocked
		recover_lock_button.visible = recovery_card.visible
		if recover_lock_armed_msec >= 0 and Time.get_ticks_msec() - recover_lock_armed_msec > RESET_CONFIRM_MSEC:
			recover_lock_armed_msec = -1
			recover_lock_button.text = RECOVER_LOCK
		if reset_progress_armed_msec >= 0 and Time.get_ticks_msec() - reset_progress_armed_msec > RESET_CONFIRM_MSEC:
			reset_progress_armed_msec = -1
			reset_progress_button.text = RESET_PROGRESS
		save_status.add_theme_color_override("font_color", FlightHud.RED if sector.settings.save_failed or sector.audio.save_failed else FlightHud.GREEN)


func build_interface(page_rows: VBoxContainer) -> void:
	var rows := section(page_rows, "INTERFACE")
	hud_scale = OptionButton.new()
	for text: String in HudScale.LABELS:
		hud_scale.add_item(text)
	field(rows, "HUD scale", hud_scale, "Choose Auto to fit the flight HUD to your screen.")
	hud_scale.item_selected.connect(func(index: int):
		sector.settings.hud_scale = HudScale.STEPS[index]
		sector.settings.save())
	reduce_motion = checkbox(rows, "Reduce motion", func(value: bool):
		set_reduce_motion(value)
		sector.settings.save(), "Skip menu animations and the launch sequence.")
	reduce_motion.tooltip_text = "Turns off menu transitions, hover glides, the idle hangar orbit, backdrop drift, card shimmer and the launch sequence."
	panel.visibility_changed.connect(func(): reduce_motion.set_pressed_no_signal(sector.settings.reduce_motion))


func set_reduce_motion(value: bool) -> void:
	sector.settings.reduce_motion = value
	MenuMotion.reduced = value
	StationUi.set_glass_motion(not value)
	# Running transitions, count-ups and flashes end in their final state now.
	if value and is_instance_valid(sector.main_menu):
		sector.main_menu.snap_motion()
