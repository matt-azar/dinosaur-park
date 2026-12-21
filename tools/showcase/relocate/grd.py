import struct, numpy as np
def read(path):
    b=open(path,'rb').read()
    assert b[:4]==b'GRD1'
    seed,size=struct.unpack_from('<QI',b,4); o=16
    n=size
    H=np.frombuffer(b,'<f4',(n+1)*(n+1),o).reshape(n+1,n+1).copy(); o+=4*(n+1)**2
    T=np.frombuffer(b,'u1',n*n,o).reshape(n,n).copy(); o+=n*n
    return seed,n,H,T,b[o:]
def color(H,T=None):
    hc=(H[:-1,:-1]+H[1:,1:]+H[1:,:-1]+H[:-1,1:])/4
    n=hc.shape[0]
    img=np.zeros((n,n,3),np.uint8)
    t=np.clip(hc/55,0,1)
    img[...,0]=170+70*t; img[...,1]=200-40*t; img[...,2]=120+100*t
    img[hc<0]=(60,110,190)
    if T is not None: img[(T>0)&(hc>=0)]=(40,120,40)
    return img
