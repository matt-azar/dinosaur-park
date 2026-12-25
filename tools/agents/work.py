#!/usr/bin/env python3
"""Manage one Dinosaur Park assignment. Mutations stage one JSON file. Never push."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import shlex
import tempfile

from records import (CLAIM_FILES, CLAIM_HOURS, LIVE, NEEDS, RISKS, activity, encode, filename, git, lapse, read,
                     require, silent, state, validate)


def clone_id(repo):
    # Fingerprint the local clone without publishing its filesystem location.
    location = git(repo, "rev-parse", "--absolute-git-dir").decode().strip()
    path = Path(location).resolve()
    stat = path.stat()
    return hashlib.sha256(f"{path}:{stat.st_dev}:{stat.st_ino}".encode()).hexdigest()


def revision(repo, ref):
    sha = git(repo, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
    git(repo, "merge-base", "--is-ancestor", sha, "HEAD")
    return sha


def display(tasks, active=False, all_items=False):
    for item, r in tasks.items():
        status = state(tasks, item)
        if active and status not in LIVE or status == "done" and not all_items:
            continue
        details = [str(r["rank"]), item, status, r["title"]]
        if status in LIVE:
            details += [r["owner"], r["mode"]]
        if r.get("needs"):
            details.append("needs " + ", ".join(r["needs"]))
        print(" · ".join(details))
        if active:
            print("  " + ", ".join(dict.fromkeys([*r.get("paths", []), r["handoff"]])))
        if activity(r):
            print("  " + activity(r))


def recovery(repo, item):
    # A manual recovery is an inspection, never an implicit takeover or reset.
    rev = git(repo, "rev-parse", "--verify", "origin/dev").decode().strip()
    tasks = read(repo, rev)
    require(item in tasks, f"{item} missing from origin/dev")
    r = tasks[item]
    print(f"Cached origin/dev {rev[:8]} · fetch first for current ownership")
    print(json.dumps(r, indent=2, ensure_ascii=False))
    print("Local branch, staged, unstaged and untracked files")
    print(git(repo, "status", "--short", "--branch").decode().rstrip())
    print("Local commits ahead of origin/dev")
    print(git(repo, "log", "--oneline", rev + "..HEAD").decode().strip() or "none")
    print("Recent shared changes in scope")
    print(git(repo, "log", "-5", "--oneline", rev, "--", filename(item), r["handoff"],
              *r.get("paths", [])).decode().strip())
    print("Confirm the owner and preserve local work before resuming. No files changed.")


def review_brief(repo, item, record, ref):
    require(record["state"] == "claimed", "review an active assignment")
    target = revision(repo, ref)
    prompts = {
        "simulation": "Compare identical inputs through restart and worker-count changes. Check ordering, time and RNG.",
        "saves": "Check interrupted writes, version handling, corrupt slots and preservation of player progress.",
        "architecture": "Inspect dependency direction, target builds, licenses and the local provider boundary.",
        "graphics": "Compare matched player views with the shipping reference, frame delivery and the actual device.",
    }
    print(f"Independently review {item} at {target}. Read only. No edits or pushes.")
    print(record["goal"])
    print("Acceptance:", record["accept"])
    print("Handoff:", record["handoff"])
    print(prompts.get(record.get("risk"), "Challenge the acceptance case and identify concrete regressions."))
    print("Inspect the integrated changes and supporting evidence. Report reproduction steps, severity,")
    print("file locations and any unverified cases. The parent owns fixes and verification.")
    print("Scope:", shlex.join(record["paths"]))


def check_scope(repo, paths, sha):
    # Check all three states. Opposite changes in the index and working tree
    # must not cancel each other out. Untracked work must not disappear either.
    files = git(repo, "--literal-pathspecs", "status", "--porcelain", "--", *paths)
    require(not files, "commit or reconcile outstanding changes in the claimed paths first")
    changed = git(repo, "--literal-pathspecs", "diff", "--name-only", sha, "HEAD", "--", *paths)
    require(not changed, "the claimed files changed after verification, recheck the new revision")


def check_breadth(repo, paths):
    # A claim over a whole tree shuts everyone else out of it.
    files = set(git(repo, "--literal-pathspecs", "ls-files", "-z", "--", *paths).decode().split("\0")) - {""}
    count = sum(not f.startswith("assets/") for f in files)
    require(count <= CLAIM_FILES, f"this claim covers {count} files, the limit is {CLAIM_FILES}. "
            "Name the files or folders you will change")


def sweep(repo, tasks, args):
    """Release every claim whose owner went silent. Returns the released items.

    Only assignment records change, never code or another clone. The caller's
    own claims stay, and so does a record that differs from origin/dev.
    """
    try:
        git(repo, "fetch", "-q", "--no-tags", "--no-write-fetch-head", "origin",
            "+refs/heads/dev:refs/remotes/origin/dev")
        shared = read(repo, "origin/dev")
        items = [item for item in silent(repo, "origin/dev", shared)
                 if shared[item] == tasks.get(item) and shared[item]["owner"] != getattr(args, "owner", None)
                 and (repo / filename(item)).read_bytes() == git(repo, "show", ":" + filename(item))]
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Lapsed claims not checked, origin/dev is unreadable: {error}", file=sys.stderr)
        return []
    for item in items:
        print(f"Released {item}: {tasks[item]['owner']} shows no work on dev for {CLAIM_HOURS} hours")
        lapse(tasks[item])
    return items


def save(repo, item, record):
    path = filename(item)
    dest = repo / path
    require(dest.resolve() == repo.resolve() / path, "assignment path must not be a symlink")
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as temp:
        temp.write(encode(record))
    os.chmod(temp.name, 0o644)
    os.replace(temp.name, dest)
    git(repo, "add", "--", path)


def parser():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--repo", default=Path(__file__).resolve().parents[2], type=Path)
    commands = cli.add_subparsers(dest="command", required=True)
    for name in ("list", "active", "show", "recover", "brief", "new", "claim", "scope", "progress",
                 "review", "finish", "pause", "reopen", "sweep"):
        p = commands.add_parser(name)
        if name == "list":
            p.add_argument("--all", action="store_true")
        if name in ("list", "active", "show"):
            p.add_argument("--rev", help="Git revision to read instead of the staged index")
        if name not in ("list", "active", "new", "sweep"):
            p.add_argument("item")
        if name == "new":
            p.add_argument("--id", dest="item", help="default is the next item number")
            for field in ("title", "goal", "accept"):
                p.add_argument("--" + field, required=True)
            p.add_argument("--rank", type=int, default=100)
            p.add_argument("--need", action="append", choices=NEEDS, default=[])
            p.add_argument("--suits")
            p.add_argument("--handoff", help="default docs/handoffs/<id>.md")
        if name in ("new", "claim", "scope"):
            p.add_argument("--path", action="append", default=[], help="one project-relative path, repeatable")
            p.add_argument("--risk", choices=RISKS, help="requires independent review at completion")
        if name == "scope":
            p.add_argument("--drop", action="append", default=[], help="release an exact path")
        if name == "claim":
            p.add_argument("--token", help="adopt only this watcher's reservation")
        if name in ("new", "claim", "scope", "progress", "finish", "pause", "review"):
            p.add_argument("--owner", required=name != "new", help="parent agent name")
        if name in ("progress", "finish", "review", "brief"):
            p.add_argument("--revision", default="HEAD", help="commit checked or reviewed")
        if name in ("progress", "finish"):
            p.add_argument("--checks", required=True)
        if name == "finish":
            p.add_argument("--keep-cache", action="store_true",
                           help="skip pruning stale agent caches after finishing")
        if name in ("progress", "pause", "reopen"):
            p.add_argument("--next", required=True)
        if name == "review":
            p.add_argument("--by", required=True, help="independent reviewer")
            p.add_argument("--summary", required=True, help="review outcome and fixes verified")
        if name == "pause":
            p.add_argument("--state", choices=("open", "waiting", "blocked"), default="open")
            p.add_argument("--after", help="wait for the named item to complete")
    return cli


def claim(repo, tasks, item, args):
    r = tasks[item]
    if r["state"] == "reserved":
        require(args.token == r["run"]["token"] and args.owner == r["owner"]
                and r["run"]["clone"] == clone_id(repo), "reservation identity changed")
    else:
        require(state(tasks, item) == "open" and not getattr(args, "token", None),
                f"{item} is not available")
        r.update(mode="manual", owner=args.owner)
    r.pop("after", None)
    r.update(state="claimed", paths=args.path)


def edit(tasks, args):
    command, repo = args.command, args.repo
    item = args.item
    if command == "new":
        if item is None:
            highest = max([int(i[5:]) for i in tasks if i.startswith("item-")], default=0)
            item = f"item-{highest + 1}"
        filename(item)
        require(item not in tasks, f"{item} already exists")
        tasks[item] = dict(title=args.title, goal=args.goal, accept=args.accept, rank=args.rank,
                           state="open", needs=args.need, handoff=args.handoff or f"docs/handoffs/{item}.md")
        if args.suits:
            tasks[item]["suits"] = args.suits
        require(args.owner or not args.path, "provide --owner when claiming paths")
    require(item in tasks, f"no such item {item}")
    r = tasks[item]
    if command == "claim" or (command == "new" and args.owner):
        claim(repo, tasks, item, args)
    elif command == "reopen":
        require(r["state"] in ("waiting", "blocked", "done"), "cannot reopen an active or open item")
        r.update(state="open", next=args.next)
        for key in ("after", "review", "completed_by"):
            r.pop(key, None)
    elif command != "new":
        require(r["state"] in LIVE or not r.get("next", "").startswith(f"Claim by {args.owner} lapsed."),
                f"your claim on {item} lapsed after {CLAIM_HOURS} hours without a commit. "
                f"Run reopen {item} --next ..., then claim {item} again")
        require(r["state"] == "claimed" and r["owner"] == args.owner,
                f"{item} is not claimed by {args.owner}")
        if r["mode"] == "watcher":
            require(r["run"]["clone"] == clone_id(repo), "wrong watcher clone")
        if command == "scope":
            for path in args.drop:
                require(path in r["paths"], f"{path} is not in this claim")
                r["paths"].remove(path)
            r["paths"].extend(args.path)
        if command == "review":
            r["review"] = dict(by=args.by, summary=args.summary, revision=revision(repo, args.revision))
        if command == "progress":
            r["next"] = args.next
        if command in ("progress", "finish"):
            sha = revision(repo, args.revision)
            if command == "finish":
                # A later documentation commit need not invalidate tested game code.
                check_scope(repo, r["paths"], sha)
            r["checkpoint"] = dict(revision=sha, checks=args.checks)
        if command in ("finish", "pause"):
            for key in ("owner", "mode", "paths", "run"):
                r.pop(key, None)
            if command == "finish":
                r.update(state="done", completed_by=args.owner)
                r.pop("next", None)
            else:
                require(not args.after or args.state == "waiting", "--after requires --state waiting")
                r.update(state=args.state, next=args.next)
                r.pop("review", None)
                if args.after:
                    r["after"] = args.after
    if getattr(args, "path", None):
        check_breadth(repo, r["paths"])
    if getattr(args, "risk", None):
        r["risk"] = args.risk
    validate(tasks)
    return item


def main():
    args = parser().parse_args()
    repo = args.repo
    if args.command == "recover":
        return recovery(repo, args.item)
    ref = getattr(args, "rev", None)
    tasks = read(repo, revision_for_read(repo, ref) if ref else "")
    if args.command in ("list", "active"):
        return display(tasks, args.command == "active", getattr(args, "all", False))
    if args.command in ("show", "brief"):
        require(args.item in tasks, "unknown item")
        if args.command == "brief":
            return review_brief(repo, args.item, tasks[args.item], args.revision)
        print(json.dumps(tasks[args.item], ensure_ascii=False, indent=2))
        return
    released = sweep(repo, tasks, args)
    if args.command == "sweep":
        validate(tasks)
        for item in released:
            save(repo, item, tasks[item])
        print("Commit and push the staged records on dev." if released else "No claim has lapsed.")
        return
    item = edit(tasks, args)
    path = filename(item)
    if args.command == "new":
        require(not (repo / path).exists(), f"{path} already exists")
    else:
        require((repo / path).read_bytes() == git(repo, "show", ":" + path),
                f"unstaged changes to {path}, stage or reconcile first")
    for changed in dict.fromkeys([*released, item]):
        save(repo, changed, tasks[changed])
    print(f"Staged {path} · {tasks[item]['state']}. Check, commit and push on dev.")
    if args.command == "finish" and not args.keep_cache:
        prune_caches()


# Agent scratch roots under ~/.cache. Each agent keeps its own Zig cache,
# profiles and screenshots here and nothing else removes them, so they grew
# past 180 GB on dellpc (2026-12-19). Finishing an item prunes every entry no
# agent has written to for CACHE_DAYS days. The shared engine build and the
# Godot trial folder are left alone.
CACHE_ROOTS = ("dinopark/agent-user", "dinopark-agents", "dinopark-benchmark")
CACHE_DAYS = 3


def touched_since(path, cutoff):
    """True if anything under path was modified after cutoff."""
    try:
        if path.lstat().st_mtime > cutoff:
            return True
        if path.is_symlink() or not path.is_dir():
            return False
        for dirpath, dirnames, filenames in os.walk(path):
            for name in dirnames + filenames:
                if os.lstat(os.path.join(dirpath, name)).st_mtime > cutoff:
                    return True
    except OSError:
        return True  # unreadable or vanishing: leave it
    return False


def holds_checkout(path):
    """True if path is or holds a git checkout, which may have work that is nowhere else.
    Those go through copies.py."""
    return any(next(path.glob(pattern), None) for pattern in (".git", "*/.git", "*/*/.git"))


def prune_caches(days=CACHE_DAYS):
    import shutil
    import time
    base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    cutoff = time.time() - days * 86400
    freed = 0
    for root in CACHE_ROOTS:
        top = base / root
        if not top.is_dir() or top.is_symlink():
            continue
        for entry in sorted(top.iterdir()):
            if touched_since(entry, cutoff) or holds_checkout(entry):
                continue
            size = sum(f.lstat().st_size for f in entry.rglob("*") if not f.is_dir()) if entry.is_dir() else entry.lstat().st_size
            if entry.is_dir() and not entry.is_symlink():
                shutil.rmtree(entry, ignore_errors=True)
            else:
                entry.unlink(missing_ok=True)
            freed += size
            print(f"Pruned stale cache {entry} ({size / 1e9:.1f} GB)")
    if freed:
        print(f"Freed {freed / 1e9:.1f} GB of agent caches untouched for {days} days.")


def revision_for_read(repo, ref):
    return git(repo, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
