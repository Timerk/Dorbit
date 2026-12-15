extends "res://tests/encounter_test.gd"
## Use the joint poses directly because headless MultiMesh has no GPU readback.


func run() -> void:
	var service := BayService.new()
	var hull := ShipCatalog.model_scene("phoenix")
	root.add_child(hull)
	service.fit(hull, "phoenix")
	hull.free()
	root.add_child(service)
	check(service.shoes.size() == 2 and service.rams.multimesh.instance_count == 4 * BayService.RAM_PARTS,
		"Both pairs of telescoping supports are present on the Pinhole lift")
	for pad in service.shoes:
		var contact := BayService.support_height(.41, pad)
		check(is_equal_approx(contact, BayDeparture.lift_height(.41) + pad.y)
			and contact - BayService.support_height(0, pad) > .5, "Supports carry the keel through unlock")
		check(BayService.support_height(.65, pad) < BayDeparture.lift_height(.65) + pad.y - 1.0
			and BayService.support_height(.85, pad) < BayService.DECK, "Shoes drop away and clear the deck")
	check(service.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and not service.wash.shadow_enabled, "Pad equipment and reflected light cast no shadows")
	var tip := Vector3.UP * BayService.BOOM_LENGTH
	for side: float in [-1.0, 1.0]:
		var start := BayService.arm_pose(side, 0.0) * tip
		var clear := BayService.arm_pose(side, 0.58) * tip
		var stowed := BayService.arm_pose(side, 1.12) * tip
		check(start.x * side > 3.5 and absf(start.y - BayDeparture.PAD.y) < 0.3,
			"Service head starts beside the hull")
		check(clear.x * side > 7.0 and clear.y < start.y,
			"Both arms clear the rail before forward acceleration")
		check(stowed.y + 0.5 < -8.97, "Arms retract below the deck before the cut")

	var ion := Color("30baff")
	service.present(0.0, 0.0, BayDeparture.PAD, ion)
	var idle := service.wash.light_energy
	check(service.footprint.visible and service.footprint.position.z == BayDeparture.PAD.z
		and service.footprint.position.y < BayDeparture.PAD.y, "Hull shadow starts on the launch plate")
	service.present(0.85, 1.0, Vector3(0, -4, 2.4), ion)
	check(service.wash.light_energy > idle and service.wash.position.y < -7.0
		and service.wash.light_color.is_equal_approx(ion), "Spool lights the deck in drive color")
	service.present(1.35, 1.0, Vector3(0, -2, 12), ion)
	check(not service.footprint.visible, "The shadow clears the sill as the pilot climbs")
	check(service.wash.position.x < 0 and service.wash.light_color.is_equal_approx(StationOperations.WORK),
		"Runout picks up warm work light on the visible flank")
	service.present(BayDeparture.CUT, 1.0, BayDeparture.EXIT, ion)
	check(is_zero_approx(service.wash.light_energy), "Bounce fades before the exterior shot")
	service.present(0.0, 0.0, BayDeparture.PAD, ion)
	check(service.footprint.visible and is_equal_approx(service.wash.light_energy, idle), "Warmup can seek directly back to idle")
	service.free()
	quit(0 if failures == 0 else 1)
