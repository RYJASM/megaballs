#!/usr/bin/env bash
# Export the Windows build and zip it with the guide and licences: build/MegaBalls-<version>-windows.zip
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/dev.sh
VERSION=$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)
OUT=build/MegaBalls
mkdir -p "$OUT"; touch build/.gdignore
rm -f "$OUT"/MegaBalls.exe "$OUT"/MegaBalls.pck
imp || true
"$G" --headless --path . --script res://tools/licenses.gd >/dev/null 2>&1 || true
LOG=$("$G" --headless --path . --export-release "Windows" 2>&1) || true
if [ ! -s "$OUT/MegaBalls.exe" ] || [ ! -s "$OUT/MegaBalls.pck" ] || grep -qE "SCRIPT ERROR|SHADER ERROR|Parse Error" <<<"$LOG"; then
	echo "$LOG" | grep -iE "error" | head -20; echo "Export failed"; exit 1
fi
cp "dist/How to use.txt" dist/Licenses.txt "$OUT/"
ZIP="build/MegaBalls-$VERSION-windows.zip"
rm -f "$ZIP"
python - "$OUT" "$ZIP" <<'PY'
import sys, zipfile, pathlib
src, out = pathlib.Path(sys.argv[1]), sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for f in sorted(src.iterdir()):
        z.write(f, f"Mega Balls/{f.name}")
print(out, round(pathlib.Path(out).stat().st_size / 1e6), "MB", [i.filename for i in zipfile.ZipFile(out).infolist()])
PY
