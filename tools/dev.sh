#!/usr/bin/env bash
# Developer helpers: `source tools/dev.sh`.
#   imp            reimport changed files (include-file edits force the compute shaders to rebuild)
#   gd <args>      run the engine
#   round <args>   play one automated round, printing only problems and the verdict
G="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.tools/godot/Godot_v4.7.2-stable_win64_console.exe"
imp() {
	[ -d .godot ] && [ src/sim/shaders/common.glslinc -nt .godot/shader_stamp ] && touch src/sim/shaders/*.glsl && touch .godot/shader_stamp
	timeout 300 "$G" --path . --headless --import 2>&1 | grep -iE "error|warning: .*gd"; true
}
gd() { "$G" --path . "$@"; }
round() {
	timeout "${LIMIT:-55}" "$G" --path . --resolution "${RES:-1920x1080}" -- --autotest "$@" 2>&1 |
		grep -E "RESULT|SCRIPT|SHADER|ERROR|at:.*res:|\[[0-9]\] " | grep -vE "PagedAllocator|resources still in use|Unreferenced static string" | sort | uniq -c | sort -rn | head -"${LINES_MAX:-14}"
}
