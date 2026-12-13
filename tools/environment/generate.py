"""Generate a park model with fal: a reference picture, then a mesh from it.

    python tools/environment/generate.py STAGE ref NAME...    (Nano Banana 2, about $0.08 each)
    python tools/environment/generate.py STAGE mesh NAME...   (Hunyuan 3D 3.1 Pro, about $0.38 each)

Subjects are in prompts.json beside this file; STYLE is the park's art direction.
Look at STAGE/refs/NAME.jpg before paying for the mesh. The requests carry no
key: the session's network adds the Authorization header ("Key ...") for
queue.fal.run, or set FAL_KEY.
"""
import json, os, sys, time, urllib.request, concurrent.futures as cf, pathlib
# The stage folder (the first argument). Set in __main__ so model.py can import the wording and sets.
SRC = pathlib.Path(sys.argv[1]) if __name__ == '__main__' else None
STYLE = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground plane beyond the object's own base, no people, no animals, no lettering or readable text, no cast shadow. "
 "Art style: a tropical island dinosaur safari park built like a 1990s expedition outpost, well kept and in daily use: freshly painted, clean and in good repair, nothing broken, rusted, stained or overgrown; stylized realism with "
 "hand-painted textures like an early-2000s console game; palette of cream plaster, pale limestone footings, dark stained timber posts and beams, "
 "sage-green corrugated metal roofs in good condition, small brass and dark green enamel details; chunky readable shapes, "
 "soft even overcast lighting.")
# Models made from a 4K reference ($0.16; Matt, 2026-12-09, the Resort Hotel at the most
# detail). Do not raise the mesh's face_count: at 1,500,000 (+$0.15) the texture came back
# as thousands of tiny islands, lost its colors (pool water, palms) and broke up when
# reduced to game size. The default mesh with a 2048 px picture (prepare.py DETAIL) is sharper.
DETAIL = {'resort'}
# Livestock (goat, pig): one animal standing square, so the game can swing its legs
# (shaders/livestock.gdshader turns everything below the belly about the hips).
ANIMAL = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera at the animal's own eye level, the whole animal in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground, no grass, no people, no other animals, no collar, no lettering, no cast shadow. "
 "The animal stands still and square in a neutral pose: all four legs straight, vertical and clearly apart from each other, "
 "head level and looking straight ahead, mouth closed, tail down. "
 "Art style: stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes, "
 "healthy and clean, soft even overcast lighting.")
ANIMALS = {'goat', 'pig'}
# The vulture: soaring, wings flat and wide, so the game can flap them by distance from the body
# (shaders/vulture.gdshader).
BIRD = ("Single isolated 3D game asset reference render of {subject}. Seen from above and slightly from the front-left, "
 "the whole bird in frame with margin, centered, on a plain flat light-gray studio background, no ground, no sky, no other animals, no lettering, no cast shadow. "
 "The bird is gliding: both wings fully spread out flat and level to the sides, perfectly symmetrical, wing tips with separated finger feathers, "
 "neck stretched forward, legs tucked against the body, tail fanned straight back. "
 "Art style: stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes, soft even overcast lighting.")
BIRDS = {'vulture', 'quetzalcoatlus_flight'}  # the pterosaur in flight (2026-12-11)
# Dinosaurs for tools/rigging/rig.py (Deinosuchus, Ankylosaurus): the whole animal standing
# square with its legs under it and its tail straight out, so the rig can find the joints
# and swing the legs. The mesh is asked for with its normal and roughness pictures.
DINO = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera a little above the animal's back, the whole animal from snout to tail tip in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground, no plants, no water, no people, no other animals, no lettering, no cast shadow. "
 "The animal stands still and square in a neutral pose: body perfectly straight from snout to tail tip, all four legs clearly apart from each other "
 "and from the body, feet flat, head level and looking straight ahead, mouth closed, tail held straight out behind and clear of the ground. "
 "Art style: a scientifically careful life reconstruction, stylized realism with hand-painted scaly hide like an early-2000s console game, "
 "chunky readable shapes, matte dry skin, soft even overcast lighting.")
DINOS = {'deinosuchus', 'ankylosaurus', 'thescelosaurus', 'quetzalcoatlus'}
# Bipeds (Thescelosaurus, 2026-12-11): the DINO wording asks for four legs.
BIPED = DINO.replace("all four legs clearly apart from each other and from the body, feet flat",
 "both hind legs straight under the hips, clearly apart from each other, feet flat, small arms held clear of the body")
BIPEDS = {'thescelosaurus'}
# The giant trees (Matt, 2026-12-10: trees only the Brachiosaurus can reach): seen from the
# side, the whole height in frame, a clean silhouette for foliage.py to slice into layers.
TREE = ("Single isolated 3D game asset reference render of {subject}. Seen straight from the side with the camera at half the tree's height, "
 "the whole tree from the base of the trunk to the very top in frame with margin, centered, perfectly upright, on a plain flat light-gray studio "
 "background, no ground, no grass, no rocks, no other plants, no people, no animals, no lettering, no cast shadow. "
 "Art style: stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes with a clean silhouette, "
 "dense opaque clumps of foliage, healthy, soft even overcast lighting.")
TREES = {'giant_a', 'giant_b'}
# Hand-held props (the rifle, Matt, 2026-12-11): seen straight from the side, lying level, so
# the fitter can lay the barrel along +Z.
PROP = ("Single isolated 3D game asset reference render of {subject}. Seen straight from the right side, perfectly level and horizontal, "
 "the muzzle pointing to the right, the whole object in frame with margin, centered, on a plain flat light-gray studio background, "
 "no ground, no stand, no hands, no people, no lettering or readable text, no cast shadow. "
 "Art style: stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes, clean and well kept, "
 "soft even overcast lighting.")
# The owner in a nature reserve (Matt, 2026-12-11: a rigged, animated model): front on, in the
# T pose of the animation library's mannequin (tools/people/owner.py binds him to its skeleton).
HUMAN = ("Single isolated 3D game character reference render of {subject}. Seen straight from the front, camera at chest height, "
 "full body from head to boots in frame with margin, centered, on a plain flat light-gray studio background, no ground, no props, "
 "nothing in his hands, no backpack, no weapons, no lettering, no cast shadow. "
 "He stands in a strict T pose: legs straight and slightly apart, feet flat, both arms held straight out to the sides perfectly level at shoulder height, "
 "palms down, fingers together, head level looking straight ahead, mouth closed. Clothes fit close to the body, sleeves end clear of the wrists. "
 "Art style: stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes, clean and well kept, "
 "soft even overcast lighting.")
HUMANS = {'owner', 'owner_park'}
PROPS = {'rifle', 'rifle_iron', 'axe'}  # the axe (Matt, 2026-12-11) lies with its head at the right
# The owner's office (Matt, 2026-12-11: "an office in the headquarters", "make sure it looks nice"):
# furniture seen as the buildings are, but in the office's own materials.
FURNITURE = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no floor, no rug, no wall, no people, no lettering or readable text, no cast shadow. "
 "Art style: furniture of the owner's office in a tropical island dinosaur park's headquarters, a 1990s expedition outpost, "
 "well kept, clean and in good repair: dark stained teak, deep green leather, brass fittings, cream and bone tones; "
 "stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes, soft even overcast lighting.")
FURNISHINGS = {'owner_desk', 'owner_chair', 'trophy_cabinet', 'office_computer', 'chesterfield_sofa',
 'office_bookcase', 'fossil_skull', 'floor_globe', 'banker_lamp', 'reception_desk', 'filing_cabinet', 'visitor_chair',
 'potted_palm', 'framed_painting', 'island_map', 'coffee_table', 'camp_locker', 'camp_cot', 'camp_gate', 'camp_spear', 'camp_snare'}
# The abandoned research outpost in a nature reserve (Matt, 2026-12-12: "sparsely placed and
# heavily overgrown buildings (not used in years)", "remnants of some sort of abandoned research
# outpost"): the park's own palette decades on, left to the jungle.
# Sliding fence gate leaves (Matt, 2026-12-13: "Add fence gates (generate in fal)", slide
# style rather than swing): one leaf, flat on to the camera, no posts or rail, so the game
# can slide it along the fence line between its own code-built posts (Gates).
GATE = ("Single isolated 3D game asset reference render of {subject}. Seen straight from the front, perfectly square on, "
 "camera at half the gate's height, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground, no posts, no fence, no rail, no people, no lettering or readable text, no cast shadow. "
 "Art style: the service gate of a tropical island dinosaur safari park built like a 1990s expedition outpost, well kept and in daily use: "
 "freshly painted, clean and in good repair, nothing broken, rusted or overgrown; stylized realism with hand-painted textures like an "
 "early-2000s console game; chunky readable shapes, soft even overcast lighting.")
GATES = {'gate_slide', 'gate_slide_high'}
RUIN = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground beyond the object's own base and the plants growing on it, no people, no animals, no lettering or readable text, no cast shadow. "
 "Art style: a tropical island research outpost of the 1970s abandoned for decades and taken back by the jungle: "
 "faded cream and pale green paint peeling off, rust, moss and dark water stains, heavy green vines and creepers, ferns and small saplings growing on it; "
 "stylized realism with hand-painted textures like an early-2000s console game, chunky readable shapes, soft even overcast lighting.")
RUINS = {'ruin_lab', 'ruin_bunkhouse', 'ruin_relay', 'ruin_tank', 'ruin_truck', 'ruin_shed', 'supply_crate', 'ruin_garage'}
# The old truck in the garage (Matt, 2026-12-12): sheltered for decades, so dust and rust, no plants.
OLD = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground plane, no people, no animals, no lettering or readable text, no cast shadow. "
 "Art style: stylized realism with hand-painted textures like an early-2000s console game, weathered and dusty but intact, "
 "chunky readable shapes, soft even overcast lighting.")
OLDS = {'old_truck'}
RUIN_PROPS = {'supply_crate'}  # fitted by office_props.py like the furniture
HEADERS = {'Content-Type': 'application/json'}
if os.environ.get('FAL_KEY'):
    HEADERS['Authorization'] = 'Key ' + os.environ['FAL_KEY']


def call(url, body=None):
    req = urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None,
        headers=HEADERS, method='POST' if body is not None else 'GET')
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return json.loads(r.read())
        except Exception as e:
            err = e
            if hasattr(e, 'read'):
                print('HTTP', e.code, e.read()[:300], file=sys.stderr)
                if e.code in (400, 401, 403, 422): raise
            time.sleep(3 + attempt * 4)
    raise err
def run(model, body, label):
    q = call('https://queue.fal.run/' + model, body)
    while True:
        time.sleep(4)
        st = call(q['status_url'])
        if st['status'] == 'COMPLETED': break
        if st['status'] not in ('IN_QUEUE', 'IN_PROGRESS'): raise RuntimeError(f'{label}: {st}')
    return call(q['response_url'])
def fetch(url, path):
    urllib.request.urlretrieve(url, path)
def ref(name, prompts):
    out = run('fal-ai/nano-banana-2', {'prompt': (GATE if name in GATES else RUIN if name in RUINS else OLD if name in OLDS else HUMAN if name in HUMANS else PROP if name in PROPS else TREE if name in TREES else BIPED if name in BIPEDS else DINO if name in DINOS else BIRD if name in BIRDS else ANIMAL if name in ANIMALS else FURNITURE if name in FURNISHINGS else STYLE).format(subject=prompts[name]), 'aspect_ratio': '9:16' if name in TREES or name == 'gate_slide_high' else '16:9' if name in PROPS else '1:1',
        'num_images': 1, 'output_format': 'jpeg', 'resolution': '4K' if name in DETAIL else '1K'}, name)
    url = out['images'][0]['url']
    fetch(url, SRC / 'refs' / (name + '.jpg'))
    (SRC / 'refs' / (name + '.url')).write_text(url)
    return name + ' ref ok'
def mesh(name, prompts):
    url = (SRC / 'refs' / (name + '.url')).read_text()
    out = run('fal-ai/hunyuan-3d/v3.1/pro/image-to-3d', dict({'input_image_url': url, 'generate_type': 'Normal'}, **({'enable_pbr': True} if name in DINOS or name in HUMANS else {})), name)
    glb = (out.get('model_glb') or {}).get('url') or out['model_urls']['glb']['url']
    fetch(glb, SRC / (name + '.glb'))
    return name + ' mesh ok'
if __name__ == '__main__':
    (SRC / 'refs').mkdir(parents=True, exist_ok=True)
    prompts = json.loads(pathlib.Path(__file__).with_name('prompts.json').read_text())
    fn = {'ref': ref, 'mesh': mesh}[sys.argv[2]]
    with cf.ThreadPoolExecutor(8) as ex:
        futs = {ex.submit(fn, n, prompts): n for n in sys.argv[3:]}
        for f in cf.as_completed(futs):
            try: print(f.result(), flush=True)
            except Exception as e: print(futs[f], 'FAILED', repr(e)[:300], flush=True)
