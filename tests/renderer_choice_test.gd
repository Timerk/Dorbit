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
		check(sector.settings.ssil and sector.settings.ssr and sector.settings.volumetric_fog and sector.settings.temporal_aa == 1, "Cinematic options survive restarting")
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
	if OS.has_feature("windows"):
		check(ProjectSettings.get_setting_with_override("rendering/rendering_device/vsync/frame_queue_size") == 3, "Windows uses the flight frame queue at startup")
		var device := RenderingServer.get_rendering_device()
		if device != null:
			check(device.get_frame_delay() == 3, "The active rendering device uses the Windows frame queue")

	# Renderer status covers the active path, a pending restart and a fallback.
	check(GameSettings.renderer_notice("cinematic", "cinematic", "cinematic") == "Active: Cinematic.", "Active Cinematic is reported")
	check(GameSettings.renderer_notice("compatibility", "cinematic", "cinematic").begins_with("Restart to switch to Compatibility"), "Choosing Compatibility asks for a restart")
	check(GameSettings.renderer_notice("cinematic", "compatibility", "compatibility").begins_with("Restart to switch to Cinematic"), "Choosing Cinematic asks for a restart")
	check(GameSettings.renderer_notice("cinematic", "cinematic", "compatibility").begins_with("Cinematic could not start"), "A Forward+ start that fell back is explained")
	check(GameSettings.renderer_notice("compatibility", "cinematic", "compatibility") == "Active: Compatibility.", "Choosing Compatibility after a fallback clears the warning")

	# Compatibility recognises graphics cards by name, since OpenGL reports no adapter type.
	for adapter: String in ["AMD Radeon RX 6800", "NVIDIA GeForce RTX 4060 Laptop GPU", "Intel(R) Arc(TM) A770 Graphics", "Radeon Pro W6600", "Quadro P2000"]:
		check(GameSettings.discrete_adapter_name(adapter), "%s counts as a dedicated GPU" % adapter)
	for adapter: String in ["AMD Radeon(TM) Graphics", "AMD Radeon Vega 8 Graphics", "Intel(R) UHD Graphics 620", "Intel(R) Iris(R) Xe Graphics", "Intel(R) Arc(TM) Graphics", "AMD Radeon 780M", "llvmpipe (LLVM 15.0.7, 256 bits)", ""]:
		check(not GameSettings.discrete_adapter_name(adapter), "%s counts as integrated" % adapter)

	var other := RenderingDevice.DEVICE_TYPE_OTHER
	for adapter: String in ["AMD Radeon RX 6800", "Radeon RX 7900XTX", "NVIDIA GeForce RTX 4070 Ti", "GeForce RTX 3080"]:
		check(GameSettings.adapter_preset(adapter, other) == 3, "%s defaults to Ultra on desktop" % adapter)
	for adapter: String in ["Radeon RX 6800M", "AMD Radeon RX 7600", "GeForce RTX 4080 Laptop GPU", "GeForce RTX 3070 Max-Q", "GeForce RTX 4060", "Quadro P2000"]:
		check(GameSettings.adapter_preset(adapter, other) == 2, "%s stays on High" % adapter)
	check(GameSettings.adapter_preset("Unknown", RenderingDevice.DEVICE_TYPE_DISCRETE_GPU) == 2, "Unlisted dedicated GPUs keep High")
	check(GameSettings.adapter_preset("Unknown", other) == 1, "Unknown adapters keep Medium")
	check(GameSettings.adapter_preset("Radeon RX 6800", RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU) == 1, "An explicit integrated device type wins over the name")

	# Presets round-trip and any later change reads as Custom.
	for index in GameSettings.PRESETS.size():
		await select_preset(menu, index)
		var loaded := GameSettings.new()
		loaded.load_from()
		check(loaded.preset_index() == index and menu.preset.selected == index, "%s preset applies and saves" % GameSettings.PRESET_NAMES[index])
		check(environment.glow_enabled == loaded.bloom and environment.ssao_enabled == loaded.ssao, "%s preset updates the live environment" % GameSettings.PRESET_NAMES[index])
		check(loaded.lightweight_ssao == (index == 1), "Only Medium selects lightweight SSAO")
		check(menu.graphics_toggles.lightweight_ssao.disabled == (not loaded.ssao or not RenderPipeline.cinematic()), "The SSAO mode requires active Cinematic occlusion")
		if index == 1:
			var old := ConfigFile.new()
			old.load(GameSettings.PATH)
			old.erase_section_key("graphics", "lightweight_ssao")
			var legacy := GameSettings.new()
			legacy.load_graphics(old)
			check(legacy.preset_index() == 1, "Existing Medium profiles still match Medium")
			menu.graphics_toggles.lightweight_ssao.button_pressed = false
			loaded.load_from()
			check(not loaded.lightweight_ssao and loaded.ssao and loaded.preset_index() == -1, "Detailed SSAO can be saved independently of Medium")
	check(menu.graphics_options.temporal_aa.selected == 1 and menu.graphics_toggles.ssr.button_pressed, "Ultra shows its options in the menu")
	check(not menu.compile_status.visible, "The compiling notice clears after a preset change")
	if GameSettings.active_renderer() == "cinematic":
		check(root.use_taa and root.msaa_3d == Viewport.MSAA_2X and root.scaling_3d_mode != Viewport.SCALING_3D_MODE_FSR2, "Ultra uses TAA with 2x MSAA, not FSR 2 at native scale")
		# FSR 2 owns antialiasing: the MSAA selector shows Off and is disabled.
		select(menu.graphics_options.temporal_aa, 2)
		check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and root.msaa_3d == Viewport.MSAA_DISABLED, "FSR 2 replaces MSAA")
		check(menu.quality.disabled and menu.quality.selected == 0 and sector.settings.msaa_3d == 0, "FSR 2 disables the MSAA selector, which shows Off")
		var key := InputEventAction.new()
		key.action = "quality"
		key.pressed = true
		sector._unhandled_input(key)
		check(sector.settings.msaa_3d == 2 and sector.settings.temporal_aa == 1 and root.msaa_3d == Viewport.MSAA_4X, "F4 under FSR 2 turns MSAA on and hands temporal AA to TAA")
		menu.sync_controls()
		check(not menu.quality.disabled and menu.graphics_options.temporal_aa.selected == 1, "The menu reflects the F4 change")
		select(menu.graphics_options.temporal_aa, 2)
		check(sector.settings.msaa_3d == 0 and menu.quality.selected == 0 and menu.quality.disabled, "Choosing FSR 2 turns MSAA off visibly")
		select(menu.graphics_options.temporal_aa, 1)
		select(menu.quality, 1)
		check(sector.settings.preset_index() == 3, "Ultra is restored after the round trip")
	# Ultra's 2x MSAA also antialiases Compatibility, which ignores temporal AA.
	var compatibility_ultra := GameSettings.PRESETS[3].duplicate()
	check(compatibility_ultra.msaa_3d == 1 and compatibility_ultra.temporal_aa == 1, "Ultra uses TAA with 2x MSAA")
	if GameSettings.active_renderer() == "cinematic":
		check(environment.ssil_enabled and environment.ssr_enabled and environment.volumetric_fog_enabled, "Ultra enables SSIL, SSR and volumetric light")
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
	check((environment.adjustment_color_correction == null) == (GameSettings.active_renderer() == "cinematic"), "The colour grade toggles off immediately; Compatibility keeps its parity LUT")
	menu.graphics_toggles.color_grade.button_pressed = true

	# The LUT is close to identity: a grade, not a recolour.
	var lut := RenderPipeline.grade_lut(true, true)
	check(lut.get_width() == RenderPipeline.LUT_SIZE and lut.get_depth() == RenderPipeline.LUT_SIZE, "The grade LUT has the expected size")
	check(RenderPipeline.grade_lut(true, false) == null, "Cinematic without the grade needs no LUT")
	check(RenderPipeline.grade_lut(false, false) is ImageTexture3D and RenderPipeline.grade_lut(false, true) != RenderPipeline.grade_lut(true, true), "Compatibility always applies its parity LUT")
	# Parity lifts Compatibility's blacks toward Forward+'s navy and deepens its
	# pale cyan nebula, but warm colours keep their hue.
	var black := RenderPipeline.compatibility_parity(Color.BLACK)
	check(black.b > 0.01 and black.b > black.r, "Parity lifts the blacks toward navy")
	var cyan := RenderPipeline.compatibility_parity(Color(0.55, 0.75, 0.85))
	check(cyan.r < 0.5 and saturation(cyan) > saturation(Color(0.55, 0.75, 0.85)), "Parity deepens the pale cyan nebula")
	check(RenderPipeline.compatibility_parity(Color.WHITE).is_equal_approx(Color.WHITE), "Parity keeps white")
	# Subtle changes in the grey runway must not produce blue rings under the pad lights.
	for value: float in [0.35, 0.5, 0.65]:
		var neutral := RenderPipeline.compatibility_parity(Color(value, value, value))
		var paint := RenderPipeline.compatibility_parity(Color(value + 0.01, value, value - 0.01))
		check(saturation(neutral) < 0.02, "Parity keeps mid-grey paint neutral at %s" % value)
		check(absf(paint.b - neutral.b) < 0.02 and absf(paint.r - neutral.r) < 0.02, "Small paint variations stay subtle at %s" % value)
	for warm: Color in [Color(0.3, 0.2, 0.12), Color(0.12, 0.07, 0.04), Color(0.8, 0.25, 0.15)]:
		var held := RenderPipeline.compatibility_parity(warm)
		check(absf(held.h - warm.h) < 0.01 and absf(saturation(held) - saturation(warm)) < 0.02, "Parity keeps the hue of warm colours such as rock and alien hulls (%s -> %s)" % [warm, held])
	for sample: Color in [Color(0.5, 0.5, 0.5), Color(0.1, 0.2, 0.6), Color(0.9, 0.8, 0.3)]:
		var graded := RenderPipeline.grade(sample)
		check(absf(graded.r - sample.r) < 0.03 and absf(graded.g - sample.g) < 0.03 and absf(graded.b - sample.b) < 0.03, "The grade shifts colours by under 3%")

	# Isolated hangar previews keep MSAA while flight relies on temporal AA.
	check(RenderPipeline.preview_msaa(root) == Viewport.MSAA_2X or GameSettings.active_renderer() != "cinematic", "The hangar keeps 2x MSAA under FSR 2")

	# The startup override is the only record of the renderer choice.
	var stale := ConfigFile.new()
	stale.set_value("graphics", "renderer", "compatibility")
	stale.save("user://stale-settings.cfg")
	var from_settings := GameSettings.new()
	from_settings.load_from("user://stale-settings.cfg")
	check(from_settings.renderer == "cinematic", "A renderer key in settings.cfg is ignored")
	var startup := ConfigFile.new()
	for value: Variant in ["vulkan", 1, true, ""]:
		startup.set_value("rendering", GameSettings.RENDERING_METHOD_KEY, value)
		startup.save("user://invalid-renderer.cfg")
		var loaded := GameSettings.new()
		loaded.load_renderer("user://invalid-renderer.cfg")
		check(loaded.renderer == "cinematic", "Malformed renderer value %s keeps Cinematic" % str(value))
	startup.set_value("rendering", GameSettings.RENDERING_METHOD_KEY, "gl_compatibility")
	startup.save("user://invalid-renderer.cfg")
	var compatible := GameSettings.new()
	compatible.load_renderer("user://invalid-renderer.cfg")
	check(compatible.renderer == "compatibility", "A saved Compatibility choice loads from the override")
	# Saving leaves an unchanged override alone and keeps unrelated keys.
	startup.clear()
	startup.set_value("rendering", GameSettings.FILTERING_KEY, 4)
	startup.set_value("display", "window/size/mode", 0)
	startup.save("user://startup-test.cfg")
	var writer := GameSettings.new()
	writer.anisotropic_filtering = 0
	var before := FileAccess.get_modified_time("user://startup-test.cfg")
	check(writer.save_startup("user://startup-test.cfg"), "An unchanged override saves successfully")
	startup.load("user://startup-test.cfg")
	check(not startup.has_section_key("rendering", GameSettings.RENDERING_METHOD_KEY), "The default renderer is not written into an override without a choice")
	check(FileAccess.get_file_as_string("user://startup-test.cfg").contains("window/size/mode"), "Unrelated override keys are kept")
	writer.renderer = "compatibility"
	writer.save_startup("user://startup-test.cfg")
	startup.load("user://startup-test.cfg")
	check(startup.get_value("rendering", GameSettings.RENDERING_METHOD_KEY) == "gl_compatibility" and startup.has_section_key("display", "window/size/mode"), "A renderer change rewrites only its key")
	check(before > 0, "The override test file exists")
	var invalid := ConfigFile.new()
	invalid.set_value("graphics", "temporal_aa", 7)
	invalid.set_value("graphics", "ssil", "yes")
	invalid.save("user://invalid-renderer-settings.cfg")
	var malformed := GameSettings.new()
	malformed.load_from("user://invalid-renderer-settings.cfg")
	check(malformed.temporal_aa == 0 and not malformed.ssil and not malformed.fresh, "Malformed Cinematic options keep their defaults")
	var missing := GameSettings.new()
	missing.load_from("user://no-such-profile.cfg")
	check(missing.fresh, "A missing profile is a first start")
	check(GameSettings.recommended_preset() in [1, 2, 3], "First starts recommend Medium, High or Ultra")

	select(menu.renderer, 1)
	var override := ConfigFile.new()
	check(override.load(GameSettings.RENDERER_PATH) == OK and override.get_value("rendering", "renderer/rendering_method") == "gl_compatibility", "Choosing Compatibility saves the startup override")
	check(override.has_section_key("rendering", "textures/default_filters/anisotropic_filtering_level"), "The override keeps the filtering startup value")
	check(menu.renderer_status.text.begins_with("Restart") or GameSettings.active_renderer() == "compatibility", "The menu shows that the renderer applies after restarting")
	await select_preset(menu, 3)
	await finish()


func select_preset(menu: SettingsMenu, index: int) -> void:
	menu.preset.select(index)
	await menu.select_preset(index)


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


func saturation(color: Color) -> float:
	var peak := maxf(color.r, maxf(color.g, color.b))
	return 0.0 if peak <= 0.0 else (peak - minf(color.r, minf(color.g, color.b))) / peak
