class_name Portrait
extends Control
## An adviser's face, drawn in code: Dave the park manager ("manager") or
## Paula the head paleontologist ("paleo"), the kinds `Advisor.icon()` gives.
## Shown with their messages, at the head of their windows and in the
## welcome. Our own drawings: flat shapes in a unit square, scaled to the
## control, so they stay sharp at any interface scale.

const KINDS := ["manager", "paleo"]

var kind := "manager"

var _s := 1.0
var _raw := false   # the copy that paints a face's picture: always shape by shape

## The faces as pictures, by kind and size in pixels: "manager:40" -> the
## texture, or while it is being made the faces that wait for it. A face is
## some fifty shapes and each was one or two draw calls in every frame it was
## on screen: three advice cards came to about 400 draw calls, more than the
## whole park on the Low preset (measured on Matt's laptop, 2026-12-12). So a
## face is painted once into a small viewport of its own, kept as a texture
## and shown as one rectangle. Until the picture is there (a few frames) the
## face is drawn shape by shape as before.
static var _pictures := {}


func _init(k := "manager", px := 56.0) -> void:
	kind = k
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## True if `k` (an advice message's icon) has a face.
static func has(k: String) -> bool:
	return KINDS.has(k)


func _draw() -> void:
	_s = minf(size.x, size.y)
	var picture := _picture()
	if picture != null:
		draw_texture_rect(picture, Rect2(Vector2.ZERO, Vector2(_s, _s)), false)
		return
	_paint()


## The face shape by shape.
func _paint() -> void:
	if kind == "paleo":
		_paula()
	else:
		_dave()
	# Frame.
	var frame := StyleBoxFlat.new()
	frame.draw_center = false
	frame.set_border_width_all(maxi(1, roundi(_s * 0.03)))
	frame.border_color = Color(0.98, 0.78, 0.36, 0.75) if kind == "manager" else Color(0.62, 0.86, 0.7, 0.75)
	frame.set_corner_radius_all(roundi(_s * 0.12))
	frame.anti_aliasing = true
	draw_style_box(frame, Rect2(Vector2.ZERO, Vector2(_s, _s)))


## This face's picture at the size it has on screen, or null while there is
## none yet (and it is asked for).
func _picture() -> Texture2D:
	if _raw or not is_inside_tree() or DisplayServer.get_name() == "headless":
		return null
	# In screen pixels, so the picture is as sharp as the shapes were. Never
	# less than the interface scale: a card may be drawn first while it grows.
	var px := ceili(_s * maxf(Settings.ui_scale, get_global_transform_with_canvas().get_scale().x))
	if px < 8 or px > 512:
		return null
	var key := "%s:%d" % [kind, px]
	var got: Variant = _pictures.get(key)
	if got is Texture2D:
		return got
	if got == null:
		_pictures[key] = [self]
		_bake(kind, px, key)
	elif not (got as Array).has(self):
		(got as Array).append(self)
	return null


## Paints face `k` once at `px` pixels and keeps the picture under `key`.
static func _bake(k: String, px: int, key: String) -> void:
	var view := SubViewport.new()
	view.name = "PortraitPicture"
	view.size = Vector2i(px, px)
	view.transparent_bg = true
	view.disable_3d = true
	view.gui_disable_input = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var art := Portrait.new(k, px)
	art._raw = true
	art.size = Vector2(px, px)
	view.add_child(art)
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(view)
	for i in 3:
		await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	view.queue_free()
	if image == null or image.is_empty():
		_pictures.erase(key)
		return
	# Drawn over nothing, a half see-through pixel holds its color times its
	# alpha: divide it out, so the picture blends like the shapes did.
	image.convert(Image.FORMAT_RGBA8)
	var data := image.get_data()
	for i in range(0, data.size(), 4):
		var a := data[i + 3]
		if a > 0 and a < 255:
			for c in 3:
				data[i + c] = mini(255, (data[i + c] * 255 + a / 2) / a)
	image = Image.create_from_data(px, px, false, Image.FORMAT_RGBA8, data)
	image.fix_alpha_edges()
	var waiting: Array = _pictures[key]
	_pictures[key] = ImageTexture.create_from_image(image)
	for face: Variant in waiting:
		if is_instance_valid(face):
			(face as Portrait).queue_redraw()


# --- Shapes (unit coordinates) ---------------------------------------------------

func _poly(pts: PackedVector2Array, col: Color) -> void:
	var scaled := PackedVector2Array()
	for p in pts:
		scaled.append(p * _s)
	draw_colored_polygon(scaled, col)
	scaled.append(scaled[0])
	draw_polyline(scaled, col, 1.0, true)


## An ellipse, or the part of one between angles a0 and a1 (0 = right, PI/2 = down).
func _arc_pts(c: Vector2, r: Vector2, a0 := 0.0, a1 := TAU, n := 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	return pts


func _oval(c: Vector2, r: Vector2, col: Color) -> void:
	var pts := _arc_pts(c, r)
	pts.remove_at(pts.size() - 1)
	_poly(pts, col)


func _line(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	draw_line(a * _s, b * _s, col, maxf(1.0, w * _s), true)


func _curve(pts: PackedVector2Array, col: Color, w: float) -> void:
	var scaled := PackedVector2Array()
	for p in pts:
		scaled.append(p * _s)
	draw_polyline(scaled, col, maxf(1.0, w * _s), true)


func _backdrop(top: Color, bottom: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = bottom
	box.set_corner_radius_all(roundi(_s * 0.12))
	box.anti_aliasing = true
	draw_style_box(box, Rect2(Vector2.ZERO, Vector2(_s, _s)))
	# A lighter glow behind the head.
	_oval(Vector2(0.5, 0.45), Vector2(0.47, 0.45), bottom.lerp(top, 0.45))
	_oval(Vector2(0.5, 0.42), Vector2(0.36, 0.34), top)


## Shoulders that stay inside the rounded frame.
func _shoulders(col: Color, shade: Color) -> void:
	var pts := _arc_pts(Vector2(0.5, 1.0), Vector2(0.43, 0.25), PI * 1.08, PI * 1.92, 20)
	pts.append(Vector2(0.9, 0.985))
	pts.append(Vector2(0.1, 0.985))
	_poly(pts, col)
	# Shade under the far shoulder.
	_poly(PackedVector2Array([Vector2(0.68, 0.8), Vector2(0.84, 0.86), Vector2(0.915, 0.94), Vector2(0.9, 0.985), Vector2(0.72, 0.985)]), shade)


func _face(skin: Color, shade: Color, c: Vector2, r: Vector2) -> void:
	# Neck, then the head in shade with the lit side over it.
	_poly(PackedVector2Array([Vector2(c.x - 0.075, c.y + r.y * 0.55), Vector2(c.x + 0.075, c.y + r.y * 0.55),
		Vector2(c.x + 0.085, c.y + r.y + 0.12), Vector2(c.x, c.y + r.y + 0.17), Vector2(c.x - 0.085, c.y + r.y + 0.12)]), shade)
	_oval(Vector2(c.x - r.x * 0.98, c.y + 0.02), Vector2(0.03, 0.05), shade)
	_oval(Vector2(c.x + r.x * 0.98, c.y + 0.02), Vector2(0.03, 0.05), shade)
	_oval(c, r, shade)
	_oval(c + Vector2(-0.014, -0.004), Vector2(r.x * 0.92, r.y * 0.97), skin)


func _eyes(c: Vector2, apart: float, iris: Color, brow: Color, brow_w: float, lash := false) -> void:
	for side: float in [-1.0, 1.0]:
		var e := c + Vector2(side * apart, 0)
		_oval(e, Vector2(0.036, 0.024), Color(0.97, 0.96, 0.93))
		_oval(e + Vector2(0.004, 0.002), Vector2(0.017, 0.02), iris)
		_oval(e + Vector2(0.004, 0.002), Vector2(0.008, 0.01), Color(0.08, 0.07, 0.07))
		# Upper lid.
		_curve(_arc_pts(e + Vector2(0, 0.004), Vector2(0.04, 0.03), PI * 1.08, PI * 1.92, 8), brow.darkened(0.35), 0.012 if lash else 0.008)
		# Brow, a little higher at the outer end.
		_line(e + Vector2(-side * 0.036, -0.06), e + Vector2(side * 0.046, -0.05), brow, brow_w)


func _nose(c: Vector2, shade: Color) -> void:
	_curve(PackedVector2Array([c + Vector2(0.008, -0.07), c + Vector2(0.02, 0.0), c + Vector2(0.004, 0.012), c + Vector2(-0.018, 0.006)]), shade, 0.012)


# --- Dave: the park manager -----------------------------------------------------

func _dave() -> void:
	var skin := Color(0.9, 0.7, 0.56)
	var shade := Color(0.74, 0.53, 0.41)
	var hair := Color(0.3, 0.22, 0.17)
	var gray := Color(0.62, 0.6, 0.57)
	_backdrop(Color(0.3, 0.43, 0.41), Color(0.2, 0.3, 0.29))
	# Park-green jacket over a cream shirt, with a tie.
	_shoulders(Color(0.24, 0.38, 0.25), Color(0.17, 0.28, 0.19))
	_poly(PackedVector2Array([Vector2(0.4, 0.76), Vector2(0.6, 0.76), Vector2(0.56, 0.99), Vector2(0.44, 0.99)]), Color(0.93, 0.9, 0.82))
	_poly(PackedVector2Array([Vector2(0.475, 0.83), Vector2(0.525, 0.83), Vector2(0.54, 0.985), Vector2(0.46, 0.985)]), Color(0.72, 0.3, 0.2))
	# Lapels.
	_poly(PackedVector2Array([Vector2(0.37, 0.77), Vector2(0.44, 0.99), Vector2(0.3, 0.99)]), Color(0.19, 0.31, 0.21))
	_poly(PackedVector2Array([Vector2(0.63, 0.77), Vector2(0.7, 0.99), Vector2(0.56, 0.99)]), Color(0.15, 0.25, 0.17))
	var c := Vector2(0.5, 0.43)
	var r := Vector2(0.2, 0.245)
	_face(skin, shade, c, r)
	# Collar points over the neck.
	_poly(PackedVector2Array([Vector2(0.4, 0.74), Vector2(0.5, 0.835), Vector2(0.43, 0.87)]), Color(0.97, 0.95, 0.88))
	_poly(PackedVector2Array([Vector2(0.6, 0.74), Vector2(0.5, 0.835), Vector2(0.57, 0.87)]), Color(0.86, 0.83, 0.75))
	_poly(PackedVector2Array([Vector2(0.474, 0.822), Vector2(0.526, 0.822), Vector2(0.515, 0.862), Vector2(0.485, 0.862)]), Color(0.6, 0.24, 0.16))
	# Hair: short, receding a little, gray at the temples.
	var top := _arc_pts(Vector2(0.5, 0.39), Vector2(0.212, 0.235), PI * 0.97, PI * 2.03, 20)
	var line := _arc_pts(Vector2(0.5, 0.345), Vector2(0.16, 0.075), PI * 2.0, PI * 1.0, 12)
	var cap := top.duplicate()
	cap.append_array(line)
	_poly(cap, hair)
	_poly(PackedVector2Array([Vector2(0.288, 0.385), Vector2(0.335, 0.36), Vector2(0.325, 0.46), Vector2(0.298, 0.455)]), gray)
	_poly(PackedVector2Array([Vector2(0.712, 0.385), Vector2(0.665, 0.36), Vector2(0.675, 0.46), Vector2(0.702, 0.455)]), gray.darkened(0.15))
	_eyes(Vector2(0.5, 0.435), 0.082, Color(0.3, 0.42, 0.5), hair, 0.022)
	_nose(Vector2(0.5, 0.52), shade.darkened(0.12))
	# Mustache and a smile under it.
	_poly(PackedVector2Array([Vector2(0.5, 0.548), Vector2(0.56, 0.556), Vector2(0.59, 0.592), Vector2(0.54, 0.582), Vector2(0.5, 0.586),
		Vector2(0.46, 0.582), Vector2(0.41, 0.592), Vector2(0.44, 0.556)]), hair.lerp(gray, 0.35))
	_curve(_arc_pts(Vector2(0.5, 0.578), Vector2(0.05, 0.03), PI * 0.15, PI * 0.85, 8), Color(0.5, 0.25, 0.22), 0.012)
	# Laugh lines.
	_curve(PackedVector2Array([Vector2(0.405, 0.535), Vector2(0.39, 0.575), Vector2(0.4, 0.61)]), shade, 0.008)
	_curve(PackedVector2Array([Vector2(0.595, 0.535), Vector2(0.61, 0.575), Vector2(0.6, 0.61)]), shade.darkened(0.1), 0.008)


# --- Paula: the head paleontologist ---------------------------------------------

func _paula() -> void:
	var skin := Color(0.8, 0.58, 0.43)
	var shade := Color(0.65, 0.44, 0.32)
	var hair := Color(0.42, 0.2, 0.12)
	var khaki := Color(0.72, 0.64, 0.44)
	_backdrop(Color(0.5, 0.43, 0.31), Color(0.36, 0.3, 0.22))
	# Ponytail behind the far shoulder.
	_poly(PackedVector2Array([Vector2(0.66, 0.36), Vector2(0.76, 0.42), Vector2(0.8, 0.6), Vector2(0.76, 0.78), Vector2(0.69, 0.72), Vector2(0.71, 0.56)]), hair.darkened(0.2))
	# Field shirt, open collar, a neckerchief.
	_shoulders(khaki, khaki.darkened(0.22))
	var c := Vector2(0.5, 0.45)
	var r := Vector2(0.185, 0.235)
	# Hair framing the face.
	_oval(Vector2(0.5, 0.42), Vector2(0.215, 0.25), hair)
	_face(skin, shade, c, r)
	_poly(PackedVector2Array([Vector2(0.39, 0.765), Vector2(0.5, 0.8), Vector2(0.61, 0.765), Vector2(0.58, 0.85), Vector2(0.5, 0.9), Vector2(0.42, 0.85)]), Color(0.75, 0.3, 0.22))
	_poly(PackedVector2Array([Vector2(0.36, 0.78), Vector2(0.43, 0.84), Vector2(0.4, 0.985), Vector2(0.3, 0.985)]), khaki.lightened(0.12))
	_poly(PackedVector2Array([Vector2(0.64, 0.78), Vector2(0.57, 0.84), Vector2(0.6, 0.985), Vector2(0.7, 0.985)]), khaki.darkened(0.08))
	# Hair swept across the forehead, under the cap.
	_poly(PackedVector2Array([Vector2(0.315, 0.4), Vector2(0.36, 0.31), Vector2(0.56, 0.3), Vector2(0.685, 0.4), Vector2(0.675, 0.47), Vector2(0.6, 0.37),
		Vector2(0.47, 0.345), Vector2(0.37, 0.385), Vector2(0.33, 0.48)]), hair)
	# Field cap: crown and brim.
	var crown := _arc_pts(Vector2(0.5, 0.315), Vector2(0.215, 0.19), PI, TAU, 18)
	_poly(crown, khaki.darkened(0.1))
	_poly(_arc_pts(Vector2(0.5, 0.315), Vector2(0.15, 0.15), PI * 1.05, PI * 1.6, 10) + PackedVector2Array([Vector2(0.45, 0.315), Vector2(0.35, 0.315)]), khaki.lightened(0.08))
	_poly(PackedVector2Array([Vector2(0.27, 0.3), Vector2(0.73, 0.3), Vector2(0.76, 0.33), Vector2(0.6, 0.355), Vector2(0.4, 0.36), Vector2(0.22, 0.345)]), khaki.darkened(0.28))
	_eyes(Vector2(0.5, 0.46), 0.078, Color(0.32, 0.22, 0.13), hair.darkened(0.2), 0.014, true)
	_nose(Vector2(0.5, 0.54), shade.darkened(0.1))
	# A smile.
	_poly(_arc_pts(Vector2(0.5, 0.588), Vector2(0.062, 0.036), PI * 0.08, PI * 0.92, 10), Color(0.68, 0.27, 0.26))
	_curve(PackedVector2Array([Vector2(0.435, 0.596), Vector2(0.5, 0.604), Vector2(0.565, 0.596)]), Color(0.96, 0.94, 0.9), 0.01)
	# Freckles from the field.
	for p: Vector2 in [Vector2(0.4, 0.52), Vector2(0.425, 0.535), Vector2(0.385, 0.54), Vector2(0.6, 0.52), Vector2(0.575, 0.535), Vector2(0.615, 0.54)]:
		_oval(p, Vector2(0.006, 0.006), shade)
