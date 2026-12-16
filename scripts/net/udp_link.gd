class_name UdpLink
extends RefCounted
## A stand-in for Steam when testing on one computer: the "account number" of
## each player is a UDP port on this machine. Lets LinkPeer (the code that
## carries the game over Steam) be tested without Steam running.
## Start it from the command line, see main.gd (--link-host, --link-join).

var _udp := PacketPeerUDP.new()
var _account := 0
## Pretend the network loses this share of the unreliable packets (0..1).
var loss := 0.0


func open(account: int) -> Error:
	_account = account
	return _udp.bind(account, "127.0.0.1")


func my_account() -> int:
	return _account


func send(account: int, bytes: PackedByteArray, reliable: bool) -> void:
	if not reliable and loss > 0.0 and randf() < loss:
		return
	_udp.set_dest_address("127.0.0.1", account)
	_udp.put_packet(bytes)


func receive() -> Array:
	var messages := []
	while _udp.get_available_packet_count() > 0:
		var bytes := _udp.get_packet()
		messages.append([_udp.get_packet_port(), bytes])
	return messages


func allows(_account_number: int) -> bool:
	return true
