#!/usr/bin/env python3
"""Play the saved-park checks with temporary slots and isolated browser storage."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def output(*cmd):
    return subprocess.run(cmd, cwd=ROOT, check=True, stdout=subprocess.PIPE, text=True).stdout


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def inspect_slot(path):
    """Check header and capture independently, including the optional title card."""
    blob = path.read_bytes()
    header, capture = blob[:264], blob[264:]
    require(header[:8] == b'DPSLOT02' and header[100] == 0, "Expected a manual save")
    require(hashlib.sha256(header[:-32]).digest() == header[-32:], "Invalid slot header")
    digest = hashlib.sha256(capture[:-32]).digest()
    require(digest == capture[-32:] == header[200:232], "Checkpoint bytes changed")
    label = header[102:102 + header[101]].decode()
    require(header[169:181] == b'\0DS1' + digest[:8], "Title card lost the imported day and balance")
    day, cash, reserve = struct.unpack_from('<QqB', header, 181)
    cells, guests, animals = struct.unpack_from('<III', header, 84)
    print(f"Manual {label} day {day} cash {cash} cells {cells} guests {guests} animals {animals}")
    return label, (day, cash, reserve, cells, guests, animals), capture


def convert(args, work):
    old = args.reference / "tools/test/fixtures/v2_park.json"
    example = args.reference / "assets/parks/showcase.json"
    checks = [
        (old, "v2", (3, 331132, 0, 96, 0, 5), 18160, 270, 23),
        (example, "v10", (13, 950167, 0, 192, 0, 30), 92147, 300, 161),
    ]
    sources = []
    expected = {}
    tool = [sys.executable, 'tools/import_park.py', '--helper', args.helper]
    for origin, label, summary, tick, price, lots in checks:
        source = work / (label + '.json')
        source.write_bytes(origin.read_bytes())
        sources.append(source)
        dest = work / (label + '.save')
        print(output(*tool, source, dest), end='')
        expected[summary] = dest.read_bytes()
        data = output(args.park, "verify", dest)
        print(data, end='')
        require("PASS checkpoint round trip" in data and f"tick={tick} " in data, "Clock failed to round trip")
        day, cash, _, _, _, _ = summary
        books = output(args.park, "finance", dest)
        require(f"day={day} cash={cash} " in books and f"fee={price} " in books, "Books changed")
        buildings = output(args.park, "buildings", dest)
        require(buildings.count("LOT id=") == lots, "Changed imported lot count")
        if label == 'v2':
            require("type=entrance x=46 z=1 rotation=0 width=5 depth=6 " in buildings, "Legacy entrance did not grow")
            prices = output(args.park, "prices", dest)
            require("key=food_stand value=28 " in prices and "key=drinks_stand value=14 " in prices, "Legacy prices changed")
        require(source.read_bytes() == origin.read_bytes(), "Original changed")
    # Two independent processes, their only common destination an empty store.
    # The winner of the base name is allowed to vary.
    store = work / 'shared'
    store.mkdir()
    with ThreadPoolExecutor(max_workers=2) as pool:
        calls = [pool.submit(output, *tool, source, store, '--slot', 'Fern Bay') for source in sources]
        for call in calls:
            call.result()
    names = set()
    for path in store.glob('*.dps'):
        label, key, capture = inspect_slot(path)
        names.add(label)
        require(key in expected and expected.pop(key) == capture, "Slot import differs from raw import")
    require(not expected and names == {'Fern Bay', 'Fern Bay 2'}, "Concurrent save replaced another park")
    require(not list(store.glob('*.bak')), "First saves must not overwrite anything")


def reserve(args, work):
    log = output(sys.executable, 'tools/comparison/reference.py', args.reference.resolve(),
                 '--probe', 'tools/comparison/save_reserve.gd', '--method', '_slot_test',
                 '--marker', 'RESERVE SAVE PASS', '--', '--slottest', '--reserve', '--cells=128', '--seed=33')
    line = next(row for row in log.splitlines() if row.startswith('SAVE NIGHT '))
    print(line)
    require('day 4' in line and 'clock 240' in line, "Reference reserve clock changed")
    source = work / 'night.json'
    source.write_text(next(row[len('RESERVE_JSON '):] for row in log.splitlines() if row.startswith('RESERVE_JSON ')))
    store = work / 'reserve'
    store.mkdir()
    print(output(sys.executable, 'tools/import_park.py', '--helper', args.helper, source, store, '--slot', 'Night walk'), end='')
    title, summary, data = inspect_slot(next(store.glob('*.dps')))
    require(title == 'Night walk' and summary[:3] == (4, 250000, 1), "Reserve summary changed")
    converted = work / 'night.save'
    converted.write_bytes(data)
    verified = output(args.park, 'verify', converted)
    print(verified, end='')
    require("tick=42300 " in verified and "dark true" in output(args.park, 'reserve', converted), "Reserve lost its night")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path, help="Isolated imported 0.3.1 checkout")
    parser.add_argument("--park", type=Path, required=True, help="Native park CLI")
    parser.add_argument("--helper", type=Path, required=True, help="Offline import-park helper")
    parser.add_argument("--web", type=Path, help="Optional packaged site containing starter.save")
    parser.add_argument("--shots", type=Path, help="New directory for browser evidence")
    args = parser.parse_args()
    args.park, args.helper = args.park.resolve(), args.helper.resolve()
    if bool(args.web) != bool(args.shots):
        parser.error("Use --web SITE and --shots NEW_DIRECTORY together")
    subprocess.run([sys.executable, 'tools/comparison/reference.py', args.reference.resolve(),
                    '--probe', 'tools/comparison/save_route.gd', '--method', '_slot_test',
                    '--marker', 'SAVE ROUTE PASS', '--', '--demo', '--slottest', '--cells=128'], cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory(prefix='save-comparison-') as directory:
        work = Path(directory)
        convert(args, work)
        reserve(args, work)
        if args.web:
            args.shots.mkdir()
            large = work / 'large.save'
            output(args.park, 'new', '7701', '256', '--mode', 'park', '--save', large)
            subprocess.run(['node', 'tools/standalone/web/play.mjs', args.web.resolve(),
                            '--saves', args.shots.resolve(), large], cwd=ROOT, check=True)
    print("SAVE COMPARISON PASS")


if __name__ == '__main__':
    main()
