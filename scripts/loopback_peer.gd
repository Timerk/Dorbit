class_name LoopbackPeer
extends MultiplayerPeerExtension
## An in-memory MultiplayerPeer linking SceneMultiplayer instances in one process.
## Offline mode connects its client to an in-process dedicated server through it,
## because browsers cannot open ENet's UDP sockets. Packets arrive on the
## receiver's next poll, in order; nothing is dropped, so every mode is reliable.

const MAX_PACKET_SIZE: int = 1 << 24

var unique_id: int = 1
var status := CONNECTION_DISCONNECTED
## Server: client id -> WeakRef(LoopbackPeer). Client: {1: WeakRef(server)}.
var links: Dictionary[int, WeakRef] = {}
## Each entry is [sender, packet, channel, transfer mode].
var incoming: Array[Array] = []
var connects: Array[int] = []
var disconnects: Array[int] = []
## Server: clients whose peer_connected has been emitted.
var announced: Dictionary[int, bool] = {}
var target: int = 0
var channel: int = 0
var mode := TRANSFER_MODE_RELIABLE
var refusing: bool = false
var next_client_id: int = 2


## A listening server peer with unique ID 1. Join clients with connect_client().
static func create_server() -> LoopbackPeer:
	var server := LoopbackPeer.new()
	server.status = CONNECTION_CONNECTED
	return server


## A client peer that connects on its first poll. Each call adds another client.
func connect_client() -> LoopbackPeer:
	var client := LoopbackPeer.new()
	client.unique_id = next_client_id
	next_client_id += 1
	client.status = CONNECTION_CONNECTING
	client.links[1] = weakref(self)
	links[client.unique_id] = weakref(client)
	return client


func linked(id: int) -> LoopbackPeer:
	var link: WeakRef = links.get(id)
	return link.get_ref() as LoopbackPeer if link != null else null


func _poll() -> void:
	if status == CONNECTION_CONNECTING:
		var server := linked(1)
		if server == null or server.status != CONNECTION_CONNECTED or server.refusing:
			_close()
			return
		status = CONNECTION_CONNECTED
		server.connects.append(unique_id)
		peer_connected.emit(1)
		return
	for id in connects:
		announced[id] = true
		peer_connected.emit(id)
	connects.clear()
	# A peer that closed is announced once SceneMultiplayer has read what it sent.
	for id in disconnects.duplicate():
		if not sent_by(id):
			disconnects.erase(id)
			links.erase(id)
			announced.erase(id)
			peer_disconnected.emit(id)
	# Likewise, a client whose server closed first reads the server's last packets.
	if unique_id != 1 and status == CONNECTION_CONNECTED and linked(1) == null and incoming.is_empty():
		_close()


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if status != CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	# A packet for a peer that has just left is dropped, as it would be in flight.
	for id: int in links:
		if target == id or target == 0 or (target < 0 and -target != id):
			var peer := linked(id)
			if peer != null and peer.status == CONNECTION_CONNECTED and not id in disconnects:
				peer.incoming.append([unique_id, buffer.duplicate(), channel, mode])
	return OK


func _get_packet_script() -> PackedByteArray:
	return incoming.pop_front()[1] if not incoming.is_empty() else PackedByteArray()


func _get_available_packet_count() -> int:
	return incoming.size()


func _get_packet_peer() -> int:
	return incoming[0][0] if not incoming.is_empty() else 0


func _get_packet_channel() -> int:
	return incoming[0][2] if not incoming.is_empty() else 0


func _get_packet_mode() -> TransferMode:
	return incoming[0][3] if not incoming.is_empty() else TRANSFER_MODE_RELIABLE


func _get_max_packet_size() -> int:
	return MAX_PACKET_SIZE


func _set_transfer_channel(value: int) -> void:
	channel = value


func _get_transfer_channel() -> int:
	return channel


func _set_transfer_mode(value: TransferMode) -> void:
	mode = value


func _get_transfer_mode() -> TransferMode:
	return mode


func _set_target_peer(value: int) -> void:
	target = value


func _is_server() -> bool:
	return unique_id == 1


func _get_unique_id() -> int:
	return unique_id


func _get_connection_status() -> ConnectionStatus:
	return status


func _is_server_relay_supported() -> bool:
	return false


func _set_refuse_new_connections(value: bool) -> void:
	refusing = value


func _is_refusing_new_connections() -> bool:
	return refusing


## Like ENet, the other end learns of the disconnection on its next poll. Packets
## this end already sent stay deliverable unless `force` discards them too.
func _disconnect_peer(id: int, force: bool) -> void:
	var peer := linked(id)
	links.erase(id)
	# SceneMultiplayer forgets the peer now: drop its queued packets, and any
	# connection or disconnection this end has yet to announce for it.
	forget(id)
	connects.erase(id)
	disconnects.erase(id)
	announced.erase(id)
	if peer != null:
		if force:
			peer.forget(unique_id)
		peer.lost(unique_id)


func _close() -> void:
	for id: int in links.keys():
		var peer := linked(id)
		if peer != null:
			peer.lost(unique_id)
	links.clear()
	incoming.clear()
	connects.clear()
	disconnects.clear()
	announced.clear()
	status = CONNECTION_DISCONNECTED


func lost(id: int) -> void:
	if id == 1:
		# A client whose server went away closes once it has read its packets.
		links.erase(1)
		return
	if not announced.has(id):
		# Never announced, whether or not either side polled: SceneMultiplayer
		# would reject its packets, so it leaves silently and they are dropped.
		forget(id)
		connects.erase(id)
		links.erase(id)
	elif links.has(id) and not id in disconnects:
		disconnects.append(id)


func sent_by(sender: int) -> bool:
	for packet in incoming:
		if packet[0] == sender:
			return true
	return false


## Drops every queued packet from one sender.
func forget(sender: int) -> void:
	for index in range(incoming.size() - 1, -1, -1):
		if incoming[index][0] == sender:
			incoming.remove_at(index)
