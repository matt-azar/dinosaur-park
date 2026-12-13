// A merged mesh of many buildings (BuildingDraw): each vertex carries the
// slot of the building it belongs to in CUSTOM0.x, and a building whose bit
// is set in `hidden` is not drawn (it is near the camera and drawn by its
// own node at full detail). All its vertices are moved to one point, so its
// triangles have no area: in the color, depth and shadow passes alike.
uniform int hidden[8];

bool far_hidden(float slot) {
	int s = int(slot + 0.5);
	return ((hidden[s >> 5] >> (s & 31)) & 1) != 0;
}
