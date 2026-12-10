extends "res://tests/encounter_test.gd"
## Renderer choice, presets and Cinematic settings. Use an isolated APPDATA
## profile; run once, then again with -- --restart.


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	await sync_physics()
	var menu := sector.settings_menu
	menu.sync_controls()
	var environment := (sector.get_node("WorldEnvironment") as WorldEnvironment).environment
	if "--restart" in OS.get_cmdline_user_args():
		check(ProjectSettings.get_setting(GameSettings.RENDERING_METHOD_SETTING) == "gl_compatibility", "The saved Compatibility choice loads before the renderer starts")
		check(GameSettings.startup_renderer() == "compatibility", "Startup reports the requested Compatibility renderer")
		check(sector.settings.renderer == "compatibility" and menu.renderer.selected == 1, "The renderer choice survives restarting")
		check(sector.settings.preset_index() == 3 and menu.preset.selected == 3, "The Ultra preset survives restarting")
		check(sector.settings.ssil and sector.settings.ssr and sector.settings.volumetric_fog and sector.settings.temporal_aa == 2, "Cinematic options survive restarting")
		# Leave the profile on the desktop default for later runs.
		select(menu.renderer, 0)
		var override := ConfigFile.new()
		check(override.load(GameSettings.RENDERER_PATH) == OK and override.get_value("rendering", "renderer/rendering_method") == "forward_plus", "Choosing Cinematic saves Forward+ for the next start")
		await finish()
		return

	var defaults := GameSettings.new()
	check(defaults.renderer == "cinematic", "Desktop profiles default to the Cinematic renderer")
	check(not defaults.ssil and not defaults.ssr and not defaults.volumetric_fog and defaults.temporal_aa == 0, "Expensive Cinematic effects default to off without a preset")
	check(defaults.color_grade and defaults.film_effects, "The colour grade and film layer default to on")
	check(ProjectSettings.get_setting("rendering/renderer/rendering_method.web") == "gl_compatibility", "The browser build keeps the Compatibility renderer")
	check(ProjectSettings.get_setting("rendering/rendering_device/fallback_to_opengl3"), "Devices without Vulkan or Direct3D 12 fall back to Compatibility")

	# Renderer status covers the active path, a pending restart and a fallback.
	check(GameSettings.renderer_notice("cinematic", "cinematic", "cinematic") == "Active: Cinematic.", "Active Cinematic is reported")
	check(GameSettings.renderer_notice("compatibility", "cinematic", "cinematic").begins_with("Restart to switch to Compatibility"), "Choosing Compatibility asks for a restart")
	check(GameSettings.renderer_notice("cinematic", "compatibility", "compatibility").begins_with("Restart to switch to Cinematic"), "Choosing Cinematic asks for a restart")
	check(GameSettings.renderer_notice("cinematic", "cinematic", "compatibility").begins_with("Cinematic could not start"), "A Forward+ start that fell back is explained")
	check(GameSettings.renderer_notice("compatibility", "cinematic", "compatibility") == "Active: Compatibility.", "Choosing Compatibility after a fallback clears the warning")

	# Presets round-trip and any later change reads as Custom.
	for index in GameSettings.PRESETS.size():
		select(menu.preset, index)
		var loaded := GameSettings.new()
		loaded.load_from()
		check(loaded.preset_index() == index and menu.preset.selected == index, "%s preset applies and saves" % GameSettings.PRESET_NAMES[index])
		check(environment.glow_enabled == loaded.bloom and environment.ssao_enabled == loaded.ssao, "%s preset updates the live environment" % GameSettings.PRESET_NAMES[index])
	check(menu.graphics_options.temporal_aa.selected == 2 and menu.graphics_toggles.ssr.button_pressed, "Ultra shows its options in the menu")
	if GameSettings.active_renderer() == "cinematic":
		check(environment.ssil_enabled and environment.ssr_enabled and environment.volumetric_fog_enabled, "Ultra enables SSIL, SSR and volumetric light")
		check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and root.msaa_3d == Viewport.MSAA_DISABLED, "FSR 2 replaces MSAA")
		check(environment.tonemap_mode == Environment.TONE_MAPPER_ACES and environment.glow_blend_mode == Environment.GLOW_BLEND_MODE_MIX, "Cinematic uses ACES and energy-conserving bloom")
		check(not menu.graphics_toggles.ssil.disabled, "Cinematic effects are available on Forward+")
	check(environment.adjustment_enabled and environment.adjustment_color_correction is ImageTexture3D, "The colour grade applies a generated 3D LUT")
	var post := sector.get_node("FilmPost") as FilmPost
	check(post.layer > (sector.get_node("SunFlare") as SunFlare).layer and post.layer < 1, "The film layer sits above the sun flare and below the HUD")
	menu.graphics_toggles.film_effects.button_pressed = false
	check(not post.enabled, "Film effects toggle off immediately")
	check(sector.settings.preset_index() == -1 and menu.preset.selected == GameSettings.PRESET_NAMES.size(), "Changing an option after a preset shows Custom")
	menu.graphics_toggles.film_effects.button_pressed = true
	check(sector.settings.preset_index() == 3, "Restoring the option matches Ultra again")
	menu.graphics_toggles.color_grade.button_pressed = false
	check(environment.adjustment_color_correction == null, "The colour grade toggles off immediately")
	menu.graphics_toggles.color_grade.button_pressed = true

	# The LUT is close to identity: a grade, not a recolour.
	var lut := RenderPipeline.grade_lut()
	check(lut.get_width() == RenderPipeline.LUT_SIZE and lut.get_depth() == RenderPipeline.LUT_SIZE, "The grade LUT has the expected size")
	for sample: Color in [Color(0.5, 0.5, 0.5), Color(0.1, 0.2, 0.6), Color(0.9, 0.8, 0.3)]:
		var graded := RenderPipeline.grade(sample)
		check(absf(graded.r - sample.r) < 0.03 and absf(graded.g - sample.g) < 0.03 and absf(graded.b - sample.b) < 0.03, "The grade shifts colours by under 3%")

	# Isolated hangar previews keep MSAA while flight relies on temporal AA.
	check(RenderPipeline.preview_msaa(root) == Viewport.MSAA_2X or GameSettings.active_renderer() != "cinematic", "The hangar keeps 2x MSAA under FSR 2")

	# Malformed renderer values keep the default.
	var invalid := ConfigFile.new()
	for value: Variant in ["vulkan", 1, true, ""]:
		invalid.set_value("graphics", "renderer", value)
		invalid.set_value("graphics", "temporal_aa", 7)
		invalid.set_value("graphics", "ssil", "yes")
		invalid.save("user://invalid-renderer.cfg")
		var loaded := GameSettings.new()
		loaded.load_from("user://invalid-renderer.cfg")
		check(loaded.renderer == "cinematic" and loaded.temporal_aa == 0 and not loaded.ssil, "Malformed renderer value %s is rejected" % str(value))
		check(not loaded.fresh, "A saved profile is not treated as a first start")
	var missing := GameSettings.new()
	missing.load_from("user://no-such-profile.cfg")
	check(missing.fresh, "A missing profile is a first start")
	check(GameSettings.recommended_preset() in [1, 2], "First starts recommend Medium or High")

	select(menu.renderer, 1)
	var override := ConfigFile.new()
	check(override.load(GameSettings.RENDERER_PATH) == OK and override.get_value("rendering", "renderer/rendering_method") == "gl_compatibility", "Choosing Compatibility saves the startup override")
	check(override.has_section_key("rendering", "textures/default_filters/anisotropic_filtering_level"), "The override keeps the filtering startup value")
	check(menu.renderer_status.text.begins_with("Restart") or GameSettings.active_renderer() == "compatibility", "The menu shows that the renderer applies after restarting")
	select(menu.preset, 3)
	await finish()


func select(choice: OptionButton, index: int) -> void:
	choice.select(index)
	choice.item_selected.emit(index)


func finish() -> void:
	print("Renderer checks: %d passed, %d failed" % [checks - failures, failures])
	for voice in sector.audio.voices:
		voice.stop()
	await create_timer(0.1).timeout
	sector.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
