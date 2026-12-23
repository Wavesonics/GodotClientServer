#!/usr/bin/env bash
# Runs a dedicated server, passing every argument through (--port=, --name=, --level=, ...).
# Usage: GODOT_BIN=/path/to/godot tools/server.sh [args]     from the project
#        SERVER_BIN=/path/to/server.x86_64 tools/server.sh [args]     from an exported build
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

if [ -n "${SERVER_BIN:-}" ]; then
	[ -x "$SERVER_BIN" ] || { echo "server.sh: SERVER_BIN ($SERVER_BIN) is not executable." >&2; exit 2; }
	exec "$SERVER_BIN" --headless -- --server "$@"
fi

[ -n "${GODOT_BIN:-}" ] || { echo "server.sh: set GODOT_BIN (run from the project) or SERVER_BIN (exported build)." >&2; exit 2; }
[ -x "$GODOT_BIN" ] || { echo "server.sh: GODOT_BIN ($GODOT_BIN) is not executable." >&2; exit 2; }
exec "$GODOT_BIN" --headless --path "$ROOT" -- --server "$@"
