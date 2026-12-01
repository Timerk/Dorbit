extends SceneTree
## Playtest bot: a scripted pilot that joins a Dorbit server like a real client
## and flies figure eights near where it launched, so one person can watch
## another ship move. With --wingman=1 it instead escorts the nearest other pilot
## and fights the aliens near them, so one person can record a two-ship hunt.
## It is a development tool, not part of the game.
##
## It loads the normal sector scene as a client, authenticates with its own
## pilot credential, launches from the station, then presses the same input
## actions and steers the same way a player does. The server treats it as an
## ordinary pilot: inputs, prediction and snapshots take the real path.
##
## Usage (from the project root, with the source runtime of the server's commit):
##   godot --headless --max-fps 60 --path . --script res://tools/flight_bot.gd -- --address=HOST [options]
## Options:
##   --address=HOST       server address (required)
##   --port=24567         server UDP port
##   --pilot-file=PATH    the bot's credential file (default: DORBIT_PILOT_FILE)
##   --leash=250          metres from the launch point before it flies back
##   --seconds=0          quit after this long; 0 runs until interrupted
##   --wingman=1          escort the nearest other launched pilot and attack aliens
##                        within --engage metres of it; figure eights while alone
##   --engage=400         wingman: how far from its leader it looks for aliens
## The game's own simulator flags also apply, so the bot's ship can reach other
## players over a bad link: --netsim-rtt=150 --netsim-jitter=30 --netsim-loss=5
## (added round trip and ± jitter in milliseconds, loss in percent per direction).
## It relaunches after a respawn and reconnects if the connection drops.

const LOOP_RATE := 0.9
# Input cycle: [seconds, actions, yaw radians per second]. The second half
# mirrors the first, so the path closes into a figure eight.
const PATTERN := [
	[1.5, ["forward"], 0.0],
	[1.0, ["forward", "boost"], 0.0],
	[TAU / LOOP_RATE, ["forward"], LOOP_RATE],
	[0.8, ["forward", "strafe_right"], 0.0],
	[1.5, ["forward"], 0.0],
	[1.0, ["forward", "boost"], 0.0],
	[TAU / LOOP_RATE, ["forward"], -LOOP_RATE],
	[0.8, ["forward", "strafe_left"], 0.0],
]
const ACTIONS := ["forward", "backward", "strafe_left", "strafe_right", "boost"]
const RECONNECT_DELAY := 5.0
const STATUS_INTERVAL := 10.0

# Wingman formation: off the leader's right wing and slightly behind it.
const WING_OFFSET := Vector3(45.0, 0.0, 30.0)
# Engagement band: close in beyond the outer distance, back off inside the inner
# one, and circle the target in between. Both sit inside the starter laser range.
const ENGAGE_OUTER := 230.0
const ENGAGE_INNER := 120.0

var options := {"address": "", "port": 24567, "pilot-file": "", "leash": 250.0, "seconds": 0.0, "wingman": 0, "engage": 400.0}
var sector: Sector
var anchor := Vector3.ZERO
var returning := false
var cycle_time := 0.0
var flying := false
var offline_since := -1.0
var next_status := 0.0
var started := 0.0
var leader: Pilot
var leader_last := Vector3.ZERO
var leader_speed := 0.0
var activity := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--") and "=" in argument:
			var key := argument.trim_prefix("--").get_slice("=", 0)
			if options.has(key):
				var value := argument.get_slice("=", 1)
				options[key] = float(value) if options[key] is float else (int(value) if options[key] is int else value)
	if str(options["address"]).is_empty():
		printerr("Pass --address=HOST. See the header of tools/flight_bot.gd.")
		quit(2)
		return
	if not str(options["pilot-file"]).is_empty():
		OS.set_environment("DORBIT_PILOT_FILE", ProjectSettings.globalize_path(options["pilot-file"]))
	if OS.get_environment("DORBIT_PILOT_FILE").is_empty():
		printerr("Pass --pilot-file=PATH or set DORBIT_PILOT_FILE to the bot's credential.")
		quit(2)
		return
	sector = preload("res://scenes/sector.tscn").instantiate()
	root.add_child(sector)
	started = Time.get_ticks_msec() / 1000.0
	connect_bot.call_deferred()


func connect_bot() -> void:
	release_inputs()
	flying = false
	if sector.session.use_net_simulator:
		print("Bot routes through the network simulator (--netsim-* flags).")
	var error := sector.session.join(options["address"], options["port"])
	print("Bot connecting to %s:%d as %s: %s" % [options["address"], options["port"], sector.session.credential_id, error_string(error)])
	if error != OK and error != ERR_ALREADY_IN_USE:
		printerr(sector.session.status)
		if error == ERR_UNAUTHORIZED or error == ERR_INVALID_PARAMETER:
			quit(1)


func _process(delta: float) -> bool:
	if sector == null or not is_instance_valid(sector):
		return false
	var now := Time.get_ticks_msec() / 1000.0
	if options["seconds"] > 0.0 and now - started >= options["seconds"]:
		release_inputs()
		print("Bot finished after %d s." % options["seconds"])
		if sector.session.active:
			sector.session.disconnect_session("Bot finished.")
		return true
	var session := sector.session
	if not session.active and not session.connecting:
		if offline_since < 0.0:
			offline_since = now
			if flying:
				print("Bot lost its connection: %s" % session.status)
			release_inputs()
			flying = false
		elif now - offline_since >= RECONNECT_DELAY:
			offline_since = -1.0
			connect_bot()
		return false
	offline_since = -1.0
	var player := sector.player
	# Wait for the server's sector before launching or steering.
	if session.connecting or not session.received_snapshot:
		return false
	if sector.preflight or not player.alive:
		if flying:
			print("Bot is docked or destroyed; relaunching when it can.")
			release_inputs()
			stop_attack()
			flying = false
			activity = ""
		if sector.preflight and player.alive:
			session.launch()
		return false
	if not flying:
		flying = true
		anchor = player.position
		cycle_time = 0.0
		returning = false
		print("Bot launched at %s." % format_position(anchor))
	var doing := fly_wing(player, delta) if options["wingman"] != 0 else steer(player, delta)
	if doing != activity:
		activity = doing
		print("Bot is %s." % activity)
	if now >= next_status:
		next_status = now + STATUS_INTERVAL
		print("Bot at %s, %.0f m from its launch point, %.0f m/s, RTT %.0f ms, %s." % [format_position(player.position),
			player.position.distance_to(anchor), player.velocity.length(), session.net_stats.rtt_ms, activity])
	return false


## Wingman behaviour: escorts a leader and attacks aliens near it.
func fly_wing(player: Pilot, delta: float) -> String:
	var next := choose_leader(player, sector.session.ships.values(), leader)
	if next != leader:
		leader = next
		if leader != null:
			leader_last = leader.position
			leader_speed = 0.0
	if leader == null:
		stop_attack()
		return steer(player, delta)
	# Remote ships are interpolated, so estimate the leader's speed from positions.
	if delta > 0.0:
		leader_speed = lerpf(leader_speed, leader.position.distance_to(leader_last) / delta, 1.0 - exp(-delta * 4.0))
	leader_last = leader.position
	var aliens := sector.aliens.values()
	var enemy := choose_enemy(leader.position, aliens, options["engage"], sector.target as Alien)
	if enemy == null:
		# Defend itself against an alien that followed it away from the leader.
		enemy = choose_enemy(player.position, aliens, player.laser_range)
	if enemy == null:
		stop_attack()
		follow(player, leader)
		return "escorting its leader"
	attack(player, enemy)
	return "attacking alien %d" % enemy.alien_id


## The nearest launched, living pilot on the bot's map. The current leader is
## kept while it stays eligible, so the bot does not switch between pilots.
static func choose_leader(player: Pilot, ships: Array, current: Pilot) -> Pilot:
	if eligible_leader(player, current):
		return current
	var nearest: Pilot = null
	for ship: Variant in ships:
		if eligible_leader(player, ship) and (nearest == null or player.position.distance_squared_to(ship.position) < player.position.distance_squared_to(nearest.position)):
			nearest = ship
	return nearest


static func eligible_leader(player: Pilot, ship: Variant) -> bool:
	return is_instance_valid(ship) and ship is Pilot and ship != player and ship.alive \
		and ship.map_id == player.map_id and not ship.get_meta("docked", false)


## The available alien nearest the leader, within the given radius of it. The
## current target is kept until it dies, returns or strays a quarter beyond the
## radius, so the bot finishes one alien instead of switching as they move.
static func choose_enemy(around: Vector3, aliens: Array, radius: float, current: Alien = null) -> Alien:
	if available_enemy(current) and around.distance_to(current.position) <= radius * 1.25:
		return current
	var nearest: Alien = null
	var best := radius * radius
	for enemy: Variant in aliens:
		if not available_enemy(enemy):
			continue
		var distance: float = around.distance_squared_to(enemy.position)
		if distance <= best:
			nearest = enemy
			best = distance
	return nearest


static func available_enemy(enemy: Variant) -> bool:
	return is_instance_valid(enemy) and enemy is Alien and enemy.alive and enemy.available()


## Where the bot holds formation: off the leader's right wing, a little behind.
static func wing_position(leader_position: Vector3, leader_yaw: float) -> Vector3:
	return leader_position + WING_OFFSET.rotated(Vector3.UP, leader_yaw)


func follow(player: Pilot, ship: Pilot) -> void:
	var offset := wing_position(ship.position, ship.rotation.y) - player.position
	var distance := offset.length()
	var actions: Array = []
	if distance > 60.0:
		face(player, offset)
		actions = ["forward", "boost"] if distance > 150.0 else ["forward"]
	else:
		# In formation: turn with the leader and keep pace with it.
		face_yaw(player, ship.rotation.y)
		player.pending_look.y = -player.rotation.x
		if leader_speed > 3.0 and player.velocity.length() < leader_speed + 4.0:
			actions = ["forward"]
	press(actions)


func attack(player: Pilot, enemy: Alien) -> void:
	var offset := enemy.position - player.position
	var distance := offset.length()
	face(player, offset)
	# Close in, back off, or circle the target, as a player keeping it in range would.
	var actions: Array = ["strafe_right"]
	if distance > ENGAGE_OUTER:
		actions = ["forward", "boost"] if distance > ENGAGE_OUTER * 2.0 else ["forward"]
	elif distance < ENGAGE_INNER:
		actions = ["backward"]
	press(actions)
	if sector.target != enemy:
		sector.select_target(enemy)
	# Fire stays toggled on, as after a player's fire key; the session sends it as intent.
	sector.auto_fire = true


func stop_attack() -> void:
	if sector.target != null:
		sector.select_target(null)
	sector.auto_fire = false


## Turns the view toward a world-space offset, as the mouse would.
func face(player: Pilot, offset: Vector3) -> void:
	# Forward is -Z: yaw θ faces (-sin θ, 0, -cos θ).
	face_yaw(player, atan2(-offset.x, -offset.z))
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	player.pending_look.y = clampf(pitch, -1.2, 1.2) - player.rotation.x


func face_yaw(player: Pilot, yaw: float) -> void:
	player.pending_look.x = clampf(wrapf(yaw - player.rotation.y, -PI, PI), -1.0, 1.0)


func press(actions: Array) -> void:
	for action: String in ACTIONS:
		if action in actions:
			Input.action_press(action)
		else:
			Input.action_release(action)


## Figure eights near the launch point, pressing this frame's actions and turning
## the view as a player's keys and mouse would. Returns what the bot is doing.
func steer(player: Pilot, delta: float) -> String:
	var offset := anchor - player.position
	offset.y = 0.0
	if not returning and offset.length() > options["leash"]:
		returning = true
	elif returning and offset.length() < options["leash"] * 0.4:
		returning = false
		cycle_time = 0.0
	var actions: Array = ["forward"]
	var yaw_rate := 0.0
	if returning:
		# Forward is -Z: yaw θ faces (-sin θ, 0, -cos θ).
		face_yaw(player, atan2(-offset.x, -offset.z))
	else:
		var phase := fmod(cycle_time, pattern_length())
		for segment: Array in PATTERN:
			if phase < segment[0]:
				actions = segment[1]
				yaw_rate = segment[2]
				break
			phase -= segment[0]
		cycle_time += delta
		player.pending_look.x += yaw_rate * delta
	# Hold the nose level so the bot stays in the station's plane.
	player.pending_look.y = -player.rotation.x
	press(actions)
	return "returning to its patrol" if returning else "flying figure eights"


func pattern_length() -> float:
	var total := 0.0
	for segment: Array in PATTERN:
		total += segment[0]
	return total


func release_inputs() -> void:
	for action: String in ACTIONS:
		Input.action_release(action)


func format_position(point: Vector3) -> String:
	return "(%.0f, %.0f, %.0f)" % [point.x, point.y, point.z]
