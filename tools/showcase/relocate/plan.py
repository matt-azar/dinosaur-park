import sys, json, numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0,'/tmp/sc'); import grd
cat={b['id']:b for b in json.load(open('/home/user/dinosaur-park/data/source.json'))['buildings']}
STAFF={'park_hq','fossil_lab','hatchery','rd_workshop','staff_lodge','ranger_station','maintenance','bus_depot','helipad','cleaning_hut','landscaping','security_post','garage'}
def render(d, n, ground, out, title, scale=4):
    H=np.loadtxt(d+'/grades.csv',delimiter=','); L=[l.rstrip('\n') for l in open(d+'/layout.txt')]
    B=json.load(open(d+'/buildings.json')); S=json.load(open(d+'/structures.json'))
    T=None
    if ground: _,_,_,T,_=grd.read(ground)
    hc=(H[:-1,:-1]+H[1:,1:]+H[1:,:-1]+H[:-1,1:])/4
    gx=np.diff(H,axis=1)[:-1,:]; gz=np.diff(H,axis=0)[:,:-1]
    shade=np.clip(0.75+(gx-gz)*0.12,0.45,1.15)
    t=np.clip(hc/55,0,1)
    img=np.zeros((n,n,3)); img[...,0]=165+60*t; img[...,1]=195-35*t; img[...,2]=115+95*t
    img*=shade[...,None]
    img[hc<0]=(70,120,195)
    for z in range(n):
        for x in range(n):
            ch=L[z][x]
            if ch==',': ch='t' if T is not None and T[z,x] in (1,2) else '.'
            col={'t':(45,115,45),'T':(15,80,15),'#':(240,230,190),'!':(250,220,0),'=':(75,75,75),'X':(150,150,120),'+':(150,100,60),'*':(150,100,60)}.get(ch)
            if col and not (ch in 'tT' and hc[z,x]<0): img[z,x]=col
    img=np.clip(img,0,255).astype(np.uint8)
    im=Image.fromarray(img).resize((n*scale,n*scale),Image.NEAREST)
    dr=ImageDraw.Draw(im)
    for l in B:
        w,dd=cat[l['kind']]['size']
        if l['turn']%2: w,dd=dd,w
        x,z=l['x'],l['z']
        dr.rectangle([x*scale,z*scale,(x+w)*scale-1,(z+dd)*scale-1],fill=(130,130,140) if l['kind'] in STAFF else (200,50,45),outline=(0,0,0))
    for f in S['fences']:
        c=(200,0,0) if f['high'] else (0,0,0)
        if f['axis']=='x': dr.line([f['x']*scale,f['z']*scale,(f['x']+f['length'])*scale,f['z']*scale],fill=c,width=2)
        else: dr.line([f['x']*scale,f['z']*scale,f['x']*scale,(f['z']+f['length'])*scale],fill=c,width=2)
    im=im.transpose(Image.FLIP_TOP_BOTTOM)
    ImageDraw.Draw(im).text((8,8),title,fill=(255,255,255))
    im.save(out); return im
if __name__=='__main__':
    import subprocess, os, tempfile
    old=tempfile.mkdtemp()
    for f in ['grades.csv','layout.txt','buildings.json','structures.json']:
        open(old+'/'+f,'w').write(subprocess.run(['git','-C','/home/user/dinosaur-park','show','HEAD:data/examples/showcase/'+f],capture_output=True,text=True).stdout)
    a=render(old,192,None,'/tmp/sc/plan_old.png','Before: 192 cells, seed 3',4)
    b=render('/home/user/dinosaur-park/data/examples/showcase',256,'/tmp/sc/g/12.grd','/tmp/sc/plan_new.png','After: 256 cells, seed 12',4)
    W=Image.new('RGB',(a.width+b.width+20,b.height),(255,255,255)); W.paste(a,(0,b.height-a.height)); W.paste(b,(a.width+20,0)); W.save('/tmp/sc/plan_before_after.png')
