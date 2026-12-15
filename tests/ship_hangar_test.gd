extends "res://tests/encounter_test.gd"
## Real preview input, world isolation, material maps and idle rendering lifecycle.

var preview: ShipHangarPreview


func settle_preview() -> void:
	for frame in range(24):
		await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw


func capture_preview(label: String) -> void:
	await settle_preview()
	if DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute("res://build/validation")
		check(preview.stage.get_texture().get_image().save_png("res://build/validation/" + label + ".png") == OK, "Save " + label)


func check_fitting_bay() -> void:
	preview = ShipHangarPreview.new()
	preview.hull_only = true
	preview.fitting_bay = true
	root.add_child(preview)
	var berth := preview.berth
	for model: String in ShipCatalog.MODELS:
		preview.set_model(model)
		var angle := preview.yaw
		var mesh := preview.hull.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var samples := PackedVector3Array()
		for surface in mesh.mesh.get_surface_count():
			var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for index in range(0, vertices.size(), 11):
				samples.append(mesh.to_global(vertices[index]))
		for dimensions: Vector2 in [Vector2(383, 280), Vector2(704, 430), Vector2(900, 410), Vector2(460, 410)]:
			preview.size = dimensions
			for turn: float in [-ShipHangarPreview.SWEEP, 0.0, ShipHangarPreview.SWEEP]:
				preview.yaw = angle + turn
				preview.update_camera()
				var outline := Rect2(preview.camera.unproject_position(samples[0]), Vector2.ZERO)
				for point in samples:
					outline = outline.expand(preview.camera.unproject_position(point))
				var screen := Rect2(Vector2.ZERO, Vector2(preview.stage.size))
				check(screen.grow(-5).encloses(outline), "%s stays inside the berth at %s, turn %.2f" % [model, dimensions, turn])
				var coverage := outline.size / screen.size
				check(maxf(coverage.x, coverage.y) > .67, "%s fills its inspection view (%s)" % [model, coverage])
		check(preview.berth == berth and is_equal_approx(preview.distance, preview.rest_distance), model + " reuses the service deck and starts at its own framing")
		preview.distance *= .7
		preview.pitch = .17
		preview.update_camera()
		await process_frame
	preview.reset_view()
	check(is_equal_approx(preview.distance, preview.rest_distance) and preview.pitch > .3, "Reset restores the selected hull's inspection angle and zoom")
	preview.free()
	var canvas := SubViewport.new()
	canvas.size = Vector2i(2560, 1440)
	canvas.size_2d_override = Vector2i(1600, 900)
	canvas.size_2d_override_stretch = true
	root.add_child(canvas)
	preview = ShipHangarPreview.new()
	preview.hull_only = true
	preview.fitting_bay = true
	preview.size = Vector2(720, 400)
	canvas.add_child(preview)
	check(preview.stage.size == Vector2i(1152, 640), "The lift renders at stretched canvas resolution (%s)" % preview.stage.size)
	preview.size = Vector2(960, 450)
	check(preview.stage.size == Vector2i(1280, 600), "The lift caps large buffers without changing aspect (%s)" % preview.stage.size)
	canvas.free()


func run() -> void:
	root.size = Vector2i(1200, 800)
	preview = ShipHangarPreview.new()
	preview.size = Vector2(1200, 800)
	root.add_child(preview)
	preview.set_model("liberator")
	check(preview.stage.own_world_3d and preview.stage.find_world_3d() != root.find_world_3d(), "Hangar lighting stays isolated from the sector")
	check(preview.hull.find_children("*", "MeshInstance3D", true, false).size() == 1, "Preview uses the exported flight mesh")
	await capture_preview("liberator-hangar")
	check(preview.stage.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Idle preview stops drawing after its initial frames")
	var rotation := preview.camera.rotation
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(600, 400)
	root.push_input(down)
	await process_frame
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(740, 380)
	motion.relative = Vector2(140, -20)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion)
	await process_frame
	down.pressed = false
	root.push_input(down)
	check(not preview.camera.rotation.is_equal_approx(rotation), "Mouse drag orbits the preview camera")
	check(preview.stage.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Camera movement refreshes the cached preview")
	await capture_preview("liberator-hangar-orbit")
	var old_distance := preview.distance
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(600, 400)
	root.push_input(wheel)
	await process_frame
	check(preview.distance < old_distance, "Mouse wheel zooms the hull")
	preview.yaw = -2.48
	preview.pitch = .32
	preview.distance = 7.5
	preview.update_camera()
	await capture_preview("liberator-hangar-detail")
	preview.hide()
	check(preview.stage.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Hidden preview renders no frames")
	preview.show()
	check(preview.stage.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Reopening the preview refreshes it")
	preview.set_model("phoenix")
	check(preview.hull.name == "PreviewHull" and preview.room.find_children("PreviewHull", "Node3D", true, false).size() == 1, "Hull switching replaces the preview without duplicates")
	preview.set_model("liberator")
	preview.yaw = -2.48
	preview.pitch = .55
	preview.distance = 9.2
	preview.update_camera()
	await capture_preview("liberator-hangar")
	# Optional comparison against the untextured GLB saved before this material pass.
	var baseline := "res://build/validation/liberator-before-materials.glb"
	if FileAccess.file_exists(baseline) and DisplayServer.get_name() != "headless":
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		check(document.append_from_file(ProjectSettings.globalize_path(baseline), state) == OK, "Load optional material comparison")
		preview.room.remove_child(preview.hull)
		preview.hull.queue_free()
		preview.hull = document.generate_scene(state)
		preview.room.add_child(preview.hull)
		preview.request_render()
		await capture_preview("liberator-hangar-before-materials")
	preview.free()
	await check_fitting_bay()
	print("Hangar checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)
