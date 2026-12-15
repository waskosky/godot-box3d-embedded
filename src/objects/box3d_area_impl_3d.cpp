#include "box3d_area_impl_3d.hpp"

#include "../misc/type_conversions.hpp"
#include "../spaces/box3d_space_3d.hpp"

#include <box3d/box3d.h>

b3BodyId Box3DAreaImpl3D::_create_body_id(b3WorldId p_world_id) {
	b3BodyDef def = b3DefaultBodyDef();
	const b3Transform t = godot_to_b3_transform(get_transform());
	def.type = b3_kinematicBody;
	def.position = t.p;
	def.rotation = t.q;
	def.userData = this;
	def.isAwake = true;
	def.isEnabled = true;
	return b3CreateBody(p_world_id, &def);
}

Variant Box3DAreaImpl3D::get_param(PhysicsServer3D::AreaParameter p_param) const {
	switch (p_param) {
		case PhysicsServer3D::AREA_PARAM_GRAVITY_OVERRIDE_MODE:
			return gravity_mode;
		case PhysicsServer3D::AREA_PARAM_GRAVITY:
			return gravity;
		case PhysicsServer3D::AREA_PARAM_GRAVITY_VECTOR:
			return gravity_vector;
		case PhysicsServer3D::AREA_PARAM_GRAVITY_IS_POINT:
			return point_gravity;
		case PhysicsServer3D::AREA_PARAM_GRAVITY_POINT_UNIT_DISTANCE:
			return point_gravity_distance;
		case PhysicsServer3D::AREA_PARAM_LINEAR_DAMP_OVERRIDE_MODE:
			return linear_damp_mode;
		case PhysicsServer3D::AREA_PARAM_LINEAR_DAMP:
			return linear_damp;
		case PhysicsServer3D::AREA_PARAM_ANGULAR_DAMP_OVERRIDE_MODE:
			return angular_damp_mode;
		case PhysicsServer3D::AREA_PARAM_ANGULAR_DAMP:
			return angular_damp;
		case PhysicsServer3D::AREA_PARAM_PRIORITY:
			return priority;
		default:
			return Variant();
	}
}

void Box3DAreaImpl3D::set_param(PhysicsServer3D::AreaParameter p_param, const Variant& p_value) {
	if (get_param(p_param) == p_value) {
		return;
	}
	switch (p_param) {
		case PhysicsServer3D::AREA_PARAM_GRAVITY_OVERRIDE_MODE:
			_set_override_mode(gravity_mode, (OverrideMode)(int)p_value);
			break;
		case PhysicsServer3D::AREA_PARAM_GRAVITY:
			gravity = p_value;
			break;
		case PhysicsServer3D::AREA_PARAM_GRAVITY_VECTOR:
			gravity_vector = p_value;
			break;
		case PhysicsServer3D::AREA_PARAM_GRAVITY_IS_POINT:
			point_gravity = p_value;
			break;
		case PhysicsServer3D::AREA_PARAM_GRAVITY_POINT_UNIT_DISTANCE:
			point_gravity_distance = p_value;
			break;
		case PhysicsServer3D::AREA_PARAM_LINEAR_DAMP_OVERRIDE_MODE:
			_set_override_mode(linear_damp_mode, (OverrideMode)(int)p_value);
			break;
		case PhysicsServer3D::AREA_PARAM_LINEAR_DAMP:
			linear_damp = p_value;
			break;
		case PhysicsServer3D::AREA_PARAM_ANGULAR_DAMP_OVERRIDE_MODE:
			_set_override_mode(angular_damp_mode, (OverrideMode)(int)p_value);
			break;
		case PhysicsServer3D::AREA_PARAM_ANGULAR_DAMP:
			angular_damp = p_value;
			break;
		case PhysicsServer3D::AREA_PARAM_PRIORITY:
			set_priority(p_value);
			return;
		default:
			return;
	}
	_update_sensor_events();
	if (get_space() != nullptr) {
		get_space()->update_area_override_membership(this);
	}
}

bool Box3DAreaImpl3D::_sensor_events_enabled() const {
	// The native flag controls both querying and visitor participation. A
	// monitorable-only area must remain available to other monitoring areas.
	return monitorable || has_body_monitor_callback() || has_area_monitor_callback() || has_space_override();
}

void Box3DAreaImpl3D::_update_sensor_events() {
	const bool enabled = _sensor_events_enabled();
	for (int32_t i = 0; i < get_shape_count(); ++i) {
		if (has_shape_id(i)) {
			b3Shape_EnableSensorEvents(get_shape_id(i), enabled);
		}
	}
}

bool Box3DAreaImpl3D::can_detect(const Box3DShapedObjectImpl3D* p_other) const {
	if (p_other == nullptr || (get_collision_mask() & p_other->get_collision_layer()) == 0) {
		return false;
	}
	if (const auto* area = dynamic_cast<const Box3DAreaImpl3D*>(p_other)) {
		return has_area_monitor_callback() && area->is_monitorable();
	}
	return has_body_monitor_callback() || has_space_override();
}

void Box3DAreaImpl3D::set_body_monitor_callback(const Callable& p_callback) {
	if (body_monitor_callback == p_callback) {
		return;
	}
	body_monitor_callback = p_callback;
	body_monitoring = p_callback.is_valid();
	++body_monitor_generation;
	_update_sensor_events();
	if (get_space() != nullptr && body_monitoring) {
		get_space()->replay_area_monitoring(this, false);
	}
}

void Box3DAreaImpl3D::set_area_monitor_callback(const Callable& p_callback) {
	if (area_monitor_callback == p_callback) {
		return;
	}
	area_monitor_callback = p_callback;
	area_monitoring = p_callback.is_valid();
	++area_monitor_generation;
	_update_sensor_events();
	if (get_space() != nullptr && area_monitoring) {
		get_space()->replay_area_monitoring(this, true);
	}
}

void Box3DAreaImpl3D::set_monitorable(bool p_monitorable) {
	monitorable = p_monitorable;
	_update_sensor_events();
}

void Box3DAreaImpl3D::set_space(Box3DSpace3D* p_space) {
	if (get_space() != p_space) {
		++body_monitor_generation;
		++area_monitor_generation;
	}
	Box3DShapedObjectImpl3D::set_space(p_space);
}

void Box3DAreaImpl3D::set_transform(const Transform3D& p_transform) {
	const bool update_occupants = point_gravity && get_space() != nullptr;
	if (update_occupants && _matches_transform(get_transform(), p_transform)) {
		// The shared setter already skips the native pose write. Skip dirtying
		// every occupant too when a transform notification carries the same pose.
		return;
	}
	Box3DShapedObjectImpl3D::set_transform(p_transform);
	if (update_occupants) {
		get_space()->update_area_override_membership(this);
	}
}

bool Box3DAreaImpl3D::has_space_override() const {
	return gravity_mode != PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED ||
			linear_damp_mode != PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED ||
			angular_damp_mode != PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED;
}

void Box3DAreaImpl3D::set_priority(float p_priority) {
	if (priority != p_priority) {
		priority = p_priority;
		if (get_space() != nullptr && has_space_override()) {
			get_space()->update_area_override_membership(this);
		}
	}
}

void Box3DAreaImpl3D::_set_override_mode(OverrideMode& r_mode, OverrideMode p_mode) {
	r_mode = p_mode;
}

Vector3 Box3DAreaImpl3D::compute_gravity(const Vector3& p_position) const {
	if (!point_gravity) {
		// Godot does not normalize the direction, so its length scales the strength.
		return gravity_vector * gravity;
	}

	// When gravity is a point, Godot carries the center in gravity_vector, in area space.
	const Vector3 to_center = get_transform().xform(gravity_vector) - p_position;
	if (point_gravity_distance <= 0.0f) {
		return to_center.normalized() * gravity;
	}
	const real_t distance_squared = to_center.length_squared();
	if (distance_squared <= 0.0) {
		return Vector3();
	}
	const real_t strength = gravity * point_gravity_distance * point_gravity_distance / distance_squared;
	return to_center.normalized() * strength;
}

bool Box3DAreaImpl3D::add_overlap(const RID& p_other) {
	int32_t* count = overlaps.getptr(p_other);
	if (count == nullptr) {
		overlaps.insert(p_other, 1);
		return true;
	}
	(*count)++;
	return false;
}

bool Box3DAreaImpl3D::remove_overlap(const RID& p_other) {
	int32_t* count = overlaps.getptr(p_other);
	if (count == nullptr) {
		return false;
	}
	(*count)--;
	if (*count <= 0) {
		overlaps.erase(p_other);
		return true;
	}
	return false;
}
