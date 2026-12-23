# Getting started

Open the project, run two instances, and find where your game goes.

Back to the [README](../../README.md).

## Requirements

Godot 4.7 (standard build, not .NET). To run the tests and the shell tools, set `GODOT_BIN` to the Godot binary. Exports need the matching export templates.

## Run it

Press Play in the editor: the menu opens. To get two players on one machine, use Debug > Customize Run Instances, or start instances from a terminal (arguments go after `--`):

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
$GODOT_BIN --path . -- --host --player=Ada
$GODOT_BIN --path . -- --join=127.0.0.1 --player=Bo
```

`--player` sets the name and keeps two instances apart, since they share one settings file. For a dedicated server and a client:

```sh
tools/server.sh --name="Test game"
$GODOT_BIN --path . -- --join=127.0.0.1
```

The full argument list is in the [README](../../README.md#run-modes).

## What you see

- **Menu:** a name, Host, a server address with the last five remembered, and a list of games found on the LAN (and on the public list when one is set). Joining keeps the menu up with "Connecting to ..." and a Cancel; a refused or failed join shows why.
- **Lobby:** a level like any other; players walk around in it. The host (the player who hosted, or the first player in on a dedicated server) picks a level in the HUD and presses Start.
- **Arena:** the Collect round. See [Game modes](game-modes.md).
- **HUD:** the level, the roster with scores and the host marked, Leave, the round clock and result, and chat (Enter opens it, Enter sends, Escape cancels).

When a session ends for any reason, the menu opens with the reason. A dedicated server has no menu and stays up.

## Layout

```
addons/       LANServerBroadcast, server_repository, gdUnit4
config/       game_config.tres and its script; the user settings file
boot/         entry scene: parses arguments, picks the run mode
net/          Session autoload, handshake, roster, level loading, body spawning,
              peer link, discovery, public listing
menu/         main menu: name, host, join by address, LAN and public games
player/       dimension-free player parts: input, sync, movement check
levels/       Level base class, LevelRegistry
game_modes/   GameMode base class, the Collect round's rules
ui/           HUD: roster, chat, round result, level pick, leave
game_2d/      the 2D example set: player, motor, coin, lobby, arena, registry
game_3d/      the same in 3D
test/         mirrors the folders above
tools/        test, server and pack-check scripts
```

Only `game_2d/` and `game_3d/` know their dimension. Everything else works with either.

## Configuration

`config/game_config.tres`:

| Setting | Default | Meaning |
|---|---|---|
| `game_name` | Client Server Template | Name of the game; the server list shows it for a dedicated server with no `--name` |
| `protocol_version` | 1 | Peers on another version are refused; raise it when the wire changes |
| `default_port` | 31000 | Port to host on, or to join when the address names none |
| `max_players` | 8 | Player limit |
| `repository_url` | blank | Base url of a public server list; blank turns the list off |
| `level_registry` | `res://game_3d/level_registry.tres` | The level set, which also picks 2D or 3D |

The LAN discovery port is 3111 by default. It is the `lan_port` property of the session (`Session.lan_port`), used both to announce and to listen, so change it for every build of your game together.

Your name and the last five addresses are saved to `user://settings.cfg`. Headless runs never read or write it.

## Building your game on it

1. Pick a dimension and delete the other set ([2D and 3D](2d-and-3d.md)).
2. Change `game_name` and `protocol_version` in `config/game_config.tres`, and the project name and icon.
3. Edit the kept set: the player scene and motor, then the levels ([Levels](levels.md)).
4. Replace Collect with your own round ([Game modes](game-modes.md)).
5. Keep the tests running as you change things ([Testing](testing.md)).

Find a node's session with `GameSession.of(node)`, not with the `Session` autoload. Only `boot/` and `menu/` use the autoload; the rest goes through `of()` so tests can run several sessions in one process.
