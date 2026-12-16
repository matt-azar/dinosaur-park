#!/usr/bin/env bash
# On the shared machines only. Measure queue time separately from test time.
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "$HOME/.cache/dinopark-agents"
exec 6>"$HOME/.cache/dinopark-agents/suite.lock"
start=$SECONDS
flock 6
export DINOPARK_SUITE_WAIT=$((SECONDS - start))
exec tools/test/run_all.sh "$@"
