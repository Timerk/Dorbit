extends RefCounted
## Shrinks resources for the browser download; used only by the Web export
## plugin. Model textures embedded in imported GLB scenes are re-encoded at a
## lower resolution in their original compression mode, and imported shadow
## meshes are dropped (the renderer then casts shadows from the full mesh).
## The baked alien surface maps follow the same limit; the quarry's sculpted
## relief and stone in assets/sector/patrol/ and Frontier glass ship at half size.
## Lossless UI images are stored as high-quality lossy WebP instead.

const MAX_MODEL_TEXTURE := 512
const UI_LOSSY_QUALITY := 0.9
# Change when the output changes so cached exported resources rebuild.
const VERSION := "web-export-v10-512-0.9"

# Shared textures are offered once per referencing material; encode each once.
var replaced: Dictionary[Texture2D, Texture2D] = {}


func customize(resource: Resource, path := "") -> Resource:
	if resource is ArrayMesh and (resource as ArrayMesh).shadow_mesh != null:
		# Copy so the editor's cached import keeps its shadow mesh.
		var mesh := resource.duplicate() as ArrayMesh
		mesh.shadow_mesh = null
		return mesh
	var texture := resource as Texture2D
	if texture == null:
		return null
	if replaced.has(texture):
		return replaced[texture]
	var result: Texture2D = null
	if texture is PortableCompressedTexture2D:
		result = smaller_texture(texture)
	elif path.ends_with("-surface.png"):
		result = smaller_map(texture, MAX_MODEL_TEXTURE)
	elif path.begins_with("res://assets/sector/patrol/"):
		result = smaller_map(texture, maxi(256, texture.get_width() / 2))
	elif path.begins_with("res://assets/sector/frontier/"):
		result = smaller_map(texture, texture.get_width() / 2, texture.get_height() / 2)
	elif texture is CompressedTexture2D:
		result = lossy_texture(texture)
	if result != null:
		replaced[texture] = result
	return result


static func smaller_texture(texture: PortableCompressedTexture2D) -> PortableCompressedTexture2D:
	var longest := maxi(texture.get_width(), texture.get_height())
	if longest <= MAX_MODEL_TEXTURE:
		return null
	# get_image() can return the texture's own image; never edit it in place.
	var image := texture.get_image().duplicate() as Image
	if image.is_compressed():
		image.decompress()
	# Imported normal maps come back as two-channel RG data.
	var normal_map := image.get_format() == Image.FORMAT_RG8
	var mipmaps := image.has_mipmaps()
	var scale := float(MAX_MODEL_TEXTURE) / longest
	image.resize(maxi(4, roundi(image.get_width() * scale)), maxi(4, roundi(image.get_height() * scale)), Image.INTERPOLATE_LANCZOS)
	if mipmaps:
		image.generate_mipmaps()
	var result := PortableCompressedTexture2D.new()
	result.resource_name = texture.resource_name
	result.create_from_image(image, texture.get_compression_mode(), normal_map)
	return result


static func smaller_map(texture: Texture2D, side: int, height := 0) -> PortableCompressedTexture2D:
	# get_image() can return the texture's own image; never edit it in place.
	var image := texture.get_image().duplicate() as Image
	image.decompress()
	# Imported normal maps come back as two-channel RG data.
	var normal_map := image.get_format() == Image.FORMAT_RG8
	image.resize(side, height if height else side, Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	var result := PortableCompressedTexture2D.new()
	result.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_S3TC, normal_map)
	return result


static func lossy_texture(texture: CompressedTexture2D) -> PortableCompressedTexture2D:
	var image := texture.get_image()
	# VRAM-compressed 3D textures stay as imported; only lossless images change.
	if image == null or image.is_compressed():
		return null
	var result := PortableCompressedTexture2D.new()
	result.resource_name = texture.resource_name
	result.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSY, false, UI_LOSSY_QUALITY)
	return result
