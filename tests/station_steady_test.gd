extends "res://tests/interface_gallery.gd"
## Buying, selling and researching must not make a page flicker. Watches every
## control on the page each frame of a real offline transaction: replies land
## within a few frames, so no lock or wait may flash, nothing may jump, and the
## page may settle only once. Run with -- --offline.

const FRAMES := 24


## Rect, text and enabled state of every control the player can see. Layout
## containers draw nothing, so their own boxes may grow inside reserved space.
func snapshot(page: Control) -> Dictionary:
	var state := {}
	for node: Control in page.find_children("*", "Control", true, false):
		if node.is_visible_in_tree() and (not node is Container or node is PanelContainer):
			state[node] = [node.get_global_rect(), node.get("text"), node.get("disabled")]
	return state


## Left, top and height: a value that gets wider may use its own free space.
func moved(before: Rect2, after: Rect2) -> bool:
	return absf(before.position.y - after.position.y) > 1.5 or absf(before.size.y - after.size.y) > 1.5


## Runs one transaction and checks each frame until its reply has settled.
func transact(label: String, page: Control, action: Callable) -> void:
	await wait(0.35)
	var combat := sector.session.combat
	var revision := int(combat.inventory["revision"])
	var scale := page.scale
	var last := snapshot(page)
	var jumps: PackedStringArray = []
	var waits: PackedStringArray = []
	var changes := 0
	action.call()
	check(combat.station_pending, label + ": sends one request")
	for frame in FRAMES:
		await process_frame
		var now := snapshot(page)
		var changed := false
		for node: Control in now:
			var text := str(now[node][1])
			if text == StationUi.WAITING:
				waits.append(text)
			if not last.has(node):
				changed = true
				continue
			if last[node][1] != now[node][1] or last[node][2] != now[node][2]:
				changed = true
			if combat.station_pending and last[node][2] != now[node][2]:
				waits.append("%s disabled=%s" % [text, now[node][2]])
			if moved(last[node][0], now[node][0]):
				jumps.append("frame %d: %s '%s' %s -> %s" % [frame, node.get_class(), text.left(24), last[node][0], now[node][0]])
		changes += int(changed)
		last = now
	check(not combat.station_pending and int(combat.inventory["revision"]) > revision, "%s: the authority commits it (%s)" % [label, combat.station_message])
	check(waits.is_empty(), "%s: a quick reply shows no wait or lock (%s)" % [label, ", ".join(waits.slice(0, 4))])
	check(jumps.is_empty(), "%s: nothing moves (%d; %s)" % [label, jumps.size(), "; ".join(jumps.slice(0, 3))])
	check(page.scale.is_equal_approx(scale), "%s: the page keeps its scale (%s, was %s)" % [label, page.scale, scale])
	check(changes == 1, "%s: the page updates once (%d)" % [label, changes])


func run() -> void:
	pixels = Vector2i(1440, 900)
	root.size = pixels
	Engine.max_fps = 60
	write_pilot()
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	current_scene = sector
	var menu := sector.main_menu
	var limit := Time.get_ticks_msec() + 60000
	while menu.fx.boot.running or sector.session.combat.inventory.is_empty() or not sector.session.received_snapshot:
		if Time.get_ticks_msec() > limit:
			check(false, "The offline pilot docks in time")
			quit(1)
			return
		await process_frame
	var research := sector.research_menu
	menu.select_page("research")
	research.selected = "shield_capacitors"
	await wait(0.8)
	await transact("Research", research, research.learn)
	research.selected = "xeno_targeting"
	await transact("Reset", research, func() -> void: research.reset_button.pressed.emit())
	check(research.status.text.begins_with("Skill tree reset."), "The page confirms the reset in its header")

	menu.select_page("shop")
	var shop := sector.shop
	for entry: Array in [["weapons", "laser"], ["shields", "sg3n-a02"], ["ammo", "x2"], ["ships", "phoenix"], ["extras", "rep-1"]]:
		var model: String = entry[1]
		shop.select_category(entry[0])
		shop.select_model(model)
		await transact("Buy " + model, shop, func() -> void: shop.buys[model].pressed.emit())
	check(shop.status.text.begins_with("Purchased."), "The shop confirms the purchase in its header")
	menu.select_page("cargo")
	await transact("Sell all", shop, func() -> void: shop.sell_all.pressed.emit())

	# A slow reply still locks the page and says why.
	menu.select_page("shop")
	shop.select_model("rep-1")
	var combat := sector.session.combat
	combat.station_pending = true
	await process_frame
	await process_frame
	check(not shop.buys["rep-1"].disabled, "A request does not lock the page at once")
	combat.station_sent -= SessionCombat.WAIT_NOTICE
	await process_frame
	await process_frame
	check(shop.buys["rep-1"].disabled and shop.status.text == StationUi.WAITING, "A slow request locks buying and says why")
	combat.station_pending = false
	sector.queue_free()
	for authority in root.find_children("OfflineAuthority*", "SubViewport", false, false):
		(authority as OfflineAuthority).stop()
	await wait(0.3)
	print("Station steadiness: %d checks, %d failed" % [checks, failures])
	quit(0 if failures == 0 else 1)
