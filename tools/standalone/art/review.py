#!/usr/bin/env python3
"""Generate the showcase camera list or compare two sets of rendered PNGs."""

import argparse
import html
import json
import os
from pathlib import Path
import struct

# Live Day 13 showcase. Use the same eye and lens for every preset.
STREET = [218, 4.55602, 129, 34.015107, -3.112189, -0.004876]
SCENES = [
    ("eyes", "Main Street on foot", STREET, 70, "ultra"),
    ("hide", "Bramble", [166.9, 5.45, 174.94, 10, 0.11, 0.22], 50, "ultra"),
    ("street", "From the bridge", [217, 2.810479, 129, 56.520837, -3.105894, 0.131115], 50, "high"),
    ("above", "The lagoon", [259, 6.429294, 303, 45.711456, -0.88848, 0.446451], 50, "ultra"),
    ("coast", "Welcome Center", [219, 5, 67, 24, 0.14, 0.15], 50, "high"),
    ("pen", "Waterfront trail", [131.5, 2.55, 171.31, 10, -0.52, 0.22], 50, "ultra"),
    ("gold", "Last light", STREET, 70, "ultra"),
    ("lake", "The shallows", [258, 4.19, 308, 19.8, 1.02, 0.18], 50, "high"),
    ("shops", "The plaza", [217, 4.4, 101, 27, -0.84, 0.52], 50, "ultra"),
    ("overview", "Exhibits", [225, 7.46342, 169, 120, 3.3, 0.85], 50, "high"),
    ("pond", "Shoreline", [258, 2.5, 308, 54, 1.28, 0.64], 50, "high"),
    ("wide", "Island", [211, 3, 204, 268, -0.16, 1.22], 50, "ultra"),
    ("road", "Boulevard bend", [305, 9.6, 343, 22, 0, 1.27], 42, "ultra"),
    ("track", "Tour track", [131, 3.2, 107, 13, 0, 1.25], 42, "ultra"),
    ("crossing", "Crosswalk", [104, 2, 166, 21, 0, 1.28], 42, "ultra"),
    ("eyes", "Main Street on foot", STREET, 70, "medium"),
    ("eyes", "Main Street on foot", STREET, 70, "low"),
]


def views():
    return [dict(name=f"{key}-{preset}", camera=pos, fov=fov, quality=preset,
                 light_time=0.924 if key == "gold" else 0.30)
            for key, _, pos, fov, preset in SCENES]


def gait_frames():
    # Track the near ceratopsian for a complete stride before it turns.
    return [dict(name=f"walk-{i:03}", camera=[142.35 - .091*i, 5.56, 127.18 + .088*i, 10.4, .49, .17],
                 fov=42, quality="ultra", light_time=.3, advance_ticks=int(i != 0))
            for i in range(22)]


def dimensions(path):
    with path.open("rb") as image:
        header = image.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise ValueError(f"Expected PNG at {path}")
    return struct.unpack(">II", header[16:24])


def compare(before, after, output, labels, gait):
    from urllib.parse import quote

    pairs = []
    for index, view in enumerate(gait_frames() if gait else views()):
        scene = f"Triceratops · {index / 15:.2f} s" if gait else SCENES[index][1]
        filename = view["name"] + ".png"
        paths = [folder / filename for folder in (before, after)]
        if dimensions(paths[0]) != dimensions(paths[1]):
            raise ValueError(f"Different image sizes for {filename}")
        urls = [quote(Path(os.path.relpath(p, output.parent)).as_posix()) for p in paths]
        pairs.append(dict(scene=scene, quality=view["quality"].title(), old=urls[0], new=urls[1]))

    page = """<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Living Paleoart · Dinosaur Park</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#102c2b;color:#f3e7cb;font:16px system-ui}
main{max-width:1600px;margin:auto;padding:2vh 2vw}header,footer{display:flex;align-items:center;
gap:1em;flex-wrap:wrap;margin:1em 0}h1{margin:0 auto 0 0;font:italic 2em Georgia,serif}
select,button{font:inherit;padding:.45em .7em;background:#f3e7cb;color:#1e4a48;border:1px solid
#c68a2e;border-radius:4px}button{cursor:pointer}a{color:#f3e7cb}a:last-child{margin-left:auto}
figure{margin:0;position:relative;border:1px solid #c68a2e;--cut:42%}
img{display:block;width:100%;max-height:73vh;object-fit:contain;background:#132624}
#old{position:absolute;inset:0;height:100%;clip-path:inset(0 calc(100% - var(--cut)) 0 0)}
figure:after{content:"";position:absolute;top:0;bottom:0;left:var(--cut);width:2px;background:#f3e7cb}
input{width:100%;margin:1.25em 0 0;accent-color:#daaa5b;cursor:ew-resize}
small{opacity:.85}figure{touch-action:pan-y;cursor:ew-resize}img{pointer-events:none}
</style>
<main><header><h1>Dinosaur Park · Living Paleoart</h1>
<button id="play" hidden>Play</button><button id="prev" aria-label="Previous view">←</button>
<select id="choice" aria-label="Camera"></select><button id="next" aria-label="Next view">→</button>
</header><figure><img id="new" alt="Revised render"><img id="old" alt="Original render"></figure>
<input type="range" aria-label="Comparison position" value="42">
<footer><a id="before">BEFORE_LABEL</a><small>Drag to compare · Open either image at full size</small>
<a id="after">AFTER_LABEL</a></footer></main>
<script>
const pairs = PAIRS_DATA;
const q = s => document.querySelector(s), choice=q('#choice'), figure=q('figure'), slider=q('input');
pairs.forEach((p,i)=>choice.add(new Option((i+1)+' · '+p.scene+' · '+p.quality,i)));
function show(i){
  choice.selectedIndex=(i+pairs.length)%pairs.length;
  const v=pairs[choice.selectedIndex];
  q('#old').src=q('#before').href=v.old;
  q('#new').src=q('#after').href=v.new;
}
q('#prev').onclick=()=>show(choice.selectedIndex-1);
q('#next').onclick=()=>show(choice.selectedIndex+1);
choice.onchange=()=>show(choice.selectedIndex);
slider.oninput=()=>figure.style.setProperty('--cut',slider.value+'%');
function move(e){
  const box=figure.getBoundingClientRect();
  slider.value=(e.clientX-box.left)/box.width*100;
  slider.oninput();
}
if (GAIT_SEQUENCE) {
  const play=q('#play');
  play.hidden=false;
  play.disabled=true;
  // Cache both sides before playback. Stepping works during preload.
  const frames=pairs.flatMap(p=>[p.old,p.new]).map(url=>{
    const im=new Image();
    im.src=url;
    return im;
  });
  Promise.all(frames.map(im=>im.decode())).then(()=>play.disabled=false)
    .catch(()=>play.textContent='Missing frame');
  let clock=null;
  play.onclick=()=>{
    if (clock===null) {
      clock=setInterval(()=>show(choice.selectedIndex+1),1000/15);
      play.textContent='Pause';
    } else {
      clearInterval(clock);
      clock=null;
      play.textContent='Play';
    }
  };
}
figure.onpointerdown=e=>{figure.setPointerCapture(e.pointerId);move(e)};
figure.onpointermove=e=>{if(figure.hasPointerCapture(e.pointerId))move(e)};
show(0);
</script></html>"""
    with output.open("x", encoding="utf-8") as file:
        file.write(page.replace("PAIRS_DATA", json.dumps(pairs))
                   .replace("GAIT_SEQUENCE", json.dumps(gait))
                   .replace("BEFORE_LABEL", html.escape(labels[0]))
                   .replace("AFTER_LABEL", html.escape(labels[1])))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new JSON camera list or HTML comparison")
    parser.add_argument("--compare", type=Path, nargs=2, metavar=("BEFORE", "AFTER"))
    parser.add_argument("--gait", action="store_true", help="capture or play a 15 Hz Triceratops stride")
    parser.add_argument("--labels", nargs=2, default=["Before", "After"])
    args = parser.parse_args()
    if args.compare:
        compare(*args.compare, args.output, args.labels, args.gait)
    else:
        with args.output.open("x", encoding="utf-8") as file:
            json.dump(gait_frames() if args.gait else views(), file, indent=2)
            file.write("\n")


if __name__ == "__main__":
    main()
