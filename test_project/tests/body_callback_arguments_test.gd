extends SceneTree

var calls: Array[String] = []
var failures: Array[String] = []
var current_tag := ""
var current_data: Variant
var freed_calls := 0


func _initialize() -> void:
	call_deferred("_run")


func _sync(state: PhysicsDirectBodyState3D, tag: String) -> void:
	if not is_instance_valid(state) or tag != current_tag:
		failures.append("invalid sync argument or bound tag")
	calls.append("sync")


func _force_without_data(state: PhysicsDirectBodyState3D, tag: String) -> void:
	if not is_instance_valid(state) or tag != current_tag:
		failures.append("null userdata must omit the second argument")
	calls.append("force")


func _force_with_data(state: PhysicsDirectBodyState3D, data: Variant, kind: int, tag: String) -> void:
	if not is_instance_valid(state) or tag != current_tag or typeof(data) != kind or data != current_data:
		failures.append("userdata value, type or bound arguments changed")
	if data is Dictionary:
		data.seen += 1
	calls.append("force")


func _free_self(_state: PhysicsDirectBodyState3D, body: RID) -> void:
	freed_calls += 1
	PhysicsServer3D.free_rid(body)


func _unexpected_sync(_state: PhysicsDirectBodyState3D) -> void:
	failures.append("sync dispatched after integration freed its body")


func _run() -> void:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	await physics_frame
	# Only NIL omits userdata: false and zero still supply a second argument.
	for data: Variant in [null, false, 0, {"seen": 0}, [13, 29], "payload"]:
		current_data = data
		current_tag = type_string(typeof(data))
		var callback := _force_without_data.bind(current_tag) if typeof(data) == TYPE_NIL else _force_with_data.bind(typeof(data), current_tag)
		PhysicsServer3D.body_set_force_integration_callback(body, callback, data)
		PhysicsServer3D.body_set_state_sync_callback(body, _sync.bind(current_tag))
		calls.clear()
		for frame in 4:
			await physics_frame
		if calls.size() != 8:
			failures.append("callback count: " + current_tag)
		for i in calls.size():
			if calls[i] != ("force" if i % 2 == 0 else "sync"):
				failures.append("integration-before-sync order: " + current_tag)
				break
		if data is Dictionary and data.seen != 4:
			failures.append("dictionary userdata lost reference identity")
	PhysicsServer3D.body_set_force_integration_callback(body, _free_self, body)
	PhysicsServer3D.body_set_state_sync_callback(body, _unexpected_sync)
	for frame in 4:
		await physics_frame
	if freed_calls != 1:
		failures.append("freed body was revisited")
	if failures.is_empty():
		print("RESULT: PASS - callback userdata, bound arguments, order and self-removal")
	else:
		print("RESULT: FAIL - callback arguments: ", failures)
	quit(0 if failures.is_empty() else 1)
