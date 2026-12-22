class_name FlightHud
extends Control

const INK := Color("e3edf7")
const MUTED := Color("93a5b5")
## Instrument labels: a little brighter than MUTED, so small tracked caps stay legible.
const LABEL := Color("a9bac8")
const AMBER := Color("ff880b")
const LINE := Color("34434b")
const CYAN := Color("66e2ee")
const GREEN := Color("6ae9bb")
const RED := Color("ff8176")
const GOLD := StorySites.GOLD
const PORTRAIT := 64.0
const TOP_MARGIN := 24.0
const SIDE_MARGIN := 32.0
const BOTTOM_MARGIN := 71.0
const COMPACT_MARGIN := 48.0
const COMPACT_HEIGHT := 92.0
const CONTACT_RADIUS := 12.0
## Both pinnacles and the amber opening at the far end of the apron.
const OUTPOST_TOWER := AABB(Vector3(-71, -9, -313), Vector3(164, 159, 57))
## Ship and target status cards in the bottom corners.
const CARD_WIDTH := 290.0
const CARD_HEIGHT := 174.0
const TARGET_PROMPT_HEIGHT := 56.0
const CARDS := ["objectives", "radar", "ship", "target", "guidance"]
const CORNERS := [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
const DIAMOND_TIPS := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
const CROSS := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
const CONTROL_HINTS := [["steer", "Steer"], ["cycle_target", "Target"], ["fire", "Fire"], ["boost", "Boost"], ["cruise", "Cruise"], ["sector_map", "Map"], ["pause_game", "Menu"]]
const NO_FIT := []
## Seconds of the lock-on bracket animation and of the whole instrument entrance.
const LOCK_TIME := 0.4
const INTRO_TIME := 1.2
## Entrance order; panels not listed join with the last group.
const INTRO_ORDER := ["objectives", "radar", "guidance", "ship", "target", "speed", "ammo", "controls"]
const INTRO_STEP := 0.07
const INTRO_SLIDE := 0.42
const NOTICE_SLIDE := 0.32
## Seconds a notice may be absent and still keep its entrance state.
const NOTICE_GAP := 0.25
## Notice ids drawn as red, pulsing alerts.
const ALERTS := ["disconnected", "cargo_full", "exit_sealed"]
const SEGMENTS := 10
## Orbital ship instrument in the lower left: a dial with the ship's art and
## separate shield, hull and boost sweeps, with aligned figures beside it.
const DIAL := Vector2(364, 236)
const DIAL_COMPACT := Vector2(280, 112)
const DIAL_MARGIN := 22.0
const HALO := Color(0.0, 0.012, 0.022, 0.72)
## Lines a target readout's fire status may wrap to; long German messages need four.
const STATUS_LINES := 4
## Speed readout, and how far it reaches right of the dial's left edge.
const SPEED := Vector2(142, 56)
const SPEED_REACH := 386.0
## Sweep sectors on the dial ring, in radians from +X, clockwise on screen.
## Shield climbs the left side, hull the right, boost runs along the bottom.
const SHIELD_ARC := Vector2(PI * 0.80, PI * 0.66)
const HULL_ARC := Vector2(PI * 0.20, -PI * 0.66)
const BOOST_ARC := Vector2(PI * 0.715, -PI * 0.43)
## Docked target readout in the lower right, used when the lock has no
## clear place beside its ship, at the screen edge, or when the pilot placed it.
const READOUT := Vector2(272, 128)
const READOUT_COMPACT := Vector2(272, 96)
## Target readout attached to the locked ship by a leader, in contact units.
const LEADER_READOUT := Vector2(196, 84)
const LEADER_GAPS: Array[float] = [22.0, 34.0, 50.0, 70.0, 96.0, 128.0]
const LEADER_ROWS: Array[float] = [-0.62, -0.15, -1.1, 0.35]
## Shield, hull and boost glyphs shared by the dial, the core arcs and the readouts.
const SHIELD_GLYPH := [Vector2(-0.78, -0.72), Vector2(0, -1.0), Vector2(0.78, -0.72), Vector2(0.72, 0.18), Vector2(0, 1.0), Vector2(-0.72, 0.18), Vector2(-0.78, -0.72)]
## Flight core arcs around the aim point, in HUD units.
const CORE_RADIUS := 64.0
const CORE_SPAN := 0.74
const CORE_FADE := 0.35
const CORE_CALM := 0.45
const CORE_COVERED := 0.85
const HULL_WARNING := 0.3
const SHIELD_RECOVERY_TIME := 2.0
const SHIELD_RECOVERY_TAG := "SHIELD REGEN"
const FLIGHT_VERBS := ["Steer", "Thrust", "Strafe"]
## Damage number colours: amber for hull, cyan for shield.
const DAMAGE_HULL := Color("ffb340")
const DAMAGE_SHIELD := Color("5fe6f5")
const DAMAGE_OUTLINE := Color(0.015, 0.03, 0.045)
## Tabular figures keep changing values from shifting sideways.
static var digits: FontVariation
## Damage numbers: tabular Rajdhani Bold, slightly emboldened and condensed.
static var combat_digits: FontVariation
## Instrument labels: small tracked capitals that sit quietly beside values.
static var label_font: FontVariation
## Card titles: tracked Rajdhani Bold.
static var title_font: FontVariation
## Speed figure and key numbers: slanted tabular Rajdhani Bold.
static var italic_digits: FontVariation
## Soft radial falloff: a localized dark backing behind open instruments.
static var soft: GradientTexture2D
# Fitted sizes per string: [requested size, width, fitted size], cleared at 256 entries.
static var fitted: Dictionary[String, Array] = {}

var sector: Sector
## HUD layer scale from HudScale; 1 when the window stretch already sizes the HUD.
var ui_scale := 1.0
var contact_scale := 1.0
var caption_pixels := 16
var font: Font = StationUi.FONT
var background: StyleBoxFlat
var marker_labels: Array[Rect2] = []
## A later contact can project under an earlier caption. Place text only once
## every fixed symbol is known. The lock leads the priority queue.
var marker_symbols: Array[Rect2] = []
var player_hull := Rect2()
var reticle_bounds := Rect2()
var tower_bounds := Rect2()
var priority_captions: Array[Callable] = []
var pending_captions: Array[Callable] = []
## Keep a clear upper row while its contact stays on screen.
var above_last_frame: Dictionary[int, bool] = {}
var above_this_frame: Dictionary[int, bool] = {}
var lock_caption_side := 0
## The lock bracket's area this frame; an arc under it steps back.
var lock_symbol := Rect2()
## Row and gap of the attached readout's last placement, tried first next frame.
var leader_choice := Vector2i(-1, -1)
var damage_labels: Array[Rect2] = []
## Leading marker_labels entries that are HUD cards rather than world captions.
var cards_reserved := 0
var combat_remaining := 0.0
var rocket_cooldowns := Vector2.ZERO
var combat_waypoint: Dictionary
var contract_panel: PanelContainer
var contract_status: Label
var contract_choices: Dictionary[String, Button] = {}
var contract_tabs: Array[Button] = []
var contract_selected := "scout"
var contract_active_only := false
var contract_title: Label
var contract_objective: Label
var contract_progress: ProgressBar
var contract_reward: Label
var contract_slots: Label
var contract_empty: Label
var contract_accept: Button
var contract_abandon: Button
var contract_preview: ContractPreview
var contract_back: Button
var story_tab: Button
var story_view := false
var side_board := preload("res://scripts/side_board.gd").new()
var story_choices: Array[Button] = []
var story_states: Array[Label] = []
# One heading per chapter in the Story list, before that chapter's first step.
var story_headers: Array[Label] = []
var story_scroll: ScrollContainer
var story_selected := 0
# The step the Story tab last showed as current; progress moves the selection with it.
var story_seen := -1
const SectorBanner := preload("res://scripts/sector_banner.gd")
var story_banner: SectorBanner
var story_contact: Label
var story_listen: Button
var story_briefing: Label
var story_speaker: HBoxContainer
var story_portrait: TextureRect
var story_tip: Label
var story_deliver: Button
var story_skip: Button
# The chapter the armed skip confirmation applies to, or -1 when unarmed.
var story_skip_chapter := -1
# Cache route and hint measurements by step, map and bindings. Progress stays live.
var story_hint := ""
var story_card_key := Vector3i(-2, -1, -1)
var story_route := ""
var story_gate := -1
var story_hint_height := 0.0
# Key-cap labels and widths for the controls pop-up, rebuilt after rebinding.
var tip_keys: Array[Array] = []
var tip_keys_lesson: Array = []
var tip_keys_revision := -1
var flight_hint_width := 0.0
var side_tutorial := Rect2()
var navigation: FlightNavigation
var ammo_bar: AmmoBar
var netcode: NetcodeOverlay
var layout: HudLayout
# Binding phrases and control hints are rebuilt after any rebind.
var phrases: Dictionary[String, String] = {}
var phrases_revision := -1
var control_hints: Array[Array] = []
var control_hints_state := Vector3i(-1, -1, -1)
## Glass backplates behind this canvas's panels; the navigation canvas has its own.
var plates: HudPlates
var feedback := HudFeedback.new()
var ship_shield := HudMeter.new()
var shield_depleted := false
var defense_blocked_until := 0.0
var combat_contact: Alien
var shield_recovery := 0.0
var ship_hull := HudMeter.new()
## Boost energy is spent, not damaged: no trail or flash.
var ship_boost := HudMeter.new(false)
var target_shield := HudMeter.new()
var target_hull := HudMeter.new()
var metered_target: SpaceShip
var lock_at_edge := false
## Seconds since the current target was locked, for the bracket animation.
var lock_time := LOCK_TIME
## Seconds since the flight instruments last started their entrance.
var intro_time := INTRO_TIME
var objective_step := -1
var objective_age := 0.0
var flight_key := Vector3i(-1, -1, -1)
## Opacity of the panel being drawn, from its entrance animation.
var fade := 1.0
## Remaining seconds of the local ship's hit flash and its colour.
var hit_flash := 0.0
## Opacity of the flight core arcs.
var core_alpha := 0.0
var hit_color := CYAN
## Per notice id: when it appeared (x) and when it was last shown (y), for its slide-in.
var notice_since: Dictionary[String, Vector2] = {}
var toast_seen := 0.0
var toast_text := ""
var clock := 0.0
## Reused vertex buffers for gradient overlays.
var quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var quad_colors := PackedColorArray([Color.BLACK, Color.BLACK, Color.BLACK, Color.BLACK])


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = StationUi.menu_theme()
	# Portraits shrink from 512 px sources; mipmaps keep the small faces smooth.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	background = panel_style()
	plates = HudPlates.new(self)
	if digits == null:
		digits = FontVariation.new()
		digits.base_font = StationUi.BOLD
		digits.opentype_features = {"tnum": 1}
		combat_digits = FontVariation.new()
		combat_digits.base_font = StationUi.BOLD
		combat_digits.opentype_features = {"tnum": 1}
		combat_digits.variation_embolden = 0.45
		combat_digits.variation_transform = Transform2D(Vector2(0.88, 0), Vector2(0, 1), Vector2.ZERO)
		combat_digits.spacing_glyph = 1
		label_font = FontVariation.new()
		label_font.base_font = StationUi.FONT
		label_font.spacing_glyph = 2
		title_font = FontVariation.new()
		title_font.base_font = StationUi.BOLD
		title_font.spacing_glyph = 2
		italic_digits = FontVariation.new()
		italic_digits.base_font = StationUi.BOLD
		italic_digits.opentype_features = {"tnum": 1}
		italic_digits.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.22, 1), Vector2.ZERO)
		soft = GradientTexture2D.new()
		soft.fill = GradientTexture2D.FILL_RADIAL
		soft.fill_from = Vector2(0.5, 0.5)
		soft.fill_to = Vector2(1.0, 0.5)
		soft.width = 128
		soft.height = 128
		var falloff := Gradient.new()
		# Hold most of the density to the edge so text stays dark-backed over the bright station.
		falloff.offsets = PackedFloat32Array([0.0, 0.66, 1.0])
		falloff.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0)])
		soft.gradient = falloff
	build_contract_panel()
	navigation = FlightNavigation.new()
	navigation.sector = sector
	add_child(navigation)
	ammo_bar = AmmoBar.new()
	ammo_bar.sector = sector
	add_child(ammo_bar)
	netcode = NetcodeOverlay.new()
	netcode.hud = self
	add_child(netcode)
	layout = HudLayout.new()
	layout.hud = self
	add_child(layout)


func _exit_tree() -> void:
	plates.release()


## Scales the HUD layer for the window resolution and the player's HUD scale,
## and sizes the HUD to the UI area that leaves. Projected 3D points go through
## project(), which divides by the same scale.
func apply_scale() -> void:
	var viewport := get_viewport()
	var room := viewport.get_visible_rect().size
	var stretch := viewport.get_final_transform().get_scale().y
	var step: float = sector.settings.hud_scale if is_instance_valid(sector) and sector.settings != null else HudScale.AUTO
	var base := float(get_tree().root.content_scale_size.y) if get_tree().root.content_scale_size.y > 0 else room.y * stretch
	# Native canvases can have more than 900 logical rows. Stretch and the
	# player's HUD step already magnify the design canvas independently.
	contact_scale = maxf(1.0, base / HudScale.BASE_HEIGHT)
	caption_pixels = roundi(16 * contact_scale)
	var next := HudScale.layer_scale(room * stretch, stretch, step, base)
	var layer := get_parent() as CanvasLayer
	if next != ui_scale or (layer != null and layer.scale.x != next):
		ui_scale = next
		if layer != null:
			layer.scale = Vector2(next, next)
	var area := room / ui_scale
	if not size.is_equal_approx(area):
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		position = Vector2.ZERO
		size = area


## A world position in HUD units.
func project(location: Vector3) -> Vector2:
	return sector.player.camera.unproject_position(location) / ui_scale


func _process(delta: float) -> void:
	clock += delta
	apply_scale()
	if not is_instance_valid(sector) or not is_instance_valid(sector.player):
		return
	var player := sector.player
	var flying := not sector.preflight and sector.departure == null and player.alive and not (is_instance_valid(sector.main_menu) and sector.main_menu.visible)
	# Launch, rescue and every jump replay the instrument entrance.
	var key := Vector3i(int(flying), sector.map_id, int(player.get_meta("life", 0)))
	if key != flight_key:
		combat_remaining = 0.0
		if flying and (flight_key.x != 1 or flight_key.y != key.y or flight_key.z != key.z):
			intro_time = 0.0
			feedback.reset()
			for meter: HudMeter in [ship_shield, ship_hull, ship_boost]:
				meter.primed = false
		flight_key = key
	if sector.paused and not layout.editing:
		# Health keeps its baseline while paused, so resuming shows no lump of damage.
		for alien_id: int in sector.aliens:
			feedback.remember(sector.aliens[alien_id])
		return
	intro_time = minf(intro_time + delta, INTRO_TIME)
	var step := sector.story_sites.seen_step if is_instance_valid(sector.story_sites) else -1
	if step != objective_step:
		objective_step = step
		objective_age = 0.0
	objective_age = minf(1.0, objective_age + delta)
	lock_time = minf(lock_time + delta, LOCK_TIME)
	hit_flash = maxf(0.0, hit_flash - delta)
	var shield_lost := update_ship_shield(player.shield, player.max_shield, delta, flying)
	var hull_lost := ship_hull.update(player.hull, player.max_hull, delta)
	# Only a confirmed launch raises a cooldown. The same snapshot may
	# already have cleared the lock, and neither loading nor rejection fires.
	var cooldowns := Vector2(player.rockets.single_cooldown, player.rockets.launcher_cooldown)
	var rocket_fired := cooldowns.x > rocket_cooldowns.x or cooldowns.y > rocket_cooldowns.y
	rocket_cooldowns = cooldowns
	# Don't flash the full navigation display between volleys or target switches.
	if flying and (shield_lost or hull_lost or rocket_fired or (sector.auto_fire and is_instance_valid(sector.target))):
		combat_remaining = 3.0
	else:
		combat_remaining = maxf(0.0, combat_remaining - delta)
	ship_boost.update(player.energy, 100.0, delta)
	# Full strength in a fight or under hull warning; a quiet reminder of damage otherwise.
	var core_goal := 0.0
	if flying and core_wanted():
		core_goal = 1.0 if combat_focus() or hit_flash > 0.0 or layout.editing or player.hull <= player.max_hull * HULL_WARNING else CORE_CALM
	if flying and player.alive and ship_obscured():
		# A covered dial hands shield and hull to the aim point.
		core_goal = maxf(core_goal, CORE_COVERED)
	core_alpha = core_goal if sector.settings.reduce_motion else move_toward(core_alpha, core_goal, delta / CORE_FADE)
	if player.alive and (shield_lost or hull_lost):
		hit_flash = HudMeter.FLASH_TIME
		hit_color = RED if hull_lost else CYAN
	if sector.target != metered_target:
		metered_target = sector.target
		feedback.hit_time = 0.0
		lock_at_edge = false
		lock_caption_side = 0
		lock_time = 0.0
		target_shield.primed = false
		target_hull.primed = false
	if is_instance_valid(metered_target):
		target_shield.update_shield(metered_target.shield, metered_target.max_shield, delta)
		target_hull.update(metered_target.hull, metered_target.max_hull, delta)
	for alien_id: int in sector.aliens:
		var enemy := sector.aliens[alien_id]
		feedback.observe(enemy, enemy == sector.target)
	feedback.tick(delta)
	ammo_bar.modulate.a = reveal("ammo")


## The departure camera finishes after the HUD ticks. Clear the docked
## reveal state before showing the canvas, including on an input skip.
func resume_from_bay() -> void:
	intro_time = 0.0
	ammo_bar.modulate.a = reveal("ammo")
	show()


## Entrance progress (0 to 1) for one panel, eased; the editor shows everything.
func reveal(id: String) -> float:
	if layout.editing or intro_time >= INTRO_TIME:
		return 1.0
	var order := INTRO_ORDER.find(id)
	var delay := (order if order >= 0 else INTRO_ORDER.size()) * INTRO_STEP
	return ease(clampf((intro_time - delay) / INTRO_SLIDE, 0.0, 1.0), 0.25)


## Panels slide in from their nearest screen edge while fading up.
func reveal_offset(base: Rect2, amount: float) -> Vector2:
	if amount >= 1.0:
		return Vector2.ZERO
	var center := base.get_center()
	var direction := Vector2(signf(center.x - size.x * 0.5), 0.0)
	if absf(center.x - size.x * 0.5) < size.x * 0.15:
		direction = Vector2(0.0, -1.0 if center.y < size.y * 0.5 else 1.0)
	return direction * 36.0 * (1.0 - amount)


## A colour at the current panel's entrance opacity.
func tone(color: Color) -> Color:
	return Color(color, color.a * fade)


func fire_feedback() -> String:
	if not is_instance_valid(sector.target) or not sector.target.alive:
		return "NO TARGET"
	if not sector.auto_fire:
		return bound("AUTO FIRE OFF / %s TO ENGAGE", "fire")
	if sector.weapon_status == "TURN TOWARD TARGET":
		return "OUTSIDE FIRING ARC"
	return sector.weapon_status if not sector.weapon_status.is_empty() else "AUTO FIRE ACTIVE"


func build_contract_panel() -> void:
	contract_panel = PanelContainer.new()
	StationUi.frame(contract_panel, Vector2(1150, 690))
	add_child(contract_panel)
	var rows := StationUi.rows(contract_panel, 16)
	rows.add_theme_constant_override("separation", 10)
	StationUi.header(rows, "QUESTS", "OPERATIONS")
	# Development listen-host fixtures can open contracts without a persistent inventory.
	contract_back = StationUi.button(rows, "Back [C / Esc]", toggle_contracts)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(body)
	var sidebar := StationUi.card(body)
	sidebar.custom_minimum_size.x = 400
	var left := StationUi.rows(sidebar, 14)
	var tabs := HBoxContainer.new()
	left.add_child(tabs)
	story_tab = StationUi.button(tabs, "Story", show_story)
	story_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_tab.toggle_mode = true
	StationUi.tab(story_tab)
	for active_only: bool in [false, true]:
		var tab := StationUi.button(tabs, "My hunts" if active_only else "Hunting", func(): filter_contracts(active_only))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		StationUi.tab(tab)
		contract_tabs.append(tab)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	story_scroll = scroll
	scroll.follow_focus = true
	var offers := VBoxContainer.new()
	offers.add_theme_constant_override("separation", 12)
	offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(offers)
	for offer: String in HuntingContracts.OFFERS:
		var button := StationUi.button(offers, "", func(): select_contract(offer))
		button.custom_minimum_size.y = 110
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.add_theme_font_size_override("font_size", 22)
		contract_choices[offer] = button
	contract_empty = StationUi.text(offers, "No active hunts", 20, StationUi.MUTED)
	for index in Story.STEPS.size():
		var number := Story.chapter(index)
		if index == Story.chapter_start(number):
			var heading := StationUi.text(offers, Story.CHAPTERS[number]["title"].to_upper(), 16, StationUi.AMBER)
			heading.add_theme_font_override("font", StationUi.BOLD)
			story_headers.append(heading)
		var button := StationUi.button(offers, "", func(): select_story(index))
		StationUi.record_entry(button)
		button.custom_minimum_size.y = 49
		var badge := StationUi.heading(button, "", 14)
		badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		badge.offset_right = -14
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		story_states.append(badge)
		story_choices.append(button)
	var detail := StationUi.card(body)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := StationUi.rows(detail, 18)
	contract_title = StationUi.heading(right, "", 32)
	story_banner = SectorBanner.new()
	right.add_child(story_banner)
	story_banner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contract_preview = ContractPreview.new()
	right.add_child(contract_preview)
	contract_objective = StationUi.text(right, "", 22)
	contract_progress = ProgressBar.new()
	contract_progress.custom_minimum_size.y = 8
	contract_progress.show_percentage = false
	right.add_child(contract_progress)
	story_speaker = HBoxContainer.new()
	story_speaker.add_theme_constant_override("separation", 16)
	right.add_child(story_speaker)
	story_portrait = TextureRect.new()
	story_portrait.custom_minimum_size = Vector2(112, 112)
	story_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	story_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	story_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	story_speaker.add_child(story_portrait)
	var transmission := VBoxContainer.new()
	transmission.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transmission.alignment = BoxContainer.ALIGNMENT_CENTER
	story_speaker.add_child(transmission)
	var speaker_row := HBoxContainer.new()
	transmission.add_child(speaker_row)
	story_contact = StationUi.heading(speaker_row, "", 16, CYAN)
	story_contact.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story_contact.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	story_listen = StationUi.button(speaker_row, "Listen", listen_to_story)
	story_briefing = StationUi.text(transmission, "", 19)
	story_tip = StationUi.text(right, "", 17, Color("b0c1ce"))
	right.add_child(HSeparator.new())
	contract_reward = StationUi.text(right, "", 26, StationUi.AMBER)
	contract_reward.add_theme_font_override("font", StationUi.BOLD)
	contract_slots = StationUi.text(left, "", 16, StationUi.MUTED)
	contract_slots.tooltip_text = "Hunts pay automatically. Finish side quests at the station to choose a reward."
	contract_accept = StationUi.button(right, "ACCEPT", func(): act_on_contract("accept"))
	StationUi.primary(contract_accept)
	contract_abandon = StationUi.button(right, "ABANDON", func(): act_on_contract("abandon"))
	contract_abandon.custom_minimum_size.y = 48
	story_deliver = StationUi.button(right, "DELIVER", func(): act_on_story("story_deliver"))
	StationUi.primary(story_deliver)
	story_skip = StationUi.button(right, "SKIP PROLOGUE", func(): act_on_story("story_skip"))
	story_skip.custom_minimum_size.y = 48
	story_skip.tooltip_text = "Completes the chapter and pays every remaining step reward."
	contract_status = StationUi.text(rows, "", 16, RED)
	side_board.build(self, tabs, offers, right)
	contract_panel.hidden.connect(side_board.disarm)
	contract_panel.hide()


func select_contract(offer: String) -> void:
	contract_selected = offer
	update_contract_panel()


func filter_contracts(active_only: bool) -> void:
	side_board.close()
	story_view = false
	contract_active_only = active_only
	update_contract_panel()


func show_story() -> void:
	side_board.close()
	story_view = true
	story_skip_chapter = -1
	story_selected = mini(int(sector.story_state().get("step", 0)), Story.STEPS.size() - 1)
	update_contract_panel()
	reveal_story()


# Scroll the Story list to the selected step's chapter heading and the step itself,
# once newly shown rows have their layout.
func reveal_story() -> void:
	# Both the chapter rows and the scroll range change when a chapter opens.
	# A newly visible row can still have its initial position on the first frame.
	await get_tree().process_frame
	await get_tree().process_frame
	if not story_view or not contract_panel.visible:
		return
	story_scroll.scroll_vertical = int(story_headers[Story.chapter(story_selected)].position.y)
	story_scroll.ensure_control_visible(story_choices[story_selected])


func select_story(index: int) -> void:
	story_selected = index
	story_skip_chapter = -1
	update_contract_panel()


# Skipping needs a second press; both actions use the station transaction rules.
func act_on_story(action: String) -> void:
	var button := story_deliver if action == "story_deliver" else story_skip
	if not contract_panel.visible or not story_view or not button.visible or button.disabled:
		return
	if action == "story_deliver":
		sector.session.combat.request_station(action, "")
		return
	# A confirmation armed for an earlier chapter only re-arms for the current one.
	var chapter := Story.chapter(int(sector.story_state().get("step", 0)))
	if story_skip_chapter != chapter:
		story_skip_chapter = chapter
		update_contract_panel()
		return
	story_skip_chapter = -1
	sector.session.combat.request_station(action, str(chapter))


func act_on_contract(action: String) -> void:
	var button := contract_accept if action == "accept" else contract_abandon
	if contract_panel.visible and button.visible and not button.disabled and not contract_selected.is_empty():
		sector.session.combat.request_contract(action, contract_selected)


func toggle_contracts() -> void:
	if contract_panel.visible:
		contract_panel.hide()
		sector.set_paused(false)
		return
	var blocker := sector.repair_blocker()
	if not StationUi.offline_preview(sector) and not blocker.is_empty():
		sector.notify(blocker)
		return
	if sector.main_menu.route_page("quests"):
		return
	sector.session.menu.hide()
	sector.shop.hide()
	sector.equipment_menu.hide()
	sector.set_paused(true)
	# Open on the story when the current step is handed in at this board.
	if side_board.state().tracked >= 0:
		side_board.open()
	elif Story.current(sector.story_state()).get("type", "") == "deliver":
		show_story()
	story_skip_chapter = -1
	contract_panel.scale = Vector2.ONE
	StationUi.frame(contract_panel, Vector2(1150, 690))
	contract_panel.show()
	update_contract_panel()


func update_contract_panel() -> void:
	if not contract_panel.visible:
		return
	if not sector.session.active and not StationUi.offline_preview(sector):
		contract_panel.hide()
		return
	contract_back.visible = not sector.main_menu.visible
	if not sector.main_menu.visible:
		StationUi.centered(contract_panel, Vector2(1150, 690))
	var blocker := StationUi.offline_blocker() if StationUi.offline_preview(sector) else sector.repair_blocker()
	contract_status.text = blocker.replace("to repair.", "to manage contracts.").replace("Repairs available", "Contract actions available")
	contract_status.visible = not blocker.is_empty()
	contract_slots.text = "%d / %d active" % [sector.active_contracts.size(), HuntingContracts.OFFERS.size()]
	story_tab.set_pressed_no_signal(story_view)
	contract_tabs[0].set_pressed_no_signal(not story_view and not contract_active_only and not side_board.visible)
	contract_tabs[1].set_pressed_no_signal(not story_view and contract_active_only)
	contract_title.visible = not story_view and not side_board.visible
	story_banner.visible = story_view or side_board.visible
	contract_preview.custom_minimum_size.y = 132 if story_view else 200
	story_speaker.visible = story_view or side_board.visible
	story_tip.visible = story_view or side_board.visible
	if story_view:
		update_story_panel(blocker)
		return
	story_deliver.hide()
	story_skip.hide()
	for button: Button in story_choices:
		button.hide()
	for heading: Label in story_headers:
		heading.hide()
	if side_board.visible:
		side_board.refresh(blocker)
		return
	var visible_offers: Array[String] = []
	for offer: String in HuntingContracts.OFFERS:
		var current: Dictionary = sector.active_contracts.get(offer, {})
		var listed_terms: Dictionary = current if not current.is_empty() else HuntingContracts.OFFERS[offer]
		var button := contract_choices[offer]
		button.visible = not contract_active_only or not current.is_empty()
		if button.visible:
			visible_offers.append(offer)
		var state := "Available"
		if not current.is_empty():
			state = "Reward pending" if HuntingContracts.ready(current) else "Active / %d of %d" % [current["progress"], current["required"]]
		button.text = "%s hunt\n%d kills   /   %d CR\n%s" % [offer.capitalize(), listed_terms["required"], listed_terms["reward"], state]
	if not visible_offers.has(contract_selected):
		contract_selected = visible_offers[0] if not visible_offers.is_empty() else ""
	for offer: String in contract_choices:
		contract_choices[offer].set_pressed_no_signal(offer == contract_selected)
	contract_empty.visible = visible_offers.is_empty()
	contract_progress.visible = not contract_selected.is_empty()
	contract_preview.visible = not contract_selected.is_empty()
	if contract_selected.is_empty():
		contract_accept.hide()
		contract_abandon.hide()
		contract_title.text = "No active contracts"
		contract_objective.text = "No hunt selected."
		contract_reward.text = "Credits / --"
		return
	var current: Dictionary = sector.active_contracts.get(contract_selected, {})
	var terms: Dictionary = current if not current.is_empty() else HuntingContracts.OFFERS[contract_selected]
	contract_preview.show_kind(contract_selected.capitalize())
	contract_title.text = contract_selected.capitalize() + " hunt"
	contract_objective.text = "Destroy %s%s    /    %d / %d" % [contract_selected.capitalize(), "s" if terms["required"] > 1 else "", terms.get("progress", 0), terms["required"]]
	contract_progress.max_value = terms["required"]
	contract_progress.value = terms.get("progress", 0)
	contract_reward.text = "Credits    %d%s" % [terms["reward"], " / reward pending: wallet full" if HuntingContracts.ready(current) else ""]
	contract_accept.visible = current.is_empty()
	contract_abandon.visible = not current.is_empty()
	contract_accept.disabled = not blocker.is_empty()
	contract_abandon.disabled = not blocker.is_empty()
	contract_accept.tooltip_text = contract_status.text
	contract_abandon.tooltip_text = contract_status.text


func listen_to_story() -> void:
	if side_board.visible:
		side_board.listen()
		return
	var live := sector.story_state()
	if live.is_empty() or story_selected < 0 or story_selected > int(live["step"]) or story_selected >= Story.STEPS.size():
		return
	var step: Dictionary = Story.STEPS[story_selected]
	var clips: Array[String] = [StoryRadio.line(step, "briefing")]
	if story_selected < int(live["step"]):
		clips.append(StoryRadio.line(step, "done"))
	sector.story_sites.radio.listen(clips)


func update_story_panel(blocker: String) -> void:
	var live := sector.story_state()
	var story := Story.empty() if live.is_empty() else live
	var reached := int(story["step"])
	var chapter := Story.chapter(reached)
	var start := Story.chapter_start(chapter)
	var finish := Story.chapter_end(chapter)
	if story_skip_chapter != chapter:
		story_skip_chapter = -1
	if reached != story_seen:
		story_seen = reached
		story_selected = mini(reached, Story.STEPS.size() - 1)
		reveal_story()
	contract_slots.text = "%s / %d of %d complete" % [Story.CHAPTERS[chapter]["title"], mini(reached, finish) - start, finish - start]
	for offer: String in contract_choices:
		contract_choices[offer].hide()
	contract_empty.hide()
	contract_accept.hide()
	contract_abandon.hide()
	story_selected = clampi(story_selected, 0, mini(reached, Story.STEPS.size() - 1))
	# Earlier chapters stay listed for review; later chapters stay hidden.
	for number in story_headers.size():
		story_headers[number].visible = number <= chapter
	for index in story_choices.size():
		story_choices[index].visible = index < finish
		if index >= finish:
			continue
		var state := "COMPLETE" if index < reached else ("CURRENT" if index == reached else "LOCKED")
		if story_states[index].text != state:
			story_states[index].text = state
			story_states[index].add_theme_color_override("font_color", CYAN if index < reached else (AMBER if index == reached else StationUi.MUTED))
		story_choices[index].text = "%d. %s" % [index - Story.chapter_start(Story.chapter(index)) + 1, Story.STEPS[index]["title"]]
		story_choices[index].disabled = index > reached
		story_choices[index].set_pressed_no_signal(index == story_selected)
	var step: Dictionary = Story.STEPS[story_selected]
	var current := story_selected == reached
	contract_title.text = step["title"]
	var section := Story.chapter(story_selected)
	var location: int = step.get("map", 0)
	story_banner.show_record(location, "M%d   /   %s   /   %02d" % [location + 1,
		str(Story.CHAPTERS[section]["label"]).to_upper(), story_selected - Story.chapter_start(section) + 1], step["title"])
	contract_preview.visible = step["type"] == "kill"
	if contract_preview.visible:
		contract_preview.show_kind(step["kind"])
	contract_progress.visible = true
	contract_progress.max_value = step["required"]
	if current:
		var scan := sector.story_sites.scan_seconds if is_instance_valid(sector.story_sites) else 0.0
		contract_objective.text = Story.objective(story, scan)
		contract_progress.value = minf(scan, step["required"]) if step["type"] == "scan" else story["progress"]
	else:
		contract_objective.text = step["objective"] + "  /  COMPLETE"
		contract_progress.value = step["required"]
	story_contact.text = Story.CONTACTS[step["contact"]]["name"].to_upper()
	story_listen.text = "Stop" if sector.story_sites.radio.replay_id == StoryRadio.line(step, "briefing") else "Listen"
	story_listen.disabled = live.is_empty() or not sector.story_sites.radio.enabled()
	story_listen.tooltip_text = "Enable story dialogue in Audio settings" if story_listen.disabled else "Replay this mission's radio messages"
	story_briefing.text = step["briefing"]
	story_portrait.texture = StorySites.portrait(step["contact"])
	story_tip.text = "TIP: " + Story.hint(step, sector.map_id) if current else step["done"]
	contract_reward.text = "Reward    " + Story.reward_text(step["credits"], step["research"])
	if step.has("lab"):
		contract_reward.text += "\nFoundry    " + CargoResources.describe(step["lab"])
	var pending := sector.session.combat.station_pending
	story_deliver.visible = current and step["type"] == "deliver"
	var status := blocker
	if story_deliver.visible:
		var needed := CargoResources.describe({step["resource"]: step["required"]})
		story_deliver.text = "DELIVER " + needed.to_upper()
		if status.is_empty() and int(sector.cargo.get(step["resource"], 0)) < int(step["required"]):
			status = "Need %s in your active ship's cargo." % needed
	story_deliver.disabled = not status.is_empty() or pending
	story_skip.visible = Story.can_skip(story)
	story_skip.text = "CONFIRM SKIP / PAY REMAINING REWARDS" if story_skip_chapter == chapter else "SKIP " + str(Story.CHAPTERS[chapter]["label"]).to_upper()
	story_skip.disabled = not blocker.is_empty() or pending
	contract_status.text = status.replace("to repair.", "to manage quests.").replace("Repairs available", "Quest actions available")
	contract_status.visible = not status.is_empty()
	story_deliver.tooltip_text = contract_status.text


## A dark halo under HUD text, invisible on space and keeping pearl text
## readable where it crosses the bright station.
func halo(face: Font, point: Vector2, text: String, width: float, size_px: int) -> void:
	draw_string_outline(face, point, text, HORIZONTAL_ALIGNMENT_LEFT, width, size_px, maxi(3, size_px / 5), tone(HALO))


func text_at(point: Vector2, text: String, size_px: int = 16, color: Color = INK, width: float = -1.0) -> void:
	# Fit long contact names and rebound keys without drawing outside their card.
	if width > 0:
		size_px = fit_pixels(text, size_px, width)
	halo(font, point, text, width, size_px)
	draw_string(font, point, text, HORIZONTAL_ALIGNMENT_LEFT, width, size_px, tone(color))


## Right-aligned tabular figures ending at `right`.
func value_at(right: Vector2, text: String, size_px: int, color: Color) -> void:
	var width := digits.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	halo(digits, right - Vector2(width, 0), text, -1, size_px)
	draw_string(digits, right - Vector2(width, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, tone(color))


static func fit_pixels(text: String, pixels: int, width: float) -> int:
	# Largest size down to 12 px that fits; measured again only for new text or bounds.
	var entry: Array = fitted.get(text, NO_FIT)
	if not entry.is_empty() and entry[0] == pixels and entry[1] == width:
		return entry[2]
	var result := pixels
	while result > 12 and StationUi.FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, result).x > width:
		result -= 1
	if fitted.size() >= 256:
		fitted.clear()
	fitted[text] = [pixels, width, result]
	return result


func bound(template: String, first: String, second: String = "") -> String:
	# Each template names the same actions wherever it is used.
	if phrases_revision != GameSettings.binding_revision:
		phrases.clear()
		phrases_revision = GameSettings.binding_revision
	var text: String = phrases.get(template, "")
	if text.is_empty():
		text = template % GameSettings.binding_text(first) if second.is_empty() else template % [GameSettings.binding_text(first), GameSettings.binding_text(second)]
		phrases[template] = text
	return text


## A glass plate behind a panel; `glow` brightens its accent edge (0.5 at rest).
func panel(rect: Rect2, accent: Color = AMBER, glow: float = 0.5) -> void:
	plates.add(layout.to_screen(rect), accent, glow, fade)


func card_title(rect: Rect2, title: String, accent: Color = AMBER, glow: float = 0.5) -> void:
	panel(rect, accent, glow)
	title_at(rect.position + Vector2(18, 28), title, 16, INK, rect.size.x - 36)
	divider(rect, 40.0, accent)


## A localized dark backing behind an open instrument: no frame, just enough
## shade to keep pearl text legible over a bright hull. Works on any canvas.
static func backing(canvas: CanvasItem, rect: Rect2, strength: float = 0.62) -> void:
	if soft == null or strength <= 0.01:
		return
	canvas.draw_texture_rect(soft, rect, false, Color(0.008, 0.016, 0.024, strength))


## Shield outline, the same glyph wherever shield is shown.
static func shield_glyph(canvas: CanvasItem, at: Vector2, radius: float, color: Color, width: float = 1.6) -> void:
	var points := PackedVector2Array()
	for point: Vector2 in SHIELD_GLYPH:
		points.append(at + point * radius)
	canvas.draw_polyline(points, color, width, true)


## Hull: an isometric hexagonal cell, the same glyph wherever hull is shown.
static func hull_glyph(canvas: CanvasItem, at: Vector2, radius: float, color: Color, width: float = 1.6) -> void:
	var points := PackedVector2Array()
	for index in 7:
		points.append(at + Vector2.from_angle(-PI * 0.5 + index * TAU / 6.0) * radius)
	canvas.draw_polyline(points, color, width, true)
	for index: int in [1, 3, 5]:
		canvas.draw_line(at, at + Vector2.from_angle(-PI * 0.5 + index * TAU / 6.0) * radius, color, width * 0.8, true)


## Boost: two forward chevrons.
static func boost_glyph(canvas: CanvasItem, at: Vector2, radius: float, color: Color, width: float = 1.8) -> void:
	for offset: float in [-0.45, 0.35]:
		var tip := at + Vector2(offset * radius + radius * 0.4, 0)
		canvas.draw_polyline(PackedVector2Array([tip + Vector2(-0.55, -0.8) * radius, tip, tip + Vector2(-0.55, 0.8) * radius]), color, width, true)


## A segmented sweep along a ring: dim track, fading damage ghost, then the
## live fill with a lit leading tick. `arc.x` is the start angle and `arc.y`
## the signed span; the fill grows from the start.
func sweep(center: Vector2, radius: float, arc: Vector2, filled: float, ghost: float, color: Color, width: float, flash: float = 0.0) -> void:
	# At dial scale a cell's chord differs from its arc by less than 0.1 px.
	# Submit one line list per layer instead of three draw calls per cell.
	var track := PackedVector2Array()
	var trail := PackedVector2Array()
	var fill := PackedVector2Array()
	var cells := maxi(4, int(absf(arc.y) / (PI / 40.0)))
	var gap := 0.012 * signf(arc.y)
	for index in cells:
		var start := arc.x + arc.y * index / cells
		var end := start + arc.y / cells - gap
		var a := center + Vector2.from_angle(start) * radius
		var b := center + Vector2.from_angle(end) * radius
		track.append(a)
		track.append(b)
		if ghost > filled and ghost * cells > index:
			trail.append(a)
			trail.append(a.lerp(b, minf(ghost * cells - index, 1.0)))
		if filled * cells > index:
			fill.append(a)
			fill.append(a.lerp(b, minf(filled * cells - index, 1.0)))
	draw_multiline(track, tone(Color(LINE, 0.6)), width, true)
	if not trail.is_empty():
		draw_multiline(trail, tone(Color(1.0, 0.93, 0.85, 0.5)), width, true)
	if not fill.is_empty():
		draw_multiline(fill, tone(color.lerp(Color.WHITE, flash * 0.5)), width, true)
	if filled > 0.0:
		var tip := Vector2.from_angle(arc.x + arc.y * filled)
		draw_line(center + tip * (radius - width * 0.5 - 2.0), center + tip * (radius + width * 0.5 + 2.0), tone(Color(color.lerp(Color.WHITE, 0.6), 0.95)), 2.0, true)


## An open mission header: amber insignia, tracked title and a fine underline
## that ends in an angled cut. No plate; a soft backing keeps it legible.
func insignia_title(rect: Rect2, title: String, accent: Color = AMBER, right_text: String = "", right_color: Color = INK) -> void:
	backing(self, rect.grow_individual(18, 10, 30, 14), 0.72 * fade)
	var at := rect.position + Vector2(14, 20)
	var wing := PackedVector2Array([at + Vector2(-12, -8), at + Vector2(0, -2), at + Vector2(12, -8), at + Vector2(8, 2), at + Vector2(0, 8), at + Vector2(-8, 2)])
	draw_colored_polygon(wing, tone(Color(accent, 0.9)))
	draw_polyline(PackedVector2Array([at + Vector2(-4, 1), at + Vector2(0, 4), at + Vector2(4, 1)]), tone(DAMAGE_OUTLINE), 1.5, true)
	var right_width := 0.0
	if not right_text.is_empty():
		right_width = digits.get_string_size(right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 12
		value_at(Vector2(rect.end.x - 6, rect.position.y + 27), right_text, 17, right_color)
	draw_line(rect.position + Vector2(36, 12), rect.position + Vector2(31, 32), tone(Color(accent, 0.8)), 1.5, true)
	title_at(rect.position + Vector2(42, 27), title, 16, INK, rect.size.x - 48 - right_width)
	draw_line(rect.position + Vector2(31, 36), Vector2(rect.end.x - 10, rect.position.y + 36), tone(Color(MUTED, 0.55)), 1.0)
	draw_line(Vector2(rect.end.x - 10, rect.position.y + 36), Vector2(rect.end.x, rect.position.y + 30), tone(Color(MUTED, 0.55)), 1.0, true)


## Header hairline shared by every card. The plate's spine carries the accent;
## a faint accent lead keeps the card's state legible on the rule itself.
func divider(rect: Rect2, y: float, accent: Color = AMBER) -> void:
	draw_line(rect.position + Vector2(18, y), Vector2(rect.end.x - 18, rect.position.y + y), tone(Color(LINE, 0.9)))
	draw_line(rect.position + Vector2(18, y), rect.position + Vector2(34, y), tone(Color(accent, 0.7)), 1.0)


## A card or instrument title in tracked bold capitals, fitted to `width`.
func title_at(point: Vector2, text: String, size_px: int, color: Color = INK, width: float = -1.0) -> void:
	if width > 0:
		size_px = fit_font(title_font, text, size_px, width)
	halo(title_font, point, text, width, size_px)
	draw_string(title_font, point, text, HORIZONTAL_ALIGNMENT_LEFT, width, size_px, tone(color))


## A quiet instrument label in small tracked capitals.
func label_at(point: Vector2, text: String, size_px: int = 12, color: Color = MUTED, width: float = -1.0) -> float:
	if width > 0:
		size_px = fit_font(label_font, text, size_px, width)
	halo(label_font, point, text, width, size_px)
	draw_string(label_font, point, text, HORIZONTAL_ALIGNMENT_LEFT, width, size_px, tone(color))
	return label_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x


static func fit_font(face: Font, text: String, pixels: int, width: float) -> int:
	while pixels > 10 and face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		pixels -= 1
	return pixels


static func percent(value: float, maximum: float) -> String:
	if maximum <= 0.0:
		return "0%"
	var share := clampf(value / maximum, 0.0, 1.0)
	# Never round a surviving hull to zero or a damaged one up to full.
	if share > 0.0 and share < 0.01:
		return "<1%"
	return "%d%%" % (floori(share * 100.0) if share < 1.0 else 100)


static func number(value: float) -> String:
	var digits := str(ceili(value))
	var offset := digits.length() - 3
	while offset > 0:
		digits = digits.insert(offset, ",")
		offset -= 3
	return digits


## Keep the editor and saved placements on their original coordinate system.
func compact_panel(id: String) -> bool:
	return size.y < 740 and is_instance_valid(layout) and not layout.editing and not layout.placed(id)


## Keep the gauges near the dock on wide canvases. Leave space for the
## full quickslot row and Speed, even when the starter bar is packed.
func wide_inset(id: String) -> float:
	if is_instance_valid(layout) and not layout.editing and not layout.placed(id) and not layout.placed("ammo") and not layout.placed("speed"):
		return maxf(0.0, floorf((size.x - 1760.0) * 0.5))
	return 0.0


## The ship dial sits in the lower-left corner, its figures to the right.
func ship_rect() -> Rect2:
	var compact := compact_panel("ship")
	var dimensions := compact_dial() if compact else DIAL
	# The short layout keeps a hint row below the dial.
	var bottom := COMPACT_MARGIN if compact else DIAL_MARGIN
	return Rect2(DIAL_MARGIN + wide_inset("ship"), size.y - bottom - dimensions.y, dimensions.x, dimensions.y)


## The short-canvas dial is as tall as the room below the aim lane allows:
## 112 units at 960 x 600, about 160 at the 130% HUD step on 1080p.
func compact_dial() -> Vector2:
	var height := clampf(floorf(size.y * 0.5 - 188.0), DIAL_COMPACT.y, 170.0)
	return Vector2(DIAL_COMPACT.x + height - DIAL_COMPACT.y, height)


## The docked target readout mirrors the dial in the lower-right corner.
func target_slot() -> Rect2:
	var compact := compact_panel("target")
	var dimensions := READOUT_COMPACT if compact else READOUT
	# The short layout keeps the speed row below the readout.
	var bottom := COMPACT_MARGIN if compact else DIAL_MARGIN
	return Rect2(size.x - DIAL_MARGIN - dimensions.x - wide_inset("target"), size.y - bottom - dimensions.y, dimensions.x, dimensions.y)


func target_rect() -> Rect2:
	var rect := target_slot()
	# Keep the next lock prompt beside the quickslots. The station actions
	# stay above the full slot so they never jump when the lock changes.
	if combat_focus() and not is_instance_valid(sector.target) and not layout.placed("target"):
		rect.position.y = rect.end.y - TARGET_PROMPT_HEIGHT
		rect.size.y = TARGET_PROMPT_HEIGHT
	return rect


## Whether the target readout follows the locked ship on a leader instead of
## docking in the corner. A saved placement always keeps the docked readout;
## a hidden readout leaves only the lock caption and its small bars.
func target_attached() -> bool:
	var target := sector.target
	if layout.editing or layout.placed("target") or not is_instance_valid(target) or not target.alive or lock_at_edge:
		return false
	return layout.shown("target") or not layout.entries.has("target")


func combat_focus() -> bool:
	return combat_remaining > 0.0 and not layout.editing


func fold_objectives() -> bool:
	return combat_focus() and not layout.entries.has("objectives") and not layout.placed("context")


func objectives_rect() -> Rect2:
	if fold_objectives():
		return Rect2(SIDE_MARGIN, TOP_MARGIN, 280, 38)
	var shared := sector.session.active
	var rows := sector.active_contracts.size() if shared else 0
	var story := story_height()
	if story > 0.0:
		return Rect2(SIDE_MARGIN, TOP_MARGIN, 280, 48 + story + (rows * 34 if rows > 0 else 14))
	return Rect2(SIDE_MARGIN, TOP_MARGIN, 280, 48 + rows * 34 if rows > 0 else 110)


# Height of the flight card's story section, or zero without a current step.
func story_height() -> float:
	if tracking_side():
		return 126.0
	var story := sector.story_state()
	if story.is_empty() or Story.complete(story):
		return 0.0
	update_story_card(story, sector.map_id)
	return 58.0 + story_hint_height


func update_story_card(story: Dictionary, map: int) -> void:
	var key := Vector3i(int(story["step"]), map, GameSettings.binding_revision)
	if key == story_card_key:
		return
	story_card_key = key
	var step := Story.current(story)
	story_route = ""
	story_gate = -1
	story_hint = Story.hint(step, map)
	if step.has("map") and step["map"] != map:
		var destination: int = step["map"]
		var site := "%s (%s)" % [step.get("site", step.get("kind", step["title"])), SectorMaps.code(destination)]
		story_gate = SectorMaps.first_hop(map, destination)
		if story_gate < 0:
			story_route = "No route / " + site
			story_hint = "No gate route from this sector."
		else:
			story_route = "Gate to %s / %s" % [SectorMaps.code(story_gate), site]
	story_hint_height = font.get_multiline_string_size(story_hint, HORIZONTAL_ALIGNMENT_LEFT, 244, 14).y


func story_card_objective(story: Dictionary, map: int, scan_seconds: float) -> String:
	# Compact transmissions can draw without measuring the full card first.
	update_story_card(story, map)
	return Story.objective(story, scan_seconds) if story_route.is_empty() else story_route


func tracking_side() -> bool:
	return is_instance_valid(sector.story_sites) and sector.story_sites.side.job >= 0


func draw_story(rect: Rect2) -> void:
	if tracking_side():
		var side := sector.story_sites.side
		var total := int(SideQuests.LENGTH[side.job])
		value_at(rect.position + Vector2(262, 28), "%02d / %02d" % [side.step, total], 15, SideQuests.TINT)
		draw_rect(Rect2(rect.position + Vector2(18, 39), Vector2(244.0 * side.step / total, 2)), tone(SideQuests.TINT))
		text_at(rect.position + Vector2(18, 66), str(SideQuests.JOBS[side.job].title).to_upper(), 18, SideQuests.TINT, 244)
		text_at(rect.position + Vector2(18, 90), side.objective, 15, INK, 244)
		paragraph(rect.position + Vector2(18, 112), side.hint, 244, 14, INK)
		return
	var story := sector.story_state()
	var step := Story.current(story)
	var chapter := Story.chapter(int(story["step"]))
	var start := Story.chapter_start(chapter)
	var current := int(story["step"]) - start + 1
	var count := Story.chapter_end(chapter) - start
	value_at(rect.position + Vector2(262, 28), "%02d / %02d" % [current, count], 15, GOLD)
	var reveal_step := objective_reveal()
	draw_rect(Rect2(rect.position + Vector2(18, 39), Vector2(244.0 * (current - 1 + reveal_step) / count, 2)), tone(GOLD))
	text_at(rect.position + Vector2(18, 66), str(step["title"]).to_upper(), 20, INK, 244)
	text_at(rect.position + Vector2(18, 90), story_card_objective(story, sector.map_id, sector.story_sites.scan_seconds), 15, INK, 244)
	var hint_at := rect.position + Vector2(18, 112)
	draw_multiline_string_outline(font, hint_at, story_hint, HORIZONTAL_ALIGNMENT_LEFT, 244, 14, -1, 3, tone(HALO))
	paragraph(hint_at, story_hint, 244, 14, INK)


func paragraph(point: Vector2, content: String, width: float, pixels: int = 16, color: Color = INK) -> Vector2:
	var dimensions := font.get_multiline_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, width, pixels)
	draw_multiline_string(font, point, content, HORIZONTAL_ALIGNMENT_LEFT, width, pixels, -1, tone(color))
	return dimensions


## Captions, key caps and notices: translucent graphite with a chamfered corner.
static func panel_style() -> StyleBoxFlat:
	var style := StationUi.chamfer(Color(0.027, 0.042, 0.054, 0.86), Color(0.24, 0.30, 0.33, 0.85), 0, 6)
	style.set_border_width_all(1)
	return style


## A labelled, segmented bar with tabular value, damage ghost and hit flash.
## `state` animates the fill; without one the bar shows the raw value.
func meter(point: Vector2, title: String, value: float, maximum: float, color: Color, state: HudMeter = null, compact := false) -> void:
	var flash := state.flash / HudMeter.FLASH_TIME if state != null else 0.0
	var lit := color.lerp(Color.WHITE, flash * 0.6)
	var filled := state.shown if state != null else HudMeter.fraction(value, maximum)
	var ghost := state.ghost if state != null else filled
	var bar: Rect2
	if compact:
		# Short cards keep the share as the main figure and the exact value beside the bar.
		label_at(point, title, 12, LABEL)
		var share := percent(value, maximum)
		# Boost is already a 0-100 figure; show it once.
		if maximum != 100.0 or title != "BOOST":
			value_at(point + Vector2(206, 0), number(value), 13, Color(INK, 0.78))
		value_at(point + Vector2(250, 0), share if title != "BOOST" else str(ceili(value)), 16, lit)
		bar = Rect2(point + Vector2(56, -8), Vector2(96, 6))
	else:
		# The share reads at a glance; the exact value stays beside its label.
		label_at(point, title, 13, LABEL)
		value_at(point + Vector2(118, 0), number(value), 15, Color(INK, 0.78))
		value_at(point + Vector2(250, 2), percent(value, maximum), 24, lit)
		bar = Rect2(point + Vector2(0, 8), Vector2(250, 7))
	segments(bar, filled, ghost, color, flash)
	if state != null and state.broken > 0.0:
		# An emptied bar flares once across its length.
		var burst := state.broken / HudMeter.BREAK_TIME
		draw_rect(bar.grow(2), tone(Color(color, burst * 0.5)), false, 1.5)


## Segmented bar: dim track, fading damage ghost, then the live fill with a lit leading edge.
func segments(bar: Rect2, filled: float, ghost: float, color: Color, flash: float = 0.0) -> void:
	var step := bar.size.x / SEGMENTS
	var gap := 1.0 if step < 14 else 2.0
	for index in SEGMENTS:
		var start := index * step
		var cell := Rect2(bar.position + Vector2(start, 0), Vector2(step - gap, bar.size.y))
		var low := start / bar.size.x
		var high := (start + step - gap) / bar.size.x
		draw_rect(cell, tone(Color(LINE, 0.75)))
		if ghost > low:
			var ghost_cell := cell
			ghost_cell.size.x *= clampf((ghost - low) / (high - low), 0.0, 1.0)
			draw_rect(ghost_cell, tone(Color(1.0, 0.93, 0.85, 0.55)))
		if filled > low:
			var fill := cell
			fill.size.x *= clampf((filled - low) / (high - low), 0.0, 1.0)
			draw_rect(fill, tone(color.lerp(Color.WHITE, flash * 0.5)))
	if filled > 0.0:
		var tip := bar.position + Vector2(bar.size.x * filled, 0)
		draw_rect(Rect2(tip - Vector2(1, 2), Vector2(2, bar.size.y + 4)), tone(Color(color.lerp(Color.WHITE, 0.6), 0.9)))


func draw_objectives() -> void:
	var rect := objectives_rect()
	if fold_objectives():
		var state := sector.story_state()
		if tracking_side():
			insignia_title(Rect2(rect.position + Vector2(0, -4), Vector2(rect.size.x, 40)), sector.story_sites.side.objective, SideQuests.TINT)
		elif not state.is_empty() and not Story.complete(state):
			var objective := story_card_objective(state, sector.map_id, sector.story_sites.scan_seconds)
			# The folded mission keeps only its insignia and the current objective.
			insignia_title(Rect2(rect.position + Vector2(0, -4), Vector2(rect.size.x, 40)), objective, GOLD)
		elif sector.target is Alien:
			# Only show the hunt affected by this engagement.
			var kind := (sector.target as Alien).kind.to_lower()
			if sector.active_contracts.has(kind):
				var contract: Dictionary = sector.active_contracts[kind]
				insignia_title(Rect2(rect.position + Vector2(0, -4), Vector2(rect.size.x, 40)), kind.to_upper() + " HUNT", AMBER, "%d / %d" % [contract.progress, contract.required])
		return
	var story := story_height()
	insignia_title(Rect2(rect.position + Vector2(0, -4), Vector2(rect.size.x, 40)), "OPERATIONS" if story > 0.0 else ("HUNTING CONTRACTS" if sector.session.active else "OBJECTIVE"))
	backing(self, rect.grow_individual(20, -36, 28, 16), 0.8 * fade)
	if story > 0.0:
		draw_story(rect)
		if sector.active_contracts.is_empty():
			return
	if sector.session.active and not sector.active_contracts.is_empty():
		var row := rect.position + Vector2(18, 66 + story)
		if story > 0.0:
			draw_line(Vector2(rect.position.x + 18, row.y - 23), Vector2(rect.end.x - 18, row.y - 23), tone(LINE))
		for kind: String in HuntingContracts.OFFERS:
			if not sector.active_contracts.has(kind):
				continue
			var contract: Dictionary = sector.active_contracts[kind]
			text_at(row, kind.capitalize(), 18)
			var pending := HuntingContracts.ready(contract)
			var progress := "%d / %d" % [contract["progress"], contract["required"]]
			if pending:
				progress = "REWARD PENDING"
			var pixels := 13 if pending else 18
			if pending:
				var width := font.get_string_size(progress, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
				text_at(Vector2(rect.end.x - 18 - width, row.y), progress, pixels, AMBER)
			else:
				value_at(Vector2(rect.end.x - 18, row.y), progress, pixels, INK)
				var share := HudMeter.fraction(contract["progress"], contract["required"])
				draw_rect(Rect2(row + Vector2(84, -5), Vector2(rect.size.x - 200, 3)), tone(Color(LINE, 0.8)))
				draw_rect(Rect2(row + Vector2(84, -5), Vector2((rect.size.x - 200) * share, 3)), tone(AMBER))
			row.y += 34
			if row.y < rect.end.y:
				draw_line(Vector2(rect.position.x + 18, row.y - 23), Vector2(rect.end.x - 18, row.y - 23), tone(LINE))
	else:
		var objective := "No active hunts. Choose contracts at Outpost 01 [C]."
		if not sector.session.active:
			match sector.objective_stage:
				0: objective = bound("Leave the outpost. %s to fly forward.", "forward")
				1: objective = bound("Find an alien. %s or %s to select.", "cycle_target", "select_target")
				2: objective = bound("%s to fire. Keep the alien ahead and in range.", "fire")
				3: objective = bound("Return to Outpost 01. Slow down and press %s to repair.", "repair")
				_: objective = "Encounter complete. Hunt another alien."
		paragraph(rect.position + Vector2(18, 64), objective, rect.size.x - 36)


func refresh_control_hints(pixels: int) -> void:
	var story := sector.story_state()
	var step := int(story.get("step", Story.STEPS.size()))
	var state := Vector3i(GameSettings.binding_revision, step, pixels)
	if state == control_hints_state:
		return
	control_hints_state = state
	control_hints.clear()
	for entry: Array in CONTROL_HINTS:
		if entry[0] in ["cycle_target", "fire"] and step < Story.index("first_contact"):
			continue
		if entry[0] == "cruise" and step < Story.chapter_start(2):
			continue
		var key := GameSettings.binding_text(entry[0])
		control_hints.append([key, font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x + 14, entry[1], font.get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x])


func draw_controls() -> void:
	var rect := layout.default_rect("controls")
	var point := rect.position + Vector2(0, 18)
	var pixels := 14 if size.x < 1200 else 16
	refresh_control_hints(pixels)
	var spacing := 20.0
	var trim := 0
	if compact_panel("controls"):
		var content := 0.0
		for hint: Array in control_hints:
			content += hint[1] + 8 + hint[3]
		var intervals := control_hints.size() - 1
		# Keep the font size even beside a wrapped dock. Trim keycap
		# margins before dropping whole hints from the end of the row.
		if content + 6 * intervals > rect.size.x:
			trim = 4
			content -= 3 * trim * control_hints.size()
		spacing = clampf(floorf((rect.size.x - content) / intervals), 6, 20)
	var gap := 8 - trim
	for hint: Array in control_hints:
		var key_width: float = hint[1] - 2 * trim
		if point.x + key_width + gap + hint[3] > rect.end.x:
			break
		draw_style_box(background, Rect2(point - Vector2(0, 18), Vector2(key_width, 26)))
		draw_line(point + Vector2(3, 7), point + Vector2(key_width - 3, 7), tone(Color(MUTED, 0.45)))
		text_at(point + Vector2(7 - trim, 0), hint[0], pixels)
		point.x += key_width + gap
		text_at(point, hint[2], pixels, MUTED)
		point.x += hint[3] + spacing


func show_toast() -> bool:
	# The notice and the rack snapshot can arrive in either order. Match the
	# quickslot whenever the server confirms completion or cancellation.
	if sector.toast == RocketWeapons.LOADING_NOTICE:
		return sector.toast_time > 0.0 and sector.player.rockets.loading
	# Suppress only the redundant launch acknowledgement. A steering reminder,
	# station reply, error or appended navigation hint must always get through.
	var transmitting := is_instance_valid(sector.story_sites) and sector.story_sites.comm_time > 0.0
	return sector.toast_time > 0.0 and not (sector.toast == FlightSession.LAUNCH_CONFIRMATION and transmitting)


func opening_briefing() -> bool:
	var sites := sector.story_sites
	return is_instance_valid(sites) and sites.seen_step == 0 and sites.comm_time > 0.0


## On small displays a full transcript below Operations reaches the ship
## meters. Share the left column and keep the current objective in its header.
func compact_transmission() -> bool:
	return (size.x < 1260 or size.y < 800) and not layout.editing and not layout.placed("context") \
		and not layout.placed("objectives") and layout.shown("context") and not opening_briefing() \
		and is_instance_valid(sector.story_sites) and sector.story_sites.comm_time > 0.0


func context_width() -> float:
	# Keep saved panel placements and longer, multi-speaker briefings at their original width.
	if layout.placed("context") or layout.editing or (is_instance_valid(sector.story_sites) and sector.story_sites.comm_time > 0.0 and not opening_briefing() and not compact_transmission()):
		return minf(440, size.x - 2 * SIDE_MARGIN - 322)
	return objectives_rect().size.x


## Only the nearby, available gate gets a key prompt. The selected gate's
## guidance card can take over if the pilot hides context notifications.
func gate_prompt(destination: int, compact := false) -> String:
	if not sector.session.transit_ready():
		return ""
	if sector.player.position.distance_to(SectorMaps.gate_position(sector.map_id, destination)) > SectorMaps.JUMP_RADIUS:
		return ""
	var in_arena := GalaxyGates.is_arena(sector.map_id)
	var run := sector.session.combat.gate_summary
	if in_arena and run.get("phase", "") == "fighting":
		return "EXIT SEALED" if compact else "ARENA EXIT SEALED / CLEAR THE WAVE TO LEAVE"
	var arena := GalaxyGates.for_map(destination)
	if not arena.is_empty() and (not run.get("open", false) or run.get("lives", 0) <= 0):
		return ""
	if compact:
		return GameSettings.binding_text("jump_gate") + " / JUMP"
	var place: String = "THE " + GalaxyGates.info(arena)["arena"].to_upper() if not arena.is_empty() else SectorMaps.code(destination)
	return "%s / JUMP TO %s%s" % [GameSettings.binding_text("jump_gate"), place, "" if in_arena else " / GATE PROTECTED"]


func notice_origin(point: Vector2, extent: Vector2) -> Vector2:
	# Keep the transmission with Operations. Move ordinary notices together
	# into the opposite column if the stack would reach the ship instruments.
	if layout.editing or layout.placed("context") or not layout.shown("ship") \
			or not Rect2(point, extent).grow(8).intersects(layout.rect_for("ship")):
		return point
	var top := layout.rect_for("radar").end.y + 12 if layout.shown("radar") else TOP_MARGIN
	if navigation.autopilot_status.visible:
		top = maxf(top, navigation.autopilot_status.get_rect().end.y + 8)
	return Vector2(size.x - SIDE_MARGIN - extent.x, minf(top, size.y - extent.y - 8))


func draw_compact_transmission(width: float) -> Rect2:
	var lines: Array = sector.story_sites.comm_lines
	var story := sector.story_state()
	var mission := layout.shown("objectives") and (tracking_side() or (not story.is_empty() and not Story.complete(story)))
	var header := 58.0 if mission else 28.0
	var text_width := width - 24
	var heights: Array[float] = []
	var pixels := 15
	var total := 0.0
	while pixels >= 12:
		heights.clear()
		total = header
		for line: Array in lines:
			var height := 42 + font.get_multiline_string_size(line[1], HORIZONTAL_ALIGNMENT_LEFT, text_width, pixels).y
			heights.append(height)
			total += height
		if TOP_MARGIN + total <= ship_rect().position.y - 8 or pixels == 12:
			break
		pixels -= 1
	var rect := Rect2(SIDE_MARGIN, TOP_MARGIN, width, total)
	panel(rect, CYAN)
	var origin := rect.position + Vector2(12, 0)
	if mission:
		var side := sector.story_sites.side
		var title: String = SideQuests.JOBS[side.job].title if tracking_side() else Story.current(story).title
		text_at(origin + Vector2(0, 20), title.to_upper(), 17, AMBER, text_width)
		text_at(origin + Vector2(0, 40), side.objective if tracking_side() else story_card_objective(story, sector.map_id, sector.story_sites.scan_seconds), 15, INK, text_width)
		draw_line(origin + Vector2(0, 49), origin + Vector2(text_width, 49), tone(LINE))
	else:
		text_at(origin + Vector2(0, 19), "INCOMING TRANSMISSION", 13, CYAN)
	origin.y += header
	for index in lines.size():
		var contact: String = lines[index][0]
		draw_texture_rect(StorySites.portrait(contact), Rect2(origin, Vector2(28, 28)), false)
		text_at(origin + Vector2(36, 18), Story.CONTACTS[contact]["name"].to_upper(), 13, CYAN, text_width - 36)
		paragraph(origin + Vector2(0, 42), lines[index][1], text_width, pixels, INK)
		origin.y += heights[index]
	return rect


func draw_context() -> void:
	if not layout.begin_draw(self, "context"):
		return
	var point := Vector2(SIDE_MARGIN, objectives_rect().end.y + 12)
	var width := context_width()
	if compact_transmission():
		var card := draw_compact_transmission(width)
		marker_labels.append(layout.to_screen(card))
		point.y = card.end.y + 8
	elif is_instance_valid(sector.story_sites) and sector.story_sites.comm_time > 0.0:
		# Contact transmissions stay on screen independently of ordinary notices.
		# Each speaker's line sits beside their portrait.
		var lines: Array = sector.story_sites.comm_lines
		var text_x := 12.0 + PORTRAIT + 12.0
		var text_width := width - text_x - 12.0
		var heights: Array[float] = []
		var total := 32.0
		for line: Array in lines:
			var height := maxf(PORTRAIT, 22.0 + font.get_multiline_string_size(line[1], HORIZONTAL_ALIGNMENT_LEFT, text_width, 15).y)
			heights.append(height)
			total += height + 10.0
		var comm_rect := Rect2(point, Vector2(width, total))
		panel(comm_rect, CYAN)
		text_at(point + Vector2(12, 18), "INCOMING TRANSMISSION", 12, CYAN)
		var row := point.y + 30.0
		for index in lines.size():
			var contact: String = lines[index][0]
			var frame := Rect2(point.x + 12, row, PORTRAIT, PORTRAIT)
			draw_texture_rect(StorySites.portrait(contact), frame, false)
			draw_rect(frame, Color(CYAN, 0.75), false, 1.0)
			text_at(Vector2(point.x + text_x, row + 12), Story.CONTACTS[contact]["name"].to_upper(), 12, CYAN, text_width)
			paragraph(Vector2(point.x + text_x, row + 32), lines[index][1], text_width, 15, INK)
			row += heights[index] + 10.0
		marker_labels.append(layout.to_screen(comm_rect))
		point.y = comm_rect.end.y + 8
	var messages: Array[String] = []
	# A stable id per notice keeps its animation while its text changes, such as
	# the wave countdown or a changing connection status.
	var ids: Array[String] = []

	if not navigation.survey_notice.is_empty():
		messages.append(navigation.survey_notice)
		ids.append("survey")
	for destination: int in SectorMaps.links(sector.map_id, sector.open_rift):
		var prompt := gate_prompt(destination)
		if not prompt.is_empty():
			messages.append(prompt)
			ids.append("jump%d" % destination)
	var run := gate_status()
	if not run.is_empty():
		messages.append(run)
		ids.append("gate_run")
	if CargoResources.units(sector.cargo) >= sector.cargo_capacity:
		messages.append("CARGO FULL / SELL AT OUTPOST 01 [B]")
		ids.append("cargo_full")
	if show_toast():
		messages.append(sector.toast)
		ids.append("toast")
		# Each toast is a new notification: a restarted timer or new text replays the entrance.
		if sector.toast_time > toast_seen + 0.05 or sector.toast != toast_text:
			notice_since.erase("toast")
		toast_text = sector.toast
	toast_seen = sector.toast_time
	if sector.wingman != null and sector.wingman.notice_visible():
		messages.append(OfflineWingman.NOTICE)
		ids.append("wingman")
	if sector.client_only and not sector.session.active:
		messages.append("DISCONNECTED / " + sector.session.status)
		ids.append("disconnected")
	if layout.editing and messages.is_empty():
		messages.append("Notifications appear here.")
		ids.append("preview")
	var notice_heights: Array[float] = []
	var stack_height := 0.0
	for message in messages:
		var height := font.get_multiline_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, width - 28, 16).y + 16
		notice_heights.append(height)
		stack_height += height + 8
	if not messages.is_empty():
		point = notice_origin(point, Vector2(width, stack_height - 8))
	var context_fade := fade
	for index in messages.size():
		var message := messages[index]
		var id := ids[index]
		var rect := Rect2(point, Vector2(width, notice_heights[index]))
		# Enter from the nearer edge. Alerts keep a soft pulse.
		var age := notice_age(id)
		var settle := ease(age, 0.3)
		var alert: bool = ALERTS.has(id)
		var accent := RED if alert else AMBER
		fade = context_fade * settle
		var slide := 40.0 if point.x > size.x * 0.5 else -40.0
		var shown_rect := Rect2(rect.position + Vector2(slide * (1.0 - settle), 0), rect.size)
		var glow := 0.5 + (1.0 - age) * 1.2 + (0.25 + 0.25 * sin(clock * TAU) if alert else 0.0)
		panel(shown_rect, accent, glow)
		draw_rect(Rect2(shown_rect.position + Vector2(0, 6), Vector2(3, shown_rect.size.y - 12)), tone(accent))
		paragraph(shown_rect.position + Vector2(16, 20), message, width - 28, 16, INK if not alert else RED.lerp(INK, 0.35))
		marker_labels.append(layout.to_screen(shown_rect))
		point.y = rect.end.y + 8
	fade = context_fade
	layout.end_draw(self)


## Entrance progress (0 to 1) of a notice by its stable id. A notice that was
## absent for more than a moment slides in again when it returns.
func notice_age(id: String) -> float:
	var times: Vector2 = notice_since.get(id, Vector2(-1.0, -INF))
	if clock - times.y > NOTICE_GAP:
		times.x = clock
	times.y = clock
	if not notice_since.has(id) and notice_since.size() >= 32:
		notice_since.clear()
	notice_since[id] = times
	return clampf((clock - times.x) / NOTICE_SLIDE, 0.0, 1.0)


# Keep later lessons available under fire without covering the defense
# warning. Decide once after notices and instruments have claimed their space.
func combat_tutorial_rect() -> Rect2:
	if not combat_focus() or layout.placed("tutorial") or layout.placed("radar") \
			or not layout.shown("radar") or not layout.shown("guidance") or fold_flight_tips():
		return Rect2()
	var radar := navigation.radar_rect()
	var rect := Rect2(radar.end.x - 300, radar.end.y + 12, 300, 92)
	if navigation.autopilot_status.visible:
		rect.position.y = maxf(rect.position.y, navigation.autopilot_status.get_rect().end.y + 8)
	return Rect2() if rect.end.y > size.y or occupied(rect.grow(4)) else rect


func tutorial_rect() -> Rect2:
	if side_tutorial.has_area() and combat_focus() and not layout.placed("tutorial"):
		return side_tutorial
	var top := navigation.guidance_rect().end.y + 12 if layout.shown("guidance") else TOP_MARGIN
	if fold_flight_tips():
		return Rect2((size.x - 300) * 0.5, top, 300, 38)
	var rows := 3
	if not layout.editing and not layout.placed("tutorial") and is_instance_valid(sector.story_sites) and not sector.story_sites.tips.is_empty():
		rows = sector.story_sites.tips.size()
	return Rect2((size.x - 300) * 0.5, top, 300, (14 if compact_panel("tutorial") else 52) + rows * 26)


func fold_flight_tips() -> bool:
	# Only compress the opening movement lesson. Long custom bindings
	# and all later lessons retain their full instructions.
	return combat_focus() and not layout.entries.has("tutorial") and is_instance_valid(sector.story_sites) \
		and sector.story_sites.tips == Story.CONTROLS["comms_check"] and flight_hint_width > 0 and flight_hint_width <= 280


func defer_controls() -> bool:
	# A pilot already maneuvering under fire has demonstrated the first
	# controls. Leave the lesson available at rest and after disengagement.
	if fold_flight_tips() and sector.player.velocity.length_squared() > 0.25:
		return true
	# Operations already teaches steering and thrust while Vance speaks.
	return opening_briefing() and not fold_objectives() and layout.shown("objectives") and layout.shown("context") \
		and not layout.editing and not layout.entries.has("tutorial")


func draw_tutorial() -> void:
	side_tutorial = Rect2()
	var sites := sector.story_sites
	if defer_controls():
		return
	var live := is_instance_valid(sites) and not sites.tips.is_empty()
	if not live and not layout.editing:
		return
	# The editor previews the first step's rows when no pop-up is open.
	var tips: Array = sites.tips if live else Story.CONTROLS["comms_check"]
	if not is_same(tip_keys_lesson, tips) or tip_keys_revision != GameSettings.binding_revision:
		tip_keys_lesson = tips
		tip_keys_revision = GameSettings.binding_revision
		tip_keys.clear()
		for row: Array in tips:
			var labels: PackedStringArray = []
			for action: String in row[0]:
				labels.append(GameSettings.binding_text(action))
			var caption := " / ".join(labels)
			tip_keys.append([caption, font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 14])
		flight_hint_width = 0.0
		if tips == Story.CONTROLS["comms_check"]:
			for index in tips.size():
				var width := font.get_string_size(FLIGHT_VERBS[index], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
				tip_keys[index].append(width)
				flight_hint_width += tip_keys[index][1] + 6 + width
			flight_hint_width += 20
	side_tutorial = combat_tutorial_rect()
	if not layout.begin_draw(self, "tutorial"):
		return
	var rect := tutorial_rect()
	var folded := fold_flight_tips()
	var compact := side_tutorial.has_area() or compact_panel("tutorial")
	if folded:
		panel(rect, MUTED, 0.2)
	elif compact:
		panel(rect, CYAN)
	else:
		card_title(rect, "CONTROLS", CYAN)
	var point := rect.position + Vector2(18, 26 if compact else 64)
	if folded:
		point = rect.position + Vector2((rect.size.x - flight_hint_width) * 0.5, 24)
	for index in tips.size():
		var done: bool = live and sites.tips_used[index]
		var key_width: float = tip_keys[index][1]
		draw_style_box(background, Rect2(point - Vector2(0, 17), Vector2(key_width, 24)))
		text_at(point + Vector2(7, 0), tip_keys[index][0], 14, GREEN if done else INK)
		if folded:
			if done:
				draw_line(point + Vector2(4, 5), point + Vector2(key_width - 4, 5), GREEN, 2.0)
			point.x += key_width + 6
			text_at(point, FLIGHT_VERBS[index], 14, MUTED)
			point.x += tip_keys[index][2] + 10
			continue
		var label_x := key_width + 10
		text_at(point + Vector2(label_x, 0), tips[index][1], 14, GREEN if done else MUTED, rect.size.x - 36 - label_x - 20)
		if done:
			var mark := Vector2(rect.end.x - 30, point.y - 6)
			draw_polyline(PackedVector2Array([mark, mark + Vector2(4, 4), mark + Vector2(11, -5)]), GREEN, 2.0)
		point.y += 26
	layout.end_draw(self)
	marker_labels.append(layout.rect_for("tutorial"))


func draw_performance() -> void:
	if (sector.show_performance or layout.editing) and layout.begin_draw(self, "performance"):
		var rect := layout.default_rect("performance")
		draw_rect(rect, tone(Color(0.025, 0.045, 0.06, 0.8)))
		var fps := Engine.get_frames_per_second()
		var draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		text_at(rect.position + Vector2(6, 18), "%d FPS / %.1f ms / %d draws / %s" % [fps, 1000.0 / maxf(fps, 1), draws, ["AA OFF", "2x MSAA", "4x MSAA", "8x MSAA"][sector.settings.msaa_3d]], 14, MUTED, rect.size.x - 12)
		layout.end_draw(self)
		marker_labels.append(layout.rect_for("performance"))


func draw_station_actions() -> void:
	var player := sector.player
	var away := player.map_id != 0 or player.global_position.distance_to(Sector.STATION_POSITION) > Sector.REPAIR_RADIUS
	if not layout.editing and (not player.alive or (away and player.repair_seconds <= 0.0)):
		return
	# A working repair robot reports its status even before the tutorial
	# introduces the station shortcuts; an idle one waits for that step.
	if not layout.begin_draw(self, "station", away and player.robot_repairing and not layout.editing):
		return
	var rect := layout.default_rect("station")
	panel(rect, GREEN if player.robot_repairing else AMBER)
	if away and not layout.editing:
		text_at(rect.position + Vector2(12, 21), bound("%s  REPAIR ROBOT", "repair"), 16, AMBER)
		text_at(rect.position + Vector2(12, 43), "REPAIRING HULL" if player.robot_repairing else "Stay outside combat", 16, GREEN, 266)
		layout.end_draw(self)
		marker_labels.append(layout.rect_for("station"))
		return
	text_at(rect.position + Vector2(12, 21), "B  SHOP / CARGO     I  EQUIPMENT", 16, AMBER)
	var label := "%s / %s CR" % [bound("%s  REPAIR", "repair"), number(sector.repair_cost())]
	if player.velocity.length() > 8.0:
		label = "SLOW DOWN TO REPAIR"
	elif player.time_since_hit < 5.0:
		label = "REPAIR IN %d s" % ceili(5.0 - player.time_since_hit)
	text_at(rect.position + Vector2(12, 43), label, 16, GREEN, 266)
	if sector.session.active:
		text_at(rect.position + Vector2(12, 65), "C  HUNTING CONTRACTS", 16, AMBER)
	layout.end_draw(self)
	marker_labels.append(layout.rect_for("station"))


func _draw() -> void:
	plates.begin()
	draw_flight()
	plates.finish()


func draw_flight() -> void:
	marker_labels.clear()
	marker_symbols.clear()
	damage_labels.clear()
	lock_symbol = Rect2()
	update_contract_panel()
	if sector.preflight or (is_instance_valid(sector.main_menu) and sector.main_menu.visible) or not is_instance_valid(sector.player):
		return
	var player := sector.player
	combat_waypoint = navigation.destination()
	var attached := target_attached()
	for id: String in CARDS:
		if id == "guidance" and navigation.fold_guidance(combat_waypoint):
			continue
		if id == "target" and attached:
			continue
		if layout.shown(id):
			marker_labels.append(layout.rect_for(id))
	if ammo_bar.visible:
		marker_labels.append(ammo_bar.get_global_rect())
	if navigation.autopilot_status.visible:
		marker_labels.append(navigation.autopilot_status.get_rect().grow(3))
	draw_damage_vignette()
	if not compact_transmission() and layout.begin_draw(self, "objectives"):
		draw_objectives()
		layout.end_draw(self)
	draw_context()
	draw_gate_countdown()
	draw_performance()
	if netcode.visible:
		marker_labels.append(layout.rect_for("netcode"))
	if layout.begin_draw(self, "speed"):
		draw_speed()
		layout.end_draw(self)
		marker_labels.append(layout.rect_for("speed"))
	# A target locked before First Contact shows its card as feedback for that lock.
	var locked := is_instance_valid(sector.target) and not layout.editing
	if not attached and layout.begin_draw(self, "target", locked):
		draw_target_panel()
		layout.end_draw(self)
		if not layout.shown("target"):
			marker_labels.append(layout.rect_for("target"))
	draw_station_actions()
	if (not combat_focus() or layout.entries.has("controls")) and layout.begin_draw(self, "controls"):
		draw_controls()
		layout.end_draw(self)
	var center := size * 0.5
	reticle_bounds = Rect2()
	# Reserve the aim point before placing lock bars and captions, but paint
	# it over the contact diamonds and their center dots.
	var idle_dot := objective_step == 0 and not is_instance_valid(sector.target) and not layout.editing and not layout.entries.has("reticle")
	if layout.shown("reticle"):
		reticle_bounds = layout.transform_rect("reticle", Rect2(center, Vector2.ZERO).grow(2 if idle_dot else 16))
		marker_symbols.append(reticle_bounds)
		# Captions and the lock readout keep off the shield and hull arcs.
		if not idle_dot and core_alpha > 0.05:
			for arc: Rect2 in core_bounds(center):
				marker_symbols.append(arc)
	# The warning paints last, but contacts need its bounds before they draw.
	var remaining := boundary_remaining()
	if remaining != INF and layout.shown("radiation"):
		var warning := layout.transform_rect("radiation", boundary_rect(remaining))
		warning.position += reveal_offset(layout.rect_for("radiation"), reveal("radiation"))
		marker_labels.append(warning)
	draw_tutorial()
	cards_reserved = marker_labels.size()
	reserve_player_hull()
	combat_contact = primary_threat()
	# Reserve space for the locked contact ahead of scenery and loot labels.
	if is_instance_valid(sector.target) and sector.target is Alien:
		alien_marker(sector.target as Alien)
	draw_gate_parts()
	var story := sector.story_state()
	var site := sector.story_site()
	if tracking_side():
		sector.story_sites.side.markers(self)
	elif not site.is_empty():
		if site.get("align", false) and player.position.distance_to(Story.site_position(site)) <= site["radius"]:
			draw_objective_marker(ExpeditionSites.hub(sector.map_id), "AIM")
		else:
			draw_objective_marker(Story.site_position(site), str(site["site"]).to_upper())
	# Keep the distant gate label off the rendezvous. Restore navigation on
	# leaving the starting area, even if the pilot ignores the tutorial.
	var rendezvous := focus_rendezvous(site)
	tower_bounds = projected_tower() if sector.map_id == 0 and not rendezvous else Rect2()
	var destination_contact := navigation.destination()
	if is_instance_valid(sector.story_sites) and sector.story_sites.memory.visible and player.position.distance_to(sector.story_sites.memory.position) < 135.0:
		draw_objective_marker(sector.story_sites.memory.position, "MEMORY")
	elif navigation.survey_key.z in [1, 3] and navigation.survey_key.y == sector.map_id and not navigation.survey_notice.is_empty():
		draw_objective_marker(ExpeditionSites.point(sector.map_id, navigation.survey_key.z) + ExpeditionSites.ART_OFFSET, "AIM")
	elif str(destination_contact["key"]).begins_with("field"):
		marker(destination_contact["position"], str(destination_contact["name"]).to_upper(), destination_contact["color"], false)
	if not rendezvous:
		if sector.map_id == 0:
			marker(Sector.STATION_POSITION, "OUTPOST 01", GREEN, false)
		# Give the gate named in Operations a clear caption while it is in view.
		# Keep the usual edge and targeting behavior during combat.
		var route_gate := -1
		if tracking_side():
			route_gate = SectorMaps.first_hop(sector.map_id, SideQuests.destination(side_board.state()))
		elif layout.shown("objectives") and not is_instance_valid(sector.target) and not Story.current(story).is_empty():
			update_story_card(story, sector.map_id)
			route_gate = story_gate
		for destination: int in SectorMaps.links(sector.map_id, sector.open_rift):
			var gate := SectorMaps.gate_position(sector.map_id, destination)
			var guidance := destination == route_gate and not player.camera.is_position_behind(gate) and marker_bounds().has_point(project(gate))
			marker(gate, SectorMaps.gate_label(destination), SectorMaps.MAPS[destination]["color"], false, null, guidance)
	for alien_id: int in sector.aliens:
		var enemy := sector.aliens[alien_id]
		if enemy != sector.target and enemy.alive and enemy.visible:
			if rendezvous and player.position.distance_to(enemy.position) > float(enemy.tuning()["detection"]):
				continue
			alien_marker(enemy)
	if sector.session.active:
		for id: int in sector.session.ships:
			var ship := sector.session.ships[id]
			if ship != player and ship.alive and ship.map_id == sector.map_id and not ship.get_meta("docked", false):
				marker(ship.global_position, navigation.friend_label(id), CYAN, false, ship, false)
	if sector.wingman != null and sector.wingman.ship.visible:
		# Labelled as a bot wherever it appears; off screen, an edge arrow points to it.
		marker(sector.wingman.ship.global_position, OfflineWingman.LABEL, OfflineWingman.COLOR, false, sector.wingman.ship)
	# All projected hulls and brackets have claimed their space. Reserve
	# the warning before captions and damage numbers choose a position.
	var warning_visible := draw_defense_warning()
	if layout.begin_draw(self, "ship"):
		draw_ship_panel(warning_visible)
		layout.end_draw(self)
	# The flight core keeps its radius when the pilot enlarges the reticle,
	# but hides with it.
	if layout.shown("reticle") and not idle_dot:
		draw_flight_core(center)
	if layout.begin_draw(self, "reticle"):
		draw_reticle(center, idle_dot)
		layout.end_draw(self)
	# Reserve the lock and navigation first. Routine captions can take the
	# other side of a ship instead of pushing a confirmed hit out of view.
	draw_pending_captions(true)
	if not player.alive:
		draw_rescue(center)
	if sector.paused and not layout.editing:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.006, 0.012, 0.025, 0.88))
	if remaining != INF:
		draw_boundary_warning(remaining)


## Keep the center open on the hull. Only the outer tips light during automatic fire.
func draw_reticle(center: Vector2, idle_dot: bool) -> void:
	# Keep only the aim point while the rendezvous ring is the navigation cue.
	if idle_dot:
		draw_circle(center, 2.0, tone(AMBER))
		return
	var engaged := sector.auto_fire and is_instance_valid(sector.target) and sector.target.alive and sector.weapon_status.is_empty()
	var reach := 16.0 if engaged else 13.0
	for direction: Vector2 in CROSS:
		draw_line(center + direction * 4.0, center + direction * reach, tone(DAMAGE_OUTLINE), 4.0)
		draw_line(center + direction * 5.0, center + direction * 12.0, tone(Color.WHITE), 2.0)
		if engaged:
			draw_line(center + direction * 12.0, center + direction * 15.0, tone(AMBER), 2.0)
	draw_circle(center, 2.4, tone(DAMAGE_OUTLINE))
	draw_circle(center, 1.3, tone(Color.WHITE))


## Shield and hull arcs flanking the aim point, so the ship's state reads without
## looking away from the fight. Shield on the left, hull on the right, both filling
## upward, each marked with the same glyph as on the dial. They fade in during
## combat or damage and rest out of sight otherwise. When the ship dial is covered
## by another instrument, the arcs carry their percentages too.
func draw_flight_core(center: Vector2) -> void:
	var player := sector.player
	if core_alpha <= 0.01 or not player.alive:
		return
	var critical := player.hull <= player.max_hull * HULL_WARNING
	var flash := hit_flash / HudMeter.FLASH_TIME
	var figures := ship_obscured() or not layout.shown("ship")
	var areas := core_bounds(center)
	var sides := [[-1.0, ship_shield, CYAN, player.shield, player.max_shield], [1.0, ship_hull, RED if critical else GREEN, player.hull, player.max_hull]]
	for entry: Array in sides:
		var side: float = entry[0]
		var state: HudMeter = entry[1]
		var color: Color = entry[2]
		# Arc angles run from the bottom end upward on each side.
		var bottom := PI - CORE_SPAN if side < 0 else CORE_SPAN
		var direction := 1.0 if side < 0 else -1.0
		var span := 2.0 * CORE_SPAN * direction
		# Step back where the locked ship crosses the arc, so the target stays clear.
		var previous := fade
		if lock_symbol.has_area() and lock_symbol.intersects(areas[0 if side < 0 else 1]):
			fade *= 0.4
		draw_arc(center, CORE_RADIUS, bottom, bottom + span, 32, tone(Color(DAMAGE_OUTLINE, 0.5 * core_alpha)), 6.5, true)
		draw_arc(center, CORE_RADIUS, bottom, bottom + span, 32, tone(Color(LINE, 0.85 * core_alpha)), 3.5, true)
		if state.ghost > state.shown:
			draw_arc(center, CORE_RADIUS, bottom, bottom + span * state.ghost, 32, tone(Color(1.0, 0.93, 0.85, 0.55 * core_alpha)), 3.5, true)
		if state.shown > 0.0:
			var lit := color.lerp(Color.WHITE, flash * 0.5)
			draw_arc(center, CORE_RADIUS, bottom, bottom + span * state.shown, 32, tone(Color(lit, core_alpha)), 3.5, true)
		# Fine end caps, then the glyph that names the arc.
		for end: float in [bottom, bottom + span]:
			var tick := Vector2.from_angle(end)
			draw_line(center + tick * (CORE_RADIUS - 5.0), center + tick * (CORE_RADIUS + 4.0), tone(Color(MUTED, 0.75 * core_alpha)), 1.2, true)
		var glyph := center + Vector2(side * (CORE_RADIUS + 15.0), 0)
		draw_circle(glyph, 9.0, tone(Color(DAMAGE_OUTLINE, 0.55 * core_alpha)))
		if side < 0:
			shield_glyph(self, glyph, 6.0, tone(Color(color, core_alpha)), 1.5)
		else:
			hull_glyph(self, glyph, 6.5, tone(Color(color, core_alpha)), 1.4)
		if figures:
			var figure: String = percent(entry[3], entry[4])
			var width := digits.get_string_size(figure, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			var at := glyph + Vector2(-width * 0.5, 24.0)
			draw_string_outline(digits, at, figure, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, tone(Color(DAMAGE_OUTLINE, 0.8 * core_alpha)))
			draw_string(digits, at, figure, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tone(Color(color, core_alpha)))
		fade = previous
	# A covered dial also hides boost, so it reads below the arcs.
	if ship_obscured():
		var energy := "» %d" % ceili(player.energy)
		var width := digits.get_string_size(energy, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var at := center + Vector2(-width * 0.5, CORE_RADIUS * sin(CORE_SPAN) + 20.0)
		draw_string_outline(digits, at, energy, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, tone(Color(DAMAGE_OUTLINE, 0.8 * core_alpha)))
		draw_string(digits, at, energy, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tone(Color(AMBER if player.boosting else INK, core_alpha)))


## Areas the shield and hull arcs and their glyphs occupy, for caption placement.
func core_bounds(center: Vector2) -> Array[Rect2]:
	var rise := CORE_RADIUS * sin(CORE_SPAN) + 4.0
	var inner := CORE_RADIUS * cos(CORE_SPAN) - 4.0
	var reach := CORE_RADIUS + 26.0
	var low := 34.0 if ship_obscured() or not layout.shown("ship") else rise
	var areas: Array[Rect2] = [Rect2(center.x - reach, center.y - rise, reach - inner, rise + low),
		Rect2(center.x + inner, center.y - rise, reach - inner, rise + low)]
	if ship_obscured():
		# The boost figure below the arcs.
		areas.append(Rect2(center.x - 30, center.y + rise, 60, 26))
	return areas


## Whether another instrument covers the ship dial, as in an older saved layout
## that placed a large ship card over the quickslots. Shield and hull then also
## read beside the aim point.
func ship_obscured() -> bool:
	if not layout.shown("ship"):
		return false
	var dial := layout.rect_for("ship").grow(-8)
	# The bar is positioned and scaled in HUD units, like the layout rects.
	if ammo_bar.visible and Rect2(ammo_bar.position, ammo_bar.size * ammo_bar.scale).intersects(dial):
		return true
	for id: String in ["speed", "radar", "objectives", "guidance"]:
		if layout.placed(id) and layout.shown(id) and layout.rect_for(id).intersects(dial):
			return true
	return layout.placed("target") and layout.shown("target") and layout.rect_for("target").intersects(dial)


## Whether the flight core should show: in combat, after damage, or while editing.
func core_wanted() -> bool:
	var player := sector.player
	if layout.editing:
		return true
	if not player.alive or player.max_hull <= 0.0:
		return false
	return combat_focus() or hit_flash > 0.0 or player.hull < player.max_hull * 0.999 \
		or (player.max_shield > 0.0 and player.shield < player.max_shield * 0.999)


## Red or the hit colour softly washes the screen edges after a hit and while hull is critical.
func draw_damage_vignette() -> void:
	var player := sector.player
	if not player.alive:
		return
	var strength := 0.0
	var color := hit_color
	if hit_flash > 0.0:
		strength = 0.26 * hit_flash / HudMeter.FLASH_TIME
	if player.hull <= player.max_hull * HULL_WARNING:
		var pulse := 0.5 if sector.settings.reduce_motion else 0.5 + 0.5 * sin(clock * TAU * 0.8)
		if 0.08 + 0.1 * pulse > strength:
			strength = 0.08 + 0.1 * pulse
			color = RED
	if strength <= 0.003:
		return
	var depth := minf(size.x, size.y) * 0.16
	var edge := Color(color, strength)
	var clear := Color(color, 0.0)
	edge_band(Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x - depth, depth), Vector2(depth, depth), edge, clear)
	edge_band(Vector2(0, size.y), Vector2(size.x, size.y), Vector2(size.x - depth, size.y - depth), Vector2(depth, size.y - depth), edge, clear)
	edge_band(Vector2.ZERO, Vector2(0, size.y), Vector2(depth, size.y - depth), Vector2(depth, depth), edge, clear)
	edge_band(Vector2(size.x, 0), Vector2(size.x, size.y), Vector2(size.x - depth, size.y - depth), Vector2(size.x - depth, depth), edge, clear)


func edge_band(a: Vector2, b: Vector2, c: Vector2, d: Vector2, outer: Color, inner: Color) -> void:
	quad[0] = a
	quad[1] = b
	quad[2] = c
	quad[3] = d
	quad_colors[0] = outer
	quad_colors[1] = outer
	quad_colors[2] = inner
	quad_colors[3] = inner
	draw_polygon(quad, quad_colors)


func draw_rescue(center: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.025, 0.04, 0.65))
	var rect := Rect2(center - Vector2(210, 74), Vector2(420, 132))
	draw_style_box(background, rect)
	var pulse := 0.5 + 0.5 * sin(clock * TAU * 0.7)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3)), Color(RED, 0.6 + 0.4 * pulse))
	var title := "RESCUE INBOUND"
	var title_width := StationUi.BOLD.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x
	draw_string(StationUi.BOLD, Vector2(center.x - title_width * 0.5, rect.position.y + 48), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 32, RED)
	var caption := "Returning to the outpost in %d..." % ceili(sector.player_respawn)
	var caption_width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	text_at(Vector2(center.x - caption_width * 0.5, rect.position.y + 80), caption, 18)
	segments(Rect2(rect.position + Vector2(28, 100), Vector2(rect.size.x - 56, 6)), 1.0 - clampf(sector.player_respawn / Sector.RESPAWN_SECONDS, 0.0, 1.0), 0.0, RED)


## Remember a witnessed break past the short warning pulse. A launch or rescue
## primes the meter again, so starting empty cannot announce a recovery.
func update_ship_shield(value: float, maximum: float, delta: float, flying: bool) -> bool:
	var previous := ship_shield.target
	var tracking := flying and ship_shield.primed and maximum > 0.0
	var hit := ship_shield.update_shield(value, maximum, delta)
	var charge := ship_shield.target
	if not tracking or charge >= 1.0:
		shield_depleted = false
		shield_recovery = 0.0
	elif charge < previous:
		shield_depleted = charge == 0.0
		shield_recovery = 0.0
	elif shield_depleted and charge > 0.0:
		shield_depleted = false
		shield_recovery = SHIELD_RECOVERY_TIME
	else:
		shield_recovery = maxf(0.0, shield_recovery - delta)
	return hit


func defense_label(hull_fraction: float) -> String:
	if hull_fraction <= HULL_WARNING:
		return "HULL <1%" if hull_fraction < 0.01 else "HULL %d%%" % floori(hull_fraction * 100.0)
	return "SHIELDS DOWN" if shield_depleted else ""


## A single warning above aim. If a ship crosses this position, the
## status card carries the warning until the path has stayed clear.
func defense_rect(view: Vector2) -> Rect2:
	var extent := Vector2(148, 28) * contact_scale
	# Leave room for the full Destination card even when a lock folds it.
	var center := Vector2(view.x * 0.5, view.y * 0.22)
	var rect := Rect2((center - extent * 0.5).round(), extent)
	if not Rect2(Vector2.ZERO, view).encloses(rect) or not clear_of_symbols(rect) or occupied(rect.grow(3)):
		defense_blocked_until = clock + 0.6
		return Rect2()
	return rect if clock >= defense_blocked_until else Rect2()


func draw_defense_warning() -> bool:
	var player := sector.player
	if not player.alive or player.max_hull <= 0 or layout.editing or not layout.shown("ship"):
		defense_blocked_until = 0.0
		return false
	var fraction := player.hull / player.max_hull
	var label := defense_label(fraction)
	if label.is_empty():
		defense_blocked_until = 0.0
		return false
	var rect := defense_rect(size)
	if not rect.has_area():
		return false
	marker_labels.append(rect)
	var critical := fraction <= HULL_WARNING
	var accent := RED if critical else CYAN
	draw_rect(rect.grow(2), DAMAGE_OUTLINE)
	draw_rect(rect, accent)
	var origin := rect.position + Vector2(15, 14) * contact_scale
	var icon := PackedVector2Array()
	if critical:
		icon = PackedVector2Array([Vector2(-9, 7), Vector2(0, -9), Vector2(9, 7), Vector2(-9, 7)])
	else:
		icon = PackedVector2Array([Vector2(-7, -7), Vector2(7, -7), Vector2(6, 3), Vector2(0, 8), Vector2(-6, 3), Vector2(-7, -7)])
	for index in icon.size():
		icon[index] = origin + icon[index] * contact_scale
	draw_polyline(icon, DAMAGE_OUTLINE, 2 * contact_scale, true)
	if critical:
		draw_line(origin + Vector2.UP * 3 * contact_scale, origin + Vector2.DOWN * contact_scale, DAMAGE_OUTLINE, 2 * contact_scale)
		draw_circle(origin + Vector2.DOWN * 4 * contact_scale, 1.2 * contact_scale, DAMAGE_OUTLINE)
	else:
		var slash := Vector2(9, -9) * contact_scale
		draw_line(origin - slash, origin + slash, DAMAGE_OUTLINE, 2 * contact_scale, true)
	draw_string(font, rect.position + Vector2(27, 20) * contact_scale, label, HORIZONTAL_ALIGNMENT_CENTER,
		115 * contact_scale, roundi(17 * contact_scale), DAMAGE_OUTLINE)
	return true


func ship_tag(critical: bool) -> String:
	if ship_shield.broken > 0.0:
		return "SHIELDS DOWN"
	if critical:
		return "HULL CRITICAL"
	if shield_depleted:
		return "SHIELDS DOWN"
	return SHIELD_RECOVERY_TAG if shield_recovery > 0.0 else ""


func ship_tag_alpha(critical: bool, pulse: float, reduce_motion: bool) -> float:
	if reduce_motion or (not critical and ship_shield.broken <= 0.0):
		return 1.0
	return 0.55 + 0.45 * pulse


func draw_ship_panel(warning_visible: bool) -> void:
	var player := sector.player
	var rect := ship_rect()
	var critical := player.alive and player.hull <= player.max_hull * HULL_WARNING
	var pulse := 0.5 if sector.settings.reduce_motion else 0.5 + 0.5 * sin(clock * TAU * 1.6)
	var flash := hit_flash / HudMeter.FLASH_TIME
	# Ring and figures grow with the dial between the compact and full sizes.
	var grow := clampf((rect.size.y - DIAL_COMPACT.y) / (DIAL.y - DIAL_COMPACT.y), 0.0, 1.0)
	var compact := grow < 0.5
	var radius := (rect.size.y - 12.0) * 0.5
	var center := rect.position + Vector2(radius + 6.0, rect.size.y * 0.5)
	var ring := radius - lerpf(8.0, 13.0, grow)
	var width := lerpf(6.0, 12.0, grow)
	backing(self, Rect2(center - Vector2.ONE * radius * 1.3, Vector2.ONE * radius * 2.6), 0.82 * fade)
	# Quiet dark face, then the ship's own art at its centre.
	draw_circle(center, ring - width * 0.5 - 3.0, tone(Color(0.016, 0.028, 0.038, 0.78)))
	var art := StationUi.texture(player.ship_model)
	if art != null:
		var side := (ring - width) * 1.5
		var tint := Color.WHITE.lerp(hit_color, flash * 0.35)
		if critical:
			tint = tint.lerp(RED, 0.18 + 0.12 * pulse)
		draw_texture_rect(art, Rect2(center - Vector2(side, side) * 0.5, Vector2(side, side)), false, tone(tint))
	# Fine radial ticks just inside the sweeps; longer every 30 degrees.
	var inner := ring - width * 0.5 - 4.0
	var ticks := PackedVector2Array()
	var major := PackedVector2Array()
	for index in 60:
		var direction := Vector2.from_angle(index * TAU / 60.0)
		var long := index % 5 == 0
		var lines := major if long else ticks
		lines.append(center + direction * (inner - (6.0 if long else 3.0)))
		lines.append(center + direction * inner)
	draw_multiline(ticks, tone(Color(MUTED, 0.22)), 1.0, true)
	draw_multiline(major, tone(Color(MUTED, 0.5)), 1.0, true)
	# A slim calibrated metal rim with a cool highlight; it takes the hit or warning colour.
	var rim := Color(0.62, 0.69, 0.74, 0.55)
	if hit_flash > 0.0:
		rim = rim.lerp(hit_color, flash)
	elif critical:
		rim = rim.lerp(RED, 0.4 + 0.4 * pulse)
	elif shield_depleted:
		rim = rim.lerp(CYAN, 0.6)
	draw_arc(center, radius, 0, TAU, 96, tone(rim), 1.4, true)
	draw_arc(center, radius, PI * 1.05, PI * 1.45, 24, tone(Color(0.9, 0.95, 1.0, 0.55)), 1.6, true)
	for index in 4:
		var direction := Vector2.from_angle(PI * 0.25 + index * PI * 0.5)
		draw_line(center + direction * (radius - 3.0), center + direction * (radius + 3.0), tone(Color(rim, 0.9)), 1.4, true)
	# Separate sweeps: shield up the left, hull up the right, boost along the bottom.
	var hull_color := RED.lerp(Color.WHITE, pulse * 0.2) if critical else GREEN
	sweep(center, ring, SHIELD_ARC, ship_shield.shown, ship_shield.ghost, CYAN, width, ship_shield.flash / HudMeter.FLASH_TIME)
	sweep(center, ring, HULL_ARC, ship_hull.shown, ship_hull.ghost, hull_color, width, ship_hull.flash / HudMeter.FLASH_TIME)
	sweep(center, ring, BOOST_ARC, ship_boost.shown, ship_boost.shown, AMBER, width * 0.7)
	if ship_shield.broken > 0.0:
		# An emptied shield flares once along its track.
		draw_arc(center, ring, SHIELD_ARC.x, SHIELD_ARC.x + SHIELD_ARC.y, 32, tone(Color(CYAN, ship_shield.broken / HudMeter.BREAK_TIME * 0.6)), width + 6.0, true)
	# Each sweep is named by its glyph in the gap where it starts.
	var cue := 5.5 if compact else 7.5
	for glyph: Array in [[SHIELD_ARC.x - 0.135, CYAN], [HULL_ARC.x + 0.135, hull_color]]:
		var at := center + Vector2.from_angle(glyph[0]) * ring
		draw_circle(at, cue + 3.0, tone(Color(0.016, 0.028, 0.038, 0.9)))
		if glyph[1] == CYAN:
			shield_glyph(self, at, cue, tone(CYAN), 1.4)
		else:
			hull_glyph(self, at, cue, tone(glyph[1]), 1.3)
	# Figures: name on a leader from the rim, then aligned shield, hull and boost
	# rows. Speed nests below them in the dial's lower-right corner.
	var column := center.x + radius + (12.0 if compact else 16.0)
	var room := rect.end.x - column
	# The figures get their own backing; the dial's round one fades out beside them.
	backing(self, Rect2(column - 22, rect.position.y - 6, rect.end.x - column + 46, rect.size.y + 12), 0.9 * fade)
	var tag := "" if warning_visible else ship_tag(critical)
	var name_y := rect.position.y + lerpf(15.0, 26.0, grow)
	var leader := center + Vector2.from_angle(-PI * 0.28) * radius
	draw_polyline(PackedVector2Array([leader, Vector2(column - 8, name_y + 7), Vector2(rect.end.x, name_y + 7)]), tone(Color(MUTED, 0.6)), 1.0, true)
	if tag.is_empty():
		title_at(Vector2(column, name_y), ShipCatalog.info(player.ship_model)["name"].to_upper(), 14 if compact else 16, INK, room)
	else:
		# Warnings take the name's place as a solid badge; recovery is plain cyan text.
		var tag_size := 13 if compact else 14
		var tag_width := minf(font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_size).x + 14, room)
		if tag == SHIELD_RECOVERY_TAG:
			text_at(Vector2(column, name_y), tag, tag_size, CYAN, room)
		else:
			var tag_color := RED if tag == "HULL CRITICAL" else CYAN
			var blink := ship_tag_alpha(critical, pulse, sector.settings.reduce_motion)
			draw_rect(Rect2(Vector2(column - 4, name_y - tag_size - 1), Vector2(tag_width, tag_size + 6)), tone(Color(tag_color, 0.5 + 0.5 * blink)))
			text_at(Vector2(column + 3, name_y), tag, tag_size, DAMAGE_OUTLINE, tag_width - 10)
	var rows := [[CYAN, player.shield, player.max_shield, ship_shield], [hull_color, player.hull, player.max_hull, ship_hull]]
	var pitch := lerpf(24.0, 38.0, grow)
	var row_y := name_y + lerpf(26.0, 38.0, grow)
	var figure := roundi(lerpf(18.0, 24.0, grow))
	for entry: Array in rows:
		var color: Color = entry[0]
		var state: HudMeter = entry[3]
		var lit := color.lerp(Color.WHITE, state.flash / HudMeter.FLASH_TIME * 0.6)
		# An empty bar reads as off, not as a cyan figure beside a full-length track.
		if entry[1] <= 0.0:
			lit = MUTED.lerp(Color.WHITE, state.flash / HudMeter.FLASH_TIME * 0.6)
		var glyph_at := Vector2(column + 7, row_y - figure * 0.36)
		if color == CYAN:
			shield_glyph(self, glyph_at, 7.0, tone(color), 1.6)
		else:
			hull_glyph(self, glyph_at, 7.5, tone(color), 1.5)
		halo(digits, Vector2(column + 22, row_y), percent(entry[1], entry[2]), -1, figure)
		draw_string(digits, Vector2(column + 22, row_y), percent(entry[1], entry[2]), HORIZONTAL_ALIGNMENT_LEFT, -1, figure, tone(lit))
		# The exact value sits at the right edge of each row.
		value_at(Vector2(rect.end.x, row_y), number(entry[1]), 12, Color(INK, 0.66))
		row_y += pitch
	boost_glyph(self, Vector2(column + 7, row_y - figure * 0.36), 7.0, tone(AMBER), 1.8)
	halo(digits, Vector2(column + 22, row_y), str(ceili(player.energy)), -1, figure)
	draw_string(digits, Vector2(column + 22, row_y), str(ceili(player.energy)), HORIZONTAL_ALIGNMENT_LEFT, -1, figure, tone(AMBER if player.boosting else Color(INK, 0.92)))
	var boost_label := label_font.get_string_size("BOOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	label_at(Vector2(rect.end.x - boost_label, row_y), "BOOST", 11, LABEL)


static func speed_direction(velocity: Vector3, facing: Basis) -> Vector3:
	# Match the rounded speed at rest. Use momentum even while counter-thrusting.
	if velocity.length_squared() < 0.25:
		return Vector3.ZERO
	var local := facing.inverse() * velocity
	var planar := Vector3(local.x, 0, local.z)
	if local.y * local.y > planar.length_squared():
		return Vector3.UP if local.y > 0 else Vector3.DOWN
	return planar.normalized()


func draw_speed() -> void:
	var player := sector.player
	var rect := layout.default_rect("speed")
	var mode := "FLIGHT ASSIST"
	if player.cruising:
		mode = "CRUISE"
	elif player.cruise_braking:
		mode = "BRAKING"
	elif player.boosting:
		mode = "BOOST"
	elif Input.is_action_pressed("cruise") and not sector.autopilot.enabled:
		if GalaxyGates.is_arena(player.map_id):
			mode = "ARENA LOCK"
		elif sector.auto_fire or not player.drive_available():
			mode = "COMBAT LOCK"
		else:
			mode = "ADD THRUST"
	var active := mode != "FLIGHT ASSIST"
	var compact := compact_panel("speed")
	# An open italic figure on a slanted rule; a soft shade keeps it legible over bright hulls.
	backing(self, rect.grow_individual(20, 12, 20, 14), 0.9 * fade)
	var baseline := 25.0 if compact else 34.0
	var figure := str(roundi(player.velocity.length()))
	var pixels := 26 if compact else 38
	var right := rect.position.x + (64.0 if compact else 80.0)
	var width := italic_digits.get_string_size(figure, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	halo(italic_digits, Vector2(right - width, rect.position.y + baseline), figure, -1, pixels)
	draw_string(italic_digits, Vector2(right - width, rect.position.y + baseline), figure, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, tone(INK))
	halo(italic_digits, Vector2(right + 5, rect.position.y + baseline), "m/s", -1, 14 if compact else 16)
	draw_string(italic_digits, Vector2(right + 5, rect.position.y + baseline), "m/s", HORIZONTAL_ALIGNMENT_LEFT, -1, 14 if compact else 16, tone(MUTED))
	var rule := rect.position.y + baseline + (5.0 if compact else 7.0)
	var accent := AMBER if active else Color(AMBER, 0.75)
	draw_line(Vector2(rect.position.x + 4, rule), Vector2(rect.end.x - 12, rule), tone(Color(MUTED, 0.5)), 1.0)
	draw_line(Vector2(rect.end.x - 12, rule), Vector2(rect.end.x - 2, rule - 8), tone(Color(MUTED, 0.5)), 1.0, true)
	draw_line(Vector2(rect.position.x + 4, rule), Vector2(rect.position.x + (44.0 if compact else 58.0), rule), tone(accent), 2.0)
	var mode_origin := Vector2(rect.position.x + 118, rect.position.y + 17) if compact else Vector2(rect.position.x + 6, rule + 13)
	# Fit the tracked caption inside the readout, including the short figure beside it.
	label_at(mode_origin, mode, 11, AMBER if active else LABEL, rect.end.x - mode_origin.x - 8)
	var direction := speed_direction(player.velocity, player.global_basis)
	var center := rect.position + (Vector2(104, 14) if compact else Vector2(rect.size.x - 14, 16))
	if direction.y != 0:
		text_at(center + Vector2(-8, 5), "UP" if direction.y > 0 else "DN", 12, INK)
	elif direction != Vector3.ZERO:
		# Nose-up plan view: local -Z points up, reverse points down.
		var axis := Vector2(direction.x, direction.z)
		var base := center - axis * 4
		var wing := axis.orthogonal() * 6
		draw_polyline(PackedVector2Array([base - wing, center + axis * 4, base + wing]), tone(INK), 2.5, true)


func draw_target_panel() -> void:
	var rect := target_rect()
	if rect.size.y == TARGET_PROMPT_HEIGHT:
		backing(self, rect.grow_individual(16, 8, 16, 8), 0.6 * fade)
		label_at(rect.position + Vector2(12, 20), "NO TARGET", 12, LABEL)
		draw_line(rect.position + Vector2(12, 27), Vector2(rect.end.x - 6, rect.position.y + 27), tone(Color(MUTED, 0.5)))
		text_at(rect.position + Vector2(12, 46), bound("%s or %s to lock", "cycle_target", "select_target"), 16, INK, rect.size.x - 20)
		return
	backing(self, rect.grow_individual(16, 10, 16, 12), 0.66 * fade)
	var enemy := sector.target as Alien
	if not is_instance_valid(enemy) or not enemy.alive:
		label_at(rect.position + Vector2(12, 20), "NO TARGET", 13, LABEL)
		draw_line(rect.position + Vector2(12, 27), Vector2(rect.end.x - 6, rect.position.y + 27), tone(Color(MUTED, 0.5)))
		var row := rect.position + Vector2(12, 50)
		text_at(row, bound("%s or %s to lock", "cycle_target", "select_target"), 16, INK, rect.size.x - 20)
		text_at(row + Vector2(0, 22), "1 ALIEN DESTROYED" if sector.kills == 1 else "%d ALIENS DESTROYED" % sector.kills, 15, MUTED, rect.size.x - 20)
		if rect.size.y > READOUT_COMPACT.y:
			text_at(row + Vector2(0, 44), bound("%s / Choose a contact on the map", "sector_map"), 15, MUTED, rect.size.x - 20)
		return
	target_readout(rect, enemy, 1.0, rect.size.y < READOUT.y)


## Target name and range on a fine rule, shield and hull with their glyphs,
## and the fire status with its lamp. Shared by the docked and leader readouts.
func target_readout(rect: Rect2, enemy: Alien, unit: float, compact: bool) -> void:
	var hit := maxf(target_hull.flash, target_shield.flash) / HudMeter.FLASH_TIME
	var settle := ease(lock_time / LOCK_TIME, 0.35)
	var title := "%s %d" % [enemy.kind.to_upper(), enemy.alien_id % 100 + 1]
	var at := rect.position
	var right := rect.end.x - 6 * unit
	var distance := "%d m" % sector.player.global_position.distance_to(enemy.global_position)
	var range_px := roundi(16 * unit)
	var range_width := digits.get_string_size(distance, HORIZONTAL_ALIGNMENT_LEFT, -1, range_px).x + 10 * unit
	value_at(Vector2(right, at.y + 19 * unit), distance, range_px, AMBER)
	title_at(at + Vector2(10, 19) * unit, title, roundi(16 * unit), INK.lerp(Color.WHITE, hit * 0.5), rect.size.x - 16 * unit - range_width)
	var rule := at.y + 26 * unit
	draw_line(Vector2(at.x + 10 * unit, rule), Vector2(rect.end.x, rule), tone(Color(MUTED, 0.55)), 1.0)
	draw_line(Vector2(at.x + 10 * unit, rule), Vector2(at.x + lerpf(10.0, 44.0, settle) * unit, rule), tone(RED), 2.0)
	var pitch := (15.0 if compact else 18.0) * unit
	var row := rule + (15.0 if compact else 18.0) * unit
	var bar_x := at.x + 30 * unit
	var bar_width := right - 40 * unit - bar_x
	for entry: Array in [[CYAN, enemy.shield, enemy.max_shield, target_shield], [RED, enemy.hull, enemy.max_hull, target_hull]]:
		var color: Color = entry[0]
		var state: HudMeter = entry[3]
		var glyph := Vector2(at.x + 17 * unit, row - 4 * unit)
		if color == CYAN:
			shield_glyph(self, glyph, 6.0 * unit, tone(color), 1.4 * unit)
		else:
			hull_glyph(self, glyph, 6.5 * unit, tone(color), 1.3 * unit)
		var bar := Rect2(bar_x, row - 7 * unit, bar_width, 5 * unit)
		draw_rect(bar, tone(Color(LINE, 0.85)))
		if state.ghost > state.shown:
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * state.ghost, bar.size.y)), tone(Color(1.0, 0.93, 0.85, 0.55)))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * state.shown, bar.size.y)), tone(color.lerp(Color.WHITE, state.flash / HudMeter.FLASH_TIME * 0.5)))
		if state.broken > 0.0:
			draw_rect(bar.grow(2 * unit), tone(Color(color, state.broken / HudMeter.BREAK_TIME * 0.5)), false, 1.5)
		value_at(Vector2(right, row), percent(entry[1], entry[2]), roundi(14 * unit), INK)
		row += pitch
	var status_color := MUTED
	if sector.auto_fire:
		status_color = AMBER if sector.weapon_status.is_empty() or sector.weapon_status == Sector.FIRE_CHECK_PENDING else RED
	# A status lamp: lit while firing, hollow while idle or blocked.
	var lamp := Vector2(at.x + 17 * unit, row - 1 * unit)
	if status_color == AMBER:
		draw_circle(lamp, 4.0 * unit, tone(AMBER))
		draw_arc(lamp, 6.5 * unit, 0, TAU, 16, tone(Color(AMBER, 0.45)), 1.0, true)
	else:
		draw_arc(lamp, 3.5 * unit, 0, TAU, 16, tone(status_color), 1.5, true)
	var text_width := right - (at.x + 30 * unit)
	var status := fire_feedback()
	var pixels := roundi(13 * unit)
	draw_multiline_string_outline(font, Vector2(at.x + 30 * unit, row + 4 * unit), status, HORIZONTAL_ALIGNMENT_LEFT, text_width, pixels, STATUS_LINES, maxi(3, pixels / 5), tone(HALO))
	draw_multiline_string(font, Vector2(at.x + 30 * unit, row + 4 * unit), status, HORIZONTAL_ALIGNMENT_LEFT, text_width, pixels, STATUS_LINES, tone(status_color))


## Height of a readout's fire status, which wraps for long or translated messages.
func readout_status_height(width: float, unit: float) -> float:
	var lines := font.get_multiline_string_size(fire_feedback(), HORIZONTAL_ALIGNMENT_LEFT, width, roundi(13 * unit)).y
	return minf(lines, STATUS_LINES * font.get_height(roundi(13 * unit)))


func alien_marker(enemy: Alien) -> void:
	marker(enemy.global_position, "HOSTILE %s %d%s" % [enemy.kind.to_upper(), enemy.alien_id % 100 + 1, " / RETURNING" if enemy.returning else ""], AMBER if sector.target == enemy else enemy.tuning()["color"], sector.target == enemy, enemy, sector.target == enemy)


func boundary_remaining() -> float:
	var player := sector.player
	if not player.alive or (sector.client_only and not sector.session.active):
		return INF
	var remaining := Sector.flight_radius(sector.map_id) - player.position.distance_to(SectorMaps.origin(sector.map_id))
	return remaining if remaining <= Sector.BOUNDARY_WARNING_DISTANCE or layout.editing else INF


func boundary_rect(remaining: float) -> Rect2:
	var rect := layout.default_rect("radiation")
	if remaining >= 0.0:
		rect.size.y = 42
	return rect


func draw_boundary_warning(remaining: float) -> void:
	var player := sector.player
	var outside := remaining < 0.0
	var color := RED if outside else AMBER
	# One soft pulse per second keeps the scene and instruments readable.
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * TAU / 1000.0)
	if outside:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.01, 0.02, 0.025 + pulse * 0.09))
		draw_rect(Rect2(3, 3, size.x - 6, size.y - 6), Color(RED, 0.35 + pulse * 0.6), false, 6)
	if layout.begin_draw(self, "radiation"):
		var rect := boundary_rect(remaining)
		panel(rect, color, 0.7 + pulse * (0.9 if outside else 0.4))
		draw_rect(Rect2(rect.position + Vector2(0, 6), Vector2(3, rect.size.y - 12)), tone(color))
		var caption := "RADIATION ZONE / RETURN TO SAFE SPACE" if outside else "SECTOR EDGE / %d m / RADIATION AHEAD" % ceili(remaining)
		if layout.editing and remaining > Sector.BOUNDARY_WARNING_DISTANCE:
			caption = "RADIATION ALERT / PREVIEW"
		text_at(rect.position + Vector2(16, 24), caption, 15, color)
		if outside:
			var rate := (Sector.RADIATION_BASE_RATE + Sector.RADIATION_RAMP_RATE * player.radiation_exposure) * 100.0
			text_at(rect.position + Vector2(16, 47), "%d m outside / %.1f s exposed / %.1f%% max hull/s" % [ceili(-remaining), player.radiation_exposure, rate], 12, INK)
		layout.end_draw(self)
	if outside:
		var local := player.position - SectorMaps.origin(sector.map_id)
		var safe_point := SectorMaps.origin(sector.map_id) + local.normalized() * (Sector.flight_radius(sector.map_id) - 50.0)
		marker(safe_point, "RETURN TO SAFE SPACE", RED, false)
		# This second pass has no ship captions. Keep their row history intact.
		draw_priority_captions()


func focus_rendezvous(site: Dictionary) -> bool:
	return site.get("id", "") == "comms_check" and not layout.editing and sector.player.position.distance_to(Sector.STATION_POSITION) < 260.0


func objective_reveal() -> float:
	return 1.0 if sector.settings.reduce_motion or layout.editing else ease(objective_age, 0.3)


func draw_objective_marker(location: Vector3, title: String) -> void:
	var point := project(location)
	if sector.player.camera.is_position_behind(location) or not marker_bounds().has_point(point):
		marker(location, title, GOLD, false)
		return
	# A hollow, outlined diamond closes on the site once per operation.
	# Offset the label to leave the reticle clear when flying straight at it.
	var radius := 15.0 + 14.0 * (1.0 - objective_reveal())
	var symbol := Rect2(point, Vector2.ZERO).grow(radius)
	if not over_card(symbol.grow(3)):
		marker_symbols.append(symbol)
		var diamond := PackedVector2Array([point + Vector2.UP * radius, point + Vector2.RIGHT * radius,
			point + Vector2.DOWN * radius, point + Vector2.LEFT * radius, point + Vector2.UP * radius])
		draw_polyline(diamond, Color(0.02, 0.03, 0.04, 0.9), 5.0, true)
		draw_polyline(diamond, GOLD, 2.0, true)
		if combat_focus() and point.distance_to(size * 0.5) < 210 * contact_scale:
			return
	var caption := "%s  /  %d m" % [title, sector.player.global_position.distance_to(location)]
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, caption_pixels).x
	var side := 1.0 if point.x + width + 60.0 < size.x else -1.0
	marker_caption(point + Vector2(side * (radius + 12.0 + width * 0.5), 4), caption, GOLD, true)


func marker_bounds() -> Rect2:
	var bottom := BOTTOM_MARGIN + CARD_HEIGHT
	if compact_panel("ship") and compact_panel("target"):
		# The edge chevron's halo needs 26 units above the instruments.
		bottom = DIAL_MARGIN + compact_dial().y + 26
	return Rect2(38, TOP_MARGIN, size.x - 76, size.y - TOP_MARGIN - bottom)


## The chevron and guidance card must switch together. After a lock leaves the
## frame, wait until it moves a bracket radius back inside to ignore edge jitter.
func update_lock_edge(point: Vector2, behind: bool) -> bool:
	var bounds := marker_bounds()
	if lock_at_edge:
		bounds = bounds.grow(-CONTACT_RADIUS * contact_scale)
	lock_at_edge = behind or not bounds.has_point(point)
	return lock_at_edge


## After a kill, keep one readable threat until a new lock takes over.
## A small range margin avoids swapping captions during a crossing.
func primary_threat() -> Alien:
	if not combat_focus() or is_instance_valid(sector.target):
		return null
	var closest: Alien
	var best := INF
	for id: int in sector.aliens:
		var enemy := sector.aliens[id]
		if not enemy.alive or not enemy.visible or enemy.returning:
			continue
		var distance := sector.player.global_position.distance_to(enemy.global_position)
		if not enemy.engaged and distance > enemy.laser_range:
			continue
		var score := distance * (0.85 if enemy == combat_contact else 1.0)
		if score >= best or sector.player.camera.is_position_behind(enemy.global_position):
			continue
		var point := project(enemy.global_position)
		if not marker_bounds().has_point(point):
			continue
		# Match marker() so a diamond hidden by an instrument cannot win.
		var symbol := contact_symbol(point, projected_hull(enemy), in_threat_range(enemy, distance))
		if over_card(symbol):
			continue
		best = score
		closest = enemy
	return closest


func contact_detail(ship: SpaceShip) -> bool:
	if ship == sector.target:
		return true
	if ship is Alien:
		if combat_focus():
			return not is_instance_valid(sector.target) and ship == combat_contact
		# Distant patrols keep their diamonds. Expand radar range to identify
		# more contacts, without ever losing nearby or engaged threats.
		var reach := maxf(500.0, FlightNavigation.RANGES[navigation.range_index])
		return ship.engaged or ship.returning or sector.player.global_position.distance_squared_to(ship.global_position) <= reach * reach
	return not combat_focus() or (ship != null and combat_waypoint.get("ship") == ship)


## Range is a potential threat, not evidence that the alien chose this pilot.
func in_threat_range(enemy: Alien, distance: float) -> bool:
	return combat_focus() and not enemy.returning and distance <= enemy.laser_range


func hull_exposed(enemy: Alien) -> bool:
	return is_instance_valid(enemy) and not enemy.returning and enemy.max_shield > 0.0 and enemy.shield <= 0.0


func contact_symbol(point: Vector2, hull: Rect2, threat: bool) -> Rect2:
	var symbol := Rect2(point, Vector2.ZERO).grow(CONTACT_RADIUS * contact_scale)
	if hull.has_area():
		# An engaged chevron uses 4.8 units of depth plus 5.5 for the inset
		# and outline. Leave room to see the wing tips against a busy backdrop.
		var padding := (14.0 if threat else 3.0) * contact_scale
		symbol = symbol.merge(hull.grow(padding))
	return symbol


func contact_tip(symbol: Rect2, hull: Rect2, outward: Vector2, width: float) -> PackedVector2Array:
	var tip := symbol.get_center() + outward * symbol.size * 0.5 - outward * width * 0.75
	var depth := CONTACT_RADIUS * contact_scale * 0.4
	var wing := outward.orthogonal() * depth
	if hull.has_area():
		var edge := hull.get_center() + outward * hull.size * 0.5
		depth = minf(depth, outward.dot(tip - edge) - width * 0.5)
	var base := tip - outward * depth
	return PackedVector2Array([base - wing, tip, base + wing])


func marker(location: Vector3, label: String, color: Color, selected: bool, ship: SpaceShip = null, priority: bool = true) -> void:
	var camera := sector.player.camera
	var point := project(location)
	var behind := camera.is_position_behind(location)
	var bounds := marker_bounds()
	var distance := sector.player.global_position.distance_to(location)
	var detail := contact_detail(ship)
	var inspecting := not behind and not sector.player.steering and point.distance_to(get_local_mouse_position()) < 28 * contact_scale
	if not selected and (combat_focus() or not detail):
		# Keep navigation within reach and allow inspecting any visible contact.
		# The station and active story site are priority routes even while
		# the player has an enemy selected. Only quiet unrelated gates.
		if ship == null and not priority:
			detail = distance < 120.0 or combat_waypoint.get("position") == location
		if inspecting:
			detail = true
		if not detail:
			priority = false
		elif ship is Alien and combat_focus():
			label = label.trim_prefix("HOSTILE ")
	var at_edge := update_lock_edge(point, behind) if selected else behind or not bounds.has_point(point)
	if at_edge:
		# Crossing the tracking boundary only retires the bracket. Protect
		# any visible part of the hull from other captions and damage numbers.
		if ship != null and not behind:
			var visible_hull := projected_hull(ship)
			if visible_hull.has_area() and visible_hull.intersects(Rect2(Vector2.ZERO, size)):
				marker_symbols.append(visible_hull)
		if not priority:
			return
		if selected:
			lock_caption_side = 0
		var edge := HudFeedback.edge_marker(point, behind, size * 0.5, bounds)
		point = clear_edge_point(Vector2(edge.x, edge.y), bounds)
		if point == Vector2.INF:
			return
		var arrow_color := color.lerp(Color.WHITE, feedback.hit_strength(ship)) if selected else color
		draw_edge_arrow(point, Vector2(edge.z, edge.w), arrow_color, selected)
		# Keep the approach arrows. Don't stack their captions on the
		# enemies in front of us when the actual destination is behind.
		if combat_focus() and ship == null and color != RED and distance > Sector.REPAIR_RADIUS \
				and not inspecting and (location == Sector.STATION_POSITION or combat_waypoint.get("position") != location):
			return
		marker_caption(point + Vector2(0, 26), "%s / %d m" % [label, distance], color, true)
		return
	var radius := CONTACT_RADIUS * contact_scale
	var hull := projected_hull(ship) if ship != null else Rect2()
	var enemy := ship as Alien
	var threat := not selected and enemy != null and in_threat_range(enemy, distance)
	var symbol := contact_symbol(point, hull, threat)
	var side_symbol := Rect2()
	if selected:
		radius = draw_lock(point, color, hull)
		# The orbit extends past the corners, and two health bars sit below.
		symbol = symbol.merge(lock_bounds(point, radius))
		side_symbol = symbol
		lock_symbol = symbol
	else:
		# Small brackets behind a HUD card would read as part of that card.
		if over_card(symbol):
			if hull.has_area():
				marker_symbols.append(hull)
			if priority:
				marker_caption(point, "%s / %d m" % [label, distance], color, true)
			elif detail and ship is Alien:
				var below := Vector2(symbol.get_center().x, symbol.end.y + 20)
				marker_caption(below, "%s / %d m" % [label, distance], color, false, symbol.size.y, ship.get_instance_id())
			return
		var stroke := (1.1 if not priority and is_instance_valid(sector.target) else 1.5) * contact_scale
		var opacity := contact_opacity(symbol, hull) if ship != null else 1.0
		if threat:
			stroke = (2.4 if enemy.engaged else 1.8) * contact_scale
		elif not detail and combat_focus() and ship != null:
			opacity *= 0.48
		elif not detail and enemy == null:
			opacity *= 0.65
		var line := Color(color, 0.85 * opacity)
		if ship is Alien:
			# Only attach a compact caption to a visible combat diamond.
			if opacity >= 0.5 and not ship.returning and (ship.engaged or distance <= sector.player.laser_range):
				side_symbol = symbol
			var width := stroke + 2 * contact_scale if threat else stroke
			for outward: Vector2 in DIAMOND_TIPS:
				var chevron := contact_tip(symbol, hull, outward, width)
				if threat:
					draw_polyline(chevron, Color(DAMAGE_OUTLINE, opacity), width, true)
					if enemy.engaged and outward.y == 0:
						draw_colored_polygon(chevron, line)
				draw_polyline(chevron, line, stroke, true)
		else:
			for corner: Vector2 in CORNERS:
				var start := symbol.get_center() + corner * symbol.size * 0.5
				draw_line(start, start - Vector2(corner.x * radius * 0.5, 0), line, stroke)
				draw_line(start, start - Vector2(0, corner.y * radius * 0.5), line, stroke)
		if hull.size.x < (6.0 * contact_scale if enemy != null else radius * 2):
			draw_circle(point, stroke, Color(color, 0.7 * opacity))
	marker_symbols.append(symbol)
	# Keep the station bearing and all edge arrows. In a crowded sightline
	# the bracket alone is enough until the pilot hovers or nears service.
	if location == Sector.STATION_POSITION and combat_focus() and distance > Sector.REPAIR_RADIUS \
			and not inspecting and point.distance_to(size * 0.5) < 210 * contact_scale:
		return
	if not detail:
		return
	var anchor := Vector2(symbol.get_center().x, symbol.end.y + 20)
	if location == Sector.STATION_POSITION and tower_bounds.has_area():
		# Keep the station's name below the deck, even from a steep approach.
		anchor.y = maxf(anchor.y, tower_bounds.end.y + 21)
	var contact_id := ship.get_instance_id() if ship != null else 0
	var prefix := "LOCK / " if selected else ""
	if selected and hull_exposed(ship as Alien):
		prefix = "HULL / "
	if selected and combat_focus():
		label = label.trim_prefix("HOSTILE ")
	var caption := "%s%s / %d m" % [prefix, label, distance]
	if selected and ship is Alien and target_attached():
		# The readout rides beside the lock on a leader; the short caption is its fallback.
		priority_captions.append(draw_leader_readout.bind(symbol, anchor, caption, color, contact_id, lock_meter_rect(point, radius)))
		return
	marker_caption(anchor, caption, color, priority, symbol.size.y, contact_id, side_symbol)


## The locked ship's readout, placed on the clearer side of its bracket and
## joined to it by an angled leader. The previous placement is kept while it
## stays clear, so the readout doesn't flip sides every frame.
func draw_leader_readout(symbol: Rect2, anchor: Vector2, caption: String, color: Color, contact_id: int, bars: Rect2) -> void:
	var enemy := sector.target as Alien
	if not is_instance_valid(enemy) or not enemy.alive:
		return
	var unit := contact_scale
	var dimensions := LEADER_READOUT * unit
	dimensions.y += maxf(0.0, readout_status_height(dimensions.x - 36 * unit, unit) - font.get_height(roundi(13 * unit)))
	var rect := leader_rect(symbol, dimensions)
	if not rect.has_area():
		# Crowded: fall back to the short lock caption and its two bars.
		lock_caption_side = 0
		draw_marker_caption(anchor, caption, color, true, symbol.size.y, contact_id, Rect2())
		draw_lock_bars(bars, marker_symbols.find(symbol))
		return
	marker_labels.append(rect)
	var side := 1.0 if rect.get_center().x >= symbol.get_center().x else -1.0
	var settle := ease(lock_time / LOCK_TIME, 0.35)
	var reveal_amount := 1.0 if sector.settings.reduce_motion else settle
	var previous := fade
	fade *= reveal_amount
	backing(self, rect.grow_individual(14, 8, 14, 10), 0.6 * fade)
	# Leader: from the bracket's near upper corner, angled up to the name rule.
	var rule_y := rect.position.y + 26 * unit
	var near_x := rect.position.x if side > 0 else rect.end.x
	var start := Vector2(symbol.end.x if side > 0 else symbol.position.x, clampf(rule_y, symbol.position.y + 4 * unit, symbol.get_center().y))
	var elbow := Vector2(near_x - side * 10 * unit, rule_y)
	if absf(elbow.x - start.x) < absf(elbow.y - start.y) * 0.5:
		elbow.x = start.x + side * absf(elbow.y - start.y) * 0.5
	var line := PackedVector2Array([start, elbow, Vector2(near_x + side * 10 * unit, rule_y)])
	draw_polyline(line, tone(Color(DAMAGE_OUTLINE, 0.7)), 3.0 * unit, true)
	draw_polyline(line, tone(Color(AMBER, 0.85)), 1.4 * unit, true)
	draw_circle(start, 2.0 * unit, tone(AMBER))
	target_readout(rect, enemy, unit, false)
	fade = previous


## Search beside the lock for a clear spot, nearest first, keeping the last side.
func leader_rect(symbol: Rect2, dimensions: Vector2) -> Rect2:
	var bounds := caption_bounds()
	var unit := contact_scale
	var preferred := 1 if symbol.get_center().x >= size.x * 0.5 - 40 * unit else -1
	var first := lock_caption_side if lock_caption_side != 0 else preferred
	var choices: Array[Vector3i] = []
	if lock_caption_side != 0 and leader_choice.x >= 0:
		choices.append(Vector3i(lock_caption_side, leader_choice.x, leader_choice.y))
	for side: int in [first, -first]:
		for lift in LEADER_ROWS.size():
			for gap in LEADER_GAPS.size():
				choices.append(Vector3i(side, lift, gap))
	for choice: Vector3i in choices:
		var x := symbol.end.x + LEADER_GAPS[choice.z] * unit if choice.x > 0 else symbol.position.x - LEADER_GAPS[choice.z] * unit - dimensions.x
		var y := symbol.get_center().y + LEADER_ROWS[choice.y] * dimensions.y
		var candidate := Rect2(Vector2(x, y), dimensions)
		if tower_bounds.has_area() and candidate.grow(4).intersects(tower_bounds):
			continue
		if caption_fits(candidate, bounds):
			lock_caption_side = choice.x
			leader_choice = Vector2i(choice.y, choice.z)
			return candidate
	lock_caption_side = 0
	leader_choice = Vector2i(-1, -1)
	return Rect2()


func lock_bounds(point: Vector2, radius: float) -> Rect2:
	var spin := (1.0 - ease(lock_time / LOCK_TIME, 0.35)) * PI * 0.5
	var reach := maxf(radius + 7 * contact_scale, radius * (sin(spin) + cos(spin)) + 3 * contact_scale)
	return Rect2(point, Vector2.ZERO).grow(reach).grow_individual(0, 0, 0, 11 * contact_scale)


func lock_meter_rect(point: Vector2, radius: float) -> Rect2:
	# Both meters sit inside the reservation, below the rotating corners.
	var top := lock_bounds(point, radius).end.y - 8 * contact_scale
	return Rect2(point.x - radius, top, radius * 2.0, 3 * contact_scale)


func lock_radius(point: Vector2, progress: float, hull := Rect2()) -> float:
	# Tighten only on distant targets. Leave room inside the corners
	# for the silhouette and never enlarge a lock at point blank.
	var settled := 25.0 * contact_scale
	if hull.has_area():
		var span := maxf(hull.size.x, hull.size.y)
		settled = clampf(span * 0.5 + 6.0 * contact_scale, 16.0 * contact_scale, settled)
	var radius := lerpf(64.0 * contact_scale, settled, progress)
	# A rotating square reaches furthest halfway through the turn. Keep the
	# lock centred on the target while it slides alongside an instrument.
	var spin := (1.0 - progress) * PI * 0.5
	var reach := sin(spin) + cos(spin)
	for index in mini(cards_reserved, marker_labels.size()):
		var card := marker_labels[index]
		var gap := (point - card.get_center()).abs() - card.size * 0.5
		radius = minf(radius, (maxf(gap.x, gap.y) - 4.0 * contact_scale) / reach)
	return maxf(radius, 12.0 * contact_scale)


## Lock-on brackets close in and square up after a new lock, then hold with a
## slow orbiting ring and compact shield/hull bars. Returns the bracket radius.
func draw_lock(point: Vector2, color: Color, hull: Rect2) -> float:
	var progress := ease(lock_time / LOCK_TIME, 0.35)
	var radius := lock_radius(point, progress, hull)
	var spin := (1.0 - progress) * PI * 0.5
	var arm := minf(lerpf(18.0, 9.0, progress) * contact_scale, radius * 0.36)
	var line := color if sector.settings.reduce_motion else color.lerp(INK, 0.8 * (1.0 - progress))
	var exposed := hull_exposed(sector.target as Alien)
	var hit := feedback.hit_strength(sector.target)
	for corner: Vector2 in CORNERS:
		var start: Vector2 = point + (corner * radius).rotated(spin)
		var bracket := PackedVector2Array([start - Vector2(corner.x * arm, 0).rotated(spin),
			start, start - Vector2(0, corner.y * arm).rotated(spin)])
		if over_card(Rect2(start, Vector2.ZERO).expand(bracket[0]).expand(bracket[2]).grow(3.0 * contact_scale)):
			continue
		draw_polyline(bracket, Color(DAMAGE_OUTLINE, line.a * 0.9), 5.0 * contact_scale, true)
		if exposed:
			# Close the corners inside the existing lock footprint.
			draw_colored_polygon(bracket, line)
		draw_polyline(bracket, line, 2.5 * contact_scale, true)
		# Confirm damage at the corners, keeping even a distant hull visible.
		if hit > 0.0:
			draw_polyline(bracket, Color(Color.WHITE, hit), 3.5 * contact_scale, true)
	var center := Rect2(point, Vector2.ZERO)
	if progress >= 1.0 and not over_card(center.grow(radius + 8.0 * contact_scale)):
		var orbit := clock * 0.8
		for index in 3:
			var angle := orbit + index * TAU / 3.0
			draw_arc(point, radius + 7.0 * contact_scale, angle, angle + 0.6, 8, Color(color, 0.45), 1.2 * contact_scale, true)
	elif progress < 1.0 and not over_card(center.grow(radius + 10.0 * (1.0 - progress) + 2.0)):
		# The lock confirms with a ring that snaps inward.
		draw_arc(point, radius + 10.0 * (1.0 - progress), 0, TAU, 40, Color(color, 0.5 * (1.0 - progress)), 1.5, true)
	var bars := lock_meter_rect(point, radius)
	# The lock is the next symbol. Wait for the other ships' bounds before
	# drawing its meters, so they can't appear to belong to a passing hull.
	# An attached readout carries both meters itself.
	if not target_attached():
		priority_captions.append(draw_lock_bars.bind(bars, marker_symbols.size()))
	return radius


func lock_bars_clear(bars: Rect2, lock_index: int) -> bool:
	var area := bars.grow_individual(0, 0, 0, 6 * contact_scale)
	if over_card(area):
		return false
	for index in marker_symbols.size():
		if index != lock_index and marker_symbols[index].intersects(area):
			return false
	return true


func draw_lock_bars(bars: Rect2, lock_index: int) -> void:
	if not is_instance_valid(metered_target) or not metered_target.alive or not lock_bars_clear(bars, lock_index):
		return
	draw_rect(bars, Color(LINE, 0.8))
	draw_rect(Rect2(bars.position, Vector2(bars.size.x * target_shield.shown, bars.size.y)), CYAN)
	bars.position.y += 5 * contact_scale
	draw_rect(bars, Color(LINE, 0.8))
	draw_rect(Rect2(bars.position, Vector2(bars.size.x * target_hull.ghost, bars.size.y)), Color(1.0, 0.93, 0.85, 0.6))
	draw_rect(Rect2(bars.position, Vector2(bars.size.x * target_hull.shown, bars.size.y)), RED)


## Slide along the same edge, keeping the bearing and leaving room for the halo.
func clear_edge_point(point: Vector2, bounds: Rect2) -> Vector2:
	var horizontal := is_equal_approx(point.y, bounds.position.y) or is_equal_approx(point.y, bounds.end.y)
	var axis := Vector2.RIGHT if horizontal else Vector2.DOWN
	var span := bounds.size.x if horizontal else bounds.size.y
	for step in range(1 + 2 * ceili(span / 24.0)):
		var offset := ceilf(step / 2.0) * 24.0 * (1 if step % 2 == 1 else -1)
		var candidate := point + axis * offset
		var area := Rect2(candidate, Vector2.ZERO).grow(26.0)
		if bounds.grow(0.1).has_point(candidate) and not occupied(area):
			marker_labels.append(area)
			return candidate
	return Vector2.INF


## Filled chevron with a soft halo at the screen edge, pointing toward the contact.
func draw_edge_arrow(at: Vector2, direction: Vector2, color: Color, selected: bool) -> void:
	var length := 15.0 if selected else 11.0
	var side := direction.orthogonal() * length * 0.75
	draw_circle(at - direction * length * 0.5, length * 1.15, Color(color, 0.12))
	quad[0] = at
	quad[1] = at - direction * length + side
	quad[2] = at - direction * length * 0.55
	quad[3] = at - direction * length - side
	draw_colored_polygon(quad, color)


## Resolve collisions after projection: the world anchors move relative to one
## another as the camera turns, even when the numbers have different lanes.
func damage_position(point: Vector2, extent: Vector2) -> Vector2:
	var rect := Rect2(point - extent * 0.5, extent).grow(6.0)
	var start := rect.position.y
	# Every move clears at least one obstacle. Recheck all groups because
	# clearing a bracket can put the number on a caption directly above it.
	while rect.position.y >= maxf(0.0, start - 84.0 * contact_scale):
		var before := rect.position.y
		rect = lift_damage(rect, marker_symbols)
		rect = lift_damage(rect, marker_labels)
		rect = lift_damage(rect, damage_labels)
		if rect.position.y == before:
			damage_labels.append(rect)
			return rect.get_center()
	# Don't move an old hit so far that it appears to belong to another ship.
	return Vector2.INF


func lift_damage(rect: Rect2, obstacles: Array[Rect2]) -> Rect2:
	for obstacle in obstacles:
		if rect.intersects(obstacle):
			rect.position.y = obstacle.position.y - rect.size.y - 1.0
	return rect


## Stay close to the former lock. Leave the flash and the aiming point clear.
func destruction_rect(center: Vector2) -> Rect2:
	if not Rect2(Vector2.ZERO, size).has_point(center):
		return Rect2()
	var extent := font.get_string_size("DESTROYED", HORIZONTAL_ALIGNMENT_LEFT, -1, caption_pixels) + Vector2(16, 6)
	for direction in [Vector2.UP, Vector2.DOWN]:
		var point: Vector2 = center + direction * (50.0 * contact_scale + extent.y * 0.5)
		var rect := Rect2(point - extent * 0.5, extent)
		if caption_fits(rect, caption_bounds()):
			return rect
	return Rect2()


## Floating damage numbers, the hit marker on the locked target and kill confirmations.
func draw_combat_feedback() -> void:
	var camera := sector.player.camera
	if feedback.confirmation_time > 0.0 and not camera.is_position_behind(feedback.confirmation_world):
		var rect := destruction_rect(project(feedback.confirmation_world))
		if rect.has_area():
			marker_labels.append(rect)
			var alpha := minf(1.0, feedback.confirmation_time / 0.15)
			draw_rect(rect, Color(DAMAGE_OUTLINE, 0.9 * alpha))
			text_at(rect.position + Vector2(8, 3 + font.get_ascent(caption_pixels)), "DESTROYED", caption_pixels, Color(AMBER, alpha))
	for offset in HudFeedback.SIZE:
		var index := posmod(feedback.next - 1 - offset, HudFeedback.SIZE)
		var age := feedback.age[index]
		if age < 0.0 or feedback.opacity(index) <= 0.0 or camera.is_position_behind(feedback.world[index]):
			continue
		var box := feedback.box(index)
		var point := damage_position(project(feedback.world[index]) + box.get_center(), box.size)
		if point != Vector2.INF:
			draw_damage_number(point, index)
	if feedback.kill_time > 0.0 and not camera.is_position_behind(feedback.kill_world):
		var kill := feedback.kill_time / HudFeedback.KILL_TIME
		var center := project(feedback.kill_world)
		draw_arc(center, 18.0 + 34.0 * (1.0 - kill), 0, TAU, 40, Color(AMBER, kill * 0.8), 2.0, true)
		for corner: Vector2 in CORNERS:
			var direction := corner.normalized()
			draw_line(center + direction * 8.0, center + direction * 20.0, Color(RED, kill), 3.0, true)


## One pooled damage number, centered on `point`: a soft tinted glow, a drop
## shadow and a dark outline keep it legible over bright nebulae. Heavier hits
## and kills draw larger and brighter.
func draw_damage_number(point: Vector2, index: int) -> void:
	var pixels := maxi(8, roundi(feedback.sizes[index] * feedback.scale(index)))
	var weight := feedback.weight(index)
	var base := feedback.colors[index]
	var alpha := base.a * feedback.opacity(index)
	var fill := base.lerp(Color.WHITE, 0.03 + 0.32 * weight)
	fill.a = alpha
	var text := feedback.texts[index]
	var width := combat_digits.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var origin := (point + Vector2(-width * 0.5, HudFeedback.DIGIT_HEIGHT * pixels * 0.5)).round()
	var outline := maxi(4, roundi(pixels * 0.2))
	draw_string_outline(combat_digits, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, outline + 8, Color(base, alpha * (0.1 + 0.14 * weight)))
	draw_string_outline(combat_digits, origin + Vector2(1, 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, outline + 2, Color(0, 0, 0, alpha * 0.5))
	draw_string_outline(combat_digits, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, outline, Color(DAMAGE_OUTLINE, alpha * 0.92))
	draw_string(combat_digits, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, fill)


## Cache the imported hull in model space. Runtime additions such as the
## exhaust trail have no scene owner and must not stretch the brackets.
func projected_hull(ship: SpaceShip) -> Rect2:
	var model := ship.model
	if not is_instance_valid(model):
		return Rect2()
	var box := SectorVisuals.hull_bounds(model)
	if not box.has_volume():
		return Rect2()
	return projected_box(box, model.global_transform)


func projected_tower() -> Rect2:
	if sector.player.global_position.distance_to(Sector.STATION_POSITION) < Sector.REPAIR_RADIUS:
		return Rect2()
	var tower := projected_box(OUTPOST_TOWER, Transform3D(Basis.IDENTITY, Sector.STATION_POSITION))
	# Close approaches and oblique views must never reserve a large part of the HUD.
	if tower.size.x > size.x * 0.25 or tower.size.y > size.y * 0.45:
		return Rect2()
	return tower.intersection(Rect2(Vector2.ZERO, size))


func projected_box(box: AABB, transform_3d: Transform3D) -> Rect2:
	var rect := Rect2()
	for index in 8:
		var corner := transform_3d * box.get_endpoint(index)
		# A hull crossing the camera plane has no finite screen rectangle.
		if sector.player.camera.is_position_behind(corner):
			return Rect2()
		var point := project(corner)
		rect = Rect2(point, Vector2.ZERO) if index == 0 else rect.expand(point)
	return rect


func reserve_player_hull() -> void:
	var player := sector.player
	player_hull = projected_hull(player) if player.alive else Rect2()
	if player_hull.has_area():
		marker_symbols.append(player_hull)


## Test the nearest bracket edge against an ellipse so the empty corners
## around the wings stay usable. Keep the caption at its original bearing.
func contact_opacity(symbol: Rect2, hull: Rect2) -> float:
	if not player_hull.has_area():
		return 1.0
	var center := player_hull.get_center()
	var nearest := center.clamp(symbol.position, symbol.end)
	var offset := (nearest - center) / (player_hull.size * 0.5)
	var clearance := smoothstep(1.0, 1.18, offset.length())
	# Restore brackets as a nearby ship outgrows the minimum marker.
	var diameter := CONTACT_RADIUS * contact_scale * 2.0
	var nearby := smoothstep(diameter, diameter * 2.0, maxf(hull.size.x, hull.size.y))
	return maxf(clearance, nearby)


func marker_caption(point: Vector2, caption: String, color: Color, priority: bool, height := 0.0, contact_id := 0, side_symbol := Rect2()) -> void:
	var queue := priority_captions if priority else pending_captions
	queue.append(draw_marker_caption.bind(point, caption, color, priority, height, contact_id, side_symbol))


func draw_priority_captions() -> void:
	for caption in priority_captions:
		caption.call()
	priority_captions.clear()


func draw_pending_captions(include_feedback := false) -> void:
	draw_priority_captions()
	if include_feedback:
		draw_combat_feedback()
	for caption in pending_captions:
		caption.call()
	pending_captions.clear()
	above_last_frame = above_this_frame
	above_this_frame = {}


func draw_marker_caption(point: Vector2, caption: String, color: Color, priority: bool, height: float, contact_id: int, side_symbol: Rect2) -> void:
	var secondary := not priority and is_instance_valid(sector.target)
	var pixels := roundi(14 * contact_scale) if secondary else caption_pixels
	var text_size := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	var origin := Vector2(clampf(point.x - text_size.x * 0.5 - 5, 12, size.x - text_size.x - 22), point.y - 16)
	var rect := caption_rect(Rect2(origin, text_size + Vector2(12, 6)), priority, height, contact_id, side_symbol)
	if not rect.has_area() and not priority and side_symbol.has_area():
		caption = caption.trim_prefix("HOSTILE ")
		text_size = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
		rect = beside_contact(side_symbol, text_size + Vector2(12, 6), false)
	if not rect.has_area():
		return
	marker_labels.append(rect)
	if secondary:
		draw_rect(rect, Color(DAMAGE_OUTLINE, 0.72))
		color = color.lerp(MUTED, 0.35)
	else:
		draw_style_box(background, rect)
		draw_rect(Rect2(rect.position + Vector2(1, 4), Vector2(2, rect.size.y - 8)), color)
		if is_lock_caption(contact_id):
			color = color.lerp(INK, 0.35)
	text_at(rect.position + Vector2(7, 3 + font.get_ascent(pixels)), caption, pixels, color)


func is_lock_caption(contact_id: int) -> bool:
	return contact_id != 0 and is_instance_valid(sector.target) and contact_id == sector.target.get_instance_id()


func caption_bounds() -> Rect2:
	return Rect2(12, TOP_MARGIN, size.x - 24, size.y - TOP_MARGIN - BOTTOM_MARGIN - 8)


func caption_rect(preferred: Rect2, priority: bool, height := 0.0, contact_id := 0, side_symbol := Rect2()) -> Rect2:
	var bounds := caption_bounds()
	var try_sides := priority and side_symbol.has_area()
	# Don't bounce back to a newly opened row while the same side stays clear.
	if try_sides and lock_caption_side != 0:
		var previous := beside_contact(side_symbol, preferred.size, true)
		if previous.has_area():
			return previous
		try_sides = false
	var above_first := above_last_frame.has(contact_id)
	var rise := preferred.size.y + maxf(height, CONTACT_RADIUS * contact_scale * 2) + 8
	var fallback := Rect2()
	var fallback_above := false
	# Ordinary contacts get one alternative directly above their bracket.
	# A more distant caption could look like it belongs to a different ship.
	# Priority captions search farther and recheck all cards after each move.
	for step in range(2 + ceili(bounds.size.y / 28) * 2 if priority else 2):
		# Scenery alone must never send a lock or navigation cue to a distant row.
		if step == 2 and try_sides:
			var beside := beside_contact(side_symbol, preferred.size, true)
			if beside.has_area():
				return beside
		if step == 2 and fallback.has_area():
			if fallback_above and contact_id != 0:
				above_this_frame[contact_id] = true
			return fallback
		var above := (step % 2 == 1) != above_first
		var offset := floorf(step * 0.5) * 28
		if above:
			offset = -rise - offset
		var rect := Rect2(preferred.position + Vector2(0, offset), preferred.size)
		# Let a wide caption slide slightly along its bracket to clear the
		# crosshair. Keep the bracket over the middle half of the label.
		if priority and contact_id != 0 and step < 2:
			rect = tuck_caption(rect)
		elif reticle_bounds.has_area() and rect.grow(3).intersects(reticle_bounds):
			var left := rect.get_center().x < reticle_bounds.get_center().x
			var x := reticle_bounds.position.x - rect.size.x - 4 if left else reticle_bounds.end.x + 4
			if absf(x - rect.position.x) <= rect.size.x * 0.25:
				rect.position.x = x
		var over_tower := tower_bounds.has_area() and tower_bounds.intersects(rect.grow(4))
		# When the reticle blocks the station name, look farther down
		# instead of placing it across the tower and displacing ships.
		if over_tower and priority and contact_id == 0 and above:
			continue
		if over_tower and step < 2:
			if priority and not fallback.has_area() and caption_fits(rect, bounds):
				fallback = rect
				fallback_above = above
			# Keep guidance centred. Ships can sit beside the tower on the same row.
			if contact_id == 0 and priority:
				continue
			var travel := rect.size.x * 0.5 + rect.size.y * (4.0 if priority else 1.0)
			if is_lock_caption(contact_id):
				travel = rect.size.x * 0.42
			rect = beside_tower(rect, preferred.get_center().x, bounds, travel)
			if not rect.has_area():
				continue
		elif not caption_fits(rect, bounds):
			continue
		if above and contact_id != 0:
			above_this_frame[contact_id] = true
		return rect
	return Rect2()


func caption_fits(rect: Rect2, bounds: Rect2) -> bool:
	return bounds.encloses(rect) and not occupied(rect.grow(10.0)) and clear_of_symbols(rect)


## Keep the caption flush with its own bracket. Never slide it past another ship.
func beside_contact(symbol: Rect2, dimensions: Vector2, locked: bool) -> Rect2:
	var first := lock_caption_side if locked and lock_caption_side != 0 else 1
	var gap := 6.0 * contact_scale
	var rect := Rect2(symbol.get_center() - dimensions * 0.5, dimensions)
	if locked:
		# Use the upper half of the lock, away from the bars and player hull.
		rect.position.y = maxf(symbol.position.y, symbol.get_center().y - dimensions.y)
	for side: int in [first, -first]:
		rect.position.x = symbol.end.x + gap if side > 0 else symbol.position.x - dimensions.x - gap
		# A wing can skim the bottom of the label. Try the upper corner
		# before sending the lock below the player's entire silhouette.
		for row in (2 if locked else 1):
			var candidate := Rect2(rect.position - Vector2(0, row * dimensions.y), dimensions)
			if tower_bounds.has_area() and candidate.grow(4).intersects(tower_bounds):
				continue
			if not caption_fits(candidate, caption_bounds()):
				continue
			if locked:
				lock_caption_side = side
			elif not exposed_diamond_tip(symbol, side):
				continue
			return candidate
	if locked:
		lock_caption_side = 0
	return Rect2()


## A compact label needs an unambiguous tip, even if the label itself fits.
func exposed_diamond_tip(symbol: Rect2, side: int) -> bool:
	var tip := symbol.get_center() + Vector2(side * (symbol.size.x * 0.5 - contact_scale), 0)
	var found := false
	for other in marker_symbols:
		if other.has_point(tip):
			if found:
				return false
			found = true
	return found


func beside_tower(rect: Rect2, anchor_x: float, bounds: Rect2, travel: float) -> Rect2:
	var right_first := anchor_x >= tower_bounds.get_center().x
	for right in [right_first, not right_first]:
		rect.position.x = tower_bounds.end.x + 5 if right else tower_bounds.position.x - rect.size.x - 5
		if absf(rect.get_center().x - anchor_x) <= travel and caption_fits(rect, bounds):
			return rect
	return Rect2()


## Keep the lock next to its target when the player banks under it. The
## target must stay over the label, even at the limit of lateral travel.
func tuck_caption(rect: Rect2) -> Rect2:
	var origin := rect.position.x
	var center := rect.get_center().x
	for symbol in marker_symbols:
		if not symbol.intersects(rect.grow(3)):
			continue
		var left := symbol.get_center().x < center
		var x := symbol.end.x + 4 if left else symbol.position.x - rect.size.x - 4
		if absf(x - origin) <= rect.size.x * 0.42:
			rect.position.x = x
	return rect


func clear_of_symbols(rect: Rect2) -> bool:
	for symbol in marker_symbols:
		if symbol.intersects(rect.grow(3)):
			return false
	return true


## Whether a rect overlaps an instrument card, ignoring world captions.
func over_card(rect: Rect2) -> bool:
	for index in mini(cards_reserved, marker_labels.size()):
		if marker_labels[index].intersects(rect):
			return true
	return false


func occupied(rect: Rect2) -> bool:
	for damage in damage_labels:
		if damage.intersects(rect):
			return true
	for label: Rect2 in marker_labels:
		if label.intersects(rect):
			return true
	return false


func draw_gate_parts() -> void:
	for id: int in sector.loot.drops:
		var drop: Dictionary = sector.loot.drops[id]
		var carried: Dictionary = drop.get("parts", {})
		if carried.is_empty() or not sector.loot.is_presented(id):
			continue
		var parts := 0
		for gate_id: String in carried:
			parts += int(carried[gate_id])
		if parts > 0:
			var caption := "%d GATE PART%s" % [parts, "" if parts == 1 else "S"]
			marker(drop["position"], caption, GalaxyGates.info(carried.keys()[0])["glow"], false, null, false)


# One-line galaxy gate run status: wave and lives inside the arena, an invitation at M1.
func gate_status() -> String:
	var run: Dictionary = sector.session.combat.gate_summary if is_instance_valid(sector.session) else {}
	if not run.get("active", false):
		return ""
	var title: String = GalaxyGates.info(run["gate"])["name"].to_upper()
	if sector.map_id == int(run["map"]):
		if run["phase"] == "victory":
			return "%s CLEARED / RETURN THROUGH THE GATE" % title
		var wave := "WAVE %d OF %d" % [run["wave"], run["waves"]]
		if gate_countdown() >= 0.0:
			wave = "WAVE %d IN %d s" % [int(run["wave"]) + 1, ceili(gate_countdown())]
		return "%s / %s / %d LIVES" % [title, wave, run["lives"]]
	if sector.map_id == 0 and run.get("open", false):
		return "%s OPEN NEAR OUTPOST 01 / %d LIVES" % [title, run["lives"]] if run["lives"] > 0 else "%s OPEN / NO LIVES LEFT" % title
	return ""


## Seconds until the next gate wave, counted down locally from the last
## server update; -1 without a pending wave. Paused while the arena is empty.
func gate_countdown() -> float:
	var run: Dictionary = sector.session.combat.gate_summary if is_instance_valid(sector.session) else {}
	if not run.get("active", false) or float(run.get("countdown", -1.0)) < 0.0:
		return -1.0
	if run.get("paused", false):
		return float(run["countdown"])
	return maxf(0.0, float(run["countdown"]) - (Time.get_ticks_msec() - int(run.get("received", 0))) / 1000.0)


## Large centered countdown inside a gate arena before each wave.
func draw_gate_countdown() -> void:
	var seconds := gate_countdown()
	var run: Dictionary = sector.session.combat.gate_summary
	if seconds < 0.0 or sector.map_id != int(run.get("map", -1)):
		return
	var definition := GalaxyGates.info(run["gate"])
	var glow: Color = definition["glow"]
	var title := "WAVE %d OF %d" % [int(run["wave"]) + 1, int(run["waves"])]
	if int(run["wave"]) + 1 == int(run["waves"]):
		title = "FINAL WAVE / " + definition["boss_title"]
	var number := str(ceili(seconds))
	var center := Vector2(size.x * 0.5, size.y * 0.3)
	var title_width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var number_width := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, 84).x
	var box := Rect2(center - Vector2(maxf(title_width, 220) * 0.5 + 28, 70), Vector2(maxf(title_width, 220) + 56, 150))
	panel(box, glow, 1.2)
	draw_rect(Rect2(box.position + Vector2(12, 0), Vector2(box.size.x - 24, 2)), glow)
	text_at(Vector2(center.x - title_width * 0.5, box.position.y + 36), title, 26, glow)
	text_at(Vector2(center.x - number_width * 0.5, box.position.y + 118), number, 84, INK)
	var caption := "WAITING FOR PILOTS" if run.get("paused", false) else "ALIENS INCOMING"
	var caption_width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	text_at(Vector2(center.x - caption_width * 0.5, box.end.y - 8), caption, 14, Color(INK, 0.7))
	marker_labels.append(box)
