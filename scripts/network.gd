extends Node
## LAN networking: ENet (UDP) game connection + room search over UDP.
## Room search: the phone that is looking asks every address on its Wi-Fi / hotspot and the
## host answers it directly. (A broadcast from the host is not enough: a phone that shares
## its hotspot can send broadcasts to mobile data instead, so nobody sees the room.)
## A room starts as a lobby; the match begins when the host calls start_match().
## The host is authoritative: clients send inputs, host sends world snapshots.

signal game_started
signal game_ended(reason: String)
signal rooms_changed
signal lobby_changed      # entered a lobby, or its players / settings changed
signal state_received(state: Dictionary)

const GAME_PORT := 7777
const DISCOVERY_PORT := 7778
const MAX_PLAYERS := 8
const MAGIC := "SKYFIRE_SQUAD_V15"

const PROFILE := "user://profile.cfg"

const MAX_SKIN: int = preload("res://scripts/soldier_rig.gd").LOOKS - 1
const MAX_FLAME := 7   # the last colour in soldier_rig.gd: FLAME_NAMES
const MAX_GUN := 5     # the last place in Weapons.START_CHOICES

var player_name := "Player"
var skin := 0          # chosen soldier
var start_gun := 0     # index in Weapons.START_CHOICES: only for the soldier on the home page
var flame := 0         # colour of your jetpack flame
var profiles := {}     # host only: peer_id -> [skin, start_gun, flame, level]
var is_host := false
var names := {}    # host only: peer_id -> display name
var inputs := {}   # host only: peer_id -> {move, aim, shoot}
var rooms := {}    # discovered rooms: ip -> {id, name, players, max, map, mode, playing, seen}
var in_lobby := false
var in_match := false
var lobby_names := []    # everybody in the lobby, host first

# mobile data / VPN adapters: friends are never there
const SKIP_ADAPTERS := ["rmnet", "ccmni", "pdp", "tun", "ppp", "clat", "v4-", "lo", "dummy", "p2p-dev"]
const SCAN_EVERY := 2.0          # seconds between two searches of the whole network
const SCAN_PER_FRAME := 16

var _room_id := 0
var _responder: PacketPeerUDP    # host: answers phones that are searching
var _searcher: PacketPeerUDP     # client: asks for rooms
var _scan_queue := []
var _scan_timer := 0.0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) == OK:
		player_name = str(cfg.get_value("me", "name", player_name)).left(16)
		skin = clampi(int(cfg.get_value("me", "skin", 0)), 0, MAX_SKIN)
		start_gun = clampi(int(cfg.get_value("me", "gun", 0)), 0, MAX_GUN)
		flame = clampi(int(cfg.get_value("me", "flame", 0)), 0, MAX_FLAME)
		if not Progress.is_open("skin", skin):
			skin = 0
		if not Progress.is_open("flame", flame):
			flame = 0


func save_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("me", "name", player_name)
	cfg.set_value("me", "skin", skin)
	cfg.set_value("me", "gun", start_gun)
	cfg.set_value("me", "flame", flame)
	cfg.save(PROFILE)


# ---------------------------------------------------------------- host / join

func host_game() -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(GAME_PORT, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_host = true
	names = {1: player_name}
	profiles = {1: [skin, start_gun, flame, Progress.level()]}
	inputs = {}
	stop_discovery()
	_room_id = randi()
	_responder = PacketPeerUDP.new()
	if _responder.bind(DISCOVERY_PORT, "0.0.0.0") != OK:
		push_warning("Port %d is busy: friends must join with the host IP" % DISCOVERY_PORT)
		_responder = null
	in_match = false
	in_lobby = true
	GameRules.bot_count = 0          # friends only, until the host adds bots in the lobby
	update_lobby()
	return OK


## Host: tell everybody who is here and what the settings are.
func update_lobby() -> void:
	if not is_host or not in_lobby:
		return
	lobby_names = names.values()
	receive_lobby.rpc(lobby_names, GameRules.to_dict())
	lobby_changed.emit()


## Host: leave the lobby and start playing, for everybody.
func start_match() -> void:
	if not is_host or not in_lobby:
		return
	in_lobby = false
	in_match = true
	for id in names:
		if id != 1:
			begin_match.rpc_id(id, GameRules.to_dict())
	game_started.emit()


## Single player vs bots: no network at all, this phone is the "host".
func start_offline() -> void:
	stop_discovery()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_host = true
	names = {1: player_name}
	profiles = {1: [skin, start_gun, flame, Progress.level()]}
	inputs = {}
	game_started.emit()


func join_game(ip: String) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), GAME_PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_host = false
	return OK


func leave_game(reason := "") -> void:
	close_connection()
	game_ended.emit(reason)


func close_connection() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_host = false
	in_lobby = false
	in_match = false
	names.clear()
	profiles.clear()
	inputs.clear()
	lobby_names = []
	if _responder:
		_responder.close()
		_responder = null


# ---------------------------------------------------------------- discovery

func start_discovery() -> void:
	stop_discovery()
	_searcher = PacketPeerUDP.new()
	_searcher.set_broadcast_enabled(true)
	if _searcher.bind(0, "0.0.0.0") != OK:
		push_warning("Could not search for rooms")
		_searcher = null
	_scan_queue = []
	_scan_timer = 0.0


func stop_discovery() -> void:
	if _searcher:
		_searcher.close()
		_searcher = null
	rooms.clear()


func _process(delta: float) -> void:
	if _responder:
		_answer_searches()
	if _searcher:
		_search(delta)


func _answer_searches() -> void:
	while _responder.get_available_packet_count() > 0:
		var question := _responder.get_packet()
		if question.get_string_from_utf8() != MAGIC + "?":
			continue
		_responder.set_dest_address(_responder.get_packet_ip(), _responder.get_packet_port())
		_responder.put_packet(JSON.stringify({"magic": MAGIC, "id": _room_id, "name": player_name,
				"players": names.size(), "max": MAX_PLAYERS, "map": GameRules.map_index,
				"mode": GameRules.mode, "playing": in_match}).to_utf8_buffer())


func _search(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer <= 0.0 and _scan_queue.is_empty():
		_scan_timer = SCAN_EVERY
		_scan_queue = _addresses_to_ask()
	var question := (MAGIC + "?").to_utf8_buffer()
	for i in mini(SCAN_PER_FRAME, _scan_queue.size()):
		_searcher.set_dest_address(_scan_queue.pop_front(), DISCOVERY_PORT)
		_searcher.put_packet(question)

	var changed := false
	while _searcher.get_available_packet_count() > 0:
		var pkt := _searcher.get_packet()
		var ip := _searcher.get_packet_ip()
		var data = JSON.parse_string(pkt.get_string_from_utf8())
		if not (data is Dictionary) or data.get("magic", "") != MAGIC:
			continue
		var id := int(data.get("id", 0))
		var known := false             # the same host can answer from two addresses
		for other in rooms:
			known = known or (other != ip and rooms[other]["id"] == id)
		if known:
			continue
		var room := {"id": id, "name": str(data.get("name", "?")).left(16), "players": int(data.get("players", 0)),
				"max": int(data.get("max", MAX_PLAYERS)), "map": int(data.get("map", 0)),
				"mode": int(data.get("mode", 0)), "playing": bool(data.get("playing", false))}
		var before: Dictionary = rooms.get(ip, {}).duplicate()
		before.erase("seen")
		changed = changed or before != room
		room["seen"] = Time.get_ticks_msec()
		rooms[ip] = room
	var now := Time.get_ticks_msec()
	for ip in rooms.keys():
		if now - int(rooms[ip]["seen"]) > 7000:
			rooms.erase(ip)
			changed = true
	if changed:
		rooms_changed.emit()


## Rooms we know first, then every address next to ours (a.b.c.1 - a.b.c.254).
func _addresses_to_ask() -> Array:
	var out := rooms.keys()
	out.append("255.255.255.255")
	for ip in get_local_ips().slice(0, 4):
		var net: String = ip.substr(0, ip.rfind("."))
		for i in range(1, 255):
			var a := "%s.%d" % [net, i]
			if not out.has(a):
				out.append(a)
	return out


## Our addresses on Wi-Fi / hotspot / cable, not the ones on mobile data.
func get_local_ips() -> Array:
	var out := []
	for adapter in IP.get_local_interfaces():
		var adapter_name := String(adapter["name"]).to_lower()
		if SKIP_ADAPTERS.any(func(s): return adapter_name.begins_with(s)):
			continue
		for ip in adapter["addresses"]:
			if _is_private(ip) and not out.has(ip):
				out.append(ip)
	return out


func _is_private(ip: String) -> bool:
	var p := ip.split(".")
	if p.size() != 4:
		return false
	return p[0] == "10" or (p[0] == "192" and p[1] == "168") or (p[0] == "172" and int(p[1]) >= 16 and int(p[1]) <= 31)


# ---------------------------------------------------------------- signals

func _on_peer_connected(id: int) -> void:
	if not is_host:
		return
	_be_patient(id)
	# the player is added when their name arrives: see register_name


## Building a map takes a few seconds on a phone: do not drop the connection meanwhile.
func _be_patient(id: int) -> void:
	var peer := (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(id)
	if peer:
		peer.set_timeout(0, 15000, 30000)


func _on_peer_disconnected(id: int) -> void:
	if is_host:
		names.erase(id)
		profiles.erase(id)
		inputs.erase(id)
		update_lobby()


func _on_connected_to_server() -> void:
	_be_patient(1)
	register_name.rpc_id(1, player_name, skin, start_gun + 10 * flame + 1000 * Progress.level())      # one number: older hosts expect only the gun
	stop_discovery()
	# next the host sends the lobby (receive_lobby), or the match if it is already running (begin_match)


func _on_connection_failed() -> void:
	leave_game("Could not connect to host")


func _on_server_disconnected() -> void:
	leave_game("Host left the game")


# ---------------------------------------------------------------- RPCs

@rpc("any_peer", "call_remote", "reliable")
func register_name(n: String, their_skin: int, their_gun: int) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	var clean := n.strip_edges().left(16)
	names[id] = clean if clean != "" else "Player"
	their_gun = maxi(0, their_gun)
	profiles[id] = [clampi(their_skin, 0, MAX_SKIN), clampi(their_gun % 10, 0, MAX_GUN), clampi(their_gun / 10 % 100, 0, MAX_FLAME), clampi(their_gun / 1000, 1, Progress.MAX_LEVEL)]
	if in_match:
		begin_match.rpc_id(id, GameRules.to_dict())
	else:
		update_lobby()


@rpc("authority", "call_remote", "reliable")
func receive_lobby(who: Array, rules: Dictionary) -> void:
	GameRules.from_dict(rules)
	lobby_names = who
	in_lobby = true
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func begin_match(rules: Dictionary) -> void:
	GameRules.from_dict(rules)
	in_lobby = false
	in_match = true
	game_started.emit()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func submit_input(move: Vector2, aim: float, shoot: bool, sw: int, gr: int, ml: int, pk: int, rl: int, nt: int) -> void:
	# sw/gr/ml/pk/rl are press COUNTERS, so a lost UDP packet never loses a press
	if is_host:
		inputs[multiplayer.get_remote_sender_id()] = {"move": move.limit_length(1.0), "aim": aim,
				"shoot": shoot, "sw": sw, "gr": gr, "ml": ml, "pk": pk, "rl": rl, "nt": clampi(nt, 0, 1)}


@rpc("authority", "call_remote", "unreliable_ordered")
func receive_state(packed: PackedByteArray, size: int) -> void:
	var raw := packed.decompress(clampi(size, 0, 65536), FileAccess.COMPRESSION_DEFLATE)
	var s = bytes_to_var(raw) if raw.size() > 0 else null
	if s is Dictionary:
		state_received.emit(s)


## Client: milliseconds for a message to the host and back.
func round_trip() -> float:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var peer := enet.get_peer(1) if enet else null
	return peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) if peer else 0.0


## Snapshots are squeezed so they fit in one network packet.
func send_state(s: Dictionary) -> void:
	var raw := var_to_bytes(s)
	receive_state.rpc(raw.compress(FileAccess.COMPRESSION_DEFLATE), raw.size())
