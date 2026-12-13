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
## It depends only on GameSettings, so GameBoot can load it without the game's
## script graph.

const SIZE := Vector2i(64, 64)
## Where proxies sit in front of the camera.
const STAGE_DISTANCE := 4.0
## GameSettings.warmup_effects() names and the Environment switches they turn on.
const PROPERTIES := {"ssao": "ssao_enabled", "ssil": "ssil_enabled", "ssr": "ssr_enabled",
	"bloom": "glow_enabled", "volumetric_fog": "volumetric_fog_enabled"}

## The pump GameBoot is rendering, if any; ShaderStager draws proxies in it.
static var current: ShaderPump

## Holds the proxies drawn this frame.
var stage: Node3D
var camera: Camera3D
## Effects still to switch on, one per frame, so their compiles spread out.
var effects_left: Array[String] = []


func _init(effects: Dictionary = {}) -> void:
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
	stage = Node3D.new()
	stage.name = "Stage"
	stage.position = Vector3(0.0, 0.0, -STAGE_DISTANCE)
	add_child(stage)


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


## Turns on the next effect; TAA is on from the first frame.
func _process(_delta: float) -> void:
	if not effects_left.is_empty():
		camera.environment.set(PROPERTIES[effects_left.pop_front()], true)


## Effects for this start: the saved settings, or this machine's recommended
## preset on a first start, plus every preset the warm-up will sweep.
static func start_effects() -> Dictionary:
	var settings := GameSettings.new()
	var config := ConfigFile.new()
	if config.load(GameSettings.PATH) == OK:
		settings.load_graphics(config)
		settings.normalize_antialiasing()
	else:
		settings.apply_preset(GameSettings.recommended_preset())
	return settings.warmup_effects()


static func environment(effects: Dictionary) -> Environment:
	var value := Environment.new()
	value.background_mode = Environment.BG_CLEAR_COLOR
	value.tonemap_mode = Environment.TONE_MAPPER_ACES
	for effect: String in PROPERTIES:
		value.set(PROPERTIES[effect], effects.get(effect, false))
	return value
