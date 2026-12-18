extends "res://tests/encounter_test.gd"
## Use an isolated APPDATA profile; then --restart and --filter-restart 2, 3, 4.


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	await sync_physics()
	var menu := sector.settings_menu
	menu.sync_controls()
	var environment := (sector.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sun := sector.get_node("Sun") as DirectionalLight3D
	if "--filter-restart" in OS.get_cmdline_user_args():
		var level := int(OS.get_cmdline_user_args()[-1])
		check(GameSettings.startup_filtering_level() == level, "Saved %dx filtering config loads before renderer initialization" % (1 << level))
		check(sector.settings.anisotropic_filtering == level and root.anisotropic_filtering_level == level, "Restart applies the selected filtering level")
		check(not "Restart" in menu.filtering_status.text, "Applied filtering does not show a pending restart")
		if level < 4:
			select_option(menu, "anisotropic_filtering", level + 1)
		else:
			sector.settings = GameSettings.new()
			sector.apply_graphics(false)
			sector.settings.save()
		await finish()
		return
	if "--restart" in OS.get_cmdline_user_args():
		check(sector.settings.frame_rate_limit == 72 and Engine.max_fps == 72 and menu.frame_rate_limit.text == "72", "Typed frame rate limit survives restart and applies at startup")
		check(is_equal_approx(root.scaling_3d_scale, 0.75), "Render scale is applied after restarting")
		check(root.anisotropic_filtering_level == Viewport.ANISOTROPY_2X and GameSettings.startup_filtering_level() == 1, "2x filtering loads before the renderer starts")
		check(root.msaa_3d == Viewport.MSAA_2X and menu.quality.selected == 1, "2x MSAA is applied and selected after restarting")
		check(not "Restart" in menu.filtering_status.text, "Applied 2x filtering clears the pending notice")
		check(environment.glow_enabled and environment.ssao_enabled, "Bloom and SSAO are applied after restarting")
		check(sun.shadow_enabled and sun.directional_shadow_max_distance == 500.0, "Shadow quality is applied after restarting")
		check(sector.settings.effects_quality == 1, "Effects quality survives restarting")
		select_option(menu, "anisotropic_filtering", 2)
		await finish()
		return

	check(is_equal_approx(root.scaling_3d_scale, 1.0) and root.anisotropic_filtering_level == Viewport.ANISOTROPY_DISABLED, "Older profiles retain native rendering and disabled filtering")
	check(not environment.glow_enabled and not environment.ssao_enabled and not sun.shadow_enabled, "New environment effects default to off")
	check(sector.settings.effects_quality == 2, "Existing combat effects remain enabled by default")
	menu.open()
	menu.tabs.current_tab = 2
	check(sector.settings.frame_rate_limit == 0 and Engine.max_fps == 0 and menu.frame_rate_limit.text == "0", "Older profiles default to unlimited frame rate")
	for value: int in [30, 144, 0, GameSettings.MAX_FRAME_RATE]:
		menu.frame_rate_limit.text = str(value)
		menu.frame_rate_limit.text_submitted.emit(str(value))
		var saved := GameSettings.new()
		saved.load_from()
		check(Engine.max_fps == value and saved.frame_rate_limit == value, "FPS %d applies to the engine and saves on Enter" % value)
	menu.frame_rate_limit.text = " 60 "
	menu.frame_rate_limit.focus_exited.emit()
	check(Engine.max_fps == 60 and menu.frame_rate_limit.text == "60", "Leaving the field applies and normalizes typed FPS")
	for text: String in ["", "-1", "60.5", "abc", "1001", "999999999999999999999999"]:
		menu.frame_rate_limit.text = text
		menu.frame_rate_limit.text_submitted.emit(text)
		var saved := GameSettings.new()
		saved.load_from()
		check(Engine.max_fps == 60 and saved.frame_rate_limit == 60 and menu.frame_rate_help.text.begins_with("Enter"), "Invalid FPS '%s' retains the last valid limit with feedback" % text)
	menu.sync_controls()
	check(menu.frame_rate_limit.text == "60", "Reopening settings reflects the saved limit")
	for enabled in [true, false]:
		menu.vsync.button_pressed = enabled
		check(Engine.max_fps == 60, "Changing VSync preserves the frame rate limit")
	sector.dedicated_server = true
	sector.settings.frame_rate_limit = 30
	sector.apply_graphics(false)
	check(Engine.max_fps == 60, "Dedicated server graphics do not apply a device frame rate cap")
	sector.dedicated_server = false
	sector.settings.frame_rate_limit = 60
	menu.frame_rate_limit.text = "72"
	menu.dismiss()
	check(Engine.max_fps == 72, "Closing settings commits pending valid FPS text")
	menu.open()
	menu.tabs.current_tab = 2
	for setting: String in GameSettings.GRAPHICS_LEVELS:
		var choice := menu.graphics_options[setting]
		for index in range(choice.item_count):
			select_option(menu, setting, index)
			var loaded := GameSettings.new()
			loaded.load_from()
			check(loaded.get(setting) == GameSettings.GRAPHICS_LEVELS[setting][index], "%s choice %d saves immediately" % [setting, index])
			if setting == "msaa_3d":
				check(root.msaa_3d == index and sector.low_quality == (index == 0), "Antialiasing choice applies its real MSAA sample count")
				check(sector.main_menu.ship_art.stage.msaa_3d == index, "Hangar preview follows the antialiasing sample count")
			elif setting == "render_scale":
				check(is_equal_approx(root.scaling_3d_scale, loaded.render_scale), "Render scale changes the live viewport")
			elif setting == "anisotropic_filtering":
				var rock := sector.get_node("Asteroid0").find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
				var expected := BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if index == 0 else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				check((rock.material_override as BaseMaterial3D).texture_filter == expected, "Filtering switches live material samplers in Compatibility")
				var renderer := ConfigFile.new()
				check(renderer.load(GameSettings.RENDERER_PATH) == OK and renderer.get_value("rendering", "textures/default_filters/anisotropic_filtering_level") == (index if index > 0 else 4), "Filtering saves the engine startup override")
				check(("Restart" in menu.filtering_status.text) == (index > 0 and index != GameSettings.startup_filtering_level()), "Filtering notice matches the pending hardware strength")
				sector.player.set_ship_model("phoenix" if index % 2 == 0 else "liberator")
				var hull_surface := (sector.player.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).get_active_material(0) as BaseMaterial3D
				check(hull_surface.texture_filter == expected, "Newly equipped hulls use the selected filtering mode")
				var preview := sector.main_menu.ship_art
				preview.set_model("phoenix" if index % 2 == 0 else "liberator")
				var preview_surface := (preview.hull.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).get_active_material(0) as BaseMaterial3D
				check(preview_surface.texture_filter == expected, "New hangar hulls follow filtering Off/on")
				var belt := sector.get_node("DistantScenery").find_children("*", "MultiMeshInstance3D", true, false)[0] as MultiMeshInstance3D
				check((belt.material_override as BaseMaterial3D).texture_filter == expected, "Distant asteroid belt follows filtering Off/on")
			elif setting == "temporal_aa" and GameSettings.active_renderer() == "cinematic":
				check(root.use_taa == (index == 1) and (root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2) == (index == 2), "Temporal antialiasing choice applies TAA or FSR 2")
				check(index != 2 or root.msaa_3d == Viewport.MSAA_DISABLED, "FSR 2 replaces MSAA")
			elif setting == "shadow_quality":
				check(sun.shadow_enabled == (index > 0), "Shadow choice enables or disables the sun's shadows")
				if index > 0:
					check(sun.directional_shadow_max_distance == [180.0, 300.0, 500.0][index - 1], "Shadow choice applies its distance budget")
					var single := index == 1 and RenderPipeline.cinematic()
					var mode := DirectionalLight3D.SHADOW_ORTHOGONAL if single else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
					if index == 3:
						mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
					check(sun.directional_shadow_mode == mode, "Shadow choice applies its cascade count")
					if RenderPipeline.cinematic():
						check((sun.light_angular_distance > 0.0) == (index >= 2), "Higher levels restore contact softening after Low")
			menu.sync_controls()
			check(choice.selected == index, "Reopening controls preserves %s choice" % setting)
	for enabled in [true, false]:
		menu.bloom.button_pressed = enabled
		check(environment.glow_enabled == enabled, "Bloom toggles the real environment immediately")
		menu.ssao.button_pressed = enabled
		check(environment.ssao_enabled == enabled, "SSAO toggles the real environment immediately")
		var loaded := GameSettings.new()
		loaded.load_from()
		check(loaded.bloom == enabled and loaded.ssao == enabled, "Environment toggles save immediately")
		menu.sync_controls()
		check(menu.bloom.button_pressed == enabled and menu.ssao.button_pressed == enabled, "Environment toggles reflect saved state")
	var surface := SectorVisuals.asteroid_surface(0, 0)
	check(surface.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC, "Asteroid materials support anisotropic filtering")
	# The docks use vertex finishes. Check texture filtering on the nearby
	# imported supply gantry and mipmaps on the Home dust panorama.
	var gantry := sector.get_node("DistantScenery/SupplyStaging")
	SectorVisuals.configure_texture_filtering(gantry)
	var textured_surfaces := 0
	for part: MeshInstance3D in gantry.find_children("*", "MeshInstance3D", true, false):
		for index in range(part.mesh.get_surface_count()):
			var material := part.get_active_material(index) as BaseMaterial3D
			if material != null and material.albedo_texture != null:
				textured_surfaces += 1
				check(material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC, "Textured gantry materials support anisotropic filtering")
	check(textured_surfaces > 0, "Filtering checks include actual imported gantry textures")
	var sky := environment.sky.sky_material as ShaderMaterial
	var dust := sky.get_shader_parameter("nebula_panorama") as Texture2D
	check(sky.get_shader_parameter("tidal_dust") and dust != null and dust.get_image().has_mipmaps(),
		"Home uses the mipmapped Twin Tidal Docks sky")

	# Changing the presentation setting must clear old effects and never suppress damage.
	select_option(menu, "effects_quality", 2)
	SectorVisuals.laser(sector, Vector3.ZERO, Vector3(0, 0, -20), false)
	check(get_nodes_in_group("transient_feedback").size() == 1, "High effects render laser feedback")
	select_option(menu, "effects_quality", 0)
	await process_frame
	check(get_nodes_in_group("transient_feedback").is_empty(), "Off removes existing visual effects")
	var previous_health := sector.player.hull + sector.player.shield
	sector.player.take_damage(100.0, sector.alien)
	SectorVisuals.laser(sector, Vector3.ZERO, Vector3(0, 0, -20), false)
	SectorVisuals.explosion(sector, Vector3.ZERO)
	check(get_nodes_in_group("transient_feedback").is_empty(), "Off suppresses laser, damage and destruction meshes")
	check(is_equal_approx(previous_health - sector.player.hull - sector.player.shield, 100.0), "Effects off preserves authoritative damage")
	select_option(menu, "effects_quality", 1)
	sector.player.reset_health()
	SectorVisuals.impact(sector.player, sector.player.position, true, true)
	check(get_nodes_in_group("transient_feedback").size() == 1, "Low groups shield and hull feedback under one lifetime root")
	var low_hit := get_nodes_in_group("transient_feedback")[0] as CombatEffect
	check(low_hit.find_children("*", "MeshInstance3D", true, false).size() == 2, "Low keeps the shield ripple and hull flash; sparks come from the particle pool")
	SectorVisuals.explosion(sector, Vector3.ZERO, 14.0)
	var low_blast := get_nodes_in_group("destruction_feedback")[0] as CombatEffect
	# Core, flash, three fire puffs and a shockwave ring; particles live in the shared pool.
	check(low_blast.get_meta("diameter") == 14.0 and low_blast.find_children("*", "MeshInstance3D", true, false).size() == 6, "Low preserves ship-sized blasts with three fire puffs and a ring")
	check(low_blast.find_children("*", "OmniLight3D", true, false).is_empty(), "Low blasts add no dynamic light")
	await create_timer(0.4).timeout
	check(SectorVisuals.explosion_active(sector, Vector3.ZERO), "Low retains the destruction lifetime used to delay loot")
	for index in range(50):
		SectorVisuals.impact(sector.player, sector.player.position, true, true)
		SectorVisuals.laser(sector, Vector3.ZERO, Vector3(0, 0, -20), false)
		SectorVisuals.explosion(sector, Vector3.ZERO)
	check(get_nodes_in_group("transient_feedback").size() == 32, "Low caps mixed combat feedback at 32 roots")
	select_option(menu, "effects_quality", 2)
	await process_frame
	SectorVisuals.impact(sector.player, sector.player.position, true, true)
	check(get_nodes_in_group("transient_feedback").size() == 1, "High groups shield and hull feedback under one lifetime root")
	var high_hit := get_nodes_in_group("transient_feedback")[0] as CombatEffect
	check(high_hit.find_children("*", "MeshInstance3D", true, false).size() == 3, "High adds a shield flare to the ripple and hull flash")
	SectorVisuals.explosion(sector, Vector3.ZERO, 14.0)
	var high_blast := get_nodes_in_group("destruction_feedback")[0] as CombatEffect
	var blast_meshes := high_blast.find_children("*", "MeshInstance3D", true, false)
	var count_material := func(key: String) -> int:
		return blast_meshes.filter(func(visual: MeshInstance3D): return visual.material_override == SectorVisuals.effect_resource(key)).size()
	# Randomized: six to eight puffs plus one or two secondary blasts, and five to eight fragments.
	check(count_material.call("fireball_material") >= 7 and count_material.call("fireball_material") <= 10, "High blasts layer varied fireballs and secondary blasts")
	check(count_material.call("shockwave_material") == 1 and count_material.call("debris_material") >= 5 and count_material.call("debris_material") <= 8, "High blasts add a distortion shockwave and glowing debris")
	check(high_blast.find_children("*", "OmniLight3D", true, false).size() == 1, "High blasts briefly light nearby surfaces")
	await create_timer(1.12).timeout
	var puffs := high_blast.find_children("*", "MeshInstance3D", true, false).filter(func(visual: MeshInstance3D): return visual.material_override == SectorVisuals.effect_resource("fireball_material"))
	check(SectorVisuals.explosion_active(sector, Vector3.ZERO) and puffs.is_empty(), "Finished fire puffs stop rendering before the blast root expires")
	select_option(menu, "effects_quality", 0)
	await process_frame
	var victim := sector.alien
	victim.time_since_hit = 100.0
	sector.session.active = false
	sector.player.position = Vector3(0, 0, -200)
	victim.position = Vector3(0, 0, -210)
	victim.home_position = victim.position
	var credits_before := sector.credits
	victim.take_damage(victim.hull + victim.shield + 1.0, sector.player)
	check(not victim.alive and sector.credits > credits_before, "Effects off preserves alien destruction and rewards")
	check(get_nodes_in_group("transient_feedback").is_empty(), "Actual destruction remains visually off")
	check(sector.loot.is_presented(sector.loot.next_id), "Effects Off reveals dropped loot without waiting for a visual explosion")

	var invalid := ConfigFile.new()
	for setting: String in GameSettings.GRAPHICS_LEVELS:
		invalid.set_value("graphics", setting, -99)
	invalid.set_value("graphics", "bloom", "true")
	invalid.set_value("graphics", "ssao", 1)
	invalid.save("user://invalid-graphics.cfg")
	var loaded := GameSettings.new()
	loaded.load_from("user://invalid-graphics.cfg")
	check(loaded.frame_rate_limit == 0, "Profiles without a frame rate key remain unlimited")
	for value: Variant in [-1, 1001, 60.0, "60", true]:
		invalid.set_value("graphics", "frame_rate_limit", value)
		invalid.save("user://invalid-graphics.cfg")
		loaded.load_from("user://invalid-graphics.cfg")
		check(loaded.frame_rate_limit == 0, "Malformed saved FPS values retain the unlimited default")
	for value: int in [0, 1, 144, GameSettings.MAX_FRAME_RATE]:
		invalid.set_value("graphics", "frame_rate_limit", value)
		invalid.save("user://invalid-graphics.cfg")
		loaded.load_from("user://invalid-graphics.cfg")
		check(loaded.frame_rate_limit == value, "Valid saved FPS %d loads without clamping" % value)
	check(loaded.render_scale == 1.0 and loaded.anisotropic_filtering == 0 and loaded.shadow_quality == 0 and loaded.effects_quality == 2 and not loaded.bloom and not loaded.ssao, "Malformed graphics preferences retain usable defaults")
	invalid.set_value("graphics", "render_scale", NAN)
	invalid.set_value("graphics", "shadow_quality", 1.0)
	invalid.save("user://invalid-graphics.cfg")
	loaded.load_from("user://invalid-graphics.cfg")
	check(loaded.render_scale == 1.0 and loaded.shadow_quality == 0, "Non-finite scales and non-integer levels are rejected")
	invalid.clear()
	invalid.save("user://invalid-graphics.cfg")
	loaded = GameSettings.new()
	loaded.load_from("user://invalid-graphics.cfg")
	check(loaded.render_scale == 1.0 and loaded.anisotropic_filtering == 0 and loaded.shadow_quality == 0 and loaded.effects_quality == 2 and not loaded.bloom and not loaded.ssao, "Profiles without the new keys retain the original rendering defaults")
	for legacy_off in [true, false]:
		invalid.set_value("graphics", "low_quality", legacy_off)
		invalid.save("user://invalid-graphics.cfg")
		loaded = GameSettings.new()
		loaded.load_from("user://invalid-graphics.cfg")
		check(loaded.msaa_3d == (0 if legacy_off else 2), "Legacy antialiasing boolean migrates to Off/4x")
		invalid.set_value("graphics", "msaa_3d", 1)
		invalid.save("user://invalid-graphics.cfg")
		loaded.load_from("user://invalid-graphics.cfg")
		check(loaded.msaa_3d == 1, "Explicit 2x MSAA takes precedence over the legacy boolean")
		invalid.erase_section_key("graphics", "msaa_3d")
	select_option(menu, "temporal_aa", 0)
	select_option(menu, "msaa_3d", 1)
	select_option(menu, "render_scale", 2)
	select_option(menu, "anisotropic_filtering", 1)
	select_option(menu, "shadow_quality", 3)
	select_option(menu, "effects_quality", 1)
	menu.bloom.button_pressed = true
	menu.ssao.button_pressed = true
	await finish()


func select_option(menu: SettingsMenu, setting: String, index: int) -> void:
	menu.graphics_options[setting].select(index)
	menu.graphics_options[setting].item_selected.emit(index)


func finish() -> void:
	print("Graphics checks: %d passed, %d failed" % [checks - failures, failures])
	for voice in sector.audio.voices:
		voice.stop()
	# Let the initial sky/reflection work finish in short rendered restart runs.
	await create_timer(1.0 if DisplayServer.get_name() != "headless" else 0.1).timeout
	sector.queue_free()
	await process_frame
	if DisplayServer.get_name() != "headless":
		# Drain queued viewport/sky frees before shutting down the GL backend.
		await RenderingServer.frame_post_draw
		await process_frame
	quit(0 if failures == 0 else 1)
