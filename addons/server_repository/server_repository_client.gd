class_name ServerRepositoryClient
extends Node

## Lists a game on a server repository and reads the games listed there, over the HTTP contract in
## this folder's README. It stands alone: no autoloads and nothing outside this folder.
##
## Every method does nothing unless `url` is usable (is_enabled), so a blank url never touches the
## network. Everything a repository answers is untrusted: each request has a time limit, a size
## limit, follows no redirect and asks for no compression, and an answer of any other status or
## shape emits `failed` once and changes nothing else. A game that fails to register is tried again
## every heartbeat until unregister().
##
## Each request runs on its own HTTPRequest child, so freeing this node cancels whatever is in
## flight; an unregister() is sent and not waited for.

## A game given to register() is listed under `id`.
signal registered(id: String)
## The entries of a fetch() answer, each a Dictionary, at most MAX_SERVERS, none checked further.
signal servers_received(servers: Array)
signal failed(message: String)

const HEARTBEAT_SECONDS := 30.0
const TIMEOUT_SECONDS := 5.0
const MAX_RESPONSE_BYTES := 262144
## Entries of a fetch() answer past this many are ignored.
const MAX_SERVERS := 1000
## The fields sent about a game; any other key given is left out.
const FIELDS: Array[String] = ["name", "port", "protocol", "players", "max_players"]
## Sent in place of Godot's default, which names the engine version and the operating system.
const USER_AGENT := "ServerRepositoryClient/1"
## HTTPClient refuses shorter host names.
const MIN_HOST_LENGTH := 4

static var _url_pattern := RegEx.create_from_string(
		"^https?://(?<host>\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9.-]+)(?::(?<port>[0-9]{1,5}))?(?<path>/[A-Za-z0-9._~%!$&'()*+,;=:@/-]*)?$")
static var _id_pattern := RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$")
static var _non_ascii := RegEx.create_from_string("[^\\x00-\\x7f]")

## The repository, for example "https://repo.example.com/api". Read at each request.
var url: String = ""
## Seconds between refreshes of a registered game.
@export var heartbeat_seconds: float = HEARTBEAT_SECONDS

## The listed game's fields.
var _info: Dictionary = {}
## The id the repository gave, or "" while not registered.
var _id: String = ""
## From register() until unregister().
var _listing: bool = false
## Bumped by register() and unregister(), so an answer to an earlier one changes nothing.
var _generation: int = 0
var _registering: bool = false
var _updating: bool = false
## An update() waiting for the registration or the PUT in flight.
var _update_pending: bool = false
var _fetching: bool = false
## Time.get_ticks_msec() of the next heartbeat.
var _heartbeat_at: int = 0


## Whether `value` is an http or https url this client can use.
static func is_usable_url(value: String) -> bool:
	var found := _url_pattern.search(value)
	if found == null:
		return false
	var host := found.get_string("host")
	if host.begins_with("["):
		host = host.substr(1, host.length() - 2)
		if not host.contains(":") or not host.is_valid_ip_address():
			return false
	if host.length() < MIN_HOST_LENGTH or host.length() > 253:
		return false
	var port := found.get_string("port")
	return port.is_empty() or (port.to_int() >= 1 and port.to_int() <= 65535)


func is_enabled() -> bool:
	return is_usable_url(url)


## Lists the game `info` describes, in place of any listed before.
func register(info: Dictionary) -> void:
	if not is_enabled():
		return
	unregister()
	_listing = true
	_info = _fields_of(info)
	_post()


## Brings the listed game up to date.
func update(info: Dictionary) -> void:
	if not is_enabled() or not _listing:
		return
	_info = _fields_of(info)
	if _id.is_empty():
		_update_pending = true
	else:
		_put()


## Takes the game off the list, without waiting for the answer.
func unregister() -> void:
	_generation += 1
	_listing = false
	_registering = false
	# A PUT still in flight belongs to the old listing; its answer is ignored.
	_updating = false
	_update_pending = false
	if not _id.is_empty() and is_enabled():
		_delete(_id)
	_id = ""


## Asks for the games listed; servers_received or failed follows.
func fetch() -> void:
	if not is_enabled() or _fetching:
		return
	_fetching = true
	_send(HTTPClient.METHOD_GET, "/servers", null, _on_fetched)


func _process(_delta: float) -> void:
	if not _listing or _registering or _updating or Time.get_ticks_msec() < _heartbeat_at:
		return
	if not is_enabled():
		return
	if _id.is_empty():
		_post()
	else:
		_put()


func _schedule_heartbeat() -> void:
	_heartbeat_at = Time.get_ticks_msec() + int(heartbeat_seconds * 1000.0)


func _post() -> void:
	_registering = true
	_update_pending = false
	_schedule_heartbeat()
	var generation := _generation
	_send(HTTPClient.METHOD_POST, "/servers", _info,
			func(result: int, code: int, body: PackedByteArray) -> void: _on_registered(generation, result, code, body))


func _put() -> void:
	if _updating:
		_update_pending = true
		return
	_updating = true
	_update_pending = false
	_schedule_heartbeat()
	var generation := _generation
	_send(HTTPClient.METHOD_PUT, "/servers/" + _id, _info,
			func(result: int, code: int, body: PackedByteArray) -> void: _on_updated(generation, result, code, body))


func _delete(id: String) -> void:
	_send(HTTPClient.METHOD_DELETE, "/servers/" + id, null, _on_deleted)


func _on_registered(generation: int, result: int, code: int, body: PackedByteArray) -> void:
	var problem := _problem(result, code, 201)
	var data: Variant = _decode(body) if problem.is_empty() else null
	var id: Variant = data.get("id") if data is Dictionary else null
	if problem.is_empty() and not (id is String and _id_pattern.search(id) != null):
		problem = "The repository's registration answer has no usable id."
	if generation != _generation:
		# Registered after all, but no longer wanted.
		if problem.is_empty() and is_enabled():
			_delete(id)
		return
	_registering = false
	if not problem.is_empty():
		failed.emit(problem)
		return
	_id = id
	registered.emit(_id)
	if _update_pending:
		_put()


func _on_updated(generation: int, result: int, code: int, _body: PackedByteArray) -> void:
	if generation != _generation:
		return
	_updating = false
	if result == HTTPRequest.RESULT_SUCCESS and code == HTTPClient.RESPONSE_NOT_FOUND:
		_id = ""
		_post()
		return
	var problem := _problem(result, code, -1)
	if not problem.is_empty():
		failed.emit(problem)
	if _update_pending and not _id.is_empty():
		_put()


func _on_deleted(result: int, code: int, _body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == HTTPClient.RESPONSE_NOT_FOUND:
		return
	var problem := _problem(result, code, -1)
	if not problem.is_empty():
		failed.emit(problem)


func _on_fetched(result: int, code: int, body: PackedByteArray) -> void:
	_fetching = false
	var problem := _problem(result, code, 200)
	var data: Variant = _decode(body) if problem.is_empty() else null
	var listed: Variant = data.get("servers") if data is Dictionary else null
	if problem.is_empty() and not listed is Array:
		problem = "The repository's list has no servers array."
	if not problem.is_empty():
		failed.emit(problem)
		return
	var servers: Array = []
	for entry: Variant in listed:
		if entry is Dictionary:
			servers.append(entry)
			if servers.size() == MAX_SERVERS:
				break
	servers_received.emit(servers)


## Sends a request on a new HTTPRequest child; `done` gets (result, response code, body).
func _send(method: HTTPClient.Method, path: String, body: Variant, done: Callable) -> void:
	if not is_inside_tree():
		failed.emit("The repository client is not in the scene tree.")
		return
	var request := HTTPRequest.new()
	request.timeout = TIMEOUT_SECONDS
	request.body_size_limit = MAX_RESPONSE_BYTES
	request.max_redirects = 0
	# A compressed answer could unpack far past body_size_limit.
	request.accept_gzip = false
	add_child(request)
	request.request_completed.connect(
			func(result: int, code: int, _headers: PackedStringArray, response: PackedByteArray) -> void:
				request.queue_free()
				done.call(result, code, response))
	var headers := PackedStringArray(["User-Agent: " + USER_AGENT, "Accept: application/json"])
	var text := ""
	if body != null:
		headers.append("Content-Type: application/json")
		text = JSON.stringify(body)
	var err := request.request(url.strip_edges().rstrip("/") + path, headers, method, text)
	if err != OK:
		request.queue_free()
		done.call(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedByteArray())


## What went wrong, or "" for a completed request answered with `expected` (any 2xx for -1).
static func _problem(result: int, code: int, expected: int) -> String:
	match result:
		HTTPRequest.RESULT_SUCCESS:
			pass
		HTTPRequest.RESULT_TIMEOUT:
			return "The repository did not answer within %d seconds." % TIMEOUT_SECONDS
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "The repository's answer is larger than %d bytes." % MAX_RESPONSE_BYTES
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "The repository answered with a redirect, which is not followed."
		_:
			return "Could not reach the repository (HTTPRequest result %d)." % result
	var ok := code == expected if expected >= 0 else code >= 200 and code < 300
	return "" if ok else "The repository answered with status %d." % code


## The JSON in `body`, or null when it is not valid UTF-8 JSON. Checked by hand first, since
## decoding invalid UTF-8 logs an error.
static func _decode(body: PackedByteArray) -> Variant:
	if body.size() > MAX_RESPONSE_BYTES:
		return null
	var text := body.get_string_from_ascii()
	if _non_ascii.search(text) != null:
		if not _is_utf8(body):
			return null
		text = body.get_string_from_utf8()
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


## Whether `bytes` is well-formed UTF-8: no overlong forms, surrogates or code points past U+10FFFF.
static func _is_utf8(bytes: PackedByteArray) -> bool:
	var i := 0
	var size := bytes.size()
	while i < size:
		var lead := bytes[i]
		if lead < 0x80:
			i += 1
			continue
		var extra := 0
		var low := 0x80
		var high := 0xbf
		if lead >= 0xc2 and lead <= 0xdf:
			extra = 1
		elif lead >= 0xe0 and lead <= 0xef:
			extra = 2
			if lead == 0xe0:
				low = 0xa0
			elif lead == 0xed:
				high = 0x9f
		elif lead >= 0xf0 and lead <= 0xf4:
			extra = 3
			if lead == 0xf0:
				low = 0x90
			elif lead == 0xf4:
				high = 0x8f
		else:
			return false
		if i + extra >= size:
			return false
		if bytes[i + 1] < low or bytes[i + 1] > high:
			return false
		for k: int in range(2, extra + 1):
			if bytes[i + k] & 0xc0 != 0x80:
				return false
		i += extra + 1
	return true


static func _fields_of(info: Dictionary) -> Dictionary:
	var fields := {}
	for key: String in FIELDS:
		if info.has(key):
			fields[key] = info[key]
	return fields
