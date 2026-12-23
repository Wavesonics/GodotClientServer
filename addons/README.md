# Vendored addons

Copied from GodotVrMultiplayerTemplate, except `server_repository`, which is this project's own: edit it here. Do not edit the other folders; update them by replacing the whole folder from the source below.

| Folder | Source | Version | License |
| ------ | ------ | ------- | ------- |
| `gdUnit4` | github.com/MikeSchulze/gdUnit4 | 6.2.1 | MIT |
| `LANServerBroadcast` | github.com/Darkrock-Studios/LANServerBroadcast, `master` at commit `5afcc1e5dbf6409a08c1d9689170ea47ce4e7bb6`, plus changes to `ServerListener` proposed upstream in a pull request that is not merged yet: `update_server`, `unique_by_port`, a `key` on every server, `max_servers` and `max_servers_per_ip`, at most 32 packets read per frame, and packets that are not a Dictionary or are over 4096 bytes ignored. Replace with the upstream release once it is merged. | 1.7 (plugin.cfg) | MIT |
| `server_repository` | This project's own client for the optional public server list, kept as an addon so it stands alone; edit it here. Its README holds the HTTP contract a repository service follows. | n/a | n/a |

`LANServerBroadcast` holds no license file; the license above is the one its repository publishes.
