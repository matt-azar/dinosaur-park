class_name LayerStack
extends RefCounted
## Many textures as the layers of one (a Texture2DArray), each scaled to the
## same size, so meshes that differ only in their texture can share a material
## and be merged into one surface (2026-12-13, BuildingDraw's far meshes). A
## vertex says which layer is its own.
##
##   var stack := LayerStack.new(512)
##   var layer := stack.layer(texture)      # read and scaled the first time
##   material.set_shader_parameter("albedo_tex", stack.texture)
##
## The array is made with room to spare and made again, twice as deep, when
## it is full (`texture` stays the same object). No autoloads are used here.
## `LayerStack.new(512, true)` keeps each texture's alpha (cut-out leaves,
## ParkVisuals' merged trees). Without it the layers are RGB.

var texture := Texture2DArray.new()
var px := 512
var alpha := false

var _layer := {}                      # Texture2D -> its layer
var _sources: Array[Texture2D] = []
var _images: Array[Image] = []        # what is in each layer (the unused ones share a blank)
var _blank: Image


func _init(size := 512, with_alpha := false) -> void:
	px = size
	alpha = with_alpha


## The layer `source` is in, adding it if it is new.
func layer(source: Texture2D) -> int:
	if _layer.has(source):
		return _layer[source]
	var at := _sources.size()
	_sources.append(source)
	_layer[source] = at
	var image := _scaled(source)
	if at < _images.size():
		_images[at] = image
		texture.update_layer(image, at)
	else:
		_images.append(image)
		_grow()
	return at


func count() -> int:
	return _sources.size()


## Every layer again at `size` pixels a side (a graphics setting changed).
func resize(size: int) -> void:
	if size == px:
		return
	px = size
	_blank = null
	for i in _images.size():
		_images[i] = _scaled(_sources[i]) if i < _sources.size() else _empty()
	if not _images.is_empty():
		texture.create_from_images(_images)


func _grow() -> void:
	var depth := 8
	while depth < _images.size():
		depth *= 2
	while _images.size() < depth:
		_images.append(_empty())
	texture.create_from_images(_images)


func _empty() -> Image:
	if _blank == null:
		_blank = Image.create_empty(px, px, true, _format())
	return _blank


func _format() -> Image.Format:
	return Image.FORMAT_RGBA8 if alpha else Image.FORMAT_RGB8


func _scaled(source: Texture2D) -> Image:
	var image := source.get_image()
	if image == null:
		return _empty()
	if image.is_compressed():
		image.decompress()
	if image.get_format() != _format():
		image.convert(_format())
	if image.get_width() != px or image.get_height() != px:
		# Halved while it is more than twice too big (a box filter, so nothing
		# shimmers), then the rest in one step.
		while image.get_width() >= px * 2 and image.get_height() >= px * 2:
			image.clear_mipmaps()
			image.shrink_x2()
		if image.get_width() != px or image.get_height() != px:
			image.clear_mipmaps()
			image.resize(px, px, Image.INTERPOLATE_BILINEAR)
	image.generate_mipmaps()
	return image
