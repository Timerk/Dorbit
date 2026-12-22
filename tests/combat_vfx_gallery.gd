extends SceneTree
## Diagnostic poses without HUD. Use --fixed-fps 60 for repeatable phases.
## For a continuous HUD encounter see combat_effects_playthrough.gd --encounter.
## Usage: godot --path . [--rendering-method forward_plus|gl_compatibility] --script res://tests/combat_vfx_gallery.gd
##   -- [--gallery-tag=name] [--effects=0|1|2] [--preset=0-3] [--gallery-size=2560x1440]
##   [--kills=Scout,Heavy,Mothership,liberator] [--kill-range=120|2x]
## --kills films real deaths instead of the poses: each listed alien kind or pilot ship
## is shot down at that range in metres, or in hull lengths with an x.
## --preset applies a graphics preset (0 Low ... 3 Ultra) on builds that have them.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const OUTPUT := "res://build/validation/combat-vfx"

var sector: Sector
var tag := "current"
var effects := 2
var preset := -1
var size := Vector2i(1600, 900)
var kills: PackedStringArray = []
var kill_range := "2x"
var shots: Dictionary[String, Image] = {}


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--gallery-tag="):
			tag = argument.get_slice("=", 1)
		elif argument.begins_with("--effects="):
			effects = int(argument.get_slice("=", 1))
		elif argument.begins_with("--preset="):
			preset = int(argument.get_slice("=", 1))
		elif argument.begins_with("--kills="):
			kills = argument.get_slice("=", 1).split(",", false)
		elif argument.begins_with("--kill-range="):
			kill_range = argument.get_slice("=", 1)
		elif argument.begins_with("--gallery-size="):
			var parts := argument.get_slice("=", 1).split("x")
			size = Vector2i(int(parts[0]), int(parts[1]))
	run.call_deferred()


func _process(_delta: float) -> bool:
	if is_instance_valid(sector):
		sector.set_paused(false)
	return false


func frames(count: int) -> void:
	for index in range(count):
		await process_frame


func capture(label: String, defer_write: bool = false) -> void:
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame.get_size() != size:
		push_error("Expected %s for %s but captured %s" % [size, label, frame.get_size()])
		quit(1)
		return
	shots[label] = frame
	if defer_write:
		return
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	for name: String in shots:
		if shots[name].save_png(OUTPUT.path_join("%s-%s.png" % [tag, name])) != OK:
			push_error("Cannot write combat gallery shot " + name)
			quit(1)
			return
	shots.clear()


func clear_effects() -> void:
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Combat effect gallery requires a rendered window")
		quit(1)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	current_scene = sector
	sector.set_physics_process(false)
	sector.settings = GameSettings.new()
	if preset >= 0 and sector.settings.has_method("apply_preset"):
		sector.settings.call("apply_preset", preset)
	sector.settings.bloom = true
	sector.settings.effects_quality = effects
	print("Combat gallery renderer: %s" % RenderingServer.get_current_rendering_method())
	sector.apply_graphics(false)
	# Sector setup clamps the saved window to the monitor. Apply review size last.
	root.content_scale_size = size
	root.size = size
	DisplayServer.window_set_size(size)
	sector.session.menu.hide()
	if is_instance_valid(sector.main_menu):
		sector.main_menu.hide()
	sector.preflight = false
	sector.hud.hide()
	sector.show_performance = false
	for enemy: Alien in sector.aliens.values():
		enemy.set_physics_process(false)
		if enemy != sector.alien:
			enemy.alive = false
			enemy.hide()
	var player := sector.player
	player.position = Vector3(200, 100, 50)
	player.velocity = Vector3.ZERO
	var enemy := sector.alien
	enemy.position = player.position + Vector3(4, 2, -15)
	enemy.home_position = enemy.position
	player.look_at(enemy.position + Vector3(-3, -2, 0))
	enemy.look_at(player.position)
	await frames(30)
	# Warm every effect shader before timing the screenshots.
	SectorVisuals.laser(sector, player.position, enemy.position, false)
	SectorVisuals.impact(enemy, enemy.position, true, true)
	SectorVisuals.explosion(sector, enemy.position + Vector3(0, 0, -20), 4.0)
	await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.3).timeout
	CombatVfx.reset(sector)
	seed(1234)
	if not kills.is_empty():
		enemy.hide()
		for kind in kills:
			await film_kill(kind)
		sector.queue_free()
		await process_frame
		quit(0)
		return
	var muzzle := player.position + player.global_basis * Vector3(0.9, -0.4, -2.5)
	var muzzle_b := player.position + player.global_basis * Vector3(-0.9, -0.4, -2.5)
	# Separate the connected shot, expanding front and repeated contact.
	enemy.reset_health()
	SectorVisuals.laser(sector, muzzle_b, enemy.position, false)
	enemy.present_impact(true, false)
	await frames(2)
	await capture("01a-discharge", true)
	await frames(8)
	await capture("01b-crest", true)
	SectorVisuals.laser(sector, muzzle, enemy.position, false)
	enemy.present_impact(true, true)
	await frames(3)
	await capture("01-shield")
	await create_timer(0.6).timeout
	clear_effects()
	# Hull hit with sparks and scorch.
	enemy.shield = 0.0
	for index in range(3):
		SectorVisuals.laser(sector, muzzle if index % 2 == 0 else muzzle_b, enemy.position, false, "x2")
		enemy.present_impact(false, true)
		await create_timer(0.09).timeout
	await capture("02-hull")
	await create_timer(0.6).timeout
	clear_effects()
	# Incoming hostile fire.
	SectorVisuals.laser(sector, enemy.position, player.position + Vector3(2, -1, 4), true)
	await create_timer(0.03).timeout
	await capture("03-hostile")
	await create_timer(0.4).timeout
	clear_effects()
	# Destruction sequence, through the same path as any kill in the game.
	var drops := sector.loot.next_id
	SectorVisuals.laser(sector, muzzle, enemy.position, false)
	enemy.take_damage(enemy.hull + enemy.shield / maxf(enemy.shield_absorption, 0.01) + 1.0, player)
	await create_timer(0.08).timeout
	await capture("04-explosion-flash")
	await create_timer(0.22).timeout
	await capture("05-explosion-fireball")
	await create_timer(0.5).timeout
	await capture("06-explosion-smoke")
	# Smoke lingers and thins after the fire is gone; debris has cooled to dark metal.
	await create_timer(1.2).timeout
	await capture("06b-explosion-linger")
	await create_timer(0.3).timeout
	CombatVfx.reset(sector)
	if sector.loot.next_id != drops:
		sector.loot.apply_drop(sector.loot.next_id, {})
	# The hit that empties a shield breaks it locally; a shield at zero shows no dome.
	enemy.reset_health()
	enemy.show()
	enemy.shield = 0.0
	SectorVisuals.laser(sector, muzzle, enemy.position, false)
	enemy.present_impact(true, true, true)
	# Defer PNG encoding until after all three captures so it cannot advance
	# the simulation through the short initial flash.
	await create_timer(0.03).timeout
	await capture("07a-shield-break-flash", true)
	await create_timer(0.09).timeout
	await capture("07-shield-break", true)
	await create_timer(0.16).timeout
	await capture("07b-shield-break-shards")
	await create_timer(0.64).timeout
	clear_effects()
	# Boost at full speed: the plume and nozzle flash stay in the engine's blue.
	player.boosting = true
	await fly(0.5, 0.0, 0.0)
	await capture("08-boost")
	# A hard boosting turn, 0.6 s at 2.4 rad/s: the plumes swing out and the trails bend
	# along the arc just flown.
	await fly(0.6, 2.4, 0.6)
	await capture("09-boost-turn")
	player.boosting = false
	await create_timer(0.5).timeout
	clear_effects()
	sector.queue_free()
	await process_frame
	quit(0)


## Shoots down a live ship and follows its wreck until the last piece is gone.
func film_kill(kind: String) -> void:
	var player := sector.player
	var victim: SpaceShip
	if Alien.TYPES.has(kind):
		victim = Alien.new()
		(victim as Alien).kind = kind
	else:
		victim = Pilot.new()
		(victim as Pilot).ship_model = kind
	sector.add_child(victim)
	victim.set_physics_process(false)
	victim.map_id = sector.map_id
	player.camera.make_current()
	var span := SectorVisuals.destruction_size(victim)
	var distance := float(kill_range.trim_suffix("x")) * (span if kill_range.ends_with("x") else 1.0)
	victim.position = player.position + Vector3.FORWARD * distance
	if victim is Alien:
		# Beyond its leash an alien ignores damage.
		(victim as Alien).home_position = victim.position
	player.look_at(victim.position - Vector3.UP * distance * 0.02)
	victim.look_at(player.position)
	victim.rotate_y(0.7)
	victim.destroyed.connect(func(ship: SpaceShip, _attacker: SpaceShip) -> void:
		SectorVisuals.explosion(sector, ship.position, SectorVisuals.destruction_size(ship), ship))
	await frames(20)
	await capture("kill-%s-0.00" % kind)
	victim.velocity = -victim.global_basis.z * 30.0
	victim.shield = 0.0
	SectorVisuals.laser(sector, player.position, victim.position, false)
	victim.take_damage(1e9, null)
	var frame := 0
	# Sample the parts of the choreography: ignition, break, fire, smoke, drift.
	var wreck := get_nodes_in_group(ShipWreck.GROUP)[-1] as ShipWreck
	for time: float in [0.02, wreck.break_time * 0.5, wreck.break_time + 0.05, wreck.break_time + 0.3,
			wreck.break_time + 0.8, wreck.break_time + 1.5, lerpf(wreck.break_time, wreck.end_time, 0.7)]:
		while frame < roundi(time * 60.0):
			await process_frame
			frame += 1
		await capture("kill-%s-%.2f" % [kind, time])
	victim.queue_free()
	CombatVfx.reset(sector)
	await frames(3)


## Flies the player forward at boost speed for `seconds`, turning at `yaw` and `pitch`
## rad/s. Paced by frame time, since the exhaust reads speed and turn rate from motion.
func fly(seconds: float, yaw: float, pitch: float) -> void:
	var player := sector.player
	var flown := 0.0
	while flown < seconds:
		await process_frame
		var step := minf(root.get_process_delta_time(), seconds - flown)
		flown += step
		player.rotate_object_local(Vector3.UP, yaw * step)
		player.rotate_object_local(Vector3.RIGHT, pitch * step)
		player.position += -player.global_basis.z * 78.0 * step
