#!/usr/bin/env bash
# Run one command with this agent's own data, settings, cache, profile and
# temporary folders, so a test run never touches a player's parks or settings
# (docs/testing-flags.md). With --gpu the command also waits for the shared
# GPU lock and is stopped after 20 minutes (docs/handoffs/assignments.md).
#
# Usage: isolated.sh [--gpu] SUFFIX COMMAND [ARGS...]
#   SUFFIX is your clone's suffix: claude, codex, grok, codex-2 ...
#   isolated.sh claude tools/run.sh verify park.save
#   isolated.sh --gpu claude tools/godot.sh --showcase --quality high --profile ISOLATED
# The word ISOLATED in the arguments is replaced by the profile directory.
set -euo pipefail

gpu=0
if [[ ${1:-} == --gpu ]]; then
    gpu=1
    shift
fi
if [[ $# -lt 2 || ! $1 =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
    sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
fi
suffix=$1
shift

user="$HOME/.cache/dinopark/agent-user/$suffix"
locks="$HOME/.cache/dinopark-agents"
mkdir -p "$user"/{data,config,cache,tmp,profile} "$locks"
export XDG_DATA_HOME="$user/data" XDG_CONFIG_HOME="$user/config" XDG_CACHE_HOME="$user/cache"
export TMPDIR="$user/tmp" PARK_PROFILE="$user/profile"
export PATH="$HOME/.local/bin:$PATH"

args=()
for arg in "$@"; do
    [[ $arg == ISOLATED ]] && arg=$PARK_PROFILE
    args+=("$arg")
done

if [[ $gpu == 1 ]]; then
    exec timeout 20m flock "$locks/gpu.lock" "${args[@]}"
fi
exec "${args[@]}"
