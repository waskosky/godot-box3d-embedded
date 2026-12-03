extends SceneTree


class Payload extends RefCounted:
	var events: Array[String]
	var body: RID
	var destination: RID

	func _init(trace: Array[String], owner_body: RID, other_space: RID) -> void:
		events = trace
		body = owner_body
		destination = other_space

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			events.append("transfer")
			PhysicsServer3D.body_set_space(body, destination)


var events: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _integrate(_state: PhysicsDirectBodyState3D, _payload: Payload, body: RID) -> void:
	events.append("integration")
	# Drop the body's reference. The dispatcher's local arguments now own the payload.
	PhysicsServer3D.body_set_force_integration_callback(body, Callable())


func _sync(_state: PhysicsDirectBodyState3D) -> void:
	events.append("unexpected sync")


func _run() -> void:
	var other := PhysicsServer3D.space_create() # Inactive: must not dispatch callbacks.
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_GRAVITY_SCALE, 0.0)
	PhysicsServer3D.body_set_space(body, root.world_3d.space)
	PhysicsServer3D.body_set_state_sync_callback(body, _sync)
	# No script-local reference survives registration.
	PhysicsServer3D.body_set_force_integration_callback(body, _integrate.bind(body), Payload.new(events, body, other))
	for frame in 4:
		await physics_frame
	var ok := events == ["integration", "transfer"] and PhysicsServer3D.body_get_space(body) == other
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(other)
	if ok:
		print("RESULT: PASS - userdata cleanup cannot sync a body from its previous space")
	else:
		print("RESULT: FAIL - userdata cleanup callback order: ", events)
	quit(0 if ok else 1)
