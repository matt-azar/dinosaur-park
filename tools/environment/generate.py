"""Generate a park model with fal: a reference picture, then a mesh from it.

    python tools/environment/generate.py STAGE ref NAME...    (Nano Banana 2, about $0.08 each)
    python tools/environment/generate.py STAGE mesh NAME...   (Hunyuan 3D 3.1 Pro, about $0.38 each)

Subjects are in prompts.json beside this file; LOOK is shared by all references.
Look at STAGE/refs/NAME.jpg before paying for the mesh. The requests carry no
key: the session's network adds the Authorization header ("Key ...") for
queue.fal.run, or set FAL_KEY.

Resume interrupted jobs with the same command. Keep the stage private and
use one writer per name. An unanswered submission leaves a .queue marker.
Check the provider's job history before moving the marker aside. Removing
a marker permits a new charge. Never store credentials in the stage.
"""
import hashlib
import tempfile
import json, os, sys, time, urllib.request, concurrent.futures as cf, pathlib
# The stage folder (the first argument). Set in __main__ so model.py can import the wording and sets.
SRC = pathlib.Path(sys.argv[1]) if __name__ == '__main__' else None
# Living Paleoart (Matt, 2026-12-14). See docs/art-direction.md. Keep the moving sun out of the color map.
LOOK = ("Painted naturalism with the confident brushwork of a natural-history museum mural. "
 "True proportions and anatomy, clear silhouette, no outlines or cel shading. "
 "Use two to four values per material, broad strokes following the form, no photo textures, grain or noise. "
 "Muted earth, cream, sage, jade and deep teal, with small accents of ochre or madder red where appropriate. "
 "Avoid pure white, black and primary colors. The subject's colors follow this palette. "
 "Show material color only in even, neutral, shadowless light from all sides. No cast or contact shadows, "
 "directional shading, glare or bright highlights.")
STYLE = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground plane beyond the object's own base, no people, no animals, no lettering or readable text. "
 "A tropical island expedition outpost of the 1990s, clean and in daily use, no rust, stains or overgrowth. "
 "Keep walls straight and show only the parts named. Paint broad patches of cream plaster, pale limestone, "
 "dark stained timber along the grain and sage metal along the roof ribs. Use "
 "deep teal enamel, sea blue trim for Tidewater, small brass fittings. No added signs or extra objects. " + LOOK)
# Models made from a 4K reference ($0.16; Matt, 2026-12-09, the Resort Hotel at the most
# detail). Do not raise the mesh's face_count: at 1,500,000 (+$0.15) the texture came back
# as thousands of tiny islands, lost its colors (pool water, palms) and broke up when
# reduced to game size. The default mesh with a 2048 px picture (prepare.py DETAIL) is sharper.
DETAIL = {'resort'}
# Livestock (goat, pig): one animal standing square, so the game can swing its legs
# (shaders/livestock.gdshader turns everything below the belly about the hips).
ANIMAL = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera at the animal's own eye level, the whole animal in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground, no grass, no people, no other animals, no collar, no lettering. "
 "The animal stands still and square in a neutral pose: all four legs straight, vertical and clearly apart from each other, "
 "head level and looking straight ahead, mouth closed, tail down. "
 "Healthy and clean, brush the coat in its growth direction in umber, slate and belly cream. " + LOOK)
ANIMALS = {'goat', 'pig'}
# The vulture: soaring, wings flat and wide, so the game can flap them by distance from the body
# (shaders/vulture.gdshader).
BIRD = ("Single isolated 3D game asset reference render of {subject}. Seen from above and slightly from the front-left, "
 "the whole bird in frame with margin, centered, on a plain flat light-gray studio background, no ground, no sky, no other animals, no lettering. "
 "The bird is gliding: both wings fully spread out flat and level to the sides, perfectly symmetrical, wing tips with separated finger feathers, "
 "neck stretched forward, legs tucked against the body, tail fanned straight back. "
 "Follow the wing structure with long strokes of umber, slate and cream. " + LOOK)
BIRDS = {'vulture', 'quetzalcoatlus_flight'}  # the pterosaur in flight (2026-12-11)
# Dinosaurs for tools/rigging/rig.py (Deinosuchus, Ankylosaurus): the whole animal standing
# square with its legs under it and its tail straight out, so the rig can find the joints
# and swing the legs. The mesh is asked for with its normal and roughness pictures.
DINO = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera a little above the animal's back, the whole animal from snout to tail tip in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground, no plants, no water, no people, no other animals, no lettering. "
 "The animal stands still and square in a neutral pose: body perfectly straight from snout to tail tip, all four legs clearly apart from each other "
 "and from the body, feet flat, head level and looking straight ahead, mouth closed, tail held straight out behind and clear of the ground. "
 "Scientifically accurate life reconstruction with full muscles and soft tissue, matte dry skin. "
 "Paint along muscles and scale rows, countershading from umber, olive, slate or ochre to a cream belly. " + LOOK)
DINOS = {'deinosuchus', 'ankylosaurus', 'thescelosaurus', 'quetzalcoatlus', 'deinonychus', 'allosaurus',
 'tyrannosaurus', 'spinosaurus', 'triceratops', 'edmontosaurus', 'stegosaurus', 'brachiosaurus'}
# Photographic wording (Brachiosaurus, 2026-12-22): the painted wording gave it a cartoon face.
# docs/models.md has the second request that corrects its proportions.
PHOTO = ("Photorealistic full-body reference photograph of {subject}, as if a real living animal had been photographed by a wildlife "
 "photographer and cut out. Natural standing pose with all four feet flat on the ground, each leg clearly separate, neck and tail "
 "held straight along the body with no sideways bend, mouth closed. Three-quarter side view from the front-left, camera far away "
 "with a long lens so there is no perspective distortion, the whole animal in frame from nose to tail tip with margin, on a plain "
 "flat light-gray background, soft even overcast light, no cast shadow, no ground, no plants, no people, no text. Real skin like an "
 "old elephant's or rhinoceros's: thick, dry, matte, creased and folded at the joints, with small uneven scales, dust and slight "
 "wear. Not a cartoon, not a toy, not an illustration, no outlines, no paint strokes, no smile, no big eyes, no bright colors.")
PHOTOS = {'brachiosaurus'}
# Bipeds (Thescelosaurus, 2026-12-11): the DINO wording asks for four legs.
BIPED = DINO.replace("all four legs clearly apart from each other and from the body, feet flat",
 "both hind legs straight under the hips, clearly apart from each other, feet flat, small arms held clear of the body")
BIPEDS = {'thescelosaurus', 'deinonychus', 'allosaurus', 'tyrannosaurus', 'spinosaurus'}
# Hunters open their mouths wide: the mesh needs a real mouth inside (item-218).
GAPING = {'deinonychus', 'allosaurus', 'tyrannosaurus', 'spinosaurus'}
GAPE = BIPED.replace("mouth closed", "mouth open about thirty degrees")
# item-223, 2026-12-21: references came out as ink drawings, and the outlines ended up in the hide.
MAQUETTE = (" Rendered as a finely sculpted, hand-painted museum maquette with real three-dimensional volume and soft even light. "
 "Absolutely no ink lines, no dark contour lines around the shapes, not a drawing, not a cartoon.")
MAQUETTES = {'tyrannosaurus', 'spinosaurus', 'edmontosaurus', 'stegosaurus', 'brachiosaurus'}
# Trees seen from the side, the whole height in frame, a clean silhouette for foliage.py to slice into layers.
TREE = ("Single isolated 3D game asset reference render of {subject}. Seen straight from the side with the camera at half the tree's height, "
 "the whole tree from the base of the trunk to the very top in frame with margin, centered, perfectly upright, on a plain flat light-gray studio "
 "background, no ground, no grass, no rocks, no other plants, no people, no animals, no lettering. "
 "Healthy, dense opaque masses of foliage in deep teal, jade and leaf green with sparse ochre tips. " + LOOK)
TALL_TREES = {'conifer_c', 'giant_a', 'giant_b', 'giant_c'}
TREES = TALL_TREES | {'conifer_a', 'conifer_b', 'cycad_a', 'cycad_b', 'broadleaf_a', 'broadleaf_b'}
# Hand-held props (the rifle, Matt, 2026-12-11): seen straight from the side, lying level, so
# the fitter can lay the barrel along +Z.
PROP = ("Single isolated 3D game asset reference render of {subject}. Seen straight from the right side, perfectly level and horizontal, "
 "the muzzle pointing to the right, the whole object in frame with margin, centered, on a plain flat light-gray studio background, "
 "no ground, no stand, no hands, no people, no lettering or readable text. "
 "Clean and well kept, with strokes along each material. " + LOOK)
# The owner in a nature reserve (Matt, 2026-12-11: a rigged, animated model): front on, in the
# T pose of the animation library's mannequin (tools/people/owner.py binds him to its skeleton).
HUMAN = ("Single isolated 3D game character reference render of {subject}. Seen straight from the front, camera at chest height, "
 "full body from head to boots in frame with margin, centered, on a plain flat light-gray studio background, no ground, no props, "
 "nothing in his hands, no backpack, no weapons, no lettering. "
 "He stands in a strict T pose: legs straight and slightly apart, feet flat, both arms held straight out to the sides perfectly level at shoulder height, "
 "palms down, fingers together, head level looking straight ahead, mouth closed. Clothes fit close to the body, sleeves end clear of the wrists. "
 "Simple facial features and clean clothes in khaki, cream, deep teal, slate blue or charcoal. " + LOOK)
# Crowd people rigged like the owner (Matt, 2026-12-20: the two-model trial, tools/people/crowd.py).
HUMANS = {'owner', 'owner_park', 'crowd_polo', 'crowd_ranger'}
# The other crowd types (Matt, 2026-12-20: "rig the other NPC types"): women and children too, and
# the small things that tell the types apart (caps, packs, cameras) kept flat against the body.
CROWD = ("Single isolated 3D game character reference render of {subject}. Seen straight from the front, camera at chest height, "
 "full body from head to shoes in frame with margin, centered, on a plain flat light-gray studio background, no ground, "
 "nothing in the hands, no weapons, no lettering. "
 "The person stands in a strict T pose: legs straight and slightly apart, feet flat, both arms held straight out to the sides perfectly level at shoulder height, "
 "palms down, fingers together, head level looking straight ahead, mouth closed. Clothes fit close to the body, sleeves end clear of the wrists, "
 "anything carried sits flat against the body. Simple facial features and clean clothes. " + LOOK)
CROWDS = {'crowd_hiker', 'crowd_photographer', 'crowd_birder', 'crowd_backpacker', 'crowd_sundress', 'crowd_day_visitor',
 'crowd_shoulder_bag', 'crowd_boy', 'crowd_girl', 'crowd_flat_cap', 'crowd_cardigan', 'crowd_cleaner', 'crowd_mechanic',
 'crowd_driver', 'crowd_guard'}
PROPS = {'rifle', 'rifle_iron', 'axe'}  # the axe (Matt, 2026-12-11) lies with its head at the right
# The owner's office (Matt, 2026-12-11: "an office in the headquarters", "make sure it looks nice"):
# furniture seen as the buildings are, but in the office's own materials.
FURNITURE = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no floor, no rug, no wall, no people, no lettering or readable text. "
 "Furnishings of a well-kept 1990s island expedition headquarters. Paint along the grain of dark stained teak, "
 "with deep teal leather, small brass fittings, cream and bone tones. " + LOOK)
FURNISHINGS = {'owner_desk', 'owner_chair', 'trophy_cabinet', 'office_computer', 'chesterfield_sofa',
 'office_bookcase', 'fossil_skull', 'floor_globe', 'banker_lamp', 'reception_desk', 'filing_cabinet', 'visitor_chair',
 'potted_palm', 'framed_painting', 'island_map', 'coffee_table', 'camp_locker', 'camp_cot', 'camp_gate', 'camp_spear', 'camp_snare'}
# Sliding fence gate leaves (Matt, 2026-12-13: "Add fence gates (generate in fal)", slide
# style rather than swing): one leaf, flat on to the camera, no posts or rail, so the game
# can slide it along the fence line between its own code-built posts (Gates).
GATE = ("Single isolated 3D game asset reference render of {subject}. Seen straight from the front, perfectly square on, "
 "camera at half the gate's height, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground, no posts, no fence, no rail, no people, no lettering or readable text. "
 "A clean, well-maintained service gate at a 1990s island expedition outpost. Sage steel, deep teal enamel, "
 "ochre and dark brown ink for any hazard bands. " + LOOK)
GATES = {'gate_slide', 'gate_slide_high'}
# The abandoned research outpost in a nature reserve (Matt, 2026-12-12: "sparsely placed and
# heavily overgrown buildings (not used in years)", "remnants of some sort of abandoned research
# outpost"): the park's own palette decades on, left to the jungle.
RUIN = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground beyond the object's own base and the plants growing on it, no people, no animals, no lettering or readable text. "
 "A 1970s tropical research outpost abandoned for decades. Peeling cream and sage paint, rust, moss, "
 "dark water stains, heavy jade vines and creepers, ferns and small saplings growing on it. " + LOOK)
RUINS = {'ruin_lab', 'ruin_bunkhouse', 'ruin_relay', 'ruin_tank', 'ruin_truck', 'ruin_shed', 'supply_crate', 'ruin_garage'}
# The old truck in the garage (Matt, 2026-12-12): sheltered for decades, so dust and rust, no plants.
OLD = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera slightly above eye level, the whole object in frame with margin, centered, on a plain flat light-gray studio "
 "background, no ground plane, no people, no animals, no lettering or readable text. "
 "Weathered and dusty but intact, faded sage and cream with patches of rust, no plants. " + LOOK)
OLDS = {'old_truck'}
RUIN_PROPS = {'supply_crate'}  # fitted by office_props.py like the furniture
# Dinosaur nests and eggs (Matt, 2026-12-20: "Generate a better model for a nest and eggs"):
# natural objects, no outpost materials. The nest is drawn empty and its eggs are placed
# one by one, so an egg can rock and hatch on its own.
NATURE = ("Single isolated 3D game asset reference render of {subject}. Three-quarter view from the front-left, "
 "camera above eye level looking down at about thirty degrees, the whole object in frame with margin, centered, "
 "on a plain flat light-gray studio background, no ground beyond the object's own base, no people, no animals, "
 "no lettering or readable text. " + LOOK)
NATURALS = {'dino_nest', 'dino_egg'}  # fitted by office_props.py like the furniture
HEADERS = {'Content-Type': 'application/json'}
if os.environ.get('FAL_KEY'):
    HEADERS['Authorization'] = 'Key ' + os.environ['FAL_KEY']


POLL_SECONDS = 30 * 60


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def request_hash(model, body):
    return hashlib.sha256(json.dumps([model, body], sort_keys=True).encode()).hexdigest()


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        temp = pathlib.Path(folder) / path.name
        temp.write_text(json.dumps(value, sort_keys=True) + '\n')
        temp.replace(path)


def remaining(deadline):
    seconds = deadline - time.monotonic()
    if seconds <= 0:
        raise TimeoutError('queue timeout, rerun the same command to resume')
    return seconds


def call(url, body=None, deadline=None):
    # Never send the key to a different host specified in a saved receipt.
    if not url.startswith('https://queue.fal.run/'):
        raise ValueError('unexpected queue URL')
    req = urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None,
        headers=HEADERS, method='POST' if body is not None else 'GET')
    for attempt in range(5):
        timeout = min(120, remaining(deadline)) if deadline is not None else 120
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return json.loads(r.read())
        except Exception as e:
            if hasattr(e, 'read'):
                print('HTTP', e.code, e.read()[:300], file=sys.stderr)
                if e.code in (400, 401, 403, 422):
                    raise
            # A failed POST might already have incurred a charge.
            if body is not None or attempt == 4:
                raise
            delay = 3 + attempt * 4
            time.sleep(min(delay, remaining(deadline)) if deadline is not None else delay)


def receipt(stage, step, name):
    return stage / '.queue' / f'{name}.{step}.json'


def pending(stage, step, name):
    return receipt(stage, step, name).exists()


def run(model, body, name, step, image=None):
    path = receipt(SRC, step, name)
    path.parent.mkdir(parents=True, exist_ok=True)
    inputs = {'request': request_hash(model, body), 'image': image}
    if path.exists():
        try:
            record = json.loads(path.read_text())
            if record['inputs'] != inputs:
                raise RuntimeError(f'{path}: inputs changed, reconcile the previous job first')
            queue = record['queue']
        except (ValueError, KeyError, TypeError) as error:
            raise RuntimeError(f'{path}: check fal job history before retrying this submission') from error
    else:
        # A crash anywhere between POST and saving the queue URLs must leave
        # evidence of the attempted submission. Never overwrite another writer.
        with path.open('x') as f:
            json.dump({'inputs': inputs}, f)
        try:
            queue = call('https://queue.fal.run/' + model, body)
            write_json(path, {'inputs': inputs, 'queue': queue})
        except Exception as error:
            raise RuntimeError(f'{path}: check fal job history before retrying ({error})') from error

    deadline = time.monotonic() + POLL_SECONDS
    while True:
        time.sleep(min(4, remaining(deadline)))
        status = call(queue['status_url'], deadline=deadline)
        if status['status'] == 'COMPLETED':
            return call(queue['response_url'], deadline=deadline)
        if status['status'] not in ('IN_QUEUE', 'IN_PROGRESS'):
            raise RuntimeError(f'{path}: {status}')


def validate(path):
    """Catch short transfers even without a Content-Length header."""
    with path.open('rb') as f:
        header = f.read(12)
        if path.suffix == '.glb':
            if (header[:8] != b'glTF\x02\0\0\0' or len(header) != 12 or
                    int.from_bytes(header[8:], 'little') != path.stat().st_size or not f.read(1)):
                raise ValueError(f'{path.name}: invalid or truncated GLB')
        else:
            if header.startswith(b'\xff\xd8'):
                f.seek(-2, os.SEEK_END)
                if f.read() == b'\xff\xd9':
                    return
            raise ValueError(f'{path.name}: invalid or truncated JPEG')


def reference_url(image):
    validate(image)
    url = image.with_suffix('.url').read_text().strip()
    if not url:
        raise ValueError(f'{image.name}: empty reference URL')
    return url


def fetch(url, path):
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        temp = pathlib.Path(folder)
        download = temp / path.name
        urllib.request.urlretrieve(url, download)
        validate(download)
        if path.suffix == '.glb':
            download.replace(path)
            return

        link = path.with_suffix('.url')
        pending = temp / link.name
        pending.write_text(url)
        # Withdraw the URL first and publish it last. Even a hard stop between
        # renames leaves no usable URL pointing at the wrong picture.
        old_link = temp / 'old.url'
        old_image = temp / 'old.jpg'
        if path.exists():
            old_image.hardlink_to(path)
        if link.exists():
            link.replace(old_link)
        try:
            download.replace(path)
            pending.replace(link)
        except BaseException:
            if old_image.exists():
                old_image.replace(path)
            else:
                path.unlink(missing_ok=True)
            if old_link.exists():
                old_link.replace(link)
            raise


def ref_request(name, prompts):
    return ('fal-ai/nano-banana-2', {'prompt': (PHOTO if name in PHOTOS else GATE if name in GATES else RUIN if name in RUINS else OLD if name in OLDS else HUMAN if name in HUMANS else CROWD if name in CROWDS else PROP if name in PROPS else TREE if name in TREES else GAPE if name in GAPING else BIPED if name in BIPEDS else DINO if name in DINOS else BIRD if name in BIRDS else ANIMAL if name in ANIMALS else FURNITURE if name in FURNISHINGS else NATURE if name in NATURALS else STYLE).format(subject=prompts[name]) + (MAQUETTE if name in MAQUETTES else ''), 'aspect_ratio': '9:16' if name in TALL_TREES or name == 'gate_slide_high' else '16:9' if name in PROPS or name in PHOTOS else '1:1',
        'num_images': 1, 'output_format': 'jpeg', 'resolution': '4K' if name in DETAIL else '2K' if name in PHOTOS else '1K'})


def mesh_request(name, url):
    body = {'input_image_url': url, 'generate_type': 'Normal'}
    if name in DINOS or name in HUMANS or name in CROWDS:
        body['enable_pbr'] = True
    return 'fal-ai/hunyuan-3d/v3.1/pro/image-to-3d', body


def publish(step, name, request, url, path, image=None):
    fetch(url, path)
    result = {'request': request_hash(*request), 'output': digest(path)}
    if step == 'ref':
        result['url'] = digest(path.with_suffix('.url'))
    else:
        result['image'] = image
    write_json(SRC / '.model' / f'{name}.{step}.json', result)
    receipt(SRC, step, name).unlink(missing_ok=True)


def ref(name, prompts):
    if pending(SRC, 'mesh', name):
        raise RuntimeError(f'{name}: resolve the pending mesh before replacing its reference')
    request = ref_request(name, prompts)
    out = run(*request, name, 'ref')
    url = out['images'][0]['url']
    publish('ref', name, request, url, SRC / 'refs' / (name + '.jpg'))
    return name + ' ref ok'


def mesh(name, prompts):
    if pending(SRC, 'ref', name):
        raise RuntimeError(f'{name}: resolve the pending reference first')
    ref = SRC / 'refs' / (name + '.jpg')
    request = mesh_request(name, reference_url(ref))
    image = digest(ref)
    record = SRC / '.model' / f'{name}.ref.json'
    if record.exists():
        saved = json.loads(record.read_text())
        if saved['output'] != image or saved['url'] != digest(ref.with_suffix('.url')):
            raise ValueError(f'{name}: reference files changed, restore the original JPEG and URL pair')
    out = run(*request, name, 'mesh', image)
    glb = (out.get('model_glb') or {}).get('url') or out['model_urls']['glb']['url']
    publish('mesh', name, request, glb, SRC / (name + '.glb'), image)
    return name + ' mesh ok'


def batch(step, names):
    (SRC / 'refs').mkdir(parents=True, exist_ok=True)
    prompts = json.loads(pathlib.Path(__file__).with_name('prompts.json').read_text())
    fn = {'ref': ref, 'mesh': mesh}[step]
    failed = False
    with cf.ThreadPoolExecutor(8) as ex:
        futures = {ex.submit(fn, n, prompts): n for n in dict.fromkeys(names)}
        for future in cf.as_completed(futures):
            try:
                print(future.result(), flush=True)
            except Exception as error:
                failed = True
                print(futures[future], 'FAILED', type(error).__name__, str(error)[:300], file=sys.stderr, flush=True)
    return int(failed)


if __name__ == '__main__':
    sys.exit(batch(sys.argv[2], sys.argv[3:]))
