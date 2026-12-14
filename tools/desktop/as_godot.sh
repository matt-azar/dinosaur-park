#!/usr/bin/env bash
# Stands in for godot in tools/test/run_all.sh, so the tests run an exported
# desktop build instead of the project (docs/desktop-build.md):
#
#   NO_BUILD=1 EXPORTED=export/desktop/linux/DinosaurPark.x86_64 tools/test/run_all.sh -q tools/desktop/as_godot.sh
#
# A Windows build (.exe) runs under Wine. Give run_all.sh -j 1 then: every run
# shares one Wine prefix (export/.wine), whose user data folder is emptied
# before each run.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
bin=$(cd "$(dirname "${EXPORTED:?set EXPORTED to the exported game}")" && pwd)/$(basename "$EXPORTED")
args=()
while [ $# -gt 0 ]; do
	case $1 in
		--path) shift 2 ;;   # the build carries its own pack
		*) args+=("$1"); shift ;;
	esac
done
if [[ $bin == *.exe ]]; then
	export WINEPREFIX=${WINEPREFIX:-$root/export/.wine} WINEDEBUG=${WINEDEBUG:--all}
	rm -rf "$WINEPREFIX/drive_c/users/$USER/AppData/Roaming/Godot/app_userdata/Dinosaur Park"
	exec wine "$bin" "${args[@]}"
fi
exec "$bin" "${args[@]}"
