extends RefCounted
## The title's Credits tab and the export scripts use the same ordered sections.

const CREDITS := "res://assets/licenses/credits.txt"


static func sections() -> Dictionary[String, String]:
	var pages: Dictionary[String, String] = {}
	var credits := FileAccess.get_file_as_string(CREDITS)
	if not credits.begins_with("## "):
		push_error("Missing credits or first heading in " + CREDITS)
		return pages
	for section: String in credits.trim_prefix("## ").split("\n## "):
		var heading := section.get_slice("\n", 0)
		pages[heading] = section.substr(heading.length() + 1).trim_suffix("\n")

	pages["Godot Engine (MIT)"] = Engine.get_license_text()
	var notices := PackedStringArray()
	for component: Dictionary in Engine.get_copyright_info():
		notices.append(component.name)
		for part: Dictionary in component.parts:
			notices.append(", ".join(part.files))
			for holder: String in part.copyright:
				notices.append("Copyright (c) " + holder)
			notices.append("License: " + part.license)
		notices.append("")
	pages["Godot components"] = "\n".join(notices)
	pages.merge(Engine.get_license_info())
	return pages
