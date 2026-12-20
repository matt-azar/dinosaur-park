import os, sys,numpy as np
from PIL import Image
WORK = os.environ.get('TREES_WORK', '/tmp/trees')
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'textures')
from scipy.ndimage import distance_transform_edt, binary_opening
for n in sys.argv[1:]:
    a=np.asarray(Image.open(f'{SRC}/{n}.jpg').convert('RGB')).astype(float)
    r,g,b=a.transpose(2,0,1)
    # magenta-ness: how much min(r,b) exceeds g
    m=np.clip((np.minimum(r,b)-g-40)/80,0,1)
    alpha=1-m
    solid=alpha>0.95
    idx=distance_transform_edt(~solid,return_distances=False,return_indices=True)
    rgb=a[idx[0],idx[1]]  # bleed interior colors outward (despill)
    out=np.dstack([rgb,alpha*255]).astype(np.uint8)
    im=Image.fromarray(out,'RGBA')
    bb=im.getchannel('A').point(lambda v:255 if v>128 else 0).getbbox(); print(n,bb)
    im.resize((512,512),Image.LANCZOS).save(f'{WORK}/{n}_card.png')
