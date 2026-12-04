extends "res://tests/shop_test.gd"
## Skylab labels, leader lines and hit areas stay on their modules in browser
## and desktop window shapes. Run rendered for screenshots in build/validation.

## Physical window sizes: fullscreen, browser windows with tabs and taskbar,
## the design size, the smallest supported window and a tall desktop window.
const WINDOWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1920, 870), Vector2i(1536, 730), Vector2i(1366, 625),
	Vector2i(1280, 600), Vector2i(1440, 900), Vector2i(960, 600), Vector2i(1280, 1000)]


## The logical viewport the canvas_items "expand" stretch gives a window.
static func logical(pixels: Vector2i) -> Vector2i:
	var base := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width"), ProjectSettings.get_setting("display/window/size/viewport_height"))
	var factor := minf(pixels.x / base.x, pixels.y / base.y)
	return Vector2i((Vector2(pixels) / factor).round())


func run() -> void:
	check(logical(Vector2i(1920, 870)) == Vector2i(1986, 900) and logical(Vector2i(1280, 1000)) == Vector2i(1440, 1125), "Logical sizes follow the expand stretch")
	var client := make_sector("SkylabLayout")
	await settle(0.4)
	check(client.offline, "The layout check browses Skylab offline (run with -- --offline)")
	if DisplayServer.get_name() != "headless":
		client.get_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var screen := TextureRect.new()
		screen.texture = client.get_viewport().get_texture()
		root.add_child(screen)
	var menu := client.skylab_menu
	for pixels: Vector2i in WINDOWS:
		var dimensions := logical(pixels)
		client.get_viewport().size = dimensions
		root.size = dimensions
		await click(client, client.main_menu.navigation["skylab"])
		menu.detail.hide()
		await settle(0.2)
		var shape := "%dx%d" % [pixels.x, pixels.y]
		check(menu.visible and menu.art.size.distance_to(menu.canvas.size) < 1, "Skylab art fills its canvas at %s" % shape)
		var view := Rect2(Vector2.ZERO, menu.canvas.size)
		var labels: Array[Rect2] = []
		for id: String in Skylab.MODULES:
			var module := menu.art.region(id)
			var end := menu.art.point(id)
			var button: Button = menu.buttons[id]
			var label := Rect2(button.position, button.size)
			check(view.encloses(module), "%s is fully visible at %s" % [id, shape])
			check(module.has_point(end), "%s leader ends on its module at %s" % [id, shape])
			check(menu.art.module_at(end) == id, "%s hit area is its own module at %s" % [id, shape])
			check(view.grow(-2).encloses(label), "%s label stays inside the page at %s" % [id, shape])
			check(label.position.distance_to(menu.art.caption_rect(id, label.size).position) < 1, "%s label is placed from the drawn image at %s" % [id, shape])
			var start: Vector2 = menu.art.connectors.get(id, Vector2.INF)
			check(label.grow(1).has_point(start), "%s leader starts at its label at %s" % [id, shape])
			check(start.distance_to(end) < 0.3 * menu.art.image_rect().size.x, "%s label sits beside its module at %s" % [id, shape])
			for other: String in Skylab.MODULES:
				if other != id:
					check(not label.intersects(menu.art.region(other)), "%s label does not cover %s at %s" % [id, other, shape])
			for placed: Rect2 in labels:
				check(not label.intersects(placed), "%s label does not overlap another label at %s" % [id, shape])
			labels.append(label)
		await capture(client, "skylab-layout-" + shape)
		# A real click on the drawn machinery opens that module.
		for pressed: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			event.position = menu.canvas.get_global_transform() * menu.art.region("xeno").get_center()
			client.get_viewport().push_input(event)
			await process_frame
		check(menu.detail.visible and menu.selected == "xeno", "Clicking the Xeno module selects it at %s" % shape)
		menu.detail.hide()
	finish()
