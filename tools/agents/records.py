"""Dinosaur Park assignments. Read a single Git tree or the staged index."""
import json
import time
from pathlib import PurePosixPath
import re
import subprocess

ROOT = "docs/handoffs/items"
ID = r"(?:(?:item|pool)-[1-9][0-9]*|failure-[a-f0-9]{16}-[A-Za-z0-9_-]+)"
NAME = r"[A-Za-z0-9][A-Za-z0-9 ._-]*@[\w.-]+"
REV = r"[0-9a-f]{40}"
RISKS = ("simulation", "saves", "architecture", "graphics")
NEEDS = ("gpu", "fal", "dellpc", "mjapc")
LIVE = ("claimed", "reserved")
# A claim lapses this long after its owner's last sign of work on dev.
CLAIM_HOURS = 6
# The most tracked files one claim may cover. Generated assets do not count.
CLAIM_FILES = 60
FIELDS = {
    "title", "goal", "accept", "rank", "state", "needs", "suits", "handoff",
    "owner", "mode", "paths", "run", "risk", "review", "checkpoint", "next",
    "after", "completed_by",
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def git(repo, *args, data=None, env=None):
    return subprocess.run(["git", "-C", str(repo), *args], input=data, env=env,
                          check=True, stdout=subprocess.PIPE, timeout=30).stdout


def filename(item):
    require(re.fullmatch(ID, item), f"invalid assignment ID {item!r}")
    return f"{ROOT}/{item}.json"


def encode(record):
    return (json.dumps(record, ensure_ascii=False, indent=2) + "\n").encode()


def unique_fields(pairs):
    result = {}
    for k, v in pairs:
        require(k not in result, f"duplicate field {k}")
        result[k] = v
    return result


def read(repo, rev=""):
    """Pin every blob before reading. Never combine HEAD, index and working files."""
    args = ("ls-tree", "-rz", rev) if rev else ("ls-files", "--stage", "-z")
    entries = git(repo, *args, "--", ROOT, "docs/handoffs/ACTIVE.md",
                  "docs/handoffs/assignments.md").decode().split("\0")
    blobs = {}
    for entry in filter(None, entries):
        header, path = entry.split("\t", 1)
        mode, second, third = header.split()
        if not path.startswith(ROOT + "/"):
            page = git(repo, "show", f"{rev}:{path}").decode()
            require(not re.search(r"^(?:### (?:item|pool)-\d+ |State: |## Claimed$|- \d{4}-\d\d-\d\d · )", page, re.M),
                    f"{path} contains legacy assignment data. Use tools/agents/work.py instead")
            continue
        item = PurePosixPath(path).stem
        require(mode == "100644" and (rev or third == "0") and path == filename(item),
                f"invalid or unmerged assignment {path}")
        blobs[item] = third if rev else second
    require(blobs, f"no assignment records in {ROOT}")
    raw = git(repo, "cat-file", "--batch", data=("\n".join(blobs.values()) + "\n").encode())
    offset, tasks = 0, {}
    for item in blobs:
        end = raw.index(b"\n", offset)
        size = int(raw[offset:end].split()[-1])
        offset = end + 1
        try:
            tasks[item] = json.loads(raw[offset:offset+size], object_pairs_hook=unique_fields)
        except ValueError as error:
            raise ValueError(f"{item}: {error}") from error
        offset += size + 1
    validate(tasks)
    return dict(sorted(tasks.items(), key=lambda pair: (pair[1]["rank"], pair[0])))


def text(value):
    return isinstance(value, str) and value.isprintable() and value and value == value.strip()


def path_ok(path):
    if not text(path) or path.startswith(("/", "-", "~")) or re.search(r"[\\*?\[\]{},\x60]", path):
        return False
    return all(part not in ("", ".", "..", ".git") and part == part.strip()
               for part in path.removesuffix("/").split("/"))


def validate_record(r):
    require(isinstance(r, dict), "expected an object")
    require(not set(r) - FIELDS, f"unknown fields {sorted(set(r) - FIELDS)}")
    for key in ("title", "goal", "accept", "state", "handoff"):
        require(text(r.get(key)), f"missing or invalid {key}")
    for key in ("next", "suits", "completed_by", "owner", "mode", "risk", "after"):
        require(key not in r or text(r[key]), f"invalid {key}")
    require(type(r.get("rank")) is int and r["rank"] >= 0, "invalid rank")
    require(re.fullmatch(r"docs/handoffs/[\w-]+\.md", r["handoff"])
            and r["handoff"].split("/")[-1] not in {"ACTIVE.md", "assignments.md", "README.md"},
            "invalid handoff")
    needs = r.get("needs", [])
    require(isinstance(needs, list) and all(n in NEEDS for n in needs)
            and len(set(needs)) == len(needs), f"invalid machine requirements {needs!r}")
    state = r["state"]
    require(state in (*LIVE, "open", "waiting", "blocked", "done"), "invalid state")
    require("risk" not in r or r["risk"] in RISKS, "unknown review area")
    require("after" not in r or state == "waiting", "only waiting items can have a dependency")
    if state in ("blocked", "waiting"):
        require("next" in r, "explain the wait in next")
    if state in LIVE:
        require(re.fullmatch(NAME, r.get("owner", "")), "missing or invalid owner")
        require(r.get("mode") in ("manual", "watcher"), "missing or invalid mode")
    else:
        require(not {"owner", "mode", "run", "paths"}.intersection(r), "inactive claim fields")
    if state == "reserved":
        require(r["mode"] == "watcher", "reservations are for the watcher")
    if r.get("mode") == "watcher":
        run = r.get("run")
        require(isinstance(run, dict) and set(run) == {"token", "clone", "base"}
                and all(text(v) for v in run.values())
                and re.fullmatch("[A-Za-z0-9]{8,64}", run["token"])
                and re.fullmatch("[0-9a-f]{64}", run["clone"])
                and re.fullmatch(REV, run["base"]), "invalid watcher identity")
    else:
        require("run" not in r, "manual work cannot inherit a watcher token")
    if state == "claimed":
        paths = r.get("paths")
        require(isinstance(paths, list) and paths and all(path_ok(p) for p in paths),
                "claim requires explicit repository-relative paths, one per entry")
        require(len(set(p.rstrip("/") for p in paths)) == len(paths), "duplicate path")
    else:
        require("paths" not in r, "only adopted claims have paths")
    for field, keys in (("checkpoint", {"revision", "checks"}), ("review", {"revision", "by", "summary"})):
        if field in r:
            info = r[field]
            require(isinstance(info, dict) and set(info) == keys and all(map(text, info.values()))
                    and re.fullmatch(REV, info["revision"]), f"invalid {field}")
    if state == "done":
        require("checkpoint" in r and re.fullmatch(NAME, r.get("completed_by", "")),
                "completion requires a verified revision and attribution")
        if "risk" in r:
            require("review" in r and r["review"]["revision"] == r["checkpoint"]["revision"],
                    "record independent review of the verified revision first")
    else:
        require("completed_by" not in r, "only completed work has completed_by")
    if "review" in r:
        require(r["review"]["by"].casefold() not in
                {r.get("owner", "").casefold(), r.get("completed_by", "").casefold()},
                "reviewer must be independent")


def validate(tasks):
    files, owners = {}, {}
    for item, record in tasks.items():
        filename(item)
        try:
            validate_record(record)
        except ValueError as error:
            raise ValueError(f"{item}: {error}") from error
        if record["state"] not in LIVE:
            continue
        owner = record["owner"]
        require(owner not in owners, f"{owner} already owns {owners.get(owner)}")
        owners[owner] = item
        for path in [*record.get("paths", []), record["handoff"]]:
            files.setdefault(PurePosixPath(path), set()).add(item)
    for path, items in files.items():
        overlap = items.copy()
        for parent in path.parents:
            overlap.update(files.get(parent, ()))
        require(len(overlap) == 1, f"{path} claimed by {', '.join(sorted(overlap))}")
    for item in tasks:
        seen = {item}
        while "after" in tasks[item]:
            item = tasks[item]["after"]
            require(item in tasks, f"unknown dependency {item}")
            require(item not in seen, f"dependency cycle at {item}")
            seen.add(item)


def silent(repo, rev, tasks, now=None):
    """Live items whose owner shows no work at rev for CLAIM_HOURS.

    Work is a commit that names the item in its subject, is signed by the owner,
    or touches the record or its handoff. A shallow clone can only make work
    look more recent, so it never ends a claim early.
    """
    live = {item: r for item, r in tasks.items() if r["state"] in LIVE}
    if not live:
        return []
    cutoff = int((time.time() if now is None else now) - CLAIM_HOURS * 3600)
    log = git(repo, "log", f"--since=@{cutoff}", "--format=%s%x00%B%x00", rev).decode(errors="replace").split("\0")
    named, signed = set(), set()
    for subject, body in zip(log[::2], log[1::2]):
        named.update(re.findall(ID, subject))
        signed.update(name.strip() for name in re.findall(r"^Agent:[ \t]*(.+)$", body, re.M))
    return [item for item, r in live.items()
            if item not in named and r["owner"] not in signed
            and not git(repo, "log", "-1", f"--since=@{cutoff}", "--format=%h", rev, "--", filename(item), r["handoff"])]


def lapse(r):
    """End a claim. The text has no date, so two agents releasing it at once agree."""
    owner = r.pop("owner")
    if r["state"] == "reserved":
        r["state"] = "open"
    else:
        r["state"] = "waiting"
        r["next"] = f"Claim by {owner} lapsed. " + r.get("next", "Read Left in the handoff.")
    for key in ("mode", "paths", "run"):
        r.pop(key, None)


def state(tasks, item):
    r = tasks[item]
    if "after" in r and tasks[r["after"]]["state"] == "done":
        return "open"
    return r["state"]


def activity(r):
    if r["state"] == "reserved":
        return "pending watcher adoption"
    parts = []
    if "checkpoint" in r:
        check = r["checkpoint"]
        parts.append(f"{check['revision'][:8]} {check['checks']}")
    if "risk" in r:
        review = r.get("review")
        parts.append(f"{r['risk']} review " + (f"by {review['by']} at {review['revision'][:8]}"
                                              if review else "pending"))
    if "next" in r:
        parts.append("next " + r["next"])
    return " · ".join(parts)
