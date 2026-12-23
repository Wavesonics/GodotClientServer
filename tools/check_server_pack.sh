#!/usr/bin/env bash
# Exports the "Linux server" and "Linux" presets as packs and fails if the server pack holds an
# imported file of a visual kind that the client pack holds.
# Usage: GODOT_BIN=/path/to/godot tools/check_server_pack.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
BUILD="$ROOT/build"
IMPORTED='^\.godot/imported/'
# What the importers write for textures (2D, 3D, layered, cubemaps), meshes and scenes (.glb, .gltf,
# .blend, .fbx). The stripped export saves a placeholder copy under .godot/exported instead.
VISUAL_EXTENSIONS=(ctex ctex3d ctexarray ccube ccubearray mesh scn)
# Fonts and audio are not visuals: the strip setting keeps them, so the check only counts them.
KEPT_EXTENSIONS=(fontdata oggvorbisstr mp3str sample)

[ -n "${GODOT_BIN:-}" ] || { echo "check_server_pack.sh: GODOT_BIN is not set." >&2; exit 2; }
[ -x "$GODOT_BIN" ] || { echo "check_server_pack.sh: GODOT_BIN ($GODOT_BIN) is not executable." >&2; exit 2; }
command -v unzip >/dev/null || { echo "check_server_pack.sh: needs unzip." >&2; exit 2; }

mkdir -p "$BUILD"
rm -f "$BUILD/server.zip" "$BUILD/client.zip"
"$GODOT_BIN" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
"$GODOT_BIN" --headless --path "$ROOT" --export-pack "Linux server" "$BUILD/server.zip" >/dev/null 2>&1
"$GODOT_BIN" --headless --path "$ROOT" --export-pack "Linux" "$BUILD/client.zip" >/dev/null 2>&1
[ -s "$BUILD/server.zip" ] && [ -s "$BUILD/client.zip" ] || {
	echo "check_server_pack.sh: an export produced no pack." >&2
	exit 2
}

client_files="$(unzip -Z1 "$BUILD/client.zip" | grep -E "$IMPORTED" || true)"
server_files="$(unzip -Z1 "$BUILD/server.zip" | grep -E "$IMPORTED" || true)"

failed=0
unchecked=()
for ext in "${VISUAL_EXTENSIONS[@]}"; do
	if ! grep -qE "\.$ext\$" <<<"$client_files"; then
		unchecked+=(".$ext")
		continue
	fi
	leaked="$(grep -E "\.$ext\$" <<<"$server_files" || true)"
	if [ -n "$leaked" ]; then
		echo "The server pack holds imported .$ext files:" >&2
		sed 's/^/  /' <<<"$leaked" >&2
		failed=1
	fi
done
if [ "${#unchecked[@]}" -gt 0 ]; then
	echo "note: the client pack holds no imported ${unchecked[*]} file, so the check proves nothing for those." >&2
fi
for ext in "${KEPT_EXTENSIONS[@]}"; do
	kept="$(grep -cE "\.$ext\$" <<<"$server_files" || true)"
	if [ "$kept" -gt 0 ]; then
		echo "note: the server pack holds imported .$ext files ($kept); stripping keeps fonts and audio." >&2
	fi
done

if [ "$failed" -ne 0 ]; then
	exit 1
fi
echo "The server pack holds no imported file of these kinds: ${VISUAL_EXTENSIONS[*]}."
