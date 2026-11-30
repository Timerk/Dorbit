extends SceneTree
## Playtest bot: a scripted pilot that joins a Dorbit server like a real client
## and flies figure eights near where it launched, so one person can watch
## another ship move. It is a development tool, not part of the game.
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

var options := {"address": "", "port": 24567, "pilot-file": "", "leash": 250.0, "seconds": 0.0}
var sector: Sector
var anchor := Vector3.ZERO
var returning := false
var cycle_time := 0.0
var flying := false
var offline_since := -1.0
var next_status := 0.0
var started := 0.0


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
			flying = false
		if sector.preflight and player.alive:
			session.launch()
		return false
	if not flying:
		flying = true
		anchor = player.position
		cycle_time = 0.0
		returning = false
		print("Bot launched at %s." % format_position(anchor))
	steer(player, delta)
	if now >= next_status:
		next_status = now + STATUS_INTERVAL
		print("Bot at %s, %.0f m from its launch point, %.0f m/s, RTT %.0f ms%s." % [format_position(player.position),
			player.position.distance_to(anchor), player.velocity.length(), session.net_stats.rtt_ms, ", returning" if returning else ""])
	return false


## Presses this frame's actions and turns the view, as a player's keys and mouse would.
func steer(player: Pilot, delta: float) -> void:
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
		var wanted := atan2(-offset.x, -offset.z)
		player.pending_look.x = clampf(wrapf(wanted - player.rotation.y, -PI, PI), -1.0, 1.0)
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
	for action: String in ACTIONS:
		if action in actions:
			Input.action_press(action)
		else:
			Input.action_release(action)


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
