#include "box3d_body_impl_3d.hpp"
#include "../joints/box3d_joint_impl_3d.hpp"
#include "../spaces/box3d_space_3d.hpp"

#include "../misc/type_conversions.hpp"
#include "../misc/box3d_material.hpp"
#include "box3d_physics_direct_body_state_3d.hpp"

#include <box3d/box3d.h>
#include <box3d/constants.h>

#include <cmath>

Box3DBodyImpl3D::~Box3DBodyImpl3D() {
	_destroy_motion_lock_joint();
	if (pre_step_index != UINT32_MAX) {
		get_space()->remove_pre_step(this);
	}
	if (contact_step_index != UINT32_MAX) {
		get_space()->remove_contact_refresh(this);
	}
	while (!joints.is_empty()) {
		(*joints.begin())->remove_body(this);
	}
	if (direct_state != nullptr) {
		memdelete(direct_state);
		direct_state = nullptr;
	}
}

void Box3DBodyImpl3D::set_space(Box3DSpace3D* p_space) {
	if (get_space() == p_space) {
		return;
	}
	Box3DSpace3D* old_space = get_space();
	if (has_body_id()) {
		cached_linear_velocity = get_linear_velocity();
		cached_angular_velocity = get_angular_velocity();
		cached_sleeping = is_sleeping();
		_destroy_motion_lock_joint();
	}
	contacts.clear();
	contact_snapshot_valid = false;
	// Step numbers are space-local. This also covers direct teardown of a space.
	if (hit) {
		hit->speed = 0;
	}
	state_sync_pending = false;
	// Space destruction detaches surviving bodies directly, without server unregistration.
	pending_callback_link.remove_from_list();
	if (pre_step_index != UINT32_MAX) {
		get_space()->remove_pre_step(this);
	}
	if (contact_step_index != UINT32_MAX) {
		get_space()->remove_contact_refresh(this);
	}
	environment_link.remove_from_list();
	Box3DShapedObjectImpl3D::set_space(p_space);
	if (old_space != nullptr) {
		old_space->update_surface_velocity(this);
		old_space->update_constant_load(this);
	}
	if (p_space != nullptr) {
		p_space->update_surface_velocity(this);
		p_space->update_constant_load(this);
	}
	if (has_body_id() && !cached_sleeping) {
		// Rebuilding offset fixtures changes the native center of mass and can
		// adjust velocity. Restore the saved motion after the complete mass rebuild.
		b3Body_SetLinearVelocity(body_id, godot_to_b3(cached_linear_velocity));
		b3Body_SetAngularVelocity(body_id, godot_to_b3(cached_angular_velocity));
	}
	if (has_body_id()) {
		_project_commanded_velocities();
		_rebuild_motion_lock_joint();
	}
	if (_has_target_work() || applied_force != Vector3() || applied_torque != Vector3()) {
		_queue_pre_step();
	}
	for (Box3DJointImpl3D* joint : joints) {
		joint->rebuild();
	}
}

void Box3DBodyImpl3D::set_hit_events_enabled(bool p_enabled) {
	if (_hit_events_enabled() == p_enabled) {
		return;
	}
	hit = p_enabled ? std::make_unique<Hit>() : nullptr;
	if (has_body_id()) {
		b3Body_EnableHitEvents(body_id, p_enabled);
	}
}

Dictionary Box3DBodyImpl3D::take_hit() {
	Dictionary result;
	if (!hit || hit->speed == 0 || !space || hit->step != space->get_hit_step()) {
		return result;
	}
	result["approach_speed"] = hit->speed;
	result["position"] = hit->position;
	result["normal"] = hit->normal;
	result["collider"] = hit->collider;
	result["linear_velocity"] = hit->linear;
	result["angular_velocity"] = hit->angular;
	result["collider_linear_velocity"] = hit->collider_linear;
	result["collider_angular_velocity"] = hit->collider_angular;
	result["velocity_at_position"] = hit->point_velocity;
	result["collider_velocity_at_position"] = hit->collider_point_velocity;
	hit->speed = 0;
	return result;
}

Box3DPhysicsDirectBodyState3D* Box3DBodyImpl3D::get_direct_state_or_null() {
	if (direct_state == nullptr) {
		direct_state = memnew(Box3DPhysicsDirectBodyState3D);
		direct_state->set_body(this);
	}
	return direct_state;
}

namespace {
constexpr int LOCK_ALL_AXES = 7;

bool is_body_axis(uint32_t p_axis) {
	return p_axis != 0 && p_axis <= PhysicsServer3D::BODY_AXIS_ANGULAR_Z && (p_axis & (p_axis - 1)) == 0;
}

Vector3 mask_axes(Vector3 p_velocity, int p_mask) {
	if (p_mask & 1) {
		p_velocity.x = 0;
	}
	if (p_mask & 2) {
		p_velocity.y = 0;
	}
	if (p_mask & 4) {
		p_velocity.z = 0;
	}
	return p_velocity;
}

// Box3D normalizes (1, w*h/2) each substep, advancing by 2*atan(|w|*h/2).
// Invert that step on the shortest world-space arc, not the quaternion chord.
Vector3 target_rotation_step(b3Quat p_from, b3Quat p_to) {
	b3Quat delta = b3MulQuat(p_to, b3Conjugate(p_from));
	if (delta.s < 0.0f) {
		delta = b3NegateQuat(delta);
	}
	const float sine = b3Length(delta.v);
	if (sine < 0.0001f) {
		return b3_to_godot(delta.v) * 2.0f;
	}
	constexpr float steps = Box3DSpace3D::SUB_STEP_COUNT;
	const float half_angle = std::atan2(sine, delta.s);
	return b3_to_godot(delta.v) * (2.0f * steps * std::tan(half_angle / steps) / sine);
}

bool limit_target_velocity(Vector3& r_velocity, float p_limit) {
	if (r_velocity.length_squared() <= p_limit * p_limit) {
		return false;
	}
	r_velocity *= p_limit / r_velocity.length();
	return true;
}

b3BodyType to_box3d_body_type(PhysicsServer3D::BodyMode p_mode) {
	switch (p_mode) {
		case PhysicsServer3D::BODY_MODE_STATIC:
			return b3_staticBody;
		case PhysicsServer3D::BODY_MODE_KINEMATIC:
			return b3_kinematicBody;
		case PhysicsServer3D::BODY_MODE_RIGID:
		case PhysicsServer3D::BODY_MODE_RIGID_LINEAR:
		default:
			return b3_dynamicBody;
	}
}
} // namespace

b3BodyId Box3DBodyImpl3D::_create_body_id(b3WorldId p_world_id) {
	b3BodyDef def = b3DefaultBodyDef();
	const b3Transform t = godot_to_b3_transform(get_transform());
	def.type = to_box3d_body_type(mode);
	def.position = t.p;
	def.rotation = t.q;
	def.linearVelocity = godot_to_b3(mask_axes(cached_linear_velocity, axis_locks));
	def.angularVelocity = godot_to_b3(mask_axes(cached_angular_velocity, _angular_lock_mask()));
	const bool damped = !omit_force_integration && def.type == b3_dynamicBody;
	def.linearDamping = damped ? (float)linear_damping : 0.0f;
	def.angularDamping = damped ? (float)angular_damping : 0.0f;
	def.gravityScale = omit_force_integration ? 0.0f : (float)gravity_scale;
	native_linear_damping = def.linearDamping;
	native_angular_damping = def.angularDamping;
	native_gravity_scale = def.gravityScale;
	def.sleepThreshold = (float)sleep_threshold;
	def.userData = this;
	def.enableSleep = sleep_enabled;
	def.isAwake = !cached_sleeping;
	def.isBullet = ccd_enabled;
	def.isEnabled = true;
	def.fixedRotation = is_rotation_locked();

	// rebuild_shapes() derives mass from the complete fixture set after attachment.
	return b3CreateBody(p_world_id, &def);
}

void Box3DBodyImpl3D::set_mode(BodyMode p_mode) {
	if (mode == p_mode) {
		return;
	}
	const bool was_rotation_locked = is_rotation_locked();
	mode = p_mode;
	surface_linear_velocity = Vector3();
	surface_angular_velocity = Vector3();
	if (get_space() != nullptr) {
		// Changing native type can unlink contacts before mass is recomputed.
		get_space()->invalidate_body_contact_reports(this);
		get_space()->update_surface_velocity(this);
	}
	// A mode change must not carry a detached rigid body's sleep state into
	// kinematic motion, or leave a newly dynamic body dormant.
	cached_sleeping = false;
	if (mode == PhysicsServer3D::BODY_MODE_STATIC || mode == PhysicsServer3D::BODY_MODE_KINEMATIC) {
		cached_linear_velocity = Vector3();
		cached_angular_velocity = Vector3();
	} else if (mode == PhysicsServer3D::BODY_MODE_RIGID_LINEAR) {
		cached_angular_velocity = Vector3();
	}
	kinematic_target_pending = false;
	kinematic_target_applied = false;
	stop_target_linear = stop_target_angular = false;
	kinematic_transform_initialized = false;
	if (has_body_id()) {
		_destroy_motion_lock_joint();
		b3Body_SetType(body_id, to_box3d_body_type(mode));
		if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC) {
			// Box3D preserves velocities on a dynamic-to-kinematic transition.
			// Godot's kinematic freeze must stop until motion is explicitly set.
			b3Body_SetLinearVelocity(body_id, b3Vec3_zero);
			b3Body_SetAngularVelocity(body_id, b3Vec3_zero);
		}
		const bool rotation_locked = is_rotation_locked();
		b3Body_SetFixedRotation(body_id, rotation_locked);
		_project_commanded_velocities();
		_refresh_mass_data();
		_rebuild_motion_lock_joint();
		// Both rigid modes map to b3_dynamicBody. SetType won't wake a
		// settled island to solve the changed rotation constraint.
		if (rotation_locked != was_rotation_locked) {
			set_sleeping(false);
		}
	}
	_update_constant_load();
	mark_environment_dirty();
}

void Box3DBodyImpl3D::set_transform(const Transform3D& p_transform) {
	if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC && has_body_id() && kinematic_transform_initialized && state_sync_callback.is_valid()) {
		if (kinematic_target_pending) {
			if (kinematic_target == p_transform) {
				return;
			}
		} else {
			const Transform3D current = get_transform();
			// Integration can leave a few ulps of rotation error. Accept that
			// only for the exact command just completed, never a new small turn.
			const bool repeated = kinematic_target_applied && kinematic_target == p_transform &&
					current.origin == p_transform.origin && current.basis.is_equal_approx(p_transform.basis);
			if ((repeated || _matches_transform(current, p_transform)) &&
					get_linear_velocity() == Vector3() && get_angular_velocity() == Vector3()) {
				return; // A moving platform still needs its explicit stop.
			}
		}
		// Transform-driven kinematic bodies need a velocity during the next
		// simulation step. Teleporting them loses platform carry and can race
		// their state-sync callback. Multiple writes keep the last target.
		kinematic_target = p_transform;
		kinematic_target_pending = true;
		kinematic_target_applied = false;
		_queue_pre_step();
		return;
	}
	// Characters publish collision-tested transforms directly. Deferring those
	// writes would hide even explicitly synchronized movement from other queries.
	// A direct pose cancels the destination, not the stop for velocities left
	// by the last step (including a detached body's cached motion).
	kinematic_target_pending = false;
	kinematic_target_applied = false;

	const bool has_linear_lock = B3_IS_NON_NULL(motion_lock_joint) && (axis_locks & LOCK_ALL_AXES) != 0;
	const b3Vec3 previous_center = has_linear_lock ? b3Body_GetWorldCenter(body_id) : b3Vec3_zero;
	Box3DShapedObjectImpl3D::set_transform(p_transform);
	if (has_linear_lock && b3LengthSquared(b3Sub(b3Body_GetWorldCenter(body_id), previous_center)) != 0) {
		// An explicit pose edit establishes a new lock position.
		_rebuild_motion_lock_joint();
	}
	kinematic_transform_initialized = mode == PhysicsServer3D::BODY_MODE_KINEMATIC;
}

void Box3DBodyImpl3D::_on_geometry_change() {
	// Direct moves and live fixture edits can introduce a pair of sleepers.
	// Wake the owner, including kinematics skipped by the public sleep setter.
	if (mode != PhysicsServer3D::BODY_MODE_STATIC) {
		cached_sleeping = false;
		b3Body_SetAwake(body_id, true);
	}
}

void Box3DBodyImpl3D::_before_contact_change(bool p_pose_changed, const Box3DShapeInstance3D* p_slot) {
	if (!has_body_id()) {
		return;
	}
	// Static bodies have no awake island of their own. Wake their old
	// touching neighbors before relocating the proxies, even without reports.
	// Only a stable static slot is local: moving bodies can change mass and center.
	const bool stationary = mode == PhysicsServer3D::BODY_MODE_STATIC;
	get_space()->invalidate_body_contact_reports(this, p_pose_changed && stationary, stationary ? p_slot : nullptr);
	// Direct pose writes update proxies without waking the moving island.
	if (p_pose_changed && !stationary && is_sleeping()) {
		_on_geometry_change();
	}
}

void Box3DBodyImpl3D::set_mass(real_t p_mass) {
	if (mass == p_mass) {
		return;
	}
	mass = p_mass;
	_refresh_mass_data();
}

Vector3 Box3DBodyImpl3D::get_inertia() const {
	if (has_body_id()) {
		const b3Matrix3 tensor = b3Body_GetLocalRotationalInertia(body_id);
		return Vector3(tensor.cx.x, tensor.cy.y, tensor.cz.z);
	}
	return inertia;
}

void Box3DBodyImpl3D::set_inertia(const Vector3& p_inertia) {
	const bool custom = p_inertia != Vector3();
	if (inertia == p_inertia && use_custom_inertia == custom) {
		return;
	}
	inertia = p_inertia;
	use_custom_inertia = custom;
	_refresh_mass_data();
}

Vector3 Box3DBodyImpl3D::get_center_of_mass() const {
	if (has_body_id()) {
		return b3_to_godot(b3Body_GetLocalCenter(body_id));
	}
	return center_of_mass_custom;
}

void Box3DBodyImpl3D::set_center_of_mass(const Vector3& p_center) {
	if (use_custom_center_of_mass && center_of_mass_custom == p_center) {
		return;
	}
	center_of_mass_custom = p_center;
	use_custom_center_of_mass = true;
	_refresh_mass_data();
}

void Box3DBodyImpl3D::apply_mass_from_shapes() {
	// Godot's body_reset_mass_properties: inertia and center of mass return to automatic
	// calculation, mass stays explicit. Detached reads (including force lever arms)
	// use the stored values until native shapes provide the automatic properties.
	inertia = Vector3();
	center_of_mass_custom = Vector3();
	use_custom_inertia = false;
	use_custom_center_of_mass = false;
	_refresh_mass_data();
}

void Box3DBodyImpl3D::_refresh_mass_data() {
	if (has_body_id() && (mode == PhysicsServer3D::BODY_MODE_RIGID || mode == PhysicsServer3D::BODY_MODE_RIGID_LINEAR)) {
		// Unlike fixture removal, a mass-only edit preserves the neighbor list.
		get_space()->invalidate_body_contact_reports(this);
		const b3Vec3 previous_center = b3Body_GetLocalCenter(body_id);
		_apply_shape_mass();
		// Contact anchors are relative to the center. Re-solve the sleeping
		// island only when the final center (including overrides) changed.
		if (b3LengthSquared(b3Sub(b3Body_GetLocalCenter(body_id), previous_center)) != 0.0f && is_sleeping()) {
			set_sleeping(false);
		}
	}
}

void Box3DBodyImpl3D::_apply_mass_overrides() {
	if (mode != PhysicsServer3D::BODY_MODE_RIGID && mode != PhysicsServer3D::BODY_MODE_RIGID_LINEAR) {
		return;
	}
	// Scale the freshly computed inertia to Godot's explicit mass (default 1.0),
	// then layer any custom inertia/center on top.
	b3MassData mass_data = b3Body_GetMassData(body_id);
	if (mass_data.mass > 0.0f) {
		const float scale = (float)mass / mass_data.mass;
		mass_data.inertia.cx = b3MulSV(scale, mass_data.inertia.cx);
		mass_data.inertia.cy = b3MulSV(scale, mass_data.inertia.cy);
		mass_data.inertia.cz = b3MulSV(scale, mass_data.inertia.cz);
	}
	mass_data.mass = (float)mass;
	const bool fully_custom_inertia = use_custom_inertia && inertia.x > 0.0 && inertia.y > 0.0 && inertia.z > 0.0;
	if (fully_custom_inertia) {
		// All three values specify a body-space diagonal about the requested center.
		mass_data.inertia = b3Mat3_zero;
		mass_data.inertia.cx.x = (float)inertia.x;
		mass_data.inertia.cy.y = (float)inertia.y;
		mass_data.inertia.cz.z = (float)inertia.z;
	} else {
		if (use_custom_center_of_mass) {
			// Shape-derived inertia is about the natural center. Move it to the
			// requested center before applying any per-axis overrides.
			const b3Vec3 offset = b3Sub(mass_data.center, godot_to_b3(center_of_mass_custom));
			mass_data.inertia = b3AddMM(mass_data.inertia, b3Steiner(mass_data.mass, offset));
		}
		// Each explicit axis is independent, as in Godot's Jolt backend. Keeping
		// its old couplings with a smaller diagonal can make the tensor indefinite.
		// Zero components retain the untouched automatic sub-block.
		if (inertia.x > 0.0 && use_custom_inertia) {
			mass_data.inertia.cx.x = (float)inertia.x;
			mass_data.inertia.cx.y = mass_data.inertia.cy.x = 0.0f;
			mass_data.inertia.cx.z = mass_data.inertia.cz.x = 0.0f;
		}
		if (inertia.y > 0.0 && use_custom_inertia) {
			mass_data.inertia.cy.y = (float)inertia.y;
			mass_data.inertia.cy.x = mass_data.inertia.cx.y = 0.0f;
			mass_data.inertia.cy.z = mass_data.inertia.cz.y = 0.0f;
		}
		if (inertia.z > 0.0 && use_custom_inertia) {
			mass_data.inertia.cz.z = (float)inertia.z;
			mass_data.inertia.cz.x = mass_data.inertia.cx.z = 0.0f;
			mass_data.inertia.cz.y = mass_data.inertia.cy.z = 0.0f;
		}
	}
	if (use_custom_center_of_mass) {
		mass_data.center = godot_to_b3(center_of_mass_custom);
	}
	b3Body_SetMassData(body_id, mass_data);
	if (B3_IS_NON_NULL(motion_lock_joint)) {
		b3Transform frame = b3Joint_GetLocalFrameB(motion_lock_joint);
		if (b3LengthSquared(b3Sub(frame.p, mass_data.center)) != 0) {
			if ((axis_locks & LOCK_ALL_AXES) != 0) {
				_rebuild_motion_lock_joint(); // Recapture the locked world coordinates too.
			} else {
				// An angular-only joint is reused when the first linear lock is enabled.
				// Keep its anchor centered so translation cannot couple to spin.
				frame.p = mass_data.center;
				b3Joint_SetLocalFrameB(motion_lock_joint, frame);
			}
		}
	}
}

void Box3DBodyImpl3D::set_linear_damping(real_t p_damping) {
	linear_damping = p_damping;
	apply_damping_and_gravity(omit_force_integration ? 0.0f : (float)p_damping, native_angular_damping, native_gravity_scale);
	mark_environment_dirty();
}

void Box3DBodyImpl3D::set_linear_damp_mode(BodyDampMode p_mode) {
	if (linear_damp_mode != p_mode) {
		linear_damp_mode = p_mode;
		mark_environment_dirty();
	}
}

void Box3DBodyImpl3D::mark_environment_dirty() {
	if (get_space() != nullptr && !environment_link.in_list()) {
		get_space()->queue_environment(&environment_link);
	}
}

void Box3DBodyImpl3D::set_friction(real_t p_friction) {
	ERR_FAIL_COND(!Math::is_finite(p_friction));
	if (friction == p_friction) {
		return;
	}
	friction = p_friction;
	_update_material();
}

void Box3DBodyImpl3D::set_bounce(real_t p_bounce) {
	ERR_FAIL_COND(!Math::is_finite(p_bounce));
	if (bounce == p_bounce) {
		return;
	}
	bounce = p_bounce;
	_update_material();
}

void Box3DBodyImpl3D::_update_material() {
	if (has_body_id()) {
		get_space()->invalidate_body_contact_reports(this);
		b3Body_SetShapeSurfaceMaterial(body_id, box3d_surface_material((float)friction, (float)bounce));
	}
}

void Box3DBodyImpl3D::set_angular_damping(real_t p_damping) {
	angular_damping = p_damping;
	apply_damping_and_gravity(native_linear_damping, omit_force_integration ? 0.0f : (float)p_damping, native_gravity_scale);
	mark_environment_dirty();
}

void Box3DBodyImpl3D::set_angular_damp_mode(BodyDampMode p_mode) {
	if (angular_damp_mode != p_mode) {
		angular_damp_mode = p_mode;
		mark_environment_dirty();
	}
}

void Box3DBodyImpl3D::set_gravity_scale(real_t p_scale) {
	gravity_scale = p_scale;
	apply_damping_and_gravity(native_linear_damping, native_angular_damping, omit_force_integration ? 0.0f : (float)p_scale);
	mark_environment_dirty();
}

void Box3DBodyImpl3D::set_omit_force_integration(bool p_enabled) {
	if (omit_force_integration == p_enabled) {
		return;
	}
	omit_force_integration = p_enabled;
	_sync_force_integration_settings();
	mark_environment_dirty();
	_update_constant_load();
}

void Box3DBodyImpl3D::_sync_force_integration_settings() {
	apply_damping_and_gravity(omit_force_integration ? 0.0f : (float)linear_damping,
			omit_force_integration ? 0.0f : (float)angular_damping,
			omit_force_integration ? 0.0f : (float)gravity_scale);
}

void Box3DBodyImpl3D::apply_damping_and_gravity(float p_linear, float p_angular, float p_gravity_scale) {
	if (!has_body_id()) {
		return;
	}
	// Native damping also attenuates commanded kinematic velocities. Keep the
	// configured values for the next dynamic mode, but never damp a platform.
	if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC || mode == PhysicsServer3D::BODY_MODE_STATIC) {
		p_linear = 0.0f;
		p_angular = 0.0f;
	}
	if (native_linear_damping != p_linear) {
		b3Body_SetLinearDamping(body_id, p_linear);
		native_linear_damping = p_linear;
	}
	if (native_angular_damping != p_angular) {
		b3Body_SetAngularDamping(body_id, p_angular);
		native_angular_damping = p_angular;
	}
	if (native_gravity_scale != p_gravity_scale) {
		b3Body_SetGravityScale(body_id, p_gravity_scale);
		native_gravity_scale = p_gravity_scale;
	}
}

Vector3 Box3DBodyImpl3D::get_linear_velocity() const {
	if (has_body_id()) {
		return b3_to_godot(b3Body_GetLinearVelocity(body_id));
	}
	return cached_linear_velocity;
}

void Box3DBodyImpl3D::set_linear_velocity(const Vector3& p_velocity) {
	if (mode == PhysicsServer3D::BODY_MODE_STATIC) {
		if (surface_linear_velocity != p_velocity) {
			surface_linear_velocity = p_velocity;
			if (get_space() != nullptr) {
				get_space()->update_surface_velocity(this);
				get_space()->invalidate_body_contact_reports(this, true);
			}
		}
		return;
	}
	stop_target_linear = false;
	kinematic_target_pending = false;
	cached_linear_velocity = mask_axes(p_velocity, axis_locks);
	if (cached_linear_velocity != Vector3()) {
		cached_sleeping = false;
	}
	if (has_body_id()) {
		// Even an unchanged command above supersedes a pending pose. Only a
		// change to the live velocity can invalidate sleeping contact reports.
		if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC && get_linear_velocity() == cached_linear_velocity) {
			return;
		}
		b3Body_SetLinearVelocity(body_id, godot_to_b3(cached_linear_velocity));
	}
	if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC && has_body_id()) {
		get_space()->invalidate_body_contact_reports(this);
	}
}

Vector3 Box3DBodyImpl3D::get_angular_velocity() const {
	if (has_body_id()) {
		return b3_to_godot(b3Body_GetAngularVelocity(body_id));
	}
	return cached_angular_velocity;
}

void Box3DBodyImpl3D::set_angular_velocity(const Vector3& p_velocity) {
	if (mode == PhysicsServer3D::BODY_MODE_STATIC) {
		if (surface_angular_velocity != p_velocity) {
			surface_angular_velocity = p_velocity;
			if (get_space() != nullptr) {
				get_space()->update_surface_velocity(this);
				get_space()->invalidate_body_contact_reports(this, true);
			}
		}
		return;
	}
	stop_target_angular = false;
	kinematic_target_pending = false;
	cached_angular_velocity = mask_axes(p_velocity, _angular_lock_mask());
	if (cached_angular_velocity != Vector3()) {
		kinematic_target_applied = false;
		cached_sleeping = false;
	}
	if (has_body_id()) {
		if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC && get_angular_velocity() == cached_angular_velocity) {
			return;
		}
		b3Body_SetAngularVelocity(body_id, godot_to_b3(cached_angular_velocity));
	}
	if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC && has_body_id()) {
		get_space()->invalidate_body_contact_reports(this);
	}
}

bool Box3DBodyImpl3D::is_sleeping() const {
	if (has_body_id()) {
		return !b3Body_IsAwake(body_id);
	}
	return cached_sleeping;
}

Vector3 Box3DBodyImpl3D::get_velocity_at_position(const Vector3& p_position) const {
	if (!has_body_id()) {
		return Vector3();
	}
	const Vector3 motion = b3_to_godot(b3Body_GetWorldPointVelocity(body_id, godot_to_b3(p_position)));
	if (mode != PhysicsServer3D::BODY_MODE_STATIC) {
		return motion;
	}
	const Vector3 center = b3_to_godot(b3Body_GetWorldCenter(body_id));
	return motion + surface_linear_velocity + surface_angular_velocity.cross(p_position - center);
}

void Box3DBodyImpl3D::set_sleeping(bool p_sleeping) {
	if (mode == PhysicsServer3D::BODY_MODE_STATIC || mode == PhysicsServer3D::BODY_MODE_KINEMATIC) {
		return;
	}
	cached_sleeping = p_sleeping;
	if (p_sleeping) {
		cached_linear_velocity = Vector3();
		cached_angular_velocity = Vector3();
	}
	if (has_body_id()) {
		if (p_sleeping) {
			// SetAwake(false) would also stop moving joint and contact peers.
			b3Body_RequestSleep(body_id);
		} else {
			b3Body_SetAwake(body_id, true);
		}
	}
}

void Box3DBodyImpl3D::set_sleep_enabled(bool p_enabled) {
	sleep_enabled = p_enabled;
	if (!p_enabled) {
		cached_sleeping = false;
	}
	if (has_body_id()) {
		b3Body_EnableSleep(body_id, p_enabled);
	}
}

void Box3DBodyImpl3D::set_sleep_threshold(real_t p_threshold) {
	sleep_threshold = p_threshold;
	if (has_body_id()) {
		b3Body_SetSleepThreshold(body_id, (float)p_threshold);
	}
}

void Box3DBodyImpl3D::set_ccd_enabled(bool p_enabled) {
	ccd_enabled = p_enabled;
	if (has_body_id()) {
		b3Body_SetBullet(body_id, p_enabled);
	}
}

void Box3DBodyImpl3D::set_axis_lock(PhysicsServer3D::BodyAxis p_axis, bool p_lock) {
	const uint32_t axis = uint32_t(p_axis);
	if (!is_body_axis(axis) || get_axis_lock(p_axis) == p_lock) {
		return;
	}
	const int previous_linear_mask = axis_locks & LOCK_ALL_AXES;
	axis_locks = p_lock ? axis_locks | axis : axis_locks & ~axis;
	cached_linear_velocity = mask_axes(cached_linear_velocity, axis_locks);
	cached_angular_velocity = mask_axes(cached_angular_velocity, _angular_lock_mask());
	if (has_body_id()) {
		b3Body_SetFixedRotation(body_id, is_rotation_locked());
		_project_commanded_velocities();
		_update_motion_lock_joint(previous_linear_mask);
	}
	// A live constraint edit must be solved even if the body had settled.
	// This also updates the cached sleep state of a detached rigid body.
	set_sleeping(false);
}

bool Box3DBodyImpl3D::get_axis_lock(PhysicsServer3D::BodyAxis p_axis) const {
	const uint32_t axis = uint32_t(p_axis);
	return is_body_axis(axis) && (axis_locks & axis) != 0;
}

int Box3DBodyImpl3D::_angular_lock_mask() const {
	return mode == PhysicsServer3D::BODY_MODE_RIGID_LINEAR ? LOCK_ALL_AXES : axis_locks >> 3;
}

bool Box3DBodyImpl3D::is_rotation_locked() const {
	return _angular_lock_mask() == LOCK_ALL_AXES;
}

void Box3DBodyImpl3D::_project_commanded_velocities() {
	const int linear_mask = axis_locks & LOCK_ALL_AXES;
	const int angular_mask = _angular_lock_mask();
	if (linear_mask != 0) {
		const Vector3 velocity = get_linear_velocity();
		const Vector3 projected = mask_axes(velocity, linear_mask);
		if (velocity != projected) {
			b3Body_SetLinearVelocity(body_id, godot_to_b3(projected));
		}
	}
	if (angular_mask != 0 && angular_mask != LOCK_ALL_AXES) {
		const Vector3 velocity = get_angular_velocity();
		const Vector3 projected = mask_axes(velocity, angular_mask);
		if (velocity != projected) {
			b3Body_SetAngularVelocity(body_id, godot_to_b3(projected));
		}
	}
}

void Box3DBodyImpl3D::_destroy_motion_lock_joint() {
	if (B3_IS_NON_NULL(motion_lock_joint)) {
		b3DestroyJoint(motion_lock_joint, false);
		motion_lock_joint = b3_nullJointId;
	}
}

void Box3DBodyImpl3D::_rebuild_motion_lock_joint() {
	_destroy_motion_lock_joint();
	_update_motion_lock_joint(0);
}

void Box3DBodyImpl3D::_update_motion_lock_joint(int p_previous_linear_mask) {
	const int linear_mask = axis_locks & LOCK_ALL_AXES;
	const int angular_mask = _angular_lock_mask();
	const bool partial_rotation = angular_mask != 0 && angular_mask != LOCK_ALL_AXES;
	// Kinematic velocities are commanded, not solved; they need no joint.
	if ((mode != PhysicsServer3D::BODY_MODE_RIGID && mode != PhysicsServer3D::BODY_MODE_RIGID_LINEAR) ||
			(linear_mask == 0 && !partial_rotation)) {
		_destroy_motion_lock_joint();
		return;
	}

	if (B3_IS_NULL(motion_lock_joint)) {
		b3MotionLockJointDef def = b3DefaultMotionLockJointDef();
		def.base.bodyIdA = get_space()->get_world_anchor_body();
		def.base.bodyIdB = body_id;
		def.base.localFrameA.p = b3Body_GetLocalPoint(def.base.bodyIdA, b3Body_GetWorldCenter(body_id));
		def.base.localFrameB.p = b3Body_GetLocalCenter(body_id);
		def.base.collideConnected = true;
		def.lockLinearX = (linear_mask & 1) != 0;
		def.lockLinearY = (linear_mask & 2) != 0;
		def.lockLinearZ = (linear_mask & 4) != 0;
		motion_lock_joint = b3CreateMotionLockJoint(get_space()->get_world_id(), &def);
	} else {
		const int new_axes = linear_mask & ~p_previous_linear_mask;
		if (new_axes != 0) {
			// Capture only newly locked coordinates. Resetting the others to the
			// current center would accumulate solver deflection on every edit.
			b3Transform frame = b3Joint_GetLocalFrameA(motion_lock_joint);
			const b3Vec3 center = b3Body_GetLocalPoint(b3Joint_GetBodyA(motion_lock_joint), b3Body_GetWorldCenter(body_id));
			if (new_axes & 1) {
				frame.p.x = center.x;
			}
			if (new_axes & 2) {
				frame.p.y = center.y;
			}
			if (new_axes & 4) {
				frame.p.z = center.z;
			}
			b3Joint_SetLocalFrameA(motion_lock_joint, frame);
		}
		for (int axis = 0; axis < 3; ++axis) {
			b3MotionLockJoint_EnableLinearLock(motion_lock_joint, axis, (linear_mask & (1 << axis)) != 0);
		}
	}
	if (B3_IS_NON_NULL(motion_lock_joint)) {
		// Godot locks world velocity components, not a body's local orientation.
		b3MotionLockJoint_SetAngularVelocityMask(motion_lock_joint, partial_rotation ? angular_mask : 0);
	}
}

void Box3DBodyImpl3D::apply_central_impulse(const Vector3& p_impulse) {
	if (has_body_id() && _is_dynamic() && p_impulse != Vector3()) {
		b3Body_ApplyLinearImpulseToCenter(body_id, godot_to_b3(p_impulse), true);
	}
}

void Box3DBodyImpl3D::apply_impulse(const Vector3& p_impulse, const Vector3& p_position) {
	if (has_body_id() && _is_dynamic() && p_impulse != Vector3()) {
		// p_position is an offset from the body origin in global coordinates, not a local point.
		const Vector3 world_point = get_transform().origin + p_position;
		b3Body_ApplyLinearImpulse(body_id, godot_to_b3(p_impulse), godot_to_b3(world_point), true);
	}
}

void Box3DBodyImpl3D::apply_torque_impulse(const Vector3& p_impulse) {
	if (has_body_id() && _is_dynamic() && p_impulse != Vector3()) {
		b3Body_ApplyAngularImpulse(body_id, godot_to_b3(p_impulse), true);
	}
}

void Box3DBodyImpl3D::apply_central_force(const Vector3& p_force) {
	if (has_body_id() && p_force != Vector3()) {
		applied_force += p_force;
		_queue_applied_load();
	}
}

void Box3DBodyImpl3D::apply_force(const Vector3& p_force, const Vector3& p_position) {
	if (has_body_id() && p_force != Vector3()) {
		applied_force += p_force;
		applied_torque += (p_position - get_transform().basis.xform(get_center_of_mass())).cross(p_force);
		_queue_applied_load();
	}
}

void Box3DBodyImpl3D::apply_torque(const Vector3& p_torque) {
	if (has_body_id() && p_torque != Vector3()) {
		applied_torque += p_torque;
		_queue_applied_load();
	}
}

void Box3DBodyImpl3D::add_constant_central_force(const Vector3& p_force) {
	if (p_force == Vector3()) {
		return;
	}
	constant_force += p_force;
	_update_constant_load();
	set_sleeping(false);
}

void Box3DBodyImpl3D::add_constant_force(const Vector3& p_force, const Vector3& p_position) {
	if (p_force == Vector3()) {
		return;
	}
	// Godot's constant force API allows an off-center application point but stores a
	// single accumulated force+torque pair; approximate by converting to an equivalent
	// force+torque about the center of mass, reapplied while awake.
	constant_force += p_force;
	const Vector3 com_offset = p_position - get_transform().basis.xform(get_center_of_mass());
	constant_torque += com_offset.cross(p_force);
	_update_constant_load();
	set_sleeping(false);
}

void Box3DBodyImpl3D::add_constant_torque(const Vector3& p_torque) {
	if (p_torque == Vector3()) {
		return;
	}
	constant_torque += p_torque;
	_update_constant_load();
	set_sleeping(false);
}

void Box3DBodyImpl3D::set_constant_force(const Vector3& p_force) {
	constant_force = p_force;
	_update_constant_load();
	// Wake on the explicit edit, including a same-value nonzero write. Steady
	// integration stays non-waking so a constant load can settle.
	if (!p_force.is_zero_approx()) {
		set_sleeping(false);
	}
}

void Box3DBodyImpl3D::set_constant_torque(const Vector3& p_torque) {
	constant_torque = p_torque;
	_update_constant_load();
	if (!p_torque.is_zero_approx()) {
		set_sleeping(false);
	}
}

void Box3DBodyImpl3D::set_state_sync_callback(const Callable& p_callable) {
	state_sync_callback = p_callable;
	if (p_callable.is_null() && force_integration_callback.is_null()) {
		state_sync_pending = false;
	}
	if (get_space() != nullptr) {
		get_space()->update_body_callbacks(this);
	}
}

void Box3DBodyImpl3D::set_force_integration_callback(const Callable& p_callable, const Variant& p_userdata) {
	force_integration_callback = p_callable;
	force_integration_userdata = p_userdata;
	if (p_callable.is_null() && state_sync_callback.is_null()) {
		state_sync_pending = false;
	}
	if (get_space() != nullptr) {
		get_space()->update_body_callbacks(this);
	}
}

void Box3DBodyImpl3D::set_max_contacts_reported(int32_t p_count) {
	if (max_contacts_reported != p_count) {
		invalidate_contacts();
	}
	const bool was_reporting = max_contacts_reported > 0;
	max_contacts_reported = p_count;
	if (was_reporting != (p_count > 0)) {
		if (p_count <= 0) {
			contacts.clear();
		}
		if (get_space() != nullptr) {
			get_space()->update_contact_reporting(this);
		}
	}
}

void Box3DBodyImpl3D::invalidate_contacts() {
	contact_snapshot_valid = false;
	if (max_contacts_reported > 0 && get_space() != nullptr) {
		get_space()->queue_contact_refresh(this);
	}
}

void Box3DBodyImpl3D::refresh_contacts() {
	const bool sleeping = (mode == PhysicsServer3D::BODY_MODE_RIGID || mode == PhysicsServer3D::BODY_MODE_RIGID_LINEAR) && is_sleeping();
	const uint64_t revision = get_space()->get_contact_report_revision();
	if (contact_snapshot_valid && contact_snapshot_sleeping && sleeping && contact_snapshot_revision == revision) {
		return;
	}
	contact_snapshot_revision = revision;
	contact_snapshot_sleeping = sleeping;
	contact_snapshot_valid = true;
	contacts.clear();
	// Godot has no separate contact-monitor enable call; max_contacts_reported is the signal.
	if (max_contacts_reported <= 0 || !has_body_id()) {
		return;
	}

	// Each touching native pair contains at least one manifold point (including
	// mesh contacts). The requested point count therefore bounds how many pairs
	// can contribute to the selected prefix; keep truncating within manifolds below.
	const int pair_capacity = MIN(b3Body_GetContactCapacity(body_id), max_contacts_reported);
	if (pair_capacity <= 0) {
		return;
	}

	contact_pairs.resize(pair_capacity);
	const int pair_count = b3Body_GetContactData(body_id, contact_pairs.ptr(), pair_capacity);

	const b3Vec3 self_center = b3Body_GetWorldCenter(body_id);

	for (int i = 0; i < pair_count && (int32_t)contacts.size() < max_contacts_reported; i++) {
		const b3ContactData& pair = contact_pairs[i];
		if (!b3Shape_IsValid(pair.shapeIdA) || !b3Shape_IsValid(pair.shapeIdB)) {
			continue;
		}

		const b3BodyId body_a = b3Shape_GetBody(pair.shapeIdA);
		const b3BodyId body_b = b3Shape_GetBody(pair.shapeIdB);
		auto* object_a = static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(body_a));
		const bool self_is_a = object_a == this;
		const b3BodyId other_id = self_is_a ? body_b : body_a;
		const b3ShapeId self_shape_id = self_is_a ? pair.shapeIdA : pair.shapeIdB;
		const b3ShapeId other_shape_id = self_is_a ? pair.shapeIdB : pair.shapeIdA;

		// Areas share the userData slot as a sibling class, so a static_cast would yield garbage.
		auto* other_object = static_cast<Box3DShapedObjectImpl3D*>(b3Body_GetUserData(other_id));
		auto* other = dynamic_cast<Box3DBodyImpl3D*>(other_object);

		const b3Vec3 other_center = b3Body_GetWorldCenter(other_id);

		// All manifolds in this pair share the same two fixtures. Resolve
		// their current slots once, including after compound shape removals.
		Box3DContactPoint3D contact;
		contact.local_shape = find_shape_index(self_shape_id);
		contact.collider_shape = other_object != nullptr ? other_object->find_shape_index(other_shape_id) : -1;
		if (other != nullptr) {
			contact.collider_rid = other->get_rid();
			contact.collider_instance_id = other->get_instance_id();
		}

		for (int m = 0; m < pair.manifoldCount && (int32_t)contacts.size() < max_contacts_reported; m++) {
			const b3Manifold& manifold = pair.manifolds[m];
			// Godot points the normal from the collider back toward this body, opposite Box3D's A to B.
			contact.local_normal = self_is_a
					? -b3_to_godot(manifold.normal)
					: b3_to_godot(manifold.normal);
			real_t normal_sum = 0.0;
			for (int p = 0; p < manifold.pointCount; ++p) {
				normal_sum += manifold.points[p].totalNormalImpulse;
			}
			const Vector3 friction = b3_to_godot(manifold.totalFrictionImpulse) * (self_is_a ? -1.0f : 1.0f);

			for (int p = 0; p < manifold.pointCount && (int32_t)contacts.size() < max_contacts_reported; p++) {
				const b3ManifoldPoint& point = manifold.points[p];

				// Anchors are relative to each body's center of mass.
				const b3Vec3 self_point = b3Add(self_center, self_is_a ? point.anchorA : point.anchorB);
				const b3Vec3 other_point = b3Add(other_center, self_is_a ? point.anchorB : point.anchorA);

				contact.local_position = b3_to_godot(self_point);
				// totalNormalImpulse covers every sub-step; normalImpulse is only the last.
				// Native friction acts at the manifold center, not separately at
				// every point. Distribute once by support weight to preserve the sum.
				const real_t weight = normal_sum > 0.0 ? point.totalNormalImpulse / normal_sum : 1.0 / manifold.pointCount;
				contact.impulse = contact.local_normal * (real_t)point.totalNormalImpulse + friction * weight;
				contact.local_velocity = get_velocity_at_position(contact.local_position);
				contact.collider_position = b3_to_godot(other_point);
				if (other != nullptr) {
					contact.collider_velocity = other->get_velocity_at_position(contact.collider_position);
				}
				contacts.push_back(contact);
			}
		}
	}
}

void Box3DBodyImpl3D::_queue_pre_step() {
	if (get_space() != nullptr && pre_step_index == UINT32_MAX) {
		get_space()->queue_pre_step(this);
	}
}

void Box3DBodyImpl3D::_queue_applied_load() {
	if (_is_dynamic()) {
		b3Body_SetAwake(body_id, true);
	} else if (applied_force == Vector3() && applied_torque == Vector3()) {
		return;
	}
	// A frozen body can thaw before the next step. Consume its one-shot
	// load on that step without waking an immovable support and its riders.
	_queue_pre_step();
}

void Box3DBodyImpl3D::_update_constant_load() {
	if (get_space() != nullptr) {
		get_space()->update_constant_load(this);
	}
}

bool Box3DBodyImpl3D::_has_constant_load() const {
	return _is_dynamic() && !omit_force_integration && (constant_force != Vector3() || constant_torque != Vector3());
}

void Box3DBodyImpl3D::_apply_forces() {
	if (!_is_dynamic() || omit_force_integration || is_sleeping()) {
		return;
	}
	const Vector3 total_force = applied_force + constant_force;
	const Vector3 total_torque = applied_torque + constant_torque;
	if (total_force != Vector3()) {
		b3Body_ApplyForceToCenter(body_id, godot_to_b3(total_force), false);
	}
	if (total_torque != Vector3()) {
		b3Body_ApplyTorque(body_id, godot_to_b3(total_torque), false);
	}
}

void Box3DBodyImpl3D::_drive_kinematic_target(float p_step) {
	// Kinematic bodies have their center at the origin. Project locked axes
	// before limiting speed so an unreachable component cannot keep us queued.
	const b3Transform from = b3Body_GetTransform(body_id);
	const b3Transform to = godot_to_b3_transform(kinematic_target);
	const float inv_step = 1.0f / p_step;
	Vector3 linear = mask_axes(b3_to_godot(b3Sub(to.p, from.p)) * inv_step, axis_locks);
	const Vector3 requested_angular = target_rotation_step(from.q, to.q) * inv_step;
	Vector3 angular = mask_axes(requested_angular, _angular_lock_mask());

	// Bound the velocity seen by contacts too. Recompute from the actual pose
	// next tick only if capped; never teleport or retry ordinary round-off.
	const bool linear_capped = limit_target_velocity(linear, b3World_GetMaximumLinearSpeed(get_space()->get_world_id()));
	const bool angular_capped = limit_target_velocity(angular, B3_MAX_ROTATION * inv_step);
	kinematic_target_pending = linear_capped || angular_capped;
	kinematic_target_applied = !kinematic_target_pending && angular == requested_angular;
	b3Body_SetLinearVelocity(body_id, godot_to_b3(linear));
	b3Body_SetAngularVelocity(body_id, godot_to_b3(angular));
	stop_target_linear = linear != Vector3();
	stop_target_angular = angular != Vector3();
}

bool Box3DBodyImpl3D::pre_step() {
	if (mode == PhysicsServer3D::BODY_MODE_KINEMATIC && _has_target_work()) {
		// Invalidate on the actual velocity update, including the stop tick.
		get_space()->invalidate_body_contact_reports(this);
		if (kinematic_target_pending) {
			if (get_space()->get_last_step() > 0.0f) {
				_drive_kinematic_target(get_space()->get_last_step());
			}
		} else {
			if (stop_target_linear) {
				b3Body_SetLinearVelocity(body_id, b3Vec3_zero);
			}
			if (stop_target_angular) {
				b3Body_SetAngularVelocity(body_id, b3Vec3_zero);
			}
			stop_target_linear = stop_target_angular = false;
		}
	}
	_apply_forces();
	applied_force = Vector3();
	applied_torque = Vector3();
	return _has_target_work();
}
