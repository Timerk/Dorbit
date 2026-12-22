class_name Singularity
extends RefCounted
## Light paths around the black hole behind Vashar Rift. The sky shader looks
## up where each path crosses the accretion disc instead of marching it.

const WIDTH := 256
const HEIGHT := 384
## Impact parameter of the photon sphere and the largest one stored, in
## Schwarzschild radii. shaders/singularity.gdshaderinc uses the same values.
const CRITICAL := 2.598076
const REACH := 18.0
const CAPTURED := 4.0 * PI

static var _orbits: ImageTexture


static func impact(column: int) -> float:
	# Crowd the columns around the photon sphere, where paths change fastest.
	var x := float(column) / (WIDTH - 1)
	if x < 0.25:
		var inner := 1.0 - x * 4.0
		return maxf(CRITICAL * (1.0 - inner * inner), 0.02)
	var outer := (x - 0.25) / 0.75
	return CRITICAL + (REACH - CRITICAL) * outer * outer


## Red: inverse radius. Green: its slope. Blue: the angle at which light escapes.
static func orbit_map() -> ImageTexture:
	if _orbits != null:
		return _orbits
	var data := PackedFloat32Array()
	data.resize(WIDTH * HEIGHT * 4)
	var step := TAU / (HEIGHT - 1)
	for column in WIDTH:
		# Null geodesic in the Schwarzschild metric: u'' = 1.5 u^2 - u.
		var u := 0.0
		var slope := 1.0 / impact(column)
		var escape := CAPTURED
		for row in HEIGHT:
			var cell := (row * WIDTH + column) * 4
			data[cell] = u
			data[cell + 1] = slope
			if u >= 1.0:
				u = 1.0
				slope = 0.0
				continue
			if u < 0.0:
				# Escaped. Keep falling so filtering finds a clean crossing.
				u += slope * step
				continue
			var half := slope + (1.5 * u * u - u) * step * 0.5
			var next := u + half * step
			slope = half + (1.5 * next * next - next) * step * 0.5
			if next < 0.0:
				escape = (row + u / (u - next)) * step
			u = minf(next, 1.0)
		for row in HEIGHT:
			data[(row * WIDTH + column) * 4 + 2] = escape
	var image := Image.create_from_data(WIDTH, HEIGHT, false, Image.FORMAT_RGBAF, data.to_byte_array())
	image.convert(Image.FORMAT_RGBAH)
	_orbits = ImageTexture.create_from_image(image)
	return _orbits
