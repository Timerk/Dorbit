extends "res://tests/combat_effects_playthrough.gd"
## Rendered telegraphs in a real solo fight. Background launcher with
## --script res://tests/attack_warning_playthrough.gd ++ [--kind=Heavy] [--low|--off]
## [--calm] [--behind] [--dodge]. Saves the wind-up, the lock and the travelling
## attack under build/validation; --dodge also flies the evasive burst.


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var kind := "Heavy"
	for option in args:
		if option.begins_with("--kind="):
			kind = option.get_slice("=", 1)
	setup_encounter(0)
	sector.settings.effects_quality = 0 if "--off" in args else (1 if "--low" in args else 2)
	sector.settings.reduce_motion = "--calm" in args
	sector.apply_graphics(false)
	root.size = Vector2i(1440, 900)
	DisplayServer.window_set_size(root.size)
	var player := sector.player
	player.max_hull = 1000000.0
	player.max_shield = 0.0
	player.reset_health()
	player.position = Vector3(500, 350, 600)
	player.rotation = Vector3.ZERO
	var enemy: Alien
	for candidate: Alien in sector.aliens.values():
		candidate.alive = candidate.kind == kind and enemy == null
		candidate.visible = candidate.alive
		candidate.respawn = 600.0
		if candidate.alive:
			enemy = candidate
	enemy.position = player.position + Vector3(12, 14, -170)
	enemy.home_position = enemy.position
	enemy.look_at(player.position)
	if "--behind" in args:
		player.rotation.y = PI * 0.75
	else:
		sector.select_target(enemy)
	await create_timer(1.5).timeout
	sector.set_physics_process(true)
	enemy.last_attacker = player
	enemy.attack.cooldown = 0.6
	print("Telegraph ", kind, " ", RenderingServer.get_current_rendering_method(), " quality ", sector.settings.effects_quality)
	await warning_at("wind", func(warning: AttackWarning) -> bool: return not warning.locked and warning.progress() > 0.7)
	var hull := player.hull
	await warning_at("lock", func(warning: AttackWarning) -> bool: return warning.locked and warning.age > 0.2)
	if "--dodge" in args:
		var action := "move_up" if kind == "Heavy" else "strafe_right"
		Input.action_press(action)
		Input.action_press("evade")
		await create_timer(0.12).timeout
		check(player.evade_cooldown > 0, "The evade key starts the burst")
		await snapshot("telegraph-%s-evade" % kind.to_lower())
		Input.action_release("evade")
	await warning_at("travel", func(warning: AttackWarning) -> bool: return warning.launched and warning.age > Alien.Attacks.LOCK + 0.35)
	if "--dodge" in args:
		var hits := [0]
		enemy.attacked.connect(func(event: Dictionary, _marked: Pilot) -> void: hits[0] += int(event["stage"] == "hit"))
		await create_timer(1.0).timeout
		check(hits[0] == 0, "The burst avoids the attack")
	await create_timer(1.5).timeout
	check("--dodge" in args or player.hull < hull, "A pilot who stays is hit")
	check(player.alive, "The fight continues")
	print("Attack warning replay: %d failures" % failures)
	flight_replay_running = false
	sector.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)


func warning_at(label: String, ready: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		for warning: AttackWarning in sector.attack_warnings.values():
			if ready.call(warning):
				await snapshot("telegraph-%s-%s" % [warning.kind.to_lower(), label])
				return
		await physics_frame
	check(false, "The %s stage appears" % label)
