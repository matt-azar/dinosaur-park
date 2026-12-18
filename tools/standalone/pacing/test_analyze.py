"""Small deterministic checks for the timing and presentation joins."""
import csv
from pathlib import Path
import tempfile
import unittest

from analyze import load, rate, summary


class Pacing(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        (self.root / "log").write_text(
            "launch 100\nLOAD quality=Low speed=1 threads=1 warmup_s=2 seconds=10\n"
            "BENCH walk 941x1030 immediate frames=5 elapsed_ms=200 dropped_ticks=0\n"
        )
        (self.root / "gpu").write_text("")
        (self.root / "reads").write_text("")
        with (self.root / "frames.csv").open("w") as f:
            writer = csv.writer(f)
            writer.writerow(["route", "frame", "interval_ns", "advance_ns"])
            for i, ms in enumerate([10, 45, 30, 20, 50], 1):
                writer.writerow(["walk", i, ms * 1000000, 0])
        fields = ("id phase start end slot image cpu encode submit sleep map creates "
                  "waits bytes texels aux allocs before after at_submit")
        trace = ["mode wayland vsync 2 30", "clock 1", "fields " + fields, "idle 1 20 1"]
        for i in range(21, 26):
            start = (i - 20) * 25000000
            trace.append(f"frame {i} 2 {start} {start + 1} " + "0 " * (len(fields.split()) - 4))
        trace += ["idle 2 25 45000000", "present 20 1000000 16660002 1 7", "discard 22",
                  "present 21 50000000 16660002 4 7", "present 23 100000000 16660002 7 7",
                  "present 25 150000000 16660002 10 7"]
        (self.root / "trace").write_text("\n".join(trace))

    def test_pooled(self):
        [(settings, run)] = load(self.root)
        self.assertEqual(settings[-2:], ("2", "10"))
        self.assertEqual(settings[4:7], ("vsync", "2", "30"))
        s = summary([run, run])
        self.assertEqual((s["fps"], s["low1"], s["drain"]), (25, 20, 45))
        # Keep a discarded frame's gap. Do not cross missing feedback or a drain.
        self.assertEqual((s["gaps"], s["discarded"], s["missing"]), (2, 2, 2))
        self.assertEqual((s["lag"], s["late_pct"], s["shown_fps"]), (25, 100, 20))
        self.assertEqual(rate([[10, 2], [30, 17]]), .75)

    def test_wrong_phase(self):
        trace = self.root / "trace"
        trace.write_text(trace.read_text().replace("frame 24 2", "frame 24 3"))
        with self.assertRaisesRegex(ValueError, "mismatch"):
            list(load(self.root))


if __name__ == "__main__":
    unittest.main()
