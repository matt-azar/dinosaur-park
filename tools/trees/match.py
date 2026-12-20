import os, sys, numpy as np
from PIL import Image
WORK = os.environ.get('TREES_WORK', '/tmp/trees')
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'textures')
ref = np.asarray(Image.open('/home/user/dinosaur-park/assets/standalone/environment/broadleaf_b.png').convert('RGBA')).astype(float) if False else None
old = []
for n in ['conifer_a', 'broadleaf_a', 'broadleaf_b', 'cycad_a']:
    a = np.asarray(Image.open(f'{WORK}/orig/{n}.png' if n in ('conifer_a','broadleaf_a') else f'assets/standalone/environment/{n}.png').convert('RGBA')).astype(float)
    m = (a[..., 3] > 200) & (a[..., 1] > a[..., 0]); old.append(a[m][:, :3])
old = np.concatenate(old); om, osd = old.mean(0), old.std(0); print('old mean', om.round(), 'std', osd.round())
for n in sys.argv[1:]:
    im = np.asarray(Image.open(f'{WORK}/{n}_card.png').convert('RGBA')).astype(float)
    m = im[..., 3] > 128; px = im[m][:, :3]; mm, sd = px.mean(0), px.std(0); print(n, 'mean', mm.round(), 'std', sd.round())
    # match mean per channel, keep a bit more contrast than the old flat atlas
    im[..., :3] = (im[..., :3] - mm) * np.clip(osd / sd, 0.8, 1.3) * 1.1 + om * 1.08
    Image.fromarray(im.clip(0, 255).astype(np.uint8)).save(f'{WORK}/{n}_card.png')
