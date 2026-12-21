# Moves the Day 13 showcase (192 cells, seed 3) onto a generated island.
# 2026-12-20, item-193. Old inputs: git show <rev before item-193>:data/examples/showcase/* > /tmp/sc/old/
# Island: park ground-file 12 256 --save /tmp/sc/g/12.grd. Then: python3 emit.py

import sys, json, zlib, struct, numpy as np
sys.path.insert(0,'/tmp/sc'); from compose import *
import build2
SEED,DX,DZ=12,12,24
OUT='/home/user/dinosaur-park/data/examples/showcase/'
c=build2.compose(SEED,DX,DZ)
n=c['n']; F=c['F'].astype(np.float32); Hn=c['Hn'].astype(np.float32)
touched=c['known']|c['U']         # corners whose height changed
F[~touched]=Hn[~touched]          # exact stored heights where untouched
cellT=c2=None
tc=build2.c2k  # unused
anyc=(touched[:-1,:-1]|touched[1:,1:]|touched[1:,:-1]|touched[:-1,1:])
L=c['L']; Tn=c['Tn']
# known cells: all 4 corners known
kc=(c['known'][:-1,:-1]&c['known'][1:,1:]&c['known'][1:,:-1]&c['known'][:-1,1:])
rows=[]
for z in range(n):
    r=[]
    for x in range(n):
        ox,oz=x-DX,z-DZ
        inold=0<=ox<N0 and 0<=oz<N0
        ch=L[oz][ox] if inold else '.'
        if inold and ch not in '.tT': r.append(ch); continue
        if not anyc[z,x]: r.append(','); continue
        if inold and (kc[z,x] or c['inside'][oz,ox]): r.append(ch); continue
        t=Tn[z,x]; r.append('t' if t==1 else 'T' if t==2 else '.')
    rows.append(''.join(r))
# every non-tree old cell must be inside the known core
for z in range(N0):
    for x in range(N0):
        if L[z][x] not in '.tT': assert kc[z+DZ,x+DX], (x,z)
open(OUT+'layout.txt','w').write('\n'.join(rows)+'\n')
def f32(v): return np.format_float_positional(np.float32(v),unique=True,trim='-')
with open(OUT+'grades.csv','w') as f:
    for z in range(n+1): f.write(','.join(f32(v) for v in F[z])+'\n')
# buildings
B=c['B']
for l in B: l['x']+=DX; l['z']+=DZ
for l in B:
    w,d=foot(l)
    assert kc[l['z']:l['z']+d,l['x']:l['x']+w].all(), l
def dump_list(items):
    return '[\n'+',\n'.join('  '+json.dumps(i) for i in items)+'\n]\n'
open(OUT+'buildings.json','w').write(dump_list(B))
S=c['S']
for k in ('fences','gates','bridges','rocks'):
    for i in S[k]: i['x']+=DX; i['z']+=DZ
S['stops']=[[a+DX,b+DZ] for a,b in S['stops']]
parts=[]
for k in ('fences','gates','bridges','rocks','stops'):
    parts.append('  '+json.dumps(k)+': [\n'+',\n'.join('    '+json.dumps(i) for i in S[k])+'\n  ]')
open(OUT+'structures.json','w').write('{\n'+',\n'.join(parts)+'\n}\n')
R=c['R']
for a in R:
    a['x']=round(a['x']+2*DX,6); a['z']=round(a['z']+2*DZ,6); a['home']=[a['home'][0]+DX,a['home'][1]+DZ]
open(OUT+'residents.json','w').write(dump_list(R))
# stored ground: generator's own
b=open(f'/tmp/sc/g/{SEED}.grd','rb').read()
open(f'/home/user/dinosaur-park/data/islands/{SEED}-256.ground','wb').write(struct.pack('<I',len(b))+zlib.compress(b,9))
print('keep cells',sum(r.count(',') for r in rows),'touched corners',touched.sum())
