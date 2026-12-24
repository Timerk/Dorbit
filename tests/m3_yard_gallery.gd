extends "res://tests/m2_patrol_gallery.gd"
## Debris Fields in flight metres. See m2_patrol_gallery.gd for command options.
## Keep the eight timing poses fixed across changes to the art.


func _init() -> void:
	map_id = 2
	timing_settle = 26 # Match the pre-rebuild benchmark.
	views = [
		["arrival", Vector3(722.46, -115.59, 288.98), Vector3.ZERO],
		["lane", Vector3(403, -65, 161), Vector3.ZERO],
		["outbound", Vector3(-252, 77, -140), Vector3(-720, 220, -400)],
		["north", Vector3.ZERO, Vector3(0, 0, -1000)],
		["south", Vector3.ZERO, Vector3(0, 0, 1000)],
		["west", Vector3.ZERO, Vector3(-1000, 0, 0)],
		["east", Vector3.ZERO, Vector3(1000, 0, 0)],
		["high", Vector3(200, 700, 700), Vector3.ZERO],
		["return", Vector3(262, -42, 105), Vector3(750, -120, 300)],
		["approach", Vector3(575, -92, 230), Vector3.ZERO],
		["crossing", Vector3(438, -70, 175), Vector3.ZERO],
		["under", Vector3(128, -68, 112), Vector3(106, 145, 85)],
		["split", Vector3(-43, 143, 147), Vector3(93, 143, 135)],
		["fracture", Vector3(133, 188, 98), Vector3(15, 134, 142)],
		["bell", Vector3(476, -112, 100), Vector3(498, -193, -42)],
		["banks", Vector3(952, -362, 1092), Vector3(914, -480, 1635)],
		["ashfall", Vector3(1570, -347, 1090), Vector3(1750, -520, 1910)],
	]
	timed = ["arrival", "lane", "outbound", "north", "south", "west", "east", "high"]
	combat_views = ["lane", "south", "west"]
	legs = [[views[0][1], Vector3.ZERO], [Vector3.ZERO, Vector3(-720, 220, -400)]]
