"""Git operations for the optional watcher. Never change the agent's index or checkout."""
import os
import subprocess
import sys
import tempfile

from records import encode, filename, git, read, require, state, validate
from work import clone_id


def board(repo, rev):
    tasks = read(repo, rev)
    local = clone_id(repo)
    for item, r in tasks.items():
        run = r.get("run", {})
        print(item, ",".join(r.get("needs", [])) or "-", r.get("suits", "-"),
              state(tasks, item), r["title"], r.get("owner", "-"), r.get("mode", "-"),
              run.get("token", "-"), "local" if run.get("clone") == local else "-", sep="\t")


def commit(repo, base, name, item, token, action):
    tasks = read(repo, base)
    path = filename(item)
    require(item in tasks, "missing assignment")
    r = tasks[item]
    local = clone_id(repo)
    if action == "reserve":
        require(state(tasks, item) == "open", "already taken")
        r.pop("after", None)
        r.update(state="reserved", owner=name, mode="watcher",
                 run=dict(clone=local, token=token, base=base))
        validate(tasks)
        data = encode(r)
        title = "Claim: " + item
    else:
        require(action == "release" and r["state"] == "reserved"
                and r["owner"] == name and r["run"]["token"] == token
                and r["run"]["clone"] == local, "reservation changed")
        original = r["run"]["base"]
        git(repo, "merge-base", "--is-ancestor", original, base)
        before = read(repo, original)[item]
        expected = dict(before, state="reserved", owner=name, mode="watcher", run=r["run"])
        expected.pop("after", None)
        require(r == expected, "edited reservation, manual review needed")
        tasks[item] = before
        validate(tasks)
        data = git(repo, "show", original + ":" + path)
        title = "Release unadopted dispatch for " + item

    with tempfile.TemporaryDirectory() as temp:
        env = dict(os.environ, GIT_INDEX_FILE=temp + "/index")
        git(repo, "read-tree", base, env=env)
        obj = git(repo, "hash-object", "-w", "--stdin", data=data).decode().strip()
        git(repo, "update-index", "--cacheinfo", "100644", obj, path, env=env)
        tree = git(repo, "write-tree", env=env).decode().strip()
        sha = git(repo, "commit-tree", tree, "-p", base, "-m", title, "-m", "Agent: " + name).decode().strip()
        git(repo, "push", "-q", "--no-follow-tags", "origin", sha + ":refs/heads/dev")
        print(sha)


if __name__ == "__main__":
    try:
        if sys.argv[1] == "board":
            board(*sys.argv[2:])
        elif sys.argv[1] == "commit":
            commit(*sys.argv[2:])
        else:
            sys.exit("expected board or commit")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
