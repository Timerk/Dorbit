extends SceneTree
## Real ENet peers with separate multiplayer APIs and physics worlds.
const TestProfile := preload("res://tests/test_profile.gd")

var failures: int = 0
var checks: int = 0
var worlds: Array[SubViewport] = []
## Requested test ports, after DORBIT_TEST_PORT_OFFSET, mapped to the port bound.
var bound_ports: Dictionary[int, int] = {}


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	OS.unset_environment("DORBIT_PILOT_FILE")
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func make_sector(label: String, dedicated: bool = false, port: int = 24683) -> Sector:
	if dedicated:
		var directory := ProjectSettings.globalize_path("user://pilot-tests-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
		DirAccess.make_dir_recursive_absolute(directory)
		var pilots: Dictionary = {}
		for index in range(10):
			pilots["pilot%d" % index] = {"verifier": test_token(index).sha256_text(), "credits": 0}
		var file := FileAccess.open(directory.path_join("pilots.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"version": 1, "pilots": pilots}))
		file.close()
		OS.set_environment("DORBIT_DATA_DIR", directory)
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	root.add_child(viewport)
	worlds.append(viewport)
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	var sector := instantiate_sector()
	sector.dedicated_server = dedicated
	sector.server_port = reserve_port(port) if dedicated else test_port(port)
	sector.client_only = false
	viewport.add_child(sector)
	sector.set_physics_process(false)
	# Condition waits send requests faster than any pilot can; only
	# skylab_persistence_test turns its server's request budget back on.
	sector.session.combat.budget.enabled = false
	return sector


func instantiate_sector() -> Sector:
	return preload("res://scenes/sector.tscn").instantiate()


func test_port(port: int) -> int:
	var requested := port + int(OS.get_environment("DORBIT_TEST_PORT_OFFSET"))
	return bound_ports.get(requested, requested)


## Choose a bindable UDP port before ENet tries it. Another process's client
## socket can hold a fixed test port, and a failed ENet bind logs an engine error
## that fails the suite even if a retry succeeds. Clients joining through
## test_port follow any replacement, which is reported for diagnosis.
func reserve_port(port: int) -> int:
	var requested := port + int(OS.get_environment("DORBIT_TEST_PORT_OFFSET"))
	var previous: int = bound_ports.get(requested, requested)
	var bound := free_udp_port(previous)
	if bound != previous:
		print("Test port %d unavailable; bound UDP %d instead" % [previous, bound])
	bound_ports[requested] = bound
	return bound


func host_session(sector: Sector, port: int) -> Error:
	return sector.session.host(reserve_port(port))


## Returns preferred when it can be bound now, otherwise an OS-assigned free port.
## PacketPeerUDP reports bind failures without logging an engine error.
static func free_udp_port(preferred: int) -> int:
	var probe := PacketPeerUDP.new()
	if probe.bind(preferred) == OK:
		probe.close()
		return preferred
	if probe.bind(0) != OK:
		return preferred
	var port := probe.get_local_port()
	probe.close()
	return port


func test_token(index: int) -> String:
	return ("test-pilot-%d" % index).sha256_text()


## Waits a fixed time. Prefer wait_until when a test needs a state, such as a
## join, reply or replicated value: keep settle only where elapsed time is
## itself under test, or for checks that nothing happens without a signal.
func settle(seconds: float = 0.15) -> void:
	await create_timer(seconds).timeout


## Polls the condition once per physics frame until it holds or timeout seconds
## pass, and returns whether it held. Returns as soon as the state arrives, so
## fast machines don't wait out a fixed delay and slow ones get the full budget.
## A non-empty label records a failed check naming the wait on timeout. Leave it
## empty when the caller checks the result itself.
## Set each_frame for states that last only a few frames: the uncapped game can
## run several process frames, and a whole in-process login, between two physics
## frames.
func wait_until(condition: Callable, timeout: float = 8.0, label: String = "", each_frame: bool = false) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	while not condition.call():
		if Time.get_ticks_msec() >= deadline:
			if not label.is_empty():
				check(false, "Timed out after %.1f s waiting until %s" % [timeout, label])
			return false
		if each_frame:
			await process_frame
		else:
			await physics_frame
	return true


## Waits until a join attempt resolves, by admission or rejection. A rejected
## login leaves no state of its own, but the session stops connecting once the
## server closes the attempt. Times out as a failed check, so a following
## "cannot join" check cannot pass while the attempt is still pending.
func attempt_ended(client: Sector, label: String) -> bool:
	return await wait_until(func(): return not client.session.connecting, 8.0, label)


func run() -> void:
	var host := make_sector("Host")
	var client := make_sector("Client")
	var late := make_sector("Late")
	await settle()
	check(host_session(host, 24678) == OK, "Host opens an ENet server")
	check(client.session.join("127.0.0.1", test_port(24678)) == OK, "Client starts connecting")
	await wait_until(func(): return client.session.active and host.session.ships.size() == 2 and client.session.ships.size() == 2)
	check(client.session.active, "Client connects to host")
	check(host.session.ships.size() == 2 and client.session.ships.size() == 2, "Both peers receive the same roster")
	if host.session.ships.size() != 2:
		finish()
		return
	var id := client.multiplayer.get_unique_id()
	check(host.session.ships[id].position != host.player.position, "Players spawn in separate positions")
	check(host.alien.alive and client.alien.alive and not client.alien.simulation_authority, "Shared alien is simulated only by the host")
	check(client.player.camera.current, "The local camera stays active after remote ships spawn")
	var start := host.session.ships[id].position
	client.session.send_command(Vector3(0, 0, -99), Vector3.ZERO, true)
	await wait_until(func(): return host.session.commands.get(id, {}).get("boost", false))
	for frame in range(12):
		host.session.tick(1.0 / 60.0)
		await physics_frame
	check(host.session.ships[id].position.z < start.z, "Client commands move its ship on the host")
	check(host.player.position.is_equal_approx(Sector.SPAWN_POSITION), "Client commands cannot move the host player")
	check(host.session.commands[id]["movement"].length() <= 1.0, "Host bounds oversized movement commands")
	check(host.session.ships[id].energy < 100, "Host controls boost consumption")
	await wait_until(func(): return client.session.received_snapshot and client.player.energy < 100)
	check(client.session.received_snapshot, "Client receives authoritative snapshots")
	check(client.player.energy < 100, "Host boost energy reaches the client")
	# The server follows requested facing at a bounded rate instead of snapping to it.
	var remote := host.session.ships[id]
	remote.rotation = Vector3.ZERO
	client.session.send_command(Vector3.ZERO, Vector3(0, PI, 0), false)
	await wait_until(command_arrived.bind(host, id, Vector3(0, PI, 0)))
	host.session.tick(1.0 / 60.0)
	var turn_limit := Pilot.MAX_TURN_RATE * (1.0 / 60.0 + Pilot.TURN_LATENCY_ALLOWANCE) + 0.001
	check(absf(remote.rotation.y) <= turn_limit, "Host limits an instant 180-degree turn request")
	for frame in range(15):
		host.session.tick(1.0 / 60.0)
	check(absf(angle_difference(remote.rotation.y, PI)) < 0.001, "Limited turns still reach the requested facing")
	# Fast mouse steering, sent at the client's 20 Hz command rate, tracks without added lag.
	var tracked := true
	for step in range(1, 9):
		var angles := Vector3(clampf(0.25 * step, -1.48, 1.48), wrapf(PI + 0.4 * step, -PI, PI), 0)
		client.session.send_command(Vector3.ZERO, angles, false)
		await wait_until(command_arrived.bind(host, id, angles))
		for frame in range(3):
			host.session.tick(1.0 / 60.0)
		tracked = tracked and absf(angle_difference(remote.rotation.y, angles.y)) < 0.001 and absf(remote.rotation.x - angles.x) < 0.001
	check(tracked, "Normal steering converges on every command without server lag")
	client.session.send_command(Vector3.ZERO, Vector3.ZERO, false)
	await wait_until(command_arrived.bind(host, id, Vector3.ZERO))
	var command_before: Dictionary = host.session.commands[id].duplicate()
	var valid := FlightInput.encode(0, false, 0, -1, 0, [{"seq": 1 << 20, "movement": Vector3.ONE, "boost": true, "facing": Vector3.ZERO}])
	client.session.flight_inputs.rpc_id(1, PackedByteArray([1, 2, 3]))
	client.session.flight_inputs.rpc_id(1, valid + PackedByteArray([0]))
	client.session.flight_inputs.rpc_id(1, valid.slice(0, valid.size() - 1))
	# Rejected packets change nothing and the host sends no reply to wait for.
	await settle()
	check(host.session.commands[id] == command_before, "Host rejects malformed input packets")
	client.session.send_command(Vector3(NAN, INF, -INF), Vector3(NAN, INF, 0), true)
	await wait_until(func(): return host.session.commands[id]["boost"])
	var forged: Dictionary = host.session.commands[id]
	check(forged["movement"].is_finite() and forged["movement"].length() <= 1.0 and forged["rotation"].is_finite() and absf(forged["rotation"].x) <= 1.48, "Non-finite inputs decode to finite, bounded values")
	client.session.send_command(Vector3.ZERO, Vector3.ZERO, false)
	# Input timeouts count server ticks, so the 30 ticks below need no wall-clock wait.
	await wait_until(func(): return command_arrived(host, id, Vector3.ZERO) and not host.session.commands[id]["boost"])
	for frame in range(30):
		host.session.tick(1.0 / 60.0)
	check(host.session.ships[id].velocity.is_zero_approx(), "Missing commands time out and brake the ship")
	check(late.session.join("127.0.0.1", test_port(24678)) == OK, "A late player starts joining")
	await wait_until(func(): return host.session.ships.size() == 3 and client.session.ships.size() == 3 and late.session.ships.size() == 3)
	check(host.session.ships.size() == 3 and client.session.ships.size() == 3 and late.session.ships.size() == 3, "Late join replicates all players to all peers")
	host.set_paused(true)
	client.session.send_command(Vector3(0, 1, 0), Vector3.ZERO, false)
	await wait_until(func(): return host.session.commands[id]["movement"].y > 0)
	var before_pause := host.session.ships[id].position
	host._physics_process(0.1)
	check(host.session.ships[id].position.y > before_pause.y, "Host menu does not pause remote players")
	client.session.disconnect_session("Test leave")
	await wait_until(func(): return host.session.ships.size() == 2 and late.session.ships.size() == 2)
	check(host.session.ships.size() == 2 and late.session.ships.size() == 2, "Leaving removes the remote ship everywhere")
	check(client.alien.alive and not client.session.active, "Leaving restores the solo encounter")
	check(client.session.join("127.0.0.1", test_port(24678)) == OK, "A disconnected player can reconnect")
	await wait_until(func(): return host.session.ships.size() == 3 and client.session.ships.size() == 3)
	check(host.session.ships.size() == 3 and client.session.ships.size() == 3, "Reconnect creates a fresh roster")
	host.session.disconnect_session("Host leaving")
	await wait_until(func(): return not client.session.active and not late.session.active)
	check(not client.session.active and not late.session.active, "Host disconnect returns all clients to solo")
	check(client.session.menu.visible and client.alien.alive, "Host disconnect shows status and restores solo gameplay")
	check(client.session.join("", test_port(24678)) == ERR_INVALID_PARAMETER, "An empty address is rejected")
	client.session.join("127.0.0.1", test_port(24679))
	client.session.tick(FlightSession.CONNECT_TIMEOUT + 1.0)
	check(not client.session.connecting and client.session.menu.visible, "Unreachable host times out with a recoverable menu")
	finish()


## The server world that holds the client's ship, if any.
func authority_for(client: Sector) -> Sector:
	for viewport in worlds:
		if not is_instance_valid(viewport) or viewport.get_child_count() == 0:
			continue
		var sector := viewport.get_child(0) as Sector
		if sector != null and sector != client and sector.session.active and sector.multiplayer.is_server() and sector.session.ships.has(client.multiplayer.get_unique_id()):
			return sector
	return null


## Whether the client has logged in and its server holds the pilot's ship.
## A client session turns active at login, before the server spawns the ship
## and, on a dedicated server, sends the pilot's inventory.
func admitted(client: Sector) -> bool:
	if not client.session.active:
		return false
	var server := authority_for(client)
	return server != null and (not server.dedicated_server or not client.session.combat.inventory.is_empty())


## Whether every client world has left its session, as after a server stops.
func clients_inactive(server: Sector) -> bool:
	for viewport in worlds:
		var peer := viewport.get_child(0) as Sector
		if peer != null and peer != server and peer.session.active:
			return false
	return true


## Whether the host stores a client's latest command with this facing.
func command_arrived(host: Sector, id: int, angles: Vector3) -> bool:
	var rotation: Vector3 = host.session.commands.get(id, {}).get("rotation", Vector3.INF)
	return rotation.is_equal_approx(FlightInput.quantize_facing(angles))


func finish() -> void:
	print("Network checks: %d passed, %d failed" % [checks - failures, failures])
	for viewport in worlds:
		viewport.queue_free()
	await process_frame
	await TestProfile.drain_audio(self)
	quit(0 if failures == 0 else 1)
