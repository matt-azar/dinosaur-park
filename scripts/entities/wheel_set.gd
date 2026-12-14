class_name WheelSet
extends MultiMeshInstance3D
## The tires are welded to each shell. Fit moving sidewalls, rims and hubs
## over the molded ones in one draw. The axle is local X, forward is +Z.
## Measured on the imported meshes, whose sides are slightly asymmetric:
## rolling radius, then (left face X, right face X, Z) for rear and front.
const FIT := {
	"ranger": [0.45, Vector3(0.88, -1.05, -1.10), Vector3(1.01, -0.92, 1.27)],
	"maintenance": [0.44, Vector3(0.93, -0.93, -1.23), Vector3(0.93, -0.92, 1.70)],
	"tour": [0.48, Vector3(0.99, -1.00, -1.46), Vector3(0.99, -1.00, 1.84)],
	"bus": [0.47, Vector3(1.14, -1.08, -1.78), Vector3(1.13, -1.10, 2.23)],
	"old_truck": [0.42, Vector3(0.91, -0.93, -1.27), Vector3(0.92, -0.92, 1.48)],
	"medic_buggy": [0.31, Vector3(0.76, -0.76, -0.88), Vector3(0.76, -0.76, 1.04)],
	"security_cart": [0.33, Vector3(0.75, -0.75, -0.88), Vector3(0.74, -0.75, 1.12)],
}
static var _face: ArrayMesh
var _hubs: Array[Transform3D] = []
var radius: float
var previous := 0.0
var _shown := INF


func _init(kind: String) -> void:
	var fit: Array = FIT[kind]
	radius = fit[0]
	for i in [1, 2]:
		var axle: Vector3 = fit[i]
		for x: float in [axle.x, axle.y]:
			var out := Basis(Vector3.BACK, -signf(x) * PI * 0.5).scaled(Vector3.ONE * radius)
			_hubs.append(Transform3D(out, Vector3(x, radius, axle.z)))
	if _face == null:
		_face = _make_face()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _face
	multimesh.instance_count = 4
	visibility_range_end = 85.0
	# The molded tires under them already cast the shadow.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	draw(0.0)


## Interpolate meters before wrapping the angle. Even a whole turn per tick
## or a change of direction then follows exactly the distance driven.
func draw(meters: float, alpha := 1.0) -> void:
	var distance := lerpf(previous, meters, alpha)
	if distance == _shown:
		return
	_shown = distance
	var roll := _roll()
	for i in 4:
		var hub := _hubs[i]
		multimesh.set_instance_transform(i, Transform3D(roll * hub.basis, hub.origin))


func _roll() -> Basis:
	return Basis(Vector3.RIGHT, fposmod(_shown / radius, TAU))


static func _make_face() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var rubber := Color("242428")
	var steel := Color("979791")
	mb.add_cylinder(Transform3D(Basis.IDENTITY, Vector3.DOWN * 0.075), 0.96, 0.86, 0.16, 24, rubber)
	mb.add_ring(Vector3.UP * 0.016, 0.48, 0.57, 24, steel)
	for i in 5:
		var spoke := Basis(Vector3.UP, i * TAU / 5.0)
		mb.add_box(Transform3D(spoke, spoke * Vector3(0.32, 0.025, 0)), Vector3(0.39, 0.035, 0.11), steel)
	mb.add_cylinder(Transform3D(Basis.IDENTITY, Vector3.UP * 0.04), 0.22, 0.18, 0.075, 12, Color("615f59"))
	return mb.commit()
