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

Codex@mjapc, 2026-12-15. After import, make a proof in a new directory.
With a second argument the baker leaves the installed masks alone and
writes twelve masks and twelve front portraits to that directory.

```sh
stage=$(mktemp -d "$PWD/.godot/faces.XXXXXX") || exit 1
git archive d6b17dd assets/people | tar -x -C "$stage" --wildcards 'assets/people/*_skin.png'
src="$stage/assets/people"
godot --headless --path . --script tools/people/faces.gd -- "$src" "$stage/proof"
```

Inspect `*_front.png` for seams through the brows, eyes and mouth. Cyan
crosshairs mark the authored pupils. The projection shows the frontmost
surface at one pixel per millimeter, with a fixed complexion, raw albedo
and nearest texel sampling to expose stretched pixels. In play the
shader applies lighting, texture filtering and the guest's palette.

To install the masks, omit the proof directory.

```sh
godot --headless --path . --script tools/people/faces.gd -- "$src"
godot --headless --path . --import
```

The baker checks the SHA-256 of every original mask and installed mesh
against `tools/people/faces.sha256` before writing. For a deliberate change,
remeasure the landmarks, replace just that pair of lines using `sha256sum`
from the respective directories (bare filenames), and record where to
recover the new original. Keep the current originals outside the installed
directory, even right after packing. Run `tools/people/test_faces.sh`
with full git history after import. It compares two proof runs and a
temporary installation to the shipped masks and checks rejected inputs.

`FACES` registers each pair of eyes in the unposed mesh facing +Z. Measure
again if the mesh changes. The baker interpolates rest positions at UV texel
centers so a stroke can cross several islands. Red remains skin coverage.
Green carries relative shade with the eye ivory removed. Inverse alpha adds
that ivory back in `person_surface.gdshaderinc` for both moving and seated
figures. Import guest masks losslessly with mipmaps to keep the narrow lids
and pupils intact. Leave staff masks opaque. Check `--demo --people` and
`--peopletest` after a bake.
