"""Draws a park's plan north-up from a --dumpmap file (2026-12-13).

    godot --headless --path . --fixed-fps 60 -- --makeshowcase --nodraw --survey=/tmp/s.png --dumpmap=/tmp/map.json
    uv run --with matplotlib --with numpy python -I tools/showcase/plan.py /tmp/map.json /tmp/plan.png [x0,x1,z0,z1] [scale]

Cells: x grows west, so the picture's x axis runs right to left and north is
up. Water blue, roads dark gray, paths cream, tracks brown, bridges purple,
bollards yellow, trees green dots (giants stars), basic fences black and high
fences red, gates cyan, dinosaurs orange. Buildings are boxes (staff buildings
gray) with a white line from the middle to the door cell. Prints the builder's
placement failures last.
"""
import json, sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
from matplotlib.colors import LinearSegmentedColormap, ListedColormap
d = json.load(open(sys.argv[1]))
n = d["n"]
A = lambda k: np.array(d[k]).reshape(n, n)
H, W, T, P, R, K, B, BO = A("h"), A("water"), A("tree"), A("path"), A("road"), A("track"), A("bridge"), A("bollard")
FH = A("fh"); FV = np.array(d["fv"]).reshape(n, n + 1)
x0, x1, z0, z1 = [int(v) for v in sys.argv[3].split(",")] if len(sys.argv) > 3 else (0, n, 0, n)
scale = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
fig, ax = plt.subplots(figsize=(13 * scale * (x1 - x0) / max(x1 - x0, z1 - z0), 13 * scale * (z1 - z0) / max(x1 - x0, z1 - z0)), dpi=90)
cm = LinearSegmentedColormap.from_list("l", ["#cfe3a6", "#a8c985", "#b7a27c", "#f0f0f0"])
ext = (-0.5, n - 0.5, -0.5, n - 0.5)
ax.imshow(np.ma.masked_where(W == 1, H), origin="lower", cmap=cm, vmin=0, vmax=45, extent=ext)
def layer(M, color, alpha=1.0):
    ax.imshow(np.where(M, 1.0, np.nan), origin="lower", cmap=ListedColormap([color]), extent=ext, alpha=alpha, interpolation="nearest")
layer(W == 1, "#5f9fd6")
layer(R > 0, "#3d3d40")
layer(P > 0, "#efe4c8")
layer(K > 0, "#9a6a3a")
layer(B > 0, "#b07ad0")
layer(BO > 0, "#ffd400")
ty, tx = np.nonzero(T == 1); ax.scatter(tx, ty, s=6 * scale, c="#1f5a22", marker="o", linewidths=0)
ty, tx = np.nonzero(T > 1); ax.scatter(tx, ty, s=40 * scale, c="#0b3a0e", marker="*", linewidths=0)
COL = {"shop": "#d0603a"}
for (t, ox, oz, sx, sz, rot, fx, fz) in d["buildings"]:
    ax.add_patch(Rectangle((ox - 0.5, oz - 0.5), sx, sz, fc="#7a7a9a" if t in ("park_hq","staff_lodge","fossil_lab","hatchery","rd_workshop","ranger_station","maintenance","bus_depot","helipad","cleaning_hut","security_post","landscaping_shed") else "#c8553d", ec="k", lw=0.5, alpha=0.9))
    # door: a small mark at the middle of the front edge
    cx, cz = ox + sx / 2 - 0.5, oz + sz / 2 - 0.5
    mx, mz = (fx + cx) / 2, (fz + cz) / 2
    ax.plot([cx, fx], [cz, fz], color="white", lw=0.8)
    if (sx * sz >= 4 or scale > 1.5) and x0 <= ox < x1 and z0 <= oz < z1:
        ax.text(cx, cz, t.replace("_", " ")[:10], fontsize=4.5 * scale, ha="center", va="center", color="white")
for z in range(n):
    for x in range(n):
        if FH[z][x]:
            ax.plot([x - 0.5, x + 0.5], [z - 0.5, z - 0.5], color="#b01010" if FH[z][x] == 2 else "#111", lw=1.3)
    for x in range(n + 1):
        if FV[z][x]:
            ax.plot([x - 0.5, x - 0.5], [z - 0.5, z + 0.5], color="#b01010" if FV[z][x] == 2 else "#111", lw=1.3)
for (gx, gz, gd) in d.get("gates", []):
    if gd == 0: ax.plot([gx - 0.5, gx + 0.5], [gz - 0.5, gz - 0.5], color="#00e0ff", lw=3)
    else: ax.plot([gx - 0.5, gx - 0.5], [gz - 0.5, gz + 0.5], color="#00e0ff", lw=3)
for (sp, x, z) in d["dinos"]:
    ax.plot(x, z, marker="o", ms=4 * scale, mfc="#ff7a00", mec="k", mew=0.4)
ax.set_xlim(x1 - 0.5, x0 - 0.5); ax.set_ylim(z0 - 0.5, z1 - 0.5)
ax.set_xticks(range(x0, x1 + 1, 8)); ax.set_yticks(range(z0, z1 + 1, 8)); ax.tick_params(labelsize=6)
ax.grid(True, lw=0.2, alpha=0.3)
plt.savefig(sys.argv[2], bbox_inches="tight")
print("fails:", d["fails"])
