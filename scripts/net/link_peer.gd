class_name LinkPeer
extends MultiplayerPeerExtension
## A MultiplayerPeer that sends Godot's network packets over a "link": anything
## that can send bytes to another player by an account number. The real link
## is Steam (autoload/steam_link.gd, account = Steam ID, through Steam's relay
## servers, so nobody has to open ports). Tests use a local UDP link
## (scripts/net/udp_link.gd) so this code can be checked without Steam.
##
## To the rest of the game it looks exactly like ENet: host is peer 1, RPCs,
## the MultiplayerSpawner and MultiplayerSynchronizer all work unchanged.
##
## Shape of the network: clients only talk to the host. When a client sends
## something to another client, Godot sends it to the host, which passes it on
## ("server relay"), just like it does with ENet.
##
## A link needs these methods:
##   my_account() -> int
##   send(account: int, bytes: PackedByteArray, reliable: bool) -> void
##   receive() -> Array        # of [from_account: int, bytes: PackedByteArray]
##   allows(account: int) -> bool   # host: may this account join?

## The first byte of every message.
enum Msg { DATA, HELLO, WELCOME, BYE, PING }

## Seconds without hearing anything before a player counts as gone.
const TIMEOUT := 12.0
## Seconds a client keeps knocking before giving up.
const CONNECT_TIMEOUT := 15.0
const PING_EVERY := 1.0
const HELLO_EVERY := 1.0
## Steam's limit for one message is 512 KB.
const MAX_PACKET := 500 * 1024
const MAX_PEERS := 4

## Bytes before the game's data in a DATA message: type, mode, channel, seq(2).
const DATA_HEADER := 5

var link: Object

var _is_host := false
var _status := CONNECTION_DISCONNECTED
var _unique_id := 0
var _host_account := 0
var _peer_of := {} # account -> peer id
var _account_of := {} # peer id -> account
var _last_heard := {} # account -> time
var _next_peer_id := 2
## Packets waiting for Godot to read them: [peer id, data, channel, mode].
var _incoming: Array = []
var _target := 0
var _mode := TRANSFER_MODE_RELIABLE
var _channel := 0
var _refuse := false
var _started_at := 0.0
var _ping_at := 0.0
var _hello_at := 0.0
## "Unreliable ordered": the next number to send to / newest seen from
## [account, channel], so old packets that arrive late are thrown away.
var _seq_out := {}
var _seq_in := {}


# --- Starting ---------------------------------------------------------------

func create_host(the_link: Object) -> Error:
	_reset(the_link)
	_is_host = true
	_unique_id = 1
	_status = CONNECTION_CONNECTED
	return OK


func create_client(the_link: Object, host_account: int) -> Error:
	if host_account == 0:
		return ERR_INVALID_PARAMETER
	_reset(the_link)
	_host_account = host_account
	_unique_id = 0 # The host hands one out.
	_status = CONNECTION_CONNECTING
	_send(host_account, PackedByteArray([Msg.HELLO]), true)
	_hello_at = _now()
	return OK


## The link says this account is gone (left the lobby, or Steam gave up).
func drop_account(account: int) -> void:
	if _is_host:
		if _peer_of.has(account):
			_remove(account)
	elif account == _host_account and _status != CONNECTION_DISCONNECTED:
		_status = CONNECTION_DISCONNECTED


func account_of_peer(peer_id: int) -> int:
	if peer_id == _unique_id:
		return link.my_account() if link else 0
	if not _is_host:
		return _host_account if peer_id == 1 else 0
	return _account_of.get(peer_id, 0)


func _reset(the_link: Object) -> void:
	link = the_link
	_is_host = false
	_host_account = 0
	_peer_of.clear()
	_account_of.clear()
	_last_heard.clear()
	_incoming.clear()
	_seq_out.clear()
	_seq_in.clear()
	_next_peer_id = 2
	_started_at = _now()
	_ping_at = _now()


# --- Each frame -------------------------------------------------------------

func _poll() -> void:
	if link == null or _status == CONNECTION_DISCONNECTED:
		return
	for message: Array in link.receive():
		_handle(message[0], message[1])
		if _status == CONNECTION_DISCONNECTED:
			return
	var now := _now()
	if _status == CONNECTION_CONNECTING:
		if now - _started_at > CONNECT_TIMEOUT:
			_status = CONNECTION_DISCONNECTED
		elif now - _hello_at > HELLO_EVERY:
			_hello_at = now
			_send(_host_account, PackedByteArray([Msg.HELLO]), true)
		return
	if now - _ping_at > PING_EVERY:
		_ping_at = now
		for account: int in _last_heard:
			_send(account, PackedByteArray([Msg.PING]), false)
	for account: int in _last_heard.keys():
		if now - _last_heard[account] > TIMEOUT:
			if _is_host:
				_remove(account)
			else:
				_status = CONNECTION_DISCONNECTED
				return


func _handle(account: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var known := _last_heard.has(account)
	if known:
		_last_heard[account] = _now()
	match bytes[0]:
		Msg.DATA:
			if known and bytes.size() >= DATA_HEADER:
				_receive_data(account, bytes)
		Msg.HELLO:
			if _is_host:
				_on_hello(account)
		Msg.WELCOME:
			if not _is_host and account == _host_account \
					and _status == CONNECTION_CONNECTING and bytes.size() >= 5:
				_unique_id = bytes.decode_u32(1)
				_status = CONNECTION_CONNECTED
				_last_heard[account] = _now()
				peer_connected.emit(1)
		Msg.BYE:
			if _is_host:
				if known:
					_remove(account)
			elif account == _host_account:
				_status = CONNECTION_DISCONNECTED
		Msg.PING:
			pass # Only here to keep _last_heard fresh.


func _on_hello(account: int) -> void:
	if _peer_of.has(account):
		_send_welcome(account) # They missed it; say it again.
		return
	if _refuse or _peer_of.size() >= MAX_PEERS - 1 or not link.allows(account):
		_send(account, PackedByteArray([Msg.BYE]), true)
		return
	var peer_id := _next_peer_id
	_next_peer_id += 1
	_peer_of[account] = peer_id
	_account_of[peer_id] = account
	_last_heard[account] = _now()
	_send_welcome(account)
	peer_connected.emit(peer_id)


func _send_welcome(account: int) -> void:
	var bytes := PackedByteArray([Msg.WELCOME, 0, 0, 0, 0])
	bytes.encode_u32(1, _peer_of[account])
	_send(account, bytes, true)


func _remove(account: int) -> void:
	var peer_id: int = _peer_of.get(account, 0)
	_peer_of.erase(account)
	_account_of.erase(peer_id)
	_last_heard.erase(account)
	if peer_id != 0:
		# Anything still queued from them would arrive from a stranger.
		_incoming = _incoming.filter(func(packet: Array) -> bool: return packet[0] != peer_id)
		peer_disconnected.emit(peer_id)


func _receive_data(account: int, bytes: PackedByteArray) -> void:
	var mode: int = bytes[1]
	var channel: int = bytes[2]
	if mode == TRANSFER_MODE_UNRELIABLE_ORDERED:
		var key := [account, channel]
		var seq := bytes.decode_u16(3)
		if _seq_in.has(key):
			# Newer means "ahead by less than half the number range".
			var ahead := (seq - int(_seq_in[key])) & 0xFFFF
			if ahead == 0 or ahead >= 0x8000:
				return # A late, older packet.
		_seq_in[key] = seq
	var peer_id: int = _peer_of.get(account, 0) if _is_host else 1
	if peer_id == 0:
		return
	_incoming.append([peer_id, bytes.slice(DATA_HEADER), channel, mode])


# --- Sending ----------------------------------------------------------------

func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if buffer.size() > MAX_PACKET:
		return ERR_OUT_OF_MEMORY
	if not _is_host:
		_send_data(_host_account, buffer)
		return OK
	if _target > 0:
		var account: int = _account_of.get(_target, 0)
		if account == 0:
			return ERR_INVALID_PARAMETER
		_send_data(account, buffer)
	else:
		for peer_id: int in _account_of:
			if _target < 0 and peer_id == -_target:
				continue
			_send_data(_account_of[peer_id], buffer)
	return OK


func _send_data(account: int, buffer: PackedByteArray) -> void:
	var bytes := PackedByteArray([Msg.DATA, _mode, _channel, 0, 0])
	if _mode == TRANSFER_MODE_UNRELIABLE_ORDERED:
		var key := [account, _channel]
		var seq: int = _seq_out.get(key, 0)
		_seq_out[key] = (seq + 1) & 0xFFFF
		bytes.encode_u16(3, seq)
	bytes.append_array(buffer)
	_send(account, bytes, _mode == TRANSFER_MODE_RELIABLE)


func _send(account: int, bytes: PackedByteArray, reliable: bool) -> void:
	link.send(account, bytes, reliable)


# --- Closing ----------------------------------------------------------------

func _close() -> void:
	if link and _status != CONNECTION_DISCONNECTED:
		if _is_host:
			for account: int in _peer_of:
				_send(account, PackedByteArray([Msg.BYE]), true)
		elif _host_account != 0:
			_send(_host_account, PackedByteArray([Msg.BYE]), true)
	_status = CONNECTION_DISCONNECTED
	_peer_of.clear()
	_account_of.clear()
	_last_heard.clear()
	_incoming.clear()


func _disconnect_peer(peer_id: int, _force: bool) -> void:
	var account: int = _account_of.get(peer_id, 0)
	if _is_host and account != 0:
		_send(account, PackedByteArray([Msg.BYE]), true)
		_remove(account)


# --- What Godot asks ----------------------------------------------------------
# Godot reads the peer, channel and mode of the next packet, then takes it.

func _get_available_packet_count() -> int:
	return _incoming.size()


func _get_packet_script() -> PackedByteArray:
	if _incoming.is_empty():
		return PackedByteArray()
	return _incoming.pop_front()[1]


func _get_packet_peer() -> int:
	return _incoming[0][0] if not _incoming.is_empty() else 0


func _get_packet_channel() -> int:
	return _incoming[0][2] if not _incoming.is_empty() else 0


func _get_packet_mode() -> TransferMode:
	return _incoming[0][3] if not _incoming.is_empty() else TRANSFER_MODE_RELIABLE


func _get_max_packet_size() -> int:
	return MAX_PACKET


func _set_target_peer(peer_id: int) -> void:
	_target = peer_id


func _set_transfer_mode(mode: TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> TransferMode:
	return _mode


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _get_unique_id() -> int:
	return _unique_id


func _get_connection_status() -> ConnectionStatus:
	return _status


func _is_server() -> bool:
	return _is_host


func _is_server_relay_supported() -> bool:
	return true


func _set_refuse_new_connections(enable: bool) -> void:
	_refuse = enable


func _is_refusing_new_connections() -> bool:
	return _refuse


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
