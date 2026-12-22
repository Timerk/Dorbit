extends "res://tests/offline_economy_test.gd"
## Flies a whole station assault offline in real time with a scripted pilot.
## A graphical run saves screenshots to build/validation/assault; every run logs
## the pace of the fight. Pass user arguments after `++`:
##   --defeat=1   stop the pilot from fighting, to see a loss and its repairs
##   --wingman=0  fly without the AI wingman
##   --lasers=4   starting lasers in the seeded loadout
##   --width=1920 --height=1080  view size
##   --effects=2  effects quality; --calm=1 turns on Reduce motion

var client: Sector
var server: Sector
var assault: StationAssault
var options := {"defeat": 0, "wingman": 1, "lasers": 4, "effects": 2, "calm": 0, "width": 1920, "height": 1080}
var taken := {}
var flying := false
var elapsed := 0.0
var next_log := 0.0
var fight_start := 0.0
var stage_since := 0.0
var previous := ""
var deaths := 0
var alive := true


func capture(label: String) -> void:
	if taken.has(label) or DisplayServer.get_name() == "headless":
		return
	taken[label] = true
	await RenderingServer.frame_post_draw
	var output := "res://build/validation/assault"
	DirAccess.make_dir_recursive_absolute(output)
	check(root.get_texture().get_image().save_png(output.path_join(label + ".png")) == OK, "Save " + label)


func run() -> void:
	for argument in OS.get_cmdline_user_args():
		var name := argument.trim_prefix("--").get_slice("=", 0)
		if options.has(name):
			options[name] = int(argument.get_slice("=", 1)) if "=" in argument else 1
	OfflineAuthority.discard_save()
	client = instantiate_sector()
	client.offline = true
	root.add_child(client)
	if not await wait_until(docked.bind(client), 15.0, "offline launch"):
		finish()
		return
	server = client.session.local_authority.server
	assault = server.session.combat.assault
	client.settings.effects_quality = options["effects"]
	client.settings.reduce_motion = options["calm"] == 1
	client.main_menu.set_wingman(options["wingman"] == 1)
	# A pilot who has just commissioned the outpost, with a modest loadout.
	var next := server.session.store.pilots.duplicate(true)
	var equipment: Dictionary = next.values()[0]["equipment"]
	equipment["story"] = {"step": 22, "progress": 0}
	for index in range(2, options["lasers"] + 1):
		equipment["items"]["seed-laser%d" % index] = {"model": "laser", "ship": "starter", "slot": "laser%d" % index}
	equipment["revision"] += 1
	check(Equipment.valid(equipment), "The seeded loadout fits the ship")
	check(server.session.store.persist(next), "Seed the pilot")
	client.session.disconnect_session("Refit", false)
	await settle(0.5)
	check(client.session.start_local() == OK and await wait_until(docked.bind(client)), "Dock the seeded pilot")
	server = client.session.local_authority.server
	assault = server.session.combat.assault
	client.session.launch()
	await wait_until(func(): return not client.preflight and client.departure == null, 15.0, "flight")
	if DisplayServer.get_name() != "headless":
		var view := Vector2i(options["width"], options["height"])
		root.size = view
		root.content_scale_size = view
		DisplayServer.window_set_size(view)
	await settle(1.0)
	var credits: int = client.credits
	assault.start(14.0)
	print("Order: ", assault.order.map(func(lane: int) -> String: return StationAssault.EMITTERS[lane]["name"]))
	await settle(1.0)
	flying = true
	await wait_until(func(): return assault.phase in ["victory", "defeat", "withdrawn"], 900.0, "the assault ends")
	print("Outcome %s after %.0f s, %d deaths, credits +%d" % [assault.phase, elapsed - fight_start, deaths, client.credits - credits])
	await settle(1.2)
	await capture("8-" + assault.phase)
	if assault.phase == "defeat":
		await wait_until(func(): return not assault.active(), 30.0, "the aftermath ends")
		await settle(1.0)
		await capture("9-repair")
	release()
	finish()


func release() -> void:
	flying = false
	for action: String in WingmanBrain.ACTIONS:
		Input.action_release(action)


func press(actions: Array) -> void:
	for action: String in WingmanBrain.ACTIONS:
		if action in actions:
			Input.action_press(action)
		else:
			Input.action_release(action)


func _process(delta: float) -> bool:
	if not flying or not is_instance_valid(client) or client.session == null:
		return false
	elapsed += delta
	client.set_paused(false)
	var player := client.player
	if alive and not player.alive:
		deaths += 1
	alive = player.alive
	if client.preflight and player.alive:
		client.session.launch()
		return false
	if not player.alive:
		return false
	var tag := "%s %d stage %d" % [assault.phase, assault.wave + 1, assault.boss_stage]
	if tag != previous:
		if previous.begins_with("warning"):
			fight_start = elapsed
		previous = tag
		stage_since = elapsed
		next_log = 0.0
	if elapsed >= next_log:
		next_log = elapsed + 10.0
		var boss := assault.flagship()
		print("%4.0f s  %-22s left %d  emitters %s  hull %d%%  deaths %d%s" % [elapsed - fight_start, tag, assault.remaining(),
			assault.integrity.map(func(value: float) -> int: return roundi(value / 12.0)), roundi(player.hull / player.max_hull * 100), deaths,
			"" if boss == null else "  boss %d/%d" % [boss.hull, boss.shield]])
	var target := pick(player)
	if assault.phase in ["warning", "interval"] and not assault.order.is_empty():
		# Wait beside the marked emitter, facing the approach.
		var lane: Dictionary = StationAssault.EMITTERS[assault.wave_lanes(assault.wave + 1)[0]]
		var post: Vector3 = lane["position"] - lane["outward"] * 50.0 + (lane["outward"] as Vector3).cross(Vector3.UP).normalized() * 90.0 + Vector3(0, 45, 0)
		if player.position.distance_to(post) > 40.0:
			WingmanBrain.face(player, post - player.position)
			press(["forward"])
		else:
			WingmanBrain.face(player, lane["position"] + lane["outward"] * 60.0 - player.position)
			press([])
			capture("1-warning" if assault.phase == "warning" else "3-interval")
		return false
	if options["defeat"] == 1 and assault.phase == "fighting":
		# Skip the patient opening minutes of an uncontested siege.
		assault.wave_clock = maxf(assault.wave_clock, 3000.0)
	if options["defeat"] == 1 or target == null:
		press([])
		client.auto_fire = false
		return false
	if client.target != target:
		client.select_target(target)
	client.auto_fire = true
	press(WingmanBrain.attack(player, target))
	if player.position.distance_to(target.position) < 240.0:
		if assault.boss_stage > 0:
			if elapsed - stage_since > 2.5:
				capture("%d-boss-stage%d" % [4 + assault.boss_stage, assault.boss_stage])
		else:
			capture("2-wave%d" % (assault.wave + 1))
	return false


## Drones first, then the nearest attacker, then the command ship.
func pick(player: Pilot) -> Alien:
	var best: Alien = null
	var score := INF
	for enemy: Alien in client.aliens.values():
		if not StationAssault.owns(enemy) or not enemy.alive or not enemy.visible:
			continue
		var value := enemy.position.distance_to(player.position)
		if enemy.kind == StationAssault.BOSS:
			value += 5000.0 if assault.boss_stage == 2 else 300.0
		elif enemy.kind == StationAssault.DRONE:
			value -= 1000.0
		if enemy == client.target:
			value -= 80.0
		if value < score:
			best = enemy
			score = value
	return best
