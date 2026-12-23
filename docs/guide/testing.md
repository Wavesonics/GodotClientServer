# Testing

The unit tests and the checks that guard the dedicated server export.

Back to the [README](../../README.md).

## Running the tests

Tests use [gdUnit4](https://github.com/MikeSchulze/gdUnit4) and live in `test/`, mirroring the feature folders. The rules live in plain classes with thin nodes around them, so most test without a network; the session tests run a server and clients in one process (`test/session_harness.gd`).

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
tools/test.sh        # the whole suite, 4 processes at once (tools/test.sh <jobs> for 1 to 8)
```

Network tests wait on real time, so `tools/test.sh` splits the test files into groups balanced by the times in `tools/test_times.txt` and runs each group as its own headless gdUnit4 process with its own ports, `user://` folder and report folder (`reports/test_sh/group_<n>/`). It imports the project first, prints one combined summary and the failing tests, and exits non-zero if a group failed, crashed or skipped a case, or if a file ran a different number of cases than the times file lists. Only one run at a time. After adding or changing tests, refresh the times and counts from a passing run:

```sh
tools/test.sh --times >tools/test_times.txt
```

One folder or file in one process (run the import once on a fresh checkout so class names are registered):

```sh
$GODOT_BIN --headless --path . --import
./addons/gdUnit4/runtest.sh -a test/net
./addons/gdUnit4/runtest.sh -a test/net/handshake_test.gd
```

The runner stops a suite at its first failing test; add `-c` to run every test.

**Ports.** Every test port is a base port plus `TEST_PORT_OFFSET`, which defaults to -20000 so the tests stay below Linux's ephemeral port range. To run a second copy beside another, give it its own offset (`tools/test.sh` does this per group):

```sh
TEST_PORT_OFFSET=-16000 ./addons/gdUnit4/runtest.sh -a test/net
```

## What is covered

- The handshake: version mismatch, full server, bad hello.
- Session and round state transitions, and the host role, including a host leaving a dedicated server and an empty one returning to the default level.
- The movement check: a legal move passes, a too-far move is corrected, an announced teleport passes, states sent before a correction are ignored. Both motors, in 2D and 3D.
- Level changes: only the host's request is taken, announcements arrive after their level, late joiners see the level, players and round state.
- Coin claims: the first asker wins, a claim from too far is refused, two at once give one winner.
- Chat cleaning and rate limits, the rate limiter, name and address parsing.
- The ENet throttle and timeouts, including a slow joiner.
- LAN discovery, the server list and the settings file.

Session tests run once with each level registry (an empty 3D level and an empty 2D one, in `test/fixtures/`), so neither dimension rots unnoticed.

## The server pack check

```sh
GODOT_BIN=/path/to/godot tools/check_server_pack.sh
```

It exports the "Linux server" and "Linux" presets as packs and fails if the server pack holds an imported texture, mesh or scene (`.ctex`, `.ctex3d`, `.ctexarray`, `.ccube`, `.ccubearray`, `.mesh`, `.scn` under `.godot/imported`) of a kind the client pack holds; the stripped export saves placeholder copies of those under `.godot/exported` instead. A kind the client pack lacks is named in a note, since the check proves nothing for it. Imported fonts and audio are not visuals and stripping keeps them, so the script only counts them in a note. Materials and meshes saved inside your own scenes are stripped too, but the script does not open scenes to verify that. It needs the export templates and `unzip`. Run it after changing the presets or adding assets. See the [dedicated server guide](dedicated-server.md#export).

## Script errors

A quick check that the project parses:

```sh
$GODOT_BIN --headless --path . --import 2>&1 | grep -E "SCRIPT ERROR|Parse Error|ERROR:"
```

It should print nothing.
