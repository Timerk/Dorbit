class_name RockSolid
extends RefCounted
## A coarse volume of where a closed rock is solid. clearance.gdshaderinc walks it
## from the camera to each fragment, so a rock that opens around the ship never
## shows its own far folds as black shards. Built from the mesh, so both agree.

const CELLS: int = 28

static var _volumes: Dictionary[Mesh, ImageTexture3D] = {}
static var _cells: Dictionary[Mesh, PackedByteArray] = {}
static var _ways: Array[Vector3] = [
	Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD,
	Vector3(1, 1, 1) * 0.58, Vector3(1, 1, -1) * 0.58, Vector3(1, -1, 1) * 0.58, Vector3(1, -1, -1) * 0.58,
	Vector3(-1, 1, 1) * 0.58, Vector3(-1, 1, -1) * 0.58, Vector3(-1, -1, 1) * 0.58, Vector3(-1, -1, -1) * 0.58,
]


static func fit(surface: ShaderMaterial, rock: Mesh) -> void:
	var bounds := rock.get_aabb()
	surface.set_shader_parameter("rock_from", bounds.position)
	surface.set_shader_parameter("rock_size", bounds.size)
	surface.set_shader_parameter("rock_volume", volume(rock))
	surface.set_meta("closed", true)


static func volume(rock: Mesh) -> ImageTexture3D:
	if not _volumes.has(rock):
		var cells := fill(rock)
		var layers: Array[Image] = []
		for z in CELLS:
			layers.append(Image.create_from_data(CELLS, CELLS, false, Image.FORMAT_R8, cells.slice(z * CELLS * CELLS, (z + 1) * CELLS * CELLS)))
		var texture := ImageTexture3D.new()
		texture.create(Image.FORMAT_R8, CELLS, CELLS, CELLS, false, layers)
		_volumes[rock] = texture
		_cells[rock] = cells
	return _volumes[rock]


## The share of solid rock within 12 m of a point: about a half at a wall, 1 well
## inside.
static func around(rock: MeshInstance3D, eye: Vector3) -> float:
	volume(rock.mesh)
	var cells := _cells[rock.mesh]
	var bounds := rock.mesh.get_aabb()
	var inward := rock.global_transform.affine_inverse()
	var count := 0
	for way: Vector3 in _ways:
		var cell := ((inward * (eye + way * 12.0) - bounds.position) * CELLS / bounds.size).floor()
		if cell == cell.clampf(0, CELLS - 1) and cells[int((cell.z * CELLS + cell.y) * CELLS + cell.x)] > 0:
			count += 1
	return count / float(_ways.size())


## Follow each row of cells through the mesh. A rock is a union of overlapping
## slabs, so count how many it is inside of instead of toggling at each wall.
static func fill(rock: Mesh) -> PackedByteArray:
	var bounds := rock.get_aabb()
	var faces := rock.get_faces()
	var scale := Vector3.ONE * CELLS / bounds.size
	var rows: Array[PackedVector2Array] = []
	rows.resize(CELLS * CELLS)
	var content := 0.0
	for i in range(0, faces.size(), 3):
		var a := (faces[i] - bounds.position) * scale
		var b := (faces[i + 1] - bounds.position) * scale
		var c := (faces[i + 2] - bounds.position) * scale
		content += a.dot(b.cross(c))
		var area := (b.y - a.y) * (c.z - a.z) - (b.z - a.z) * (c.y - a.y)
		if absf(area) < 0.000001:
			continue
		# Cell centres, nudged off the mesh's own symmetric vertices.
		for z in range(maxi(0, ceili(minf(a.z, minf(b.z, c.z)) - 0.503)), mini(CELLS - 1, floori(maxf(a.z, maxf(b.z, c.z)) - 0.503)) + 1):
			for y in range(maxi(0, ceili(minf(a.y, minf(b.y, c.y)) - 0.507)), mini(CELLS - 1, floori(maxf(a.y, maxf(b.y, c.y)) - 0.507)) + 1):
				var u := (y + 0.507 - a.y)
				var v := (z + 0.503 - a.z)
				var s := (u * (c.z - a.z) - v * (c.y - a.y)) / area
				var t := (v * (b.y - a.y) - u * (b.z - a.z)) / area
				if s >= 0.0 and t >= 0.0 and s + t < 1.0:
					rows[z * CELLS + y].append(Vector2(a.x + s * (b.x - a.x) + t * (c.x - a.x), signf(area)))
	var cells := PackedByteArray()
	cells.resize(CELLS * CELLS * CELLS)
	var entering := -signf(content)
	for row in rows.size():
		var walls := rows[row]
		walls.sort()
		var depth := 0.0
		for i in walls.size() - 1:
			depth += walls[i].y * entering
			if depth > 0.5:
				for x in range(maxi(0, ceili(walls[i].x - 0.5)), mini(CELLS - 1, floori(walls[i + 1].x - 0.5)) + 1):
					cells[row * CELLS + x] = 255
	return cells


## Remembers the rocks the camera flew through. The shader cannot tell a spire of
## the rock just left behind from any other, and the spire would cut across the
## view the moment the camera is out. So the rock stays away while the ship flies
## on ahead. A pilot who turns, stops or backs off is about to look at it, and it
## returns at once: a wall must not appear in a view that has come to rest.
class Passage:
	const FADE_OUT := 0.2
	const FADE_IN := 0.3
	const LINGER := 1.5
	# How far each rock has faded, and the seconds since the camera was in it.
	var open: Dictionary[MeshInstance3D, Vector2] = {}
	# The camera's velocity, evened out over the frames between two physics steps.
	var pace := Vector3.ZERO
	var last := Vector3.INF

	func follow(rocks: Array[MeshInstance3D], camera: Transform3D, delta: float, surfaces: Array[ShaderMaterial]) -> void:
		var eye := camera.origin
		if last.is_finite() and delta > 0.0:
			pace = pace.lerp((eye - last) / delta, 1.0 - exp(-15.0 * delta))
		last = eye
		var onward := -camera.basis.z.normalized().dot(pace) > maxf(8.0, pace.length() * 0.8)
		var before := open.size()
		for rock in rocks:
			if not rock.material_override or not rock.material_override.has_meta("closed"):
				continue
			var share := RockSolid.around(rock, eye)
			if share >= 0.5 and open.size() < 4 or open.has(rock) and share > (0.05 if onward else 0.35):
				open[rock] = Vector2(open.get(rock, Vector2.ZERO).x, 0.0)
		if before == 0 and open.is_empty():
			return
		var passed := PackedVector4Array()
		for rock: MeshInstance3D in open.keys():
			var state := open[rock]
			var inside := state.y == 0.0
			state.y = LINGER if not inside and not onward else state.y
			var back := state.y >= LINGER
			state.x = move_toward(state.x, 0.0 if back else 1.0, delta / (FADE_IN if back else FADE_OUT))
			state.y += delta
			open[rock] = state
			if state.x <= 0.0 and back:
				open.erase(rock)
			else:
				var at := rock.global_position
				passed.append(Vector4(at.x, at.y, at.z, state.x))
		passed.resize(4)
		for surface in surfaces:
			surface.set_shader_parameter("passed", passed)
