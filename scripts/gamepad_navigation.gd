class_name GamepadNavigation
extends RefCounted
## Drives every menu with a controller through ordinary keyboard focus. Godot's
## own focus search stops at each canvas layer, while the console's rail and
## pages live on different ones, so neighbours are found here by position.

const REPEAT_DELAY := 0.38
const REPEAT_RATE := 0.11
## Repeats after which quantity fields change in larger steps.
const FAST_REPEATS := 10
const STICK := 0.55
const SCROLL_SPEED := 1100.0
const ROTATE_SPEED := 2.2
## HUD editor: panel travel and growth per second at full deflection.
const PANEL_SPEED := 620.0
const PANEL_GROWTH := 0.9
const DIRECTIONS := {
	JOY_BUTTON_DPAD_UP: Vector2i.UP, JOY_BUTTON_DPAD_DOWN: Vector2i.DOWN,
	JOY_BUTTON_DPAD_LEFT: Vector2i.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2i.RIGHT,
}

var input: GamepadInput
var sector: Sector
var direction := Vector2i.ZERO
var repeat := 0.0
var repeats := 0
var scroll_rest := 0.0
## Where focus was last seen; a list that rebuilds puts it back nearby.
var last_rect := Rect2()
var last_scope: Control


func _init(owner_input: GamepadInput) -> void:
	input = owner_input
	sector = input.sector


## Visible roots whose controls belong to the menu on top.
func scopes() -> Array[Control]:
	var result: Array[Control] = []
	var layout := sector.hud.layout
	var bar := sector.hud.ammo_bar
	var trade := sector.equipment_menu.trade_menu
	if trade.is_visible_in_tree():
		result.append(trade)
	elif layout.editing:
		result.append(layout.sidebar if layout.sidebar.visible else layout.rail_toggle)
	elif bar.slot_editing:
		result.append(bar.picker)
		result.append_array(bar.tiles)
	elif sector.hud.navigation.overview.visible:
		result.append(sector.hud.navigation.overview)
	else:
		var menu := sector.main_menu
		if menu.visible:
			result.append(menu.sidebar)
			if menu.home.visible:
				result.append(menu.home)
		for page: String in ["shop", "hangar", "refining", "research", "quests", "settings", "connection", "gates", "skylab"]:
			var node := menu.page_node(page)
			if is_instance_valid(node) and node.is_visible_in_tree():
				result.append(node)
		if result.is_empty() and sector.settings_menu.pause_panel.visible:
			result.append(sector.settings_menu.pause_panel)
	return result


func items() -> Array[Control]:
	var result: Array[Control] = []
	for scope in scopes():
		collect(scope, result)
	return result


func collect(node: Node, result: Array[Control]) -> void:
	if node is Window:
		return
	if node is Control:
		var control := node as Control
		if not control.visible:
			return
		if control is QuickslotTile and sector.hud.ammo_bar.slot_editing:
			make_focusable(control)
		if focusable(control):
			result.append(control)
	for child in node.get_children():
		collect(child, result)


static func focusable(control: Control) -> bool:
	if control.focus_mode != Control.FOCUS_ALL or not control.is_visible_in_tree() or control.size.x < 1 or control.size.y < 1:
		return false
	return not (control is BaseButton and (control as BaseButton).disabled)


## Quickslot tiles stay out of keyboard focus in flight; only the controller's
## slot editing needs it, and leave() removes it again.
func make_focusable(tile: Control) -> void:
	if tile.focus_mode == Control.FOCUS_ALL:
		return
	tile.focus_mode = Control.FOCUS_ALL
	var ring := StationUi.chamfer(Color(StationUi.AMBER, 0.12), StationUi.AMBER, 9, 9)
	ring.set_border_width_all(3)
	tile.add_theme_stylebox_override("focus", ring)


func leave() -> void:
	direction = Vector2i.ZERO
	last_scope = null
	last_rect = Rect2()
	if not is_instance_valid(sector) or not is_instance_valid(sector.hud):
		return
	var bar := sector.hud.ammo_bar
	if is_instance_valid(bar) and not bar.tiles.is_empty() and bar.tiles[0].focus_mode != Control.FOCUS_NONE:
		for tile: QuickslotTile in bar.tiles + bar.picker_tiles:
			if is_instance_valid(tile):
				tile.focus_mode = Control.FOCUS_NONE
	if is_instance_valid(sector.hud.layout.sidebar):
		sector.hud.layout.sidebar.modulate.a = 1.0


static func screen_rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


## The part of a control its clipping parents leave visible.
static func visible_rect(control: Control) -> Rect2:
	var result := screen_rect(control)
	var parent := control.get_parent_control()
	while parent != null:
		if parent.clip_contents or parent is ScrollContainer:
			result = result.intersection(screen_rect(parent))
		parent = parent.get_parent_control()
	return result


static func scroll_of(control: Control) -> ScrollContainer:
	var parent := control.get_parent_control()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent_control()
	return parent as ScrollContainer


func owner() -> Control:
	return input.get_viewport().gui_get_focus_owner()


## An open dropdown or dialog reads the controller itself.
func popup_open() -> bool:
	for window: Window in input.get_viewport().get_embedded_subwindows():
		if window.has_focus():
			return true
	return false


func tick(delta: float) -> void:
	if popup_open():
		input.held.clear()
		direction = Vector2i.ZERO
		return
	if input.capture.is_valid():
		return
	ensure_focus()
	var editing := sector.hud.layout.editing
	var next := Vector2i.ZERO
	for button: int in DIRECTIONS:
		if input.held.has(button):
			next = DIRECTIONS[button]
	if next == Vector2i.ZERO and not editing:
		var value := Vector2(Input.get_joy_axis(GamepadInput.device, JOY_AXIS_LEFT_X), Input.get_joy_axis(GamepadInput.device, JOY_AXIS_LEFT_Y))
		if value.length() >= STICK:
			next = Vector2i(signi(roundi(signf(value.x))), 0) if absf(value.x) > absf(value.y) else Vector2i(0, signi(roundi(signf(value.y))))
	if next != direction:
		start(next)
	elif next != Vector2i.ZERO:
		repeat -= delta
		if repeat <= 0.0:
			repeat = REPEAT_RATE
			repeats += 1
			move(next)
	var right := GamepadInput.stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, 1.5)
	if editing:
		edit_panel(GamepadInput.stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, 1.5), right, delta)
	elif right != Vector2.ZERO:
		look(right, delta)
	var focused := owner()
	if focused != null:
		last_rect = screen_rect(focused)


func start(next: Vector2i) -> void:
	direction = next
	repeat = REPEAT_DELAY
	repeats = 0
	if next != Vector2i.ZERO:
		move(next)


func press(code: int) -> void:
	if DIRECTIONS.has(code):
		# Act on the press itself, so a tap between two frames still counts.
		start(DIRECTIONS[code])
		return
	match code:
		JOY_BUTTON_A: activate()
		JOY_BUTTON_B: back()
		JOY_BUTTON_X: secondary()
		JOY_BUTTON_LEFT_SHOULDER: change_page(-1)
		JOY_BUTTON_RIGHT_SHOULDER: change_page(1)
		GamepadBindings.LEFT_TRIGGER: change_tab(-1)
		GamepadBindings.RIGHT_TRIGGER: change_tab(1)
		JOY_BUTTON_RIGHT_STICK:
			if map_open():
				sector.hud.navigation.reset_view()
		JOY_BUTTON_BACK:
			if sector.hud.navigation.overview.visible:
				back()
			elif not sector.preflight and not sector.hud.layout.editing:
				input.raise("sector_map", true)
				input.raise("sector_map", false)


func map_open() -> bool:
	return sector.hud.navigation.overview.visible and sector.hud.navigation.tabs.current_tab == 0


## Focus must always be visible: menus open without one after a mouse session,
## and lists rebuild under it after a purchase.
func ensure_focus() -> void:
	var roots := scopes()
	if roots.is_empty():
		return
	var focused := owner()
	if focused != null and focused.is_visible_in_tree():
		for root in roots:
			if root == focused or root.is_ancestor_of(focused):
				last_scope = roots.back()
				return
	var options := items()
	if options.is_empty():
		return
	var best: Control
	if last_scope == roots.back() and last_rect.has_area():
		var distance := INF
		for option in options:
			var gap := screen_rect(option).get_center().distance_squared_to(last_rect.get_center())
			if gap < distance:
				distance = gap
				best = option
	else:
		best = default_item(options)
	last_scope = roots.back()
	focus(best)


func default_item(options: Array[Control]) -> Control:
	var menu := sector.main_menu
	var navigation := sector.hud.navigation
	var preferred: Array[Control] = [menu.start_button, sector.settings_menu.resume_button, menu.resume_button if menu.home.visible else null, menu.navigation.get(menu.selected_page)]
	if navigation.overview.visible:
		preferred = [navigation.network_plot]
		for option in options:
			if option is Button and navigation.contact_buttons.find_key(option) != null:
				preferred.append(option)
	elif sector.hud.ammo_bar.slot_editing:
		preferred.assign(sector.hud.ammo_bar.tiles)
	for control in preferred:
		if control != null and control in options:
			return control
	return options[0]


func focus(control: Control) -> void:
	if control == null:
		return
	control.grab_focus()
	if is_instance_valid(sector.main_menu.fx):
		sector.main_menu.fx.pointer_mode = false
	var scroll := scroll_of(control)
	while scroll != null:
		scroll.ensure_control_visible(control)
		scroll = scroll_of(scroll)
	if sector.hud.layout.editing:
		var id := panel_id(control)
		if not id.is_empty():
			sector.hud.layout.selected_id = id


func move(step: Vector2i) -> void:
	ensure_focus()
	var focused := owner()
	if focused == null:
		return
	if step.x != 0 and adjust(focused, step.x):
		return
	var next := neighbour(focused, step)
	if next != null:
		focus(next)


## Left and right change a value where the control holds one.
func adjust(control: Control, step: int) -> bool:
	if control is Slider:
		var slider := control as Slider
		slider.value += step * maxf(slider.step, (slider.max_value - slider.min_value) / 20.0)
		return true
	if control is TabBar:
		return select_tab(control as TabBar, step)
	if control is FlightNavigation.NetworkPlot:
		input.tap(KEY_RIGHT if step > 0 else KEY_LEFT)
		return true
	if control is LineEdit:
		var field := control as LineEdit
		if not field.editable or not field.text.strip_edges().is_valid_int():
			return false
		var amount := step * (10 if repeats >= FAST_REPEATS else 1)
		var spin := field.get_parent() as SpinBox
		if spin != null:
			spin.value += amount * maxf(1.0, spin.step)
			return true
		if field == sector.settings_menu.frame_rate_limit:
			amount = step * 10
		field.text = str(maxi(0, int(field.text) + amount))
		field.text_changed.emit(field.text)
		return true
	return false


## The closest control in a direction. A scrolling list is walked to its end
## before focus leaves it, including the rows that are scrolled out of view.
func neighbour(from: Control, step: Vector2i) -> Control:
	var options := items()
	var scroll := scroll_of(from)
	var start_rect := screen_rect(from)
	if scroll != null:
		var inside: Control = nearest(from, start_rect, step, options.filter(func(option: Control) -> bool: return scroll_of(option) == scroll), true, step.x != 0)
		if inside != null:
			return inside
		if step.y != 0 and scroll_by(scroll, step.y * 120.0):
			return null
		start_rect = visible_rect(from)
	var outside: Control = nearest(from, start_rect, step, options.filter(func(option: Control) -> bool: return scroll == null or scroll_of(option) != scroll), false, false)
	# Entering the rail lands on the open page, not on whichever row is level.
	var rail := sector.main_menu.navigation
	var sidebar := sector.main_menu.sidebar
	if outside != null and step.x != 0 and outside.get_parent() == sidebar and from.get_parent() != sidebar:
		return rail.get(sector.main_menu.selected_page, outside)
	return outside


func nearest(from: Control, start_rect: Rect2, step: Vector2i, options: Array, whole: bool, aligned: bool) -> Control:
	var best: Control
	var best_score := INF
	var axis := 0 if step.x != 0 else 1
	var other := 1 - axis
	for option: Control in options:
		if option == from:
			continue
		var rect := screen_rect(option) if whole else visible_rect(option)
		if rect.size.x < 2 or rect.size.y < 2:
			continue
		var forward := step[axis] > 0
		var ahead := rect.get_center()[axis] - start_rect.get_center()[axis] if forward else start_rect.get_center()[axis] - rect.get_center()[axis]
		var gap := rect.position[axis] - start_rect.end[axis] if forward else start_rect.position[axis] - rect.end[axis]
		# Neighbours may touch or overlap slightly, but must lie ahead.
		if ahead <= 1.0 or gap < -minf(start_rect.size[axis], rect.size[axis]) * 0.5:
			continue
		var side := maxf(0.0, maxf(rect.position[other] - start_rect.end[other], start_rect.position[other] - rect.end[other]))
		if aligned and side > 0.0:
			continue
		var offset := absf(rect.get_center()[other] - start_rect.get_center()[other])
		var score := maxf(0.0, gap) + side * 2.5 + offset * 0.06
		if score < best_score:
			best_score = score
			best = option
	return best


func scroll_by(scroll: ScrollContainer, amount: float) -> bool:
	var before := scroll.scroll_vertical
	scroll.scroll_vertical = before + roundi(amount)
	return scroll.scroll_vertical != before


func activate() -> void:
	ensure_focus()
	var focused := owner()
	if focused == null:
		return
	if sector.hud.layout.editing:
		# The editor swallows keyboard input, so its buttons are pressed directly.
		if not panel_id(focused).is_empty():
			toggle_panel(panel_id(focused))
		elif focused is BaseButton:
			var button := focused as BaseButton
			if button.toggle_mode:
				button.button_pressed = not button.button_pressed
			else:
				button.pressed.emit()
		return
	input.tap(KEY_ENTER)


func back() -> void:
	var bar := sector.hud.ammo_bar
	if sector.hud.layout.editing:
		sector.hud.layout.set_editing(false)
	elif bar.slot_editing:
		if bar.selected_slot >= 0:
			bar.select_slot(-1)
		else:
			bar.close_picker()
	elif sector.main_menu.home.is_visible_in_tree() and sector.preflight:
		focus(sector.main_menu.start_button)
	else:
		input.tap(KEY_ESCAPE)


## The button alternative to dragging: equip or remove, select a slot, hide a panel.
func secondary() -> void:
	var focused := owner()
	if focused is EquipmentTile:
		var tile := focused as EquipmentTile
		if tile.item_id.is_empty():
			return
		if tile.slot.is_empty():
			tile.screen.quick_equip(tile.item_id)
		else:
			tile.screen.move_item(tile.item_id, "")
	elif focused is QuickslotTile and (focused as QuickslotTile).slot >= 0:
		sector.hud.ammo_bar.select_slot((focused as QuickslotTile).slot)
	elif sector.hud.layout.editing and focused != null and not panel_id(focused).is_empty():
		toggle_panel(panel_id(focused))


func change_page(step: int) -> void:
	var menu := sector.main_menu
	if not menu.visible or sector.hud.navigation.overview.visible:
		change_tab(step, true)
		return
	var pages: Array = menu.navigation.keys()
	var index: int = maxi(0, pages.find(menu.selected_page))
	for attempt in pages.size():
		index = posmod(index + step, pages.size())
		if not menu.navigation[pages[index]].disabled:
			menu.select_page(pages[index])
			return


func change_tab(step: int, by_shoulder: bool = false) -> void:
	if map_open() and not by_shoulder:
		var plot := sector.hud.navigation.plot
		sector.hud.navigation.zoom_plot(plot.size * 0.5, 1.25 if step > 0 else 0.8)
		return
	for scope in scopes():
		var bar := find_tabs(scope)
		if bar != null:
			if select_tab(bar, step):
				# The container shows the new page at the end of this frame.
				focus_tab.call_deferred(bar)
			return


func find_tabs(node: Node) -> TabBar:
	if node is Window or (node is Control and not (node as Control).visible):
		return null
	if node is TabContainer:
		return (node as TabContainer).get_tab_bar()
	if node is TabBar and (node as TabBar).tab_count > 1:
		return node as TabBar
	for child in node.get_children():
		var found := find_tabs(child)
		if found != null:
			return found
	return null


func select_tab(bar: TabBar, step: int) -> bool:
	var index := bar.current_tab + step
	while index >= 0 and index < bar.tab_count:
		if not bar.is_tab_hidden(index) and not bar.is_tab_disabled(index):
			bar.current_tab = index
			return true
		index += step
	return false


## After a tab change, focus moves to the first control of the new tab.
func focus_tab(bar: TabBar) -> void:
	var node := bar.get_parent()
	while node is Control and not node is TabContainer:
		node = node.get_parent()
	var container := node as TabContainer
	if container == null or container.get_tab_bar() != bar:
		return
	var options: Array[Control] = []
	collect(container.get_current_tab_control(), options)
	focus(bar if options.is_empty() else options[0])


## Right stick: scroll the list in focus, turn the sector map or the ship.
func look(value: Vector2, delta: float) -> void:
	if map_open():
		var navigation := sector.hud.navigation
		navigation.view_yaw += value.x * ROTATE_SPEED * delta
		navigation.view_pitch = clampf(navigation.view_pitch + value.y * ROTATE_SPEED * delta, -1.4, 1.4)
		navigation.plot.queue_redraw()
		return
	if absf(value.x) > absf(value.y):
		for scope in scopes():
			var preview := find_preview(scope)
			if preview != null:
				preview.idle_hold = ShipHangarPreview.IDLE_HOLD
				preview.yaw -= value.x * ROTATE_SPEED * delta
				preview.update_camera()
				return
		return
	var scroll := scroll_target()
	if scroll != null:
		scroll_rest += value.y * SCROLL_SPEED * delta
		var whole := int(scroll_rest)
		scroll_rest -= whole
		scroll.scroll_vertical += whole


func scroll_target() -> ScrollContainer:
	var focused := owner()
	var result: ScrollContainer = scroll_of(focused) if focused != null else null
	if result != null and can_scroll(result):
		return result
	var area := 0.0
	for scope in scopes():
		for node: Node in scope.find_children("*", "ScrollContainer", true, false):
			var scroll := node as ScrollContainer
			var extent := scroll.size.x * scroll.size.y
			if scroll.is_visible_in_tree() and can_scroll(scroll) and extent > area:
				area = extent
				result = scroll
	return result


static func can_scroll(scroll: ScrollContainer) -> bool:
	var bar := scroll.get_v_scroll_bar()
	return scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and bar.max_value > bar.page


func find_preview(scope: Control) -> ShipHangarPreview:
	for node: Node in scope.find_children("*", "Control", true, false):
		if node is ShipHangarPreview and (node as Control).is_visible_in_tree():
			return node as ShipHangarPreview
	return null


func panel_id(control: Control) -> String:
	var id: Variant = sector.hud.layout.buttons.find_key(control) if control is Button else null
	return id if id != null else ""


func toggle_panel(id: String) -> void:
	var layout := sector.hud.layout
	if layout.shown(id):
		layout.close_item(id)
	else:
		layout.reopen(id)
		# Reopening clears the rail off the panel for the mouse; the controller
		# needs the list, and the rail turns transparent while a panel moves.
		layout.sidebar.show()
		layout.rail_toggle.hide()


## HUD editor: the left stick moves the selected panel, the right one resizes it.
func edit_panel(shift: Vector2, growth: Vector2, delta: float) -> void:
	var layout := sector.hud.layout
	var id := layout.selected_id
	var moving := shift != Vector2.ZERO or absf(growth.y) > 0.0
	layout.sidebar.modulate.a = 0.3 if moving else 1.0
	if id.is_empty() or not moving or not layout.shown(id):
		return
	var rect := layout.rect_for(id)
	rect.position += shift * PANEL_SPEED * delta
	if absf(growth.y) > 0.0:
		var centre := rect.get_center()
		rect.size *= 1.0 - growth.y * PANEL_GROWTH * delta
		rect.position = centre - rect.size * 0.5
	layout.store_rect(id, rect)
	layout.queue_redraw()
