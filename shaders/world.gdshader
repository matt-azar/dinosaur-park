// The shared material for buildings, vehicles, fences, guests and staff:
// vertex colors shaded by a detail texture chosen per face (UV.x is the
// layer of Tex.surface: plain, wood, brick, shingle, metal, stone, stripe,
// glass, plaster, tile, concrete, thatch, leaf, and two sign atlases). The
// texture is laid on along the face's main axis, 2 m per tile, and bumps the
// surface when surface detail is on.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/world_surface.gdshaderinc"
