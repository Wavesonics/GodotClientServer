# Networking

How the session, the handshake, movement, timeouts and discovery work, and why. The session layer comes from the author's VR multiplayer template, trimmed of everything about VR.

Back to the [README](../../README.md). For running a server, see the [dedicated server guide](dedicated-server.md).

## The session

One `Session` autoload (`net/session.gd`, class `GameSession`) owns the ENet peer and three `MultiplayerSpawner`s: roster, level and bodies. Its parts live beside it: `SessionSwitch` (host, join, return to the menu), `SessionHandshake`, `LevelLoader`, `BodySpawner` and `PeerLink` (ENet timeouts and throttle).

- `host(port, dedicated)`, `join(address, port, name)`, `leave(reason)`. The menu uses `switch_to_host(port)` and `switch_to_join(address, port, name)`, which leave the current session only once the new one is ready.
- Only `boot/` and `menu/` use the autoload. Every other node finds its session with `GameSession.of(node)`, so tests can run several sessions in one process.
- A join replaces the tree's `MultiplayerAPI`, so long-lived nodes listen to the session's `player_joined`, `player_left` and `session_started`, not to `multiplayer` signals connected once.
- **Roster:** one `PlayerInfo` node per player under a spawner, with synced name, host flag and score.
- **Levels:** the server instantiates the current level under a second spawner and clients follow; late joiners get it from the spawner ([Levels](levels.md)).
- **Bodies:** the server spawns one player scene per `PlayerInfo`; each client has authority over its own body.
- **Host role:** on a player-hosted session it is the hosting player. On a dedicated server it is the first player in, passed on to the next player when they leave. There is no host migration: when a player host leaves, the session ends for everyone with a reason.
- **An empty dedicated server** returns to the default level, so the next joiner gets a fresh lobby.

## Run modes

The only difference between a player host and a dedicated server is whether the server adds a player for itself. A build with the `dedicated_server` feature tag is always a dedicated server, whatever its arguments. A dedicated server never returns to a menu.

## Handshake

Uses SceneMultiplayer authentication. A client's hello is the protocol version in the first 4 bytes, then the player name in UTF-8; the version comes first so any later build can still read it and say why it is refused.

- Until the server accepts a peer, the peer gets no roster, level, bodies or sync, and its RPCs are dropped.
- A different protocol version, a full server or an unreadable hello is refused with a reason, which the player sees in the menu. A peer that never completes authentication is dropped after 5 seconds.
- The server has 4 ENet slots above `max_players`, so a peer over the limit still connects long enough to hear why it was refused.
- A connect to an address nobody answers fails in about 7.5 seconds, not ENet's default 15.

## Joining is two stages

The menu is a plain Control scene outside any session. When a player joins, the menu stays up showing "Connecting to <address>" while the connection is made on a `SceneMultiplayer` of its own, with the same handshake handlers. Only when the server admits the player does the current session end and the real session take that connection over, inside its poll and before any of the server's spawns are read. A failed or refused join only sets the reason: the player never left the menu. A host name is looked up on the engine's resolver thread, so the frame never waits on DNS.

The reason for two stages: a refusal, a full server or a dead address is common, and the player should still be where they were when it happens, not thrown out of one screen before the next exists.

## Throttle

ENet's packet throttle is off on every peer (`PeerLink.configure_throttle`, deceleration 0 on both ends of every link). ENet lowers a link's throttle on every late ack and drops unreliable packets at random while it is below its maximum. A peer that stalls, loading a level or on a loaded CPU, acks late, so with ENet's defaults the throttle can reach 0 within a second and every state and sync packet is lost until it recovers. With deceleration 0 it stays at its maximum (`test/net/session_throttle_test.gd`).

The cost is no back-off on a congested link. That is acceptable here because each player sends a small, fixed amount of unreliable data.

## Timeouts

ENet drops a peer that has not answered for between a minimum and a maximum time.

- **In steady play: 10 to 20 seconds**, so a crashed or sleeping peer is dropped quickly.
- **Around level loads: 60 to 120 seconds.** A peer blocked loading a level cannot answer, and level loading is synchronous, so the steady timeouts would drop a healthy peer on a slow machine. The raise applies:
  - on the server, for every peer, when the level changes, lowered again after 30 seconds;
  - on the server, for a newly admitted peer, until it reports its level loaded (one reliable RPC carrying the level serial) or 30 seconds pass;
  - on a client, for the server, while its level loads, lowered 2 seconds after the level arrives. ENet checks timeouts before it reads the acks that came in while the client was blocked, so the short grace must outlast the next poll.
- A peer cannot keep the raised timeouts by reporting a load again and again: a load ends once.

## Movement

Version 1: each client moves its own body and the server checks it. This is not server-authoritative movement. It feels instant at any ping and is small, at the cost of trusting a client's own position within limits the server sets.

- The owning client runs the motor locally and sends its state (position, velocity, facing) to the server 20 times a second, unreliably.
- The server checks each state with `MoveCheck`: the distance from the last accepted position must be within the motor's top speed times the elapsed time times 1.25, plus the motor's `slack`. A position the server itself moved the player to (spawn, respawn, a level change, `server_teleport`) is expected and passes once.
- The server relays only accepted states to the other players, who show the body a short, fixed delay in the past (0.1 s), blended between the states around that time, so a lost packet does not make it stutter. A state far from the one before is shown as a jump. Relaying through server code adds no latency, since every packet already goes through the server.
- A rejected state is corrected: the server moves the owner back to the last good position with a reliable correction, at most every 0.25 s.
- Corrections have ids. The server checks only states carrying the current id; states sent before the owner applied a correction are ignored, so the owner is not corrected over and over (no rubber-banding). An owner that missed a correction gets it again.
- Every packet carries the serial of the level its body was spawned in, and a packet for another level is dropped.

The check is a sanity limit, not cheat resistance: a client can still move at the maximum speed the check allows.

**Version 2 is future work, not built.** Clients would send `PlayerInput` instead of state, the server would run the motor itself, and the owner would predict with it and replay on a correction. The player is split so that is possible: `PlayerInput` is one frame of plain data, the motor is a step with no reads from devices or the network, and the player scene wires them together. Nothing of that is written yet.

## Rate limits and cleaning

Every client request is rate-limited per peer on the server, and every string a client sends is cleaned and length-capped there.

| Request | Limit |
|---|---|
| Level pick, level-loaded report, coin claim | 20 per second, burst 20 (per peer, shared) |
| Player state | 30 per second, burst 30 |
| Chat | 1 per second, burst 3 |

| String | Cleaning |
|---|---|
| Player name | At most 24 characters; brackets removed (so a name cannot inject BBCode); control and invisible formatting characters become spaces; blank becomes "Player" |
| Chat | Control characters become spaces; edge whitespace trimmed; at most 200 characters |
| Level request | Ignored when the id is over 64 characters; otherwise it must name a selectable level of the registry |
| Refusal reason, server list name | Cleaned and capped before it is shown |

A hello over the size limit, or with invalid UTF-8, is refused.

## Discovery

- **LAN:** while hosting (unless `--nolan`), the session announces the game on UDP port 3111 with `ServerAdvertiser`; the menu listens with `ServerListener`. The payload is the name, port, protocol version and player counts. A game on another protocol version shows as "Other version" and cannot be joined. The port is `Session.lan_port`. A dedicated server on the internet has no LAN to announce to, so pass `--nolan`.
- **Join by address:** `host`, `host:port` or `[ipv6]:port`; the last five are remembered.
- **Public list:** the optional `server_repository` addon, off while `repository_url` is blank; `--public` lists a game. Entries must carry a literal IP address, LAN games are listed first, and a failed fetch keeps the last list once. The service does not exist yet; [`addons/server_repository/README.md`](../../addons/server_repository/README.md) holds the HTTP contract.

A public listing does not get anyone through NAT. Players can join only a server they can reach: forward the port, or run the server on a host with a public address.
