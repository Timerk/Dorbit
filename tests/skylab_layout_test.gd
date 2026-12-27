extends "res://tests/shop_test.gd"
## Skylab labels, leader lines and hit areas stay on their modules in browser
## and desktop window shapes. The sector runs in the root window, so every size
## goes through the project's real canvas_items/expand content stretch and every
## click is sent in physical window pixels. Run rendered for screenshots in
## build/validation and a pixel comparison against the source artwork.

## Physical window sizes: fullscreen, browser windows with tabs and taskbar,
## the design size, the smallest supported window and a tall desktop window.
const WINDOWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1920, 870), Vector2i(1536, 730), Vector2i(1366, 625),
	Vector2i(1280, 600), Vector2i(1440, 900), Vector2i(960, 600), Vector2i(1280, 1000)]
const ART_SIZE := Vector2(1672, 941)
## Fixed points on the approved artwork, in source-image pixels, and the module
## drawn there. They are measured on station.png, not taken from the preview,
## so moving the drawing or its hit regions breaks them. The first entries are
## boundary clicks: the top edge of Prometium Collector just under the Solar
## region, the rear of Transport beside Storage and Storage's own front edge.
const LANDMARKS: Array = [
	[Vector2(574, 201), "prometiumCollector"], [Vector2(415, 743), "transport"], [Vector2(425, 640), "storage"],
	[Vector2(1080, 150), "solar"], [Vector2(500, 130), "solar"], [Vector2(560, 250), "prometiumCollector"],
	[Vector2(560, 370), "enduriumCollector"], [Vector2(560, 495), "terbiumCollector"],
	[Vector2(1050, 275), "prometidRefinery"], [Vector2(1050, 395), "duraniumRefinery"],
	[Vector2(1050, 520), "promeriumRefinery"], [Vector2(1340, 505), "xeno"], [Vector2(1110, 665), "sepromRefinery"],
	[Vector2(825, 700), "basic"], [Vector2(540, 650), "storage"], [Vector2(300, 790), "transport"],
]
var sector_node: Sector


## The logical viewport the canvas_items "expand" stretch gives a window.
static func logical(pixels: Vector2i) -> Vector2:
	var factor := stretch(pixels)
	return (Vector2(pixels) / factor).round()


static func stretch(pixels: Vector2i) -> float:
	return minf(pixels.x / 1440.0, pixels.y / 900.0)


## The expected drawn artwork in canvas-local pixels: the full image height,
## centred, cropping at most 3% of the width from each side.
static func expected_art(canvas: Vector2) -> Rect2:
	var factor := minf(canvas.y / ART_SIZE.y, canvas.x / (ART_SIZE.x * 0.94))
	return Rect2((canvas - ART_SIZE * factor) / 2, ART_SIZE * factor)


## A real left click at a logical position, delivered in physical pixels.
func tap(pixels: Vector2i, position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position * stretch(pixels)
		event.global_position = event.position
		root.push_input(event)
		await process_frame


## The mean colour of a square of the given half-size around a point.
static func average(image: Image, center: Vector2, half: float) -> Color:
	var total := Color(0, 0, 0, 0)
	var count := 0
	var reach := maxi(1, roundi(half))
	var step := maxi(1, reach / 4)
	for y in range(-reach, reach + 1, step):
		for x in range(-reach, reach + 1, step):
			var at := (Vector2i(center.round()) + Vector2i(x, y)).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
			total += image.get_pixelv(at)
			count += 1
	return total / count


func run() -> void:
	check(logical(Vector2i(1920, 870)) == Vector2(1986, 900) and logical(Vector2i(1280, 1000)) == Vector2(1440, 1125), "Logical sizes follow the expand stretch")
	sector_node = preload("res://scenes/sector.tscn").instantiate()
	root.add_child(sector_node)
	await settle(0.6)
	check(sector_node.offline, "The layout check browses Skylab offline (run with -- --offline)")
	check(root.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS and root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND, "The root window uses the project's content stretch")
	var menu := sector_node.skylab_menu
	var rendered := DisplayServer.get_name() != "headless"
	var source := (menu.art.texture as Texture2D).get_image()
	if source.is_compressed(): source.decompress()
	for pixels: Vector2i in WINDOWS:
		root.size = pixels
		await settle(0.2)
		var shape := "%dx%d" % [pixels.x, pixels.y]
		if root.size != pixels:
			# A rendered desktop may refuse a window taller than its screen.
			check(rendered, "The headless root window accepts %s" % shape)
			continue
		check(root.get_visible_rect().size.distance_to(logical(pixels)) < 1.5, "%s stretches to the logical size %s" % [shape, logical(pixels)])
		var nav: Control = sector_node.main_menu.navigation["skylab"]
		await tap(pixels, nav.get_global_rect().get_center())
		menu.detail.hide()
		await settle(0.2)
		check(menu.visible, "A physical click on the Skylab entry opens it at %s" % shape)
		check(menu.art.position == Vector2.ZERO and menu.art.size.distance_to(menu.canvas.size) < 1, "Skylab art fills its canvas at %s" % shape)
		var view := Rect2(Vector2.ZERO, menu.canvas.size)
		var art := expected_art(menu.canvas.size)
		var to_window := menu.canvas.get_global_transform()
		check(menu.art.image_rect().position.distance_to(art.position) < 1 and menu.art.image_rect().size.distance_to(art.size) < 1, "The artwork is drawn where the fit puts it at %s" % shape)
		var labels: Array[Rect2] = []
		for id: String in Skylab.MODULES:
			var module := menu.art.region(id)
			var end := menu.art.point(id)
			var button: Button = menu.buttons[id]
			var label := Rect2(button.position, button.size)
			check(view.encloses(module), "%s is fully visible at %s" % [id, shape])
			check(module.has_point(end), "%s leader ends on its module at %s" % [id, shape])
			check(view.grow(-2).encloses(label), "%s label stays inside the page at %s" % [id, shape])
			for line: Label in button.find_children("*", "Label", true, false):
				check(button.get_global_rect().grow(1).encloses(line.get_global_rect()), "%s text fits its plate at %s" % [id, shape])
			var start: Vector2 = menu.art.connectors.get(id, Vector2.INF)
			check(label.grow(1).has_point(start), "%s leader starts at its label at %s" % [id, shape])
			check(start.distance_to(end) < 0.3 * art.size.x, "%s label sits beside its module at %s" % [id, shape])
			for other: String in Skylab.MODULES:
				if other != id:
					check(not label.intersects(menu.art.region(other)), "%s label does not cover %s at %s" % [id, other, shape])
			for placed: Rect2 in labels:
				check(not label.intersects(placed), "%s label does not overlap another label at %s" % [id, shape])
			labels.append(label)
		var frame: Image = null
		if rendered:
			await RenderingServer.frame_post_draw
			frame = root.get_texture().get_image()
			DirAccess.make_dir_recursive_absolute("res://build/validation")
			frame.save_png("res://build/validation/skylab-layout-%s.png" % shape)
		for landmark: Array in LANDMARKS:
			var at: Vector2 = landmark[0]
			var id: String = landmark[1]
			var local := art.position + at / ART_SIZE * art.size
			for label: Rect2 in labels:
				check(not label.has_point(local), "Landmark %s for %s is not under a label at %s" % [at, id, shape])
			if frame != null:
				# The drawn neighbourhood matches the artwork around the same
				# source pixel; averages absorb the filtering of the downscale.
				var physical := to_window * local * stretch(pixels)
				var source_per_pixel := ART_SIZE.x / (art.size.x * to_window.get_scale().x * stretch(pixels))
				var drawn := average(frame, physical, 3.0)
				var expected := average(source, at, 3.0 * source_per_pixel)
				var difference := absf(drawn.r - expected.r) + absf(drawn.g - expected.g) + absf(drawn.b - expected.b)
				check(difference < 0.25, "Artwork pixel %s is drawn at its place at %s (%s vs %s)" % [at, shape, drawn, expected])
			# Start from another module so a missed click cannot pass.
			menu.selected = "basic" if id != "basic" else "solar"
			await tap(pixels, to_window * local)
			check(menu.detail.visible and menu.selected == id, "Clicking source pixel %s opens %s at %s (got %s)" % [at, id, shape, menu.selected if menu.detail.visible else "nothing"])
			menu.detail.hide()
	sector_node.queue_free()
	finish()
