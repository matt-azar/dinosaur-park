"""Build and check a self-contained static site. Never publish or upload it."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

import shaders

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools/standalone'))
from build_version import package_version

WEB = ROOT / 'src/web'
NOTICES = ROOT / 'tools/standalone/notices.py'
ARCHIVE = 'DinosaurPark-web.zip'
SITE = ('index.html', 'game.mjs', 'files.mjs', 'input.mjs', 'audio.mjs', 'renderer.mjs')
REQUIRED = (*SITE, 'boot.png', 'park.wasm', 'models.dpk', 'shaders.json', 'assets.json',
            'credits.txt', 'LICENSES.txt', 'assets/speech/index.json',
            'assets/dave/head.bin', 'assets/dave/words.bin')


def run(*cmd, **kwargs):
    subprocess.run(cmd, check=True, cwd=ROOT, **kwargs)


def generate():
    # Fresh source archives can omit derived files. Release CI independently
    # checks that the normal checkout's generated files are current.
    if not (ROOT / 'data/game.json').is_file():
        run(sys.executable, '-B', 'data/export.py')
    if any(not (ROOT / 'data' / f).is_file() for f in
           ('camp.dpz', 'outpost.dpz', 'rooms.dpz', 'wildlife.dpz', 'targets.dpt', 'roof_heights.zig')):
        run(sys.executable, '-B', 'data/models.py', 'rebuild')
    if any(not (ROOT / 'src/viewer' / f).is_file() for f in
           ('atlas.kern', 'atlas.rgba', 'atlas.zig', 'office.rgba')):
        run('uv', 'run', '--script', 'tools/standalone/art/hud.py')


def compile_game(args, dest):
    run('zig', 'build-exe', f'-j{args.jobs}', '-target', 'wasm32-wasi',
        '-OReleaseSmall', '-fsingle-threaded', '-fno-entry', '-rdynamic',
        '--stack', '12582912', 'src/ui/clay/layout.c', '--dep', 'park', '--dep', 'content', '--dep', 'sdl',
        '-Mroot=src/web.zig', '-Mcontent=data/root.zig', '-Mpark=src/kernels/standalone.zig',
        '-Msdl=src/web/sdl.zig', f'-femit-bin={dest}')


def models(args, work, site):
    path = site / 'models.dpk'
    if args.models:
        shutil.copyfile(args.models, path)
        return
    env = dict(os.environ, PARK_CREDITS=str(site / 'credits.txt'))
    if 'PARK_EXE' not in env:
        writer = work / 'park'
        run('zig', 'build-exe', f'-j{args.jobs}', '-OReleaseSmall', '--dep', 'park', '--dep', 'content',
            '-Mroot=src/main.zig', '-Mcontent=data/root.zig', '-Mpark=src/kernels/standalone.zig', f'-femit-bin={writer}')
        env['PARK_EXE'] = str(writer)
    run('tools/models.sh', path, env=env)


def save(name, data):
    if not (64 <= len(data) <= 128 << 20 and data[:8] in (b'DPSAVE02', b'DPSAVE03')
            and data[32:36] == b'MAP1' and hashlib.sha256(data[:-32]).digest() == data[-32:]):
        raise ValueError(f'Invalid packaged park {name}')
    cells, = struct.unpack_from('<I', data, 40)
    if cells not in (128, 192):
        raise ValueError(f'{name} contains a desktop-only island ({cells} cells)')


def content(args, site):
    shutil.copyfile(ROOT / 'assets/boot.png', site / 'boot.png')
    for name in SITE:
        shutil.copyfile(WEB / name, site / name)
    if args.notices:
        for name in ('credits.txt', 'LICENSES.txt'):
            shutil.copyfile(args.notices / name, site / name)
    else:
        run(sys.executable, '-B', NOTICES, site)
    (site / 'shaders.json').write_text(json.dumps(shaders.build(), separators=(',', ':')))
    files = ['credits.txt']
    for pattern in ['assets/dave/*.bin', 'assets/staff/*.json', 'assets/speech/index.json']:
        for src in sorted(ROOT.glob(pattern)):
            name = src.relative_to(ROOT).as_posix()
            files.append(name)
            (site / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, site / name)
    for name, src in [('starter.save', args.starter), ('showcase.save', args.showcase)]:
        if src:
            save(name, src.read_bytes())
            files.append(name)
            shutil.copyfile(src, site / name)
    (site / 'sounds').mkdir()
    sounds = []
    for src in sorted((ROOT / 'assets/sounds').glob('*.ogg')):
        sounds.append(src.stem)
        shutil.copyfile(src, site / 'sounds' / src.name)
    (site / 'assets.json').write_text(json.dumps(dict(files=files, sounds=sounds, version=package_version((ROOT / 'build.zig.zon').read_text()))) + '\n')


def limits(entries):
    items = list(entries)
    if not items:
        raise ValueError('Empty web package')
    names = {name for name, _ in items}
    missing = sorted(set(REQUIRED) - names)
    if missing:
        raise ValueError(f'Missing browser content {missing}')
    if len({name.lower() for name in names}) != len(items):
        raise ValueError('Duplicate browser asset')
    for name in names:
        if any(s in ('', '.', '..') for s in name.split('/')) or '\\' in name:
            raise ValueError(f'Unsafe archive member {name}')
    total = sum(n for _, n in items)
    largest, size = max(items, key=lambda row: row[1])
    # Decimal limits are intentionally conservative at the upload boundary.
    if len(items) > 1_000 or total > 500_000_000 or size > 200_000_000:
        raise ValueError(f'Browser package exceeds upload limits ({len(items)} files, {total} bytes, {largest} {size})')
    if size > 190_000_000:
        print(f'Warning: {largest} is close to the individual upload limit.', file=sys.stderr)
    print(f'WEB files={len(items)} bytes={total} largest={largest} size={size}')
    return names


def inspect(entries, read):
    names = limits(entries)
    config = json.loads(read('assets.json'))
    expected = set(REQUIRED) | set(config['files']) | {f'sounds/{key}.ogg' for key in config['sounds']}
    if expected != names or not config['sounds']:
        raise ValueError('Site contents and browser manifest disagree')
    if any(name.startswith('assets/speech/') and name != 'assets/speech/index.json' for name in names):
        raise ValueError('Unexpected voice assets')
    if read('credits.txt') != read('LICENSES.txt') or len(read('credits.txt')) < 1000:
        raise ValueError('Credits and notices disagree')
    if read('park.wasm')[:8] != b'\0asm\x01\0\0\0':
        raise ValueError('Not a WebAssembly module')
    if not {'model.vert', 'model.frag', 'shadow.frag', 'ground.frag',
            'park.vert', 'park.frag', 'post.vert', 'post.frag'} <= set(json.loads(read('shaders.json'))):
        raise ValueError('Incomplete shader set')
    for name in names:
        if name.endswith('.save'):
            save(name, read(name))
    pack = read('models.dpk')
    if pack[:8] != b'DPASSET1' or hashlib.sha256(memoryview(pack)[:-32]).digest() != pack[-32:]:
        raise ValueError('Invalid model pack checksum')


def check(path):
    if path.is_dir():
        site = path if (path / 'index.html').exists() else path / 'site'
        inspect(((p.relative_to(site).as_posix(), p.stat().st_size) for p in site.rglob('*') if p.is_file()),
                lambda name: (site / name).read_bytes())
        if not (path / ARCHIVE).is_file():
            return
        path = path / ARCHIVE
    with zipfile.ZipFile(path) as archive:
        inspect(((f.filename, f.file_size) for f in archive.infolist()), archive.read)
        if (bad := archive.testzip()) is not None:
            raise ValueError(f'Corrupt archive member {bad}')


def play(path):
    if path.is_dir():
        site = path if (path / 'index.html').exists() else path / 'site'
        run('node', 'tools/standalone/web/play.mjs', site.resolve())
    else:
        with tempfile.TemporaryDirectory() as temp, zipfile.ZipFile(path) as archive:
            archive.extractall(temp)
            run('node', 'tools/standalone/web/play.mjs', Path(temp).resolve())


def build(args):
    out = args.output.resolve()
    if out.exists():
        raise ValueError(f'Choose a new output directory ({out} already exists)')
    generate()
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        work = Path(tmp)
        release = work / 'release'
        site = release / 'site'
        site.mkdir(parents=True)
        content(args, site)
        models(args, work, site)
        compile_game(args, site / 'park.wasm')
        check(site)
        dest = release / ARCHIVE
        with zipfile.ZipFile(dest, 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for src in sorted(site.rglob('*')):
                if src.is_file():
                    item = zipfile.ZipInfo(src.relative_to(site).as_posix())
                    item.compress_type = zipfile.ZIP_DEFLATED
                    item.external_attr = 0o100644 << 16
                    with src.open('rb') as source, archive.open(item, 'w') as target:
                        shutil.copyfileobj(source, target, 1024 * 1024)
        with dest.open('rb') as file:
            digest = hashlib.file_digest(file, 'sha256').hexdigest()
        (release / (ARCHIVE + '.sha256')).write_text(f'{digest}  {ARCHIVE}\n')
        release.rename(out)
        print(f'{out / ARCHIVE} ({(out / ARCHIVE).stat().st_size} bytes)')


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest='command', required=True)
    package = commands.add_parser('build', help='Build a local site and a compressed upload archive')
    package.add_argument('--output', required=True, type=Path)
    for key in ('models', 'notices', 'starter', 'showcase'):
        package.add_argument('--' + key, type=Path)
    package.add_argument('--jobs', choices=(1, 2), type=int, default=2)
    verify = commands.add_parser('check', help='Inspect the extracted site or the ZIP archive')
    verify.add_argument('path', type=Path)
    verify.add_argument('--play', action='store_true', help='Exercise a trusted package in an isolated Chromium profile')
    args = cli.parse_args()
    if args.command == 'build':
        build(args)
    else:
        check(args.path)
        if args.play:
            play(args.path)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as exc:
        raise SystemExit(f'Web package failed: {exc}') from exc
