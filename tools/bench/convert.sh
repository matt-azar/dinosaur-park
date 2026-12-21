#!/usr/bin/env bash
# Rewrite the frozen benchmark parks (tests/bench/parks/*.save.gz) in the
# current save format without changing what is in them, and check that.
#
#   tools/bench/convert.sh [--check] [PARK_CLI]
#
# Each park is loaded and saved again after zero ticks (`park run FILE 0
# --save NEW`) by this checkout's park simulator (built ReleaseFast unless
# PARK_CLI is given), which must still read the old file. The tick, guests,
# dinosaurs, staff, vehicles and livestock before and after must match
# tests/bench/parks/parks.tsv, or the park is left alone. --check only loads
# each park and compares, writing nothing.
#
# Run it in the commit that changes the save format, while that build can
# still read the previous files. See docs/profiling.md ("Fixed benchmark").
set -euo pipefail
root="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
check=0
if [ "${1:-}" = --check ]; then check=1; shift; fi
dir="$root/tests/bench/parks"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT

cli="${1:-}"
if [ -z "$cli" ]; then
	(cd "$root" && zig build install -Doptimize=ReleaseFast --prefix "$work/cli" >&2)
	cli="$work/cli/bin/park"
fi

counts() { # RUN line -> "tick guests dinosaurs staff vehicles livestock"
	sed -n 's/^RUN tick=\([0-9]*\) .* guests=\([0-9]*\) dinosaurs=\([0-9]*\) staff=\([0-9]*\) vehicles=\([0-9]*\) livestock=\([0-9]*\) .*/\1 \2 \3 \4 \5 \6/p' <<< "$1"
}

fail=0
while IFS=$'\t' read -r name expect _; do
	[[ -z "$name" || "$name" == \#* ]] && continue
	gzip -dc "$dir/$name.save.gz" > "$work/$name.save"
	line="$("$cli" run "$work/$name.save" 0 --save "$work/$name.new" 2>&1 | grep '^RUN ' || true)"
	got="$(counts "$line")"
	if [ "$got" != "$expect" ]; then
		echo "BENCH PARK FAIL $name: expected '$expect', got '${got:-no RUN line}'" >&2
		fail=1
		continue
	fi
	if [ $check -eq 1 ]; then
		echo "BENCH PARK OK $name: $got"
		continue
	fi
	if cmp -s "$work/$name.save" "$work/$name.new"; then
		echo "$name: already current"
		continue
	fi
	again="$(counts "$("$cli" run "$work/$name.new" 0 2>&1 | grep '^RUN ' || true)")"
	[ "$again" = "$expect" ] || { echo "BENCH PARK FAIL $name: rewritten file reads '$again'" >&2; fail=1; continue; }
	gzip -n -9 -c "$work/$name.new" > "$dir/$name.save.gz"
	echo "$name: converted ($got)"
done < "$dir/parks.tsv"
exit $fail
