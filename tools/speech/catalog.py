"""Spoken dialog shared by the clip builder and transcription check."""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
LINES = os.path.join(HERE, "lines.json")
CAST = os.path.join(ROOT, "assets", "staff")


def cast_nodes(c):
    """[(node id, text)] of a staff character's dialog tree, numbered as
    scripts/staff_story.gd numbers it: hello, a, a1, b ... z, again, told,
    g1 ..., m1 ...."""
    out = [("hello", c["hello"])]

    def branch(nid, node):
        out.append((nid, node["say"]))
        for i, kid in enumerate(node.get("then", [])):
            branch(nid + str(i + 1), kid)

    for i, topic in enumerate(c.get("topics", [])):
        branch(chr(97 + i), topic)
    if "last" in c:
        out.append(("z", c["last"]["say"]))
    # What they say to an owner they have met before, and the lines that
    # only come up as the island's story moves on (scripts/plot.gd).
    for key in ("again", "told"):
        if key in c:
            out.append((key, c[key]))
    for i, node in enumerate(c.get("greet", [])):
        out.append(("g%d" % (i + 1), node["say"]))
    for i, node in enumerate(c.get("more", [])):
        out.append(("m%d" % (i + 1), node["say"]))
    return out


def add_cast(data):
    """The staff characters of assets/staff/*.json: each gets a voice and a
    group of its own (`c_<id>`) and one line per node (`st_<id>_<node>`)."""
    for name in sorted(os.listdir(CAST)):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(CAST, name)) as f:
            for c in json.load(f):
                voice = "c_" + c["id"]
                model = c["voice"]
                data["voices"][voice] = {"model": model, "lang": "en-gb" if model.startswith("b") else "en-us",
                                         "speed": float(c.get("speed", 1.0)), "mix": c.get("mix", ""),
                                         "who": "%s (%s)" % (c["name"], c["role"])}
                data["groups"][voice] = [voice]
                for nid, text in cast_nodes(c):
                    data["lines"].append({"id": "st_%s_%s" % (c["id"], nid), "group": voice, "text": text})


def load():
    with open(LINES) as f:
        data = json.load(f)
    add_cast(data)
    return data


def select(data, names, *, spoken=True):
    """Expand selectors once, rejecting typos even alongside valid names."""
    selected = []
    unknown = set(names)
    for line in data["lines"]:
        cid = line["id"]
        text = line.get("say", line["text"]) if spoken else line["text"]
        for voice in data["groups"][line["group"]]:
            aliases = (cid, f"{voice}/{cid}", voice + "/")
            if not names or any(alias in names for alias in aliases):
                selected.append((voice, cid, text))
                unknown.difference_update(aliases)
    if unknown:
        raise SystemExit("Unknown speech selector: " + ", ".join(sorted(unknown)))
    return selected
