class_name MenuFx
extends CanvasLayer
## Front-end finish for the docked console, drawn above every menu layer:
## the hover and focus glow that glides between buttons, cards and tabs, press
## flashes with interface sounds, page sweeps, smooth wheel scrolling, the
## launch transition and the boot screen. Nothing here takes mouse input, and
## MenuMotion.reduced turns every animation off.

const AMBER := Color("ff880b")
const GLIDE := 0.16
## Controls the glow and sounds treat as one interactive item.
const MAX_DEPTH := 4

var sector: Sector
var glow: Control
var overlay: Control
var boot: MenuBoot
var glow_style: StyleBoxFlat
var halo_style: StyleBoxFlat
var target: Control
var target_tab := -1
var target_clip: Control
var from_rect := Rect2()
var rect := Rect2()
## 0 -> 1 while the glow moves from from_rect to the current target.
var glide := 1.0
var flash := 0.0
var shown := false
## The pointer moved more recently than a key or controller input.
var pointer_mode := true
var glide_tween: Tween
var alpha_tween: Tween
var flash_tween: Tween
var scroll_tween: Tween
var sweep_tween: Tween
var launch_tween: Tween
var scroll_target := -1.0
var scroll_owner: ScrollContainer
## Wheel events eased so far; tests read it.
var smooth_scroll_count := 0
## Page entrance sweep and launch doors, each 0 -> 1.
var sweep := 1.0
var sweep_rect := Rect2()
var launch := 1.0
var was_preflight := false
var menu_cache: Dictionary[int, bool] = {}
var chamfer_from := Vector2.ZERO
var chamfer_to := Vector2.ZERO


func _ready() -> void:
	layer = 7
	glow = Control.new()
	glow.name = "MenuGlow"
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.modulate.a = 0.0
	glow.draw.connect(draw_glow)
	add_child(glow)
	glow_style = StationUi.chamfer(Color(AMBER, 0.05), Color(AMBER, 0.6), 0, 10)
	glow_style.set_border_width_all(1)
	glow_style.border_width_left = 3
	# A soft outer halo: a wide blended border drawn outside the item, lifted a little.
	halo_style = StationUi.chamfer(Color.TRANSPARENT, Color(AMBER, 0.22), 0, 14)
	halo_style.draw_center = false
	halo_style.set_border_width_all(7)
	halo_style.border_blend = true
	halo_style.set_expand_margin_all(7)
	halo_style.expand_margin_bottom = 9
	overlay = Control.new()
	overlay.name = "MenuOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(draw_overlay)
	add_child(overlay)
	boot = MenuBoot.new()
	boot.sector = sector
	add_child(boot)
	was_preflight = sector.preflight


func audio_cue(cue: String) -> void:
	if is_instance_valid(sector.audio):
		sector.audio.play_ui(cue)


## Menus are the main console and anything using the station page theme,
## such as Settings, Connection and the flight pause list; the flight HUD is not.
func in_menu(control: Control) -> bool:
	var key := control.get_instance_id()
	if menu_cache.has(key):
		return menu_cache[key]
	var result := false
	var node: Node = control
	while node != null:
		if node is MainMenu or (node is Control and (node as Control).theme == StationUi.cached_page_theme and StationUi.cached_page_theme != null):
			result = true
			break
		if node is FlightHud:
			break
		node = node.get_parent()
	if menu_cache.size() > 4096:
		menu_cache.clear()
	menu_cache[key] = result
	return result


## The interactive item a hovered or focused control belongs to, or null.
func resolve(control: Control) -> Control:
	var node: Node = control
	for depth in MAX_DEPTH:
		if node == null or not node is Control:
			return null
		var item := node as Control
		if item is ShipHangarPreview:
			return null
		if item is BaseButton:
			return null if (item as BaseButton).disabled else item
		if item is TabBar or item is EquipmentTile or item is Slider or item is LineEdit:
			return item
		node = node.get_parent()
	return null


func busy() -> bool:
	return sector.paused or sector.preflight or (is_instance_valid(sector.main_menu) and sector.main_menu.visible)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		pointer_mode = true
	elif (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion) and event.is_pressed():
		pointer_mode = false
	# A pending key rebind must receive the wheel itself.
	var rebinding := is_instance_valid(sector.settings_menu) and not sector.settings_menu.pending_action.is_empty()
	if event is InputEventMouseButton and event.pressed and not MenuMotion.reduced and not rebinding and busy():
		var wheel := event as InputEventMouseButton
		if wheel.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			smooth_scroll(wheel)


## Eases wheel scrolling in menu lists instead of jumping a fixed step.
func smooth_scroll(event: InputEventMouseButton) -> void:
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null or not in_menu(hovered) or hovered is Range or hovered is LineEdit or hovered is TextEdit or hovered is ShipHangarPreview:
		return
	var node: Node = hovered
	while node != null and not node is ScrollContainer:
		node = node.get_parent()
	var scroll := node as ScrollContainer
	if scroll == null or scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		return
	var bar := scroll.get_v_scroll_bar()
	var limit := maxf(0.0, bar.max_value - bar.page)
	if limit <= 0.0:
		return
	smooth_scroll_count += 1
	if scroll != scroll_owner or scroll_tween == null or not scroll_tween.is_running():
		scroll_target = scroll.scroll_vertical
	scroll_owner = scroll
	var step := maxf(60.0, bar.page * 0.22) * event.factor if event.factor > 0.0 else maxf(60.0, bar.page * 0.22)
	scroll_target = clampf(scroll_target + (step if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -step), 0.0, limit)
	if scroll_tween != null:
		scroll_tween.kill()
	scroll_tween = MenuMotion.tween(scroll)
	if scroll_tween == null:
		scroll.scroll_vertical = int(scroll_target)
	else:
		scroll_tween.tween_property(scroll, "scroll_vertical", int(scroll_target), 0.2)
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	watch_launch()
	# Targets are tracked with Reduce motion too, so hover and click sounds
	# still play; only the glow itself stays hidden.
	if not busy():
		retarget(null, -1)
	else:
		var viewport := get_viewport()
		var candidate := resolve(viewport.gui_get_hovered_control()) if pointer_mode else resolve(viewport.gui_get_focus_owner())
		if candidate != null and not (candidate.is_visible_in_tree() and in_menu(candidate)):
			candidate = null
		var tab := -1
		if candidate is TabBar:
			var bar := candidate as TabBar
			tab = bar.get_tab_idx_at_point(bar.get_local_mouse_position()) if pointer_mode else bar.current_tab
			if tab < 0:
				candidate = null
		retarget(candidate, tab)
	if shown and is_instance_valid(target):
		var live := target_rect()
		var next := Rect2(from_rect.position.lerp(live.position, glide), from_rect.size.lerp(live.size, glide))
		if next != rect:
			rect = next
			glow.position = rect.position
			glow.size = rect.size
			glow.queue_redraw()
		glow.self_modulate = Color(1.0 + flash, 1.0 + flash * 0.8, 1.0 + flash * 0.5)
	if sweep < 1.0 or launch < 1.0:
		overlay.queue_redraw()


func target_rect() -> Rect2:
	# The quest board and journal share the scaled flight HUD. Draw the glow
	# on its own unscaled layer using viewport coordinates for both rectangles.
	var local := Rect2(Vector2.ZERO, target.size)
	if target_tab >= 0 and target is TabBar:
		local = (target as TabBar).get_tab_rect(target_tab)
	var value := target.get_global_transform_with_canvas() * local
	if is_instance_valid(target_clip):
		var clip := target_clip.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, target_clip.size)
		value = value.intersection(clip)
	return value.grow(1.0)


func retarget(candidate: Control, tab: int) -> void:
	if candidate == target and tab == target_tab and (candidate == null or is_instance_valid(candidate)):
		return
	# A hidden page no longer provides a visible origin for the focus outline.
	var had_target := is_instance_valid(target) and shown and target.is_visible_in_tree()
	target = candidate
	target_tab = tab
	if candidate == null:
		shown = false
		if had_target:
			fade_glow(0.0, 0.14)
		else:
			alpha_tween = MenuMotion.stop(alpha_tween)
			glow.modulate.a = 0.0
		return
	target_clip = null
	var node := candidate.get_parent()
	while node != null and node is Control:
		if node is ScrollContainer:
			target_clip = node
			break
		node = node.get_parent()
	if candidate is BaseButton and not candidate.has_meta("menu_fx"):
		candidate.set_meta("menu_fx", true)
		(candidate as BaseButton).button_down.connect(pressed.bind(candidate))
	var live := target_rect()
	# Focus-follow scrolling moves the grid under the glow. Never outline an
	# unrelated item between the old and new tile positions.
	if glide_tween != null:
		glide_tween.kill()
	if had_target and not candidate is EquipmentTile:
		from_rect = rect
		glide = 0.0
		glide_tween = MenuMotion.tween(self)
		if glide_tween == null:
			glide = 1.0
		else:
			glide_tween.tween_property(self, "glide", 1.0, GLIDE)
	else:
		from_rect = live
		rect = Rect2()
		glide = 1.0
	shown = true
	fade_glow(1.0, 0.12)
	audio_cue("ui_hover")


func fade_glow(alpha: float, duration: float) -> void:
	if alpha_tween != null:
		alpha_tween.kill()
	alpha_tween = MenuMotion.tween(glow)
	if alpha_tween == null:
		glow.modulate.a = alpha if not MenuMotion.reduced else 0.0
	else:
		alpha_tween.tween_property(glow, "modulate:a", alpha, duration)


## A short brightening of the glow and a click for any menu button press.
func pressed(button: BaseButton) -> void:
	if not is_instance_valid(button) or not in_menu(button):
		return
	audio_cue("ui_click")
	pulse(0.9)


func pulse(strength: float) -> void:
	if flash_tween != null:
		flash_tween.kill()
	flash_tween = MenuMotion.tween(self)
	if flash_tween == null:
		flash = 0.0
		return
	flash = strength
	flash_tween.tween_property(self, "flash", 0.0, 0.35)


func draw_glow() -> void:
	var size := glow.size
	if size.x < 4 or size.y < 4:
		return
	glow.draw_style_box(halo_style, Rect2(Vector2.ZERO, size))
	glow.draw_style_box(glow_style, Rect2(Vector2.ZERO, size))
	# The bottom-right chamfer catches the light.
	var cut := minf(10.0, minf(size.x, size.y) * 0.5)
	chamfer_from = Vector2(size.x - cut, size.y)
	chamfer_to = Vector2(size.x, size.y - cut)
	glow.draw_line(chamfer_from, chamfer_to, Color("ffc27a"), 2.0, true)


## A thin amber line that sweeps down a page as it enters.
func page_sweep(area: Rect2) -> void:
	sweep_tween = MenuMotion.stop(sweep_tween)
	sweep = 1.0
	sweep_tween = MenuMotion.tween(self)
	if sweep_tween == null:
		overlay.queue_redraw()
		return
	sweep_rect = area
	sweep = 0.0
	sweep_tween.set_trans(Tween.TRANS_QUART)
	sweep_tween.tween_property(self, "sweep", 1.0, 0.26)


## Start leaves the hangar through opening doors and a flash of light. The
## flight view is already live underneath, so nothing waits on the animation.
func watch_launch() -> void:
	var preflight := sector.preflight
	if was_preflight and not preflight and not sector.paused:
		play_launch()
	was_preflight = preflight


func play_launch() -> void:
	sector.audio.travel("departure" if sector.departure != null else "release")
	launch_tween = MenuMotion.stop(launch_tween)
	launch = 1.0
	launch_tween = MenuMotion.tween(self)
	if launch_tween == null:
		overlay.queue_redraw()
		return
	launch = 0.0
	launch_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	launch_tween.tween_property(self, "launch", 1.0, 0.95)
	overlay.queue_redraw()


func end_launch() -> void:
	launch_tween = MenuMotion.stop(launch_tween)
	launch = 1.0
	overlay.queue_redraw()


func draw_overlay() -> void:
	var size := overlay.size
	if sweep < 1.0:
		var y := sweep_rect.position.y + sweep_rect.size.y * sweep
		var fade := 1.0 - sweep
		var trail := minf(26.0, y - sweep_rect.position.y)
		overlay.draw_rect(Rect2(sweep_rect.position.x, y - trail, sweep_rect.size.x, trail), Color(AMBER, 0.035 * fade))
		overlay.draw_rect(Rect2(sweep_rect.position.x, y, sweep_rect.size.x, 1.0), Color(AMBER, 0.45 * fade))
	if launch < 1.0:
		# Doors part from the centre while light floods the gap, then fade.
		var opening := ease(clampf(launch / 0.75, 0.0, 1.0), 0.35)
		var half := size.y * 0.5
		var gap := half * opening
		var shade := Color("070b0e", 1.0 - smoothstep(0.55, 1.0, launch))
		overlay.draw_rect(Rect2(0, 0, size.x, half - gap), shade)
		overlay.draw_rect(Rect2(0, half + gap, size.x, half - gap), shade)
		var edge := Color(AMBER, 0.9 * (1.0 - smoothstep(0.3, 0.9, launch)))
		overlay.draw_rect(Rect2(0, half - gap - 2.0, size.x, 2.0), edge)
		overlay.draw_rect(Rect2(0, half + gap, size.x, 2.0), edge)
		var light := 0.32 * (1.0 - smoothstep(0.0, 0.45, launch))
		overlay.draw_rect(Rect2(0, half - gap, size.x, gap * 2.0), Color(1.0, 0.86, 0.66, light))


## Ends every running effect in its final state, for Reduce motion.
func snap_motion() -> void:
	for motion: Tween in [glide_tween, alpha_tween, flash_tween, scroll_tween, sweep_tween, launch_tween]:
		MenuMotion.stop(motion)
	glide_tween = null
	alpha_tween = null
	flash_tween = null
	sweep_tween = null
	launch_tween = null
	if scroll_tween != null and is_instance_valid(scroll_owner) and scroll_target >= 0.0:
		scroll_owner.scroll_vertical = int(scroll_target)
	scroll_tween = null
	glide = 1.0
	flash = 0.0
	sweep = 1.0
	launch = 1.0
	glow.modulate.a = 0.0 if MenuMotion.reduced else (1.0 if shown else 0.0)
	glow.self_modulate = Color.WHITE
	overlay.queue_redraw()
	boot.snap_motion()
