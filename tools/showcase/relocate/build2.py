import sys, numpy as np
sys.path.insert(0,'/tmp/sc'); from compose import *
from PIL import Image, ImageDraw
def c2k(C):
    K=np.zeros((C.shape[0]+1,C.shape[1]+1),bool); K[:-1,:-1]|=C;K[1:,1:]|=C;K[1:,:-1]|=C;K[:-1,1:]|=C; return K
def compose(seed,dx,dz,CORE=2,BAND=28,iters=6000):
    H,L,B,S,R=load_old()
    M=built_mask(L,B,S); oc=ocean(cellavg(H))
    road=np.array([[ch in '=X' for ch in row] for row in L])
    out=np.zeros_like(road); out[0,:]=~road[0,:]; out[-1,:]=~road[-1,:]; out[:,0]=~road[:,0]; out[:,-1]=~road[:,-1]
    while True:
        P=np.pad(out,1); G=(P[1:-1,1:-1]|P[:-2,1:-1]|P[2:,1:-1]|P[1:-1,:-2]|P[1:-1,2:])&~road
        if (G==out).all(): break
        out=G
    inside=~out&~road
    fresh=(cellavg(H)<0)&~oc
    core=inside|dilate(M,CORE)|dilate(fresh,2)
    _,n,Hn,Tn,scn=grd.read(f'/tmp/sc/g/{seed}.grd')
    known=np.zeros((n+1,n+1),bool); D=np.zeros((n+1,n+1))
    ck=(c2k(core)&~c2k(oc))|c2k(dilate(M,1))   # core corners off the old ocean, and every built cell's
    ys,xs=np.nonzero(ck); Y=ys+dz; X=xs+dx
    ok=(Y<=n)&(X<=n); assert ok.all(), 'patch off map'
    known[Y,X]=True; D[Y,X]=H[ys,xs]-Hn[Y,X]
    dist=distance(known,BAND)
    U=(dist>0)&(dist<=BAND)
    # Laplace on U, boundary: known (D old-new) and outside (0)
    for it in range(iters):
        P=np.pad(D,1,mode='edge')
        avg=(P[:-2,1:-1]+P[2:,1:-1]+P[1:-1,:-2]+P[1:-1,2:])/4
        D[U]=avg[U]
    F=Hn+D
    W=np.where(known,1.0,np.where(U,0.5,0.0))
    return dict(inside=inside,H=H,L=L,B=B,S=S,R=R,M=M,F=F,W=W,D=D,U=U,known=known,Hn=Hn,Tn=Tn,scn=scn,n=n,dx=dx,dz=dz,seed=seed)
if __name__=='__main__':
    s,dx,dz=map(int,sys.argv[1].split(','))
    c=compose(s,dx,dz)
    F=c['F']
    g=np.maximum(np.abs(np.diff(F,axis=0))[:, :-1], np.abs(np.diff(F,axis=1))[:-1,:])
    gx=np.diff(F,axis=1)[:-1,:]; gz=np.diff(F,axis=0)[:,:-1]
    shade=np.clip(0.6+ (gx*0.5 - gz*0.5)/3,0,1)
    img=grd.color(F).astype(float)*shade[...,None]
    img[g>2.5]=(255,0,0)
    Image.fromarray(img.astype(np.uint8)[::-1]).resize((768,768),Image.NEAREST).save('/tmp/sc/slope.png')
    Uc=cellavg(c['U'].astype(float))>0
    print('band p95 max',np.percentile(g[Uc],95),g[Uc].max())
    np.save('/tmp/sc/F.npy',F)
