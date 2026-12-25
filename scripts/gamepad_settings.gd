class_name GamepadSettings
extends RefCounted
## The CONTROLLER card on the Settings Controls page: stick response and
## buttons, captured from the controller itself.

const HELP := "Left stick flies and right stick steers. Select an action, then press a button, or hold %s and press a button for its second function. A button already in use swaps."
const FLIGHT := [GamepadBindings.SHIFT, "move_down", "move_up", "boost", "cruise", "autopilot", "sector_map", "field_journal"]

var menu: SettingsMenu
var card: Control
var sensitivity: HSlider
var sensitivity_label: Label
var dead_zone: HSlider
var dead_zone_label: Label
var invert_y: CheckButton
var help: Label
var status: Label
var buttons: Dictionary[String, Button] = {}
var pending := ""


func _init(owner_menu: SettingsMenu, rows: VBoxContainer) -> void:
	menu = owner_menu
	var section := menu.section(rows, "CONTROLLER")
	card = section.get_parent().get_parent()
	sensitivity_label = slider_row(section, GamepadBindings.SENSITIVITY_RANGE, 0.05)
	sensitivity = sensitivity_label.get_parent().get_child(1)
	sensitivity.accessibility_name = "Steering sensitivity"
	sensitivity.value_changed.connect(func(value: float):
		bindings().sensitivity = value
		save())
	dead_zone_label = slider_row(section, GamepadBindings.DEAD_ZONE_RANGE, 0.01)
	dead_zone = dead_zone_label.get_parent().get_child(1)
	dead_zone.accessibility_name = "Stick dead zone"
	dead_zone.tooltip_text = "Raise this if the ship turns or drifts while you are not touching the sticks."
	dead_zone.value_changed.connect(func(value: float):
		bindings().dead_zone = value
		save())
	invert_y = menu.checkbox(section, "Invert vertical steering", func(value: bool):
		bindings().invert_y = value
		save())
	help = menu.label(section, "", 14)
	var columns := menu.binding_grid(section)
	var flight := column(columns)
	var systems := column(columns)
	var slots := menu.binding_grid(section)
	for action: String in GamepadBindings.actions():
		add_binding(slots if action.begins_with("quickslot_") else (flight if action in FLIGHT else systems), action)
	status = menu.label(section, "", 14)
	status.hide()
	menu.panel.visibility_changed.connect(cancel)
	menu.tabs.tab_changed.connect(func(_tab: int): cancel())


func bindings() -> GamepadBindings:
	return menu.sector.settings.gamepad


func column(parent: Container) -> VBoxContainer:
	var result := VBoxContainer.new()
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.add_theme_constant_override("separation", 8)
	parent.add_child(result)
	return result


func slider_row(parent: VBoxContainer, limits: Vector2, step: float) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var caption := menu.label(row, "")
	caption.custom_minimum_size.x = 300
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var slider := HSlider.new()
	slider.min_value = limits.x
	slider.max_value = limits.y
	slider.step = step
	slider.custom_minimum_size.y = 36
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	return caption


func add_binding(group: Container, action: String) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.add_child(row)
	var caption := menu.label(row, GamepadBindings.caption(action))
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var binding := menu.button(row, "", func(): begin(action))
	binding.custom_minimum_size.x = 150
	binding.add_theme_font_override("font", StationUi.BOLD)
	buttons[action] = binding


func save() -> void:
	menu.sector.settings.save()
	sync()


func sync() -> void:
	var current := bindings()
	sensitivity.set_value_no_signal(current.sensitivity)
	sensitivity_label.text = "Steering sensitivity  /  %.2fx" % current.sensitivity
	dead_zone.set_value_no_signal(current.dead_zone)
	dead_zone_label.text = "Stick dead zone  /  %d%%" % roundi(current.dead_zone * 100)
	invert_y.set_pressed_no_signal(current.invert_y)
	help.text = HELP % current.label(GamepadBindings.SHIFT)
	for action: String in buttons:
		var text := current.label(action)
		buttons[action].text = text if not text.is_empty() else "Not set"
		buttons[action].add_theme_stylebox_override("normal", SettingsMenu.keycap())
	# The page opens on the device in use, without a long scroll past the other one.
	var rows := card.get_parent()
	rows.move_child(card, 0 if GamepadInput.active else menu.reset_button.get_index() - (1 if card.get_index() < menu.reset_button.get_index() else 0))


func begin(action: String) -> void:
	pending = action
	menu.sector.gamepad.capture = captured
	buttons[action].text = "Press a button..."
	buttons[action].add_theme_stylebox_override("normal", StationUi.style(Color("30251a"), StationUi.AMBER))
	tell("Binding: %s. Press a controller button. Start or Esc cancels." % GamepadBindings.caption(action))


func tell(text: String) -> void:
	status.text = text
	status.show()


func cancel() -> void:
	if pending.is_empty():
		return
	pending = ""
	menu.sector.gamepad.capture = Callable()
	status.hide()
	sync()


func captured(code: int) -> void:
	if code == GamepadBindings.MENU:
		cancel()
		return
	var shift := bindings().code_for(GamepadBindings.SHIFT)
	if pending != GamepadBindings.SHIFT:
		if code == shift:
			tell("Holding %s. Now press the second button." % GamepadBindings.button_text(shift))
			return
		if menu.sector.gamepad.held.has(shift):
			code += GamepadBindings.CHORD
	if not bindings().rebind(pending, code):
		tell("That button is reserved or unsupported. Choose another. Start or Esc cancels.")
		return
	pending = ""
	menu.sector.gamepad.capture = Callable()
	status.hide()
	GameSettings.binding_labels.clear()
	GameSettings.binding_revision += 1
	save()
