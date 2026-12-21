#!/usr/bin/env python3
"""Connect to a running game built with Tracy and summarize what it sends.

For cloud threads and CI, where the Tracy profiler window cannot run. It
speaks just enough of the Tracy 0.14.1 protocol to name zones, threads and
plots and to count frames, then disconnects. Use the real profiler for
timings. See docs/profiling.md.

    uv run --with lz4 tools/tracy/probe.py [--host 127.0.0.1] [--port 8086] [--seconds 5]

Prints `TRACY PROBE PASS` when frames and zones arrived. The queue layout
comes from the vendored client headers (src/trace/tracy), compiled once
with `zig c++` into a small table.
"""
import argparse
import collections
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import time

import lz4.block

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TRACY = os.path.join(ROOT, "src", "trace", "tracy")
NAMES = ["ZoneBegin", "ZoneBegin32", "ZoneBegin16", "ZoneBeginCallstack", "ZoneBeginCallstack32", "ZoneBeginCallstack16", "ZoneBeginAllocSrcLoc", "ZoneBeginAllocSrcLocCallstack",
         "ZoneEnd", "FrameMarkMsg", "ThreadContext", "SourceLocation", "StringData", "ThreadName",
         "PlotName", "PlotDataDouble", "PlotDataFloat", "PlotDataInt", "SourceLocationPayload",
         "SingleStringData", "SecondStringData", "SingleStringData8", "SecondStringData8",
         "FrameImageData", "SymbolCode", "SourceCode"]
DUMP = """#include <cstdio>
#include <cstddef>
#include "common/TracyQueue.hpp"
#include "common/TracyProtocol.hpp"
using namespace tracy;
int main() {
  printf("{\\"protocol\\": %u, \\"sizes\\": [", ProtocolVersion);
  for (size_t i = 0; i < sizeof(QueueDataSize) / sizeof(QueueDataSize[0]); i++) printf("%s%zu", i ? "," : "", QueueDataSize[i]);
  printf("], \\"welcome\\": %zu, \\"types\\": {", sizeof(WelcomeMessage));
@TYPES@
  printf("\\"_\\": 0}}\\n");
}
"""


def layout():
    """The queue item sizes and type numbers of the vendored client."""
    body = "\n".join('  printf("\\"%s\\": %%d, ", (int)QueueType::%s);' % (n, n) for n in NAMES)
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "dump.cpp")
        exe = os.path.join(tmp, "dump")
        with open(src, "w") as f:
            f.write(DUMP.replace("@TYPES@", body))
        subprocess.run(["zig", "c++", "-std=c++17", "-I", TRACY, src, "-o", exe], check=True)
        return json.loads(subprocess.run([exe], check=True, capture_output=True, text=True).stdout)


class Stream:
    """Reads the client's LZ4 frames and hands out decompressed bytes."""

    def __init__(self, sock):
        self.sock = sock
        self.history = b""
        self.buf = b""

    def recv_exact(self, n):
        out = b""
        while len(out) < n:
            chunk = self.sock.recv(n - len(out))
            if not chunk:
                raise ConnectionError("the game closed the connection")
            out += chunk
        return out

    def frame(self):
        (size,) = struct.unpack("<I", self.recv_exact(4))
        data = lz4.block.decompress(self.recv_exact(size), uncompressed_size=256 * 1024 + 4096, dict=self.history[-65536:])
        self.history = (self.history + data)[-65536:]
        return data


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8086)
    ap.add_argument("--seconds", type=float, default=5.0)
    ap.add_argument("--wait", type=float, default=60.0, help="seconds to keep trying to connect")
    args = ap.parse_args()

    lay = layout()
    T = lay["types"]
    sizes = lay["sizes"]
    string_from = T["StringData"]
    by_number = {v: k for k, v in T.items()}

    deadline = time.time() + args.wait
    while True:
        try:
            sock = socket.create_connection((args.host, args.port), timeout=5)
            break
        except OSError:
            if time.time() > deadline:
                print(f"TRACY PROBE FAIL: nothing listening on {args.host}:{args.port}")
                return 1
            time.sleep(1)
    sock.sendall(b"TracyPrf" + struct.pack("<I", lay["protocol"]))
    status = sock.recv(1)
    if status != b"\x01":
        print(f"TRACY PROBE FAIL: handshake status {status!r} (2 = protocol mismatch, 3 = not available)")
        return 1
    stream = Stream(sock)
    welcome = stream.recv_exact(lay["welcome"])
    program = welcome[8 * 8 + 2 + 12 + 4:][:64].split(b"\0")[0].decode(errors="replace")
    stream.recv_exact(16)  # on-demand payload: frames, current time

    zones = collections.Counter()
    plots = collections.Counter()
    srclocs = {}      # srcloc pointer -> name pointer (or name for allocated ones)
    strings = {}      # pointer -> text
    threads = {}      # thread id -> name
    thread_zones = collections.Counter()
    frames = 0
    asked = set()
    srcloc_queue = collections.deque()  # source locations asked, answered in order
    current = 0
    last_payload = None  # the name of the last run-time source location

    def ask(kind, ptr, extra=0):
        if (kind, ptr) in asked:
            return
        asked.add((kind, ptr))
        if kind == Q_SRCLOC:
            srcloc_queue.append(ptr)
        sock.sendall(struct.pack("<BQI", kind, ptr, extra))

    Q_STRING, Q_THREAD, Q_SRCLOC = 1, 2, 3
    seen = collections.Counter()
    end = time.time() + args.seconds
    sock.settimeout(10)
    while time.time() < end:
        data = stream.frame()
        i = 0
        while i < len(data):
            t = data[i]
            seen[t] += 1
            name = by_number.get(t)
            if t >= string_from or t in (T["SingleStringData"], T["SecondStringData"], T["SingleStringData8"], T["SecondStringData8"]):
                head = sizes[t]
                short = t in (T["SingleStringData8"], T["SecondStringData8"])
                long_ = t in (T["FrameImageData"], T["SymbolCode"], T["SourceCode"])
                if short:
                    n = data[i + head]
                    off = 1
                elif long_:
                    (n,) = struct.unpack_from("<I", data, i + head)
                    off = 4
                else:
                    (n,) = struct.unpack_from("<H", data, i + head)
                    off = 2
                    if t in (T["SingleStringData"], T["SecondStringData"]):
                        n += 256
                text = data[i + head + off:i + head + off + n]
                if t >= string_from:
                    (ptr,) = struct.unpack_from("<Q", data, i + 1)
                    if t == T["ThreadName"]:
                        threads[ptr] = text.decode(errors="replace")
                    elif t == T["SourceLocationPayload"]:
                        # color, line, then function, file and name, each ended by 0.
                        parts = text[8:].split(b"\0")
                        last_payload = (parts[2] if len(parts) > 2 and parts[2] else parts[0]).decode(errors="replace")
                    else:
                        strings[ptr] = text.decode(errors="replace")
                i += head + off + n
                continue
            size = sizes[t]
            if name == "ThreadContext":
                (current,) = struct.unpack_from("<I", data, i + 1)
                if current not in threads:
                    threads[current] = None
                    ask(Q_THREAD, current)
            elif name is not None and name.startswith("ZoneBegin") and "AllocSrcLoc" not in name:
                # Short forms carry a 32- or 16-bit time: the location is last.
                (srcloc,) = struct.unpack_from("<Q", data, i + size - 8)
                zones[srcloc] += 1
                thread_zones[current] += 1
                if srcloc not in srclocs:
                    srclocs[srcloc] = None
                    ask(Q_SRCLOC, srcloc)
            elif name in ("ZoneBeginAllocSrcLoc", "ZoneBeginAllocSrcLocCallstack"):
                zones[("script", last_payload)] += 1
                thread_zones[current] += 1
            elif name == "SourceLocation":
                (nptr,) = struct.unpack_from("<Q", data, i + 1)
                # Answers come in the order the locations were asked.
                if srcloc_queue:
                    srclocs[srcloc_queue.popleft()] = nptr
                    ask(Q_STRING, nptr)
            elif name == "FrameMarkMsg":
                frames += 1
            elif name in ("PlotDataDouble", "PlotDataFloat", "PlotDataInt"):
                (pptr,) = struct.unpack_from("<Q", data, i + 1)
                plots[pptr] += 1
                if pptr not in strings:
                    ask(4, pptr)  # ServerQueryPlotName
            i += size
    sock.sendall(struct.pack("<BQI", 9, 0, 0))  # ServerQueryDisconnect
    # Read the answers to the last questions for a moment.
    try:
        sock.settimeout(1)
        for _ in range(20):
            data = stream.frame()
            j = 0
            while j < len(data):
                t = data[j]
                if t >= string_from:
                    head = sizes[t]
                    (n,) = struct.unpack_from("<H", data, j + head)
                    (ptr,) = struct.unpack_from("<Q", data, j + 1)
                    text = data[j + head + 2:j + head + 2 + n].decode(errors="replace")
                    if t == T["ThreadName"]:
                        threads[ptr] = text
                    elif t != T["SourceLocationPayload"]:
                        strings[ptr] = text
                    j += head + 2 + n
                elif t in (T["SingleStringData"], T["SecondStringData"], T["SingleStringData8"], T["SecondStringData8"]):
                    break
                else:
                    j += sizes[t]
    except (OSError, ConnectionError, lz4.block.LZ4BlockError):
        pass
    sock.close()

    def zone_name(key):
        v = srclocs.get(key)
        if isinstance(v, int):
            return strings.get(v, f"? {v:#x}")
        return v or f"? {key:#x}"

    if os.environ.get("TRACY_PROBE_TYPES"):
        print("types seen:", dict(seen))
    print(f"program: {program}")
    print(f"frames: {frames} in {args.seconds:.0f} s")
    print("threads: " + ", ".join(sorted(str(n or tid) for tid, n in threads.items())))
    print("zones (count):")
    for key, n in sorted(((k, n) for k, n in zones.items() if n), key=lambda x: -x[1]):
        label = f"{key[1]} (Godot script)" if isinstance(key, tuple) else zone_name(key)
        print(f"  {n:8d}  {label}")
    print("plots: " + ", ".join(sorted(strings.get(p, f"? {p:#x}") for p in plots)))
    ok = frames > 0 and sum(zones.values()) > 0
    print("TRACY PROBE PASS" if ok else "TRACY PROBE FAIL: no frames or zones arrived")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
