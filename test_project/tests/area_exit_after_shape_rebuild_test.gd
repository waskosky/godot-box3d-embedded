extends SceneTree

const SETTLE_FRAMES: int = 5

var area: Area3D
var body: CharacterBody3D
var hull: CollisionShape3D
var frames: int = 0
var enters: int = 0
var exits: int = 0
var shape_enters: int = 0
var shape_exits: int = 0


func _initialize() -> void:
	area = Area3D.new()
	var area_shape: CollisionShape3D = CollisionShape3D.new()
	var area_box: BoxShape3D = BoxShape3D.new()
	area_box.size = Vector3(4.0, 4.0, 4.0)
	area_shape.shape = area_box
	area.add_child(area_shape)
	area.body_entered.connect(func(_b: Node3D) -> void: enters += 1)
	area.body_exited.connect(func(_b: Node3D) -> void: exits += 1)
	area.body_shape_entered.connect(func(_rid, _body, _other, _local): shape_enters += 1)
	area.body_shape_exited.connect(func(_rid, _body, _other, _local): shape_exits += 1)
	root.add_child(area)

	body = CharacterBody3D.new()
	hull = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(0.8, 1.8, 0.8)
	hull.shape = box
	hull.position.y = 0.9
	body.add_child(hull)
	root.add_child(body)


func _physics_process(_delta: float) -> bool:
	frames += 1
	if frames == SETTLE_FRAMES:
		PhysicsServer3D.body_set_shape_transform(body.get_rid(), 0, hull.transform)
		PhysicsServer3D.area_set_shape_transform(area.get_rid(), 0, Transform3D.IDENTITY)
		var same_size := (hull.shape as BoxShape3D).size
		(hull.shape as BoxShape3D).size = same_size
	elif frames == SETTLE_FRAMES * 2:
		if enters != 1 or exits != 0 or not area.overlaps_body(body):
			print("RESULT: FAIL - rewriting unchanged shape data or transforms changed the overlap: ", enters, "/", exits)
			quit(1)
			return true
		# Crouching changes the actual geometry, not the overlap.
		(hull.shape as BoxShape3D).size.y = 1.4
		hull.position.y = 0.7
	elif frames == SETTLE_FRAMES * 3:
		if [enters, exits, shape_enters, shape_exits] != [1, 0, 1, 0] or not area.overlaps_body(body):
			print("RESULT: FAIL - crouching inside an area restarted an existing overlap")
			quit(1)
			return true
		hull.position.y = 20.0
	elif frames == SETTLE_FRAMES * 4:
		var inside: bool = area.get_overlapping_bodies().has(body)
		if [enters, exits, shape_enters, shape_exits] == [1, 1, 1, 1] and not inside:
			print("RESULT: PASS - crouching preserves the pair and moving the shape outside reports one exit")
			quit(0)
		else:
			print("RESULT: FAIL - area kept a body whose shape was rebuilt")
			quit(1)
		return true
	return false
