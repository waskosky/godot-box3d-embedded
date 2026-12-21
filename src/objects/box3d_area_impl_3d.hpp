#pragma once

#include "box3d_shaped_object_impl_3d.hpp"

#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/callable.hpp>

using namespace godot;

// Area-facing wrapper. Box3D has no Area/sensor *body* concept, only sensor *shapes* on any
// body, so this is backed by a b3_kinematicBody whose every shape is created with
// isSensor=true (see Box3DShapedObjectImpl3D::_is_sensor_body). Events are enabled
// only while needed for monitoring, overrides or another area's visitor detection.
// All area-only state (gravity/damp override mode+vector, priority, monitor callbacks,
// overlap refcounting) lives here; Box3D has zero concept of any of it. The server applies
// gravity/damp overrides manually each step (see Box3DSpace3D::step) using the overlap
// bookkeeping populated from b3SensorBeginTouchEvent/EndTouchEvent.
class Box3DAreaImpl3D final : public Box3DShapedObjectImpl3D {
public:
	using OverrideMode = PhysicsServer3D::AreaSpaceOverrideMode;

	bool is_default_area() const { return default_area; }

	void set_default_area(bool p_value) { default_area = p_value; }

	Variant get_param(PhysicsServer3D::AreaParameter p_param) const;

	void set_param(PhysicsServer3D::AreaParameter p_param, const Variant& p_value);

	bool has_body_monitor_callback() const { return body_monitoring; }

	void set_body_monitor_callback(const Callable& p_callback);

	const Callable& get_body_monitor_callback() const { return body_monitor_callback; }

	bool has_area_monitor_callback() const { return area_monitoring; }

	void set_area_monitor_callback(const Callable& p_callback);

	const Callable& get_area_monitor_callback() const { return area_monitor_callback; }

	bool is_monitorable() const { return monitorable; }

	void set_monitorable(bool p_monitorable);

	// Read-only during the native worker filter; never invokes Godot/script code.
	bool can_detect(const Box3DShapedObjectImpl3D* p_other) const;
	uint64_t get_monitor_generation(bool p_other_is_area) const { return p_other_is_area ? area_monitor_generation : body_monitor_generation; }
	void set_space(Box3DSpace3D* p_space) override;

	float get_priority() const { return priority; }

	void set_priority(float p_priority);

	OverrideMode get_gravity_mode() const { return gravity_mode; }

	OverrideMode get_linear_damp_mode() const { return linear_damp_mode; }

	OverrideMode get_angular_damp_mode() const { return angular_damp_mode; }

	bool has_space_override() const;

	float get_gravity() const { return gravity; }

	bool is_point_gravity() const { return point_gravity; }

	float get_point_gravity_distance() const { return point_gravity_distance; }

	Vector3 get_gravity_vector() const { return gravity_vector; }

	float get_linear_damp() const { return linear_damp; }

	float get_angular_damp() const { return angular_damp; }

	Vector3 compute_gravity(const Vector3& p_position) const;

	// Refcounted per overlapping object RID (a body/area may touch this area
	// via multiple shape pairs; Godot signals entered/exited once per body, not per pair).
	// Returns true the first time this object starts overlapping (i.e. entered).
	bool add_overlap(const RID& p_other);

	// Returns true the last time this object stops overlapping (i.e. exited).
	bool remove_overlap(const RID& p_other);

	void clear_overlaps() { overlaps.clear(); }

	const HashMap<RID, int32_t>& get_overlaps() const { return overlaps; }

protected:
	b3BodyId _create_body_id(b3WorldId p_world_id) override;

	bool _is_sensor_body() const override { return true; }
	bool _sensor_events_enabled() const override;
	bool _sensor_visitor_only() const override { return monitorable && !_needs_overlaps(); }
	uint32_t _shape_collision_mask() const override;

private:
	bool _needs_overlaps() const { return body_monitoring || area_monitoring || has_space_override(); }
	void _update_sensor_events();

	Callable body_monitor_callback;
	Callable area_monitor_callback;
	uint64_t body_monitor_generation = 0;
	uint64_t area_monitor_generation = 0;
	// Native worker filters must not call through Godot's Callable interface.
	// Actual validity is checked again on the main-thread notification path.
	bool body_monitoring = false;
	bool area_monitoring = false;

	HashMap<RID, int32_t> overlaps;

	Vector3 gravity_vector = Vector3(0, -1, 0);
	float gravity = 9.8f;
	float point_gravity_distance = 0.0f;
	float linear_damp = 0.1f;
	float angular_damp = 0.1f;
	float priority = 0.0f;

	OverrideMode gravity_mode = PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED;
	OverrideMode linear_damp_mode = PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED;
	OverrideMode angular_damp_mode = PhysicsServer3D::AREA_SPACE_OVERRIDE_DISABLED;

	bool monitorable = false;
	bool point_gravity = false;
	bool default_area = false;
};
