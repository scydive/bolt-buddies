extends Node
## Autoload singleton "Network".
##
## Handles hosting / joining, tells the game when players come and go,
## and keeps a shared clock so every machine agrees on "what time it is".
##
## Network model (keep this in mind for the whole project):
## - One player HOSTS. The host has peer id 1 and is the "server".
## - Up to 3 others JOIN, either through Steam (a lobby and an invite, see
##   autoload/steam_link.gd and scripts/net/link_peer.gd) or by IP address
##   (ENet, for LAN play and for testing without Steam).
## - The host decides what exists (spawns players, and later the vehicle).
## - Each player moves their own character and tells everyone else where it is.

signal connection_succeeded
signal connection_failed(reason: String)
signal server_disconnected
signal player_joined(peer_id: int)
signal player_left(peer_id: int)

const DEFAULT_PORT := 7777
const MAX_PLAYERS := 4

## Name shown above this player's head. Set from the main menu.
var player_name := "Player"
## A message for the menu to show after a scene reload (e.g. "Host left").
var last_message := ""
## Host: peers that have loaded the level (see main.gd), so it's safe to send
## them messages for nodes in it that aren't reliable (snapshots).
var peers_with_level := {}
## A Steam lobby to join after the scene reloads (an invite accepted mid-game).
var pending_lobby := 0
## The port we host direct (ENet) games on; 0 when we're not hosting one.
var hosted_port := 0

# --- Shared clock -----------------------------------------------------------
# The host's clock is the "true" time. Clients estimate the difference
# between their clock and the host's by pinging the host a few times.
# Anything that moves on a fixed schedule (like the test platform) uses
# get_time(), so it is in the same place on every screen.
const CLOCK_SAMPLES_AT_JOIN := 8
const CLOCK_RESYNC_SECONDS := 5.0
const CLOCK_MAX_CORRECTION_PER_SECOND := 0.05
## Further off than this (an early sample caught a loading stall), jump instead.
const CLOCK_SNAP_ERROR := 0.25

var _clock_offset := 0.0
var _clock_target_offset := 0.0
var _clock_has_sample := false
var _clock_best_rtt := INF
var _clock_samples_left := 0
var _clock_timer: Timer


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	SteamLink.member_left.connect(_on_link_member_left)

	_clock_timer = Timer.new()
	_clock_timer.one_shot = true
	_clock_timer.timeout.connect(_send_clock_ping)
	add_child(_clock_timer)


func _process(delta: float) -> void:
	# Nudge the clock gently towards the latest estimate instead of jumping,
	# so moving objects never teleport.
	_clock_offset = move_toward(_clock_offset, _clock_target_offset,
			CLOCK_MAX_CORRECTION_PER_SECOND * delta)


# --- Public API -------------------------------------------------------------

func host_game(port: int = DEFAULT_PORT) -> Error:
	peers_with_level.clear()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	hosted_port = port
	_reset_clock()
	_clock_has_sample = true # The host IS the clock.
	return OK


## The addresses friends can join this PC with, most useful first:
## [{kind = "Tailscale" / "LAN" / "Network", address = "100.101.1.2"}, ...].
## Tailscale hands out 100.64.0.0 - 100.127.255.255; home networks use
## 192.168.x, 10.x and 172.16-31.x. Loopback and "no network" (169.254.x)
## addresses are left out, and so is IPv6 (people type these by hand).
static func join_addresses() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for address: String in IP.get_local_addresses():
		var kind := address_kind(address)
		if not kind.is_empty():
			found.append({kind = kind, address = address})
	var order := ["Tailscale", "LAN", "Network"]
	found.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return order.find(x.kind) < order.find(y.kind))
	return found


## "Tailscale", "LAN" or "Network"; "" for addresses nobody else can use.
static func address_kind(address: String) -> String:
	var parts := address.split(".")
	if parts.size() != 4 or address.begins_with("127.") or address.begins_with("169.254."):
		return ""
	var a := parts[0].to_int()
	var b := parts[1].to_int()
	if a == 100 and b >= 64 and b <= 127:
		return "Tailscale"
	if a == 192 and b == 168 or a == 10 or a == 172 and b >= 16 and b <= 31:
		return "LAN"
	return "Network"


func join_game(address: String, port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	_reset_clock()
	return OK


## Host over a link (Steam, or the UDP test link) instead of ENet.
func host_on_link(link: Object) -> Error:
	peers_with_level.clear()
	var peer := LinkPeer.new()
	var err := peer.create_host(link)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	hosted_port = 0 # Friends come in through the link, not an address.
	_reset_clock()
	_clock_has_sample = true
	return OK


## Join the host with this account number over a link.
func join_on_link(link: Object, host_account: int) -> Error:
	var peer := LinkPeer.new()
	var err := peer.create_client(link, host_account)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	_reset_clock()
	return OK


## Playing over Steam (so friends can be invited).
func is_steam_game() -> bool:
	return multiplayer.multiplayer_peer is LinkPeer \
			and (multiplayer.multiplayer_peer as LinkPeer).link == SteamLink


func leave_game() -> void:
	hosted_port = 0
	_clock_timer.stop()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	SteamLink.leave_lobby()


func is_online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null \
			and not (peer is OfflineMultiplayerPeer) \
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Seconds on the shared clock. Same value on every machine (within a few ms).
func get_time() -> float:
	return _local_time() + _clock_offset


# --- Connection events ------------------------------------------------------

func _on_peer_connected(peer_id: int) -> void:
	# Only the host acts on this; it is the one that spawns players.
	if multiplayer.is_server():
		player_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	peers_with_level.erase(peer_id)
	if multiplayer.is_server():
		player_left.emit(peer_id)


func _on_connected_to_server() -> void:
	_clock_samples_left = CLOCK_SAMPLES_AT_JOIN
	_send_clock_ping()
	connection_succeeded.emit()


func _on_connection_failed() -> void:
	leave_game()
	connection_failed.emit("Could not connect to host.")


func _on_server_disconnected() -> void:
	leave_game()
	server_disconnected.emit()


func _on_link_member_left(account: int) -> void:
	var peer := multiplayer.multiplayer_peer as LinkPeer
	if peer:
		peer.drop_account(account)


# --- Clock sync -------------------------------------------------------------

func _local_time() -> float:
	return Time.get_ticks_usec() / 1_000_000.0


func _reset_clock() -> void:
	_clock_offset = 0.0
	_clock_target_offset = 0.0
	_clock_has_sample = false
	_clock_best_rtt = INF


func _send_clock_ping() -> void:
	if not is_online() or multiplayer.is_server():
		return
	_clock_ping.rpc_id(1, _local_time())
	# A burst of quick samples right after joining, then an occasional check.
	if _clock_samples_left > 0:
		_clock_samples_left -= 1
		_clock_timer.start(0.2)
	else:
		_clock_timer.start(CLOCK_RESYNC_SECONDS)


## Client -> host: "what time is it?"
@rpc("any_peer", "call_remote", "unreliable")
func _clock_ping(client_time: float) -> void:
	if not multiplayer.is_server():
		return
	_clock_pong.rpc_id(multiplayer.get_remote_sender_id(), client_time, get_time())


## Host -> client: "when you asked, it was host_time".
@rpc("authority", "call_remote", "unreliable")
func _clock_pong(client_time: float, host_time: float) -> void:
	var now := _local_time()
	var rtt := now - client_time
	# Samples with the shortest round trip are the most accurate.
	# Accept anything close to the best we've seen (the network can change).
	if _clock_has_sample and rtt > _clock_best_rtt * 1.5 + 0.005:
		return
	_clock_best_rtt = minf(_clock_best_rtt, rtt)
	var estimated_offset := host_time + rtt * 0.5 - now
	if not _clock_has_sample or absf(estimated_offset - _clock_offset) > CLOCK_SNAP_ERROR:
		# First sample: jump straight there (nothing is moving yet for us).
		# Way off: the earlier samples were skewed by a loading stall, and
		# easing back would leave everything seconds late for a long time.
		_clock_offset = estimated_offset
		_clock_has_sample = true
	_clock_target_offset = estimated_offset
