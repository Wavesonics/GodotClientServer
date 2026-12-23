# Dedicated server

A dedicated server is a headless build with no player of its own. The first player in is the host and picks the level; when they leave, the next player becomes host. When everyone leaves, the server returns to the default level and waits.

Back to the [README](../../README.md).

## Run from the project

```sh
GODOT_BIN=/path/to/godot tools/server.sh --port=31000 --name="Friday game"
```

This runs `godot --headless --path . -- --server` with your arguments added. Any build can do the same by hand with `--headless -- --server`.

| Argument | Meaning |
|---|---|
| `--port=<n>` | UDP port to listen on (default `default_port` in `config/game_config.tres`, 31000) |
| `--name=<text>` | Name shown in the game list |
| `--level=<id>` | Level to start in |
| `--max-players=<n>` | Player limit (default 8) |
| `--public` | List the game on the public server list (see below) |
| `--nolan` | Do not announce the game on the LAN |

A player joins with `--join=<address>` (add `--port=<n>` for a port other than 31000), or from the menu.

## Export

Install the export templates for your Godot version, then export from the editor (Project > Export) or the command line:

```sh
mkdir -p build/server
$GODOT_BIN --headless --path . --export-release "Linux server" build/server/server.x86_64
$GODOT_BIN --headless --path . --export-release "Windows server" build/server/server.exe
```

Both server presets set `dedicated_server=true` and the `dedicated_server` feature tag, so the build is always a server whatever its arguments. They strip textures, meshes and other visual resources; scenes and scripts stay, since the server runs the same rules. "Linux", "Windows" and "macOS" are the client presets.

`tools/check_server_pack.sh` exports the "Linux server" and "Linux" packs and fails if the server pack holds an imported texture, mesh or scene the client pack holds. Imported fonts and audio stay in a stripped server pack; the script notes them. Run it after changing the presets or adding assets.

## Run on a Linux box

Copy the binary and its `.pck` (same folder, same name) to the box and make the binary executable:

```sh
scp build/server/server.x86_64 build/server/server.pck you@host:/opt/game/
ssh you@host chmod +x /opt/game/server.x86_64
/opt/game/server.x86_64 --headless -- --port=31000 --name="Friday game"
```

An exported server needs no `--server`. The same works through `SERVER_BIN=/opt/game/server.x86_64 tools/server.sh`, which adds `--headless -- --server`.

Run it under systemd so it starts at boot and restarts on a crash. `/etc/systemd/system/game-server.service`:

```ini
[Unit]
Description=Game dedicated server
After=network-online.target
Wants=network-online.target

[Service]
User=game
WorkingDirectory=/opt/game
ExecStart=/opt/game/server.x86_64 --headless -- --port=31000 --name="Friday game" --nolan
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

```sh
sudo systemctl enable --now game-server
journalctl -u game-server -f
```

## Ports

- **UDP 31000** (or your `--port`): open it inbound. Players cannot join without it.
- **UDP 3111**: LAN discovery. The server broadcasts its game to this port and listens on nothing there, so the server needs no inbound rule. It only matters for clients on the same network, where it must not be blocked. A server on the internet has no LAN to announce to; pass `--nolan`.

```sh
sudo ufw allow 31000/udp
```

## Public list

`--public` lists the game on a public server list. It does nothing while `repository_url` in `config/game_config.tres` is blank, so set it to the base url of a repository service before exporting; the value is part of the pack. The contract a service must follow is in [`addons/server_repository/README.md`](../../addons/server_repository/README.md).

A listing entry must carry a literal IP address, so the server must be reachable at one. A listing does not get anyone through NAT: players can join only a server they can reach, so forward the port on a server behind a router, or run it on a host with a public address.
