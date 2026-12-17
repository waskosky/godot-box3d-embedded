#pragma once

#include "box3d_shaped_object_impl_3d.hpp"

#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/templates/hash_set.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/templates/self_list.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include <box3d/types.h>

using namespace godot;

class Box3DFilterJointImpl3D;
class Box3DJointImpl3D;
class Box3DPhysicsDirectBodyState3D;

// One Godot contact point, flattened from a Box3D manifold point.
struct Box3DContactPoint3D {
	Vector3 local_position;
	Vector3 local_normal;
	Vector3 impulse;
	Vector3 local_velocity;
	Vector3 collider_position;
	Vector3 collider_velocity;
	RID collider_rid;
	uint64_t collider_instance_id = 0;
	int32_t local_shape = -1;
	int32_t collider_shape = -1;
};

// RigidBody-facing wrapper: static/kinematic/dynamic bodies. Box3D requires a valid world
// before a body can be created, so construction of the b3BodyId is deferred until
// set_space() (see Box3DShapedObjectImpl3D::set_space); until then all state is cached on
// this object and applied to a freshly created b3BodyDef the moment a space is attached.
class Box3DBodyImpl3D final : public Box3DShapedObjectImpl3D {
public:
	using BodyMode = PhysicsServer3D::BodyMode;
	using BodyDampMode = PhysicsServer3D::BodyDampMode;

	~Box3DBodyImpl3D() override;

	void set_space(Box3DSpace3D* p_space) override;

	void add_joint(Box3DJointImpl3D* p_joint) { joints.insert(p_joint); }

	void remove_joint(Box3DJointImpl3D* p_joint) { joints.erase(p_joint); }

	const HashSet<Box3DJointImpl3D*>& get_joints() const { return joints; }

	// Lazily creates (on first call) the PhysicsDirectBodyState3DExtension wrapper handed
	// to scripts and to Godot core's move_and_slide(); reused for the object's lifetime.
	Box3DPhysicsDirectBodyState3D* get_direct_state_or_null();

	BodyMode get_mode() const { return mode; }

	real_t get_collision_priority() const { return collision_priority; }

	void set_collision_priority(real_t p_priority) { collision_priority = p_priority; }

	void set_mode(BodyMode p_mode);

	void set_transform(const Transform3D& p_transform) override;

	// Godot semantics: mass is always the explicitly set value (default 1.0), never
	// derived from shape volume like native Box3D.
	real_t get_mass() const { return mass; }

	void set_mass(real_t p_mass);

	Vector3 get_inertia() const;

	void set_inertia(const Vector3& p_inertia);

	bool get_center_of_mass_custom_enabled() const { return use_custom_center_of_mass; }

	Vector3 get_center_of_mass() const;

	void set_center_of_mass(const Vector3& p_center);

	void apply_mass_from_shapes();

	real_t get_linear_damping() const { return linear_damping; }

	void set_linear_damping(real_t p_damping);

	BodyDampMode get_linear_damp_mode() const { return linear_damp_mode; }

	void set_linear_damp_mode(BodyDampMode p_mode);

	real_t get_bounce() const { return bounce; }

	void set_bounce(real_t p_bounce);

	real_t get_friction() const { return friction; }

	void set_friction(real_t p_friction);

	real_t get_angular_damping() const { return angular_damping; }

	void set_angular_damping(real_t p_damping);

	BodyDampMode get_angular_damp_mode() const { return angular_damp_mode; }

	void set_angular_damp_mode(BodyDampMode p_mode);

	real_t get_gravity_scale() const { return gravity_scale; }

	void set_gravity_scale(real_t p_scale);

	// Native values can differ from the body properties because of area overrides or a custom integrator.
	void apply_damping_and_gravity(float p_linear, float p_angular, float p_gravity_scale);

	bool is_omitting_force_integration() const { return omit_force_integration; }

	void set_omit_force_integration(bool p_enabled);

	Vector3 get_linear_velocity() const;

	void set_linear_velocity(const Vector3& p_velocity);

	Vector3 get_angular_velocity() const;

	void set_angular_velocity(const Vector3& p_velocity);

	Vector3 get_velocity_at_position(const Vector3& p_position) const;
	Vector3 get_surface_linear_velocity() const { return surface_linear_velocity; }
	Vector3 get_surface_angular_velocity() const { return surface_angular_velocity; }
	bool has_surface_velocity() const { return mode == PhysicsServer3D::BODY_MODE_STATIC &&
			(surface_linear_velocity != Vector3() || surface_angular_velocity != Vector3()); }

	bool is_sleeping() const;

	void set_sleeping(bool p_sleeping);

	bool is_sleep_enabled() const { return sleep_enabled; }

	void set_sleep_enabled(bool p_enabled);

	real_t get_sleep_threshold() const { return sleep_threshold; }

	void set_sleep_threshold(real_t p_threshold);

	bool is_ccd_enabled() const { return ccd_enabled; }

	void set_ccd_enabled(bool p_enabled);

	void set_axis_lock(PhysicsServer3D::BodyAxis p_axis, bool p_lock);

	bool get_axis_lock(PhysicsServer3D::BodyAxis p_axis) const;

	bool is_rotation_locked() const;

	void apply_central_impulse(const Vector3& p_impulse);

	void apply_impulse(const Vector3& p_impulse, const Vector3& p_position);

	void apply_torque_impulse(const Vector3& p_impulse);

	void apply_central_force(const Vector3& p_force);

	void apply_force(const Vector3& p_force, const Vector3& p_position);

	void apply_torque(const Vector3& p_torque);

	void add_constant_central_force(const Vector3& p_force);

	void add_constant_force(const Vector3& p_force, const Vector3& p_position);

	void add_constant_torque(const Vector3& p_torque);

	Vector3 get_constant_force() const { return constant_force; }

	void set_constant_force(const Vector3& p_force);

	Vector3 get_constant_torque() const { return constant_torque; }

	void set_constant_torque(const Vector3& p_torque);

	// One-shot forces and kinematic targets; true retains a capped move or its stop tick.
	bool pre_step();
	void mark_environment_dirty();

	bool needs_state_sync() const { return state_sync_pending; }

	void set_needs_state_sync(bool p_needed) { state_sync_pending = p_needed; }

	void set_state_sync_callback(const Callable& p_callable);

	const Callable& get_state_sync_callback() const { return state_sync_callback; }

	void set_force_integration_callback(const Callable& p_callable, const Variant& p_userdata);

	const Callable& get_force_integration_callback() const { return force_integration_callback; }

	const Variant& get_force_integration_userdata() const { return force_integration_userdata; }

	int32_t get_max_contacts_reported() const { return max_contacts_reported; }

	void set_max_contacts_reported(int32_t p_count);

	void set_hit_events_enabled(bool p_enabled);
	Dictionary take_hit();

	// Bodies this one is excepted from colliding with, keyed by RID.
	HashMap<RID, Box3DFilterJointImpl3D*>& get_collision_exceptions() { return collision_exceptions; }

	const HashMap<RID, Box3DFilterJointImpl3D*>& get_collision_exceptions() const { return collision_exceptions; }

	// Rebuilds the contact cache; manifold pointers are only valid until the next step.
	void refresh_contacts();
	void invalidate_contacts();

	const LocalVector<Box3DContactPoint3D>& get_contacts() const { return contacts; }

protected:
	b3BodyId _create_body_id(b3WorldId p_world_id) override;

	float _get_shape_friction() const override { return (float)friction; }
	bool _hit_events_enabled() const override { return hit != nullptr; }

	float _get_shape_restitution() const override { return (float)bounce; }

	void _before_contact_change(bool p_pose_changed, const Box3DShapeInstance3D* p_slot) override;
	void _apply_mass_overrides() override;
	void _on_geometry_change() override;

private:
	void _queue_pre_step();
	bool _is_dynamic() const { return mode == PhysicsServer3D::BODY_MODE_RIGID || mode == PhysicsServer3D::BODY_MODE_RIGID_LINEAR; }
	void _queue_applied_load();
	void _drive_kinematic_target(float p_step);
	bool _has_target_work() const { return kinematic_target_pending || stop_target_linear || stop_target_angular; }
	void _update_constant_load();
	bool _has_constant_load() const;
	void _apply_forces();
	friend class Box3DSpace3D; // Maintains per-space work-list membership and indices.
	uint32_t pre_step_index = UINT32_MAX;
	uint32_t contact_step_index = UINT32_MAX;
	SelfList<Box3DBodyImpl3D> environment_link{this};
	SelfList<Box3DBodyImpl3D> pending_callback_link{this};
	Vector3 cached_area_gravity;
	bool area_gravity_position_dependent = false;

	void _update_material();

	int _angular_lock_mask() const;
	void _project_commanded_velocities();
	void _update_motion_lock_joint(int p_previous_linear_mask);
	void _rebuild_motion_lock_joint();
	void _destroy_motion_lock_joint();

	void _sync_force_integration_settings();

	void _refresh_mass_data();

	BodyMode mode = PhysicsServer3D::BODY_MODE_RIGID;
	Transform3D kinematic_target;
	bool kinematic_target_pending = false;
	bool kinematic_target_applied = false;
	// A velocity command can take over one component before the target's stop tick.
	bool stop_target_linear = false;
	bool stop_target_angular = false;
	bool kinematic_transform_initialized = false;

	real_t collision_priority = 1.0;

	real_t mass = 1.0;
	Vector3 inertia;
	bool use_custom_inertia = false;
	bool use_custom_center_of_mass = false;
	Vector3 center_of_mass_custom;

	real_t linear_damping = 0.0;
	real_t angular_damping = 0.0;
	float native_linear_damping = 0.0f;
	float native_angular_damping = 0.0f;
	float native_gravity_scale = 1.0f;
	BodyDampMode linear_damp_mode = PhysicsServer3D::BODY_DAMP_MODE_COMBINE;
	BodyDampMode angular_damp_mode = PhysicsServer3D::BODY_DAMP_MODE_COMBINE;
	real_t bounce = 0.0;
	real_t friction = 1.0;
	real_t gravity_scale = 1.0;
	real_t sleep_threshold = 0.05f;
	bool sleep_enabled = true;
	bool ccd_enabled = false;
	bool omit_force_integration = false;

	// Detached state, refreshed from the native body immediately before teardown.
	Vector3 cached_linear_velocity;
	Vector3 cached_angular_velocity;
	Vector3 surface_linear_velocity;
	Vector3 surface_angular_velocity;
	bool cached_sleeping = false;

	uint8_t axis_locks = 0; // PhysicsServer3D::BodyAxis bits.
	b3JointId motion_lock_joint = b3_nullJointId;

	Vector3 constant_force;
	Vector3 constant_torque;
	Vector3 applied_force;
	Vector3 applied_torque;

	Callable state_sync_callback;
	bool state_sync_pending = false;
	Callable force_integration_callback;
	Variant force_integration_userdata;

	int32_t max_contacts_reported = 0;

	// Allocated only for subscribers. Never retain native event/shape pointers.
	struct Hit {
		uint64_t step = 0;
		float speed = 0;
		RID collider;
		Vector3 position, normal, point_velocity, collider_point_velocity;
		Vector3 linear, angular, collider_linear, collider_angular;
	};
	std::unique_ptr<Hit> hit;

	LocalVector<Box3DContactPoint3D> contacts;
	// Reused every step so contact polling does not allocate in the physics loop.
	LocalVector<b3ContactData> contact_pairs;
	uint64_t contact_snapshot_revision = 0;
	bool contact_snapshot_valid = false;
	bool contact_snapshot_sleeping = false;

	// Both bodies in a pair hold the same joint pointer; the server owns and frees it once.
	HashMap<RID, Box3DFilterJointImpl3D*> collision_exceptions;
	HashSet<Box3DJointImpl3D*> joints;

	Box3DPhysicsDirectBodyState3D* direct_state = nullptr;
};
