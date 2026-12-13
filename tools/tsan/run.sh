#!/bin/bash
# Runs the game headless under the thread sanitizer (docs/perf/threads.md).
#
#   tools/tsan/run.sh NAME [game flags...]
#   tools/tsan/run.sh reserve --reserve --cells=384 --stock --stockx=4 --livestock=65 --speed=4 --ticks=400 --threads=4
#
# The project is copied to $TSAN_DIR (default /tmp/dinopark-tsan, without .git)
# and a debug library built with -fsanitize-thread goes into the copy's bin/,
# so the working tree's library is never replaced. Zig bundles the sanitizer's
# runtime into the library, which therefore links libc (the release library
# does not). Godot opens extensions with RTLD_DEEPBIND, which the sanitizer
# refuses, so a small preloaded shim takes that flag off (deepbind_shim.c).
#
# The game's log is /tmp/dinopark-tsan-NAME.log; each report goes to
# /tmp/dinopark-tsan-NAME.rep.<pid>. No .rep file: no race seen. Reports are
# not symbolized (the symbolizer broke the pipe); read an address with
#   addr2line -f -e $TSAN_DIR/bin/libdinopark.linux.x86_64.so 0xOFFSET
# where OFFSET is the "(libdinopark.linux.x86_64.so+0x...)" in the report.
# Godot's own mutexes give lock-order reports on the main thread, so deadlock
# detection is off.
set -e
here=$(cd "$(dirname "$0")/../.." && pwd)
name=${1:?name}; shift
dir=${TSAN_DIR:-/tmp/dinopark-tsan}
zig=${ZIG:-zig}
mkdir -p "$dir"
(cd "$here" && tar --exclude=./.git -cf - .) | (cd "$dir" && tar -xf -)
"$zig" cc -shared -fPIC -o "$dir/deepbind_shim.so" "$here/tools/tsan/deepbind_shim.c"
(cd "$dir" && "$zig" build-lib -dynamic -fPIC -O Debug -fsanitize-thread -lc -target x86_64-linux-gnu \
	native/src/main.zig -femit-bin=bin/libdinopark.linux.x86_64.so)
rm -f /tmp/dinopark-tsan-"$name".*
cd "$dir"
set +e
TSAN_OPTIONS="halt_on_error=0 report_signal_unsafe=0 detect_deadlocks=0 symbolize=0 log_path=/tmp/dinopark-tsan-$name.rep" \
LD_PRELOAD="$dir/deepbind_shim.so:$dir/bin/libdinopark.linux.x86_64.so" \
	godot --headless --path . --fixed-fps 60 -- "$@" > /tmp/dinopark-tsan-"$name".log 2>&1
code=$?
reports=$(ls /tmp/dinopark-tsan-"$name".rep.* 2>/dev/null | wc -l)
echo "tsan $name: exit $code, $reports report file(s), log /tmp/dinopark-tsan-$name.log"
