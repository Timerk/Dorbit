extends "res://tests/network_test.gd"
## NetSimulator relay with raw UDP sockets: delay, jitter, loss, duplication,
## live reconfiguration and flushing on stop, in both directions.

# The wall-clock sample includes both relay and receiver scheduling. Allow one
# Windows timer tick (15.6 ms) plus poll overhead under CPU contention.
const SCHEDULER_SLACK_MS := 25.0

var server := PacketPeerUDP.new()
var client := PacketPeerUDP.new()
var relay := NetSimulator.new()
var relay_ip := ""
var relay_port := 0


func run() -> void:
	check(server.bind(0, "127.0.0.1") == OK, "Server socket binds")
	check(relay.start("127.0.0.1", server.get_local_port()) == OK, "Relay starts")
	check(relay.is_running() and relay.listen_port > 0, "Relay reports its listening port")
	check(relay.start("127.0.0.1", server.get_local_port()) == ERR_ALREADY_IN_USE, "A running relay cannot start twice")
	check(client.bind(0, "127.0.0.1") == OK, "Client socket binds")
	client.set_dest_address("127.0.0.1", relay.listen_port)
	relay.set_seed(1234)
	# The server learns the relay's upstream address from the first datagram.
	client.put_packet(PackedByteArray([0]))
	check(not receive(server, 500).is_empty(), "A datagram reaches the server unchanged in time")
	relay_ip = server.get_packet_ip()
	relay_port = server.get_packet_port()
	server.set_dest_address(relay_ip, relay_port)
	server.put_packet(PackedByteArray([1]))
	check(receive(client, 500) == PackedByteArray([1]), "Replies return to the client")

	relay.configure(NetSimulator.UP, 60.0)
	relay.configure(NetSimulator.DOWN, 25.0)
	# More samples let the bound describe typical delivery even when several
	# receiver wakeups run late in the same window.
	var up := delays(client, server, 20)
	var down := delays(server, client, 20)
	print("Relay delays: up %s ms, down %s ms" % [up, down])
	check(within(up, 59.0, 60.0 + SCHEDULER_SLACK_MS), "Upstream latency is applied within tolerance")
	check(within(down, 24.0, 25.0 + SCHEDULER_SLACK_MS), "Downstream latency is applied independently")

	check_live_latency_change()
	relay.set_round_trip(100.0, 40.0)
	check(relay.symmetric() and is_equal_approx(relay.conditions(NetSimulator.DOWN)["latency_ms"], 50.0), "Round-trip settings split evenly per direction")
	var jittered := delays(client, server, 30)
	print("Jittered delays: %s ms" % jittered)
	check(within(jittered, 29.0, 70.0 + SCHEDULER_SLACK_MS) and NetStats.percentile(jittered, 0.9) - jittered[0] > 15.0, "Jitter spreads delays within its bound")

	relay.configure(NetSimulator.BOTH, 0.0)
	relay.reset_stats()
	relay.configure(NetSimulator.UP, 0.0, 0.0, 20.0)
	var arrived := burst(client, server, 2000, "up")
	var stats: Dictionary = relay.stats()
	print("Upstream loss: %d of 2000 arrived, stats %s" % [arrived, stats["up"]])
	check(arrived >= 1540 and arrived <= 1660, "Upstream loss rate stays near 20%")
	check(stats["up"]["dropped_packets"] == 2000 - arrived and stats["up"]["received_packets"] == 2000, "Loss statistics account for every datagram")

	relay.configure(NetSimulator.UP, 0.0)
	relay.configure(NetSimulator.DOWN, 0.0, 0.0, 0.0, 10.0)
	relay.reset_stats()
	arrived = burst(server, client, 2000, "down")
	stats = relay.stats()
	print("Downstream duplication: %d datagrams from 2000, stats %s" % [arrived, stats["down"]])
	check(arrived >= 2140 and arrived <= 2260, "Downstream duplication rate stays near 10%")
	check(stats["down"]["forwarded_packets"] == arrived and stats["down"]["duplicated_packets"] == arrived - 2000, "Duplication statistics match deliveries")
	check(stats["up"]["received_packets"] == 0, "Each direction keeps its own statistics")

	# Stopping delivers queued datagrams at once, so disconnect notices are not lost.
	relay.configure(NetSimulator.UP, 2000.0)
	client.put_packet(PackedByteArray([7]))
	var deadline := Time.get_ticks_msec() + 1000
	while relay.stats()["up"]["queued_packets"] == 0 and Time.get_ticks_msec() < deadline:
		OS.delay_usec(500)
	check(relay.stats()["up"]["queued_packets"] == 1, "The delayed datagram is queued before stopping")
	var stopped_at := Time.get_ticks_msec()
	relay.stop()
	check(receive(server, 300) == PackedByteArray([7]) and Time.get_ticks_msec() - stopped_at < 300, "Stopping flushes queued datagrams")
	check(not relay.is_running() and relay.listen_port == 0, "The relay stops cleanly")
	var scripted := NetSimulator.new()
	check(scripted.configure_from_args(PackedStringArray(["--netsim-rtt=150", "--netsim-jitter=30", "--netsim-loss=5"])), "Simulator arguments enable the relay")
	check(scripted.conditions(NetSimulator.UP) == {"latency_ms": 75.0, "jitter_ms": 15.0, "loss_percent": 5.0, "duplicate_percent": 0.0}, "Simulator arguments set round-trip conditions")
	check(not NetSimulator.new().configure_from_args(PackedStringArray(["--offline"])), "The relay stays off without simulator arguments")
	server.close()
	client.close()
	print("Network simulator checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_live_latency_change() -> void:
	# Queue a datagram under the old latency first. The next datagram should
	# overtake it even if the socket or relay thread is briefly descheduled.
	var queued_packet := PackedByteArray([42])
	var live_packet := PackedByteArray([43])
	relay.configure(NetSimulator.UP, 1500.0)
	client.put_packet(queued_packet)
	var deadline := Time.get_ticks_msec() + 1000
	while relay.stats()["up"]["queued_packets"] == 0 and Time.get_ticks_msec() < deadline:
		OS.delay_usec(500)
	check(relay.stats()["up"]["queued_packets"] == 1, "The old-latency datagram is queued before reconfiguration")
	relay.configure(NetSimulator.UP, 0.0)
	client.put_packet(live_packet)
	var first := receive(server, 3000)
	var second := receive(server, 3000)
	check(first == live_packet and second == queued_packet, "New traffic uses the lower latency and overtakes queued traffic")


## Waits up to `timeout_ms` for one datagram.
func receive(socket: PacketPeerUDP, timeout_ms: int) -> PackedByteArray:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if socket.get_available_packet_count() > 0:
			return socket.get_packet()
		pass # Spin: OS sleeps can last a 15.6 ms timer tick on Windows.
	return PackedByteArray()


## Sends `count` datagrams one at a time; returns the sorted delays in ms.
func delays(sender: PacketPeerUDP, receiver: PacketPeerUDP, count: int) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for index in count:
		var sent := Time.get_ticks_usec()
		var packet := PackedByteArray([index])
		sender.put_packet(packet)
		var arrived := receive(receiver, 1000)
		var elapsed := (Time.get_ticks_usec() - sent) / 1000.0
		check(arrived == packet, "Timing probe %d reaches its receiver" % index)
		result.append(elapsed)
	result.sort()
	return result


## No delay below `low`, and at least 75% of them at most `high`. The upper
## bound excludes the scheduler's tail while still requiring typical delivery
## at the configured delay. `delays()` separately checks every packet arrives.
func within(samples: PackedFloat32Array, low: float, high: float) -> bool:
	return samples[0] >= low and NetStats.percentile(samples, 0.75) <= high


## Drains each batch before sending the next, so the kernel's receive buffer
## stays bounded even when the receiver thread loses its turn on a busy runner.
func burst(sender: PacketPeerUDP, receiver: PacketPeerUDP, count: int, direction: String) -> int:
	var arrived := 0
	for start in range(0, count, 20):
		var end := mini(start + 20, count)
		for index in range(start, end):
			sender.put_packet(PackedByteArray([index & 255, index >> 8]))
		var deadline := Time.get_ticks_msec() + 1000
		var drained := false
		while not drained and Time.get_ticks_msec() < deadline:
			while receiver.get_available_packet_count() > 0:
				receiver.get_packet()
				arrived += 1
			var counters: Dictionary = relay.stats()[direction]
			drained = counters["received_packets"] == end and counters["queued_packets"] == 0 and arrived == counters["forwarded_packets"]
			if not drained:
				OS.delay_usec(500)
		if not drained:
			check(false, "Relay batch reaches %d %s packets before the receive deadline" % [end, direction])
			return arrived
	return arrived
