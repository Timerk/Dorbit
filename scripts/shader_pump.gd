class_name ShaderPump
extends SubViewport
## A tiny, empty 3D view that GameBoot renders every frame behind the boot
## screen on Forward+ (see ShaderStager for the whole scheme).
##
## Forward+ compiles a material's shaders when a 3D render first processes
## geometry using it, visible or not, and the staged sector setup draws no 3D
## view of its own. This view's render keeps that processing going each frame,
## so the materials ShaderStager hands back compile a few per frame instead of
## all in the sector's first drawn frame.
##
## Its camera also uses, in GameBoot's first frames, every effect the graphics
## warm-up will draw (TAA, SSAO, SSIL, SSR...). Forward+ compiles extra shader
## variants for every existing material the first time a render needs TAA's
## motion vectors or another such pass; doing it before the loads have created
## the sector's materials keeps that from queueing one large compile.
##
## Once a staged setup has compiled every material for this game version,
## driver and set of effects, RECORD_PATH says so and later starts skip
## staging. From the shader cache, the whole compile took about
## 4 s of one frame on an integrated GPU, and spreading it slowed the loads and
## setup steps around it by more than that. On high-end Windows Vulkan GPUs
## a small TAA view can prepare motion vectors without restaging geometry.
##
## It depends only on GameSettings, so GameBoot can load it without the game's
## script graph.

const SIZE := Vector2i(64, 64)
## Where proxies sit in front of the camera.
const STAGE_DISTANCE := 4.0
## GameSettings.warmup_effects() names and the Environment switches they turn on.
const PROPERTIES := {"ssao": "ssao_enabled", "ssil": "ssil_enabled", "ssr": "ssr_enabled",
	"bloom": "glow_enabled", "volumetric_fog": "volumetric_fog_enabled"}
## Shared with BrowserWarmup's record of swept variants.
const RECORD_PATH := "user://shader-warmup.cfg"

## Only the full pump registers here. ShaderStager draws proxies in it.
static var current: ShaderPump

## Holds the proxies drawn this frame.
var stage: Node3D
var camera: Camera3D
## Effects still to switch on, one per frame, so their compiles spread out.
var effects_left: Array[String] = []
## The effects this pump compiles for.
var effects: Dictionary = {}


func _init(start: Dictionary = {}, staging := true) -> void:
	effects = start
	name = "ShaderPump"
	size = SIZE
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	use_taa = effects.get("temporal", false)
	camera = Camera3D.new()
	camera.environment = environment({})
	for effect: String in PROPERTIES:
		if effects.get(effect, false):
			effects_left.append(effect)
	add_child(camera)
	if not staging:
		# Let the loading screen draw once before preparing motion vectors.
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	stage = Node3D.new()
	stage.name = "Stage"
	stage.position = Vector3(0.0, 0.0, -STAGE_DISTANCE)
	add_child(stage)


func _enter_tree() -> void:
	if stage != null:
		current = self
	else:
		RenderingServer.frame_post_draw.connect(begin_warm_view, CONNECT_ONE_SHOT)


func begin_warm_view() -> void:
	render_target_update_mode = SubViewport.UPDATE_ONCE


func _exit_tree() -> void:
	if current == self:
		current = null


## Turns on the next effect; TAA is on from the first frame.
func _process(_delta: float) -> void:
	if not effects_left.is_empty():
		camera.environment.set(PROPERTIES[effects_left.pop_front()], true)


## Effects for this start: the saved settings, or this machine's recommended
## preset on a first start, plus every preset the warm-up will sweep.
static func for_start() -> ShaderPump:
	var settings := GameSettings.new()
	var config := ConfigFile.new()
	if config.load(GameSettings.PATH) == OK:
		settings.load_graphics(config)
		settings.normalize_antialiasing()
	else:
		settings.apply_preset(GameSettings.recommended_preset())
	var desktop := OS.has_feature("windows") and RenderingServer.get_current_rendering_driver_name() == "vulkan" and GameSettings.recommended_preset() == 3
	return for_effects(settings.warmup_effects(), settings.temporal_aa, desktop)


static func for_effects(start: Dictionary, temporal_aa: int, warm_taa: bool) -> ShaderPump:
	if not compiled(start):
		return ShaderPump.new(start)
	# The sweep includes TAA even on some Off and FSR 2 configurations.
	if warm_taa and temporal_aa == 1:
		return ShaderPump.new({"temporal": true}, false)
	return null


static func environment(enabled: Dictionary) -> Environment:
	var value := Environment.new()
	value.background_mode = Environment.BG_CLEAR_COLOR
	value.tonemap_mode = Environment.TONE_MAPPER_ACES
	for effect: String in PROPERTIES:
		value.set(PROPERTIES[effect], enabled.get(effect, false))
	return value


## Changes whenever the cached shaders and pipelines may no longer apply.
static func cache_key() -> String:
	return "|".join([Engine.get_version_info().string, RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(), ",".join(OS.get_video_adapter_driver_info()),
		str(ProjectSettings.get_setting("application/config/version", ""))])


static func staged_key(start: Dictionary) -> String:
	var names: PackedStringArray = []
	for effect: String in start:
		if start[effect]:
			names.append(effect)
	names.sort()
	return cache_key() + "|" + ",".join(names)


## A staged setup has already compiled every material for these effects.
static func compiled(start: Dictionary) -> bool:
	var record := ConfigFile.new()
	return record.load(RECORD_PATH) == OK and record.get_value("staged", "key", "") == staged_key(start)


## Records a finished staged setup, keeping BrowserWarmup's swept variants.
static func record_compiled(start: Dictionary) -> void:
	var record := ConfigFile.new()
	record.load(RECORD_PATH)
	record.set_value("staged", "key", staged_key(start))
	record.save(RECORD_PATH)
