# Game modes

A game mode runs the rules of a round: when it starts, who is in it, when it ends and who won. The example is Collect.

Back to the [README](../../README.md).

## GameMode

`game_modes/game_mode.gd` (`GameMode`) is a node placed as a direct child of a `Level`. The server runs it; every peer sees its synced state. Extend it and override the hooks (all server only):

| Hook | Called |
|---|---|
| `_on_round_started()` | Once, after the level and its bodies exist |
| `_on_player_joined(info)` | When a player joins while the round is playing |
| `_on_player_left(peer_id)` | When a player leaves while the round is playing |
| `_tick(delta)` | Each physics frame while the round is playing |

`end_round(winner_peer, text)` (server only, once) sets the result and `State.ENDED`, shows it for `result_seconds` (default 6), then the server loads `return_level`, or the registry's default level when that is blank. Pass 0 as the winner for none or a draw.

State that clients read is `state`, `seconds_left` (`NO_CLOCK`, any negative, when the round has no clock), `winner_peer` and `result_text`. A mode's own scene syncs them with a `MultiplayerSynchronizer` on the node; a mode with more state adds those properties to it. A late joiner gets the current values at spawn. `round_ended(winner, text)` fires once on every peer, a late joiner's copy included.

To make a mode, extend `GameMode`, save it as a scene with a synchronizer (copy `game_modes/collect.tscn`), and add it as a child of your level.

## Collect

The example round: coins lie around the arena, and the first to `target_score` coins wins, or the leader when the clock runs out. A tied lead is a draw. It shows the server owning world objects and settling a race.

| Export | Default | Meaning |
|---|---|---|
| `target_score` | 10 | Coins to win; 0 or less means no limit |
| `round_seconds` | 120 | Round length; 0 or less means no clock |
| `coin_reach` | 1.5 | How far from a coin a claim is still taken |
| `coin_respawn_seconds` | 5 | Time until a taken coin comes back |

How a coin is taken:

1. A coin (`Coin2D` or `Coin3D`, in the `coins` group, with a unique `coin_id` in its level; the round warns about a repeated or missing one) notices when this peer's own body touches it and calls `request_claim(coin_id)`. It asks again every 0.2 s while the body stays on a shown coin, since the server measures from the last state it accepted, which can trail the touch.
2. The server checks the request: the sender is in the roster, is not over the rate limit, and asked while the current level of that serial was loaded; the round is playing; and the sender's body, as the server last accepted it, is within `coin_reach` of the coin.
3. The first asker wins. The coin goes into `taken_coins`, which is synced, so it is hidden for everyone, and the player's score goes up. Two players touching one coin in one frame get exactly one winner.
4. After `coin_respawn_seconds` the coin leaves `taken_coins` and shows again.

The rules (who gets a coin, when it returns, who leads) are in `CollectRules`, a plain class with no nodes or network, tested on its own. The coin scenes are thin shells that report touches and show the result.

## Chat

Chat is in the HUD (Enter opens the input). Clients submit text to the server, which cleans it (control characters become spaces, edge whitespace is trimmed, at most 200 characters are kept), limits each player to a burst of 3 messages and then 1 per second, and relays it to everyone. It is the template's example of validating what clients send.
