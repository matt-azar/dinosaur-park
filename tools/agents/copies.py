#!/usr/bin/env python3
"""Extra working copies of the repository, limited so they can't fill the disk.

  tools/agents/copies.py get NAME [--from REV]  Make a copy at REV (origin/dev) and print its path.
                                                Asked again, it prints the same path
  tools/agents/copies.py list                   Every copy, and what keeps it from being removed
  tools/agents/copies.py done NAME              Remove your copy. Refuses while it holds anything
                                                that is not on GitHub, or a program runs in it
  tools/agents/copies.py clean                  Remove copies made here and untouched for 3 days, by
                                                the same rules. `get` does this too

At most 4 copies exist at once on a machine, whoever made them and however. A
parent agent's own clone (~/Projects/dinosaur-park-codex) and Matt's checkout do
not count. Copies are detached git worktrees in ~/.cache/dinopark-copies. Copies
made another way are counted and listed but never removed.

It also refuses when the disk is too full. On btrfs df is not enough: once all
space is reserved, btrfs's own records can't grow and every write fails, even
with 50 GB free. That stopped dellpc on 2026-12-25.
"""
import argparse
import fcntl
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
HOME = Path(os.environ.get("DINOPARK_COPIES") or Path.home() / ".cache/dinopark-copies").resolve()
# Where agents and compare.sh made copies before this existed.
OLDER = ("dinopark-bench/worktrees/*", "dinopark-bench/*", "dinopark-agents/*", "dinopark-agents/*/*", "dinopark/*")
MOST = 4
STALE_DAYS = 3
MARK = "dinopark-copy.json"  # In the copy's own git folder. Only a copy with one is ever removed.
GB = 1024 ** 3
NEED = 5  # GB for a copy and its build
KEEP_FREE = 10  # GB left for files afterwards
KEEP_RECORDS = 3  # GB btrfs's records must still be able to grow
REMADE = (".zig-cache/", "zig-out/", "__pycache__/", ".godot/", "bin/", ".ruff_cache/")  # ignored files a build makes again
UNFINISHED = ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply", "BISECT_LOG")


def git(folder, *arguments, check=True):
    environment = {k: v for k, v in os.environ.items() if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")}
    environment["GIT_OPTIONAL_LOCKS"] = "0"  # looking at a copy must not make it seem touched
    result = subprocess.run(["git", "-C", str(folder), *arguments], capture_output=True, text=True, env=environment)
    if check and result.returncode:
        sys.exit(f"git {' '.join(arguments)} failed in {folder}:\n{result.stderr.strip()}")
    return result


class Copy:
    def __init__(self, path):
        self.path = path
        found = git(path, "rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir", check=False)
        self.git, self.common = map(Path, found.stdout.splitlines()) if found.returncode == 0 else (None, None)
        self.ours = bool(self.git) and path.parent == HOME and (self.git / MARK).is_file()

    def touched(self):
        newest = max(f.stat().st_mtime for f in (self.git / MARK, self.git / "index", self.git / "HEAD") if f.exists())
        for folder, folders, files in os.walk(self.path):
            for name in folders + files:
                try:
                    newest = max(newest, os.lstat(os.path.join(folder, name)).st_mtime)
                except OSError:
                    pass
        return newest

    def user(self):
        """A program working in the copy, or None."""
        inside = lambda text: text == str(self.path) or text.startswith(f"{self.path}/")
        for process in Path("/proc").glob("[0-9]*"):
            try:
                if process.name == str(os.getpid()) or process.stat().st_uid != os.getuid():
                    continue
                folder = os.readlink(process / "cwd")
                words = (process / "cmdline").read_bytes().decode(errors="replace").split("\0")
            except OSError:
                continue
            if inside(folder) or any(inside(word.rpartition("=")[2]) for word in words):
                return f"process {process.name} ({' '.join(words).strip()[:60]})"
        return None

    def unpublished(self):
        """How many commits are nowhere on GitHub, or None if git can't tell. One that a
        parent rebased or picked onto dev counts as published."""
        ahead = git(self.path, "rev-list", "--parents", "HEAD", "--not", "--remotes=origin", check=False)
        if ahead.returncode:
            return None
        commits = [line.split() for line in ahead.stdout.splitlines()]
        if not commits or any(len(c) > 2 for c in commits):  # a merge can hold edits of its own
            return len(commits)
        new = git(self.path, "cherry", "origin/dev", "HEAD", check=False)
        return None if new.returncode else sum(line.startswith("+") for line in new.stdout.splitlines())

    def keeps(self):
        """Everything that would be lost or disturbed if the copy went. Fetch first."""
        if self.git is None:
            return ["git can't read it"]
        reasons = []
        if (self.git / "locked").exists():
            reasons.append("it is locked")
        status = git(self.path, "status", "--porcelain", "--ignored=matching", "--untracked-files=all", check=False)
        if status.returncode:
            reasons.append("git can't read its state")
        lines = status.stdout.splitlines()
        changed = [line[3:] for line in lines if not line.startswith("!! ")]
        if changed:
            reasons.append(f"{len(changed)} uncommitted files, such as {changed[0]}")
        ignored = [line[3:] for line in lines if line.startswith("!! ")]
        ignored = [f for f in ignored if not any(f"/{part}" in f"/{f}" for part in REMADE)]
        if ignored:
            reasons.append(f"ignored files that are nowhere else, such as {ignored[0]}")
        hidden = [f for f in git(self.path, "ls-files", "-v", check=False).stdout.splitlines() if f[0].islower() or f[0] == "S"]
        if hidden:
            reasons.append(f"git ignores changes to {len(hidden)} files, such as {hidden[0][2:]}")
        ahead = self.unpublished()
        if ahead is None:
            reasons.append("git can't tell what is pushed")
        elif ahead:
            reasons.append(f"{ahead} commits that are not on GitHub")
        if any((self.git / name).exists() for name in UNFINISHED):
            reasons.append("a merge or rebase is unfinished")
        user = self.user()
        if user:
            reasons.append(f"{user} is using it")
        return reasons

    def fetch(self):
        return git(self.path, "fetch", "--quiet", "--prune", "origin", check=False).returncode == 0

    def remove(self):
        # Without --force git looks for changes once more itself.
        git(self.common, "worktree", "remove", str(self.path))


def copies():
    """Every copy on this machine: worktrees of this clone, and what the shared folders hold."""
    found = {}
    listed = git(ROOT, "worktree", "list", "--porcelain").stdout.strip().split("\n\n")
    paths = [Path(block.splitlines()[0].removeprefix("worktree ")) for block in listed[1:] if "\nprunable" not in block]
    for top, patterns in ((HOME, ("*",)), (CACHE, OLDER)):
        for pattern in patterns:
            paths += [p for p in sorted(top.glob(pattern)) if (p / ".git").exists() and (p / "build.zig").exists()]
    for path in paths:
        found.setdefault(path.resolve(), None)
    return [Copy(path) for path in found]


def full(path):
    """Why a copy does not fit on the disk that holds path, or None."""
    disk = os.statvfs(path)
    free = disk.f_bavail * disk.f_frsize / GB
    if free < NEED + KEEP_FREE:
        return f"{free:.1f} GB is free. A copy takes about {NEED} GB, and {KEEP_FREE} GB must stay free."
    try:
        source, kind = subprocess.run(["findmnt", "-nvo", "SOURCE,FSTYPE", "-T", str(path)],
                                      capture_output=True, text=True).stdout.split()
        if kind != "btrfs":
            return None
        folder = next(Path("/sys/fs/btrfs").glob(f"*/devices/{Path(source).resolve().name}")).parent.parent
        number = lambda name: int((folder / "allocation" / name).read_text())
        size = sum(int(f.read_text()) * 512 for f in folder.glob("devices/*/size"))
        unreserved = (size - sum(int(f.read_text()) for f in folder.glob("allocation/*/disk_total"))) / GB
        slack = (number("data/total_bytes") - number("data/bytes_used")) / GB
        total = number("metadata/total_bytes")
        spare = (total - number("metadata/bytes_used") - number("global_rsv_size")) / GB
        records = max(0, spare) + max(0, unreserved - max(0, NEED - slack)) * total / number("metadata/disk_total")
    except (OSError, ValueError, StopIteration, ZeroDivisionError):
        return None
    if records < KEEP_RECORDS:
        return (f"btrfs has only {unreserved:.1f} GB left to reserve, so every write may soon fail although df shows "
                f"{free:.0f} GB free. Matt can fix it with: sudo btrfs balance start -dusage=5 / (then 10, 25 and 50)")
    return None


def clean():
    for copy in copies():
        if copy.ours and time.time() - copy.touched() > STALE_DAYS * 86400 and copy.fetch() and not copy.keeps():
            copy.remove()
            print(f"Removed {copy.path}: untouched for {STALE_DAYS} days and all on GitHub.", file=sys.stderr)


def get(name, start):
    if not name.replace("-", "").replace("_", "").replace(".", "").isalnum() or name.startswith((".", "-")):
        sys.exit(f"'{name}' can't be the name of a copy. Use letters, digits, dots, - and _.")
    path = HOME / name
    if path.exists():
        copy = Copy(path)
        if not copy.ours:
            sys.exit(f"{path} is there, but was not made by copies.py.")
        (copy.git / MARK).touch()
        print(path)
        return
    if git(ROOT, "fetch", "--quiet", "origin", check=False).returncode:
        print("Can't reach GitHub. Using what was fetched last.", file=sys.stderr)
    clean()
    commit = git(ROOT, "rev-parse", "--verify", f"{start}^{{commit}}").stdout.strip()
    others = copies()
    if len(others) >= MOST:
        sys.exit(f"There are {len(others)} copies on this machine, and {MOST} is the most:\n"
                 + "\n".join(f"  {c.path}{'' if c.ours else '  (not made by copies.py)'}" for c in others)
                 + "\nWhat to do: end one of yours with tools/agents/copies.py done NAME, or do the work in your own clone.\n"
                 "One not made by copies.py goes only when whoever made it, or Matt, says so. If those alone fill the\n"
                 "limit, tell Matt and send the output of tools/agents/copies.py list. Never make a copy another way.")
    problem = full(HOME)
    if problem:
        sys.exit(f"The disk is too full for another copy. {problem}\nEnd copies you are done with. If that is not enough, tell Matt.")
    git(ROOT, "worktree", "add", "--quiet", "--detach", str(path), commit)
    copy = Copy(path)
    (copy.git / MARK).write_text(json.dumps({"made": int(time.time()), "from": str(ROOT)}))
    print(f"When you are done with it: tools/agents/copies.py done {name}", file=sys.stderr)
    print(path)


def done(name):
    copy = Copy(HOME / name)
    if not copy.ours:
        sys.exit(f"copies.py made no copy called {name}. Others are left to whoever made them.")
    if not copy.fetch():
        sys.exit("Can't reach GitHub to see what is pushed, so nothing was removed.")
    reasons = copy.keeps()
    if reasons:
        sys.exit(f"{name} stays, because of:\n" + "\n".join(f"  {reason}" for reason in reasons))
    copy.remove()
    print(f"Removed {name}.")


def show():
    found = copies()
    for copy in found:
        print(f"{copy.path}{'' if copy.ours else '  (not made by copies.py, never removed by it)'}")
        for reason in copy.keeps() or ["everything in it is on GitHub, as of the last fetch"]:
            print(f"    {reason}")
    print(f"{len(found)} of at most {MOST} copies")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("get", "list", "done", "clean"))
    parser.add_argument("name", nargs="?")
    parser.add_argument("--from", dest="start", default="origin/dev")
    args = parser.parse_args()
    if (args.command in ("get", "done")) != bool(args.name):
        parser.error(f"{args.command} takes {'a NAME' if args.command in ('get', 'done') else 'no name'}")
    if args.command == "list":
        return show()
    HOME.mkdir(parents=True, exist_ok=True)
    with open(HOME / ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args.command == "get":
            get(args.name, args.start)
        elif args.command == "done":
            done(args.name)
        else:
            clean()


if __name__ == "__main__":
    main()
