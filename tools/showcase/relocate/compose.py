import json, sys, numpy as np
sys.path.insert(0,'/tmp/sc'); import grd
D='/tmp/sc/old/'
N0=192
cat={b['id']:b for b in json.load(open('/home/user/dinosaur-park/data/source.json'))['buildings']}
def load_old():
    H=np.loadtxt(D+'grades.csv',delimiter=',')
    L=[l.rstrip('\n') for l in open(D+'layout.txt')]
    B=json.load(open(D+'buildings.json'))
    for l in B:
        if l['kind']=='billboard' and l['x']==166: l['x']=145
    S=json.load(open(D+'structures.json'))
    R=json.load(open(D+'residents.json'))
    return H,L,B,S,R
def foot(l):
    w,d=cat[l['kind']]['size']
    if l['turn']%2: w,d=d,w
    return w,d
def built_mask(L,B,S):
    M=np.zeros((N0,N0),bool)
    for z in range(N0):
        for x in range(N0):
            if L[z][x] not in '.tT': M[z,x]=True
    for l in B:
        w,d=foot(l); M[l['z']:l['z']+d,l['x']:l['x']+w]=True
    for f in S['fences']:
        if f['axis']=='x': M[max(f['z']-1,0):f['z']+1, f['x']:f['x']+f['length']]=True
        else: M[f['z']:f['z']+f['length'], max(f['x']-1,0):f['x']+1]=True
    for r in S['rocks']: M[r['z'],r['x']]=True
    for b in S['bridges']: M[b['z'],b['x']]=True
    return M
def dilate(M,r):
    M=M.copy()
    for _ in range(r):
        P=np.pad(M,1)
        M=P[1:-1,1:-1]|P[:-2,1:-1]|P[2:,1:-1]|P[1:-1,:-2]|P[1:-1,2:]|P[:-2,:-2]|P[2:,2:]|P[:-2,2:]|P[2:,:-2]
    return M
def ocean(Hc):
    wet=Hc<0; n=wet.shape[0]
    O=np.zeros_like(wet); O[0,:]=wet[0,:];O[-1,:]=wet[-1,:];O[:,0]=wet[:,0];O[:,-1]=wet[:,-1]
    while True:
        P=np.pad(O,1); G=(P[1:-1,1:-1]|P[:-2,1:-1]|P[2:,1:-1]|P[1:-1,:-2]|P[1:-1,2:])&wet
        if (G==O).all(): return O
        O=G
def cellavg(H): return (H[:-1,:-1]+H[1:,1:]+H[1:,:-1]+H[:-1,1:])/4
def distance(core, maxd):
    # chebyshev-ish distance by repeated dilation, capped
    d=np.full(core.shape, maxd+1.0); cur=core.copy(); d[cur]=0
    for k in range(1,maxd+1):
        cur=dilate(cur,1); d[cur & (d>maxd)]=k
    return d
