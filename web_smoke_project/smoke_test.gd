extends Node3D

const EXPECTED_ENGINE := "Box3D Physics"
const WebWorkload = preload("res://stress_test.gd")
const RuntimeContracts = preload("res://runtime_contracts.gd")

class MovingPlatform extends AnimatableBody3D:
    var frames := 0
    var stopped_position := Vector3.ZERO

    func _physics_process(delta: float) -> void:
        if frames < 120:
            var target := transform
            target.origin.x += 0.6 * delta
            transform = target
        elif frames == 120:
            # This write must not cancel the target-driven linear stop.
            PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
        elif frames == 122:
            stopped_position = position
        elif frames == 130 or frames == 172:
            # The first request must finish across the cap; the identical
            # request after settling must leave the platform asleep.
            transform = Transform3D(Basis(Vector3.UP, PI / 2), position)
        frames += 1

var _body: RigidBody3D
var _area_entered := false
var _door: RigidBody3D
var _initial_door_rotation := 0.0
var _characters: Array[CharacterBody3D] = []
var _loads: Array[RigidBody3D] = []
var _character_support_ok := true
var _terrain: Array[Dictionary] = []
var _terrain_ok := true
var _platform: MovingPlatform
var _platform_rider: CharacterBody3D
var _platform_grounded := 0
var _platform_ok := true
var _large_surfaces_ok := false
var _runtime_contracts: Node3D
var _physics_usec := 0
var _physics_frames := 0
var _status_label: Label
var _result_lines: Array[String] = []


func _ready() -> void:
    if OS.has_feature("web") and not WebWorkload.web_profile().is_empty():
        set_physics_process(false)
        add_child(WebWorkload.new())
        return
    _create_status_ui()
    _append_status("Godot Box3D Web smoke test")
    _append_status("Platform: %s" % OS.get_name())
    _append_status("Requested backend: %s" % ProjectSettings.get_setting("physics/3d/physics_engine", ""))
    _append_status("Extension class registered: %s" % ClassDB.class_exists(&"Box3DPhysicsServer3D"))
    _append_status("Active backend: %s" % PhysicsServer3D.get_class())

    _create_camera_and_light()
    _create_ground()
    _create_falling_body_and_area()
    _create_hinge_door()
    _create_character_supports()
    _create_terrain_characters()
    _create_moving_platform()
    _create_query_targets()
    _runtime_contracts = RuntimeContracts.new()
    add_child(_runtime_contracts)
    # Run alongside the bounded movement fixture, not after its walkers reach an edge.
    _check_large_surface_motion()
    _run_checks()


func _box_collision(size: Vector3) -> CollisionShape3D:
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = size
    collision.shape = shape
    return collision


func _check_large_surface_motion() -> void:
    var ok := true
    for width in [100.0, 10000.0, -1.0]:
        var floor_body := StaticBody3D.new()
        floor_body.collision_layer = 64
        floor_body.collision_mask = 0
        if width < 0.0:
            var boundary := CollisionShape3D.new()
            boundary.shape = WorldBoundaryShape3D.new()
            floor_body.add_child(boundary)
        else:
            floor_body.position.y = -5.0
            floor_body.add_child(_box_collision(Vector3(width, 10, width)))
        add_child(floor_body)
        for kind in ["cylinder", "box"]:
            var body := CharacterBody3D.new()
            body.collision_layer = 0
            body.collision_mask = 64
            body.position.y = 20.0
            if kind == "cylinder":
                var collision := CollisionShape3D.new()
                var cylinder := CylinderShape3D.new()
                cylinder.radius = 0.35
                cylinder.height = 1.8
                collision.shape = cylinder
                body.add_child(collision)
            else:
                body.add_child(_box_collision(Vector3(0.7, 1.8, 0.7)))
            add_child(body)
            await get_tree().physics_frame
            await get_tree().physics_frame
            for position in [Vector2.ZERO, Vector2(0.1, 0), Vector2(-1.13, 0.1)]:
                for gap in [0.001, 0.1, 1.0]:
                    var parameters := PhysicsTestMotionParameters3D.new()
                    parameters.from.origin = Vector3(position.x, 0.9 + gap, position.y)
                    parameters.motion = Vector3.DOWN * maxf(0.02, 2.0 * gap)
                    parameters.margin = 0.001
                    parameters.recovery_as_collision = true
                    var result := PhysicsTestMotionResult3D.new()
                    var hit := PhysicsServer3D.body_test_motion(body.get_rid(), parameters, result)
                    var valid := hit and result.get_collision_count() > 0
                    if valid:
                        var remaining_gap: float = gap + result.get_travel().y
                        valid = result.get_collider_rid() == floor_body.get_rid() and result.get_collision_normal().dot(Vector3.UP) > 0.99 and remaining_gap >= -0.0005 and remaining_gap <= 0.007
                    if not valid:
                        print("Large surface miss: ", kind, " width=", width, " gap=", gap, " position=", position)
                        ok = false
            body.queue_free()
            await get_tree().process_frame
        if width < 0.0:
            var tilt := Basis(Vector3.BACK, deg_to_rad(2.0))
            var plane_shape: WorldBoundaryShape3D = floor_body.get_child(0).shape
            plane_shape.plane = Plane(tilt.y, 0.0)
            var at := tilt.x * 100.0
            var ray := PhysicsRayQueryParameters3D.create(at + tilt.y, at - tilt.y, 64)
            var hit := get_world_3d().direct_space_state.intersect_ray(ray)
            ok = ok and not hit.is_empty() and hit.position.distance_to(at) < 0.001
        floor_body.queue_free()
        await get_tree().process_frame
    _large_surfaces_ok = ok


func _create_character_supports() -> void:
    for index in 2:
        var character := CharacterBody3D.new()
        character.position = Vector3(-4.0 + index * 7.0, 0.5, 3.0)
        character.add_child(_box_collision(Vector3(2, 1, 2)))
        add_child(character)
        _characters.append(character)

        var load_body := RigidBody3D.new()
        load_body.position = character.position + Vector3(0, 1.3, 0)
        load_body.add_child(_box_collision(Vector3(0.4, 0.4, 0.4)))
        add_child(load_body)
        _loads.append(load_body)


func _physics_process(_delta: float) -> void:
    var started := Time.get_ticks_usec()
    for index in _characters.size():
        var character := _characters[index]
        character.velocity = Vector3(index * 0.15, -0.5, 0)
        character.move_and_slide()
        if absf(character.position.y - 0.5) > 0.15:
            _character_support_ok = false
    for fixture in _terrain:
        var character: CharacterBody3D = fixture.body
        character.velocity = Vector3(1.0, -1.0, 0.0)
        character.move_and_slide()
        var expected_y: float = fixture.floor.position.y + (0.5 if fixture.kind == 2 else 0.75)
        if fixture.kind == 0:
            expected_y = -0.25 + 0.25 / cos(PI / 6.0) + tan(PI / 6.0) * (character.position.x - fixture.floor.position.x) + 0.2 / cos(PI / 6.0) + 0.3
        if absf(character.position.y - expected_y) > 0.045:
            _terrain_ok = false
        fixture.max_height_error = maxf(fixture.max_height_error, absf(character.position.y - expected_y))
        if character.is_on_floor():
            fixture.grounded += 1
    _platform_rider.velocity = Vector3(0, -1, 0)
    _platform_rider.move_and_slide()
    if _platform_rider.is_on_floor():
        _platform_grounded += 1
    if absf(_platform_rider.position.y - 2.5) > 0.03:
        _platform_ok = false
    _physics_usec += Time.get_ticks_usec() - started
    _physics_frames += 1


func _create_moving_platform() -> void:
    _platform = MovingPlatform.new()
    _platform.position = Vector3(0, 1.5, 5)
    _platform.collision_layer = 16
    # Native damping must not shorten the platform's commanded travel.
    PhysicsServer3D.body_set_param(_platform.get_rid(), PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 30.0)
    _platform.add_child(_box_collision(Vector3(4, 1, 2)))
    var visual := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = Vector3(4, 1, 2)
    visual.mesh = mesh
    _platform.add_child(visual)
    add_child(_platform)
    _platform_rider = CharacterBody3D.new()
    _platform_rider.collision_layer = 0
    _platform_rider.collision_mask = 16
    _platform_rider.position = Vector3(0, 2.5, 5)
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.2
    capsule.height = 1.0
    collision.shape = capsule
    _platform_rider.add_child(collision)
    var rider_visual := MeshInstance3D.new()
    var rider_mesh := CapsuleMesh.new()
    rider_mesh.radius = capsule.radius
    rider_mesh.height = capsule.height
    rider_visual.mesh = rider_mesh
    _platform_rider.add_child(rider_visual)
    add_child(_platform_rider)


func _create_query_targets() -> void:
    for index in 2:
        var body := StaticBody3D.new()
        body.position.x = 30.0 + index * 10.0
        body.collision_layer = 32
        body.collision_mask = 0
        if index == 0:
            body.add_child(_box_collision(Vector3.ONE))
            var capsule := CollisionShape3D.new()
            capsule.shape = CapsuleShape3D.new()
            capsule.position.y = -2.0
            body.add_child(capsule)
        else:
            var collision := CollisionShape3D.new()
            var mesh := BoxMesh.new()
            mesh.size = Vector3.ONE
            var shape := mesh.create_trimesh_shape()
            shape.backface_collision = true
            collision.shape = shape
            body.add_child(collision)
        add_child(body)


func _check_direct_queries() -> bool:
    var state := get_world_3d().direct_space_state
    var query := PhysicsShapeQueryParameters3D.new()
    query.collision_mask = 32
    var box := BoxShape3D.new()
    box.size = Vector3.ONE
    query.shape = box
    query.transform.origin = Vector3(30.6, 0, 0)
    var pairs := state.collide_shape(query)
    var cast := ShapeCast3D.new()
    cast.enabled = false
    cast.shape = box
    cast.collision_mask = 32
    cast.position.x = 32.0
    cast.target_position = Vector3.LEFT * 4.0
    add_child(cast)
    cast.force_shapecast_update()
    var cast_ok := cast.is_colliding() and absf(cast.get_closest_collision_unsafe_fraction() - 0.25) < 0.001
    cast.queue_free()
    var ok := pairs.size() >= 2 and (pairs[1] - pairs[0]).distance_to(Vector3(0.4, 0, 0)) < 0.02
    var sphere := SphereShape3D.new()
    sphere.radius = 0.25
    query.shape = sphere
    query.transform.origin.x = 40.6
    pairs = state.collide_shape(query)
    ok = ok and pairs.size() >= 2 and (pairs[1] - pairs[0]).distance_to(Vector3(0.15, 0, 0)) < 0.02
    query.transform.origin.x = 30.6
    var rest := state.get_rest_info(query)
    ok = ok and rest.get("normal", Vector3.ZERO).distance_to(Vector3.RIGHT) < 0.01
    query.transform.origin.x = 32.0
    query.motion = Vector3(-3, 0, 0)
    ok = ok and state.get_rest_info(query).is_empty()
    query.motion = Vector3.ZERO
    query.transform.origin.x = 30.8
    query.margin = 0.1
    ok = ok and not state.intersect_shape(query).is_empty()
    query.transform.origin.x = 32.0
    query.motion = Vector3(-2, 0, 0)
    ok = ok and absf(state.cast_motion(query)[0] - 0.575) < 0.001
    query.margin = 0.0
    query.motion = Vector3.UP
    ok = ok and state.cast_motion(query) == PackedFloat32Array([1.0, 1.0])
    query.transform.origin.x = 30.0
    ok = ok and state.cast_motion(query) == PackedFloat32Array([1.0, 1.0])
    var ray := PhysicsRayQueryParameters3D.create(Vector3(30, 0, 0), Vector3(32, 0, 0), 32)
    ray.hit_from_inside = false
    ok = ok and state.intersect_ray(ray).is_empty()
    ray.from.x = 40.0
    ray.to.x = 42.0
    ray.hit_back_faces = true
    var hit := state.intersect_ray(ray)
    ok = ok and hit.get("face_index", -1) >= 0 and hit.get("normal", Vector3.ZERO).distance_to(Vector3.LEFT) < 0.01
    ray.hit_back_faces = false
    ray.from = Vector3(42, 0.125, -0.25)
    ray.to = Vector3(40.5, 0.125, -0.25)
    hit = state.intersect_ray(ray)
    ok = ok and hit.get("face_index", -1) >= 0 and hit.get("position") == ray.to
    # Approach from below so the capsule stays clear of the upward sphere cast.
    ray.from = Vector3(30.5 + 1.0 / 1024, -4, 0)
    ray.to = Vector3(30.5 - 1.0 / 1024, 0, 0)
    hit = state.intersect_ray(ray)
    ok = ok and hit.get("shape", -1) == 1 and hit.position.distance_to(Vector3(30.5, -2, 0)) < 0.0001
    return ok and cast_ok and _check_wall_casts() and _check_live_query_filters() and _check_terrain_edge_queries() and _check_crowded_recovery()


func _check_wall_casts() -> bool:
    # Parallel faces can leave a tangential residual; far from the
    # origin the world-space contact can also round back into free space.
    var wall := BoxShape3D.new()
    wall.size = Vector3(1, 8, 8)
    var target := PhysicsServer3D.body_create()
    PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
    PhysicsServer3D.body_set_collision_layer(target, 32)
    PhysicsServer3D.body_add_shape(target, wall.get_rid())
    PhysicsServer3D.body_set_space(target, get_world_3d().space)
    var box := BoxShape3D.new()
    box.size = Vector3.ONE * 0.6
    var cast := ShapeCast3D.new()
    cast.enabled = false
    cast.shape = box
    cast.collision_mask = 32
    cast.target_position = Vector3.LEFT * 0.052
    add_child(cast)
    var ok := true
    for x in [0, 1024]:
        var frame := Transform3D(Basis(Vector3.BACK, 0.3 if x == 0 else 0.0), Vector3(x, 12, 0))
        PhysicsServer3D.body_set_state(target, PhysicsServer3D.BODY_STATE_TRANSFORM, frame)
        cast.transform = frame.translated_local(Vector3.RIGHT * 0.85)
        cast.force_shapecast_update()
        ok = ok and cast.is_colliding() and cast.get_collider_rid(0) == target
    cast.queue_free()
    PhysicsServer3D.free_rid(target)
    return ok


func _check_terrain_edge_queries() -> bool:
    var mesh := ConcavePolygonShape3D.new()
    mesh.set_faces(PackedVector3Array([Vector3(-1, 0, -2), Vector3(1, 0, -2), Vector3(-1, 0, 2),
        Vector3(1, 0, -2), Vector3(1, 0, 2), Vector3(-1, 0, 2)]))
    # A translated wall verifies that the rule isn't tied to world up.
    var frame := Transform3D(Basis(Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)), Vector3(-30, 40, 10))
    var target := PhysicsServer3D.body_create()
    PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
    PhysicsServer3D.body_set_collision_layer(target, 32)
    PhysicsServer3D.body_add_shape(target, mesh.get_rid())
    PhysicsServer3D.body_set_space(target, get_world_3d().space)
    # Cross the shared diagonal from below before turning this sheet into a wall.
    var state := get_world_3d().direct_space_state
    var seam := PhysicsRayQueryParameters3D.create(Vector3(-0.45, -0.1, -3.7), Vector3(0.95, 0.1, 2.7), 32)
    var ok := state.intersect_ray(seam).is_empty()
    mesh.backface_collision = true
    var seam_hit := state.intersect_ray(seam)
    ok = ok and seam_hit.get("rid") == target and seam_hit.position.distance_to(Vector3(0.25, 0, -0.5)) < 0.0001
    mesh.backface_collision = false
    PhysicsServer3D.body_set_state(target, PhysicsServer3D.BODY_STATE_TRANSFORM, frame)
    var shape := BoxShape3D.new()
    var mover := PhysicsServer3D.body_create()
    PhysicsServer3D.body_set_mode(mover, PhysicsServer3D.BODY_MODE_KINEMATIC)
    PhysicsServer3D.body_set_collision_layer(mover, 0)
    PhysicsServer3D.body_set_collision_mask(mover, 32)
    PhysicsServer3D.body_add_shape(mover, shape.get_rid())
    PhysicsServer3D.body_set_space(mover, get_world_3d().space)
    for flipped in [false, true]:
        var rotation := Basis(Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1)) if flipped else Basis()
        for height in [0.125, -0.125]:
            var parameters := PhysicsTestMotionParameters3D.new()
            parameters.from = frame * Transform3D(rotation, Vector3(2.5, height, 0))
            parameters.motion = frame.basis * Vector3(-2.5, 0, 0)
            parameters.margin = 0.001
            var result := PhysicsTestMotionResult3D.new()
            var hit := PhysicsServer3D.body_test_motion(mover, parameters, result)
            ok = ok and hit == (height > 0) and PhysicsServer3D.body_test_motion(mover, parameters) == hit
            if hit:
                ok = ok and result.get_collider_rid() == target and result.get_collision_normal().dot(frame.basis * Vector3.RIGHT) > 0.99
            var query := PhysicsShapeQueryParameters3D.new()
            query.shape = shape
            query.transform = frame * Transform3D(rotation, Vector3(1.53, height, 0))
            query.margin = 0.1
            query.collision_mask = 32
            query.exclude = [mover]
            ok = ok and not state.collide_shape(query).is_empty() == (height > 0)
            ok = ok and not state.get_rest_info(query).is_empty() == (height > 0)
    # A tilted capsule hits this wall's rim with its cap, not the shaft.
    var cap := PhysicsShapeQueryParameters3D.new()
    cap.shape = CapsuleShape3D.new()
    cap.transform = frame * Transform3D(Basis(Vector3.BACK, 0.31), Vector3(1.1, 3, 0))
    cap.motion = frame.basis * (Vector3.DOWN * 4.0)
    cap.collision_mask = 32
    var fractions := state.cast_motion(cap)
    cap.transform.origin += cap.motion * fractions[1]
    ok = ok and absf(fractions[1] - 0.52307) < 0.001 and state.get_rest_info(cap).get("rid") == target
    # A single concave shape can block both axes of one capsule sweep.
    var corner := ConcavePolygonShape3D.new()
    corner.set_faces(PackedVector3Array([Vector3(1, -4, -4), Vector3(1, 4, -4), Vector3(1, 0, 4),
        Vector3(-4, -1, -4), Vector3(4, -1, -4), Vector3(0, -1, 4)]))
    PhysicsServer3D.body_set_shape(target, 0, corner.get_rid())
    PhysicsServer3D.body_set_shape(mover, 0, cap.shape.get_rid())
    var sweep := PhysicsTestMotionParameters3D.new()
    sweep.from = frame * Transform3D(Basis(), Vector3(0.25, 0.25, 0))
    sweep.motion = frame.basis * Vector3(0.5, -0.5, 0)
    sweep.max_collisions = 2
    var pair := PhysicsTestMotionResult3D.new()
    ok = ok and PhysicsServer3D.body_test_motion(mover, sweep, pair) and pair.get_collision_count() == 2
    ok = ok and (pair.get_collision_normal(0) + pair.get_collision_normal(1)).distance_to(frame.basis * (Vector3.LEFT + Vector3.UP)) < 0.001
    PhysicsServer3D.free_rid(mover)
    PhysicsServer3D.free_rid(target)
    return ok


func _check_crowded_recovery() -> bool:
    var target := PhysicsServer3D.body_create()
    PhysicsServer3D.body_set_mode(target, PhysicsServer3D.BODY_MODE_STATIC)
    PhysicsServer3D.body_set_collision_layer(target, 32)
    var center := Vector3(-50, 40, 10)
    PhysicsServer3D.body_set_state(target, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), center))
    var tile := BoxShape3D.new()
    for x in range(-4, 5):
        for z in range(-4, 5):
            PhysicsServer3D.body_add_shape(target, tile.get_rid(), Transform3D(Basis(), Vector3(x, -0.5, z)))
    PhysicsServer3D.body_set_space(target, get_world_3d().space)
    var mover := PhysicsServer3D.body_create()
    PhysicsServer3D.body_set_mode(mover, PhysicsServer3D.BODY_MODE_KINEMATIC)
    PhysicsServer3D.body_set_collision_layer(mover, 0)
    PhysicsServer3D.body_set_collision_mask(mover, 32)
    var shape := BoxShape3D.new()
    shape.size = Vector3(10, 1, 10)
    PhysicsServer3D.body_add_shape(mover, shape.get_rid())
    PhysicsServer3D.body_set_space(mover, get_world_3d().space)
    var parameters := PhysicsTestMotionParameters3D.new()
    parameters.from.origin = center + Vector3.UP * 0.49
    parameters.margin = 0.001
    parameters.recovery_as_collision = true
    parameters.max_collisions = 32
    var full := PhysicsTestMotionResult3D.new()
    var ok := PhysicsServer3D.body_test_motion(mover, parameters, full) and full.get_collision_count() == 32
    parameters.max_collisions = 1
    var first := PhysicsTestMotionResult3D.new()
    ok = PhysicsServer3D.body_test_motion(mover, parameters, first) and PhysicsServer3D.body_test_motion(mover, parameters) and ok
    ok = ok and first.get_collision_count() == 1 and first.get_travel().is_equal_approx(full.get_travel())
    if first.get_collision_count() > 0 and full.get_collision_count() > 0:
        ok = ok and first.get_collider_shape() == full.get_collider_shape() and first.get_collision_point().is_equal_approx(full.get_collision_point())
    PhysicsServer3D.free_rid(mover)
    PhysicsServer3D.free_rid(target)
    return ok


func _check_live_query_filters() -> bool:
    var state := get_world_3d().direct_space_state
    var ok := true
    for areas in [false, true]:
        var target: CollisionObject3D = Area3D.new() if areas else StaticBody3D.new()
        target.position = Vector3(60 if areas else 64, 0, 0)
        target.collision_layer = 0
        target.collision_mask = 0
        target.add_child(_box_collision(Vector3.ONE))
        add_child(target)
        var ray := PhysicsRayQueryParameters3D.create(target.position + Vector3.UP * 3, target.position - Vector3.UP * 3, 64)
        ray.collide_with_bodies = not areas
        ray.collide_with_areas = areas
        target.collision_layer = 64
        ok = ok and state.intersect_ray(ray).get("collider") == target
        target.collision_layer = 128
        ok = ok and state.intersect_ray(ray).is_empty()
        ray.collision_mask = 128
        ok = ok and state.intersect_ray(ray).get("collider") == target
        target.free()
    return ok


func _create_terrain_characters() -> void:
    for index in 3:
        var floor_body := StaticBody3D.new()
        floor_body.collision_layer = 2 << index
        # Godot pair filtering accepts either body's mask. Only each terrain
        # character should interact with these floors, not the hinge/load demo.
        floor_body.collision_mask = 0
        floor_body.position = Vector3(-4.0 + index * 4.0, -0.25, -2.5)
        var collision := CollisionShape3D.new()
        var mesh := BoxMesh.new()
        mesh.size = Vector3(6, 0.5, 3)
        if index == 0:
            var box := BoxShape3D.new()
            box.size = mesh.size
            collision.shape = box
            floor_body.rotation.z = PI / 6.0
        elif index == 1:
            collision.shape = mesh.create_trimesh_shape()
        else:
            var heightmap := HeightMapShape3D.new()
            heightmap.map_width = 9
            heightmap.map_depth = 9
            var data := PackedFloat32Array()
            data.resize(81)
            data.fill(0.0)
            heightmap.map_data = data
            collision.shape = heightmap
            floor_body.position.y = 0.0
        floor_body.add_child(collision)
        var visual := MeshInstance3D.new()
        visual.mesh = mesh
        floor_body.add_child(visual)
        add_child(floor_body)
        var character := CharacterBody3D.new()
        character.collision_layer = 0
        character.collision_mask = floor_body.collision_layer
        var capsule := CapsuleShape3D.new()
        capsule.radius = 0.2
        capsule.height = 1.0
        var solid := CollisionShape3D.new()
        solid.shape = capsule
        character.add_child(solid)
        # Cross the centered heightmap's negative half, not just the native
        # corner-origin grid's old positive-coordinate overlap.
        character.position = floor_body.position + Vector3(-1.5 if index == 2 else -1.0, 0.48 if index == 2 else 0.73, -0.5 if index == 2 else 0.5)
        if index == 0:
            character.position.y = -0.25 + 0.25 / cos(PI / 6.0) - tan(PI / 6.0) + 0.2 / cos(PI / 6.0) + 0.3 - 0.02
        var actor_mesh := MeshInstance3D.new()
        var capsule_mesh := CapsuleMesh.new()
        capsule_mesh.radius = capsule.radius
        capsule_mesh.height = capsule.height
        actor_mesh.mesh = capsule_mesh
        character.add_child(actor_mesh)
        add_child(character)
        _terrain.append({"body": character, "floor": floor_body, "kind": index, "start": character.position.x, "grounded": 0, "max_height_error": 0.0})


func _create_status_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)

    var panel := ColorRect.new()
    panel.position = Vector2(16, 16)
    panel.size = Vector2(700, 400)
    panel.color = Color(0.02, 0.02, 0.02, 0.82)
    layer.add_child(panel)

    _status_label = Label.new()
    _status_label.position = Vector2(16, 12)
    _status_label.size = Vector2(668, 376)
    _status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    panel.add_child(_status_label)


func _append_status(line: String) -> void:
    _result_lines.append(line)
    _status_label.text = "\n".join(_result_lines)
    print(line)


func _create_camera_and_light() -> void:
    var camera := Camera3D.new()
    camera.position = Vector3(0, 5, 12)
    camera.rotation_degrees = Vector3(-18, 0, 0)
    add_child(camera)

    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-50, -30, 0)
    light.shadow_enabled = true
    add_child(light)


func _create_ground() -> void:
    var ground := StaticBody3D.new()
    ground.position = Vector3(0, -0.5, 0)

    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(12, 1, 12)
    collision.shape = shape
    ground.add_child(collision)

    var mesh := MeshInstance3D.new()
    var box_mesh := BoxMesh.new()
    box_mesh.size = shape.size
    mesh.mesh = box_mesh
    ground.add_child(mesh)
    add_child(ground)


func _create_falling_body_and_area() -> void:
    var area := Area3D.new()
    area.position = Vector3(0, 2.5, 0)
    area.body_entered.connect(func(_entered_body: Node3D) -> void: _area_entered = true)

    var area_collision := CollisionShape3D.new()
    var area_shape := BoxShape3D.new()
    area_shape.size = Vector3(3, 1, 3)
    area_collision.shape = area_shape
    area.add_child(area_collision)
    add_child(area)

    _body = RigidBody3D.new()
    _body.position = Vector3(0, 6, 0)

    var collision := CollisionShape3D.new()
    var shape := SphereShape3D.new()
    shape.radius = 0.5
    collision.shape = shape
    _body.add_child(collision)

    var mesh := MeshInstance3D.new()
    var sphere_mesh := SphereMesh.new()
    sphere_mesh.radius = 0.5
    sphere_mesh.height = 1.0
    mesh.mesh = sphere_mesh
    _body.add_child(mesh)
    add_child(_body)


func _create_hinge_door() -> void:
    var anchor := StaticBody3D.new()
    anchor.name = "HingeAnchor"
    anchor.position = Vector3(3, 1.5, 0)

    var anchor_collision := CollisionShape3D.new()
    var anchor_shape := BoxShape3D.new()
    anchor_shape.size = Vector3(0.2, 3, 0.2)
    anchor_collision.shape = anchor_shape
    anchor.add_child(anchor_collision)
    add_child(anchor)

    _door = RigidBody3D.new()
    _door.name = "HingeDoor"
    _door.position = Vector3(4, 1.5, 0)
    _door.gravity_scale = 0.0
    _door.can_sleep = false

    var door_collision := CollisionShape3D.new()
    var door_shape := BoxShape3D.new()
    door_shape.size = Vector3(2, 3, 0.15)
    door_collision.shape = door_shape
    _door.add_child(door_collision)

    var door_mesh := MeshInstance3D.new()
    var box_mesh := BoxMesh.new()
    box_mesh.size = door_shape.size
    door_mesh.mesh = box_mesh
    _door.add_child(door_mesh)
    add_child(_door)

    var hinge := HingeJoint3D.new()
    hinge.position = Vector3(3, 1.5, 0)
    hinge.node_a = NodePath("../HingeAnchor")
    hinge.node_b = NodePath("../HingeDoor")
    add_child(hinge)

    _initial_door_rotation = _door.rotation.z
    _door.apply_torque_impulse(Vector3(0, 0, 4.0))


func _run_checks() -> void:
    for _frame in 180:
        await get_tree().physics_frame

    var character := CharacterBody3D.new()
    character.position = Vector3(-3.0, 1.6, 0.0)
    var body_collision := CollisionShape3D.new()
    var body_shape := CapsuleShape3D.new()
    body_shape.radius = 0.25
    body_shape.height = 0.5
    body_collision.shape = body_shape
    character.add_child(body_collision)
    var ray_collision := CollisionShape3D.new()
    ray_collision.rotation.x = PI / 2.0
    var ray_shape := SeparationRayShape3D.new()
    ray_shape.length = 1.5
    ray_collision.shape = ray_shape
    character.add_child(ray_collision)
    add_child(character)
    await get_tree().physics_frame

    var motion_parameters := PhysicsTestMotionParameters3D.new()
    motion_parameters.from = character.global_transform
    motion_parameters.motion = Vector3(0.0, -0.25, 0.0)
    motion_parameters.margin = 0.001
    motion_parameters.collide_separation_ray = true
    var ray_result := PhysicsTestMotionResult3D.new()
    var ray_hit := PhysicsServer3D.body_test_motion(character.get_rid(), motion_parameters, ray_result)
    var ray_ok := (
        ray_hit
        and ray_result.get_collision_count() == 1
        and ray_result.get_collision_local_shape() == 1
        and ray_result.get_collision_normal().dot(Vector3.UP) > 0.99
        and absf(ray_result.get_collision_unsafe_fraction() - 0.4) < 0.03
    )

    var failures: Array[String] = []
    if PhysicsServer3D.get_class() != "Box3DPhysicsServer3D":
        failures.append("Box3D was requested but is not the active physics server")
    var direct_queries_ok := _check_direct_queries()
    if not direct_queries_ok:
        failures.append("Direct queries returned incorrect contact geometry, margins or ray options")
    if not _large_surfaces_ok:
        failures.append("Motion queries missed a large box or world boundary")
    for fixture in _terrain:
        print("Terrain %d: progress=%.3f grounded=%d height_error=%.4f" % [fixture.kind, fixture.body.position.x - fixture.start, fixture.grounded, fixture.max_height_error])
        if fixture.body.position.x - fixture.start < 0.5 or fixture.grounded < 170:
            _terrain_ok = false
    if not _terrain_ok:
        failures.append("Character slope/terrain movement lost support or stalled")
    print("Animated platform: x=%.3f rider_x=%.3f grounded=%d stopped_velocity=%s" % [_platform.position.x, _platform_rider.position.x, _platform_grounded, _platform_rider.get_platform_velocity()])
    _platform_ok = _platform_ok and (
        absf(_platform.position.x - 1.2) < 0.04
        and absf(_platform_rider.position.x - _platform.position.x) < 0.05
        and _platform.position.distance_to(_platform.stopped_position) < 0.001
        and _platform.basis.x.distance_to(Vector3.FORWARD) < 0.001
        and PhysicsServer3D.body_get_state(_platform.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING)
        and _platform_rider.get_platform_velocity().length() < 0.03
        and _platform_grounded >= 170
    )
    if not _platform_ok:
        failures.append("Animated platform did not carry its character or stop cleanly")
    motion_parameters.from.origin.y = 1.4
    motion_parameters.motion = Vector3.ZERO
    motion_parameters.collide_separation_ray = false
    motion_parameters.recovery_as_collision = true
    var embedded_result := PhysicsTestMotionResult3D.new()
    var embedded_ok := PhysicsServer3D.body_test_motion(character.get_rid(), motion_parameters, embedded_result) and embedded_result.get_travel().y > 0.09
    if not embedded_ok:
        failures.append("Embedded separation ray did not recover without casting")
    var requested_backend: String = ProjectSettings.get_setting("physics/3d/physics_engine", "")
    if requested_backend != EXPECTED_ENGINE:
        failures.append("Project physics backend is not Box3D")
    if not ClassDB.class_exists(&"Box3DPhysicsServer3D"):
        failures.append("Box3D extension class is not registered")
    if _body.global_position.y >= 5.0 or _body.global_position.y <= -3.0:
        failures.append("Falling body did not contact the ground correctly")
    if not _area_entered:
        failures.append("Area body_entered signal did not fire")
    if absf(_door.rotation.z - _initial_door_rotation) < 0.02:
        failures.append("Hinge-connected body did not rotate")
    if not ray_ok:
        failures.append("SeparationRayShape3D motion query did not snap to the floor")
    for index in _characters.size():
        if absf(_loads[index].position.y - (_characters[index].position.y + 0.7)) > 0.06:
            _character_support_ok = false
        if absf(_loads[index].position.x - _characters[index].position.x) > 0.8:
            _character_support_ok = false
    if not _character_support_ok:
        failures.append("A rigid load lost support or drove a character into the floor")

    _append_status("Body Y after 180 frames: %.3f" % _body.global_position.y)
    _append_status("Area event received: %s" % _area_entered)
    _append_status("Door rotation delta: %.3f" % absf(_door.rotation.z - _initial_door_rotation))
    _append_status("Separation ray motion query: %s" % ("PASS" if ray_ok else "FAIL"))
    _append_status("Idle/moving character rigid-load support: %s" % ("PASS" if _character_support_ok else "FAIL"))
    _append_status("Slope/terrain character movement: %s" % ("PASS" if _terrain_ok else "FAIL"))
    _append_status("Separation ray recovery without casting: %s" % ("PASS" if embedded_ok else "FAIL"))
    _append_status("Animated platform character support: %s" % ("PASS" if _platform_ok else "FAIL"))
    _append_status("Direct query geometry/options: %s" % ("PASS" if direct_queries_ok else "FAIL"))
    _append_status("Large-surface character motion: %s" % ("PASS" if _large_surfaces_ok else "FAIL"))
    var materials_ok: bool = _runtime_contracts.complete and _runtime_contracts.materials_ok
    var joints_ok: bool = _runtime_contracts.complete and _runtime_contracts.joints_ok
    _append_status("Live PhysicsMaterial response: %s" % ("PASS" if materials_ok else "FAIL"))
    _append_status("Live hinge/slider constraints: %s" % ("PASS" if joints_ok else "FAIL"))
    var hinge_impulse_ok: bool = _runtime_contracts.complete and _runtime_contracts.hinge_impulse_ok
    _append_status("Hinge motor impulse budget: %s" % ("PASS" if hinge_impulse_ok else "FAIL"))
    if not hinge_impulse_ok:
        failures.append("Hinge motor impulse budget failed")
    var mesh_contacts_ok: bool = _runtime_contracts.complete and _runtime_contracts.mesh_contacts_ok
    _append_status("Mesh seam/dense contacts: %s" % ("PASS" if mesh_contacts_ok else "FAIL"))
    var world_joints_ok: bool = _runtime_contracts.world_joints_ok
    _append_status("World-anchored pin/hinge/slider: %s" % ("PASS" if world_joints_ok else "FAIL"))
    if not world_joints_ok:
        failures.append("World-anchored joint contract failed")
    var ccd_response_ok: bool = _runtime_contracts.ccd_response_ok
    _append_status("Thin-surface CCD response: %s" % ("PASS" if ccd_response_ok else "FAIL"))
    if not ccd_response_ok:
        failures.append("CCD response crossed a thin surface or lost tangential travel")
    _append_status("CCD sensor crossings: %s" % ("PASS" if _runtime_contracts.ccd_sensors_ok else "FAIL"))
    if not _runtime_contracts.ccd_sensors_ok:
        failures.append("CCD sensor decoys or overflow lost Area3D events")
    _append_status("Motion exceptions/inverted limits: %s" % ("PASS" if _runtime_contracts.motion_limits_ok else "FAIL"))
    if not _runtime_contracts.motion_limits_ok:
        failures.append("Reverse motion exceptions or inverted joint limits failed")
    var moving_mesh_ok: bool = _runtime_contracts.moving_mesh_ok
    _append_status("Moving mesh pickup: %s" % ("PASS" if moving_mesh_ok else "FAIL"))
    if not moving_mesh_ok:
        failures.append("A rising mesh platform did not pick up a separated rigid body")
    var transform_wake_ok: bool = _runtime_contracts.transform_wake_ok
    _append_status("Sleeping rigid-body transform: %s" % ("PASS" if transform_wake_ok else "FAIL"))
    if not transform_wake_ok:
        failures.append("A pose rewrite woke a sleeper, or the lifted brick failed to fall")
    var callback_userdata_ok: bool = _runtime_contracts.callback_userdata_ok
    _append_status("Callback userdata cleanup: %s" % ("PASS" if callback_userdata_ok else "FAIL"))
    if not callback_userdata_ok:
        failures.append("Userdata cleanup dispatched state sync from a body's previous space")
    var mass_overrides_ok: bool = _runtime_contracts.mass_overrides_ok
    _append_status("Mass override response: %s" % ("PASS" if mass_overrides_ok else "FAIL"))
    if not mass_overrides_ok:
        failures.append("Mass override response failed")
    var direct_mass_state_ok: bool = _runtime_contracts.direct_mass_state_ok
    _append_status("Direct mass-state reporting: %s" % ("PASS" if direct_mass_state_ok else "FAIL"))
    if not direct_mass_state_ok:
        failures.append("Direct mass-state reporting failed")
    var area_gravity_ok: bool = _runtime_contracts.area_gravity_ok
    _append_status("Area gravity integration/sleep: %s" % ("PASS" if area_gravity_ok else "FAIL"))
    if not area_gravity_ok:
        failures.append("Area gravity moved kinematics, woke sleepers or disagreed with world gravity")
    var area_detection_ok: bool = _runtime_contracts.area_detection_ok
    _append_status("Area filtering/monitoring/shapes: %s" % ("PASS" if area_detection_ok else "FAIL"))
    if not area_detection_ok:
        failures.append("Area directed filters, live monitoring, shape events or dormant query visibility failed")
    var area_composition_ok: bool = _runtime_contracts.area_composition_ok
    _append_status("Area override composition: %s" % ("PASS" if area_composition_ok else "FAIL"))
    if not area_composition_ok:
        failures.append("Replace-combine gravity dropped world defaults")
    var surface_contacts_ok: bool = _runtime_contracts.surface_contacts_ok
    _append_status("Static surfaces/contact reports: %s" % ("PASS" if surface_contacts_ok else "FAIL"))
    if not surface_contacts_ok:
        failures.append("Static surface response, full impulse or sleeping contact invalidation failed")
    var body_space_state_ok: bool = _runtime_contracts.body_space_state_ok
    _append_status("Body space motion/sleep: %s" % ("PASS" if body_space_state_ok else "FAIL"))
    if not body_space_state_ok:
        failures.append("Body space/node lifecycle lost motion or sleep state")
    var impact_fluid_ok: bool = _runtime_contracts.impact_fluid_ok
    _append_status("Pre-impact motion and buoyancy: %s" % ("PASS" if impact_fluid_ok else "FAIL"))
    if not impact_fluid_ok:
        failures.append("Pre-impact motion or submerged hull lift failed")
    var constant_load_wake_ok: bool = _runtime_contracts.constant_load_wake_ok
    _append_status("Persistent load wake/sleep: %s" % ("PASS" if constant_load_wake_ok else "FAIL"))
    if not constant_load_wake_ok:
        failures.append("Persistent load edits failed to wake or woke bodies on every tick")
    var callback_sleep_ok: bool = _runtime_contracts.callback_sleep_ok
    _append_status("Direct callback sleep eligibility: %s" % ("PASS" if callback_sleep_ok else "FAIL"))
    if not callback_sleep_ok:
        failures.append("Direct integration callbacks ran on sleepers or lost final sleep notifications")
    if not mesh_contacts_ok:
        failures.append("Mesh seam/dense contact support failed")
    if not materials_ok or not joints_ok:
        failures.append("Live material or joint contract failed")
    _append_status("Six character queries: %.1f us/frame average" % (float(_physics_usec) / maxi(_physics_frames, 1)))

    if failures.is_empty():
        _append_status("RESULT: PASS")
    else:
        for failure in failures:
            _append_status("FAIL: %s" % failure)
        _append_status("RESULT: FAIL")
    # A console result precedes rendering. Keep the capture fence separate from
    # physics success; frame submission does not certify pixels or target hardware.
    await get_tree().process_frame
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    print("Smoke result frame submitted")
