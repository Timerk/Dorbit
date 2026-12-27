extends "res://tests/dedicated_server_test.gd"
## A differing Combat RPC table must be rejected before any gameplay packets arrive.

# --print-protocol at 6ce4c724, before invitation withdrawal joined the RPC table.
const PRE_WITHDRAW_PROTOCOL := "58e3e3873b85df6009fdb87418ac989a0465a05052a61f3e880ba08f29e8f8c4"


func run() -> void:
	var server := make_sector("CompatibilityServer", true)
	var original: Script = server.session.combat.get_script()
	var original_source := original.source_code.replace("\r\n", "\n")
	# Reproduce an extra RPC from another gameplay branch while keeping flight compatible.
	var different := GDScript.new()
	different.source_code = 'extends SessionCombat\n\n@rpc("any_peer", "call_remote", "reliable")\nfunc fixture_request(life: int, action: String, offer: String, run: String) -> void:\n\tpass\n'
	check(different.reload() == OK, "Mismatched combat fixture compiles")
	server.session.combat.set_script(different)
	server.session.combat.session = server.session
	var client := make_sector("CompatibilityClient")
	if DisplayServer.get_name() != "headless":
		var viewport := client.get_parent() as SubViewport
		viewport.size = Vector2i(1280, 720)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var display := TextureRect.new()
		display.texture = viewport.get_texture()
		display.size = viewport.size
		root.add_child(display)
		root.content_scale_size = viewport.size
		root.size = viewport.size
	client.session.credential_id = "pilot0"
	client.session.credential_token = test_token(0)
	client.client_only = true
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	# The client refuses this server, which then drops the challenge when the peer leaves.
	await wait_until(func(): return server.session.challenges.is_empty())
	check(not client.session.active and server.session.ships.is_empty(), "Different Combat RPC tables cannot enter the sector")
	check(client.session.status.contains("build"), "Build mismatch gives an actionable connection message")
	check(server.session.pilot_ids.is_empty() and server.session.challenges.is_empty(), "Incompatible peers reserve no pilot login or challenge")
	# A changed signature can keep the same names and still misinterpret packets.
	different = GDScript.new()
	different.source_code = original_source.replace("class_name SessionCombat\n", "").replace(
		'func show_laser(start: Vector3, finish: Vector3, hostile: bool, ammo_type: String = "x1", visit: int = -1)',
		'func show_laser(start: Vector3, finish: Vector3, hostile: bool, ammo_type: String = "x1", visit: int = -1, extra: bool = false)')
	check(different.reload() == OK, "Changed-argument fixture compiles")
	server.session.combat.set_script(different)
	server.session.combat.session = server.session
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and server.session.ships.is_empty(), "Changed RPC arguments are rejected before gameplay")
	different = GDScript.new()
	different.source_code = 'extends SessionCombat\n\n@rpc("authority", "call_local", "unreliable", 4)\nfunc show_laser(start: Vector3, finish: Vector3, hostile: bool, ammo_type: String = "x1", visit: int = -1) -> void:\n\tpass\n'
	check(different.reload() == OK, "Changed-channel fixture compiles")
	server.session.combat.set_script(different)
	server.session.combat.session = server.session
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and server.session.ships.is_empty(), "Changed RPC transport settings are rejected before gameplay")
	server.session.combat.set_script(original)
	server.session.combat.session = server.session
	await check_pre_withdraw_build(server, client)
	server.multiplayer.peer_authenticating.disconnect(server.session.begin_authentication)
	var legacy := func(id: int): server.multiplayer.send_auth(id, Crypto.new().generate_random_bytes(32))
	server.multiplayer.peer_authenticating.connect(legacy)
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and client.session.status.contains("build"), "Older servers without a compatibility handshake are rejected clearly")
	server.multiplayer.peer_authenticating.disconnect(legacy)
	# Schema 17 previews share this RPC table but pack world entries and profiles
	# without revisions, so only the schema separates their fingerprints.
	var preview := server.session.protocol_fingerprint(17)
	check(preview != server.session.protocol_fingerprint(), "Profile revisions change the protocol fingerprint")
	var prior_station := server.session.protocol_fingerprint(29)
	check(prior_station != server.session.protocol_fingerprint(),
		"Campaign builds from before Twin Tidal Docks have incompatible station collisions")
	check(server.session.protocol_fingerprint(30) != server.session.protocol_fingerprint(),
		"Older clients would misread the evasive burst in inputs and owner snapshots")
	var prior_campaign := server.session.protocol_fingerprint(28)
	check(FlightSession.NETWORK_SCHEMA == 33 and server.session.protocol_fingerprint(32) != server.session.protocol_fingerprint() and server.session.protocol_fingerprint(31) != server.session.protocol_fingerprint() and prior_campaign != server.session.protocol_fingerprint(),
		"Clients must recognize campaign interceptors in world snapshots")
	var prior_server := func(id: int): server.multiplayer.send_auth(id, JSON.stringify({"nonce": "00".repeat(32), "protocol": prior_campaign}).to_utf8_buffer())
	server.multiplayer.peer_authenticating.connect(prior_server)
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and client.session.status.contains("build"), "Clients reject servers without the reclamation protocol")
	server.multiplayer.peer_authenticating.disconnect(prior_server)
	server.multiplayer.peer_authenticating.connect(server.session.begin_authentication)
	client.multiplayer.auth_callback = func(id: int, data: PackedByteArray):
		var envelope: Dictionary = JSON.parse_string(data.get_string_from_utf8())
		var proof := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, client.session.credential_token.sha256_buffer(), envelope["nonce"].hex_decode())
		client.multiplayer.send_auth(id, JSON.stringify({"id": "pilot0", "proof": proof.hex_encode(), "protocol": preview}).to_utf8_buffer())
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and server.session.ships.is_empty() and server.session.pilot_ids.is_empty(), "Servers reject schema 17 preview clients before gameplay")
	# A peer cannot skip the server-side check by sending a valid pilot proof alone.
	client.multiplayer.auth_callback = func(id: int, data: PackedByteArray):
		var envelope: Dictionary = JSON.parse_string(data.get_string_from_utf8())
		var nonce: PackedByteArray = envelope["nonce"].hex_decode()
		var proof := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, client.session.credential_token.sha256_buffer(), nonce)
		client.multiplayer.send_auth(id, JSON.stringify({"id": "pilot0", "proof": proof.hex_encode(), "protocol": "wrong"}).to_utf8_buffer())
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and server.session.pilot_ids.is_empty(), "Server rejects incompatible proofs without reserving a pilot")
	client.multiplayer.auth_callback = client.session.authenticate
	client.session.join("127.0.0.1", test_port(24683))
	await wait_until(admitted.bind(client), 8.0, "client is admitted")
	await replicate(server)
	check(client.session.active and server.session.ships.size() == 1, "Matching builds connect after mismatch rejection")
	if client.session.active:
		client.session.launch()
		await wait_until(func(): return not client.preflight)
		var pilot: Pilot = server.session.ships[client.multiplayer.get_unique_id()]
		pilot.position = Vector3(0, 200, 0)
		server.alien.position = Vector3(0, 200, -100)
		server.alien.home_position = server.alien.position
		await replicate(server)
		client.player.position = pilot.position
		client.alien.position = server.alien.position
		client.select_target(client.alien)
		client.auto_fire = true
		client.weapon_status = client.player.firing_blocker(client.target)
		await physics_frame
		await send_fire(client)
		var shield := server.alien.shield
		server.session.combat.tick(0.01)
		# ENet effects normally arrive in milliseconds, before the 180 ms beam expires.
		var deadline := Time.get_ticks_msec() + 1000
		var visible_beam := false
		while Time.get_ticks_msec() < deadline and not visible_beam:
			await process_frame
			for child in client.get_children():
				if child is CombatEffect and child.laser and child.is_in_group("transient_feedback"):
					visible_beam = true
		check(server.alien.shield < shield, "Matching builds retain authoritative pilot laser damage")
		check(visible_beam, "The server-confirmed pilot shot creates a visible client laser mesh")
		if visible_beam and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var directory := ProjectSettings.globalize_path("res://build/validation")
			DirAccess.make_dir_recursive_absolute(directory)
			root.get_texture().get_image().save_png(directory.path_join("network-pilot-laser.png"))
	await finish()


func check_pre_withdraw_build(server: Sector, client: Sector) -> void:
	var old_server := func(id: int): server.multiplayer.send_auth(id, JSON.stringify({"nonce": "00".repeat(32), "protocol": PRE_WITHDRAW_PROTOCOL}).to_utf8_buffer())
	server.multiplayer.peer_authenticating.disconnect(server.session.begin_authentication)
	server.multiplayer.peer_authenticating.connect(old_server)
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and client.session.status.contains("build"), "Client rejects the pre-withdrawal server fingerprint")
	server.multiplayer.peer_authenticating.disconnect(old_server)
	server.multiplayer.peer_authenticating.connect(server.session.begin_authentication)
	client.multiplayer.auth_callback = func(id: int, data: PackedByteArray):
		var envelope: Dictionary = JSON.parse_string(data.get_string_from_utf8())
		var proof := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, client.session.credential_token.sha256_buffer(), envelope["nonce"].hex_decode())
		client.multiplayer.send_auth(id, JSON.stringify({"id": "pilot0", "proof": proof.hex_encode(), "protocol": PRE_WITHDRAW_PROTOCOL}).to_utf8_buffer())
	client.session.join("127.0.0.1", test_port(24683))
	await attempt_ended(client, "the incompatible login attempt ends")
	check(not client.session.active and server.session.ships.is_empty() and server.session.pilot_ids.is_empty(), "Server rejects authenticated pre-withdrawal client before admission")
	client.multiplayer.auth_callback = client.session.authenticate
