"""Times GDScript functions in a COPY of the project (never the repository itself).

    cp -a . /tmp/prof && python3 tools/profile/instrument.py /tmp/prof [ONLY_REGEX]
    cd /tmp/prof && godot --headless --path . --import
    godot --headless --path . --fixed-fps 60 -- --showcase --crowd=1000 --framecost=1500

Every top-level function is renamed NAME__r and a wrapper of the old name times
it (functions with await or super, and _init, are left alone). `--framecost=N`
then prints PROF lines (own time, by function) and PROFINCL lines (time with
what it calls) in ms a frame, counted from frame 300.

Wrapping everything roughly doubles the frame time and overstates small
functions called thousands of times a frame, so use the full pass to find
names and a second copy with ONLY_REGEX (matched against "world/terrain.gd:vh")
for figures: a few dozen wrapped functions cost under 10%. Run it once a copy.
See docs/concepts/performance.md (profiling)."""
import os, re, sys
root = sys.argv[1]
only = re.compile(sys.argv[2]) if len(sys.argv) > 2 else None
SKIP = {"_init", "_static_init"}
names = []
FUNC = re.compile(r'^(static\s+)?func\s+([A-Za-z_]\w*)\s*\(')

def split_params(s):
    out, depth, cur, q = [], 0, "", None
    for ch in s:
        if q:
            cur += ch
            if ch == q: q = None
            continue
        if ch in "\"'": q = ch; cur += ch; continue
        if ch in "([{": depth += 1
        if ch in ")]}": depth -= 1
        if ch == "," and depth == 0:
            out.append(cur); cur = ""
        else:
            cur += ch
    if cur.strip(): out.append(cur)
    return out

def process(path, rel):
    src = open(path).read().split("\n")
    out, wrappers, i = [], [], 0
    while i < len(src):
        line = src[i]
        m = FUNC.match(line)
        if not m:
            out.append(line); i += 1; continue
        # gather signature to the colon at depth 0 after the closing paren
        sig_lines = [line]; j = i
        text = line
        while True:
            depth = 0; end = None; q = None
            for k, ch in enumerate(text):
                if q:
                    if ch == q: q = None
                    continue
                if ch in "\"'": q = ch; continue
                if ch in "([{": depth += 1
                if ch in ")]}":
                    depth -= 1
                    if depth == 0 and end is None: end = k
            if end is not None: break
            j += 1; sig_lines.append(src[j]); text += "\n" + src[j]
        # body: following lines until next col-0 code line
        k = j + 1
        body = []
        while k < len(src):
            l = src[k]
            if l.strip() and not l[0].isspace() and not l.startswith("#"):
                break
            body.append(l); k += 1
        name = m.group(2)
        static = bool(m.group(1))
        open_p = text.index("(", m.start(2))
        params = text[open_p + 1:end]
        after = text[end + 1:]
        rm = re.match(r'\s*->\s*([^:]+?)\s*:', after)
        ret = rm.group(1).strip() if rm else None
        first_body = text[end+1:]
        bodytxt = first_body + "\n" + "\n".join(body)
        ok = name not in SKIP and "await" not in bodytxt and "super(" not in bodytxt and "..." not in params \
             and (only is None or only.search(rel + ":" + name))
        # super.name( calls inside a body need the parent's original name: leave them
        if re.search(r'\bsuper\.' , bodytxt): ok = False
        if not ok:
            out.extend(sig_lines); out.extend(body); i = k; continue
        pid = len(names); names.append(rel + ":" + name)
        new = text.replace("func " + name, "func " + name + "__r", 1)
        out.extend(new.split("\n")); out.extend(body)
        pnames = []
        for p in split_params(params):
            p = p.strip()
            if not p: continue
            pnames.append(re.match(r'([A-Za-z_]\w*)', p).group(1))
        call = "%s__r(%s)" % (name, ", ".join(pnames))
        head = "%sfunc %s(%s)%s:" % ("static " if static else "", name, params, " -> " + ret if ret else "")
        if ret == "void":
            w = [head, "\tvar _pt := Prof.push()", "\t" + call, "\tProf.pop(%d, _pt)" % pid]
        else:
            w = [head, "\tvar _pt := Prof.push()", "\tvar _pr = " + call, "\tProf.pop(%d, _pt)" % pid, "\treturn _pr"]
        wrappers.append("\n".join(w))
        i = k
    if wrappers:
        txt = "\n".join(out).rstrip("\n") + "\n\n\n" + "\n\n\n".join(wrappers) + "\n"
        open(path, "w").write(txt)

for d, _, fs in os.walk(os.path.join(root, "scripts")):
    for f in fs:
        if f.endswith(".gd") and f != "prof.gd":
            p = os.path.join(d, f)
            process(p, os.path.relpath(p, os.path.join(root, "scripts")))

prof = '''class_name Prof
## Timing of every wrapped function (made by the profiling instrumenter).
static var total := PackedInt64Array()
static var selft := PackedInt64Array()
static var calls := PackedInt64Array()
static var stack := PackedInt64Array()
static var frames := 0
const NAMES := %s

static func _static_init() -> void:
	reset()

static func reset() -> void:
	total.resize(NAMES.size()); total.fill(0)
	selft.resize(NAMES.size()); selft.fill(0)
	calls.resize(NAMES.size()); calls.fill(0)
	frames = 0

static func push() -> int:
	stack.append(0)
	return Time.get_ticks_usec()

static func pop(id: int, t0: int) -> void:
	var el := Time.get_ticks_usec() - t0
	var n := stack.size()
	var child := stack[n - 1]
	stack.resize(n - 1)
	if n > 1:
		stack[n - 2] += el
	total[id] += el
	selft[id] += el - child
	calls[id] += 1

static func dump(label: String) -> void:
	var f := maxf(1.0, frames)
	var idx := range(NAMES.size())
	idx.sort_custom(func(a: int, b: int) -> bool: return selft[a] > selft[b])
	print("PROF %%s frames=%%d" %% [label, frames])
	for i: int in idx.slice(0, 80):
		if calls[i] == 0:
			break
		print("PROF self=%%7.3f incl=%%7.3f ms/frame calls=%%9.1f/frame  %%s" %% [selft[i] / 1000.0 / f, total[i] / 1000.0 / f, calls[i] / f, NAMES[i]])
	var idx2 := range(NAMES.size())
	idx2.sort_custom(func(a: int, b: int) -> bool: return total[a] > total[b])
	for i: int in idx2.slice(0, 60):
		print("PROFINCL incl=%%7.3f ms/frame calls=%%9.1f/frame  %%s" %% [total[i] / 1000.0 / f, calls[i] / f, NAMES[i]])
''' % repr(names).replace("'", '"')
open(os.path.join(root, "scripts", "prof.gd"), "w").write(prof)
# The hooks in main.gd: count frames, start again at frame 300, print at the end.
p = os.path.join(root, "scripts", "main.gd")
m = open(p).read()
for a, b in [
    ("\t\tif _frame == 300:\n\t\t\t_frame_ms_sum = 0.0", "\t\tif _frame == 300:\n\t\t\tProf.reset()\n\t\t\t_frame_ms_sum = 0.0"),
    ("\t\t\tprint(\"FRAMECOST frames", "\t\t\tProf.dump(\"run\")\n\t\t\tprint(\"FRAMECOST frames"),
    ("\tif _args.has(\"framecost\"):\n", "\tif _args.has(\"framecost\"):\n\t\tProf.frames += 1\n"),
]:
    assert a in m, "main.gd changed: update the hooks in instrument.py"
    m = m.replace(a, b, 1)
open(p, "w").write(m)
print("wrapped", len(names))
