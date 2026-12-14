class_name MenuMotion
extends RefCounted
## Shared timing for the docked console's motion. Every animation goes through
## these helpers so the Reduce motion setting turns all of them off at once:
## with it on, each helper applies the final state immediately and returns null.

## Set from GameSettings.reduce_motion by the main menu and the Settings switch.
static var reduced: bool = false

const PAGE_FADE := 0.18
const PAGE_SLIDE := 14.0
## Parent and card modulation multiply. Keep even the last card above 70%
## on the first frame, before the first tween step.
const PAGE_ALPHA := 0.9
const CARD_ALPHA := 0.8
const CARD_FADE := 0.18
const CARD_STAGGER := 0.01
## Cards beyond this many enter together, so long catalogs never wait.
const STAGGER_LIMIT := 8
const RAIL_GLIDE := 0.18
const COUNT_UP := 0.55
const FADE := &"menu_motion_fade"


## A tween bound to node, or null when motion is reduced. Callers apply the
## final state themselves when it is null.
static func tween(node: Node) -> Tween:
	if reduced or not node.is_inside_tree():
		return null
	var value := node.create_tween()
	value.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return value


## Only decorative elements such as boot tips start transparent.
static func fade_in(item: CanvasItem, duration: float = PAGE_FADE, delay: float = 0.0, start_alpha: float = 0.0) -> Tween:
	# One fade per item: a quick re-entry restarts it instead of stacking a
	# second tween that would fight the first.
	finish_fade(item)
	var motion := tween(item)
	if motion == null:
		return null
	item.modulate.a = start_alpha
	motion.tween_property(item, "modulate:a", 1.0, duration).set_delay(delay)
	item.set_meta(FADE, motion)
	return motion


## Stops an item's fade and leaves it fully opaque.
static func finish_fade(item: CanvasItem) -> void:
	if item.has_meta(FADE):
		var running: Variant = item.get_meta(FADE)
		if running is Tween and (running as Tween).is_valid():
			(running as Tween).kill()
		item.remove_meta(FADE)
	item.modulate.a = 1.0


## Kills a tween held in a variable and returns null for reassignment.
static func stop(motion: Tween) -> Tween:
	if motion != null and motion.is_valid():
		motion.kill()
	return null


## Staggers the entrance of a page's cards and tiles, top to bottom and left to
## right. Returns how many items were animated.
static func stagger(root: Control, items: Array[Control]) -> int:
	settle(items)
	if reduced:
		return 0
	collect_cards(root, items, 0)
	items.sort_custom(func(a: Control, b: Control) -> bool:
		var pa := a.global_position
		var pb := b.global_position
		return pa.y < pb.y - 4.0 or (absf(pa.y - pb.y) <= 4.0 and pa.x < pb.x))
	for index in items.size():
		fade_in(items[index], CARD_FADE, mini(index, STAGGER_LIMIT) * CARD_STAGGER, CARD_ALPHA)
	return items.size()


## Finishes the fades of a previous stagger and forgets its items.
static func settle(items: Array[Control]) -> void:
	for item in items:
		if is_instance_valid(item):
			finish_fade(item)
	items.clear()


## Cards are chamfered panels and toggle tiles: what a player reads as one item.
static func collect_cards(node: Node, items: Array[Control], depth: int) -> void:
	if depth > 9 or items.size() >= 48:
		return
	for child in node.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		if is_card(control):
			items.append(control)
			continue
		collect_cards(control, items, depth + 1)


static func is_card(control: Control) -> bool:
	if control.has_meta("menu_card"):
		return true
	if control is EquipmentTile:
		return true
	if control is PanelContainer:
		return control.get_theme_stylebox("panel") == StationUi.cached.get("card")
	# Catalog entries are toggle buttons with their own art and price rows.
	return control is Button and (control as Button).toggle_mode and control.get_child_count() > 0
