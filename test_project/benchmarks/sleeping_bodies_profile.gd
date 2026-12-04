extends Node3D
## Opt-in idle/dispatch diagnostic, not a timing assertion or solver benchmark.

const BOX := preload("res://demos/bench_box.tscn")
var cap := 4096
var awake := 0
var ticks := 0
var last_us := 0
var last_frame := 0
var begin_us := 0
var samples: Array[int] = []
var slices: Array[int] = []
var bodies: Array[RigidBody3D] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cap="): cap = int(arg.substr(6))
		if arg.begins_with("--awake="): awake = int(arg.substr(8))
	if cap < 0 or awake < 0 or awake > cap:
		push_error("Require 0 <= awake <= cap")
		get_tree().quit(2)
		return
	var requested: String = ProjectSettings.get_setting("physics/3d/physics_engine")
	if requested == "Box3D Physics" and not "Box3D" in PhysicsServer3D.get_class():
		push_error("Box3D did not activate")
		get_tree().quit(2)
		return
	for index in cap:
		var body: RigidBody3D = BOX.instantiate()
		body.position = Vector3(index % 64, 0, floori(index / 64.0)) * 2
		body.gravity_scale = 0
		body.can_sleep = index >= awake
		add_child(body)
		body.sleeping = index >= awake
		bodies.append(body)


func _physics_process(_delta: float) -> void:
	begin_us = Time.get_ticks_usec()
	ticks += 1
	if ticks == 60:
		for index in bodies.size(): bodies[index].sleeping = index >= awake


func _process(_delta: float) -> void:
	if ticks < 180: return
	var now := Time.get_ticks_usec()
	var frame := Engine.get_physics_frames()
	if last_us != 0:
		if frame != last_frame + 1:
			push_error("Expected one physics step per sample; use --fixed-fps 60")
			get_tree().quit(3)
			return
		samples.append(now - last_us)
		slices.append(now - begin_us)
	last_us = now
	last_frame = frame
	if samples.size() < 1200: return
	var asleep := 0
	for body in bodies: asleep += int(body.sleeping)
	if asleep != cap - awake:
		push_error("Unexpected sleep distribution: %d" % asleep)
		get_tree().quit(4)
		return
	samples.sort()
	slices.sort()
	print("SLEEPING_BODIES ", JSON.stringify({
		"backend": ProjectSettings.get_setting("physics/3d/physics_engine"),
		"box3d_worker_request": ProjectSettings.get_setting("physics/box3d/worker_count", 0),
		"cap": cap, "awake": awake, "asleep": asleep, "samples": samples.size(),
		"tick_median_us": samples[600], "tick_p95_us": samples[1139], "tick_peak_us": samples[-1],
		"slice_median_us": slices[600], "godot_static_bytes": Performance.get_monitor(Performance.MEMORY_STATIC)}))
	get_tree().quit()
