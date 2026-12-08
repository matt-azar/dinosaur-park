# Park character assets

The 16 meshes use original full-body character references generated with Nano Banana 2.1. Each reference was passed separately to Hunyuan 3D 3.1 Pro (Normal, PBR enabled, 40,000 target faces). The file stem and the zero-based slot in `Person.TYPES` identify each character.

From the project root, rebuild an asset from its source GLB with Blender, Python (NumPy, SciPy and Pillow), and Godot. For instance:

```sh
blender -b --python-exit-code 1 -P tools/people/simplify.py -- /tmp/polo.glb /tmp/polo.npz
python tools/people/pack.py /tmp/polo.npz assets/people 0
godot --headless --import
godot --headless --script tools/people/pack.gd -- /tmp/polo.json
```

The Blender stage reduces geometry to the crowd budget and unwraps it. The Python stage transfers the source albedo into a 512-pixel atlas, lowers the arms from the reference pose, and binds the limbs using distances along the mesh surface. The native Godot mesh carries the joint data used for standing, walking and sitting. The skin mask transfers the selected complexion across the face, neck and exposed limbs. Its red channel stores coverage and its green channel preserves the source skin shading. Walking characters and seated occupants sample the same textures and palette.
