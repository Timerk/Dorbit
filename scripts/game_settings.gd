class_name GameSettings
extends RefCounted
## Device-local controls and display preferences. Audio retains its existing config file.

const PATH := "user://settings.cfg"
const RENDERER_PATH := "user://graphics-renderer.cfg"
const ANISOTROPY_SETTING := "rendering/textures/default_filters/anisotropic_filtering_level"
const RENDERING_METHOD_SETTING := "rendering/renderer/rendering_method"
const RENDERING_METHOD_KEY := "renderer/rendering_method"
const FILTERING_KEY := "textures/default_filters/anisotropic_filtering_level"
## Renderer choices and the Godot rendering methods they select at the next start.
const RENDERERS := {"cinematic": "forward_plus", "compatibility": "gl_compatibility"}
const DEFAULT_SENSITIVITY := 0.003
const MAX_FRAME_RATE := 1000
# Only supported menu values are accepted from device-local profiles.
const GRAPHICS_LEVELS := {
	"render_scale": [1.0, 0.85, 0.75, 0.5],
	"msaa_3d": [0, 1, 2, 3],
	"anisotropic_filtering": [0, 1, 2, 3, 4],
	"shadow_quality": [0, 1, 2, 3],
	"effects_quality": [0, 1, 2],
	# Off, TAA, FSR 2. Temporal modes need the Cinematic renderer.
	"temporal_aa": [0, 1, 2],
}
const GRAPHICS_BOOLEANS := ["fullscreen", "vsync", "show_performance", "bloom", "ssao",
	"ssil", "ssr", "volumetric_fog", "color_grade", "film_effects"]
## Quality presets set every image-quality option at once. The Compatibility
## renderer ignores the Cinematic-only options (temporal AA, SSIL, SSR and
## volumetric fog), so preset_values() gives it 2x MSAA where a preset relies
## on temporal antialiasing.
const PRESET_NAMES := ["Low", "Medium", "High", "Ultra"]
const PRESETS := [
	{"render_scale": 0.75, "msaa_3d": 0, "anisotropic_filtering": 1, "shadow_quality": 0, "effects_quality": 1,
		"temporal_aa": 0, "bloom": false, "ssao": false, "ssil": false, "ssr": false, "volumetric_fog": false,
		"color_grade": true, "film_effects": false},
	{"render_scale": 1.0, "msaa_3d": 1, "anisotropic_filtering": 2, "shadow_quality": 1, "effects_quality": 2,
		"temporal_aa": 0, "bloom": true, "ssao": true, "ssil": false, "ssr": false, "volumetric_fog": false,
		"color_grade": true, "film_effects": true},
	{"render_scale": 1.0, "msaa_3d": 1, "anisotropic_filtering": 3, "shadow_quality": 2, "effects_quality": 2,
		"temporal_aa": 1, "bloom": true, "ssao": true, "ssil": true, "ssr": false, "volumetric_fog": false,
		"color_grade": true, "film_effects": true},
	# Ultra adds what shows on screen (sharper four-split shadows, SSR on hulls,
	# sunlit dust shafts) to High. FSR 2 at native scale and full-size SSAO/SSIL
	# cost much more than TAA and half-size passes without a visible difference.
	{"render_scale": 1.0, "msaa_3d": 1, "anisotropic_filtering": 4, "shadow_quality": 3, "effects_quality": 2,
		"temporal_aa": 1, "bloom": true, "ssao": true, "ssil": true, "ssr": true, "volumetric_fog": true,
		"color_grade": true, "film_effects": true},
]
const ACTIONS := {
	"forward": "Move forward", "backward": "Move backward",
	"strafe_left": "Strafe left", "strafe_right": "Strafe right",
	"move_down": "Move down", "move_up": "Move up", "boost": "Boost",
	"steer": "Hold to steer", "select_target": "Select under cursor",
	"cycle_target": "Cycle target", "fire": "Toggle automatic fire", "repair": "Repair",
	"autopilot": "Toggle autopilot",
	"cruise": "Hold with thrust to cruise",
	"evade": "Evasive burst",
	"jump_gate": "Jump through nearby gate",
	"relay_jump": "Use local relay",
	"field_journal": "Discovery journal",
	"rocket": "Fire single rocket", "launcher": "Load / fire launcher",
	"quickslot_1": "Quickslot 1", "quickslot_2": "Quickslot 2",
	"quickslot_3": "Quickslot 3", "quickslot_4": "Quickslot 4",
	"quickslot_5": "Quickslot 5", "quickslot_6": "Quickslot 6",
	"quickslot_7": "Quickslot 7", "quickslot_8": "Quickslot 8",
	"quickslot_9": "Quickslot 9", "quickslot_10": "Quickslot 10",
}
# Negative codes denote mouse buttons; positive codes denote physical keys.
const DEFAULT_BINDINGS := {
	"forward": KEY_W, "backward": KEY_S, "strafe_left": KEY_A,
	"strafe_right": KEY_D, "move_down": KEY_Q, "move_up": KEY_E,
	"boost": KEY_SHIFT, "steer": -MOUSE_BUTTON_RIGHT, "select_target": -MOUSE_BUTTON_LEFT,
	"cycle_target": KEY_TAB, "fire": KEY_SPACE, "repair": KEY_R,
	"autopilot": KEY_P,
	"cruise": KEY_V,
	"evade": KEY_X,
	"jump_gate": KEY_J,
	"relay_jump": KEY_L, "field_journal": KEY_N,
	"rocket": KEY_F, "launcher": KEY_G,
	"quickslot_1": KEY_1, "quickslot_2": KEY_2, "quickslot_3": KEY_3,
	"quickslot_4": KEY_4, "quickslot_5": KEY_5, "quickslot_6": KEY_6,
	"quickslot_7": KEY_7, "quickslot_8": KEY_8, "quickslot_9": KEY_9,
	"quickslot_10": KEY_0,
}
const SHORTCUTS := {
	"pause_game": KEY_ESCAPE, "fullscreen": KEY_F11, "performance": KEY_F3,
	"quality": KEY_F4, "quit_game": KEY_F10, "resolution_down": KEY_F5,
	"resolution_up": KEY_F6, "multiplayer_menu": KEY_F7,
	"contracts": KEY_C, "station_shop": KEY_B, "ship_equipment": KEY_I,
	"sector_map": KEY_M, "netcode": KEY_F8,
}

var sensitivity: float = DEFAULT_SENSITIVITY
var bindings: Dictionary = DEFAULT_BINDINGS.duplicate()
## Controller buttons and stick response, in their own sections of the same file.
var gamepad := GamepadBindings.new()
## Accessibility: turns off menu transitions, idle motion and launch flashes.
var reduce_motion: bool = false
var fullscreen: bool = false
var vsync: bool = false
var frame_rate_limit: int = 0
var msaa_3d: int = 2
# Retain the F4 on/off shortcut and migrate profiles from the original boolean.
var low_quality: bool:
	get: return msaa_3d == 0
	set(value): msaa_3d = 0 if value else 2
var show_performance: bool = false
var resolution := Vector2i(1440, 900)
var render_scale: float = 1.0
var anisotropic_filtering: int = 0
var bloom: bool = false
var ssao: bool = false
var shadow_quality: int = 0
var effects_quality: int = 2
## Requested renderer; it takes effect at the next start. RENDERER_PATH is the
## only place it is stored, because Godot reads that file to pick the renderer.
var renderer: String = "cinematic"
var temporal_aa: int = 0
var ssil: bool = false
var ssr: bool = false
var volumetric_fog: bool = false
var color_grade: bool = true
var film_effects: bool = true
## Offline solo encounter: fly with the AI wingman bot. On by default so the
## browser showcase shows cooperative combat; it is always labelled as a bot.
var offline_wingman: bool = true
## Colour-blind palette, message text and camera shake, in their own section.
var accessibility := AccessibilityOptions.new()
## Flight HUD size as a multiple of its resolution-aware automatic size (HudScale).
var hud_scale: float = HudScale.AUTO
var save_failed: bool = false
## True when load_from() found no saved profile (a first start on this device).
var fresh: bool = false
# Displayed binding labels, cleared whenever any action binding is installed.
static var binding_labels: Dictionary[String, String] = {}
static var binding_revision := 0


func load_from(path: String = PATH) -> void:
	if path == PATH:
		load_renderer()
	var config := ConfigFile.new()
	fresh = config.load(path) != OK
	if fresh:
		return
	var value: Variant = config.get_value("controls", "sensitivity", sensitivity)
	if (value is float or value is int) and is_finite(float(value)):
		sensitivity = clampf(float(value), 0.0003, 0.009)
	for action: String in ACTIONS:
		value = config.get_value("bindings", action, bindings[action])
		if value is int and valid_binding(value):
			rebind(action, value)
	gamepad.load_from(config)
	value = config.get_value("interface", "reduce_motion", reduce_motion)
	if value is bool:
		reduce_motion = value
	load_graphics(config)
	value = config.get_value("graphics", "resolution", resolution)
	if value is Vector2i and value.x >= 960 and value.y >= 600:
		resolution = value
	value = config.get_value("graphics", "frame_rate_limit", frame_rate_limit)
	if value is int and value >= 0 and value <= MAX_FRAME_RATE:
		frame_rate_limit = value
	value = config.get_value("offline", "wingman", offline_wingman)
	if value is bool:
		offline_wingman = value
	value = config.get_value("interface", "hud_scale", hud_scale)
	if HudScale.valid_step(value):
		hud_scale = float(value)
	accessibility.load_from(config)
	normalize_antialiasing()


## The image-quality options of a loaded settings file; load_from() reads them
## with the rest. ShaderPump reads only these, before the game installs bindings.
func load_graphics(config: ConfigFile) -> void:
	var value: Variant
	for setting in GRAPHICS_BOOLEANS:
		value = config.get_value("graphics", setting, get(setting))
		if value is bool:
			set(setting, value)
	value = config.get_value("graphics", "low_quality", false)
	if value is bool:
		low_quality = value
	for setting: String in GRAPHICS_LEVELS:
		value = config.get_value("graphics", setting, get(setting))
		if setting == "render_scale":
			if (value is float or value is int) and float(value) in GRAPHICS_LEVELS[setting]:
				render_scale = float(value)
		elif value is int and value in GRAPHICS_LEVELS[setting]:
			set(setting, value)


## Reads the requested renderer from the startup override Godot itself uses.
## Without a saved choice the project default (Cinematic) applies.
func load_renderer(override_path: String = RENDERER_PATH) -> void:
	var startup := ConfigFile.new()
	if startup.load(override_path) != OK:
		return
	var method: Variant = startup.get_value("rendering", RENDERING_METHOD_KEY, "")
	for choice: String in RENDERERS:
		if method is String and RENDERERS[choice] == method:
			renderer = choice


func save(path: String = PATH) -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "sensitivity", sensitivity)
	config.set_value("interface", "reduce_motion", reduce_motion)
	for action: String in ACTIONS:
		config.set_value("bindings", action, bindings[action])
	gamepad.save_to(config)
	for setting in GRAPHICS_BOOLEANS + GRAPHICS_LEVELS.keys() + ["resolution", "frame_rate_limit"]:
		config.set_value("graphics", setting, get(setting))
	config.set_value("offline", "wingman", offline_wingman)
	config.set_value("interface", "hud_scale", hud_scale)
	accessibility.save_to(config)
	save_failed = config.save(path) != OK
	if path == PATH:
		save_failed = not save_startup() or save_failed


## Updates the startup override that Godot loads before the renderer starts:
## GLES3 captures the hardware sampler maximum then, and every renderer is
## chosen then. The file is rewritten only when one of its values changes, and
## other keys in it are kept. Browsers always use Compatibility through the
## project's web override, so they never store a renderer.
func save_startup(override_path: String = RENDERER_PATH) -> bool:
	var startup := ConfigFile.new()
	startup.load(override_path)
	var wanted := {FILTERING_KEY: anisotropic_filtering if anisotropic_filtering > 0 else 4}
	# Without a saved choice the project default (Cinematic) applies.
	if not OS.has_feature("web") and (renderer != "cinematic" or startup.has_section_key("rendering", RENDERING_METHOD_KEY)):
		wanted[RENDERING_METHOD_KEY] = RENDERERS[renderer]
	var changed := false
	for key: String in wanted:
		if not startup.has_section_key("rendering", key) or startup.get_value("rendering", key) != wanted[key]:
			startup.set_value("rendering", key, wanted[key])
			changed = true
	return not changed or startup.save(override_path) == OK


## The renderer actually running. Godot falls back to Compatibility when the
## device cannot create a Vulkan or Direct3D 12 device for Forward+.
static func active_renderer() -> String:
	return "cinematic" if RenderingServer.get_current_rendering_method() == "forward_plus" else "compatibility"


## The renderer this process was asked to start with: the saved override, the
## project default or a --rendering-method command-line choice.
static func startup_renderer() -> String:
	var method: String = ProjectSettings.get_setting(RENDERING_METHOD_SETTING, "gl_compatibility")
	for index in OS.get_cmdline_args().size() - 1:
		if OS.get_cmdline_args()[index] == "--rendering-method":
			method = OS.get_cmdline_args()[index + 1]
	return "cinematic" if method == "forward_plus" else "compatibility"


## Settings text for the renderer: requested (saved), startup (asked of Godot
## this run) and active (running). Cinematic requested and started but not
## active means Godot fell back because Forward+ could not start.
static func renderer_notice(requested: String, startup: String, active: String) -> String:
	var names := {"cinematic": "Cinematic", "compatibility": "Compatibility"}
	if startup == "cinematic" and active == "compatibility" and requested == "cinematic":
		return "Cinematic could not start on this device, so Compatibility is running. Effects marked Cinematic are unavailable."
	if requested != active:
		return "Restart to switch to %s (currently %s)." % [names[requested], names[active]]
	return "Active: %s." % names[active]


## First-start preset: Ultra on a high-end desktop graphics card, High on other
## dedicated GPUs, Medium on integrated or unknown GPUs.
static func recommended_preset() -> int:
	return adapter_preset(RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_type())


## The preset recommended_preset() picks for an adapter name and Vulkan/D3D12
## device type (OpenGL reports DEVICE_TYPE_OTHER, so there the name decides).
static func adapter_preset(adapter: String, device_type: int) -> int:
	# Only infer hardware from a name if the driver didn't classify it.
	if device_type != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU and not (device_type == RenderingDevice.DEVICE_TYPE_OTHER and discrete_adapter_name(adapter)):
		return 1
	return 3 if high_end_adapter_name(adapter) else 2


## OpenGL drivers do not report the adapter type, so Compatibility recognises
## desktop graphics cards by name: GeForce, Radeon RX/Pro, Intel Arc, Quadro.
## Integrated parts ("AMD Radeon(TM) Graphics", Vega, Intel UHD/Iris, Arc in a
## Core Ultra's "Arc Graphics") stay on Medium.
static func discrete_adapter_name(adapter: String) -> bool:
	var name := adapter.to_lower()
	for integrated: String in ["radeon(tm) graphics", "radeon graphics", "vega", "uhd", "iris", "arc(tm) graphics", "arc graphics", "780m", "760m", "680m", "660m"]:
		if integrated in name:
			return false
	var pattern := RegEx.create_from_string("geforce|quadro|nvidia rtx|radeon (\\(tm\\) )?(rx|pro)|intel\\(r\\) arc|intel arc")
	return pattern.search(name) != null


## Conservative desktop shortlist based on the RX 6800's measured headroom
## at 1440p. Mobile parts using similar names have different power budgets.
static func high_end_adapter_name(adapter: String) -> bool:
	var name := adapter.to_lower()
	for mobile: String in ["laptop", "mobile", "max-q", "notebook"]:
		if mobile in name:
			return false
	var pattern := RegEx.create_from_string("(geforce rtx ?(30|40|50)[789]0(ti)?|radeon (\\(tm\\) )?rx ?(6800|6900|6950|7800|7900|9070)(xtx?)?)(?![0-9a-z])")
	return pattern.search(name) != null


## A preset's values on the running renderer.
static func preset_values(index: int) -> Dictionary:
	var values: Dictionary = PRESETS[index].duplicate()
	if active_renderer() != "cinematic" and values.temporal_aa > 0 and values.msaa_3d == 0:
		values.msaa_3d = 1
	return values


## Index into PRESETS when every image-quality option matches it, otherwise -1
## (Custom). Values saved on the other renderer still count as that preset.
func preset_index() -> int:
	for index in PRESETS.size():
		for values: Dictionary in [preset_values(index), PRESETS[index]]:
			if matches(values):
				return index
	return -1


func matches(values: Dictionary) -> bool:
	for setting: String in values:
		if get(setting) != values[setting]:
			return false
	return true


func apply_preset(index: int) -> void:
	var values := preset_values(index)
	for setting: String in values:
		set(setting, values[setting])
	normalize_antialiasing()


## FSR 2 resolves antialiasing itself and cannot combine with MSAA, so on the
## Cinematic renderer it owns the MSAA setting.
func fsr2_active() -> bool:
	return temporal_aa == 2 and active_renderer() == "cinematic"


func normalize_antialiasing() -> void:
	if fsr2_active():
		msaa_3d = 0


## The highest preset the graphics warm-up compiles at start-up: this
## machine's recommendation, or this preset if higher.
func warmup_ceiling() -> int:
	return maxi(recommended_preset(), preset_index())


## Effects the warm-up may draw at start-up on the Cinematic renderer: every
## preset up to warmup_ceiling() (and FSR 2 once a TAA preset is included, see
## RenderPipeline.warmup_variants) and these settings themselves.
func warmup_effects() -> Dictionary:
	var ceiling := warmup_ceiling()
	var effects := {"temporal": temporal_aa > 0 or ceiling >= 2, "bloom": bloom, "ssao": ssao, "ssil": ssil,
		"ssr": ssr, "volumetric_fog": volumetric_fog}
	for index in clampi(ceiling, 0, PRESETS.size() - 1) + 1:
		var values: Dictionary = PRESETS[index]
		effects.temporal = effects.temporal or values.temporal_aa > 0
		for effect: String in ["bloom", "ssao", "ssil", "ssr", "volumetric_fog"]:
			effects[effect] = effects[effect] or values[effect]
	return effects


static func startup_filtering_level() -> int:
	return int(ProjectSettings.get_setting(ANISOTROPY_SETTING, 4))


static func valid_binding(code: int) -> bool:
	if code < 0:
		return -code in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]
	return code != KEY_NONE and code not in SHORTCUTS.values() and not OS.get_keycode_string(code).is_empty()


# Swapping prevents duplicate actions and keeps every action bound.
func rebind(action: String, code: int) -> void:
	if not ACTIONS.has(action) or not valid_binding(code):
		return
	var previous: int = bindings[action]
	for other: String in ACTIONS:
		if other != action and bindings[other] == code:
			bindings[other] = previous
			install_binding(other, previous)
	bindings[action] = code
	install_binding(action, code)


func reset_controls() -> void:
	sensitivity = DEFAULT_SENSITIVITY
	bindings = DEFAULT_BINDINGS.duplicate()
	gamepad.reset()
	configure_input()


func configure_input() -> void:
	for action: String in bindings:
		install_binding(action, bindings[action])
	for action: String in SHORTCUTS:
		install_binding(action, SHORTCUTS[action])


static func install_binding(action: String, code: int) -> void:
	# Every binding change passes here; HUD text caches compare the revision.
	binding_labels.clear()
	binding_revision += 1
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	Input.action_release(action)
	InputMap.action_erase_events(action)
	if code < 0:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = -code as MouseButton
		InputMap.action_add_event(action, mouse)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = code as Key
		InputMap.action_add_event(action, key)
		# Remote/accessibility input can supply only a logical key.
		var logical := InputEventKey.new()
		logical.keycode = code as Key
		InputMap.action_add_event(action, logical)


static func binding_text(action: String) -> String:
	var label: String = binding_labels.get(action, "")
	if label.is_empty():
		label = binding_label(action)
		binding_labels[action] = label
	return label


## The prompt for an action on the device used last.
static func binding_label(action: String) -> String:
	if GamepadInput.active and (GamepadBindings.STICKS.has(action) or action in GamepadBindings.VIA_MENU or ACTIONS.has(action) or action == "sector_map"):
		var button := GamepadInput.bindings.label(action)
		return button if not button.is_empty() else "(unbound)"
	return key_label(action)


static func key_label(action: String) -> String:
	if action == HudLayout.ACTION:
		return HudLayout.CHORD
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return "?"
	var event := events[0]
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT: return "LMB"
			MOUSE_BUTTON_RIGHT: return "RMB"
			MOUSE_BUTTON_MIDDLE: return "MMB"
			MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
	if event is InputEventKey:
		var key: String = event.as_text_physical_keycode()
		# The keyboard's own name for it, as every menu shows it.
		return "Esc" if key == "Escape" else key
	return event.as_text()
