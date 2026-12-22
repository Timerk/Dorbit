extends "res://tests/encounter_test.gd"
## Check the live camera rig against every hull without advancing simulation.


func run() -> void:
	sector = Sector.new()
	var pilot := Pilot.new()
	sector.player = pilot
	pilot.position = FlightSession.station_berth(1)
	root.add_child(pilot)
	for id: String in ShipCatalog.MODELS:
		pilot.set_ship_model(id)
		var camera := BayDeparture.new()
		camera.sector = sector
		root.add_child(camera)
		var bounds := SectorVisuals.hull_bounds(camera.hull)
		var bottom := camera.hull.global_position.y + bounds.position.y
		var deck := Sector.STATION_POSITION.y + BayDeparture.PAD.y
		check(bottom > deck and bottom < deck + 0.3, "%s hovers just over the launch deck" % id)
		var idle := camera.service.light_energy
		camera.elapsed = 0.85
		camera.frame(0.0)
		check(camera.service.light_energy > idle and camera.service.light_color.is_equal_approx(camera.drive.ion_color)
			and not camera.service.shadow_enabled, "%s spool lights the deck in drive colour" % id)
		var clear := true
		for step in 41:
			camera.elapsed = step * BayDeparture.CUT / 40.0
			camera.frame(0.0)
			var box := camera.hull.global_transform * bounds
			clear = clear and box.position.y > deck and camera.is_position_in_frustum(box.get_center())
		check(clear, "%s stays in frame and clears the working deck through release" % id)
		check(not camera.service.visible, "Drive reflection fades before the exterior shot")
		camera.elapsed = 0.0
		camera.frame(0.0)
		check(camera.service.visible and is_equal_approx(camera.service.light_energy, idle), "Warmup can seek directly back to idle")
		if id == "liberator":
			check_berth_clearance(camera)
		camera.free()
	pilot.free()
	sector.free()
	quit(0 if failures == 0 else 1)


func check_berth_clearance(camera: BayDeparture) -> void:
	var berths: Array[Vector3] = []
	for index in FlightSession.MAX_PLAYERS:
		berths.append(FlightSession.station_berth(index + 1))
		berths.append(FlightSession.alternate_berth(index))
	for destination in berths:
		camera.destination = destination
		camera.turn_radius = BayDeparture.outer_turn_radius(destination)
		sector.player.position = destination
		var closest := INF
		for step in 81:
			camera.elapsed = lerpf(BayDeparture.CUT, BayDeparture.DURATION, step / 80.0)
			camera.fly_to_berth()
			for other in berths:
				if other != destination:
					closest = minf(closest, camera.hull.global_position.distance_to(other))
		check(closest > 5.9 and camera.hull.global_transform.is_equal_approx(sector.player.global_transform),
			"Return arc clears neighboring berths and reaches %s" % destination)
