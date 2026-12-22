class_name GamepadBindings
extends RefCounted
## Device-local controller buttons and stick response, saved with GameSettings.
## The left stick always flies and the right stick always steers. Every other
## flight action has one button, or one button together with the second-function
## button (a chord), so the ten quickslots and rarer actions all fit.

## No button. Unlike keyboard actions, a controller action may have none.
const NONE := -1
## Triggers are axes; these codes let them share the button table.
const LEFT_TRIGGER := 100
const RIGHT_TRIGGER := 101
## Added to a button that is pressed while the second-function button is held.
const CHORD := 1000
const SHIFT := "gamepad_shift"
## Opens the flight menu; never rebound, so Settings stay reachable.
const MENU := JOY_BUTTON_START
const SENSITIVITY_RANGE := Vector2(0.25, 3.0)
const DEAD_ZONE_RANGE := Vector2(0.05, 0.4)
const DEFAULT_DEAD_ZONE := 0.15
## Actions the sticks perform; they are not in the button table.
const STICKS := {
	"forward": "LS ↑", "backward": "LS ↓", "strafe_left": "LS ←", "strafe_right": "LS →", "steer": "RS",
}
## The right stick click (R3) is left free on purpose for an evasive move:
## add its action here with JOY_BUTTON_RIGHT_STICK once GameSettings has one.
const DEFAULTS := {
	SHIFT: JOY_BUTTON_LEFT_SHOULDER,
	"fire": RIGHT_TRIGGER, "boost": LEFT_TRIGGER, "cycle_target": JOY_BUTTON_RIGHT_SHOULDER,
	"move_up": JOY_BUTTON_A, "move_down": JOY_BUTTON_B, "rocket": JOY_BUTTON_X, "launcher": JOY_BUTTON_Y,
	"cruise": JOY_BUTTON_LEFT_STICK, "sector_map": JOY_BUTTON_BACK,
	"quickslot_1": JOY_BUTTON_DPAD_UP, "quickslot_2": JOY_BUTTON_DPAD_RIGHT,
	"quickslot_3": JOY_BUTTON_DPAD_DOWN, "quickslot_4": JOY_BUTTON_DPAD_LEFT,
	"jump_gate": CHORD + JOY_BUTTON_A, "relay_jump": CHORD + JOY_BUTTON_B,
	"repair": CHORD + JOY_BUTTON_X, "autopilot": CHORD + JOY_BUTTON_Y,
	"select_target": CHORD + JOY_BUTTON_RIGHT_SHOULDER, "field_journal": CHORD + JOY_BUTTON_BACK,
	"quickslot_5": CHORD + JOY_BUTTON_DPAD_UP, "quickslot_6": CHORD + JOY_BUTTON_DPAD_RIGHT,
	"quickslot_7": CHORD + JOY_BUTTON_DPAD_DOWN, "quickslot_8": CHORD + JOY_BUTTON_DPAD_LEFT,
	"quickslot_9": CHORD + LEFT_TRIGGER, "quickslot_10": CHORD + RIGHT_TRIGGER,
}
## Captions that differ from the keyboard list in GameSettings.ACTIONS.
const CAPTIONS := {
	SHIFT: "Hold for second function", "sector_map": "Sector map", "select_target": "Select at reticle",
	"cruise": "Cruise while thrusting",
}
## Short enough for keycaps. ← ↑ → ↓ are in the bundled symbol font.
const NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	LEFT_TRIGGER: "LT", RIGHT_TRIGGER: "RT",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_BACK: "Select", JOY_BUTTON_START: "Start",
	JOY_BUTTON_DPAD_UP: "D-pad ↑", JOY_BUTTON_DPAD_DOWN: "D-pad ↓",
	JOY_BUTTON_DPAD_LEFT: "D-pad ←", JOY_BUTTON_DPAD_RIGHT: "D-pad →",
	JOY_BUTTON_MISC1: "Share", JOY_BUTTON_PADDLE1: "P1", JOY_BUTTON_PADDLE2: "P2",
	JOY_BUTTON_PADDLE3: "P3", JOY_BUTTON_PADDLE4: "P4",
}
## Station shortcuts have no button of their own: the flight menu leads there.
const VIA_MENU := ["pause_game", "contracts", "station_shop", "ship_equipment", "multiplayer_menu", HudLayout.ACTION]

var sensitivity: float = 1.0
var invert_y: bool = false
var dead_zone: float = DEFAULT_DEAD_ZONE
var buttons: Dictionary = DEFAULTS.duplicate()


## Every rebindable controller action in menu order, including any flight
## action GameSettings gains later: it starts without a button.
static func actions() -> Array[String]:
	var result: Array[String] = [SHIFT, "sector_map"]
	for action: String in GameSettings.ACTIONS:
		if not STICKS.has(action):
			result.append(action)
	return result


static func caption(action: String) -> String:
	return CAPTIONS.get(action, GameSettings.ACTIONS.get(action, action))


## The second-function button itself cannot be part of a chord.
static func valid(action: String, code: int) -> bool:
	if code == NONE:
		return action != SHIFT
	if code >= CHORD:
		return action != SHIFT and NAMES.has(code - CHORD) and code - CHORD != MENU
	return NAMES.has(code) and code != MENU


func code_for(action: String) -> int:
	return buttons.get(action, NONE)


## The action on a button. A chord without an action of its own keeps the
## button's plain function, so holding LB never makes a button dead.
func action_for(code: int, shifted: bool) -> String:
	if shifted:
		var chord: Variant = buttons.find_key(CHORD + code)
		if chord != null:
			return chord
	var action: Variant = buttons.find_key(code)
	return action if action != null else ""


## Like the keyboard: taking an occupied button swaps the two actions.
func rebind(action: String, code: int) -> bool:
	if action not in actions() or not valid(action, code):
		return false
	var previous := code_for(action)
	if code == previous:
		return true
	if action != SHIFT and code != NONE and code % CHORD == code_for(SHIFT):
		# Giving away the second-function button would strand every chord.
		return false
	var other: Variant = buttons.find_key(code) if code != NONE else null
	if other != null:
		buttons[other] = previous
	if action == SHIFT:
		# A chord cannot use the new second-function button; it takes the old one.
		var stranded: Variant = buttons.find_key(CHORD + code)
		if stranded != null:
			buttons[stranded] = CHORD + previous
	buttons[action] = code
	return true


func reset() -> void:
	sensitivity = 1.0
	invert_y = false
	dead_zone = DEFAULT_DEAD_ZONE
	buttons = DEFAULTS.duplicate()


static func button_text(code: int) -> String:
	return NAMES.get(code, "")


## Prompt text for an action: its button, "LB+X" for a chord, or "" when it has none.
func label(action: String) -> String:
	if STICKS.has(action):
		return STICKS[action]
	if action in VIA_MENU:
		return button_text(MENU)
	var code := code_for(action)
	if code >= CHORD:
		return "%s+%s" % [button_text(code_for(SHIFT)), button_text(code - CHORD)]
	return button_text(code)


## The same prompt for a quickslot key, whose header has room for a few letters.
func tile_label(action: String) -> String:
	return label(action).replace("D-pad ", "").replace("+", " ")


func load_from(config: ConfigFile) -> void:
	sensitivity = number(config, "sensitivity", sensitivity, SENSITIVITY_RANGE)
	dead_zone = number(config, "dead_zone", dead_zone, DEAD_ZONE_RANGE)
	var inverted: Variant = config.get_value("gamepad", "invert_y", invert_y)
	if inverted is bool:
		invert_y = inverted
	# Saved buttons first, then defaults for actions the file does not know, so a
	# later default never takes a button the player already uses.
	var used := {}
	var next := {}
	for action: String in actions():
		var code: Variant = config.get_value("gamepad_bindings", action, "")
		if code is int and valid(action, code) and (code == NONE or not used.has(code)):
			next[action] = code
			used[code] = true
	for action: String in DEFAULTS:
		if not next.has(action):
			next[action] = NONE if used.has(DEFAULTS[action]) else DEFAULTS[action]
			used[next[action]] = true
	if next[SHIFT] == NONE:
		next = DEFAULTS.duplicate()
	buttons = next


static func number(config: ConfigFile, key: String, fallback: float, limits: Vector2) -> float:
	var value: Variant = config.get_value("gamepad", key, fallback)
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), limits.x, limits.y)
	return fallback


func save_to(config: ConfigFile) -> void:
	config.set_value("gamepad", "sensitivity", sensitivity)
	config.set_value("gamepad", "invert_y", invert_y)
	config.set_value("gamepad", "dead_zone", dead_zone)
	for action: String in buttons:
		config.set_value("gamepad_bindings", action, buttons[action])


## Removes the dead zone from a stick and eases its response, so small moves are
## fine and full deflection still reaches 1. Works on the whole stick rather than
## per axis, which keeps diagonals smooth.
static func shape(stick: Vector2, dead: float, power: float) -> Vector2:
	var length := stick.length()
	if length <= dead:
		return Vector2.ZERO
	return stick / length * pow(clampf((length - dead) / (0.95 - dead), 0.0, 1.0), power)
