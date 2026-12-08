"""Blender background stage: weld and simplify a Hunyuan mesh, then unwrap the crowd LOD."""
import sys
from pathlib import Path

import bpy
import numpy as np

source, output = map(Path, sys.argv[sys.argv.index("--") + 1:])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(source))
objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
assert len(objects) == 1
obj = objects[0]
bpy.context.view_layer.objects.active = obj
obj.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def geometry(mesh):
    mesh.calc_loop_triangles()
    pos = np.array([v.co[:] for v in mesh.vertices])[:, [0, 2, 1]]
    pos[:, 2] *= -1
    normal = np.array([v.normal[:] for v in mesh.vertices])[:, [0, 2, 1]]
    normal[:, 2] *= -1
    index = np.array([t.vertices[:] for t in mesh.loop_triangles])
    uv = mesh.uv_layers.active.data
    tex = np.array([[uv[i].uv[:] for i in t.loops] for t in mesh.loop_triangles])
    tex[:, :, 1] = 1 - tex[:, :, 1]
    return pos, normal, index, tex


src, _, faces, uv = geometry(obj.data)
material = obj.data.materials[0]
bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
tex = bsdf.inputs["Base Color"].links[0].from_node.image
output.with_suffix(".image").write_bytes(tex.packed_file.data)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.remove_doubles(threshold=0.00001)
bpy.ops.object.mode_set(mode="OBJECT")
ratio = min(1, 1500 / len(faces))
for attempt in range(8):
    decimate = obj.modifiers.new("Crowd mesh", "DECIMATE")
    decimate.ratio = ratio
    bpy.ops.object.modifier_apply(modifier=decimate.name)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.mark_seam(clear=True)
    bpy.ops.uv.smart_project(angle_limit=1.30, island_margin=0.008, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    pos, normal, idx, atlas = geometry(obj.data)
    corners = np.column_stack((idx.ravel(), atlas.reshape(-1, 2).round(6)))
    vertices = len(np.unique(corners, axis=0))
    if vertices <= 1100:
        break
    ratio = min(.94, 1060 / vertices)
else:
    raise ValueError("Could not fit the person mesh within the crowd vertex budget")
np.savez(output, src=src, faces=faces, uv=uv, pos=pos, normal=normal, idx=idx, atlas=atlas)
