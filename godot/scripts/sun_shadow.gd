class_name SunShadow
extends Node
## The sun's shadow, drawn by our own shaders in one pass
## (docs/handoffs/sun-shadow.md, godot/shaders/sun.gdshaderinc).
##
## Godot 4.7's Compatibility renderer draws a DirectionalLight3D that casts
## shadows in an additive pass, so every lit surface ran its whole fragment()
## twice on Medium and up. Here the light keeps shadows off and lights no
## instance (cull mask 0): one SubViewport per cascade renders the casters'
## depth from the sun, fitted the way Godot fits its cascades
## (RendererSceneCull::_light_instance_setup_directional_shadow), and the
## shaders sample those maps and add the sunlight themselves.

## Visual layer 20 holds the caster twins (models and ground drawn again
## with depth-only shaders, host._slot_layers / _terrain_layers). Only the
## cascade cameras see it.
const CASTER_BIT := 1 << 19
## What the player's camera sees: every layer but the casters-only one.
const VIEW_MASK := 0xFFFFF & ~CASTER_BIT
## Godot's cascade camera stands the pancake size (20 m) beyond the cascade's
## sphere, toward the sun, and Compatibility clips (does not pancake) casters
## beyond it, so only what lies within reach casts. The same here, to keep the
## look: raise this to let farther casters (hills, tall trees) cast too.
const BACK_M := 0.0
## Depth bias in meters. Godot's own directional bias in Compatibility is a
## few millimeters; the normal offset does the rest.
const DEPTH_BIAS_M := 0.03
## Depth in the maps runs from the camera to this many meters (24 bits).
const DEPTH_M := 4096.0
## The shadow grid's anchor moves to the view's new look point once that is
## this far away (each move redraws every stair-step once, while the view moves).
const ANCHOR_M := 24.0

var cascades: Array[SubViewport] = []
var cameras: Array[Camera3D] = []
var level := 0
var walking := false
var map_size := 0
var godot_size := 0
var caster_env: Environment
var anchor := Vector3.INF
var anchored := true # `--shadow-anchor 0`: snap from the origin, as Godot does


func _ready() -> void:
	caster_env = Environment.new()
	caster_env.background_mode = Environment.BG_COLOR
	caster_env.background_color = Color.WHITE
	caster_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	caster_env.tonemap_exposure = 1.0
	caster_env.fog_enabled = false
	caster_env.glow_enabled = false
	caster_env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	caster_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED


## Godot's shadow setup for a preset (host._apply_shadows): level 0 = none,
## 2 cascades (walk mode with a sharp near one, host.WALK_SPLIT), 4 on Ultra
## outside walk mode.
func configure(sh: int, walk: bool, world: World3D) -> void:
	level = sh
	walking = walk
	var count := 0
	godot_size = [1024, 1024, 2048, 4096][clampi(sh, 0, 3)]
	if sh > 0:
		count = 4 if sh >= 3 and not walk else 2
	# Godot's split texture: the whole atlas when orthogonal, S x S/2 for two
	# splits, S/2 x S/2 for four. Two splits are drawn square with the same
	# number of texels (S / sqrt 2): every texel costs a caster fragment.
	map_size = godot_size / 2 if count == 4 else (int(godot_size * 0.70710678) if count == 2 else godot_size)
	while cascades.size() > count:
		var vp: SubViewport = cascades.pop_back()
		cameras.pop_back()
		vp.queue_free()
	for i in cascades.size():
		cascades[i].size = Vector2i(map_size, map_size)
		cascades[i].world_3d = world
	while cascades.size() < count:
		var vp := SubViewport.new()
		vp.size = Vector2i(map_size, map_size)
		vp.world_3d = world
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		vp.use_occlusion_culling = false
		vp.positional_shadow_atlas_size = 0
		vp.scaling_3d_scale = 1.0
		vp.transparent_bg = false
		var c := Camera3D.new()
		c.projection = Camera3D.PROJECTION_ORTHOGONAL
		c.cull_mask = CASTER_BIT
		c.environment = caster_env
		vp.add_child(c)
		c.current = true
		add_child(vp)
		cascades.append(vp)
		cameras.append(c)
	for i in 4:
		var tex: Texture2D = cascades[i].get_texture() if i < cascades.size() else null
		RenderingServer.global_shader_parameter_set("sun_shadow_t%d" % i, tex)


func active() -> bool:
	return not cascades.is_empty()


## Fits the cascades to the player's camera and sets the shaders' globals.
## `toward_sun` points at the sun (the light's basis z, host._shadow_basis).
func update(view: Camera3D, sun: DirectionalLight3D, toward_sun: Vector3, env: Environment, vp: Viewport) -> void:
	var on := active() and sun.visible
	# Godot tone maps in a post pass (and not in the scene shader) when
	# glow, adjustments or SSAO are on or the 3D view is scaled.
	var post: bool = env.glow_enabled or env.adjustment_enabled or env.ssao_enabled or vp.scaling_3d_scale < 1.0
	var w_tm := _filmic(maxf(1.0, env.tonemap_white))
	RenderingServer.global_shader_parameter_set("sun_tone", Vector4(w_tm, env.tonemap_exposure, 0.0, 0.0))
	var lc := sun.light_color.srgb_to_linear()
	var energy := sun.light_energy * PI if sun.visible else 0.0
	RenderingServer.global_shader_parameter_set("sun_light", Vector4(lc.r * energy, lc.g * energy, lc.b * energy, sun.light_specular))
	RenderingServer.global_shader_parameter_set("sun_toward", toward_sun.normalized())
	var fc := env.fog_light_color.srgb_to_linear() * env.fog_light_energy
	RenderingServer.global_shader_parameter_set("sun_fog", Vector4(fc.r, fc.g, fc.b, env.fog_density))
	var scatter := env.fog_sun_scatter if env.fog_sun_scatter > 0.001 else 0.0
	RenderingServer.global_shader_parameter_set("sun_fog2", Vector4(env.fog_height, env.fog_height_density, scatter, 1.0 if env.fog_enabled else 0.0))
	if not on:
		RenderingServer.global_shader_parameter_set("sun_mode", Vector4(1.0 if active() else 0.0, 0.0, 0.0, 0.0 if post else 1.0))
		return
	var n := cascades.size()
	var dist := split_distances(view, sun, n)
	var basis := Basis.looking_at(-toward_sun, Vector3.UP if absf(toward_sun.y) < 0.98 else Vector3.FORWARD).orthonormalized()
	var xv := basis.x
	var yv := basis.y
	var zv := basis.z
	var cam_xf := view.global_transform
	var aspect := view_aspect(vp)
	var tan_y := view_tan_y(view, aspect)
	var ts := float(godot_size)
	# The texel grid is snapped in light space measured from the anchor,
	# a point near the view that stays put until the view moves away, not
	# from the world's origin as Godot does. Turning the sun then moves the
	# grid under the ground near the view only by the shadows' own motion,
	# so their stair-steps no longer crawl (Matt, 2026-12-20).
	var look := look_point(cam_xf, 0.5 * dist[n])
	if not anchored:
		anchor = Vector3.ZERO
	elif anchor == Vector3.INF or anchor == Vector3.ZERO or anchor.distance_to(look) > ANCHOR_M:
		anchor = look
	var ax := xv.dot(anchor)
	var ay := yv.dot(anchor)
	var mats: Array[Projection] = []
	var nbias := Vector4.ZERO
	var splits := Vector4.ZERO
	for i in n:
		var fit := frustum_fit(cam_xf, tan_y, aspect, dist[i], dist[i + 1], ts)
		var center: Vector3 = fit[0]
		var radius: float = fit[1]
		# A map of fixed width snapped by whole texels of this map. Godot's
		# snapping unit is two of its own texels, but these maps have other
		# sizes (S / sqrt 2 for two cascades), so snapping by Godot's unit
		# moved the map by part of a texel now and then and redrew every edge.
		var half := radius
		var texel := 2.0 * half / float(maxi(1, map_size))
		var x_min := ax + snappedf(xv.dot(center) - ax - half, texel)
		var y_min := ay + snappedf(yv.dot(center) - ay - half, texel)
		var x_max := x_min + 2.0 * half
		var y_max := y_min + 2.0 * half
		var z_min := zv.dot(center) - radius
		var z_max := zv.dot(center) + radius + sun.directional_shadow_pancake_size + BACK_M
		var c := cameras[i]
		c.global_transform = Transform3D(basis, xv * (x_min + x_max) * 0.5 + yv * (y_min + y_max) * 0.5 + zv * z_max)
		c.size = half * 2.0
		c.near = 0.05
		c.far = z_max - z_min
		# uv across the map, depth as meters from the camera / DEPTH_M
		# (sun_caster_albedo writes the same).
		# v runs down the viewport texture, so the map's y is flipped.
		var to_map := Projection(Vector4(0.5 / half, 0, 0, 0), Vector4(0, -0.5 / half, 0, 0), Vector4(0, 0, -1.0 / DEPTH_M, 0), Vector4(0.5, 0.5, 0, 1))
		mats.append(to_map * Projection(c.global_transform.affine_inverse()))
		nbias[i] = sun.shadow_normal_bias * radius * 2.0 / ts
		splits[i] = dist[i + 1]
	for i in 4:
		RenderingServer.global_shader_parameter_set("sun_shadow_m%d" % i, mats[mini(i, n - 1)])
	RenderingServer.global_shader_parameter_set("sun_shadow_split", splits)
	RenderingServer.global_shader_parameter_set("sun_shadow_nbias", nbias)
	var fade_to := dist[n]
	var fade_from := fade_to * minf(sun.directional_shadow_fade_start, 0.999)
	RenderingServer.global_shader_parameter_set("sun_shadow_info", Vector4(map_size, DEPTH_BIAS_M / DEPTH_M, fade_from, fade_to))
	RenderingServer.global_shader_parameter_set("sun_mode", Vector4(1.0, float(n), 1.0 if level >= 2 else 0.0, 0.0 if post else 1.0))


## Where cascade i of n begins and ends along the view (dist[i], dist[i+1]),
## as RendererSceneCull splits the camera's range.
static func split_distances(view: Camera3D, sun: DirectionalLight3D, n: int) -> Array[float]:
	var near := view.near
	var max_d := minf(sun.directional_shadow_max_distance, view.far)
	max_d = maxf(max_d, near + 0.001)
	var rng := max_d - near
	var dist: Array[float] = [near]
	var offs := [sun.directional_shadow_split_1, sun.directional_shadow_split_2, sun.directional_shadow_split_3]
	for i in n:
		dist.append(near + (offs[i] if i < 3 else 1.0) * rng)
	dist[n] = max_d
	return dist


static func view_aspect(vp: Viewport) -> float:
	return float(vp.get_visible_rect().size.x) / maxf(1.0, float(vp.get_visible_rect().size.y))


static func view_tan_y(view: Camera3D, aspect: float) -> float:
	var tan_y := tan(deg_to_rad(view.fov) * 0.5)
	if view.keep_aspect == Camera3D.KEEP_WIDTH:
		tan_y /= aspect
	return tan_y


## Godot's cascade sphere for the view between distances b and e: its
## center and radius (one texel added on each side of a ts-texel map).
static func frustum_fit(cam_xf: Transform3D, tan_y: float, aspect: float, b: float, e: float, ts: float) -> Array:
	var fwd := -cam_xf.basis.z.normalized()
	var right := cam_xf.basis.x.normalized()
	var up := cam_xf.basis.y.normalized()
	var pts: Array[Vector3] = []
	for d in [b, e]:
		var hh: float = d * tan_y
		var hw: float = hh * aspect
		var mid: Vector3 = cam_xf.origin + fwd * d
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				pts.append(mid + right * hw * sx + up * hh * sy)
	var center := Vector3.ZERO
	for p in pts:
		center += p
	center /= 8.0
	var radius := 0.0
	for p in pts:
		radius = maxf(radius, center.distance_to(p))
	return [center, radius * ts / (ts - 2.0)]


## Roughly the ground the view looks at: the view ray taken down to the
## height `ground`, between 4 m and `far` ahead (20 m looking level).
static func look_point(cam_xf: Transform3D, far: float, ground := 0.0) -> Vector3:
	var fwd := -cam_xf.basis.z.normalized()
	var d := 20.0
	if fwd.y < -0.05:
		d = maxf(0.0, cam_xf.origin.y - ground) / -fwd.y
	return cam_xf.origin + fwd * clampf(d, 4.0, maxf(4.0, far))


## Godot's Filmic curve before normalization (environment_storage.cpp).
static func _filmic(x: float) -> float:
	const A := 0.88
	const B := 0.6
	const C := 0.1
	const D := 0.2
	const E := 0.01
	const F := 0.3
	return ((x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F)) - E / F
