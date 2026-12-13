class_name Herds
## How a herd parts in two (Matt, 2026-12-09: a herd that gets too big parts
## in two), the one way for goats and pigs (`Livestock._part`) and a nature
## reserve's dinosaurs (`Wildlife._part`): along its longest line, the line
## from its middle toward the one standing furthest from it, the half further
## out along it goes. What each kind does round that stays its own: who counts
## toward the half (every goat or pig, only grown dinosaurs), how the young
## follow their mothers, where the new herd's ground is, and its own generator.


## The way a herd parts: flat and of unit length, from `center` (its middle)
## toward the one of `members` (animals with a `position`) furthest from it,
## or Vector3.ZERO when that one stands no more than `least` meters out, too
## close to say (then the kind chooses).
static func part_way(members: Array, center: Vector3, least: float) -> Vector3:
	var far: Node3D = members[0]
	for m: Node3D in members:
		if m.position.distance_squared_to(center) > far.position.distance_squared_to(center):
			far = m
	var way := Vector3(far.position.x - center.x, 0, far.position.z - center.z)
	return way.normalized() if way.length() > least else Vector3.ZERO


## `members` furthest out along `way` from `center` first (ties: the lower
## `number` first). The first half of them are those that go.
static func by_way_out(members: Array, center: Vector3, way: Vector3) -> Array:
	var order := members.duplicate()
	order.sort_custom(func(a, b) -> bool:
		var da: float = (a.position - center).dot(way)
		var db: float = (b.position - center).dot(way)
		return da > db if da != db else int(a.number) < int(b.number))
	return order
