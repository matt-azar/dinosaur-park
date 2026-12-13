class_name PersonBody
extends MultiMeshInstance3D
## The figure `Person.single` makes: one animated person, a MultiMesh of one
## instance, posed with `Person.set_pose`. Staff on foot (a body whose parent
## is a StaffWalker, cleaners included) are not drawn by this node but together, by
## PersonBatch: one draw call a uniform for the whole park's staff and not one
## each and another for each shadow (2026-12-12, docs/perf/rendering.md). The
## node stays where it was in the tree, so whoever made it turns, hides and
## frees it as before, and the batch follows. Out of the camera's view it
## draws itself again, which costs nothing: the engine culls it.

var type := 0
var look := Vector4i.ZERO
## What the shader was last told (`Person.custom`).
var custom := Color()
## Its place in PersonBatch's MultiMesh of its type, -1 while it draws itself.
var slot := -1
var blob := -1
## Its place on PersonBatch's roll of staff bodies, -1 for any other body.
var roll := -1


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE, NOTIFICATION_VISIBILITY_CHANGED:
			if not is_inside_tree():
				return
			var batch := PersonBatch.current
			var want := batch != null and is_visible_in_tree() and PersonBatch.takes(self)
			if want and roll < 0:
				batch.enroll(self)
			elif not want and roll >= 0 and batch != null:
				batch.withdraw(self)
		NOTIFICATION_EXIT_TREE:
			if roll >= 0 and PersonBatch.current != null:
				PersonBatch.current.withdraw(self)
		NOTIFICATION_TRANSFORM_CHANGED:
			if slot >= 0 and PersonBatch.current != null:
				PersonBatch.current.moved(self)


## Told what to show (`Person.set_pose`): to the batch while it draws this body.
func pose(c: Color) -> void:
	custom = c
	if slot >= 0 and PersonBatch.current != null:
		PersonBatch.current.posed(self)
	else:
		multimesh.set_instance_custom_data(0, c)
