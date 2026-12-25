class_name MenuBoot
extends Control
## Desktop boot screen: the brand reveal, a progress bar that follows the real
## start-up (menu built, pilot session up, Start available) with rotating tips,
## then a fade into the console. It never takes input: any key or click skips
## it and still reaches the console underneath. The browser page has its own
## loading screen, so only a desktop window's own sector plays this.
##
## On a cold profile the graphics warm-up (the sector's BrowserWarmup) compiles
## every preset's pipelines before the first launch; the boot screen shows that
## sweep as a readiness step and waits for it.

signal completed

const AMBER := Color("ff880b")
const DESIGN := Vector2(1440, 900)
const MINIMUM := 1.6
## After this long the console takes over and shows its own waiting state,
## unless the graphics warm-up is still progressing.
const LIMIT := 12.0
## Past LIMIT, a warm-up that reports no progress for this long (in responsive
## frame time) no longer holds the boot screen.
const STALL := 6.0
## A frame blocked by a shader compile counts at most this much toward STALL.
const STALL_STEP := 0.25
const TIP_SECONDS := 3.2
const BAR_WIDTH := 560.0
const HANGAR_LIGHT := Color(0.82, 0.88, 0.96, 0.46)
## Engine metadata GameBoot leaves when it drew this screen before the sector.
const HANDOFF := "dorbit_boot_handoff"

var sector: Sector
var running := false
var finished := false
var elapsed := 0.0
## GameBoot and this screen share one minimum display time. Timeouts and
## animation clocks still start when the console takes over.
var first_draw_ms := -1
var progress := 0.0
var shown_progress := 0.0
var tip_index := 0
var tip_time := 0.0
var backdrop: ColorRect
var halo: TextureRect
## Depth behind the logo: the hangar, deeply dimmed, and a slow light sweep.
var scene: TextureRect
var beam: TextureRect
var brand: Label
var brand_font: FontVariation
var rule: ColorRect
var kicker: Label
var track: ColorRect
var fill: ColorRect
var fill_glow: ColorRect
var status: Label
var percent: Label
var tip: Label
var fade_tween: Tween
var reveal_tween: Tween
## The current start-up step and whether the console can take over.
var phase := "INITIALIZING SYSTEMS"
var done := false
## The warm-up whose preset sweep this boot screen shows, and the sweep's
## variants done and total; (0, 0) before it starts.
var warmup: BrowserWarmup
var sweep := Vector2i.ZERO
## Responsive time since the warm-up last progressed.
var stall := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	backdrop = ColorRect.new()
	backdrop.color = Color("070b0e")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The same drifting scanlines and grain as the console cards.
	backdrop.material = StationUi.glass()
	scene = TextureRect.new()
	scene.texture = preload("res://assets/ui/menu/hangar-background.png")
	scene.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scene.modulate = HANGAR_LIGHT
	scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scene)
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shine := Gradient.new()
	shine.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	shine.colors = PackedColorArray([Color(1, 0.8, 0.55, 0.0), Color(1, 0.8, 0.55, 0.07), Color(1, 0.8, 0.55, 0.0)])
	var shine_texture := GradientTexture2D.new()
	shine_texture.gradient = shine
	shine_texture.width = 256
	shine_texture.height = 4
	beam = TextureRect.new()
	beam.texture = shine_texture
	beam.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	beam.rotation = 0.32
	beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(beam)
	halo = TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(AMBER, 0.09))
	gradient.set_color(1, Color(AMBER, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 1.0)
	halo.texture = texture
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(halo)
	brand_font = FontVariation.new()
	brand_font.base_font = StationUi.BOLD
	brand_font.spacing_glyph = 12
	brand = text("DORBIT", 120, Color.WHITE)
	brand.add_theme_font_override("font", brand_font)
	rule = ColorRect.new()
	rule.color = AMBER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule)
	kicker = text("PILOT CONSOLE", 18, Color("93a5b5"))
	kicker.add_theme_font_override("font", StationUi.tracked(true, 8))
	track = ColorRect.new()
	track.color = Color("34434b")
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(track)
	fill_glow = ColorRect.new()
	fill_glow.color = Color(AMBER, 0.25)
	fill_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fill_glow)
	fill = ColorRect.new()
	fill.color = AMBER
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fill)
	status = text("", 17, FlightHud.INK)
	status.add_theme_font_override("font", StationUi.tracked(true, 3))
	percent = text("", 17, AMBER)
	percent.add_theme_font_override("font", StationUi.tracked(true, 2))
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip = text("", 19, FlightHud.INK)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func text(content: String, font_size: int, color: Color) -> Label:
	var value := Label.new()
	value.text = content
	value.add_theme_font_override("font", StationUi.BOLD)
	value.add_theme_font_size_override("font_size", font_size)
	value.add_theme_color_override("font_color", color)
	value.add_theme_color_override("font_shadow_color", Color("03070bf0"))
	value.add_theme_constant_override("shadow_outline_size", 6)
	value.add_theme_constant_override("shadow_offset_y", 2)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(value)
	return value


## Gameplay tips with the player's own bindings.
func tips() -> PackedStringArray:
	return PackedStringArray([
		"Hold %s to steer; %s toggles automatic fire." % [GameSettings.binding_text("steer"), GameSettings.binding_text("fire")],
		"Repair with %s near the station, at most 8 m/s and five seconds after damage." % GameSettings.binding_text("repair"),
		"%s opens the Shop and %s the Hangar anywhere. Change equipment at Outpost 01." % [GameSettings.binding_text("station_shop"), GameSettings.binding_text("ship_equipment")],
		"Sell mined cargo in Cargo Trade; refined boosts strengthen shields, engines and lasers.",
		"Gold diamonds mark your current objective. Open the sector map with %s." % GameSettings.binding_text("sector_map"),
		"Settings > Graphics > Interface has Reduce motion for calmer menus.",
	])


func start() -> void:
	running = true
	finished = false
	elapsed = 0.0
	first_draw_ms = -1
	progress = 0.0
	shown_progress = 0.0
	tip_time = 0.0
	tip_index = randi() % tips().size()
	tip.text = tips()[tip_index]
	done = false
	phase = "INITIALIZING SYSTEMS"
	stall = 0.0
	if is_instance_valid(warmup):
		warmup.show_sweep_label = false
	fade_tween = MenuMotion.stop(fade_tween)
	reveal_tween = MenuMotion.stop(reveal_tween)
	scene.modulate = HANGAR_LIGHT
	modulate.a = 1.0
	show()
	# GameBoot drew this same screen while the sector loaded: continue it
	# (bar, tip, light sweep) instead of replaying the brand reveal.
	if Engine.has_meta(HANDOFF):
		var handoff := take_handoff()
		# Fade up from GameBoot's darker exposure without moving the logo or bar.
		reveal_tween = MenuMotion.tween(self)
		if reveal_tween != null:
			scene.modulate = Color(0.5, 0.56, 0.64, 0.13)
			reveal_tween.tween_property(scene, "modulate", HANGAR_LIGHT, 0.5)
		tip_index = int(handoff.get("tip", tip_index)) % tips().size()
		tip.text = tips()[tip_index]
		brand.modulate.a = 1.0
		brand_font.spacing_glyph = 12
		rule.scale.x = 1.0
		kicker.modulate.a = 1.0
		# This frame may draw before the first _process: lay it out now.
		StationUi.set_text(status, "LOADING ASSETS")
		StationUi.set_text(percent, "%d%%" % roundi(shown_progress * 100.0))
		layout()
		return
	var motion := MenuMotion.tween(self)
	reveal_tween = motion
	if motion == null:
		brand.modulate.a = 1.0
		brand_font.spacing_glyph = 12
		rule.scale.x = 1.0
		kicker.modulate.a = 1.0
		return
	# The brand condenses into place while the amber rule draws out from its centre.
	brand.modulate.a = 0.4
	brand_font.spacing_glyph = 34
	rule.scale.x = 0.0
	kicker.modulate.a = 0.0
	motion.set_parallel(true)
	motion.tween_property(brand, "modulate:a", 1.0, 0.7)
	motion.tween_property(brand_font, "spacing_glyph", 12, 1.0).set_trans(Tween.TRANS_EXPO)
	motion.tween_property(rule, "scale:x", 1.0, 0.8).set_delay(0.35).set_trans(Tween.TRANS_EXPO)
	motion.tween_property(kicker, "modulate:a", 1.0, 0.5).set_delay(0.6)


## Shows source's preset sweep on this boot screen instead of its own label.
## False, and the boot screen follows no warm-up, for null.
func use_warmup(source: BrowserWarmup) -> bool:
	if is_instance_valid(warmup) and warmup.sweep_progressed.is_connected(on_sweep):
		warmup.sweep_progressed.disconnect(on_sweep)
	warmup = null
	sweep = Vector2i.ZERO
	if not is_instance_valid(source):
		return false
	warmup = source
	warmup.sweep_progressed.connect(on_sweep)
	if running:
		warmup.show_sweep_label = false
	sweep = warmup.sweep_progress
	stall = 0.0
	return true


func on_sweep(variants_done: int, total: int) -> void:
	sweep = Vector2i(variants_done, total)
	stall = 0.0


## The warm-up still has graphics to prepare before the first launch: it is
## drawing, or a sweep is due and the console it draws behind is open.
func warming() -> bool:
	if not is_instance_valid(warmup):
		return false
	if warmup.busy():
		return true
	var menu_open := is_instance_valid(sector.main_menu) and sector.main_menu.is_visible_in_tree()
	return menu_open and warmup.wants_sweep()


## Start-up as it really stands, measured every frame and never latched:
## progress can fall back when Start becomes unavailable again. done means
## the console can take over: the pilot is ready, or the player has to act
## (connect, or play the offline preview).
func measure() -> void:
	done = false
	var menu := sector.main_menu
	var session := sector.session
	if not is_instance_valid(menu) or not is_instance_valid(session):
		progress = 0.2
		phase = "INITIALIZING SYSTEMS"
		return
	var launchable := menu.visible and sector.preflight and not menu.start_button.disabled
	if session.active and session.received_snapshot and (launchable or not sector.preflight):
		progress = 1.0
		phase = "READY"
		done = true
	elif session.active and session.received_snapshot:
		# Docked, but Start is unavailable: a rescue or a pending station reply.
		progress = 0.9
		phase = "WAITING FOR RESCUE" if not sector.player.alive else "WAITING FOR SERVER"
	elif session.active:
		progress = 0.85
		phase = "WAITING FOR SERVER" if not session.local else "LOADING PILOT"
	elif session.connecting:
		progress = 0.7
		phase = "LOADING PILOT" if session.local else "CONNECTING..."
	elif sector.offline and session.waiting_for_ownership:
		progress = 0.5
		phase = "CHECKING SAVE"
	elif sector.offline and is_instance_valid(session.local_authority) and not session.local_authority.failure().is_empty():
		# The offline server could not start; the console offers its preview.
		progress = 1.0
		phase = "OFFLINE PREVIEW"
		done = launchable
	elif sector.client_only and session.menu.visible:
		# A desktop client waits for the player to connect from the panel.
		progress = 1.0
		phase = "CONNECTION REQUIRED"
		done = true
	elif menu.visible or session.menu.visible:
		progress = 0.4
		phase = "PREPARING HANGAR"
	else:
		progress = 0.25
		phase = "INITIALIZING SYSTEMS"
	if not warming():
		return
	# Graphics share the bar with the session and hold the console back until
	# they are prepared; a running sweep names its step.
	var graphics := 0.1
	if sweep.y > 0 and sweep.x < sweep.y:
		graphics = 0.2 + 0.8 * float(sweep.x) / float(sweep.y)
		phase = "PREPARING GRAPHICS... %d/%d" % [sweep.x, sweep.y]
	elif done:
		phase = "PREPARING GRAPHICS..."
	progress = progress * 0.6 + graphics * 0.4
	done = false


func _input(event: InputEvent) -> void:
	# Skipping never consumes the input: the console underneath receives it too.
	if running and event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		finish(0.18)


func take_handoff() -> Dictionary:
	var handoff: Dictionary = Engine.get_meta(HANDOFF)
	Engine.remove_meta(HANDOFF)
	shown_progress = maxf(shown_progress, float(handoff.get("progress", 0.0)))
	first_draw_ms = int(handoff.get("first_draw_ms", first_draw_ms))
	return handoff


func _process(delta: float) -> void:
	if not running:
		return
	# GameBoot kept its screen up while the sector set up in steps; the bar
	# continues from where that screen left it.
	if Engine.has_meta(HANDOFF):
		take_handoff()
	# Scripts that hide the console to render the flight view (galleries,
	# benchmarks) and flight itself never show the boot screen.
	if not console_in_use():
		finish(0.0)
		return
	elapsed += delta
	if warmup == null and is_instance_valid(sector.browser_warmup):
		use_warmup(sector.browser_warmup)
	stall += minf(delta, STALL_STEP)
	measure()
	# The bar eases toward the real progress, with a slow creep while waiting.
	var goal := progress if done else minf(progress + 0.08 * (1.0 - exp(-elapsed)), 0.95)
	shown_progress = goal if MenuMotion.reduced else move_toward(shown_progress, goal, delta * 1.4)
	tip_time += delta
	if tip_time >= TIP_SECONDS:
		tip_time = 0.0
		tip_index = (tip_index + 1) % tips().size()
		tip.text = tips()[tip_index]
		MenuMotion.fade_in(tip, 0.4)
	layout()
	StationUi.set_text(status, phase)
	StationUi.set_text(percent, "%d%%" % roundi(shown_progress * 100.0))
	var timed_out := elapsed >= LIMIT and (stall >= STALL or not warming())
	var displayed := elapsed
	if first_draw_ms >= 0:
		displayed = maxf(elapsed, (Time.get_ticks_msec() - first_draw_ms) * 0.001)
	if (done and shown_progress >= 0.999 and displayed >= (0.6 if MenuMotion.reduced else MINIMUM)) or timed_out:
		finish(0.5)


## The boot screen only covers start-up of the console or the Connection panel.
func console_in_use() -> bool:
	var menu := sector.main_menu
	var connection := is_instance_valid(sector.session) and is_instance_valid(sector.session.menu) and sector.session.menu.visible
	return (is_instance_valid(menu) and menu.visible) or connection


## Ends the brand reveal and any fade at once, for Reduce motion.
func snap_motion() -> void:
	reveal_tween = MenuMotion.stop(reveal_tween)
	scene.modulate = HANGAR_LIGHT
	brand.modulate.a = 1.0
	brand_font.spacing_glyph = 12
	rule.scale.x = 1.0
	kicker.modulate.a = 1.0
	MenuMotion.finish_fade(tip)
	if fade_tween != null and fade_tween.is_valid():
		fade_tween = MenuMotion.stop(fade_tween)
		hide()
	if running:
		shown_progress = progress if done else shown_progress


func layout() -> void:
	var factor := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	var center := size * 0.5
	# The sweep crosses the logo every seven seconds; Reduce motion hides it.
	beam.visible = not MenuMotion.reduced
	beam.size = Vector2(380 * factor, size.y * 1.6)
	beam.position = Vector2(fmod(elapsed * 0.14, 1.0) * (size.x + beam.size.x * 2.0) - beam.size.x * 1.5, -size.y * 0.3)
	halo.size = Vector2(1100, 800) * factor
	halo.position = center - halo.size * 0.5 - Vector2(0, 60) * factor
	brand.scale = Vector2.ONE * factor
	brand.size = brand.get_minimum_size()
	brand.pivot_offset = brand.size * 0.5
	brand.position = center - brand.size * 0.5 - Vector2(0, 120) * factor
	rule.size = Vector2(BAR_WIDTH * 0.7, 3) * factor
	rule.pivot_offset = rule.size * 0.5
	rule.position = Vector2(center.x - rule.size.x * 0.5, center.y - 40 * factor)
	kicker.scale = Vector2.ONE * factor
	kicker.size = kicker.get_minimum_size()
	kicker.position = Vector2(center.x - kicker.size.x * factor * 0.5, center.y - 22 * factor)
	var bar := Rect2(center.x - BAR_WIDTH * 0.5 * factor, center.y + 120 * factor, BAR_WIDTH * factor, 4 * factor)
	track.position = bar.position
	track.size = bar.size
	fill.position = bar.position
	fill.size = Vector2(bar.size.x * shown_progress, bar.size.y)
	fill_glow.position = bar.position - Vector2(0, 3) * factor
	fill_glow.size = Vector2(fill.size.x, bar.size.y + 6 * factor)
	for value: Label in [status, percent]:
		value.scale = Vector2.ONE * factor
		value.size = Vector2(BAR_WIDTH * (0.8 if value == status else 0.5), 24)
	status.position = bar.position - Vector2(0, 30) * factor
	percent.position = Vector2(bar.end.x - BAR_WIDTH * 0.5 * factor, bar.position.y - 30 * factor)
	tip.scale = Vector2.ONE * factor
	tip.size = Vector2(820, 60)
	tip.position = Vector2(center.x - 410 * factor, size.y - 120 * factor)


func finish(duration: float) -> void:
	if not running:
		return
	running = false
	finished = true
	# A sweep that has not started yet shows its own label in the console.
	if is_instance_valid(warmup) and sweep.y == 0:
		warmup.show_sweep_label = true
	completed.emit()
	fade_tween = MenuMotion.stop(fade_tween)
	fade_tween = MenuMotion.tween(self) if duration > 0.0 else null
	if fade_tween == null:
		hide()
		return
	fade_tween.tween_property(self, "modulate:a", 0.0, duration)
	fade_tween.tween_callback(hide)
