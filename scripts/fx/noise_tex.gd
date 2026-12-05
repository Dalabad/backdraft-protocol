extends RefCounted
## Tileable noise textures generated at runtime (FastNoiseLite): no texture files.
## Used by the ground (scorch marks), the hose streams and the fire / smoke shaders.

static var _cache := {}


## Seamless single-channel noise, `size` px square. `cells`: roughly how many blobs across.
static func get_tex(seed_value: int, cells := 6.0, size := 256, octaves := 4) -> NoiseTexture2D:
	var key := "%d|%.2f|%d|%d" % [seed_value, cells, size, octaves]
	if _cache.has(key):
		return _cache[key]
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = cells / float(size)
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.generate_mipmaps = true
	t.normalize = true
	t.noise = n
	_cache[key] = t
	return t
