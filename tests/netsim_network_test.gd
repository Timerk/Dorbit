extends "res://tests/network_test.gd"
## An authenticated client joins a dedicated server through the network
## simulator at moderate latency and loss, flies, and disconnects cleanly.


func run() -> void:
	var server := make_sector("SimServer", true, 24901)
	var client := make_sector("SimClient")
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	server.set_physics_process(true)
	client.set_physics_process(true)
	await settle()
	client.session.use_net_simulator = true
	client.session.net_simulator.set_seed(7)
	client.session.net_simulator.set_round_trip(80.0, 10.0, 5.0, 5.0)
	check(client.session.join("127.0.0.1", test_port(24901)) == OK, "Client joins through the simulator")
	check(client.session.net_simulator.is_running(), "Joining starts the relay")
	check(client.session.attempted_address == "127.0.0.1" and client.session.attempted_port == test_port(24901), "The session keeps the real server address")
	var deadline := Time.get_ticks_msec() + 10000
	while not client.session.received_snapshot and Time.get_ticks_msec() < deadline:
		await process_frame
	check(client.session.active and client.session.received_snapshot, "Authentication and snapshots succeed through the relay")
	var id := client.multiplayer.get_unique_id()
	check(server.session.ships.has(id), "The server spawns the relayed pilot")
	Input.action_press("forward")
	await settle(3.0)
	Input.action_release("forward")
	var stats: Dictionary = client.session.net_simulator.stats()
	var net := client.session.net_stats
	print("Relay stats: ", stats)
	var inputs: Dictionary = server.session.input_buffers[id].counters() if server.session.input_buffers.has(id) else {}
	print("Client stats: rtt %.1f ms, up %.0f B/s, down %.0f B/s, snapshots %d, jitter %s, max sim error %.2f m, inputs %d sent, server %s" % [
		net.rtt_ms, net.up_bytes_per_second, net.down_bytes_per_second, net.snapshots_received,
		net.snapshot_jitter(), net.max_error_m, net.inputs_sent, inputs])
	check(stats["up"]["forwarded_packets"] > 30 and stats["down"]["forwarded_packets"] > 30, "Traffic flows both ways through the relay")
	check(stats["up"]["dropped_packets"] + stats["down"]["dropped_packets"] > 0, "The relay drops datagrams")
	check(stats["up"]["duplicated_packets"] + stats["down"]["duplicated_packets"] > 0, "The relay duplicates datagrams")
	check(net.snapshots_received > 30, "Snapshots keep arriving despite loss")
	# ENet's smoothed RTT can carry a slow login sample into the flight window.
	# Give fresh transport samples time to converge after the handshake.
	deadline = Time.get_ticks_msec() + 8000
	while (net.rtt_ms < 60.0 or net.rtt_ms >= 400.0) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(net.rtt_ms >= 60.0 and net.rtt_ms < 400.0, "ENet measures the added round trip (%.1f ms)" % net.rtt_ms)
	check(net.up_bytes_per_second > 0.0 and net.down_bytes_per_second > 0.0, "Client traffic rates are sampled")
	var traffic := net.server_snapshot_traffic
	check(traffic.get("bytes_per_second", 0) > 0 and traffic.get("bytes_per_tick", 0) > 0
		and traffic.get("delta_permille", 0) > 0 and traffic.get("full_fallbacks", 0) > 0,
		"The server reports bytes and baseline use to the relayed viewer")
	check(net.corrections > 0 and net.has_server_state, "Reconciliation against server state is measured")
	check(server.session.ships[id].position.z < Sector.SPAWN_POSITION.z, "Relayed flight commands move the pilot on the server")
	var applied: int = inputs.get("applied", 0)
	check(applied > 0 and applied <= net.inputs_sent, "The server applies relayed flight inputs")
	check(inputs.get("lost", -1) == 0, "Redundant input packets lose no inputs at 5% loss")
	# The F8 overlay edits the running relay and shows the server ghost.
	var toggle := InputEventAction.new()
	toggle.action = "netcode"
	toggle.pressed = true
	client._unhandled_input(toggle)
	check(client.show_netcode, "F8 toggles the netcode overlay")
	await process_frame
	await process_frame
	var overlay := client.hud.netcode
	check(overlay.visible and overlay.size == NetcodeOverlay.SIZE, "The overlay opens while connected")
	check(is_equal_approx(overlay.sliders["latency_ms"].value, 80.0) and is_equal_approx(overlay.sliders["loss_percent"].value, 5.0), "Sliders show the relay's round-trip conditions")
	overlay.sliders["latency_ms"].value = 200.0
	check(is_equal_approx(client.session.net_simulator.conditions(NetSimulator.UP)["latency_ms"], 100.0) and client.session.net_simulator.symmetric(), "Round-trip sliders change both directions live")
	overlay.direction.select(2)
	overlay.sync_sliders()
	overlay.sliders["loss_percent"].value = 10.0
	check(client.session.net_simulator.conditions(NetSimulator.DOWN)["loss_percent"] == 10.0 and client.session.net_simulator.conditions(NetSimulator.UP)["loss_percent"] == 5.0, "Per-direction sliders change one direction")
	check(not overlay.note.visible, "No reconnect note while the relay is in the path")
	var ghost_matches := func() -> bool:
		return is_instance_valid(overlay.ghost) and overlay.ghost.visible and overlay.ghost.position.is_equal_approx(net.server_position)
	# Network polling can deliver a new position before the overlay's process turn.
	deadline = Time.get_ticks_msec() + 2000
	while not ghost_matches.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(ghost_matches.call(), "The server ghost marks the authoritative position")
	overlay.ghost_toggle.button_pressed = false
	await process_frame
	check(not overlay.ghost.visible, "The ghost can be hidden")
	# ENet close sends one notice. Local teardown must forward it even when
	# all upstream traffic was being dropped by the simulator.
	client.session.net_simulator.configure(NetSimulator.UP, 40.0, 5.0, 100.0)
	client.session.disconnect_session("Test leave")
	check(not client.session.net_simulator.is_running(), "Disconnecting stops the relay")
	deadline = Time.get_ticks_msec() + 3000
	while server.session.ships.has(id) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not server.session.ships.has(id), "The server sees the relayed pilot leave promptly")
	client.session.use_net_simulator = false
	check(client.session.join("127.0.0.1", test_port(24901)) == OK and not client.session.net_simulator.is_running(), "Normal joins bypass the relay")
	deadline = Time.get_ticks_msec() + 10000
	while not client.session.received_snapshot and Time.get_ticks_msec() < deadline:
		await process_frame
	check(client.session.active and client.session.received_snapshot, "The client reconnects directly (%s)" % client.session.status)
	await process_frame
	check(overlay.note.visible, "The overlay asks to reconnect when the relay is not in the path")
	finish()
