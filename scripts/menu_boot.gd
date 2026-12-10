class_name MenuBoot
extends Control
## Desktop boot screen: the brand reveal, a progress bar that follows the real
## start-up (menu built, pilot session up, Start available) with rotating tips,
## then a fade into the console. It never takes input: any key or click skips
## it and still reaches the console underneath. The browser page has its own
## loading screen, so only a desktop window's own sector plays this.

signal completed

const AMBER := Color("ff880b")
const DESIGN := Vector2(1440, 900)
const MINIMUM := 1.6
const LIMIT := 9.0
const TIP_SECONDS := 3.2
const BAR_WIDTH := 560.0

var sector: Sector
var running := false
var finished := false
var elapsed := 0.0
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
	scene.modulate = Color(0.5, 0.56, 0.64, 0.13)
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
	brand = text("DORBIT", 120, FlightHud.INK)
	brand.add_theme_font_override("font", brand_font)
	rule = ColorRect.new()
	rule.color = AMBER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule)
	kicker = text("PILOT CONSOLE", 18, Color("93a5b5"))
	kicker.add_theme_font_override("font", StationUi.tracked(true, 8))
	track = ColorRect.new()
	track.color = Color("1c272e")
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
	status = text("", 15, Color("93a5b5"))
	status.add_theme_font_override("font", StationUi.tracked(true, 3))
	percent = text("", 15, AMBER)
	percent.add_theme_font_override("font", StationUi.tracked(true, 2))
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip = text("", 17, Color("b4c1cc"))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func text(content: String, font_size: int, color: Color) -> Label:
	var value := Label.new()
	value.text = content
	value.add_theme_font_override("font", StationUi.BOLD)
	value.add_theme_font_size_override("font_size", font_size)
	value.add_theme_color_override("font_color", color)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(value)
	return value


## Gameplay tips with the player's own bindings.
func tips() -> PackedStringArray:
	return PackedStringArray([
		"Hold %s to steer; %s toggles automatic fire." % [GameSettings.binding_text("steer"), GameSettings.binding_text("fire")],
		"Repair with %s near the station, at most 8 m/s and five seconds after damage." % GameSettings.binding_text("repair"),
		"%s opens the Shop and %s the Hangar from anywhere near Outpost 01." % [GameSettings.binding_text("station_shop"), GameSettings.binding_text("ship_equipment")],
		"Sell mined cargo in Cargo Trade; refined boosts strengthen shields, engines and lasers.",
		"%s opens the sector map. Jump gates link the maps with %s." % [GameSettings.binding_text("sector_map"), GameSettings.binding_text("jump_gate")],
		"Settings > Graphics > Interface has Reduce motion for calmer menus.",
	])


func start() -> void:
	running = true
	finished = false
	elapsed = 0.0
	progress = 0.0
	shown_progress = 0.0
	tip_time = 0.0
	tip_index = randi() % tips().size()
	tip.text = tips()[tip_index]
	modulate.a = 1.0
	show()
	var motion := MenuMotion.tween(self)
	if motion == null:
		brand.modulate.a = 1.0
		brand_font.spacing_glyph = 12
		rule.scale.x = 1.0
		return
	# The brand condenses into place while the amber rule draws out from its centre.
	brand.modulate.a = 0.0
	brand_font.spacing_glyph = 34
	rule.scale.x = 0.0
	kicker.modulate.a = 0.0
	motion.set_parallel(true)
	motion.tween_property(brand, "modulate:a", 1.0, 0.7)
	motion.tween_property(brand_font, "spacing_glyph", 12, 1.0).set_trans(Tween.TRANS_EXPO)
	motion.tween_property(rule, "scale:x", 1.0, 0.8).set_delay(0.35).set_trans(Tween.TRANS_EXPO)
	motion.tween_property(kicker, "modulate:a", 1.0, 0.5).set_delay(0.6)


## Progress through the real start-up steps.
func measure() -> float:
	var menu := sector.main_menu
	if not is_instance_valid(menu):
		return 0.2
	var value := 0.3
	if menu.visible or (is_instance_valid(sector.session) and sector.session.menu.visible):
		value = 0.55
	if is_instance_valid(sector.session) and (sector.session.active or sector.client_only):
		value = 0.8
	if (menu.visible and not menu.start_button.disabled) or not sector.preflight or (sector.client_only and sector.session.menu.visible):
		value = 1.0
	return value


func phase() -> String:
	if shown_progress >= 0.999:
		return "READY"
	if progress >= 0.8:
		return "SYNCING PILOT"
	if progress >= 0.55:
		return "PREPARING HANGAR"
	return "INITIALIZING SYSTEMS"


func _input(event: InputEvent) -> void:
	# Skipping never consumes the input: the console underneath receives it too.
	if running and event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		finish(0.18)


func _process(delta: float) -> void:
	if not running:
		return
	elapsed += delta
	progress = maxf(progress, measure())
	# The bar eases toward the real progress, with a slow creep while waiting.
	var goal := progress if progress >= 1.0 else minf(progress + 0.12 * (1.0 - exp(-elapsed)), 0.97)
	shown_progress = goal if MenuMotion.reduced else move_toward(shown_progress, goal, delta * 1.4)
	tip_time += delta
	if tip_time >= TIP_SECONDS:
		tip_time = 0.0
		tip_index = (tip_index + 1) % tips().size()
		tip.text = tips()[tip_index]
		MenuMotion.fade_in(tip, 0.4)
	layout()
	StationUi.set_text(status, phase())
	StationUi.set_text(percent, "%d%%" % roundi(shown_progress * 100.0))
	if (shown_progress >= 0.999 and elapsed >= (0.6 if MenuMotion.reduced else MINIMUM)) or elapsed >= LIMIT:
		finish(0.5)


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
		value.size = Vector2(BAR_WIDTH * 0.5, 24)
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
	completed.emit()
	if fade_tween != null:
		fade_tween.kill()
	fade_tween = MenuMotion.tween(self)
	if fade_tween == null:
		hide()
		return
	fade_tween.tween_property(self, "modulate:a", 0.0, duration)
	fade_tween.tween_callback(hide)
