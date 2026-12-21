"""Run python3 -B tools/standalone/art/test_meshopt.py without a C++ toolchain."""
from collections import Counter
import struct
import unittest
from unittest.mock import Mock

import meshopt


class MeshTest(unittest.TestCase):
    def setUp(self):
        self.lib = Mock()
        self.lib.meshopt_optimizeVertexCache.side_effect = self.swap
        self.lib.meshopt_analyzeVertexCache.side_effect = [
            meshopt.Statistics(cost) for cost in (6, 4, 4, 4)]
        self.part = dict(material=0, attributes=dict(POSITION=0), indices=1)
        self.meta = dict(meshes=[dict(primitives=[self.part])], materials=[{}],
                         accessors=[dict(count=4, bufferView=0),
                                    dict(type="SCALAR", count=6, componentType=5123, bufferView=1)],
                         bufferViews=[dict(byteLength=48), dict(byteOffset=48, byteLength=12)])
        self.data = memoryview(bytearray(48) + struct.pack("<6H", 0, 1, 2, 3, 2, 1))
        self.original = bytes(self.data)

    @staticmethod
    def swap(dst, src, count, vertices):
        dst[:] = src[3:] + src[:3]

    def test_preserve_vertices_and_winding(self):
        meshopt.reorder(self.lib, self.meta, self.data, Counter())
        self.assertEqual(self.data, self.original[:48] + struct.pack("<6H", 3, 2, 1, 0, 1, 2))

    def test_no_alpha_reorder_or_shared_index_edits(self):
        for mode in ("BLEND", "MASK"):
            self.meta["materials"][0]["alphaMode"] = mode
            meshopt.reorder(self.lib, self.meta, self.data, Counter())
        self.meta["materials"][0].clear()
        self.meta["meshes"][0]["primitives"].append(self.part)
        meshopt.reorder(self.lib, self.meta, self.data, Counter())
        self.lib.meshopt_optimizeVertexCache.assert_not_called()

    def test_reject_regression_in_larger_cache(self):
        self.lib.meshopt_analyzeVertexCache.side_effect = [
            meshopt.Statistics(cost) for cost in (6, 4, 4, 5)]
        meshopt.reorder(self.lib, self.meta, self.data, Counter())
        self.assertEqual(self.data, self.original)

    def test_detect_reversed_winding(self):
        def reverse(dst, src, count, vertices):
            dst[:] = src[::-1]
        self.lib.meshopt_optimizeVertexCache.side_effect = reverse
        with self.assertRaisesRegex(ValueError, "winding"):
            meshopt.reorder(self.lib, self.meta, self.data, Counter())
        self.assertEqual(self.data, self.original)


if __name__ == "__main__":
    unittest.main()
