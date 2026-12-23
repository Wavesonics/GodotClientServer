# Client / Dedicated Server Multiplayer Template

A Godot 4.7 multiplayer foundation in plain GDScript, built only on what Godot ships: ENet, `SceneMultiplayer`, `MultiplayerSpawner` and `MultiplayerSynchronizer`. No Steam, no backend, no account. One project runs as a client, as a player host, or as a headless dedicated server, in 2D or in 3D.

It does the parts every self-hosted game needs and tends to get wrong: a version check that refuses a peer with a reason, timeouts that survive level loads, late join, server-driven level changes, clean disconnects of every kind, rate limits on every client request, and a real dedicated server export with the visuals stripped.

The code is ordinary project code meant to be read and edited, not a sealed kit. You build your game on top of it.

![The 3D lobby](screenshots/lobby_3d.png)

## 2D or 3D

The same netcode runs both. The example content comes as a complete 2D set (`game_2d/`) and a complete 3D set (`game_3d/`), and `level_registry` in `config/game_config.tres` picks one (3D by default):

```
level_registry = "res://game_3d/level_registry.tres"    # or res://game_2d/level_registry.tres
```

A real game keeps one set, deletes the other folder, and changes nothing else. See [2D and 3D](docs/guide/2d-and-3d.md).

## Quick start

1. Open the project in Godot 4.7 (standard build) and press Play. The menu opens.
2. Type a name and press Host a game. Run a second instance (Debug > Customize Run Instances, or the command line below) and press Join on the game it finds on the LAN, or type `127.0.0.1`.
3. Walk around in the lobby. The host picks the Arena in the HUD and presses Start; coins appear, the first to 10 or the leader when the clock runs out wins, and everyone returns to the lobby.

From the command line (arguments go after `--`):

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
$GODOT_BIN --path . -- --host --player=Ada
$GODOT_BIN --path . -- --join=127.0.0.1 --player=Bo
```

Controls: WASD or the arrow keys to move, Space to jump (3D), click to capture the mouse and look in 3D (Escape releases it), Enter to chat.

## Run modes

| Mode | How |
|---|---|
| Client | Join in the menu, or `--join=<address>` |
| Player host | Host in the menu, or `--host` |
| Dedicated server | `--headless -- --server`, or any build with the `dedicated_server` feature tag |

| Argument | Meaning |
|---|---|
| `--server` | Run a dedicated server |
| `--host` | Host a game and play in it |
| `--join=<address>` | Join `host`, `host:port` or `[ipv6]:port` |
| `--port=<n>` | Port to listen on, or to join when the address names none (default 31000) |
| `--name=<text>` | Name shown in the game list |
| `--player=<name>` | Your player name; overrides the saved one |
| `--level=<id>` | Level to start in |
| `--max-players=<n>` | Player limit (default 8) |
| `--public` | List the game on the public server list (needs `repository_url`) |
| `--nolan` | Do not announce the game on the LAN |

`tools/server.sh` runs a dedicated server with these arguments. The [dedicated server guide](docs/guide/dedicated-server.md) covers exporting, running it on a Linux box and opening ports.

## Guides

- [Getting started](docs/guide/getting-started.md): project layout, configuration, where to put your game.
- [Networking](docs/guide/networking.md): the session, handshake, movement, timeouts, discovery.
- [Levels](docs/guide/levels.md): adding a level and the level registry.
- [Game modes](docs/guide/game-modes.md): the round base class and the Collect example.
- [2D and 3D](docs/guide/2d-and-3d.md): switching, and what to delete.
- [Dedicated server](docs/guide/dedicated-server.md): export, run, systemd, ports.
- [Testing](docs/guide/testing.md): the unit tests and the server pack check.

## Limits

- Each client moves its own body and the server checks it (see [Networking](docs/guide/networking.md#movement)). That is a sanity check, not cheat resistance. Server-authoritative movement with client prediction is future work; the player is split so it can be added without a rewrite.
- No NAT traversal, relay or hole punching: a server must be reachable, so forward its port. A public listing does not change that.
- No web export (ENet does not run in a browser), accounts, matchmaking, persistence or host migration.
- The example content is greybox.

## Godot 3.x

This project replaces the Godot 3.2 version of the same name (Asset Library #511). The 3.x code stays on the `godot-3` branch of this repository.

## Addons

`gdUnit4` (tests), `LANServerBroadcast` (LAN discovery) and `server_repository` (the optional public list, this project's own). Sources and licenses are in [`addons/README.md`](addons/README.md).

## License

MIT, see [LICENSE](LICENSE).
