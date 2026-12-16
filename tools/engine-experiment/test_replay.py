"""Check baseline replay on tiny hand-calculated islands and damaged fixtures.

Run with python3 tools/engine-experiment/test_replay.py /path/to/terrain-replay
"""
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


class TerrainReplay(unittest.TestCase):
    def replay(self, data, *, reject=False):
        path = self.executable.with_name("terrain.bin")
        path.write_bytes(data)
        result = subprocess.run([self.executable, path.name], cwd=path.parent,
                                env={}, capture_output=True, text=True, timeout=5)
        if reject:
            # A signal (negative status) is a crash, never a clean rejection.
            self.assertGreater(result.returncode, 0, result.stdout + result.stderr)
            self.assertTrue(result.stderr.strip())
            self.assertNotIn("PASS", result.stdout)
            return result.stderr.lower()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("PASS", result.stdout)

    def test_triangles_diagonal_and_clamps(self):
        # Four-meter cell. The two planes are x + 3z and 2x + 2z.
        x = math.nextafter(1.0, 2.0)
        self.replay(fixture([(3, 1, 6), (1, 3, 8), (2, 2, 8), (x, 0, x),
                             (-1, 2, 4), (100, -1, 3.996)]))

    def test_last_cell_row_stride(self):
        self.replay(fixture([(6, 5, 5.25)], n=2, heights=range(9)))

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


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as directory:
        TerrainReplay.executable = Path(directory).resolve() / "terrain-replay"
        shutil.copy(sys.argv.pop(1), TerrainReplay.executable)
        unittest.main()
