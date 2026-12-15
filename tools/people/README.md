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

## Guest face bake

After packing the guests, run `faces.gd` on a directory of all twelve original
`*_skin.png` files from `pack.py`. Keep those inputs separate because the bake
blends the edges of the strokes with the original skin shading. For the current
meshes the unpainted masks are available from the commit before the face bake.

```sh
mkdir -p .godot/face-source
git archive d6b17dd assets/people | tar -x -C .godot/face-source --wildcards 'assets/people/*_skin.png'
godot --headless --path . --script tools/people/faces.gd -- "$PWD/.godot/face-source/assets/people"
godot --headless --path . --import
```

`FACES` registers each pair of eyes in the unposed mesh facing +Z. Measure
again if the mesh changes. The baker interpolates rest positions at UV texel
centers so a stroke can cross several islands. Red remains skin coverage.
Green carries relative shade with the eye ivory removed. Inverse alpha adds
that ivory back in `person_surface.gdshaderinc` for both moving and seated
figures. Import guest masks losslessly with mipmaps to keep the narrow lids
and pupils intact. Leave staff masks opaque. Check `--demo --people` and
`--peopletest` after a bake.
