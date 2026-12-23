# Levels

How a level is built, registered, loaded and switched.

Back to the [README](../../README.md).

## A level

A level is a scene whose root has `levels/level.gd` (`Level`) on it. `Level` extends `Node`, not `Node2D` or `Node3D`, so its contents are of either dimension. It has:

- `player_scene`: the body spawned for each player in this level. A level with none gets no bodies.
- A child named `SpawnPoints` holding `Marker2D` or `Marker3D` nodes. The server gives each body the lowest free marker (wrapping around when players outnumber markers) and copies the marker's `global_transform` onto the body, so the spawner never names a transform type. The example players then move the marker's turn onto their facing (and in 3D the camera) and leave the body itself unturned, because their motors move in world space.
- Optionally a `GameMode` child that runs a round ([Game modes](game-modes.md)).
- `serial`: set by the session, the same on every peer and different for every level loaded, a reload of the same scene included. Requests to the server carry it, so a request made for an earlier level is ignored.

The shipped lobby and arena are in `game_3d/levels/` and `game_2d/levels/`; copy one as a start.

## The registry

`LevelRegistry` (the file `level_registry` in `game_config.tres` points at) lists the levels a session can load. Each `LevelEntry` has:

| Field | Meaning |
|---|---|
| `id` | The name used in `--level=<id>`, in requests and in `change_level` |
| `display_name` | What the HUD shows |
| `scene_path` | The level scene |
| `preview` | Optional texture |
| `selectable` | Whether the host may pick it from the HUD list |

The first entry is the default: a session starts in it, and a dedicated server returns to it when everyone has left. In the examples that is the lobby, which is not selectable.

To add a level: make the scene, add an entry, and set `selectable` if the host should be able to pick it. `--level=<id>` starts a session in it; an unknown id falls back to the default with a warning.

## Switching levels

- **The host picks.** The HUD's level list sends `Session.request_level(id)`. The server takes it only from the host, for a selectable level, while the level it was made from is still the current one. Anything else changes nothing.
- **A game mode ends.** `end_round(winner, text)` shows the result, then the server loads the game mode's `return_level` (the default level when blank).
- **Your own code** on the server calls `session.change_level(id)`. It returns false, keeping the current level, if the level cannot be built. Called during a physics callback (a trigger's `body_entered`, say), the swap waits until the callbacks are over, and the last request in a frame wins.

A switch frees the old level, spawns the new one, respawns every body at its spawn points, and resets every score to 0.

## How it reaches players

The server instantiates the level under a `MultiplayerSpawner`; clients follow, and a late joiner gets the current level the same way. Each client reports the serial it has spawned, which ends its raised timeouts (see [Networking](networking.md#timeouts)). Level loading itself is synchronous.

Level objects must not announce with unreliable RPCs. The level spawn and the announcements share the reliable ordered channel, so a client always has the level before an announcement for it arrives.

## Late join

A joiner gets the current level, every player and every world object where it is: the roster and level come from their spawners, and a game mode's state (clock, result, taken coins) is synced at spawn. A player who joins mid-round sees taken coins hidden, the current scores and the clock.
