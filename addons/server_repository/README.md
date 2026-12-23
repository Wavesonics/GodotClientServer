# Server repository client

`ServerRepositoryClient` (`server_repository_client.gd`) lists a game on a public server list and reads the games listed there. It is this project's own addon and stands alone: one script, no autoloads, no plugin to enable, nothing outside this folder.

The repository service does not exist yet. This file is the contract a service must follow.

## Use

```gdscript
var client := ServerRepositoryClient.new()
client.url = "https://repo.example.com/api"
add_child(client)
client.registered.connect(func(id: String) -> void: print("listed as ", id))
client.servers_received.connect(func(servers: Array) -> void: print(servers))
client.failed.connect(func(message: String) -> void: push_warning(message))
client.register({"name": "Hal's game", "port": 31000, "protocol": 1, "players": 1, "max_players": 8})
client.fetch()
```

- `url`: the repository's base url. Only `http://` and `https://` urls with a host name or IP address (IPv6 in brackets), an optional port and an optional path are used; no query, fragment or user info. `is_enabled()` says whether `url` is usable. While it is not, every method does nothing and nothing is sent.
- `register(info)`: lists a game, replacing any game this client listed before. Only the keys `name`, `port`, `protocol`, `players` and `max_players` of `info` are sent. A registration that fails is tried again every heartbeat until `unregister()`.
- `update(info)`: sends the game's new fields. An update made before the registration is answered is sent once it is.
- `unregister()`: takes the game off the list. The request is sent and not waited for. A registration answered after `unregister()` is deleted at once.
- `fetch()`: asks for the list; `servers_received` or `failed` follows. A fetch asked while one is in flight is ignored.
- `heartbeat_seconds` (default `HEARTBEAT_SECONDS`, 30): how often a listed game is refreshed.

Each request runs on its own `HTTPRequest` child, so freeing the client cancels what is in flight without errors.

## Contract

All bodies are JSON (`Content-Type: application/json`), UTF-8. Every request carries `User-Agent: ServerRepositoryClient/1` in place of Godot's default, which names the engine version and operating system. The fields of a game:

| Field | Type |
| ----- | ---- |
| `name` | string |
| `port` | whole number, 1 to 65535 |
| `protocol` | whole number |
| `players` | whole number |
| `max_players` | whole number |

The published `name` is chosen by the host; in this project, on a player host, it defaults to "<hosting player's name>'s game", so a listing can carry a player's name. A dedicated server defaults to the game's name.

- `POST {url}/servers` with a game's fields. Answers `201` and `{"id": "<id>"}`. The id is 1 to 64 letters, digits, `-` and `_`. The service records the address the request came from as the game's `ip`.
- `PUT {url}/servers/{id}` with the game's fields refreshes the game. Answers any `2xx`. The client sends it on every `update()` and every `HEARTBEAT_SECONDS`. A service should drop a game not refreshed for a few heartbeats: a host that crashes or loses its connection never sends `DELETE`. A `404` makes the client register again.
- `DELETE {url}/servers/{id}` removes the game. Answers any `2xx`, or `404` when it is already gone.
- `GET {url}/servers` answers `200` and `{"servers": [{"ip": "...", "name": "...", "port": ..., "protocol": ..., "players": ..., "max_players": ...}]}`. `ip` is a bare IPv4 or IPv6 address, without brackets or port.

## Limits

Everything a repository answers is untrusted. The client enforces:

- `TIMEOUT_SECONDS` (5) for a whole request.
- `MAX_RESPONSE_BYTES` (262144) for an answer's body. Compression is not asked for, so the limit holds for what is decoded.
- No redirects: a `3xx` fails like any other unexpected status, and its `Location` is never requested.
- At most `MAX_SERVERS` (1000) entries of a list are kept, and entries that are not objects are dropped. Nothing else about an entry is checked: the game using the client must validate every field (types, ranges, the length of the name, the `ip`) before using it.

Any other status, a timeout, a connection that fails, a body over the limit, a body that is not UTF-8 JSON, JSON of the wrong shape, or an id that breaks the rule above emits `failed` once with a message and changes nothing else.
