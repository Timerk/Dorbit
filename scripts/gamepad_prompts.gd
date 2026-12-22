class_name GamepadPrompts
extends RefCounted
## Prompt wording for the device in use. Key names come from
## GameSettings.binding_text(); this covers sentences that name the mouse, a
## fixed key or a gesture. Labels registered with track() update at once when
## the player switches between keyboard and controller.

const GROUP := "device_prompts"
## Keyboard phrases inside generated hints and their controller wording.
const PHRASES := {
	"Hold {steer} and move the mouse to steer.": "Steer with {steer}.",
	"Hold {steer} and center": "Use {steer} to center",
	"Hold and move mouse to steer": "Steer the ship",
	"Load rack, press again to fire": "Load, press again to fire",
	"Hold with thrust for cruise": "Press, then thrust to cruise",
}
const MAP_LEGEND := "RS: rotate map / LT, RT: zoom / LB, RB: change view / R3: reset view"
const NETWORK_LEGEND := "LS or D-pad: choose a sector / A: navigate / LB, RB: change view"


static func pick(keyboard: String, gamepad: String) -> String:
	return gamepad if GamepadInput.active else keyboard


static func phrase(text: String) -> String:
	if GamepadInput.active:
		for source: String in PHRASES:
			text = text.replace(source, PHRASES[source])
	return text


## Sets a node's text (or another property) and keeps it on the active device.
static func track(node: Node, keyboard: String, gamepad: String, property: String = "text") -> void:
	var prompts: Dictionary = node.get_meta(GROUP, {})
	prompts[property] = [keyboard, gamepad]
	node.set_meta(GROUP, prompts)
	node.add_to_group(GROUP)
	node.set(property, pick(keyboard, gamepad))


static func refresh(tree: SceneTree) -> void:
	for node: Node in tree.get_nodes_in_group(GROUP):
		var prompts: Dictionary = node.get_meta(GROUP)
		for property: String in prompts:
			node.set(property, pick(prompts[property][0], prompts[property][1]))


## Buttons for the station console's hint bar.
static func console_hints(page: String) -> String:
	var text := "A  SELECT      LB / RB  PAGE"
	if page in ["shop", "cargo", "settings", "skylab", "research", "refining"]:
		text += "      LT / RT  TAB"
	if page == "hangar":
		text += "      X  EQUIP / REMOVE"
	return text + "    "
