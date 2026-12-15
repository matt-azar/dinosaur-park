extends RefCounted
## --articletest: a or an before a species or building name. Builds nothing.


func _init(main) -> void:
	var fail := false
	fail = _miss("Edmontosaurus", "An") or fail
	fail = _miss("Tyrannosaurus", "A") or fail
	fail = _miss("Welcome Center", "A") or fail
	fail = _miss("Old Laboratory", "An") or fail
	fail = _miss("Utahraptor", "A") or fail
	fail = _miss("Allosaurus", "An") or fail
	fail = _miss("Ankylosaurus", "An") or fail
	fail = _miss("Egg Sculpture", "An") or fail
	if Article.choose("Edmontosaurus", false) != "an" or Article.choose("Utahraptor", false) != "a":
		print("ARTICLETEST FAIL lowercase")
		fail = true
	print("ARTICLETEST FAIL" if fail else "ARTICLETEST PASS")
	main.get_tree().quit(1 if fail else 0)


func _miss(word: String, want: String) -> bool:
	var got := Article.choose(word)
	if got == want:
		return false
	print("ARTICLETEST FAIL %s -> %s, want %s" % [word, got, want])
	return true
