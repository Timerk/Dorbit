class_name GamepadInput
extends Node
## Turns a controller into the game's existing input: sticks feed the pilot's
## movement and pending look, buttons raise the same actions as the keyboard,
## and menus are driven by GamepadNavigation. Nothing here bypasses the flight
## command path, so the server validates controller input like any other.

## Full stick deflection turns this fast (radians per second) at 1.0x.
const TURN_RATE := 1.9
const LOOK_CURVE := 1.7
const THRUST_CURVE := 1.3
## Triggers press past the first value and release below the second.
const TRIGGER_PRESS := 0.5
const TRIGGER_RELEASE := 0.35
## Stick travel that counts as using the controller, well above resting drift.
const WAKE := 0.45
## Pixels of mouse travel within MOUSE_WINDOW_MSEC that hand control back to it.
const MOUSE_TRAVEL := 12.0
const MOUSE_WINDOW_MSEC := 400
## Repeated target cycling steps outward to the next contact within this time.
const CYCLE_MSEC := 3000

## The controller was used last: prompts name its buttons and the cursor hides.
static var active := false
## The sticks currently fly the ship.
static var flying := false
static var device := 0
static var bindings := GamepadBindings.new()

var sector: Sector
var navigation: GamepadNavigation
## Settings page waiting for a controller button, or an invalid Callable.
var capture: Callable
## Held button codes and what each press did, so a release always matches it.
var held: Dictionary[int, String] = {}
var emulating := false
var cruise_msec := -1
var mouse_travel := 0.0
var mouse_msec := 0
var visited: Array[Alien] = []
var cycle_msec := -CYCLE_MSEC


func _init(owner_sector: Sector) -> void:
	name = "GamepadInput"
	sector = owner_sector
	bindings = sector.settings.gamepad
	navigation = GamepadNavigation.new(self)


func _ready() -> void:
	# Lists in dropdowns and confirmation dialogs are windows of their own and
	# read the engine's menu actions, which have no controller buttons by default.
	for entry: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var button := InputEventJoypadButton.new()
		button.device = -1
		button.button_index = entry[1]
		if not InputMap.action_has_event(entry[0], button):
			InputMap.action_add_event(entry[0], button)
	# Another game's controller input must not fly a ship in the background.
	Input.ignore_joypad_on_unfocused_application = true
	Input.joy_connection_changed.connect(func(which: int, connected: bool):
		if not connected and which == device and active:
			release_all()
			set_active(false)
			if not in_menu():
				sector.set_paused(true))


## Releases that happen while another window has focus never arrive.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release_all()


func _exit_tree() -> void:
	release_all()
	flying = false
	if active:
		set_active(false)


func set_active(value: bool) -> void:
	if active == value:
		return
	active = value
	flying = value and not in_menu()
	mouse_travel = 0.0
	# HUD text caches compare the revision, exactly as after a rebind.
	GameSettings.binding_labels.clear()
	GameSettings.binding_revision += 1
	if is_inside_tree():
		GamepadPrompts.refresh(get_tree())
	if value:
		sector.player.release_mouse()
		sector.main_menu.fx.pointer_mode = false
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	else:
		release_all()
		navigation.leave()
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## A menu, map or editor owns the controls; otherwise the ship does.
func in_menu() -> bool:
	if sector.paused or sector.preflight or sector.main_menu.visible or sector.settings_menu.panel.visible or sector.session.menu.visible:
		return true
	return is_instance_valid(sector.hud) and (sector.hud.ammo_bar.slot_editing or sector.hud.navigation.overview.visible or sector.hud.layout.editing)


func _input(event: InputEvent) -> void:
	if emulating:
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if sector.main_menu.fx.boot.running:
			# The boot screen skips on any button without consuming it; the
			# console underneath must not act on that same press.
			return
		get_viewport().set_input_as_handled()
		if event is InputEventJoypadMotion:
			on_axis(event)
		else:
			if event.pressed:
				device = event.device
				set_active(true)
				press(event.button_index)
			else:
				release(event.button_index)
	elif event is InputEventMouseMotion:
		var now := Time.get_ticks_msec()
		if now - mouse_msec > MOUSE_WINDOW_MSEC:
			mouse_travel = 0.0
			mouse_msec = now
		mouse_travel += event.screen_relative.length()
		if active and mouse_travel >= MOUSE_TRAVEL:
			set_active(false)
	elif (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed() and not event.is_echo():
		set_active(false)


func on_axis(event: InputEventJoypadMotion) -> void:
	if event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		var code := GamepadBindings.LEFT_TRIGGER if event.axis == JOY_AXIS_TRIGGER_LEFT else GamepadBindings.RIGHT_TRIGGER
		if event.axis_value >= TRIGGER_PRESS and not held.has(code):
			device = event.device
			set_active(true)
			press(code)
		elif event.axis_value < TRIGGER_RELEASE and held.has(code):
			release(code)
	elif absf(event.axis_value) >= WAKE:
		device = event.device
		set_active(true)


func press(code: int) -> void:
	# A dropdown opened by the previous press can swallow its release.
	if held.has(code):
		release(code)
	held[code] = ""
	if capture.is_valid():
		capture.call(code)
		return
	if not sector.settings_menu.pending_action.is_empty():
		# A keyboard rebind is listening; a controller can only cancel it.
		tap(KEY_ESCAPE)
		return
	if code == GamepadBindings.MENU:
		menu_button()
		return
	if in_menu():
		navigation.press(code)
		return
	if sector.departure != null:
		sector.departure.finish()
	var action := bindings.action_for(code, shifted())
	if action.is_empty() or action == GamepadBindings.SHIFT:
		return
	held[code] = action
	if action == "cruise":
		# Holding a stick click while flying is tiring: one press engages cruise
		# until the ship stops thrusting, fires or the button is pressed again.
		if cruise_msec >= 0:
			end_cruise()
			held[code] = ""
			return
		cruise_msec = Time.get_ticks_msec()
	raise(action, true)


func release(code: int) -> void:
	var action: String = held.get(code, "")
	held.erase(code)
	if not action.is_empty() and not (action == "cruise" and cruise_msec >= 0) and action not in held.values():
		raise(action, false)


func release_all() -> void:
	for code: int in held.keys():
		release(code)
	end_cruise()


func end_cruise() -> void:
	if cruise_msec >= 0:
		cruise_msec = -1
		raise("cruise", false)


func shifted() -> bool:
	return held.has(bindings.code_for(GamepadBindings.SHIFT))


## The state for polled actions such as boost, and the event for the sector's
## own dispatch. The event waits until the viewport finishes the current one.
func raise(action: String, pressed: bool) -> void:
	if not InputMap.has_action(action):
		return
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	send.call_deferred(event)


## Menus already accept Enter, Escape and the arrow keys everywhere.
func tap(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		send.call_deferred(event)


func send(event: InputEvent) -> void:
	if not is_inside_tree():
		return
	emulating = true
	get_viewport().push_input(event)
	emulating = false


## Start opens the flight menu, and from any flight menu returns to the ship.
func menu_button() -> void:
	if not in_menu():
		tap(KEY_ESCAPE)
	elif sector.preflight or sector.hud.layout.editing or sector.hud.ammo_bar.slot_editing or sector.hud.navigation.overview.visible or (sector.client_only and not sector.session.active):
		navigation.back()
	else:
		sector.set_paused(false)


func _process(delta: float) -> void:
	if not active:
		flying = false
		return
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var menu := in_menu()
	flying = not menu and not sector.main_menu.fx.boot.running
	if cruise_msec >= 0:
		var idle := movement().length() < 0.1 and Time.get_ticks_msec() - cruise_msec > 1000
		if menu or idle or sector.auto_fire or not sector.player.alive:
			end_cruise()
	if menu:
		navigation.tick(delta)
		return
	navigation.leave()
	# Menu focus left behind would swallow the first flight buttons.
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	tick_lessons()


## Sticks raise no action events, so the control tips are ticked off here.
func tick_lessons() -> void:
	if not is_instance_valid(sector.story_sites) or sector.story_sites.tips.is_empty():
		return
	var thrust := movement()
	if look() != Vector2.ZERO:
		sector.story_sites.use_tip("steer")
	if absf(thrust.z) > 0.3:
		sector.story_sites.use_tip("forward")
	if absf(thrust.x) > 0.3:
		sector.story_sites.use_tip("strafe_left")


static func stick(horizontal: JoyAxis, vertical: JoyAxis, power: float) -> Vector2:
	return GamepadBindings.shape(Vector2(Input.get_joy_axis(device, horizontal), Input.get_joy_axis(device, vertical)), bindings.dead_zone, power)


## Analog thrust in the pilot's movement space: strafe on X, forward along -Z.
static func movement() -> Vector3:
	if not flying:
		return Vector3.ZERO
	var value := stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, THRUST_CURVE)
	return Vector3(value.x, 0.0, value.y)


## Turn rate in radians per second: x is right, y is down unless inverted.
static func look() -> Vector2:
	if not flying:
		return Vector2.ZERO
	var value := stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, LOOK_CURVE) * TURN_RATE * bindings.sensitivity
	return Vector2(value.x, -value.y) if bindings.invert_y else value


## Without a cursor the nearest contact to the nose is always the same one, so
## quick repeats walk outward through the contacts in view.
func cycle_target() -> void:
	var centre := get_viewport().get_visible_rect().get_center()
	var now := Time.get_ticks_msec()
	if now - cycle_msec > CYCLE_MSEC:
		visited.clear()
	cycle_msec = now
	var next := sector.nearest_target(centre, visited)
	if next == null or (next == sector.target and visited.is_empty()):
		# Start again from the nose, or step off the contact already locked.
		visited.clear()
		if sector.target is Alien:
			visited.append(sector.target)
		next = sector.nearest_target(centre, visited)
	if next != null:
		visited.append(next)
		sector.select_target(next)
