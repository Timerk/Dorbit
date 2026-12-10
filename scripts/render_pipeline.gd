class_name RenderPipeline
extends RefCounted
## Renderer-specific lighting, grading and post-processing for the flight view.
## Forward+ ("Cinematic") adds ACES tonemapping, HDR bloom, SSAO/SSIL, SSR,
## volumetric light shafts, temporal antialiasing and soft sun shadows. The
## Compatibility renderer (browser and fallback) keeps its cheaper Filmic look
## with the shared colour adjustments.

const LUT_SIZE := 32
const POST_SHADER := preload("res://shaders/film_post.gdshader")
const SHADOW_SIZES := [1024, 2048, 4096]
const SHADOW_DISTANCES := [180.0, 300.0, 500.0]

static var _grade_lut: ImageTexture3D


static func cinematic() -> bool:
	return GameSettings.active_renderer() == "cinematic"


## Renderer-independent tuning applied once when the environment is created.
static func configure_environment(settings: Environment) -> void:
	if cinematic():
		# ACES keeps space black and the nebula contrasty while rolling off the
		# sun, engine and laser cores. AgX was compared and lifted the blacks.
		settings.tonemap_mode = Environment.TONE_MAPPER_ACES
		settings.tonemap_exposure = 1.15
		settings.tonemap_white = 6.0
		# Energy-conserving lens bloom: a small share of the blurred HDR image
		# replaces the sharp one, so only very bright sources visibly spread.
		settings.glow_blend_mode = Environment.GLOW_BLEND_MODE_MIX
		settings.glow_mix = 0.05
		settings.glow_hdr_threshold = 0.0
		settings.glow_hdr_scale = 2.0
		settings.glow_intensity = 1.0
		settings.glow_strength = 1.0
		settings.glow_bloom = 0.0
		settings.glow_normalized = true
		for level in range(1, 8):
			settings.set("glow_levels/%d" % level, [0.0, 0.2, 0.6, 1.0, 0.9, 0.6, 0.3][level - 1])
		settings.ssao_radius = 2.5
		settings.ssao_intensity = 1.6
		settings.ssao_power = 1.4
		settings.ssao_detail = 0.6
		settings.ssao_light_affect = 0.15
		settings.ssil_radius = 6.0
		settings.ssil_intensity = 0.9
		settings.ssil_normal_rejection = 1.0
		settings.ssr_max_steps = 48
		settings.ssr_fade_in = 0.12
		settings.ssr_fade_out = 2.5
		settings.ssr_depth_tolerance = 0.6
		# Faint forward-scattering dust: the sun's direction picks up a soft
		# glow and occluders cast shafts. The sky itself stays untouched.
		settings.volumetric_fog_density = 0.0003
		settings.volumetric_fog_albedo = Color("8fb4d6")
		settings.volumetric_fog_anisotropy = 0.78
		settings.volumetric_fog_length = 420.0
		settings.volumetric_fog_detail_spread = 1.6
		settings.volumetric_fog_ambient_inject = 0.0
		settings.volumetric_fog_gi_inject = 0.0
		settings.volumetric_fog_sky_affect = 0.0
		settings.volumetric_fog_temporal_reprojection_enabled = true
		settings.volumetric_fog_temporal_reprojection_amount = 0.9
	settings.adjustment_enabled = true
	settings.adjustment_contrast = 1.05 if cinematic() else 1.04
	settings.adjustment_saturation = 1.08 if cinematic() else 1.05


static func configure_sun(sun: DirectionalLight3D) -> void:
	if cinematic():
		# The angular size produces PCSS-style penumbrae that widen with distance
		# from the occluder; Compatibility ignores it.
		sun.light_angular_distance = 0.6
		sun.light_volumetric_fog_energy = 1.4
		sun.shadow_blur = 1.0
		sun.directional_shadow_blend_splits = true


## Applies the device's current image-quality preferences to the live sector.
## Sector.apply_graphics() applies the viewport part first (apply_viewport).
static func apply(world: WorldEnvironment, sun: DirectionalLight3D, preferences: GameSettings) -> void:
	var environment := world.environment
	var full := cinematic()
	environment.glow_enabled = preferences.bloom
	environment.ssao_enabled = preferences.ssao
	environment.ssil_enabled = full and preferences.ssil
	environment.ssr_enabled = full and preferences.ssr
	environment.volumetric_fog_enabled = full and preferences.volumetric_fog
	environment.adjustment_color_correction = grade_lut() if preferences.color_grade else null
	if full:
		# Half-size screen-space passes keep the cost down; the highest shadow
		# level (Ultra) also runs them at full size and quality.
		var ultra := preferences.shadow_quality == 3
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH if ultra else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, not ultra, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_HIGH if ultra else RenderingServer.ENV_SSIL_QUALITY_MEDIUM, not ultra, 0.5, 4, 50.0, 300.0)
	sun.shadow_enabled = preferences.shadow_quality > 0
	if sun.shadow_enabled:
		var level := preferences.shadow_quality - 1
		RenderingServer.directional_shadow_atlas_set_size(SHADOW_SIZES[level], true)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if preferences.shadow_quality == 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = SHADOW_DISTANCES[level]
		if full:
			RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][level])
	var post := world.get_parent().get_node_or_null("FilmPost") as FilmPost
	if post != null:
		post.enabled = preferences.film_effects


## Antialiasing and upscaling. Temporal modes are Forward+ only.
static func apply_viewport(viewport: Viewport, preferences: GameSettings) -> void:
	var full := cinematic()
	var fsr2 := full and preferences.temporal_aa == 2
	# FSR 2 resolves its own antialiasing and does not combine with MSAA.
	viewport.msaa_3d = Viewport.MSAA_DISABLED if fsr2 else preferences.msaa_3d as Viewport.MSAA
	if not full and preferences.temporal_aa > 0 and preferences.msaa_3d == 0:
		# Compatibility has no temporal antialiasing; keep edges smoothed instead.
		viewport.msaa_3d = Viewport.MSAA_2X
	viewport.scaling_3d_scale = preferences.render_scale
	if not full:
		return
	viewport.use_taa = preferences.temporal_aa == 1
	viewport.use_debanding = true
	if fsr2:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	elif preferences.render_scale < 1.0:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	else:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	# Restores detail softened by TAA, FSR 2 and lower render scales (0 = sharpest).
	viewport.fsr_sharpness = 0.35


## Sample count for isolated 3D previews (the hangar), which have no temporal
## history: they keep 2x MSAA while the flight view relies on TAA or FSR 2.
static func preview_msaa(viewport: Viewport) -> Viewport.MSAA:
	if viewport.msaa_3d == Viewport.MSAA_DISABLED and (viewport.use_taa or viewport.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2):
		return Viewport.MSAA_2X
	return viewport.msaa_3d


## A subtle filmic split-tone: cool shadows and warm highlights. Built once in code so no LUT file ships with the game.
static func grade_lut() -> ImageTexture3D:
	if _grade_lut != null:
		return _grade_lut
	var layers: Array[Image] = []
	for b in LUT_SIZE:
		var image := Image.create_empty(LUT_SIZE, LUT_SIZE, false, Image.FORMAT_RGB8)
		for g in LUT_SIZE:
			for r in LUT_SIZE:
				# Texel centres: the renderer samples the LUT with linear filtering.
				image.set_pixel(r, g, grade((Color(r, g, b) + Color(0.5, 0.5, 0.5)) / float(LUT_SIZE)))
		layers.append(image)
	_grade_lut = ImageTexture3D.new()
	_grade_lut.create(Image.FORMAT_RGB8, LUT_SIZE, LUT_SIZE, LUT_SIZE, false, layers)
	return _grade_lut


static func grade(color: Color) -> Color:
	var luma := color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722
	var shadows := 1.0 - smoothstep(0.0, 0.45, luma)
	var highlights := smoothstep(0.45, 1.0, luma)
	var toned := Vector3(color.r, color.g, color.b)
	toned += Vector3(-0.012, 0.004, 0.018) * shadows
	toned += Vector3(0.02, 0.008, -0.016) * highlights
	toned = toned.clamp(Vector3.ZERO, Vector3.ONE)
	return Color(toned.x, toned.y, toned.z)
