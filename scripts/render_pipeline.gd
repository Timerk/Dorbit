class_name RenderPipeline
extends RefCounted
## Renderer-specific lighting, grading and post-processing for the flight view.
## Forward+ ("Cinematic") adds ACES tonemapping, HDR bloom, SSAO/SSIL, SSR,
## volumetric light shafts, temporal antialiasing and soft sun shadows. The
## Compatibility renderer (browser and fallback) uses the same tonemapper and a
## parity LUT so its sky and hulls sit close to the Cinematic look.

const LUT_SIZE := 32
const POST_SHADER := preload("res://shaders/film_post.gdshader")
const SHADOW_SIZES := [1024, 2048, 4096]
const SHADOW_DISTANCES := [180.0, 300.0, 500.0]
const COOL_HAZE := Color("8fb4d6")
const SUN_SCATTER := 1.4

## Per-channel output curves (17 points over 0..1) that move the Compatibility
## image onto the Cinematic one. They come from histogram-matching the cool and
## neutral pixels of both renderers' gallery captures (Forward+ at High) after
## the sector art rebuild: Compatibility lacked Forward+'s blurred-bloom navy
## lift in the shadows, and its nebula read brighter and paler cyan.
const COMPATIBILITY_CURVES := [
	[0.000, 0.016, 0.051, 0.090, 0.129, 0.161, 0.196, 0.243, 0.302, 0.380, 0.463, 0.573, 0.686, 0.769, 0.827, 0.915, 1.000],
	[0.008, 0.086, 0.133, 0.176, 0.216, 0.251, 0.286, 0.322, 0.361, 0.400, 0.447, 0.502, 0.580, 0.706, 0.800, 0.925, 1.000],
	[0.024, 0.153, 0.208, 0.259, 0.302, 0.341, 0.376, 0.408, 0.443, 0.475, 0.510, 0.553, 0.612, 0.698, 0.800, 0.929, 1.000],
]

static var _luts: Dictionary[String, ImageTexture3D] = {}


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
		settings.ssao_radius = 1.25
		settings.ssao_intensity = 1.8
		settings.ssao_power = 1.4
		settings.ssao_detail = 0.85
		settings.ssao_light_affect = 0.25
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
		settings.volumetric_fog_albedo = COOL_HAZE
		settings.volumetric_fog_anisotropy = 0.78
		settings.volumetric_fog_length = 420.0
		settings.volumetric_fog_detail_spread = 1.6
		settings.volumetric_fog_ambient_inject = 0.0
		settings.volumetric_fog_gi_inject = 0.0
		settings.volumetric_fog_sky_affect = 0.0
		settings.volumetric_fog_temporal_reprojection_enabled = true
		settings.volumetric_fog_temporal_reprojection_amount = 0.9
		settings.adjustment_contrast = 1.05
		settings.adjustment_saturation = 1.08
	else:
		# Tonemapper parity with Cinematic; the parity LUT does the rest, so the
		# Compatibility adjustments stay neutral.
		settings.tonemap_mode = Environment.TONE_MAPPER_ACES
		settings.tonemap_exposure = 1.15
		settings.tonemap_white = 6.0
	settings.adjustment_enabled = true


## Treat the distant planet as an area source at infinity. Update the existing
## sky radiance once on entry, never when the pilot or camera moves.
static func configure_planet_light(sector: Node3D, theme: Dictionary) -> void:
	var world := sector.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world == null:
		return
	var sky := world.environment.sky.sky_material as ShaderMaterial
	var center: Vector3 = theme["planet"]
	var tint: Color = theme["atmosphere"]
	sky.set_shader_parameter("planet_axis", center.normalized())
	sky.set_shader_parameter("planet_radius", theme["radius"] / center.length())
	sky.set_shader_parameter("planet_tint", tint.lerp(Color.WHITE, 0.32))


static func configure_sun(sun: DirectionalLight3D) -> void:
	if cinematic():
		sun.light_angular_distance = 0.6
		sun.light_volumetric_fog_energy = SUN_SCATTER
		sun.shadow_blur = 1.0
		sun.directional_shadow_blend_splits = true


## Applies the device's current image-quality preferences to the live sector.
## Sector.apply_graphics() applies the viewport part first (apply_viewport).
## shadow_filter false keeps the current soft-shadow filter quality: changing it
## makes Forward+ drop every compiled pipeline of every material (each one
## recompiles on its next draw), so the warm-up sweep keeps the player's.
static func apply(world: WorldEnvironment, sun: DirectionalLight3D, preferences: GameSettings, shadow_filter: bool = true) -> void:
	var environment := world.environment
	var full := cinematic()
	environment.glow_enabled = preferences.bloom
	environment.ssao_enabled = preferences.ssao
	environment.ssil_enabled = full and preferences.ssil
	environment.ssr_enabled = full and preferences.ssr
	environment.volumetric_fog_enabled = full and preferences.volumetric_fog
	apply_grade(world, preferences)
	if full:
		# Half-size medium-quality passes at every level. Full-size high quality
		# made Ultra much slower with no difference visible in the gallery.
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true, 0.5, 4, 50.0, 300.0)
	sun.shadow_enabled = preferences.shadow_quality > 0
	if full:
		# Low skips the search for distance-dependent penumbrae.
		sun.light_angular_distance = 0.0 if preferences.shadow_quality == 1 else 0.6
	if sun.shadow_enabled:
		var level := preferences.shadow_quality - 1
		# Reserve the first cascade for nearby hulls and their contact shadows.
		sun.directional_shadow_split_1 = 0.045 if level == 2 else 0.14
		sun.shadow_normal_bias = 1.0
		sun.shadow_bias = 0.05
		RenderingServer.directional_shadow_atlas_set_size(SHADOW_SIZES[level], true)
		# Low uses the whole atlas in one pass. Keep the two near/far
		# cascades on Compatibility, where the shader already uses a fixed filter.
		if full and level == 0:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		elif level == 2:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = SHADOW_DISTANCES[level]
		if full and shadow_filter:
			RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][level])
	var post := world.get_parent().get_node_or_null("FilmPost") as FilmPost
	if post != null:
		post.enabled = preferences.film_effects


## Applies image-quality preferences to a sector's viewport and environment
## only, without window or preview changes. The warm-up uses it to draw other
## presets' pipelines for a frame each and then to restore the player's own.
static func apply_view(sector: Node3D, preferences: GameSettings, shadow_filter: bool = true) -> void:
	var viewport := sector.get_viewport()
	apply_viewport(viewport, preferences)
	viewport.anisotropic_filtering_level = preferences.anisotropic_filtering as Viewport.AnisotropicFiltering
	var world := sector.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var sun := sector.get_node_or_null("Sun") as DirectionalLight3D
	if world != null and sun != null:
		apply(world, sun, preferences, shadow_filter)


## Settings whose effect pipelines a desktop start may compile behind the menu,
## by name: the presets up to `highest` on the running renderer (Low covers
## FSR 1) and, on Cinematic once a TAA preset is included, FSR 2, which no
## preset uses.
static func warmup_variants(highest: int) -> Dictionary[String, GameSettings]:
	var variants: Dictionary[String, GameSettings] = {}
	for index in clampi(highest, 0, GameSettings.PRESETS.size() - 1) + 1:
		var preset := GameSettings.new()
		preset.apply_preset(index)
		variants[GameSettings.PRESET_NAMES[index].to_lower()] = preset
	if cinematic() and highest >= 2:
		var fsr2 := GameSettings.new()
		fsr2.apply_preset(highest)
		fsr2.temporal_aa = 2
		fsr2.normalize_antialiasing()
		fsr2.render_scale = 0.75
		variants["fsr2"] = fsr2
	return variants


## Antialiasing and upscaling. Temporal modes are Forward+ only.
static func apply_viewport(viewport: Viewport, preferences: GameSettings) -> void:
	var full := cinematic()
	var fsr2 := full and preferences.temporal_aa == 2
	# FSR 2 resolves its own antialiasing and does not combine with MSAA.
	viewport.msaa_3d = Viewport.MSAA_DISABLED if fsr2 else preferences.msaa_3d as Viewport.MSAA
	viewport.scaling_3d_scale = preferences.render_scale
	if not full:
		return
	# FSR 2 and TAA never overlap, even between two setters: Godot warns and
	# disables TAA when both are on (the warm-up sweep goes from FSR 2 back to TAA).
	var taa := preferences.temporal_aa == 1
	if not taa:
		viewport.use_taa = false
	viewport.use_debanding = true
	if fsr2:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	elif preferences.render_scale < 1.0:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	else:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	if taa:
		viewport.use_taa = true
	# Restores detail softened by TAA, FSR 2 and lower render scales (0 = sharpest).
	viewport.fsr_sharpness = 0.35


## Sample count for isolated 3D previews (the hangar), which have no temporal
## history: they keep 2x MSAA while the flight view relies on TAA or FSR 2.
static func preview_msaa(viewport: Viewport) -> Viewport.MSAA:
	if viewport.msaa_3d == Viewport.MSAA_DISABLED and (viewport.use_taa or viewport.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2):
		return Viewport.MSAA_2X
	return viewport.msaa_3d


static func apply_grade(world: WorldEnvironment, preferences: GameSettings) -> void:
	var sector := world.get_parent() as Sector
	var ash := not cinematic() and sector != null and sector.map_id == 3
	world.environment.adjustment_color_correction = grade_lut(cinematic(), preferences.color_grade, ash)


## The colour-correction LUT for a renderer, or null when it would be identity.
## Cinematic applies only the optional split-tone grade; Compatibility always
## applies its parity curves after it. Built once in code; no LUT file ships.
static func grade_lut(full: bool, split_tone: bool, ash := false) -> ImageTexture3D:
	if full and not split_tone:
		return null
	var key := "%s-%s-%s" % [full, split_tone, ash]
	if _luts.has(key):
		return _luts[key]
	var layers: Array[Image] = []
	for b in LUT_SIZE:
		var image := Image.create_empty(LUT_SIZE, LUT_SIZE, false, Image.FORMAT_RGB8)
		for g in LUT_SIZE:
			for r in LUT_SIZE:
				# Texel centres: the renderer samples the LUT with linear filtering.
				var color := Color((r + 0.5) / LUT_SIZE, (g + 0.5) / LUT_SIZE, (b + 0.5) / LUT_SIZE)
				if split_tone:
					color = grade(color)
				if not full:
					color = compatibility_parity(color, ash)
				image.set_pixel(r, g, color)
		layers.append(image)
	var lut := ImageTexture3D.new()
	lut.create(Image.FORMAT_RGB8, LUT_SIZE, LUT_SIZE, LUT_SIZE, false, layers)
	_luts[key] = lut
	return lut


## The curves match the blue nebula and black space, which fill most of every
## view. Applied alone they also lifted blue into every dark warm pixel, so
## brown asteroids read grey and the red alien hull salmon. Preserve the hue
## of warm colours and neutral paint while retaining the lift in deep space.
static func compatibility_parity(color: Color, ash := false) -> Color:
	var curved := Color()
	for channel in 3:
		curved[channel] = parity_curve(channel, color[channel])
	var luma := color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722
	if luma <= 0.0:
		return curved
	var lifted := 0.0
	for channel in 3:
		lifted += parity_curve(channel, luma) * [0.2126, 0.7152, 0.0722][channel]
	var held := Color(color.r, color.g, color.b) * (lifted / luma)
	held = Color(clampf(held.r, 0.0, 1.0), clampf(held.g, 0.0, 1.0), clampf(held.b, 0.0, 1.0))
	# Frontier needs the same luminance lift without the blue nebula's navy shadows.
	if ash:
		return held
	var peak := maxf(color.r, maxf(color.g, color.b))
	# Blend across cool hues. A narrow ramp through grey turns subtle changes
	# in the deck texture into blue bands as the bay lighting falls off.
	var preserve := smoothstep(-0.34, -0.02, (color.r - color.b) / maxf(peak, 0.02))
	return curved.lerp(held, preserve * smoothstep(0.0, 0.06, luma))


static func parity_curve(channel: int, value: float) -> float:
	var curve: Array = COMPATIBILITY_CURVES[channel]
	var position := clampf(value, 0.0, 1.0) * (curve.size() - 1)
	var index := mini(int(position), curve.size() - 2)
	return lerpf(curve[index], curve[index + 1], position - index)


## A subtle filmic split-tone: cool shadows and warm highlights.
static func grade(color: Color) -> Color:
	var luma := color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722
	var shadows := 1.0 - smoothstep(0.0, 0.45, luma)
	var highlights := smoothstep(0.45, 1.0, luma)
	var toned := Vector3(color.r, color.g, color.b)
	toned += Vector3(-0.012, 0.004, 0.018) * shadows
	toned += Vector3(0.02, 0.008, -0.016) * highlights
	toned = toned.clamp(Vector3.ZERO, Vector3.ONE)
	return Color(toned.x, toned.y, toned.z)
