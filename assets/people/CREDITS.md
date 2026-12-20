# Credits for assets/people

- `owner.glb` and `owner_0.jpg`, `owner_1.png`, `owner_2.jpg`: the owner's model in a nature reserve. The mesh and its pictures were generated for this game with fal (Nano Banana reference, Hunyuan 3D mesh) and reduced and bound by `tools/people/owner.py`.
- Its skeleton, skin weights and most of its clips come from Quaternius's Universal Animation Library and Universal Animation Library 2 (Standard), CC0 1.0 (public domain): https://quaternius.com. The prone, crawl and rifle clips were made on that skeleton by `tools/people/owner.py`.
- The crowd figures (`*.res`, `*.jpg`, `*_skin.png`) are this project's own (see `tools/people/`).
- `assets/standalone/people/rigged_0.*` and `rigged_13.*`: a guest and a ranger near the camera, generated for this game with fal (Nano Banana reference, Hunyuan 3D mesh, prompts `crowd_polo` and `crowd_ranger` in `tools/environment/prompts.json`), reduced, painted and bound to the owner's Quaternius skeleton and clips (CC0 1.0) by `tools/people/crowd.py`.
