"""Transfer source colour to a new atlas and bind a crowd LOD to the shared gait.

Run simplify.py with Blender first, then this script with Python, numpy, scipy
and Pillow. The last stage (pack.gd) writes Godot's native ArrayMesh resources.
"""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

from skin_mask import bake as bake_skin_mask
from scipy.ndimage import distance_transform_edt
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, dijkstra


def bake_albedo(data, source, size=512):
    # Rasterize the new UVs, then project each texel onto the dense source.
    points = np.zeros((size, size, 3))
    valid = np.zeros((size, size), bool)
    for uv, tri in zip(data['atlas'] * size, data['pos'][data['idx']]):
        lo = np.maximum(np.floor(uv.min(0)).astype(int), 0)
        hi = np.minimum(np.ceil(uv.max(0)).astype(int), size)
        y, x = np.mgrid[lo[1]:hi[1], lo[0]:hi[0]]
        mat = (uv[1:] - uv[0]).T
        if abs(np.linalg.det(mat)) < 1e-8:
            continue
        a, b = (np.stack((x + .5, y + .5), -1) - uv[0]).dot(np.linalg.inv(mat).T).T
        a, b = a.T, b.T
        inside = (a >= 0) & (b >= 0) & (a+b <= 1)
        yy, xx = y[inside], x[inside]
        points[yy, xx] = tri[0] + a[inside,None]*(tri[1]-tri[0]) + b[inside,None]*(tri[2]-tri[0])
        valid[yy, xx] = True
    tris = data['src'][data['faces']]
    tree = cKDTree(tris.mean(1))
    albedo = np.zeros((size, size, 3), np.uint8)
    y, x = np.where(valid)
    for start in range(0, len(y), 4096):
        yy, xx = y[start:start+4096], x[start:start+4096]
        pts = points[yy, xx]
        _, ids = tree.query(pts, k=8)
        t = tris[ids]
        e, f, p = t[:,:,1]-t[:,:,0], t[:,:,2]-t[:,:,0], pts[:,None]-t[:,:,0]
        dot = lambda a,b: (a*b).sum(-1)
        ee, ff, ef = dot(e,e), dot(f,f), dot(e,f)
        pe, pf = dot(p,e), dot(p,f)
        det = np.maximum(ee*ff - ef*ef, 1e-18)
        a, b = (ff*pe-ef*pf)/det, (ee*pf-ef*pe)/det
        w = np.maximum(np.stack([1-a-b,a,b], -1), 0)
        w /= w.sum(-1, keepdims=True)
        error = ((t*w[...,None]).sum(2)-pts[:,None])**2
        nearest = error.sum(-1).argmin(1)
        row = np.arange(len(pts))
        uv = (data['uv'][ids[row,nearest]] * w[row,nearest,:,None]).sum(1) % 1
        h, width = source.shape[:2]
        albedo[yy,xx] = source[(uv[:,1]*h).astype(int), (uv[:,0]*width).astype(int)]
    # Extend island colours into padding before mip generation.
    ny, nx = distance_transform_edt(~valid, return_distances=False, return_indices=True)
    return albedo[ny, nx]


def smooth(low, high, x):
    t = np.clip((x-low)/(high-low), 0, 1)
    return t*t*(3-2*t)


def pack(source, dest, slot):
    data = np.load(source)
    albedo = bake_albedo(data, np.array(Image.open(source.with_suffix('.image')).convert('RGB')))
    Image.fromarray(albedo).save(dest / (source.stem+'.jpg'), quality=91)
    # Split only UV seams. Godot expects clockwise front faces.
    corners = np.column_stack((data['idx'].ravel(), data['atlas'].reshape(-1,2).round(6)))
    corners, idx = np.unique(corners, axis=0, return_inverse=True)
    v = corners[:,0].astype(int)
    uv = corners[:,1:]
    pos, n = data['pos'][v].copy(), data['normal'][v].copy()
    dense = data['src'].copy()
    h = 1.66 if slot in (8,9) else (1.70 if slot in (4,5,6,7,11,15) else 1.75)
    origin = (dense.max(0)+dense.min(0))/2
    origin[1] = dense[:,1].min()
    scale = h/np.ptp(dense[:,1])
    pos, dense = (pos-origin)*scale, (dense-origin)*scale
    # Feet project farther in front of the ankle than behind it.
    ankle = dense[(dense[:,1]>h*.08)&(dense[:,1]<h*.12),2]
    feet = dense[dense[:,1]<h*.055,2]
    forward = np.median(feet) - np.median(ankle)
    if forward < 0:
        pos[:,[0,2]] *= -1
        dense[:,[0,2]] *= -1
        n[:,[0,2]] *= -1
    x, y, z = pos.T.copy()
    hip, knee = h*(.48 if slot in (8,9) else .51), h*.27
    shoulder, neck = h*(.75 if slot in (8,9) else .80), h*(.80 if slot in (8,9) else .849)
    # On a slice below the armpits, each hand is disconnected from the trunk.
    # Propagate these labels by distance along the surface, so even close hands,
    # bags and trouser legs keep their own joints.
    coords, welded = np.unique(dense.round(5), axis=0, return_inverse=True)
    tri = welded[data['faces']]
    edges = np.vstack((tri[:,[0,1]], tri[:,[1,2]], tri[:,[0,2]]))
    edges = np.unique(np.sort(edges,axis=1),axis=0)
    lengths = np.linalg.norm(coords[edges[:,0]] - coords[edges[:,1]],axis=1)
    graph = coo_matrix((lengths, edges.T),shape=(len(coords),)*2).tocsr()
    pick = cKDTree(coords).query(pos)[1]
    below = np.flatnonzero(coords[:,1] < .61*h)
    _, labels = connected_components(graph[below][:,below], directed=False)
    trunk = np.bincount(labels).argmax()
    trunk_seeds = below[labels==trunk]
    arm_seeds = below[labels!=trunk]
    assert len(arm_seeds) > 100
    def distance(seeds):
        return dijkstra(graph,directed=False,indices=seeds,min_only=True)[pick]
    arm = smooth(-.02*h,.04*h,distance(trunk_seeds)-distance(arm_seeds))
    arm *= 1-smooth(shoulder-.032*h,shoulder+.025*h,y)

    feet = np.flatnonzero(coords[:,1]<.16*h)
    left, right = (distance(feet[coords[feet,0]*sign>0]) for sign in (-1,1))
    split = (left-right)/h
    limb = np.zeros(len(v),int)
    weight = np.zeros(len(v))
    leg = (y<hip+.05*h)&(arm<.5)
    limb[leg] = np.where(split[leg]<0,1,2)
    weight[leg] = (1-smooth(hip-.045*h,hip+.05*h,y[leg])) * smooth(0,.14,abs(split[leg]))
    hand = arm>.015
    limb[hand] = np.where(x[hand]<0,3,4)
    weight[hand] = arm[hand]
    head = (y>neck-.025*h)&(arm<.015)
    limb[head] = 5
    weight[head] = smooth(neck-.025*h,neck+.022*h,y[head])
    pivot = np.select([leg,hand,head],[hip,shoulder,neck])
    bend = np.where(hand,shoulder-.16*h,knee)
    # Relax the reference A pose, retaining enough clearance for arm swing.
    side = np.sign(x)
    shoulder_x = .103*h
    wrist = hand & (weight>.8) & (y<shoulder-.19*h)
    angle = np.clip(np.median(np.arctan2(abs(x[wrist])-shoulder_x,shoulder-y[wrist])) if wrist.any() else 0,0,.72)
    rot = -side*np.maximum(angle-.09,0)*arm
    c,s = np.cos(rot),np.sin(rot)
    dx,dy=x-side*shoulder_x,y-shoulder
    pos[:,0],pos[:,1]=side*shoulder_x+c*dx-s*dy,shoulder+s*dx+c*dy
    nx,ny=n[:,0].copy(),n[:,1].copy()
    n[:,0],n[:,1]=c*nx-s*ny,s*nx+c*ny
    texel = np.minimum((uv*albedo.shape[0]).astype(int), albedo.shape[0]-1)
    rgb = albedo[texel[:,1],texel[:,0]].astype(float)/255
    # Masks blend the saved look into the generated cloth and skin detail.
    skin_tone = (rgb[:,0]>rgb[:,1]*1.07)&(rgb[:,1]>rgb[:,2]*1.07)
    skin = skin_tone * ((head & (y<h*.954)) | (hand & (y<bend+.03*h)) | (leg & (y<knee+.06*h)))
    # The sign of the bend channel is free on head vertices. Mark exposed hair
    # there, sparing the crown of any character wearing a hat.
    cap = slot in (1,3,4,5,8,10,12,13,14,15)
    hair = head & ~skin.astype(bool) & (y>neck+.035*h) & (rgb.mean(1)<.73)
    if cap:
        hair &= (y < .942*h) & (z < .005*h)
    else:
        hair &= (y > .95*h) | (z < .005*h)
    bend = np.where(hair, -bend, bend)
    shirt = (1-smooth(neck-.06*h,neck,y))*smooth(hip-.02*h,hip+.07*h,y)*(1-skin)
    pants = smooth(.09*h,.18*h,y)*(1-smooth(hip-.02*h,hip+.07*h,y))*(1-skin)*(1-arm)
    masks = np.column_stack((shirt*(slot<12),pants*(slot<12),skin,pivot/2))
    bake_skin_mask(dest / (source.stem + '_skin.png'), albedo, pos, uv, idx, limb, slot)
    records=np.column_stack((pos,n,uv,limb+weight*.25,bend,masks,rgb))
    output={'vertices':records.round(6).tolist(),'indices':idx.reshape(-1,3)[:,::-1].ravel().tolist()}
    source.with_suffix('.json').write_text(json.dumps(output,separators=(',',':')))
    print(source.stem,len(v),len(idx)//3,'forward',round(forward,3),'relax',round(angle,2))
    assert len(v)<=1100 and len(idx)//3<=1600


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mesh',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('slot',type=int)
    args=parser.parse_args()
    pack(args.mesh,args.output,args.slot)
