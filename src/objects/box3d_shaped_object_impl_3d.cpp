#include "box3d_shaped_object_impl_3d.hpp"

#include "../misc/box3d_material.hpp"

#include "../misc/type_conversions.hpp"
#include "../shapes/box3d_box_shape_impl_3d.hpp"
#include "../shapes/box3d_capsule_shape_impl_3d.hpp"
#include "../shapes/box3d_concave_polygon_shape_impl_3d.hpp"
#include "../shapes/box3d_convex_polygon_shape_impl_3d.hpp"
#include "../shapes/box3d_cylinder_shape_impl_3d.hpp"
#include "../shapes/box3d_heightmap_shape_impl_3d.hpp"
#include "../shapes/box3d_shape_impl_3d.hpp"
#include "../shapes/box3d_sphere_shape_impl_3d.hpp"
#include "../shapes/box3d_world_boundary_shape_impl_3d.hpp"
#include "../spaces/box3d_space_3d.hpp"

#include <box3d/box3d.h>
#include <box3d/collision.h>

namespace {

bool uses_mesh(PhysicsServer3D::ShapeType p_type) {
	return p_type == PhysicsServer3D::SHAPE_CONCAVE_POLYGON || p_type == PhysicsServer3D::SHAPE_HEIGHTMAP;
}

// Box3D borrows this mesh until its fixture (or the whole body) is gone.
void release_owned_mesh(Box3DShapeInstance3D& p_instance) {
	if (p_instance.get_owned_mesh() != nullptr) {
		b3DestroyMesh(p_instance.get_owned_mesh());
		p_instance.set_owned_mesh(nullptr);
	}
}

// Preserve a live convex fixture's ID. Sensors compare IDs across steps; recreating
// the fixture also drops the current area override before the next integration.
b3ShapeId sync_box3d_shape(
		b3BodyId p_body_id,
		Box3DShapeInstance3D& p_instance,
		uint32_t p_layer,
		uint32_t p_mask,
		bool p_is_sensor,
		bool p_sensor_events,
		bool p_hit_events,
		float p_friction,
		float p_restitution) {
	Box3DShapeImpl3D* shape = p_instance.get_shape();
	if (shape == nullptr || p_instance.is_disabled()) {
		return b3_nullShapeId;
	}

	const PhysicsServer3D::ShapeType type = shape->get_type();
	const b3ShapeId current = p_instance.get_shape_id();

	b3ShapeDef def = b3DefaultShapeDef();
	// Publish geometry now; let the owner finalize mass and solver extents.
	def.updateBodyMass = false;
	// The body stores the Godot object. The fixture's userData is the space's
	// sensor-overlap list head; it stays null unless this fixture overlaps a sensor.
	def.filter = godot_to_b3_filter(p_layer, p_mask);
	def.isSensor = p_is_sensor;
	def.enableHitEvents = p_hit_events;
	// A concave shape may be a sensor, but never a sensor visitor (Box3D can't proxy it).
	def.enableSensorEvents = p_is_sensor ? p_sensor_events : !uses_mesh(type);
	def.enableCustomFiltering = p_is_sensor;
	// Godot contact monitoring reads touching manifolds directly. It doesn't consume
	// Box3D's separate begin/end event stream; leave that opt-in stream disabled.
	def.density = 1.0f;
	def.baseMaterial = box3d_surface_material(p_friction, p_restitution);

	const Transform3D& local = p_instance.get_transform();
	// Positive X/Z spacing on a height map is baked into every vertex below.
	if (type != PhysicsServer3D::SHAPE_HEIGHTMAP || !Box3DHeightMapShapeImpl3D::is_grid_basis(local.basis)) {
		box3d_warn_if_scaled(local.basis);
	}

	const auto apply_hull = [&](const b3HullData* p_hull, bool p_bake_transform = false) -> b3ShapeId {
		if (p_hull == nullptr) {
			return b3_nullShapeId;
		}
		if (!p_instance.has_shape_id()) {
			if (p_bake_transform) {
				return b3CreateTransformedHullShape(p_body_id, &def, p_hull, godot_to_b3_transform(local), b3Vec3_one);
			}
			return b3CreateHullShape(p_body_id, &def, p_hull);
		}
		if (p_bake_transform) {
			b3HullData* baked = b3CloneAndTransformHull(p_hull, godot_to_b3_transform(local), b3Vec3_one);
			if (baked == nullptr) {
				return b3_nullShapeId;
			}
			b3Shape_SetHull(current, baked);
			b3DestroyHull(baked);
		} else {
			b3Shape_SetHull(current, p_hull);
		}
		return current;
	};

	switch (type) {
		case PhysicsServer3D::SHAPE_SEPARATION_RAY:
			// Separation rays only participate in motion queries. Giving a zero-width
			// segment a live fixture would make it affect mass and regular contacts.
			return b3_nullShapeId;

		case PhysicsServer3D::SHAPE_SPHERE: {
			auto* sphere_shape = static_cast<Box3DSphereShapeImpl3D*>(shape);
			b3Sphere sphere;
			sphere.center = godot_to_b3(local.origin);
			sphere.radius = (float)sphere_shape->get_radius();
			if (p_instance.has_shape_id()) {
				b3Shape_SetSphere(current, &sphere);
				return current;
			}
			return b3CreateSphereShape(p_body_id, &def, &sphere);
		}

		case PhysicsServer3D::SHAPE_CAPSULE: {
			auto* capsule_shape = static_cast<Box3DCapsuleShapeImpl3D*>(shape);
			const float radius = (float)capsule_shape->get_radius();
			const float height = (float)capsule_shape->get_height();
			const float half_seg = MAX(0.0f, height * 0.5f - radius);
			const Vector3 local_c1 = local.xform(Vector3(0, half_seg, 0));
			const Vector3 local_c2 = local.xform(Vector3(0, -half_seg, 0));
			b3Capsule capsule;
			capsule.center1 = godot_to_b3(local_c1);
			capsule.center2 = godot_to_b3(local_c2);
			capsule.radius = radius;
			if (p_instance.has_shape_id()) {
				// Match b3CreateCapsuleShape's near-zero segment conversion.
				if (b3DistanceSquared(capsule.center1, capsule.center2) <= B3_LINEAR_SLOP * B3_LINEAR_SLOP) {
					const b3Sphere sphere{b3Lerp(capsule.center1, capsule.center2, 0.5f), radius};
					b3Shape_SetSphere(current, &sphere);
				} else {
					b3Shape_SetCapsule(current, &capsule);
				}
				return current;
			}
			return b3CreateCapsuleShape(p_body_id, &def, &capsule);
		}

		case PhysicsServer3D::SHAPE_BOX: {
			auto* box_shape = static_cast<Box3DBoxShapeImpl3D*>(shape);
			const Vector3 half = box_shape->get_half_extents();
			const b3Transform box_transform = godot_to_b3_transform(local);
			b3BoxHull box_hull = b3MakeTransformedBoxHull((float)half.x, (float)half.y, (float)half.z, box_transform);
			return apply_hull(&box_hull.base);
		}

		case PhysicsServer3D::SHAPE_CYLINDER: {
			auto* cylinder_shape = static_cast<Box3DCylinderShapeImpl3D*>(shape);
			b3HullData* hull = cylinder_shape->acquire_fixture_hull();
			const b3ShapeId id = apply_hull(hull, true);
			cylinder_shape->release_fixture_hull(hull);
			return id;
		}

		case PhysicsServer3D::SHAPE_CONVEX_POLYGON: {
			auto* convex_shape = static_cast<Box3DConvexPolygonShapeImpl3D*>(shape);
			return apply_hull(convex_shape->get_hull(), local != Transform3D());
		}

		case PhysicsServer3D::SHAPE_CONCAVE_POLYGON: {
			auto* mesh_shape = static_cast<Box3DConcavePolygonShapeImpl3D*>(shape);
			def.invokeContactCreation = true;

			// b3CreateMeshShape takes no transform, so an offset or rotated instance needs
			// its own mesh with the local transform baked into the vertices.
			if (local == Transform3D()) {
				const b3MeshData* mesh = mesh_shape->get_mesh();
				if (mesh == nullptr) {
					return b3_nullShapeId;
				}
				return b3CreateMeshShape(p_body_id, &def, mesh, b3Vec3{1.0f, 1.0f, 1.0f});
			}

			b3MeshData* baked = Box3DConcavePolygonShapeImpl3D::build_mesh(mesh_shape->get_faces(), local, &p_instance.get_owned_mesh_input_faces());
			if (baked == nullptr) {
				return b3_nullShapeId;
			}
			p_instance.set_owned_mesh(baked);
			return b3CreateMeshShape(p_body_id, &def, baked, b3Vec3{1.0f, 1.0f, 1.0f});
		}

		case PhysicsServer3D::SHAPE_HEIGHTMAP: {
			auto* height_shape = static_cast<Box3DHeightMapShapeImpl3D*>(shape);
			def.invokeContactCreation = true;
			if (local == Transform3D()) {
				const b3MeshData* mesh = height_shape->get_mesh();
				if (mesh == nullptr) {
					return b3_nullShapeId;
				}
				return b3CreateMeshShape(p_body_id, &def, mesh, b3Vec3{1.0f, 1.0f, 1.0f});
			}
			b3MeshData* baked = height_shape->build_mesh(local);
			if (baked == nullptr) {
				return b3_nullShapeId;
			}
			p_instance.set_owned_mesh(baked);
			return b3CreateMeshShape(p_body_id, &def, baked, b3Vec3{1.0f, 1.0f, 1.0f});
		}

		case PhysicsServer3D::SHAPE_WORLD_BOUNDARY: {
			auto* boundary_shape = static_cast<Box3DWorldBoundaryShapeImpl3D*>(shape);
			const Plane plane = boundary_shape->get_plane();
			const Vector3 normal = plane.normal.normalized();
			// Build a box hull plate centered `distance` along `normal` from the origin,
			// oriented so its local +Y faces along the plane normal.
			const Vector3 up(0, 1, 0);
			const Vector3 axis = up.cross(normal);
			const real_t sine = axis.length();
			Basis basis;
			if (sine > 0) {
				// Keep shallow tilts even when the dot product rounds to +/-1.
				basis = Basis(axis / sine, Math::atan2(sine, normal.y));
			} else if (normal.y < 0) {
				basis = Basis(Vector3(1, 0, 0), Math_PI);
			}
			const Vector3 origin = normal * (real_t)(plane.d - Box3DWorldBoundaryShapeImpl3D::PLATE_HALF_THICKNESS);
			const Transform3D plate_transform(basis, origin);
			const Transform3D combined = local * plate_transform;
			const b3Transform box_transform = godot_to_b3_transform(combined);
			b3BoxHull box_hull = b3MakeTransformedBoxHull(
					Box3DWorldBoundaryShapeImpl3D::PLATE_HALF_EXTENT,
					Box3DWorldBoundaryShapeImpl3D::PLATE_HALF_THICKNESS,
					Box3DWorldBoundaryShapeImpl3D::PLATE_HALF_EXTENT,
					box_transform);
			return apply_hull(&box_hull.base);
		}

		default: {
			ERR_FAIL_V_MSG(b3_nullShapeId, "Box3D: unsupported shape type used on a body.");
		}
	}
}

} // namespace

Box3DShapedObjectImpl3D::~Box3DShapedObjectImpl3D() {
	_destroy_body_id();
	for (auto& instance : shapes) {
		if (Box3DShapeImpl3D* shape = instance.get_shape()) {
			shape->remove_owner(this);
		}
	}
}

Transform3D Box3DShapedObjectImpl3D::get_transform() const {
	if (has_body_id()) {
		return b3_to_godot(b3Body_GetTransform(body_id));
	}
	return cached_transform;
}

bool Box3DShapedObjectImpl3D::_matches_transform(const Transform3D& p_current, const Transform3D& p_requested) const {
	if (p_current.origin != p_requested.origin) {
		return false;
	}
	// A native quaternion (of either sign) reads back as a reconstructed
	// basis. Match that exact round trip, not a tolerance on authored moves.
	return p_current.basis == p_requested.basis ||
			(has_body_id() && p_current.basis.is_equal_approx(p_requested.basis) && p_requested.basis.is_rotation() &&
					p_current.basis == Basis(p_requested.basis.get_rotation_quaternion()));
}

void Box3DShapedObjectImpl3D::set_transform(const Transform3D& p_transform) {
	const Transform3D previous = get_transform();
	if (_matches_transform(previous, p_transform)) {
		return;
	}
	cached_transform = p_transform;
	if (has_body_id()) {
		// _matches_transform already rejected exact repeats and native round trips.
		// A series of individually tiny turns can still move a support appreciably.
		_before_contact_change(true);
		const b3Transform t = godot_to_b3_transform(p_transform);
		b3Body_SetTransform(body_id, t.p, t.q);
	}
}

void Box3DShapedObjectImpl3D::add_shape(Box3DShapeImpl3D* p_shape, const Transform3D& p_transform, bool p_disabled) {
	p_shape->add_owner(this);
	Box3DShapeInstance3D instance(p_shape, p_transform);
	instance.set_disabled(p_disabled);
	instance.set_attachment_order(shapes.is_empty() ? 0 : shapes[shapes.size() - 1].get_attachment_order() + 1);
	shapes.push_back(instance);

	if (has_body_id() && !p_disabled) {
		_before_contact_change(false, &shapes[shapes.size() - 1]);
		_sync_shape_instance(shapes[shapes.size() - 1]);
		_finish_shape_mutation(true);
	}
}

void Box3DShapedObjectImpl3D::remove_shape(const Box3DShapeImpl3D* p_shape) {
	// Freeing a shared resource is one synchronous operation per owner. Keep the
	// old reverse fixture/exit order, then compact the surviving slots just once.
	uint32_t first = shapes.size();
	bool live_change = false;
	for (int32_t i = (int32_t)shapes.size() - 1; i >= 0; i--) {
		if (shapes[i].get_shape() == p_shape) {
			if (first == shapes.size()) {
				_before_contact_change();
			}
			live_change |= !shapes[i].is_disabled();
			_destroy_shape_instance(shapes[i]);
			shapes[i].get_shape()->remove_owner(this);
			first = (uint32_t)i;
		}
	}
	if (first == shapes.size()) {
		return;
	}
	uint32_t write = first;
	for (uint32_t read = first + 1; read < shapes.size(); ++read) {
		if (shapes[read].get_shape() != p_shape) {
			shapes[write++] = shapes[read];
		}
	}
	shapes.resize(write);
	if (space != nullptr && first < write) {
		space->refresh_shape_indices(this, int32_t(first));
	}
	_finish_shape_mutation(live_change);
}

void Box3DShapedObjectImpl3D::remove_shape(int32_t p_index) {
	ERR_FAIL_INDEX(p_index, (int32_t)shapes.size());
	Box3DShapeInstance3D& instance = shapes[p_index];
	const bool live_change = !instance.is_disabled();
	// Removing even a disabled slot can renumber surviving contacts.
	if (live_change || p_index + 1 < (int32_t)shapes.size()) {
		_before_contact_change(false, p_index + 1 == (int32_t)shapes.size() ? &instance : nullptr);
	}
	_destroy_shape_instance(instance);
	if (Box3DShapeImpl3D* shape = instance.get_shape()) {
		shape->remove_owner(this);
	}
	shapes.remove_at(p_index);
	if (space != nullptr && p_index < (int32_t)shapes.size()) {
		space->refresh_shape_indices(this, p_index);
	}
	_finish_shape_mutation(live_change);
}

void Box3DShapedObjectImpl3D::set_collision_layer(uint32_t p_layer) {
	if (collision_layer == p_layer) {
		return;
	}
	Box3DObjectImpl3D::set_collision_layer(p_layer);
	_update_shape_filters();
}

void Box3DShapedObjectImpl3D::set_collision_mask(uint32_t p_mask) {
	if (collision_mask == p_mask) {
		return;
	}
	Box3DObjectImpl3D::set_collision_mask(p_mask);
	_update_shape_filters();
}

void Box3DShapedObjectImpl3D::_update_shape_filters() {
	if (!has_body_id()) {
		return;
	}
	_before_contact_change();
	b3Body_SetShapeFilter(body_id, godot_to_b3_filter(collision_layer, _shape_collision_mask()));
}

void Box3DShapedObjectImpl3D::set_shape(int32_t p_index, Box3DShapeImpl3D* p_shape) {
	ERR_FAIL_INDEX(p_index, (int32_t)shapes.size());
	Box3DShapeInstance3D& instance = shapes[p_index];
	Box3DShapeImpl3D* old_shape = instance.get_shape();
	if (old_shape == p_shape) {
		return;
	}
	if (!instance.is_disabled()) {
		_before_contact_change(false, &instance);
	}
	if ((old_shape != nullptr && uses_mesh(old_shape->get_type())) || uses_mesh(p_shape->get_type())) {
		_destroy_shape_instance(instance);
	}
	if (old_shape != nullptr) {
		old_shape->remove_owner(this);
	}
	p_shape->add_owner(this);
	instance.set_shape(p_shape);
	if (has_body_id() && !instance.is_disabled()) {
		_sync_shape_instance(instance);
	}
	_finish_shape_mutation(!instance.is_disabled());
}

void Box3DShapedObjectImpl3D::clear_shapes() {
	if (shapes.is_empty()) {
		return;
	}
	_before_contact_change();
	bool live_change = false;
	for (int32_t i = (int32_t)shapes.size() - 1; i >= 0; i--) {
		Box3DShapeInstance3D& instance = shapes[i];
		live_change |= !instance.is_disabled();
		_destroy_shape_instance(instance);
		if (Box3DShapeImpl3D* shape = instance.get_shape()) {
			shape->remove_owner(this);
		}
	}
	shapes.clear();
	_finish_shape_mutation(live_change);
}

void Box3DShapedObjectImpl3D::shape_data_will_change(const Box3DShapeImpl3D* p_shape, bool p_single_slot) {
	bool captured = false;
	for (auto& instance : shapes) {
		if (instance.get_shape() == p_shape && !instance.is_disabled()) {
			if (!captured) {
				_before_contact_change(false, p_single_slot ? &instance : nullptr);
				captured = true;
			}
			if (uses_mesh(p_shape->get_type())) {
				_destroy_shape_instance(instance);
			}
		}
	}
}

void Box3DShapedObjectImpl3D::shape_data_changed(const Box3DShapeImpl3D* p_shape) {
	bool live_change = false;
	for (auto& instance : shapes) {
		if (instance.get_shape() != p_shape || instance.is_disabled()) {
			continue;
		}
		if (has_body_id()) {
			_sync_shape_instance(instance);
		}
		live_change = true;
	}
	_finish_shape_mutation(live_change);
}

void Box3DShapedObjectImpl3D::shape_backfaces_changed(const Box3DShapeImpl3D* p_shape, bool p_enabled) {
	if (space == nullptr) {
		return;
	}
	// A shared resource may occupy multiple slots, including disabled or empty ones.
	for (const auto& instance : shapes) {
		if (instance.get_shape() == p_shape && instance.has_shape_id()) {
			if (p_enabled) {
				space->register_backface_fixture();
			} else {
				space->unregister_backface_fixture();
			}
		}
	}
}

Box3DShapeImpl3D* Box3DShapedObjectImpl3D::get_shape(int32_t p_index) const {
	ERR_FAIL_INDEX_V(p_index, (int32_t)shapes.size(), nullptr);
	return shapes[p_index].get_shape();
}

Transform3D Box3DShapedObjectImpl3D::get_shape_transform(int32_t p_index) const {
	ERR_FAIL_INDEX_V(p_index, (int32_t)shapes.size(), Transform3D());
	return shapes[p_index].get_transform();
}

b3ShapeId Box3DShapedObjectImpl3D::get_shape_id(int32_t p_index) const {
	ERR_FAIL_INDEX_V(p_index, (int32_t)shapes.size(), b3_nullShapeId);
	return shapes[p_index].get_shape_id();
}

int32_t Box3DShapedObjectImpl3D::find_shape_index(b3ShapeId p_shape_id) const {
	// LocalVector can relocate its elements, so resolve the stable Box3D ID rather than
	// storing shape-instance pointers as user data.
	if (shape_slots) {
		const uint64_t* order = shape_slots->order.getptr(b3StoreShapeId(p_shape_id));
		if (!order) {
			return -1;
		}
		// Dense compounds (including front removals) resolve directly. Interior
		// removals leave gaps in the ordered keys, not thousands of stale indices.
		const uint64_t guess = *order - shapes[0].get_attachment_order();
		if (guess < shapes.size() && shapes[(uint32_t)guess].get_attachment_order() == *order) {
			return (int32_t)guess;
		}
		uint32_t lo = 0, hi = shapes.size();
		while (lo < hi) {
			const uint32_t mid = lo + (hi - lo) / 2;
			if (shapes[mid].get_attachment_order() < *order) {
				lo = mid + 1;
			} else {
				hi = mid;
			}
		}
		return lo < shapes.size() && shapes[lo].get_attachment_order() == *order ? (int32_t)lo : -1;
	}
	for (uint32_t i = 0; i < shapes.size(); i++) {
		if (shapes[i].has_shape_id() && B3_ID_EQUALS(shapes[i].get_shape_id(), p_shape_id)) {
			return (int32_t)i;
		}
	}
	return -1;
}

bool Box3DShapedObjectImpl3D::has_shape_id(int32_t p_index) const {
	ERR_FAIL_INDEX_V(p_index, (int32_t)shapes.size(), false);
	return shapes[p_index].has_shape_id();
}

int32_t Box3DShapedObjectImpl3D::get_input_face_index(int32_t p_slot, int32_t p_triangle) const {
	if (p_triangle < 0 || p_slot < 0 || p_slot >= get_shape_count() ||
			shapes[p_slot].get_shape()->get_type() != PhysicsServer3D::SHAPE_CONCAVE_POLYGON) {
		return -1;
	}
	const Box3DShapeInstance3D& instance = shapes[p_slot];
	if (instance.get_owned_mesh() != nullptr) {
		return instance.get_owned_mesh_input_face(p_triangle);
	}
	return static_cast<Box3DConcavePolygonShapeImpl3D*>(instance.get_shape())->get_input_face_index(p_triangle);
}

void Box3DShapedObjectImpl3D::set_shape_transform(int32_t p_index, const Transform3D& p_transform) {
	ERR_FAIL_INDEX(p_index, (int32_t)shapes.size());
	Box3DShapeInstance3D& instance = shapes[p_index];
	if (instance.get_transform() == p_transform) {
		return; // Preserve live contacts and sensor overlaps for an unchanged attachment.
	}
	const Transform3D previous = instance.get_transform();
	instance.set_transform(p_transform);
	if (instance.is_disabled()) {
		return;
	}
	const PhysicsServer3D::ShapeType type = instance.get_shape()->get_type();
	if (instance.has_shape_id() && previous.origin == p_transform.origin) {
		// Keep the authored basis for a later replacement or resize. Only the
		// center and the unordered pair of capsule ends define the live shape.
		bool unchanged = type == PhysicsServer3D::SHAPE_SPHERE;
		if (type == PhysicsServer3D::SHAPE_CAPSULE) {
			const Vector3 axis = p_transform.basis.get_column(1);
			const auto* capsule = static_cast<Box3DCapsuleShapeImpl3D*>(instance.get_shape());
			unchanged = axis == previous.basis.get_column(1) || -axis == previous.basis.get_column(1) ||
					capsule->get_height() <= 2 * capsule->get_radius();
		}
		if (unchanged) {
			box3d_warn_if_scaled(p_transform.basis);
			return;
		}
	}
	_before_contact_change(false, &instance);
	if (uses_mesh(type)) {
		_destroy_shape_instance(instance);
	}
	_sync_shape_instance(instance);
	_finish_shape_mutation(true);
}

bool Box3DShapedObjectImpl3D::is_shape_disabled(int32_t p_index) const {
	ERR_FAIL_INDEX_V(p_index, (int32_t)shapes.size(), false);
	return shapes[p_index].is_disabled();
}

void Box3DShapedObjectImpl3D::set_shape_disabled(int32_t p_index, bool p_disabled) {
	ERR_FAIL_INDEX(p_index, (int32_t)shapes.size());
	Box3DShapeInstance3D& instance = shapes[p_index];
	if (instance.is_disabled() == p_disabled) {
		return;
	}
	_before_contact_change(false, &instance);
	instance.set_disabled(p_disabled);
	if (p_disabled) {
		_destroy_shape_instance(instance);
	} else if (has_body_id()) {
		_sync_shape_instance(instance);
	}
	_finish_shape_mutation(true);
}

void Box3DShapedObjectImpl3D::set_space(Box3DSpace3D* p_space) {
	if (space == p_space) {
		return;
	}
	if (space != nullptr) {
		cached_transform = get_transform();
		_destroy_body_id();
	}

	Box3DObjectImpl3D::set_space(p_space);

	if (space != nullptr) {
		body_id = _create_body_id(space->get_world_id());
		rebuild_shapes();
	}
}

void Box3DShapedObjectImpl3D::rebuild_shapes() {
	if (!has_body_id()) {
		return;
	}
	for (auto& instance : shapes) {
		if (!instance.is_disabled() && !instance.has_shape_id()) {
			_sync_shape_instance(instance);
		}
	}
	// Attachment still needs the complete mass, including explicit overrides.
	_apply_shape_mass();
}

void Box3DShapedObjectImpl3D::_finish_shape_mutation(bool p_live_change) {
	if (shape_slots && shapes.size() < INDEXED_SHAPE_COUNT) {
		// Removing only disabled slots can discard the index while an earlier
		// edit is still pending. Transfer its work before the link disappears.
		if (!p_live_change && shape_slots->pending_extents.in_list()) {
			space->queue_kinematic_extents(body_id);
		}
		shape_slots.reset();
	}
	if (!p_live_change || !has_body_id()) {
		return;
	}
	// A kinematic (including an area) always has zero mass and local center.
	// Queries already see its updated fixtures; only the solver needs extents.
	if (b3Body_GetType(body_id) == b3_kinematicBody) {
		if (shape_slots) {
			space->queue_compound_extents(shape_slots->pending_extents);
		} else {
			space->queue_kinematic_extents(body_id);
		}
	} else {
		_apply_shape_mass();
	}
	_on_geometry_change();
}

void Box3DShapedObjectImpl3D::_apply_shape_mass() {
	// Rigid bodies need the final center and inertia even for same-tick impulses.
	b3Body_ApplyMassFromShapes(body_id);
	_apply_mass_overrides();
}

void Box3DShapedObjectImpl3D::_destroy_body_id() {
	if (!has_body_id()) {
		return;
	}
	// Unlink adapter state while every native ID is still valid. Let Box3D
	// drain the contact list once instead of scanning it for every fixture.
	for (const auto& instance : shapes) {
		if (instance.has_shape_id()) {
			_unlink_shape_instance(instance);
		}
	}
	shape_slots.reset();
	b3DestroyBody(body_id);
	body_id = b3_nullBodyId;
	for (auto& instance : shapes) {
		instance.set_shape_id(b3_nullShapeId);
		release_owned_mesh(instance);
	}
}

void Box3DShapedObjectImpl3D::_sync_shape_instance(Box3DShapeInstance3D& p_instance) {
	if (!has_body_id()) {
		return;
	}
	const b3ShapeId shape_id = sync_box3d_shape(body_id, p_instance, collision_layer, _shape_collision_mask(),
			_is_sensor_body(), _sensor_events_enabled(), _hit_events_enabled(), _get_shape_friction(), _get_shape_restitution());
	if (p_instance.has_shape_id()) {
		if (B3_IS_NULL(shape_id)) {
			// An empty hull or a query-only replacement really removed the fixture.
			_destroy_shape_instance(p_instance);
		}
		return; // In-place updates retain the existing slot mapping.
	}
	p_instance.set_shape_id(shape_id);
	if (B3_IS_NON_NULL(shape_id)) {
		if (_sensor_visitor_only()) {
			b3Shape_SetSensorVisitorOnly(shape_id, true);
		}
		if (p_instance.get_shape()->is_backface_collision_enabled()) {
			space->register_backface_fixture();
		}
		if (shape_slots) {
			shape_slots->order.insert(b3StoreShapeId(shape_id), p_instance.get_attachment_order());
		} else if (shapes.size() >= INDEXED_SHAPE_COUNT) {
			shape_slots = std::make_unique<ShapeSlots>(&body_id);
			for (const auto& instance : shapes) {
				if (instance.has_shape_id()) {
					shape_slots->order.insert(b3StoreShapeId(instance.get_shape_id()), instance.get_attachment_order());
				}
			}
		}
	}
}

void Box3DShapedObjectImpl3D::_unlink_shape_instance(const Box3DShapeInstance3D& p_instance) {
	if (space != nullptr) {
		space->remove_shape_overlaps(p_instance.get_shape_id());
		if (p_instance.get_shape()->is_backface_collision_enabled()) {
			space->unregister_backface_fixture();
		}
	}
}

void Box3DShapedObjectImpl3D::_destroy_shape_instance(Box3DShapeInstance3D& p_instance) {
	if (p_instance.has_shape_id()) {
		_unlink_shape_instance(p_instance);
		if (shape_slots) {
			shape_slots->order.erase(b3StoreShapeId(p_instance.get_shape_id()));
		}
		b3DestroyShape(p_instance.get_shape_id(), false);
		p_instance.set_shape_id(b3_nullShapeId);
	}
	release_owned_mesh(p_instance);
}
