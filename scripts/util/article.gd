class_name Article
extends RefCounted
## A or an by the word's first sound (American), for a species or building name.
## Letter rules, not a dictionary: "yoo" is a consonant sound.


## `A`/`An` or `a`/`an`. `capital` is the sentence start.
static func choose(word: String, capital := true) -> String:
	var article := "an" if _vowel_sound(word) else "a"
	return article.capitalize() if capital else article


## True when the word starts with a vowel sound. `uni`, `use` and `eu` are "yoo",
## and so is `u` plus a consonant (Utahraptor). `un` is "uhn", so an.
static func _vowel_sound(word: String) -> bool:
	var w := word.strip_edges().to_lower()
	if w.is_empty():
		return false
	if w.begins_with("uni") or w.begins_with("use") or w.begins_with("eu"):
		return false
	if w.begins_with("un"):
		return true
	if w.begins_with("u") and w.length() >= 2 and not "aeiou".contains(w.substr(1, 1)):
		return false
	return "aeiou".contains(w.substr(0, 1))
