class_name FakeRepository
extends Node

## A tiny HTTP/1.1 server repository on 127.0.0.1 for tests, polled every frame. It answers the
## contract in addons/server_repository/README.md, or fails the way `mode` says. Call stop() before
## freeing it.

enum Mode {
	NORMAL,
	## The status NORMAL would give, with a body that is not JSON nor even UTF-8.
	GARBAGE,
	## The status NORMAL would give, with a HUGE_BYTES body and its Content-Length.
	HUGE,
	## The same without a Content-Length: the body runs until the connection closes.
	HUGE_UNDECLARED,
	ERROR_500,
	## Reads the request and never answers.
	SILENT,
	## Registers with the id "../x".
	BAD_ID,
	## Answers 302, pointing at the same path on https.
	REDIRECT,
}

const HUGE_BYTES := 1048576


class Connection:
	extends RefCounted
	var peer: StreamPeerTCP = null
	var inbox: PackedByteArray = PackedByteArray()
	var outbox: PackedByteArray = PackedByteArray()
	var answered: bool = false


var mode: Mode = Mode.NORMAL
## What GET /servers lists under "servers", as given.
var servers: Variant = []
## The status of every PUT.
var put_status: int = 200
## Reads every PUT and never answers it.
var hold_puts: bool = false
## When set, the body of every answer with a body, in place of the contract's.
var body_override: String = ""
## Every request read: {"method", "path", "headers" (lowercase names), "body"}, the body as parsed JSON with whole numbers as
## ints, or as text when it is not JSON.
var requests: Array[Dictionary] = []
## Connections accepted.
var connections: int = 0

var _server := TCPServer.new()
var _open: Array[Connection] = []
var _registrations: int = 0


func listen(port: int) -> Error:
	return _server.listen(port, "127.0.0.1")


func url() -> String:
	return "http://127.0.0.1:%d" % _server.get_local_port()


func stop() -> void:
	for connection: Connection in _open:
		connection.peer.disconnect_from_host()
	_open.clear()
	_server.stop()


## The requests read with `method`.
func requests_with(method: String) -> Array[Dictionary]:
	return requests.filter(func(r: Dictionary) -> bool: return r.method == method)


func _process(_delta: float) -> void:
	while _server.is_listening() and _server.is_connection_available():
		var connection := Connection.new()
		connection.peer = _server.take_connection()
		_open.append(connection)
		connections += 1
	for connection: Connection in _open.duplicate():
		_serve(connection)


func _serve(connection: Connection) -> void:
	var peer := connection.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_open.erase(connection)
		return
	var available := peer.get_available_bytes()
	if available > 0:
		var read: Array = peer.get_partial_data(available)
		if read[0] == OK:
			connection.inbox.append_array(read[1])
	if not connection.answered:
		var request := _parse(connection.inbox)
		if request.is_empty():
			return
		connection.answered = true
		requests.append(request)
		if mode != Mode.SILENT and not (hold_puts and request.method == "PUT"):
			connection.outbox = _answer(request)
	if connection.outbox.is_empty():
		return
	var sent: Array = peer.put_partial_data(connection.outbox)
	if sent[0] != OK:
		_open.erase(connection)
		peer.disconnect_from_host()
		return
	connection.outbox = connection.outbox.slice(sent[1])
	if connection.outbox.is_empty():
		_open.erase(connection)
		peer.disconnect_from_host()


## The request in `bytes` once all of it has arrived, else {}.
func _parse(bytes: PackedByteArray) -> Dictionary:
	var text := bytes.get_string_from_ascii()
	var head_end := text.find("\r\n\r\n")
	if head_end < 0:
		return {}
	var lines := text.substr(0, head_end).split("\r\n")
	var request_line := lines[0].split(" ")
	var headers := {}
	for line: String in lines.slice(1):
		var colon := line.find(":")
		if colon > 0:
			headers[line.substr(0, colon).strip_edges().to_lower()] = line.substr(colon + 1).strip_edges()
	var length := (headers.get("content-length", "0") as String).to_int()
	var body_start := head_end + 4
	if bytes.size() < body_start + length:
		return {}
	var body_text := bytes.slice(body_start, body_start + length).get_string_from_utf8()
	var json := JSON.new()
	var body: Variant = _whole_numbers(json.data) if json.parse(body_text) == OK else body_text
	return {"method": request_line[0], "path": request_line[1] if request_line.size() > 1 else "",
			"headers": headers, "body": body}


## `value` with whole floats turned into ints, as they were sent.
static func _whole_numbers(value: Variant) -> Variant:
	if value is float and value == floorf(value):
		return int(value)
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			result[key] = _whole_numbers(value[key])
		return result
	if value is Array:
		return (value as Array).map(_whole_numbers)
	return value


func _answer(request: Dictionary) -> PackedByteArray:
	if mode == Mode.ERROR_500:
		return _response(500, "{}")
	if mode == Mode.REDIRECT:
		var head := "HTTP/1.1 302 Found\r\nLocation: https://127.0.0.1:%d%s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
		return (head % [_server.get_local_port(), request.path]).to_utf8_buffer()
	var status := 404
	var body := ""
	var path: String = request.path
	match request.method:
		"POST":
			if path == "/servers":
				_registrations += 1
				status = 201
				body = JSON.stringify({"id": "../x" if mode == Mode.BAD_ID else "s%d" % _registrations})
		"PUT":
			status = put_status
			body = "{}"
		"DELETE":
			status = 204
		"GET":
			if path == "/servers":
				status = 200
				body = JSON.stringify({"servers": servers})
	if not body_override.is_empty():
		body = body_override
	match mode:
		Mode.GARBAGE:
			var garbage := "not json {".to_utf8_buffer()
			garbage.append_array(PackedByteArray([0xff, 0xfe, 0xc3]))
			return _response_bytes(status, garbage, true)
		Mode.HUGE, Mode.HUGE_UNDECLARED:
			var huge := PackedByteArray()
			huge.resize(HUGE_BYTES)
			huge.fill(0x20)
			return _response_bytes(status, huge, mode == Mode.HUGE)
	return _response(status, body)


func _response(status: int, body: String) -> PackedByteArray:
	return _response_bytes(status, body.to_utf8_buffer(), true)


func _response_bytes(status: int, body: PackedByteArray, declared: bool) -> PackedByteArray:
	var head := "HTTP/1.1 %d Fake\r\nContent-Type: application/json\r\nConnection: close\r\n" % status
	if declared:
		head += "Content-Length: %d\r\n" % body.size()
	var bytes := (head + "\r\n").to_utf8_buffer()
	bytes.append_array(body)
	return bytes
