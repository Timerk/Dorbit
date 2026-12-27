extends RefCounted
## Where the chart draws each marker. Contacts that project onto one another
## move apart on screen and keep a leader to their true position. Every step
## starts from the last one, so a marker glides around its neighbour instead of
## switching sides while the pilot rotates or zooms.

## Clear space between two markers.
const GAP := 3.0
## Share of a displaced marker's way home that it covers per second.
const RETURN_RATE := 14.0
## A marker counts as displaced, and gets a leader, from this many pixels.
const DISPLACED := 4.0
## Ranks: a lower one keeps its place and pushes the higher one aside.
enum { YOU, WAYPOINT, GATE, PLACE, SHIP }


class Marker:
	var key := ""
	var rank := SHIP
	var radius := 10.0
	## The true position, and its height stem's end on the ground.
	var anchor := Vector2.ZERO
	var ground := Vector2.ZERO
	## Where the marker is drawn.
	var point := Vector2.ZERO
	## Which caption position it took last: a lane and a column, or -1.
	var slot := -1

	func displaced() -> bool:
		return point.distance_squared_to(anchor) > DISPLACED * DISPLACED


var items: Array[Marker] = []
var by_key: Dictionary[String, Marker] = {}
## The chart face. A marker whose true position is on it is not pushed off.
var face := Rect2()


func clear() -> void:
	items.clear()
	by_key.clear()


## Keep what is still listed, with its offset; new contacts start at home.
func track(key: String, rank: int, radius: float, anchor: Vector2, ground: Vector2) -> void:
	var item: Marker = by_key.get(key)
	if item == null:
		item = Marker.new()
		item.key = key
		item.point = anchor
		item.anchor = anchor
		by_key[key] = item
		items.append(item)
	item.rank = rank
	item.radius = radius
	item.point += anchor - item.anchor
	item.anchor = anchor
	item.ground = ground


func retain(keys: Dictionary) -> void:
	for index in range(items.size() - 1, -1, -1):
		if not keys.has(items[index].key):
			by_key.erase(items[index].key)
			items.remove_at(index)


## One step of `delta` seconds, or straight to rest with zero. Returns whether
## anything still moves.
func settle(delta: float) -> bool:
	if delta <= 0.0:
		for step in 40:
			pull(0.3)
			separate(4)
		separate(24)
		return false
	var before := PackedVector2Array()
	for item in items:
		before.append(item.point)
	pull(1.0 - exp(-RETURN_RATE * delta))
	separate(12)
	for index in items.size():
		if before[index].distance_squared_to(items[index].point) > 0.01:
			return true
	return false


func pull(share: float) -> void:
	for item in items:
		item.point = item.point.lerp(item.anchor, 1.0 if item.rank == YOU else share)


func separate(passes: int) -> void:
	for step in passes:
		var settled := true
		for i in items.size():
			for j in i:
				var a := items[i]
				var b := items[j]
				var gap := a.radius + b.radius + GAP
				var apart := a.point - b.point
				if apart.length_squared() >= gap * gap - 0.05:
					continue
				var distance := apart.length()
				# Two contacts on one spot part along a fixed direction.
				var normal := apart / distance if distance > 0.01 else Vector2.from_angle(i * 2.4 + j)
				var push := normal * (gap - distance)
				var share := 0.5 if a.rank == b.rank else 0.0 if a.rank < b.rank else 1.0
				a.point += push * share
				b.point -= push * (1.0 - share)
				settled = false
		for item in items:
			if item.rank == YOU or face.has_point(item.point):
				continue
			# Growing the face to the true position keeps the limit continuous
			# while a contact slides over the edge.
			var room := face.expand(item.anchor)
			item.point = item.point.clamp(room.position, room.end)
		if settled:
			return
