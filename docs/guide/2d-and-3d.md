# 2D and 3D

The same netcode runs a 2D game or a 3D one. A game picks one.

Back to the [README](../../README.md).

## What is dimension-specific

Only the contents of `game_2d/` and `game_3d/`:

| | 2D | 3D |
|---|---|---|
| Player body and motor | `CharacterBody2D`, `PlayerMotor2D` | `CharacterBody3D`, `PlayerMotor3D` |
| Camera | `Camera2D` following the player, top-down | third-person `Camera3D` |
| Spawn points | `Marker2D` | `Marker3D` |
| Coin | `Area2D` | `Area3D` |
| Levels | lobby, arena | lobby, arena |

Outside those folders nothing names `Node2D`, `Node3D`, `Vector3`, `Transform3D` or their 2D twins, except the Control code in `ui/` and `menu/`. The pieces that make that work:

- `Level` extends `Node`, so its contents are of either kind.
- The player's shared parts (`PlayerSync`, `MoveCheck`, `StateBuffer`) are components that read the body's position as a `Vector2` or a `Vector3`.
- Both motors have the same shape, `step(body, input, delta)`, over a `PlayerInput` of plain data.
- The Collect rules are one shared class; each coin scene is a thin shell.

## Switching

In `config/game_config.tres`, set `level_registry` to the registry of the set you want:

```
level_registry = "res://game_3d/level_registry.tres"    # the default
level_registry = "res://game_2d/level_registry.tres"
```

The menu, HUD, session and dedicated server do not change. Switching the setting is also how you try the other set before deleting it.

## Keeping one set

To keep 3D (the steps for 2D are the same with the names swapped):

1. Delete `game_2d/`.
2. Delete `test/game_2d/`.
3. In `test/player/player_sync_test.gd` and `test/game_modes/collect_test.gd`, remove the `res://game_2d/level_registry.tres` entry from `GAME_REGISTRIES`.
4. Keep `level_registry` on the set you kept (and update `test/config/game_config_test.gd` and `GAME_REGISTRY` in `test/levels/level_registry_test.gd` if you keep 2D, since they name the 3D registry).
5. Run `tools/test.sh`.

The session tests also run once with an empty 2D level and once with an empty 3D one, from `test/fixtures/`. Those are fixtures, not part of either set, and can stay.

Then build your game on the kept set: change the player scene and motor, add levels, replace Collect.

## The motors

`PlayerMotor2D` walks (`walk_speed` 200). `PlayerMotor3D` walks and jumps (`walk_speed` 5, `jump_velocity` 4.5, gravity from the project settings, `max_fall_speed` 20). Both are resources on the player scene with a `slack` used by the server's movement check, and a `max_speed()` the check reads. Anything that moves a player goes through `step`, with no reads from devices or the network, so server-authoritative movement can reuse it later ([Networking](networking.md#movement)).
