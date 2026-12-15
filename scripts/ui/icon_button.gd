class_name IconButton
extends Button
## Plate icons share a 20-unit drawing grid and a round pen. Button lays out
## the image beside its label and tints it with the current theme state.

const SIDE := 18
const PATHS := {
	"park": "M2 17H18 M4 17V7Q10 1 16 7V17 M8 17V10H12V17 M2 7H18",
	"manager": "M7 6A3 3 0 1 0 13 6A3 3 0 1 0 7 6 M3 17Q3 12 10 12T17 17 M10 12V17",
	# A three-toed track, with the heel below the spread of the toes.
	"dinos": "M7 16C7 12 2 10 2 5Q5 6 8 9Q8 4 10 2Q12 4 12 9Q15 6 18 5C18 10 13 12 13 16Q10 19 7 16Z",
	"research": "M5 15C0 15 2 9 6 11L11 6C9 2 15 0 15 5C20 5 18 11 14 9L9 14C11 18 5 20 5 15Z",
	"engineering": "M17 7L13 10L10 7L13 3Q6 2 7 10L2.5 14.5Q1 18 5.5 17.5L10 13Q18 14 17 7Z",
	"finances": "M2 17H18 M4 13V10 M10 13V6 M16 13V3",
	"marketing": "M3 7H8L17 3V15L8 11H3Z M8 7V11 M5 11L7 17",
	"staff": "M5 7A3 3 0 1 0 11 7A3 3 0 1 0 5 7 M2 17Q2 13 8 13T14 17 M14 4Q19 7 14 10 M15 13Q18 14 18 17",
	"feedback": "M5 3H15Q18 3 18 6V11Q18 14 15 14H10L5 18V14Q2 14 2 11V6Q2 3 5 3Z M6 8H14",
	"goals": "M4 18V3Q7 1 11 3T17 3V11Q14 13 10 11T4 11",
	"journal": "M16 3H6Q3 3 3 6V15Q3 17 6 17H16 M3 15Q3 13 6 13H16V3 M8 7H12",
	"notices": "M3 14Q5 12 5 9Q5 4 10 4T15 9Q15 12 17 14Z M10 2V4 M9 17H11",
	"awards": "M6 3H14V7Q14 12 10 12T6 7Z M6 5H2Q2 10 7 10 M14 5H18Q18 10 13 10 M10 12V17 M6 17H14",
	"reserve": "M3 16Q7 10 14 7 M5 13Q2 4 17 3Q18 17 9 15",
	"pause": "M7 4V16 M13 4V16",
	"play": "M6 3L16 10L6 17Z",
	"fast": "M2 3L9 10L2 17Z M11 3L18 10L11 17Z",
	"faster": "M1 4L6 10L1 16Z M8 4L13 10L8 16Z M15 4L20 10L15 16Z",
	"menu": "M3 5H17 M3 10H17 M3 15H17",
	"close": "M4 4L16 16 M4 16L16 4",
	"expand": "M5 4L11 10L5 16 M10 4L16 10L10 16",
	"collapse": "M15 4L9 10L15 16 M10 4L4 10L10 16",
	"map": "M2 5L7 3L13 5L18 3V15L13 17L7 15L2 17Z M7 3V15 M13 5V17",
	"ruler": "M2 13L13 2L18 7L7 18Z M5 10L7 12 M8 7L9 8 M11 4L13 6",
	"walk": "M10 4A1.5 1.5 0 1 0 13 4A1.5 1.5 0 1 0 10 4 M4 11L6 8L10 7L14 10H17 M10 7L9 12L13 14L14 18 M9 12L7 16L4 18",
}
static var _icons: Dictionary[String, Texture2D] = {}

var badge := 0


## Rasterize once at twice the logical size for the larger UI scales.
static func _symbol(kind: String) -> Texture2D:
	if not _icons.has(kind):
		var paint := 'fill="white"' if kind in ["fast", "faster"] else 'fill="none" stroke="white" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"'
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><path d="%s" %s/></svg>' % [PATHS[kind], paint]
		var image := Image.new()
		var error := image.load_svg_from_string(svg, 2.0 * SIDE / 20.0)
		assert(error == OK)
		image.fix_alpha_edges()
		var texture := ImageTexture.create_from_image(image)
		texture.set_size_override(Vector2i(SIDE, SIDE))
		_icons[kind] = texture
	return _icons[kind]


func _init(kind := "", tip := "") -> void:
	theme_type_variation = "PlateIcon"
	icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if not kind.is_empty():
		icon = _symbol("research" if kind == "paleo" else kind)
	tooltip_text = tip
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(34, 30)


## Shows another symbol from PATHS.
func set_symbol(kind: String) -> void:
	icon = _symbol(kind)


func set_badge(n: int) -> void:
	if n != badge:
		badge = n
		queue_redraw()


func _draw() -> void:
	if badge > 0:
		var p := Vector2(size.x - 3, 6)
		draw_circle(p, 7.0, Palette.MADDER_RED, true, -1.0, true)
		var f := get_theme_default_font()
		var t := str(mini(badge, 9))
		draw_string(f, p + Vector2(-7, 4), t, HORIZONTAL_ALIGNMENT_CENTER, 14, 12, Palette.PLATE_PAPER)
