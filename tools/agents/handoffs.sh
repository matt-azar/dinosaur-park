#!/usr/bin/env bash
# Lists the handoffs in docs/handoffs/ (docs/handoffs/README.md): each one's
# status, the day of its last change, and what it waits for. A `done` handoff
# waits to be reviewed, folded into the docs and deleted.
#
#   tools/agents/handoffs.sh          every handoff, the ones waiting first
#   tools/agents/handoffs.sh --done   only the paths of the done ones
set -uo pipefail
cd "$(dirname "$0")/../.."
today=$(date +%s)
rows=()
for f in docs/handoffs/*.md; do
	case $(basename "$f") in ACTIVE.md | assignments.md | README.md) continue ;; esac
	status=$(head -n 8 "$f" | sed -n 's/^Status: *\([A-Za-z]*\).*/\1/p' | head -n 1)
	[ "$status" = working ] && status=open   # the word before 2026-12-14
	when=$(git log -1 --format=%ct -- "$f" 2>/dev/null)
	[ -n "$when" ] || when=$today
	days=$(( (today - when) / 86400 ))
	case $status in
		done) note="waiting: review, fold into docs/, delete"; order=0 ;;
		open) note="open"; order=2; [ "$days" -gt 2 ] && { note="open, unchanged for $days days: still going?"; order=1; } ;;
		"") status="-"; note="no Status line"; order=1 ;;
		*) note="unknown status"; order=1 ;;
	esac
	if [ "${1:-}" = --done ]; then
		[ "$status" = done ] && echo "$f"
		continue
	fi
	rows+=("$order	$(date -d "@$when" +%F 2>/dev/null || date -r "$when" +%F)	$status	$f	$note")
done
[ "${1:-}" = --done ] && exit 0
[ ${#rows[@]} -eq 0 ] && { echo "No handoffs."; exit 0; }
printf '%s\n' "${rows[@]}" | sort | cut -f2- | awk -F'\t' '{ printf "%-11s %-7s %-45s %s\n", $1, $2, $3, $4 }'
