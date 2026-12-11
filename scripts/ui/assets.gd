class_name Assets
extends RefCounted
## Textures and sounds, loaded on first use.

static var _cache := {}


static func tex(path: String) -> Texture2D:
	if not _cache.has(path):
		_cache[path] = load(path)
	return _cache[path]


static func logo(abbr: String) -> Texture2D:
	return tex("res://assets/logos/" + abbr + "logo.png")


static func title() -> Texture2D:
	return tex("res://assets/title.png")


## Small pixel-art sprites (ball, chains) scaled up with nearest-neighbor once, so they
## stay crisp when drawn with the default smooth filter.
static func pixel_art(name: String) -> Texture2D:
	var key := "pixel:" + name
	if not _cache.has(key):
		var src: Texture2D = load("res://assets/" + name + ".png")
		var img := src.get_image()
		if img.is_compressed():
			img.decompress()
		img.clear_mipmaps()
		img.resize(img.get_width() * 6, img.get_height() * 6, Image.INTERPOLATE_NEAREST)
		img.generate_mipmaps()
		_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


## A light silver, single-tone version of a logo (struck on the coin toss coin).
static func silver(abbr: String) -> Texture2D:
	var key := "silver:" + abbr
	if not _cache.has(key):
		var img := logo(abbr).get_image()
		if img.is_compressed():
			img.decompress()
		img.clear_mipmaps()
		var tw := 320
		img.resize(tw, maxi(1, roundi(img.get_height() * tw / float(img.get_width()))), Image.INTERPOLATE_LANCZOS)
		img.convert(Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				var lum := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
				# Map to a narrow bright range: dark parts become recessed grey, light parts polished.
				var v := (118.0 + lum * 125.0) / 255.0
				img.set_pixel(x, y, Color(v, v, minf(1.0, v + 6.0 / 255.0), c.a))
		img.generate_mipmaps()
		_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


static func sound(name: String) -> AudioStream:
	var path := "res://assets/sounds/" + name
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]
