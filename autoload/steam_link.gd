extends Node
## Autoload singleton "SteamLink": Steam sign-in, lobbies, friend invites, and
## sending bytes to other players through Steam's relay servers (so nobody has
## to forward ports or share an IP address).
##
## Needs the GodotSteam addon (GDExtension) in addons/godotsteam and Steam
## running. Without either, `available` stays false and the game simply offers
## direct IP play. Everything here talks to Steam through `_steam`, looked up by
## name at runtime, so the project still opens and runs without the addon.
##
## How a Steam game starts:
##   Host: create_lobby() -> lobby_ready(id, true) -> Network.host_on_link(self)
##   Friend: accepts an invite (or "Join game" in the friends list)
##     -> invite_accepted(id) -> join_lobby(id) -> lobby_ready(id, false)
##     -> Network.join_on_link(self, lobby_owner())
## If the game wasn't running, Steam starts it with "+connect_lobby <id>";
## main.gd picks that up with take_launch_lobby().
##
## Also used by LinkPeer as its "link" (my_account/send/receive/allows).

signal lobby_ready(lobby_id: int, is_owner: bool)
signal lobby_failed(reason: String)
signal invite_accepted(lobby_id: int)
signal member_left(account: int)

## Steam's public test app ("Spacewar"). Replace with Bolt Buddies' own app ID
## once it has a Steamworks page.
const APP_ID := 480
## Steam networking message channel used for everything.
const CHANNEL := 0
const SEND_UNRELIABLE := 0
const SEND_NO_NAGLE := 1
const SEND_RELIABLE := 8
const SEND_AUTO_RESTART_BROKEN_SESSION := 32
const LOBBY_TYPE_FRIENDS_ONLY := 1
const RESULT_OK := 1
const CHAT_ROOM_ENTER_SUCCESS := 1
## lobby_chat_update states meaning "this member is gone".
const CHAT_MEMBER_GONE := 2 | 4 | 8 | 16 # left, disconnected, kicked, banned

var available := false
## Why Steam isn't available (for the menu), or who is signed in.
var status_text := ""
var lobby_id := 0

var _steam: Object
var _my_account := 0
var _launch_lobby := 0


func _ready() -> void:
	_launch_lobby = _find_launch_lobby()
	if "--no-steam" in OS.get_cmdline_user_args():
		status_text = "Steam turned off (--no-steam)."
		return
	if not Engine.has_singleton("Steam"):
		status_text = "Steam addon not installed: direct IP only."
		return
	_steam = Engine.get_singleton("Steam")
	# Tell Steam which game this is before starting it up.
	OS.set_environment("SteamAppId", str(APP_ID))
	OS.set_environment("SteamGameId", str(APP_ID))
	var result: Variant = _steam.call("steamInitEx") if _steam.has_method("steamInitEx") \
			else _steam.call("steamInit")
	var status := -1
	if result is Dictionary:
		status = int(result.get("status", -1))
	elif result is bool and result:
		status = 0
	if status != 0:
		var verbal: String = str(result.get("verbal", "")) if result is Dictionary else ""
		status_text = "Steam isn't running: direct IP only. %s" % verbal
		push_warning("[steam] init failed: %s" % [result])
		return
	available = true
	_my_account = int(_steam.call("getSteamID"))
	status_text = "Signed in to Steam as %s." % persona_name()
	_listen("lobby_created", _on_lobby_created)
	_listen("lobby_joined", _on_lobby_joined)
	_listen("join_requested", _on_join_requested)
	_listen("lobby_chat_update", _on_lobby_chat_update)
	_listen("network_messages_session_request", _on_session_request)
	print("[steam] ready, account %d" % _my_account)


func _process(_delta: float) -> void:
	if available:
		_steam.call("run_callbacks")


# --- Lobbies ----------------------------------------------------------------

func create_lobby() -> void:
	if not available:
		lobby_failed.emit("Steam isn't running.")
		return
	leave_lobby()
	_steam.call("createLobby", LOBBY_TYPE_FRIENDS_ONLY, Network.MAX_PLAYERS)


func join_lobby(id: int) -> void:
	if not available:
		lobby_failed.emit("Steam isn't running.")
		return
	leave_lobby()
	_steam.call("joinLobby", id)


func leave_lobby() -> void:
	if available and lobby_id != 0:
		_steam.call("leaveLobby", lobby_id)
	lobby_id = 0


## Opens the Steam overlay's "invite friends" list for the current lobby.
func invite_friends() -> void:
	if available and lobby_id != 0:
		_steam.call("activateGameOverlayInviteDialog", lobby_id)


func lobby_owner() -> int:
	if not available or lobby_id == 0:
		return 0
	return int(_steam.call("getLobbyOwner", lobby_id))


func persona_name() -> String:
	return str(_steam.call("getPersonaName")) if available else ""


func name_of(account: int) -> String:
	return str(_steam.call("getFriendPersonaName", account)) if available else ""


## The lobby Steam asked us to join when it started the game, once.
func take_launch_lobby() -> int:
	var id := _launch_lobby
	_launch_lobby = 0
	return id


func _on_lobby_created(result: int, id: int) -> void:
	if result != RESULT_OK:
		lobby_failed.emit("Steam couldn't create a lobby (error %d)." % result)
		return
	lobby_id = id
	_steam.call("setLobbyJoinable", id, true)
	_steam.call("setLobbyData", id, "game", "bolt_buddies")
	_steam.call("setLobbyData", id, "host", persona_name())
	print("[steam] created lobby %d" % id)
	lobby_ready.emit(id, true)


func _on_lobby_joined(id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != CHAT_ROOM_ENTER_SUCCESS:
		lobby_failed.emit(_enter_failure(response))
		return
	lobby_id = id
	if lobby_owner() == _my_account:
		return # Our own lobby; _on_lobby_created already said so.
	print("[steam] joined lobby %d, host %d" % [id, lobby_owner()])
	lobby_ready.emit(id, false)


func _on_join_requested(id: int, _friend: int) -> void:
	invite_accepted.emit(id)


func _on_lobby_chat_update(id: int, changed: int, _making_change: int, state: int) -> void:
	if id == lobby_id and state & CHAT_MEMBER_GONE:
		member_left.emit(changed)


func _enter_failure(response: int) -> String:
	match response:
		2: return "That lobby doesn't exist any more."
		4: return "That lobby is full."
		_: return "Couldn't join the lobby (code %d)." % response


# --- The link LinkPeer sends through -----------------------------------------

func my_account() -> int:
	return _my_account


func send(account: int, bytes: PackedByteArray, reliable: bool) -> void:
	var flags := SEND_AUTO_RESTART_BROKEN_SESSION
	flags |= SEND_RELIABLE if reliable else (SEND_UNRELIABLE | SEND_NO_NAGLE)
	_steam.call("sendMessageToUser", account, bytes, flags, CHANNEL)


func receive() -> Array:
	var messages := []
	if not available:
		return messages
	var batch: Variant = _steam.call("receiveMessagesOnChannel", CHANNEL, 64)
	if not batch is Array:
		return messages
	for message: Variant in batch:
		if not message is Dictionary:
			continue
		var from := _account_from(message)
		var bytes: Variant = message.get("payload", PackedByteArray())
		if bytes is String:
			bytes = (bytes as String).to_utf8_buffer()
		if from != 0 and bytes is PackedByteArray:
			messages.append([from, bytes])
	return messages


## Only people in our lobby may connect.
func allows(account: int) -> bool:
	if not available or lobby_id == 0:
		return false
	var count := int(_steam.call("getNumLobbyMembers", lobby_id))
	for i in count:
		if int(_steam.call("getLobbyMemberByIndex", lobby_id, i)) == account:
			return true
	return false


func _on_session_request(who: Variant) -> void:
	var account := _to_account(who)
	if allows(account):
		_steam.call("acceptSessionWithUser", account)
	else:
		print("[steam] ignored a connection from %d (not in our lobby)" % account)


# --- Helpers ------------------------------------------------------------------

func _listen(signal_name: String, handler: Callable) -> void:
	if _steam.has_signal(signal_name):
		_steam.connect(signal_name, handler)
	else:
		push_warning("[steam] this GodotSteam has no signal '%s'" % signal_name)


## GodotSteam versions name the sender differently.
func _account_from(message: Dictionary) -> int:
	for key: String in ["remote_steam_id", "steam_id", "identity", "sender"]:
		if message.has(key):
			return _to_account(message[key])
	return 0


func _to_account(value: Variant) -> int:
	if value is int:
		return value
	if value is String:
		var text := value as String
		if text.begins_with("steamid:"):
			text = text.substr(8)
		return text.to_int()
	return 0


func _find_launch_lobby() -> int:
	var args := OS.get_cmdline_args()
	var at := args.find("+connect_lobby")
	if at != -1 and at + 1 < args.size():
		return args[at + 1].to_int()
	return 0
