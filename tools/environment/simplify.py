"""Index-only simplification preserves coincident positions on UV island borders."""

import ctypes as ct
import ctypes.util
import os

import numpy as np


def simplify(positions, normals, uv, indices, target, preserve_parts=False):
    lib = ct.CDLL(
        os.environ.get("MESHOPT_LIBRARY")
        or ctypes.util.find_library("meshoptimizer")
        or "libmeshoptimizer.so"
    )
    fn = lib.meshopt_simplifyWithAttributes
    ptr, size = ct.c_void_p, ct.c_size_t
    fn.argtypes = [
        ptr,
        ptr,
        size,
        ptr,
        size,
        size,
        ptr,
        size,
        ptr,
        size,
        ptr,
        size,
        ct.c_float,
        ct.c_uint,
        ptr,
    ]
    fn.restype = size
    indices = np.ascontiguousarray(indices.ravel(), dtype=np.uint32)
    pos = np.ascontiguousarray(positions, dtype=np.float32)
    attributes = np.ascontiguousarray(np.column_stack((normals, uv)), dtype=np.float32)
    weights = np.array([0.04, 0.04, 0.04, 1, 1], np.float32)
    out = np.empty_like(indices)
    options = 0 if preserve_parts else (1 << 3) | (1 << 5)
    count = fn(
        out.ctypes.data,
        indices.ctypes.data,
        len(indices),
        pos.ctypes.data,
        len(pos),
        pos.strides[0],
        attributes.ctypes.data,
        attributes.strides[0],
        weights.ctypes.data,
        len(weights),
        None,
        min(3 * target, len(indices)),
        1,
        options,
        None,
    )
    if count < 3:
        raise ValueError("Mesh simplification removed every triangle")
    return out[:count].reshape(-1, 3)
