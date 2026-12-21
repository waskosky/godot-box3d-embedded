#include "box3d_space_3d.hpp"

#include "../misc/box3d_globals.hpp"
#include "../misc/box3d_material.hpp"
#include "../misc/type_conversions.hpp"
#include "../objects/box3d_area_impl_3d.hpp"
#include "../objects/box3d_body_impl_3d.hpp"
#include "../objects/box3d_physics_direct_body_state_3d.hpp"
#include "../objects/box3d_shaped_object_impl_3d.hpp"
#include "../servers/box3d_physics_server_3d.hpp"
#include "box3d_physics_direct_space_state_3d.hpp"

#include <box3d/box3d.h>

#include <algorithm>
#include <limits>

namespace {
// Match Godot's priority order, including a deterministic tie-break.
struct AreaPriorityComparator {
	bool operator()(Box3DAreaImpl3D* p_a, Box3DAreaImpl3D* p_b) const {
		if (p_a->get_priority() != p_b->get_priority()) {
			return p_a->get_priority() > p_b->get_priority();
		}
		return p_a->get_rid().get_id() > p_b->get_rid().get_id();
	}
};

const Box3DShapedObjectImpl3D* get_sensor_visitor(const RID& p_rid, bool p_is_area) {
	auto* server = Box3DPhysicsServer3D::get_singleton();
	return p_is_area ? static_cast<Box3DShapedObjectImpl3D*>(server->get_area(p_rid)) : server->get_body(p_rid);
}

bool filter_sensor_pair(b3ShapeId p_sensor, b3ShapeId p_visitor, void*) {
	// Native sensor queries pass the sensor first, including area/area pairs.
	// Body/body filtering keeps its symmetric Godot OR rule. Sensors need the
	// observing area's directed mask and the visitor area's monitorable flag.
	const auto* area = dynamic_cast<Box3DAreaImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(b3Shape_GetBody(p_sensor))));
	const auto* other = static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(b3Shape_GetBody(p_visitor)));
	return area != nullptr && area->can_detect(other);
}

b3SurfaceVelocity surface_velocity(b3BodyId p_body, void*) {
	const auto* body = dynamic_cast<Box3DBodyImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(p_body)));
	if (body == nullptr || !body->has_surface_velocity()) {
		return {};
	}
	// Native solver workers read adapter values only; no Godot/script calls.
	return {godot_to_b3(body->get_surface_linear_velocity()), godot_to_b3(body->get_surface_angular_velocity())};
}
} // namespace

Box3DSpace3D::Box3DSpace3D() {
	b3WorldDef def = b3DefaultWorldDef();
	def.frictionCallback = box3d_mix_friction;
	def.restitutionCallback = box3d_mix_restitution;
	// b3World_Step drives and joins the native task phases before returning.
	// Keep the built-in scheduler (serial at one worker); neither the Godot
	// worker-main host nor the GDExtension supplies task callbacks.
	def.workerCount = box3d_worker_count();
	world_id = b3CreateWorld(&def);
	b3World_SetCustomFilterCallback(world_id, filter_sensor_pair, nullptr);

	direct_state = memnew(Box3DPhysicsDirectSpaceState3D);
	direct_state->set_space(this);
}

Box3DSpace3D::~Box3DSpace3D() {
	// RIDs may outlive their space. Detach fixtures/joints before destroying its world.
	for (Box3DBodyImpl3D* body : bodies) {
		body->set_space(nullptr);
	}
	for (Box3DAreaImpl3D* area : areas) {
		area->set_space(nullptr);
	}
	if (direct_state != nullptr) {
		memdelete(direct_state);
		direct_state = nullptr;
	}
	if (B3_IS_NON_NULL(world_id)) {
		b3DestroyWorld(world_id);
		world_id = b3_nullWorldId;
	}
}

b3BodyId Box3DSpace3D::get_world_anchor_body() {
	if (B3_IS_NULL(world_anchor_body)) {
		b3BodyDef def = b3DefaultBodyDef();
		def.type = b3_staticBody;
		world_anchor_body = b3CreateBody(world_id, &def);
	}
	return world_anchor_body;
}

double Box3DSpace3D::get_param(PhysicsServer3D::SpaceParameter p_param) const {
	switch (p_param) {
		case PhysicsServer3D::SPACE_PARAM_CONTACT_RECYCLE_RADIUS:
			return b3World_GetContactRecycleDistance(world_id);
		case PhysicsServer3D::SPACE_PARAM_CONTACT_MAX_SEPARATION:
			return 0.0;
		case PhysicsServer3D::SPACE_PARAM_CONTACT_MAX_ALLOWED_PENETRATION:
			return 0.0;
		case PhysicsServer3D::SPACE_PARAM_CONTACT_DEFAULT_BIAS:
			return 0.0;
		case PhysicsServer3D::SPACE_PARAM_BODY_LINEAR_VELOCITY_SLEEP_THRESHOLD:
			return 0.05;
		case PhysicsServer3D::SPACE_PARAM_BODY_ANGULAR_VELOCITY_SLEEP_THRESHOLD:
			return 0.05;
		case PhysicsServer3D::SPACE_PARAM_BODY_TIME_TO_SLEEP:
			return 0.5;
		case PhysicsServer3D::SPACE_PARAM_SOLVER_ITERATIONS:
			return SUB_STEP_COUNT;
		default:
			return 0.0;
	}
}

void Box3DSpace3D::set_param(PhysicsServer3D::SpaceParameter p_param, double p_value) {
	switch (p_param) {
		case PhysicsServer3D::SPACE_PARAM_CONTACT_RECYCLE_RADIUS:
			b3World_SetContactRecycleDistance(world_id, (float)p_value);
			break;
		default:
			// No direct Box3D equivalent for the remaining space parameters.
			break;
	}
}

void Box3DSpace3D::set_default_area(Box3DAreaImpl3D* p_area) {
	default_area = p_area;
}

Vector3 Box3DSpace3D::get_uniform_gravity() const {
	if (default_area == nullptr) {
		return b3_to_godot(b3World_GetGravity(world_id));
	}
	return default_area->is_point_gravity() ? Vector3() : default_area->compute_gravity(Vector3());
}

void Box3DSpace3D::register_body(Box3DBodyImpl3D* p_body) {
	bodies.insert(p_body);
	update_surface_velocity(p_body);
	update_constant_load(p_body);
	p_body->mark_environment_dirty();
	update_contact_reporting(p_body);
	update_body_callbacks(p_body);
}

void Box3DSpace3D::queue_pre_step(Box3DBodyImpl3D* p_body) {
	p_body->pre_step_index = pre_step_bodies.size();
	pre_step_bodies.push_back(p_body);
}

void Box3DSpace3D::update_constant_load(Box3DBodyImpl3D* p_body) {
	if (p_body->get_space() == this && p_body->_has_constant_load()) {
		constant_load_bodies.insert(p_body);
	} else {
		constant_load_bodies.erase(p_body);
	}
}

void Box3DSpace3D::remove_pre_step(Box3DBodyImpl3D* p_body) {
	const uint32_t index = p_body->pre_step_index;
	pre_step_bodies[pre_step_bodies.size() - 1]->pre_step_index = index;
	pre_step_bodies.remove_at_unordered(index);
	p_body->pre_step_index = UINT32_MAX;
}

void Box3DSpace3D::update_body_callbacks(Box3DBodyImpl3D* p_body) {
	const RID rid = p_body->get_rid();
	if (!p_body->get_force_integration_callback().is_null() || !p_body->get_state_sync_callback().is_null()) {
		bodies_with_callbacks.insert(rid);
	} else {
		bodies_with_callbacks.erase(rid);
		p_body->pending_callback_link.remove_from_list();
	}
}

void Box3DSpace3D::update_contact_reporting(Box3DBodyImpl3D* p_body) {
	if (p_body->get_max_contacts_reported() > 0) {
		contact_reporters.insert(p_body);
		p_body->invalidate_contacts();
	} else {
		contact_reporters.erase(p_body);
		if (p_body->contact_step_index != UINT32_MAX) {
			remove_contact_refresh(p_body);
		}
	}
}

void Box3DSpace3D::queue_contact_refresh(Box3DBodyImpl3D* p_body) {
	if (p_body->contact_step_index == UINT32_MAX) {
		p_body->contact_step_index = contact_step_bodies.size();
		contact_step_bodies.push_back(p_body);
	}
}

void Box3DSpace3D::remove_contact_refresh(Box3DBodyImpl3D* p_body) {
	const uint32_t index = p_body->contact_step_index;
	contact_step_bodies[contact_step_bodies.size() - 1]->contact_step_index = index;
	contact_step_bodies.remove_at_unordered(index);
	p_body->contact_step_index = UINT32_MAX;
}

void Box3DSpace3D::invalidate_body_contact_reports(Box3DBodyImpl3D* p_body, bool p_wake_neighbors, const Box3DShapeInstance3D* p_slot) {
	const bool refresh = !contact_reporters.is_empty() && refreshed_contact_revision == contact_report_revision;
	if (!refresh && !p_wake_neighbors) {
		return; // No reporters, or a full refresh is already pending.
	}
	if (refresh && p_body->get_max_contacts_reported() > 0 && contact_reporters.has(p_body)) {
		p_body->invalidate_contacts();
	}
	if (p_slot != nullptr && !p_slot->has_shape_id()) {
		return; // Appending or enabling a static slot has no old neighbors.
	}
	const b3BodyId body = p_body->get_body_id();
	// Between steps, edits can only remove old pairs. After a full pass on
	// this body all its reporters are queued. A request to wake still matters.
	if (!p_wake_neighbors && B3_ID_EQUALS(invalidated_support, body)) {
		return;
	}
	const int capacity = b3Body_GetContactCapacity(body);
	if (capacity <= 0) {
		return;
	}
	// A compound slot scan skips unrelated pairs without materializing their
	// reports. Budget more cheap edge visits per reporter, but keep the
	// global fallback for sparse reporting and edits of the entire support.
	const uint32_t edges_per_report = p_slot != nullptr && p_body->get_shape_count() > 1 ? 64 : 1;
	if (!p_wake_neighbors && (uint32_t)capacity / edges_per_report > contact_reporters.size()) {
		invalidate_contact_reports();
		return;
	}

	// Capture old neighbors before a pose, filter or fixture change can break the pair.
	// Native move events cover newly touching, woken rigid endpoints.
	neighbor_contact_pairs.resize(capacity);
	// Both queries use body capacity. Repeated slot edits can reuse the
	// native fixture index, but they do not cover all neighbors.
	const int count = p_slot != nullptr ?
			b3Shape_GetContactData(p_slot->get_shape_id(), neighbor_contact_pairs.ptr(), capacity) :
			b3Body_GetContactData(body, neighbor_contact_pairs.ptr(), capacity);
	if (refresh && p_slot == nullptr) {
		invalidated_support = body;
	}
	for (int i = 0; i < count; ++i) {
		const b3ContactData& pair = neighbor_contact_pairs[i];
		const b3BodyId a = b3Shape_GetBody(pair.shapeIdA);
		const b3BodyId other = B3_ID_EQUALS(body, a) ? b3Shape_GetBody(pair.shapeIdB) : a;
		// Moving a support or changing its surface velocity affects sleepers even without reports.
		if (p_wake_neighbors) {
			b3Body_SetAwake(other, true);
		}
		if (!refresh) {
			continue;
		}
		auto* neighbor = dynamic_cast<Box3DBodyImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(other)));
		if (neighbor != nullptr && neighbor->get_max_contacts_reported() > 0) {
			neighbor->invalidate_contacts();
		}
	}
}

void Box3DSpace3D::invalidate_joint_contact_reports(Box3DBodyImpl3D* p_a, Box3DBodyImpl3D* p_b) {
	// A collision exclusion changes only this pair. A joint can be torn down
	// after its dying endpoint has unregistered; never requeue that endpoint.
	if (contact_reporters.has(p_a)) {
		p_a->invalidate_contacts();
	}
	if (p_b != nullptr && contact_reporters.has(p_b)) {
		p_b->invalidate_contacts();
	}
}

void Box3DSpace3D::update_surface_velocity(Box3DBodyImpl3D* p_body) {
	const bool was_enabled = !surface_velocity_bodies.is_empty();
	if (p_body->get_space() == this && p_body->has_surface_velocity()) {
		surface_velocity_bodies.insert(p_body);
	} else {
		surface_velocity_bodies.erase(p_body);
	}
	const bool enabled = !surface_velocity_bodies.is_empty();
	if (enabled != was_enabled) {
		b3World_SetSurfaceVelocityCallback(world_id, enabled ? surface_velocity : nullptr, nullptr);
	}
}

void Box3DSpace3D::unregister_body(Box3DBodyImpl3D* p_body) {
	if (!bodies.erase(p_body)) {
		return;
	}
	contact_reporters.erase(p_body);
	// Refresh surviving neighbors, but never requeue the departing owner.
	if (p_body->has_body_id()) {
		invalidate_body_contact_reports(p_body);
	}
	if (p_body->contact_step_index != UINT32_MAX) {
		remove_contact_refresh(p_body);
	}
	constant_load_bodies.erase(p_body);
	if (surface_velocity_bodies.erase(p_body) && surface_velocity_bodies.is_empty()) {
		b3World_SetSurfaceVelocityCallback(world_id, nullptr, nullptr);
	}
	bodies_with_callbacks.erase(p_body->get_rid());
	p_body->pending_callback_link.remove_from_list();
	_remove_object_from_overlaps(p_body);
	body_override_areas.erase(p_body);
	area_gravity_bodies.erase(p_body);
}

int32_t Box3DSpace3D::get_active_body_count() const {
	if (bodies.is_empty()) {
		return 0;
	}
	int32_t count = b3World_GetAwakeBodyCount(world_id);
	if (count == 0) {
		return 0;
	}
	// Areas are represented by native kinematic bodies. The default area is
	// created separately from the registered sensors; neither is a Godot body.
	if (default_area != nullptr && b3Body_IsAwake(default_area->get_body_id())) {
		--count;
	}
	for (const Box3DAreaImpl3D* area : areas) {
		if (area != default_area && b3Body_IsAwake(area->get_body_id())) {
			--count;
		}
	}
	return count;
}

void Box3DSpace3D::register_area(Box3DAreaImpl3D* p_area) {
	areas.insert(p_area);
}

void Box3DSpace3D::unregister_area(Box3DAreaImpl3D* p_area) {
	if (!areas.erase(p_area)) {
		return;
	}

	_remove_object_from_overlaps(p_area);
	pending_monitor_replays.erase(p_area->get_rid());
	p_area->clear_overlaps();
}

void Box3DSpace3D::update_area_overrides(Box3DAreaImpl3D* p_area, bool p_membership_or_priority_changed) {
	// The default area supplies world parameters; it isn't a registered sensor.
	if (!areas.has(p_area)) {
		return;
	}
	const bool enabled = p_area->has_space_override();
	for (const KeyValue<RID, int32_t>& overlap : p_area->get_overlaps()) {
		auto* body = Box3DPhysicsServer3D::get_singleton()->get_body(overlap.key);
		if (p_membership_or_priority_changed) {
			_set_body_override(body, p_area, enabled);
		} else if (body != nullptr) {
			body->mark_environment_dirty();
		}
	}
}

void Box3DSpace3D::queue_area_monitoring(Box3DAreaImpl3D* p_area, bool p_other_is_area) {
	if (p_area->get_overlaps().is_empty()) {
		return; // All future pairs will already have a native begin event.
	}
	// Overrides and rapid rearming can retain pairs from an old subscription.
	// The current mask and poses can still change before the next sensor pass.
	MonitorReplay& pending = pending_monitor_replays[p_area->get_rid()];
	if (p_other_is_area) {
		pending.areas = true;
	} else {
		pending.bodies = true;
	}
}

void Box3DSpace3D::_replay_area_monitoring(Box3DAreaImpl3D* p_area, MonitorReplay p_initial) {
	for (int32_t i = 0; i < p_area->get_shape_count(); ++i) {
		if (!p_area->has_shape_id(i)) {
			continue;
		}
		const b3ShapeId shape = p_area->get_shape_id(i);
		for (const auto* link = static_cast<SensorLink*>(b3Shape_GetUserData(shape)); link != nullptr; link = link->next) {
			if (link->key->sensor != b3StoreShapeId(shape)) {
				continue; // This area may also be a visitor to a different sensor.
			}
			SensorPair& pair = sensor_pairs[*link->key];
			if (p_initial.includes(pair.other_is_area)) {
				// A retained RID may have acquired a different owner since contact.
				// Snapshot it for this subscription's enter AND matching exit.
				const auto* other = get_sensor_visitor(pair.other, pair.other_is_area);
				if (other == nullptr || other->get_space() != this) {
					continue;
				}
				pair.other_instance_id = other->get_instance_id();
				_queue_area_event(*p_area, pair, PhysicsServer3D::AREA_BODY_ADDED);
			}
		}
	}
}

void Box3DSpace3D::_set_body_override(Box3DBodyImpl3D* p_body, Box3DAreaImpl3D* p_area, bool p_enabled) {
	if (p_body == nullptr) {
		return;
	}
	if (p_enabled) {
		auto& list = body_override_areas[p_body];
		p_body->mark_environment_dirty();
		// Only this area's priority may have changed. Removing its old entry
		// leaves the other fields in priority and RID order.
		list.erase(p_area);
		if (list.is_empty()) {
			list.push_back(p_area);
		} else {
			auto* first = list.ptr();
			auto* slot = std::lower_bound(first, first + list.size(), p_area, AreaPriorityComparator{});
			list.insert(static_cast<uint32_t>(slot - first), p_area);
		}
	} else if (auto* list = body_override_areas.getptr(p_body)) {
		p_body->mark_environment_dirty();
		list->erase(p_area);
		if (list->is_empty()) {
			body_override_areas.erase(p_body);
		}
	}
}

void Box3DSpace3D::_remove_object_from_overlaps(Box3DShapedObjectImpl3D* p_object) {
	for (int32_t i = 0; i < p_object->get_shape_count(); ++i) {
		if (p_object->has_shape_id(i)) {
			remove_shape_overlaps(p_object->get_shape_id(i));
		}
	}
}

void Box3DSpace3D::_link_sensor_shape(b3ShapeId p_shape, SensorLink& p_link, const SensorPairKey& p_key) {
	p_link.key = &p_key;
	p_link.next = static_cast<SensorLink*>(b3Shape_GetUserData(p_shape));
	if (p_link.next != nullptr) {
		p_link.next->prev = &p_link;
	}
	b3Shape_SetUserData(p_shape, &p_link);
}

void Box3DSpace3D::_unlink_sensor_shape(b3ShapeId p_shape, SensorLink& p_link) {
	if (p_link.prev != nullptr) {
		p_link.prev->next = p_link.next;
	} else if (b3Shape_IsValid(p_shape)) {
		b3Shape_SetUserData(p_shape, p_link.next);
	}
	if (p_link.next != nullptr) {
		p_link.next->prev = p_link.prev;
	}
}

void Box3DSpace3D::_remove_sensor_pair(SensorPairKey p_key) {
	SensorPair* pair = sensor_pairs.getptr(p_key);
	if (pair == nullptr) {
		return;
	}
	Box3DAreaImpl3D* area = Box3DPhysicsServer3D::get_singleton()->get_area(pair->area);
	if (area != nullptr) {
		if (area->remove_overlap(pair->other) && !pair->other_is_area && area->has_space_override()) {
			_set_body_override(Box3DPhysicsServer3D::get_singleton()->get_body(pair->other), area, false);
		}
		_queue_area_event(*area, *pair, PhysicsServer3D::AREA_BODY_REMOVED);
	}
	_unlink_sensor_shape(b3LoadShapeId(p_key.sensor), pair->sensor_link);
	_unlink_sensor_shape(b3LoadShapeId(p_key.visitor), pair->visitor_link);
	sensor_pairs.erase(p_key);
}

void Box3DSpace3D::remove_shape_overlaps(b3ShapeId p_shape_id) {
	while (const auto* head = static_cast<const SensorLink*>(b3Shape_GetUserData(p_shape_id))) {
		_remove_sensor_pair(*head->key);
	}
}

void Box3DSpace3D::refresh_shape_indices(Box3DShapedObjectImpl3D* p_object, int32_t p_first) {
	if (sensor_pairs.is_empty()) {
		return;
	}
	// Only attachments after the removed slot can have shifted.
	for (int32_t i = p_first; i < p_object->get_shape_count(); ++i) {
		if (!p_object->has_shape_id(i)) {
			continue;
		}
		const b3ShapeId shape = p_object->get_shape_id(i);
		for (const auto* link = static_cast<SensorLink*>(b3Shape_GetUserData(shape)); link != nullptr; link = link->next) {
			SensorPair& pair = sensor_pairs[*link->key];
			int32_t& index = pair.area == p_object->get_rid() ? pair.area_shape : pair.other_shape;
			if (index == i) {
				continue;
			}
			Box3DAreaImpl3D* area = Box3DPhysicsServer3D::get_singleton()->get_area(pair.area);
			SensorPair previous = pair;
			index = i;
			if (area != nullptr) {
				// Add first so renumbering a retained pair does not emit a spurious
				// object-level exit; Godot keeps its own per-object pair count.
				_queue_area_event(*area, pair, PhysicsServer3D::AREA_BODY_ADDED);
				_queue_area_event(*area, previous, PhysicsServer3D::AREA_BODY_REMOVED);
			}
		}
	}
}

void Box3DSpace3D::set_hinge_motor_impulse(b3JointId p_joint, float p_impulse) {
	const uint64_t key = b3StoreJointId(p_joint);
	HingeMotorLimit* limit = hinge_motor_limits.getptr(key);
	if (limit != nullptr && limit->impulse == p_impulse) {
		return;
	}
	hinge_motor_limits[key].impulse = p_impulse;
	hinge_motor_limits_dirty = true;
}

void Box3DSpace3D::remove_hinge_motor_impulse(b3JointId p_joint) {
	hinge_motor_limits.erase(b3StoreJointId(p_joint));
}

void Box3DSpace3D::_update_hinge_motor_limits(float p_step) {
	if (p_step <= 0.0f || !Math::is_finite(p_step)) {
		return;
	}
	if (!hinge_motor_limits_dirty && hinge_motor_step == p_step) {
		return;
	}
	hinge_motor_step = p_step;
	hinge_motor_limits_dirty = false;
	const double inverse_step = 1.0 / (double)p_step;
	for (auto it = hinge_motor_limits.begin(); it != hinge_motor_limits.end();) {
		const auto current = it;
		++it;
		const b3JointId joint = b3LoadJointId(current->key);
		if (!b3Joint_IsValid(joint)) {
			hinge_motor_limits.remove(current);
			continue;
		}
		HingeMotorLimit& limit = current->value;
		// The substeps share one Godot-tick impulse budget, using the actual scaled step.
		const float torque = (float)MIN((double)limit.impulse * inverse_step, (double)std::numeric_limits<float>::max());
		if (torque != limit.applied_torque) {
			b3RevoluteJoint_SetMaxMotorTorque(joint, torque);
			limit.applied_torque = torque;
		}
	}
}

static void apply_kinematic_extents(b3BodyId p_body) {
	// Transfers destroy the old ID. A mode change can install explicit rigid
	// mass and inertia that a deferred extent calculation must never replace.
	if (b3Body_IsValid(p_body) && b3Body_GetType(p_body) == b3_kinematicBody) {
		b3Body_ApplyMassFromShapes(p_body);
	}
}

void Box3DSpace3D::queue_kinematic_extents(b3BodyId p_body) {
	// Small owners still share one allocation-free slot per space.
	if (!B3_ID_EQUALS(pending_kinematic_extents, p_body)) {
		if (B3_IS_NON_NULL(pending_kinematic_extents)) {
			apply_kinematic_extents(pending_kinematic_extents);
		}
		pending_kinematic_extents = p_body;
	}
}

void Box3DSpace3D::queue_compound_extents(SelfList<b3BodyId>& p_link) {
	// The existing shape index owns the link and unlinks it on detach.
	if (p_link.in_list()) {
		return;
	}
	if (B3_ID_EQUALS(pending_kinematic_extents, *p_link.self())) {
		pending_kinematic_extents = b3_nullBodyId;
	}
	pending_compound_extents.add_last(&p_link);
}

void Box3DSpace3D::_flush_kinematic_extents() {
	if (B3_IS_NON_NULL(pending_kinematic_extents)) {
		apply_kinematic_extents(pending_kinematic_extents);
		pending_kinematic_extents = b3_nullBodyId;
	}
	while (auto* link = pending_compound_extents.first()) {
		link->remove_from_list();
		apply_kinematic_extents(*link->self());
	}
}

void Box3DSpace3D::step(float p_step) {
	last_step = p_step;
	_flush_kinematic_extents();

	if (default_area != nullptr) {
		b3World_SetGravity(world_id, godot_to_b3(get_uniform_gravity()));
	}

	// Only now is the duration that will integrate the drag known. A submerged
	// wake must precede the other passes that select awake bodies.
	if (!pending_buoyancy.is_empty()) {
		if (p_step > 0.0f) {
			b3World_SetFluidTimeStep(world_id, p_step);
			for (const Buoyancy& load : pending_buoyancy) {
				// Detach, transfer and free invalidate the old native generation.
				if (b3Body_IsValid(load.body)) {
					b3Body_ApplyBuoyancyWithGravity(load.body, load.normal, load.point, load.density,
							load.current, load.linear_drag, load.angular_drag, load.gravity, load.wake);
				}
			}
		}
		pending_buoyancy.clear();
	}
	_apply_area_overrides();
	_apply_constant_loads();

	for (uint32_t i = 0; i < pre_step_bodies.size();) {
		Box3DBodyImpl3D* body = pre_step_bodies[i];
		if (body->pre_step()) {
			++i;
		} else {
			remove_pre_step(body); // The swapped-in body still needs its turn.
		}
	}

	_update_hinge_motor_limits(p_step);
	invalidated_support = b3_nullBodyId;
	b3World_Step(world_id, p_step, SUB_STEP_COUNT);

	_pull_hit_events();
	_pull_body_events();
	_pull_sensor_events();

	_refresh_contacts();
}

void Box3DSpace3D::_pull_hit_events() {
	++hit_step;
	const b3ContactEvents events = b3World_GetContactEvents(world_id);
	for (int i = 0; i < events.hitCount; ++i) {
		const b3ContactHitEvent& event = events.hitEvents[i];
		// Solid hits only. Copy before any Godot callback can remove either fixture.
		const auto body_for = [](b3ShapeId p_shape) {
			auto* object = static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(b3Shape_GetBody(p_shape)));
			return dynamic_cast<Box3DBodyImpl3D*>(object);
		};
		auto* a = body_for(event.shapeIdA);
		auto* b = body_for(event.shapeIdB);
		if (!a || !b) {
			continue;
		}
		const auto capture = [&](Box3DBodyImpl3D* self, Box3DBodyImpl3D* other, bool is_a) {
			auto* hit = self->hit.get();
			if (!hit || (hit->step == hit_step && hit->speed >= event.approachSpeed)) {
				return;
			}
			hit->step = hit_step;
			hit->speed = event.approachSpeed;
			hit->collider = other->get_rid();
			hit->position = b3_to_godot(event.point);
			hit->point_velocity = b3_to_godot(is_a ? event.pointVelocityA : event.pointVelocityB);
			hit->collider_point_velocity = b3_to_godot(is_a ? event.pointVelocityB : event.pointVelocityA);
			hit->normal = is_a ? -b3_to_godot(event.normal) : b3_to_godot(event.normal);
			hit->linear = b3_to_godot(is_a ? event.linearVelocityA : event.linearVelocityB);
			hit->angular = b3_to_godot(is_a ? event.angularVelocityA : event.angularVelocityB);
			hit->collider_linear = b3_to_godot(is_a ? event.linearVelocityB : event.linearVelocityA);
			hit->collider_angular = b3_to_godot(is_a ? event.angularVelocityB : event.angularVelocityA);
		};
		capture(a, b, true);
		capture(b, a, false);
	}
}

void Box3DSpace3D::_refresh_contacts() {
	if (refreshed_contact_revision != contact_report_revision) {
		// External geometry/filter/lifecycle changes can invalidate sleeping pairs.
		// Retain the conservative full pass, but only on an actual invalidation.
		for (Box3DBodyImpl3D* body : contact_reporters) {
			queue_contact_refresh(body);
		}
		refreshed_contact_revision = contact_report_revision;
	}
	for (uint32_t i = 0; i < contact_step_bodies.size();) {
		Box3DBodyImpl3D* body = contact_step_bodies[i];
		body->refresh_contacts(); // Copy transient manifolds, including final sleep.
		if (body->contact_snapshot_sleeping) {
			remove_contact_refresh(body);
		} else {
			// Static and kinematic reporters also need current moving-endpoint data.
			++i;
		}
	}
}

Box3DSpace3D::AreaOverrides Box3DSpace3D::compute_area_overrides(Box3DBodyImpl3D* p_body) const {
	return _compute_area_overrides(p_body, body_override_areas.getptr(p_body));
}

Box3DSpace3D::AreaOverrides Box3DSpace3D::_compute_area_overrides(Box3DBodyImpl3D* p_body, const LocalVector<Box3DAreaImpl3D*>* p_areas) const {
	AreaOverrides result;
	const uint32_t count = p_areas != nullptr ? p_areas->size() : 0;
	bool gravity_done = false;
	bool linear_done = false;
	bool angular_done = false;

	for (uint32_t i = 0; i < count; ++i) {
		Box3DAreaImpl3D* area = (*p_areas)[i];
		const PhysicsServer3D::AreaSpaceOverrideMode gravity_mode = area->get_gravity_mode();
		if (!gravity_done && gravity_mode != PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED) {
			const Vector3 gravity = area->compute_gravity(p_body->get_transform().origin);
			result.affects_gravity = true;
			switch (gravity_mode) {
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_COMBINE:
					result.gravity += gravity;
					result.position_dependent |= area->is_point_gravity();
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_COMBINE_REPLACE:
					result.gravity += gravity;
					result.position_dependent |= area->is_point_gravity();
					result.replaces_world_gravity = true;
					gravity_done = true;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_REPLACE:
					result.gravity = gravity;
					result.position_dependent = area->is_point_gravity();
					result.replaces_world_gravity = true;
					gravity_done = true;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_REPLACE_COMBINE:
					result.gravity = gravity;
					result.position_dependent = area->is_point_gravity();
					// Replace the accumulated contribution, not lower-priority
					// fields (including the default world's gravity).
					break;
				default:
					break;
			}
		}

		const PhysicsServer3D::AreaSpaceOverrideMode linear_mode = area->get_linear_damp_mode();
		if (!linear_done && linear_mode != PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED) {
			const real_t damp = area->get_linear_damp();
			switch (linear_mode) {
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_COMBINE:
					result.linear_damp += damp;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_COMBINE_REPLACE:
					result.linear_damp += damp;
					linear_done = true;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_REPLACE:
					result.linear_damp = damp;
					linear_done = true;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_REPLACE_COMBINE:
					result.linear_damp = damp;
					break;
				default:
					break;
			}
		}

		const PhysicsServer3D::AreaSpaceOverrideMode angular_mode = area->get_angular_damp_mode();
		if (!angular_done && angular_mode != PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED) {
			const real_t damp = area->get_angular_damp();
			switch (angular_mode) {
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_COMBINE:
					result.angular_damp += damp;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_COMBINE_REPLACE:
					result.angular_damp += damp;
					angular_done = true;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_REPLACE:
					result.angular_damp = damp;
					angular_done = true;
					break;
				case PhysicsServer3D::AREA_SPACE_OVERRIDE_REPLACE_COMBINE:
					result.angular_damp = damp;
					break;
				default:
					break;
			}
		}
	}

	if (!gravity_done && default_area != nullptr && default_area->is_point_gravity()) {
		result.gravity += default_area->compute_gravity(p_body->get_transform().origin);
		result.affects_gravity = true;
		result.position_dependent = true;
	}

	if (!linear_done && default_area != nullptr) {
		result.linear_damp += default_area->get_linear_damp();
	}
	if (!angular_done && default_area != nullptr) {
		result.angular_damp += default_area->get_angular_damp();
	}

	if (p_body->get_linear_damp_mode() == PhysicsServer3D::BODY_DAMP_MODE_REPLACE) {
		result.linear_damp = p_body->get_linear_damping();
	} else {
		result.linear_damp += p_body->get_linear_damping();
	}
	if (p_body->get_angular_damp_mode() == PhysicsServer3D::BODY_DAMP_MODE_REPLACE) {
		result.angular_damp = p_body->get_angular_damping();
	} else {
		result.angular_damp += p_body->get_angular_damping();
	}

	return result;
}

void Box3DSpace3D::_apply_constant_loads() {
	if (constant_load_bodies.is_empty()) {
		return;
	}
	// Pending one-shot work applies the combined load exactly once in pre_step.
	const auto apply = [](Box3DBodyImpl3D* body) {
		if (body->pre_step_index == UINT32_MAX) {
			body->_apply_forces();
		}
	};
	const uint32_t awake_count = b3World_GetAwakeBodyCount(world_id);
	if (constant_load_bodies.size() <= awake_count) {
		for (Box3DBodyImpl3D* body : constant_load_bodies) {
			apply(body);
		}
	} else {
		// Native membership includes API, contact and joint-island wakes. No
		// sleeper scan or adapter wake-event bookkeeping is needed.
		awake_body_ids.resize(awake_count);
		const int count = b3World_GetAwakeBodies(world_id, awake_body_ids.ptr(), awake_count);
		for (int i = 0; i < count; ++i) {
			auto* body = dynamic_cast<Box3DBodyImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(awake_body_ids[i])));
			if (body != nullptr && constant_load_bodies.has(body)) {
				apply(body);
			}
		}
	}
}

void Box3DSpace3D::_apply_area_overrides() {
	const float linear = default_area != nullptr ? default_area->get_linear_damp() : 0.0f;
	const float angular = default_area != nullptr ? default_area->get_angular_damp() : 0.0f;
	const bool point_gravity = default_area != nullptr && default_area->is_point_gravity();
	if (linear != last_default_linear_damp || angular != last_default_angular_damp || point_gravity != last_default_point_gravity) {
		last_default_linear_damp = linear;
		last_default_angular_damp = angular;
		last_default_point_gravity = point_gravity;
		for (Box3DBodyImpl3D* body : bodies) {
			body->mark_environment_dirty();
		}
	}
	for (auto* link = environment_bodies.first(); link != nullptr;) {
		auto* next = link->next();
		_apply_body_environment(link->self());
		link->remove_from_list();
		link = next;
	}
	if (area_gravity_bodies.is_empty()) {
		return;
	}
	const uint32_t awake_count = b3World_GetAwakeBodyCount(world_id);
	if (area_gravity_bodies.size() <= awake_count) {
		for (Box3DBodyImpl3D* body : area_gravity_bodies) {
			if (!body->is_sleeping()) {
				_apply_area_gravity(body);
			}
		}
	} else {
		// Sleeping field occupants cost no per-body pass. Native membership includes
		// API/impulse/joint wakes that occurred since the last move-event drain.
		awake_body_ids.resize(awake_count);
		const int count = b3World_GetAwakeBodies(world_id, awake_body_ids.ptr(), awake_count);
		for (int i = 0; i < count; ++i) {
			auto* body = dynamic_cast<Box3DBodyImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(awake_body_ids[i])));
			if (body != nullptr && area_gravity_bodies.has(body)) {
				_apply_area_gravity(body);
			}
		}
	}
}

void Box3DSpace3D::_apply_body_environment(Box3DBodyImpl3D* p_body) {
	area_gravity_bodies.erase(p_body);
	if (!p_body->has_body_id() || p_body->is_omitting_force_integration()) {
		return;
	}
	const auto* areas = body_override_areas.getptr(p_body);
	const AreaOverrides overrides = _compute_area_overrides(p_body, areas);
	const float world_scale = overrides.replaces_world_gravity ? 0.0f : (float)p_body->get_gravity_scale();
	p_body->apply_damping_and_gravity((float)overrides.linear_damp, (float)overrides.angular_damp, world_scale);
	const auto mode = p_body->get_mode();
	p_body->cached_area_gravity = overrides.gravity;
	p_body->area_gravity_position_dependent = overrides.position_dependent;
	if ((overrides.position_dependent || overrides.gravity != Vector3()) &&
			(mode == PhysicsServer3D::BODY_MODE_RIGID || mode == PhysicsServer3D::BODY_MODE_RIGID_LINEAR)) {
		area_gravity_bodies.insert(p_body);
	}
}

void Box3DSpace3D::_apply_area_gravity(Box3DBodyImpl3D* p_body) {
	const Vector3 gravity = p_body->area_gravity_position_dependent
			? compute_area_overrides(p_body).gravity : p_body->cached_area_gravity;
	// Force integration uses the same substeps as world gravity and never wakes
	// sleepers. Mass and gravity scale remain live, without cached force values.
	const Vector3 force = gravity * p_body->get_gravity_scale() * p_body->get_mass();
	b3Body_ApplyForceToCenter(p_body->get_body_id(), godot_to_b3(force), false);
}

void Box3DSpace3D::_pull_body_events() {
	// event.userData is set to the raw C++ object pointer at body creation time (see
	// Box3DBodyImpl3D::_create_body_id / Box3DAreaImpl3D::_create_body_id), but both
	// regular bodies AND area-backing kinematic bodies generate move events (areas move
	// too). The two are sibling classes under Box3DShapedObjectImpl3D, not related to
	// each other, so a blind static_cast<Box3DBodyImpl3D*> on an area's userData produces
	// a garbage pointer and crashes. dynamic_cast safely yields nullptr for area bodies.
	const b3BodyEvents events = b3World_GetBodyEvents(world_id);
	for (int i = 0; i < events.moveCount; i++) {
		const b3BodyMoveEvent& event = events.moveEvents[i];
		auto* body = dynamic_cast<Box3DBodyImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(event.userData));
		if (body == nullptr) {
			continue;
		}
		body->invalidate_contacts(); // Includes the final move/sleep event.
		if (!body->get_state_sync_callback().is_valid() && !body->get_force_integration_callback().is_valid()) {
			continue;
		}
		body->set_needs_state_sync(true);
		if (!body->pending_callback_link.in_list()) {
			pending_body_callbacks.add_last(&body->pending_callback_link);
		}
	}
}

void Box3DSpace3D::_pull_sensor_events() {
	const b3SensorEvents events = b3World_GetSensorEvents(world_id);

	for (int i = 0; i < events.beginCount; i++) {
		const b3SensorBeginTouchEvent& event = events.beginEvents[i];
		if (!b3Shape_IsValid(event.sensorShapeId) || !b3Shape_IsValid(event.visitorShapeId)) {
			continue;
		}
		const b3BodyId sensor_body_id = b3Shape_GetBody(event.sensorShapeId);
		const b3BodyId visitor_body_id = b3Shape_GetBody(event.visitorShapeId);
		auto* area = static_cast<Box3DAreaImpl3D*>(b3Body_GetUserData(sensor_body_id));
		auto* other = static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(visitor_body_id));
		if (area == nullptr || other == nullptr || other == area) {
			continue;
		}

		const SensorPairKey key{b3StoreShapeId(event.sensorShapeId), b3StoreShapeId(event.visitorShapeId)};
		if (sensor_pairs.has(key)) {
			continue;
		}
		SensorPair pair;
		pair.area = area->get_rid();
		pair.other = other->get_rid();
		pair.other_instance_id = other->get_instance_id();
		pair.area_shape = area->find_shape_index(event.sensorShapeId);
		pair.other_shape = other->find_shape_index(event.visitorShapeId);
		pair.other_is_area = dynamic_cast<Box3DAreaImpl3D*>(other) != nullptr;
		auto inserted = sensor_pairs.insert(key, pair);
		_link_sensor_shape(event.sensorShapeId, inserted->value.sensor_link, inserted->key);
		_link_sensor_shape(event.visitorShapeId, inserted->value.visitor_link, inserted->key);

		if (area->add_overlap(pair.other)) {
			if (!pair.other_is_area && area->has_space_override()) {
				_set_body_override(static_cast<Box3DBodyImpl3D*>(other), area, true);
			}
		}
		_queue_area_event(*area, inserted->value, PhysicsServer3D::AREA_BODY_ADDED);
	}

	for (int i = 0; i < events.endCount; i++) {
		const b3SensorEndTouchEvent& event = events.endEvents[i];
		const SensorPairKey key{b3StoreShapeId(event.sensorShapeId), b3StoreShapeId(event.visitorShapeId)};
		_remove_sensor_pair(key);
	}

	if (pending_monitor_replays.is_empty()) {
		return;
	}
	// Publish one initial set from the final pairs, not the old subscription's
	// deltas. Only queue descriptors here; scripts still run in flush_queries.
	for (KeyValue<RID, MonitorReplay>& entry : pending_monitor_replays) {
		auto* area = Box3DPhysicsServer3D::get_singleton()->get_area(entry.key);
		if (area != nullptr && area->get_space() == this) {
			const MonitorReplay initial = entry.value;
			entry.value = {};
			_replay_area_monitoring(area, initial);
		}
	}
	pending_monitor_replays.clear();
}

void Box3DSpace3D::_queue_area_event(
		const Box3DAreaImpl3D& p_area,
		SensorPair& p_pair,
		PhysicsServer3D::AreaBodyStatus p_status) {
	if (!pending_monitor_replays.is_empty()) {
		const MonitorReplay* pending = pending_monitor_replays.getptr(p_area.get_rid());
		if (pending != nullptr && pending->includes(p_pair.other_is_area)) {
			return;
		}
	}
	const Callable& callback =
			p_pair.other_is_area ? p_area.get_area_monitor_callback() : p_area.get_body_monitor_callback();
	if (!callback.is_valid()) {
		return;
	}

	if (p_status == PhysicsServer3D::AREA_BODY_ADDED) {
		p_pair.enter_sequence = first_area_event + pending_area_events.size();
	} else if (p_pair.enter_sequence >= first_area_event) {
		// A sync or monitor callback can remove a pair before its turn.
		// Cancel only that undelivered enter, even if another slot on the
		// same visitor has already entered or this slot has been renumbered.
		PendingAreaEvent& enter = pending_area_events[uint32_t(p_pair.enter_sequence - first_area_event)];
		if (enter.delivery == PendingAreaEvent::QUEUED) {
			enter.delivery = PendingAreaEvent::CANCELED;
			return;
		}
	}

	PendingAreaEvent event;
	event.area_rid = p_area.get_rid();
	event.status = p_status;
	event.other_rid = p_pair.other;
	event.other_instance_id = p_pair.other_instance_id;
	event.monitor_generation = p_area.get_monitor_generation(p_pair.other_is_area);
	event.area_shape = p_pair.area_shape;
	event.other_shape = p_pair.other_shape;
	event.other_is_area = p_pair.other_is_area;
	pending_area_events.push_back(event);
}

void Box3DSpace3D::collect_body_queries(LocalVector<RID>& r_bodies) {
	// The first flush can precede both the first step and the scene tree's
	// pending transform updates. Do not sync an unstepped pose back to a node.
	if (last_step <= 0.0f || bodies_with_callbacks.is_empty()) {
		return;
	}
	// Snapshot current native membership, not just last step's move events: an API
	// call can wake a whole joint/contact island between the step and this flush.
	// Sleep-heavy worlds need only awake bodies and pending final notifications.
	const uint32_t awake_capacity = b3World_GetAwakeBodyCount(world_id);
	if (bodies_with_callbacks.size() <= awake_capacity) {
		// If subscriptions are the smaller population, retain the direct snapshot.
		// This avoids extra native lookups in fully awake or sparsely subscribed worlds.
		r_bodies.reserve(bodies_with_callbacks.size());
		for (const RID& body_rid : bodies_with_callbacks) {
			r_bodies.push_back(body_rid);
		}
	} else {
		r_bodies.reserve(awake_capacity);
		for (auto* link = pending_body_callbacks.first(); link != nullptr; link = link->next()) {
			r_bodies.push_back(link->self()->get_rid());
		}
		awake_body_ids.resize(awake_capacity);
		const int awake_count = b3World_GetAwakeBodies(world_id, awake_body_ids.ptr(), awake_capacity);
		for (int i = 0; i < awake_count; ++i) {
			auto* body = dynamic_cast<Box3DBodyImpl3D*>(static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(awake_body_ids[i])));
			if (body != nullptr && !body->pending_callback_link.in_list() && bodies_with_callbacks.has(body->get_rid())) {
				r_bodies.push_back(body->get_rid());
			}
		}
	}
}

// Integration then sync, back to back, so forces are picked up by the next step.
void Box3DSpace3D::_call_body_queries(const LocalVector<RID>& p_bodies) {
	// Callbacks may detach or free bodies, so re-resolve each RID instead of holding a
	// pointer across the call.
	for (const RID& body_rid : p_bodies) {
		if (free_pending) {
			return;
		}
		Box3DBodyImpl3D* body = Box3DPhysicsServer3D::get_singleton()->get_body(body_rid);
		if (body == nullptr || body->get_space() != this) {
			continue;
		}
		// Both callbacks belong to active integration, including its final sleep
		// transition. A settled sleeper must not run user integration at all.
		if (body->is_sleeping() && !body->needs_state_sync()) {
			continue;
		}
		// Consume before user code can detach the body or queue another update,
		// including when this body has only a force-integration subscription.
		body->pending_callback_link.remove_from_list();
		body->set_needs_state_sync(false);

		const Callable integration_callback = body->get_force_integration_callback();
		if (integration_callback.is_valid()) {
			{
				// Releasing userdata can run script cleanup too. Finish that before
				// re-resolving the body for state sync, not just the callable itself.
				const Variant userdata = body->get_force_integration_userdata();
				Array arguments;
				if (userdata.get_type() == Variant::NIL) {
					arguments.resize(1);
					arguments[0] = body->get_direct_state_or_null();
				} else {
					arguments.resize(2);
					arguments[0] = body->get_direct_state_or_null();
					arguments[1] = userdata;
				}
				integration_callback.callv(arguments);
			}
			if (free_pending) {
				return;
			}
			body = Box3DPhysicsServer3D::get_singleton()->get_body(body_rid);
			if (body == nullptr || body->get_space() != this) {
				continue;
			}
		}
		// Godot syncs every awake body, not just ones Box3D reported as moved: nodes like
		// VehicleBody3D drive themselves from this callback and would never start moving.
		const Callable sync_callback = body->get_state_sync_callback();
		if (!sync_callback.is_valid()) {
			continue;
		}
		Array arguments;
		arguments.resize(1);
		arguments[0] = body->get_direct_state_or_null();
		sync_callback.callv(arguments);
	}
}

void Box3DSpace3D::flush_queries(const LocalVector<RID>& p_bodies) {
	_call_body_queries(p_bodies);

	// Keep queued enters addressable by sequence until their turn. Copy one
	// event before calling user code, which can append and relocate the vector.
	const uint32_t count = pending_area_events.size();
	for (uint32_t i = 0; i < count; ++i) {
		if (free_pending) {
			return;
		}
		const PendingAreaEvent event = pending_area_events[i];
		if (event.delivery == PendingAreaEvent::CANCELED) {
			continue;
		}
		Box3DAreaImpl3D* area = Box3DPhysicsServer3D::get_singleton()->get_area(event.area_rid);
		if (area == nullptr || area->get_space() != this || area->get_monitor_generation(event.other_is_area) != event.monitor_generation) {
			continue;
		}
		const Callable callback = event.other_is_area
				? area->get_area_monitor_callback()
				: area->get_body_monitor_callback();
		if (!callback.is_valid()) {
			continue;
		}
		// The sensor step decided eligibility. Rechecking live masks here can
		// drop an enter forever if they are restored before the next step.
		// A freed or transferred visitor still must not be resurrected.
		if (event.status == PhysicsServer3D::AREA_BODY_ADDED) {
			const auto* other = get_sensor_visitor(event.other_rid, event.other_is_area);
			if (other == nullptr || other->get_space() != this) {
				continue;
			}
		}
		Array arguments;
		arguments.resize(5);
		arguments[0] = event.status;
		arguments[1] = event.other_rid;
		arguments[2] = event.other_instance_id;
		arguments[3] = event.other_shape;
		arguments[4] = event.area_shape;
		// A removal from inside this callback still owes the matching exit.
		pending_area_events[i].delivery = PendingAreaEvent::DELIVERED;
		callback.callv(arguments);
	}

	// Leave events appended by callbacks in order for the next flush.
	const uint32_t remaining = pending_area_events.size() - count;
	for (uint32_t i = 0; i < remaining; ++i) {
		pending_area_events[i] = pending_area_events[count + i];
	}
	pending_area_events.resize(remaining);
	first_area_event += count;
}
