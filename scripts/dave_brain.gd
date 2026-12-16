class_name DaveBrain
extends RefCounted
## How the park manager understands a typed question: a small trained model,
## no language model. `classify(text)` says which kind of question it is (an
## intent, see `tools/dave/questions.py`) and which of the game's things it
## names; `Dave` (scripts/dave.gd) then works the answer out from the park.
##
## The model is two files made by `tools/dave/` (never edit them by hand):
##   assets/dave/words.bin  a vector of DIM signed bytes for each of about
##       30,000 words, distilled from a sentence-embedding model (embed.py);
##   assets/dave/head.bin   the intents, the names (species, buildings, staff,
##       projects, studies, dig sites and their nicknames), a classifier with one
##       hidden layer over the averaged word vectors, and test questions with
##       the answers the Python reference gives (build.py).
##
## Reading a question (this must stay the same as tools/dave/brain.py;
## `--asktest` compares the two on the stored test questions):
##   words     lower case, split on anything but letters and digits;
##   spelling  try swapped letters in names and game terms, then a common word
##             one edit away. Limit spelling searches to 4-24 letters.
##   names     the longest run of up to MAX_NAME words that is a known name is
##             noted as [kind, key]; a species name is replaced by "dinosaur";
##   vector    the average of the known words' vectors scaled to length 1,
##             then a 0/1 flag per kind of name found;
##   intent    hidden = max(0, W1 . vector + b1), scores = W2 . hidden + b2,
##             softmax, best.
## Cheap: a table lookup per word and about 49,000 multiplications a question.
## The files are loaded the first time something is asked; `--asktest` prints
## the time a question takes.

const WORDS_PATH := "res://assets/dave/words.bin"
const HEAD_PATH := "res://assets/dave/head.bin"
const MAX_NAME := 4
const LETTERS := "abcdefghijklmnopqrstuvwxyz"
## Rank given to a word that is part of a name but has no vector.
const NAME_RANK := 1 << 29

var loaded := false
var failed := ""            # why loading failed, or ""
var intents: Array[String] = []
var kinds: Array[String] = []
var threshold := 0.45
var tests: Array = []       # [{"q", "intent", "conf"}], from build.py
var word_count := 0
var dim := 0

var _scale := 1.0
var _rank := {}             # word -> row
var _vecs := PackedByteArray()
var _forms := {}            # kind -> {form -> key}
var _name_words := {}
var _vocabulary := {}       # extra terms that share an existing vector
var _species_word := "dinosaur"
var _w1 := PackedFloat32Array()   # hidden x inputs
var _b1 := PackedFloat32Array()
var _w2 := PackedFloat32Array()   # intents x hidden
var _b2 := PackedFloat32Array()
var _inputs := 0
var _hidden := 0


func ensure_loaded() -> bool:
	if loaded:
		return true
	if failed != "":
		return false
	failed = _load()
	loaded = failed == ""
	if not loaded:
		push_warning("Dave: " + failed)
	return loaded


func _load() -> String:
	var f := FileAccess.open(WORDS_PATH, FileAccess.READ)
	if f == null:
		return "cannot open %s" % WORDS_PATH
	if f.get_buffer(7).get_string_from_ascii() != "DAVEW1\n":
		return "%s is not a word table" % WORDS_PATH
	word_count = f.get_32()
	dim = f.get_32()
	_scale = f.get_float()
	var names_len := f.get_32()
	var list := f.get_buffer(names_len).get_string_from_utf8().split("\n")
	if list.size() != word_count:
		return "%s is damaged" % WORDS_PATH
	_rank = {}
	for i in list.size():
		_rank[list[i]] = i
	_vecs = f.get_buffer(word_count * dim)
	if _vecs.size() != word_count * dim:
		return "%s is cut short" % WORDS_PATH
	f = FileAccess.open(HEAD_PATH, FileAccess.READ)
	if f == null:
		return "cannot open %s" % HEAD_PATH
	if f.get_buffer(7).get_string_from_ascii() != "DAVEH2\n":
		return "%s is not a classifier" % HEAD_PATH
	var json_len := f.get_32()
	var parsed: Variant = JSON.parse_string(f.get_buffer(json_len).get_string_from_utf8())
	if not parsed is Dictionary:
		return "%s is damaged" % HEAD_PATH
	var head: Dictionary = parsed
	intents.clear()
	for s: String in head["intents"]:
		intents.append(s)
	kinds.clear()
	for s: String in head["kinds"]:
		kinds.append(s)
	_species_word = String(head["species_word"])
	threshold = float(head["threshold"])
	tests = head["tests"]
	_forms = head["forms"]
	_vocabulary = head.get("vocabulary", {})
	_name_words = {}
	for kind: String in kinds:
		for form: String in _forms[kind]:
			for w in form.split(" "):
				_name_words[w] = true
	_inputs = int(head["inputs"])
	if _inputs != dim + kinds.size():
		return "words.bin and head.bin do not belong together: run tools/dave/build.py"
	_hidden = int(head["hidden"])
	_w1 = f.get_buffer(_hidden * _inputs * 4).to_float32_array()
	_b1 = f.get_buffer(_hidden * 4).to_float32_array()
	_w2 = f.get_buffer(intents.size() * _hidden * 4).to_float32_array()
	_b2 = f.get_buffer(intents.size() * 4).to_float32_array()
	if _w1.size() != _hidden * _inputs or _b1.size() != _hidden or _w2.size() != intents.size() * _hidden or _b2.size() != intents.size():
		return "%s is cut short" % HEAD_PATH
	return ""


## Lower-case words: letters and digits only, apostrophes dropped.
static func split(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for ch in text.to_lower():
		var c := ch.unicode_at(0)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			cur += ch
		elif c == 39 or c == 0x2019:
			pass
		elif cur != "":
			out.append(cur)
			cur = ""
	if cur != "":
		out.append(cur)
	return out


static func _is_number(w: String) -> bool:
	for ch in w:
		var c := ch.unicode_at(0)
		if c < 48 or c > 57:
			return false
	return w != ""


func _known(w: String) -> bool:
	return _rank.has(w) or _name_words.has(w) or _vocabulary.has(w)


func _candidate_rank(c: String) -> int:
	if _rank.has(c):
		return int(_rank[c])
	if _name_words.has(c):
		return NAME_RANK
	return NAME_RANK + 1 if _vocabulary.has(c) else -1


## The commonest known word one edit from `w` (a deletion, a swap of two
## neighbors, a changed or an added letter), or `w` itself.
func correct(w: String) -> String:
	var n := w.length()
	if n < 4 or n > 24 or _is_number(w) or _known(w):
		return w
	var best := ""
	var best_rank := 1 << 30
	var cands := PackedStringArray()
	for i in n:
		cands.append(w.substr(0, i) + w.substr(i + 1))
	for i in n - 1:
		var swap := w.substr(0, i) + w[i + 1] + w[i] + w.substr(i + 2)
		if (_name_words.has(swap) or _vocabulary.has(swap)) and _candidate_rank(swap) < best_rank:
			best = swap
			best_rank = _candidate_rank(swap)
		cands.append(swap)
	if best != "":
		return best
	for c in LETTERS:
		for i in n:
			cands.append(w.substr(0, i) + c + w.substr(i + 1))
		for i in n + 1:
			cands.append(w.substr(0, i) + c + w.substr(i))
	for c in cands:
		var r := _candidate_rank(c)
		if r >= 0 and r < best_rank:
			best_rank = r
			best = c
	return best if best != "" else w


## {"words": the words to average, "names": [[kind, key], ...] in the order
## they were said, "rest": the words that are not part of a name, "numbers":
## the numbers typed, "name_at": where each name fits back into "rest"}.
func read(text: String) -> Dictionary:
	var ws := PackedStringArray()
	var numbers: Array[int] = []
	for w in split(text):
		ws.append(correct(w))
		if _is_number(w) and w.length() <= 9:
			numbers.append(int(w))
	var out := PackedStringArray()
	var rest := PackedStringArray()
	var names: Array = []
	var name_at := PackedInt32Array()
	var i := 0
	while i < ws.size():
		var hit_kind := ""
		var hit_key := ""
		var hit_n := 0
		var n := mini(MAX_NAME, ws.size() - i)
		while n >= 1 and hit_n == 0:
			var form := " ".join(ws.slice(i, i + n))
			for kind in kinds:
				var table: Dictionary = _forms[kind]
				if table.has(form):
					hit_kind = kind
					hit_key = String(table[form])
					hit_n = n
					break
			n -= 1
		if hit_n > 0:
			names.append([hit_kind, hit_key])
			name_at.append(rest.size())
			if hit_kind == "species":
				out.append(_species_word)
			else:
				for k in hit_n:
					out.append(ws[i + k])
			i += hit_n
		else:
			out.append(ws[i])
			rest.append(ws[i])
			i += 1
	return {"words": out, "names": names, "name_at": name_at, "rest": rest, "numbers": numbers}


## {"intent", "conf" (0..1), "second" (the runner-up), "names", "name_at", "numbers",
## "words", "rest", "known" (how many words it knew)}. An empty intent if the model is missing.
func classify(text: String) -> Dictionary:
	var res := {"intent": "", "conf": 0.0, "second": "", "names": [], "name_at": PackedInt32Array(), "numbers": [], "known": 0, "words": PackedStringArray(), "rest": PackedStringArray()}
	if not ensure_loaded():
		return res
	var r := read(text)
	res["names"] = r["names"]
	res["name_at"] = r["name_at"]
	res["numbers"] = r["numbers"]
	res["words"] = r["words"]
	res["rest"] = r["rest"]
	var x := PackedFloat32Array()
	x.resize(_inputs)
	x.fill(0.0)
	var known := 0
	for w: String in r["words"]:
		var token: String = _vocabulary.get(w, w)
		if not _rank.has(token) or _is_number(w):
			continue
		var row := int(_rank[token]) * dim
		for k in dim:
			var byte := _vecs[row + k]
			x[k] += float(byte - 256 if byte > 127 else byte) * _scale
		known += 1
	res["known"] = known
	var length := 0.0
	for k in dim:
		length += x[k] * x[k]
	length = sqrt(length)
	if known > 0 and length > 0.0:
		for k in dim:
			x[k] /= length
	for nm: Array in r["names"]:
		x[dim + kinds.find(String(nm[0]))] = 1.0
	var hid := PackedFloat32Array()
	hid.resize(_hidden)
	for j in _hidden:
		var s := _b1[j]
		var base := j * _inputs
		for k in _inputs:
			s += _w1[base + k] * x[k]
		hid[j] = maxf(0.0, s)
	var scores := PackedFloat32Array()
	scores.resize(intents.size())
	var top := -INF
	for j in intents.size():
		var s := _b2[j]
		var base := j * _hidden
		for k in _hidden:
			s += _w2[base + k] * hid[k]
		scores[j] = s
		top = maxf(top, s)
	var total := 0.0
	for j in intents.size():
		scores[j] = exp(scores[j] - top)
		total += scores[j]
	var best := 0
	var second := -1
	for j in intents.size():
		if scores[j] > scores[best]:
			best = j
	for j in intents.size():
		if j != best and (second < 0 or scores[j] > scores[second]):
			second = j
	res["intent"] = intents[best]
	res["conf"] = scores[best] / total
	res["second"] = intents[second] if second >= 0 else ""
	return res
