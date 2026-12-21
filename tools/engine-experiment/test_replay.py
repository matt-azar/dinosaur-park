"""Check replay and the boundary experiment on hand-calculated islands.

Run with python3 tools/engine-experiment/test_replay.py EXE [--fixture FILE]... [--edge-exe EXE]
"""
import argparse
from fractions import Fraction
import math
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest


def fixture(samples=((0, 0, 0),), *, heights=(0, 4, 8, 16), n=1, cell=4,
            magic=b"DPTERR01", count=None, edge_brush=0):
    if count is None:
        count = len(samples)
    return (struct.pack("<8sIIdII", magic, n, 7, cell, count, edge_brush)
            + struct.pack(f"<{len(heights)}f", *heights)
            + b"".join(struct.pack("<ddd", *row) for row in samples))


def triangle_height(heights, n, cell, x, z):
    """Round once after applying exact barycentric weights at the true map edge."""
    a, b = (min(n, max(0, Fraction(c) / Fraction(cell))) for c in (x, z))
    i, j = min(n - 1, int(a)), min(n - 1, int(b))
    u, v = a - i, b - j
    lo, hi = sorted((u, v))
    start = j * (n + 1) + i
    middle = start + (1 if u >= v else n + 1)
    return float((1 - hi) * Fraction(heights[start])
                 + (hi - lo) * Fraction(heights[middle])
                 + lo * Fraction(heights[start + n + 2]))


class TerrainReplay(unittest.TestCase):
    executable = None
    edge_exe = None
    fixtures = ()

    @classmethod
    def setUpClass(cls):
        if cls.executable is None:
            raise unittest.SkipTest("Run test_replay.py with a standalone executable")

    def replay(self, data, *args, reject=False):
        self.executable.with_name("terrain.bin").write_bytes(data)
        return self.run_tool(*args, reject=reject)

    def run_tool(self, *args, reject=False, executable=None):
        path = self.executable.with_name("terrain.bin")
        result = subprocess.run([executable or self.executable, path.name, *args], cwd=path.parent,
                                env={}, capture_output=True, text=True, timeout=5)
        if reject:
            # A signal (negative status) is a crash, never a clean rejection.
            self.assertGreater(result.returncode, 0, result.stdout + result.stderr)
            self.assertTrue(result.stderr.strip())
            self.assertNotIn("PASS", result.stdout)
            return result.stderr.lower()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("HEIGHT" if "--at" in args else "PASS", result.stdout)
        return result.stdout

    def test_triangles_diagonal_and_clamps(self):
        # Four-meter cell. The two planes are x + 3z and 2x + 2z.
        x = math.nextafter(1.0, 2.0)
        self.replay(fixture([(3, 1, 6), (1, 3, 8), (2, 2, 8), (x, 0, x),
                             (-1, 2, 4), (100, -1, 3.996)]))

    def test_last_cell_row_stride(self):
        self.replay(fixture([(6, 5, 5.25)], n=2, heights=range(9)))

    def test_edge_report(self):
        # The old clamp misses three of four corners on this slope.
        data = fixture([(0, 0, 0), (4, 0, 3.996), (2, 2, 8), (4, 4, 15.984)], edge_brush=1)
        report = self.replay(data, "--edges")
        for item in ("exact=4", "changed=2", "interior_changed=0", "extra_grid_bytes=20",
                     "improved=3", "worse=0", "padded_max_error_m=0"):
            self.assertIn(item, report.split())
        # The comparison must never hide a broken baseline.
        self.assertIn("mismatch", self.replay(fixture([(4, 4, 16)]), "--edges", reject=True))

    def test_new_queries(self):
        # Interpolate along the true edge, including when a point is off the map.
        for x, z, expected in [(4, 2, 10), (2, 4, 12), (5, 5, 16), (99, 2, 10),
                               (-3, 2, 4), (4, -1, 4), (3.998, 0, 3.998), (3, 1, 6)]:
            with self.subTest(x=x, z=z):
                line = self.replay(fixture(), "--at", str(x), str(z))
                values = dict(pair.split("=") for pair in line.split()[1:])
                self.assertEqual(float(values["padded_m"]), expected)
                if (x, z) == (4, 2):
                    self.assertAlmostEqual(float(values["original_m"]), 9.996)

    def test_arguments(self):
        for args in (("--unknown",), ("--at", "2"), ("--at", "nan", "2"),
                     ("--at", "0", "inf"), ("--at", "0", "not-a-number")):
            with self.subTest(args=args):
                self.replay(fixture(), *args, reject=True)

    def test_first_mismatch(self):
        rows = [(0, 0, 0), (3.125, 1.375, math.nextafter(7.25, 8.0)), (1, 3, -99)]
        error = self.replay(fixture(rows), reject=True)
        self.assertRegex(error, r"(?:sample|index)\D*1\b")
        for field in ("mismatch", "x=3.125", "z=1.375", "expected", "actual"):
            self.assertIn(field, error)
        self.assertNotIn("-99", error)

    def test_sign_bit_counts(self):
        error = self.replay(fixture([(0, 0, -0.0)]), reject=True)
        self.assertIn("mismatch", error)

    def test_length(self):
        good = fixture()
        for size in (0, 31, 32, 47, 48, len(good) - 1):
            with self.subTest(size=size):
                self.replay(good[:size], reject=True)
        self.replay(good + b"\0", reject=True)

    def test_header(self):
        for bad in (dict(magic=b"DPTERR02"), dict(edge_brush=2),
                    dict(cell=0), dict(cell=-1), dict(cell=math.inf), dict(cell=math.nan),
                    dict(n=2, cell=sys.float_info.max, heights=range(9))):
            with self.subTest(header=bad):
                self.replay(fixture(**bad), reject=True)

    def test_counts_checked_before_size(self):
        # Even a tiny file must fail on impossible counts before computing its length.
        for n in (0, 4097, 0xffffffff):
            with self.subTest(n=n):
                self.assertIn("invaliddimensions", self.replay(fixture(n=n), reject=True))
        for count in (0, 16_777_217, 0xffffffff):
            with self.subTest(count=count):
                self.assertIn("invalidsamplecount", self.replay(fixture(count=count), reject=True))

    def test_nonfinite_data(self):
        # The query does not touch this corner. Check the whole grid on input.
        self.replay(fixture(heights=(0, 4, math.nan, 16)), reject=True)
        for row in ((-math.inf, 0, 0), (0, math.nan, 0), (0, 0, math.inf)):
            with self.subTest(row=row):
                error = self.replay(fixture([row]), reject=True)
                self.assertNotIn("mismatch", error)

    def test_captures(self):
        if not self.fixtures:
            self.skipTest("Pass --fixture FILE to check a captured island")
        for path in self.fixtures:
            with self.subTest(path=path):
                data = path.read_bytes()
                first = self.replay(data)
                self.assertEqual(self.run_tool(), first)
                report = self.run_tool("--edges")
                self.assertEqual(self.run_tool("--edges"), report)
                _, n, seed, cell, count, brush = struct.unpack_from("<8sIIdII", data)
                self.assertEqual((n, seed, count), (256, 7, 333_313))
                self.assertIn(f"exact={count}", first.split())
                corners = (n + 1) ** 2
                heights = struct.unpack_from(f"<{corners}f", data, 32)
                start = 32 + 4 * corners
                samples = memoryview(data)[start:]
                reference = bytearray(data) if self.edge_exe else None
                checked = corrected = 0
                for index, (x, z, original) in enumerate(struct.iter_unpack("<ddd", samples)):
                    if max(x, z) / cell <= n - 0.001:
                        continue
                    checked += 1
                    target = triangle_height(heights, n, cell, x, z)
                    if target != original:
                        line = self.run_tool("--at", str(x), str(z))
                        values = dict(pair.split("=") for pair in line.split()[1:])
                        self.assertEqual(float(values["original_m"]), original, (x, z))
                        self.assertEqual(float(values["padded_m"]), target, (x, z))
                        if reference is not None:
                            struct.pack_into("<d", reference, start + 24 * index + 16, target)
                        corrected += 1
                # Every changed answer was a correction, including off-map queries.
                self.assertEqual(checked, 2_561)
                if brush:
                    self.assertGreater(corrected, 0)
                self.assertIn(f"changed={corrected}", report.split())
                self.assertIn("interior_changed=0", report.split())
                self.assertIn("worse=0", report.split())
                self.assertIn("padded_max_error_m=0", report.split())
                if reference is not None:
                    # Only the private test copy gets new edge targets. Require the
                    # unpadded variant to preserve every other captured answer.
                    self.executable.with_name("terrain.bin").write_bytes(reference)
                    for _ in range(2):
                        result = self.run_tool(executable=self.edge_exe)
                        self.assertIn(f"exact={count}", result.split())
                    print(f"{path.name} unpadded={count} runs=2")
                print(f"{path.name} checked={checked} corrected={corrected}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--fixture", action="append", type=Path)
    parser.add_argument("--edge-exe", type=Path, help="also check the kernel with the exact map limit")
    args, remaining = parser.parse_known_args()
    if args.edge_exe and not args.fixture:
        parser.error("--edge-exe needs a captured --fixture")
    with tempfile.TemporaryDirectory() as directory:
        TerrainReplay.executable = Path(directory).resolve() / "terrain-replay"
        shutil.copy(args.executable, TerrainReplay.executable)
        if args.edge_exe:
            TerrainReplay.edge_exe = args.edge_exe.resolve()
        TerrainReplay.fixtures = args.fixture
        unittest.main(argv=[sys.argv[0], *remaining])
