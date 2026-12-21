"""Index-only simplification preserves coincident positions on UV island borders."""

import ctypes as ct
import ctypes.util
import os

import numpy as np


def simplify(positions, normals, uv, indices, target, preserve_parts=False, *, max_error=None, rig=None, prune_small=False, skin=None, reached=None):
    """`reached`, a list, receives the error the simplifier reached."""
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
    if rig is not None:
        # Person UV2 encodes the weighted limb ID and bend height. Include
        # both in the error metric so the reduced mesh can use the same gait.
        attributes = np.ascontiguousarray(np.column_stack((attributes, rig)), dtype=np.float32)
        weights = np.append(weights, np.array([0.4, 0.2], np.float32))
    if skin is not None:
        # Compare the weight on each bone, independent of the four slots
        # that happen to hold the largest influences on each vertex.
        if rig is not None or skin.shape[1] + 5 > 32 or max_error is None:
            raise ValueError("Expected at most 27 skin joints and an error budget")
        attributes = np.ascontiguousarray(np.column_stack((attributes, skin)), dtype=np.float32)
        weights = np.array([0.025] * 3 + [0.12] * (2 + skin.shape[1]), np.float32)
    out = np.empty_like(indices)
    error = ct.c_float(0)
    # meshopt_SimplifyErrorAbsolute, Prune and Permissive respectively.
    absolute, prune, permissive = 1 << 2, 1 << 3, 1 << 5
    options = 0 if preserve_parts else prune | permissive
    if max_error is not None:
        # The smallest rigid tier can drop disconnected pieces within
        # the same error budget. Keep every limb of animated models.
        options |= absolute
        if not prune_small:
            options &= ~prune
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
        1 if max_error is None else max_error,
        options,
        ct.byref(error),
    )
    if reached is not None:
        reached.append(error.value)
    if count == 0 and prune_small:
        # Always retain at least one complete surface per material.
        return indices.reshape(-1, 3)
    if count < 3:
        raise ValueError("Mesh simplification removed every triangle")
    if skin is not None:
        # Opaque triangles. Improve locality for the joint palette and
        # transformed vertex cache in both color and shadow passes.
        reorder = lib.meshopt_optimizeVertexCache
        reorder.argtypes = [ptr, ptr, size, size]
        reorder.restype = None
        reorder(out.ctypes.data, out.ctypes.data, count, len(pos))
    return out[:count].reshape(-1, 3)
