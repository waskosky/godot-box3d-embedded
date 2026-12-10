#include "box3d_physics_direct_body_state_3d.hpp"

#include "../misc/type_conversions.hpp"
#include "../spaces/box3d_physics_direct_space_state_3d.hpp"
#include "../spaces/box3d_space_3d.hpp"
#include "box3d_body_impl_3d.hpp"

#include <box3d/box3d.h>

Vector3 Box3DPhysicsDirectBodyState3D::_get_total_gravity() const {
	Box3DSpace3D* space = body->get_space();
	if (space == nullptr) {
		return Vector3();
	}
	const Box3DSpace3D::AreaOverrides overrides = space->compute_area_overrides(body);
	Vector3 gravity = overrides.gravity;
	if (!overrides.replaces_world_gravity) {
		gravity += space->get_uniform_gravity();
	}
	return gravity * (float)body->get_gravity_scale();
}

double Box3DPhysicsDirectBodyState3D::_get_total_angular_damp() const {
	Box3DSpace3D* space = body->get_space();
	if (space == nullptr) {
		return body->get_angular_damping();
	}
	return space->compute_area_overrides(body).angular_damp;
}

double Box3DPhysicsDirectBodyState3D::_get_total_linear_damp() const {
	Box3DSpace3D* space = body->get_space();
	if (space == nullptr) {
		return body->get_linear_damping();
	}
	return space->compute_area_overrides(body).linear_damp;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_center_of_mass() const {
	// Godot expects an offset from the body origin, expressed in world axes.
	return body->get_transform().basis.xform(body->get_center_of_mass());
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_center_of_mass_local() const {
	return body->get_center_of_mass();
}

void Box3DPhysicsDirectBodyState3D::_get_principal_inertia(Basis& r_local_axes, Vector3& r_inverse) const {
	r_local_axes = Basis();
	r_inverse = Vector3();
	// The local physical tensor is retained for unlock; it is not the
	// effective inverse tensor when Box3D's fixed-rotation flag is set.
	if (body->get_mode() != PhysicsServer3D::BODY_MODE_RIGID || body->is_rotation_locked()) {
		return;
	}
	Basis tensor;
	if (body->has_body_id()) {
		const b3Matrix3 native = b3Body_GetLocalRotationalInertia(body->get_body_id());
		// Native Box3D uses a zero inverse tensor for a singular inertia.
		if (b3Det(native) <= 0.0f) {
			return;
		}
		tensor = Basis(b3_to_godot(native.cx), b3_to_godot(native.cy), b3_to_godot(native.cz));
	} else {
		tensor = Basis::from_scale(body->get_inertia());
	}
	// Normalize before Jacobi's absolute stopping threshold so small bodies
	// retain their off-diagonal terms too. This is not on the state-sync path.
	const Vector3 diagonal = tensor.get_main_diagonal();
	const real_t scale = diagonal[diagonal.max_axis_index()];
	if (scale <= 0.0) {
		return;
	}
	tensor = tensor * (1.0 / scale);
	r_local_axes = tensor.diagonalize().transposed();
	const Vector3 moments = tensor.get_main_diagonal() * scale;
	r_inverse = Vector3(moments.x > 0.0 ? 1.0 / moments.x : 0.0,
			moments.y > 0.0 ? 1.0 / moments.y : 0.0,
			moments.z > 0.0 ? 1.0 / moments.z : 0.0);
}

Basis Box3DPhysicsDirectBodyState3D::_get_principal_inertia_axes() const {
	Basis local_axes;
	Vector3 inverse;
	_get_principal_inertia(local_axes, inverse);
	return body->get_transform().basis * local_axes;
}

double Box3DPhysicsDirectBodyState3D::_get_inverse_mass() const {
	if (body->has_body_id()) {
		return b3Body_GetInverseMass(body->get_body_id());
	}
	if (body->get_mode() == PhysicsServer3D::BODY_MODE_STATIC || body->get_mode() == PhysicsServer3D::BODY_MODE_KINEMATIC) {
		return 0.0;
	}
	const real_t mass = body->get_mass();
	return mass > 0.0 ? 1.0 / mass : 0.0;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_inverse_inertia() const {
	Basis local_axes;
	Vector3 inverse;
	_get_principal_inertia(local_axes, inverse);
	return inverse;
}

Basis Box3DPhysicsDirectBodyState3D::_get_inverse_inertia_tensor() const {
	if (body->has_body_id()) {
		// Box3D already maintains the complete world tensor, including compound
		// off-diagonal terms. Ordinary RigidBody3D synchronization needs only this read.
		const b3Matrix3 tensor = b3Body_GetWorldInverseRotationalInertia(body->get_body_id());
		return Basis(b3_to_godot(tensor.cx), b3_to_godot(tensor.cy), b3_to_godot(tensor.cz));
	}
	const Basis axes = _get_principal_inertia_axes();
	Basis diagonal;
	diagonal.scale(_get_inverse_inertia());
	return axes * diagonal * axes.transposed();
}

void Box3DPhysicsDirectBodyState3D::_set_linear_velocity(const Vector3& p_velocity) {
	body->set_linear_velocity(p_velocity);
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_linear_velocity() const {
	return body->get_linear_velocity();
}

void Box3DPhysicsDirectBodyState3D::_set_angular_velocity(const Vector3& p_velocity) {
	body->set_angular_velocity(p_velocity);
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_angular_velocity() const {
	return body->get_angular_velocity();
}

void Box3DPhysicsDirectBodyState3D::_set_transform(const Transform3D& p_transform) {
	body->set_transform(p_transform);
}

Transform3D Box3DPhysicsDirectBodyState3D::_get_transform() const {
	return body->get_transform();
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_velocity_at_local_position(const Vector3& p_local_position) const {
	if (!body->has_body_id()) {
		return Vector3();
	}
	// Godot passes a world-axis offset from the body origin, not a body-space
	// point. Rotating it again gives the wrong tangential platform velocity.
	const Vector3 world_point = body->get_transform().origin + p_local_position;
	return body->get_velocity_at_position(world_point);
}

void Box3DPhysicsDirectBodyState3D::_apply_central_impulse(const Vector3& p_impulse) {
	body->apply_central_impulse(p_impulse);
}

void Box3DPhysicsDirectBodyState3D::_apply_impulse(const Vector3& p_impulse, const Vector3& p_position) {
	body->apply_impulse(p_impulse, p_position);
}

void Box3DPhysicsDirectBodyState3D::_apply_torque_impulse(const Vector3& p_impulse) {
	body->apply_torque_impulse(p_impulse);
}

void Box3DPhysicsDirectBodyState3D::_apply_central_force(const Vector3& p_force) {
	body->apply_central_force(p_force);
}

void Box3DPhysicsDirectBodyState3D::_apply_force(const Vector3& p_force, const Vector3& p_position) {
	body->apply_force(p_force, p_position);
}

void Box3DPhysicsDirectBodyState3D::_apply_torque(const Vector3& p_torque) {
	body->apply_torque(p_torque);
}

void Box3DPhysicsDirectBodyState3D::_add_constant_central_force(const Vector3& p_force) {
	body->add_constant_central_force(p_force);
}

void Box3DPhysicsDirectBodyState3D::_add_constant_force(const Vector3& p_force, const Vector3& p_position) {
	body->add_constant_force(p_force, p_position);
}

void Box3DPhysicsDirectBodyState3D::_add_constant_torque(const Vector3& p_torque) {
	body->add_constant_torque(p_torque);
}

void Box3DPhysicsDirectBodyState3D::_set_constant_force(const Vector3& p_force) {
	body->set_constant_force(p_force);
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_constant_force() const {
	return body->get_constant_force();
}

void Box3DPhysicsDirectBodyState3D::_set_constant_torque(const Vector3& p_torque) {
	body->set_constant_torque(p_torque);
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_constant_torque() const {
	return body->get_constant_torque();
}

void Box3DPhysicsDirectBodyState3D::_set_sleep_state(bool p_enabled) {
	body->set_sleeping(p_enabled);
}

bool Box3DPhysicsDirectBodyState3D::_is_sleeping() const {
	return body->is_sleeping();
}

int32_t Box3DPhysicsDirectBodyState3D::_get_contact_count() const {
	return (int32_t)body->get_contacts().size();
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_contact_local_position(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), Vector3());
	return contacts[p_index].local_position;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_contact_local_normal(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), Vector3());
	return contacts[p_index].local_normal;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_contact_impulse(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), Vector3());
	return contacts[p_index].impulse;
}

int32_t Box3DPhysicsDirectBodyState3D::_get_contact_local_shape(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), -1);
	return contacts[p_index].local_shape;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_contact_local_velocity_at_position(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), Vector3());
	return contacts[p_index].local_velocity;
}

RID Box3DPhysicsDirectBodyState3D::_get_contact_collider(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), RID());
	return contacts[p_index].collider_rid;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_contact_collider_position(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), Vector3());
	return contacts[p_index].collider_position;
}

uint64_t Box3DPhysicsDirectBodyState3D::_get_contact_collider_id(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V_MSG(p_index, (int32_t)contacts.size(), 0, "Contact index out of range.");
	return contacts[p_index].collider_instance_id;
}

Object* Box3DPhysicsDirectBodyState3D::_get_contact_collider_object(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), nullptr);
	const uint64_t instance_id = contacts[p_index].collider_instance_id;
	if (instance_id == 0) {
		return nullptr;
	}
	return ObjectDB::get_instance(instance_id);
}

int32_t Box3DPhysicsDirectBodyState3D::_get_contact_collider_shape(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), -1);
	return contacts[p_index].collider_shape;
}

Vector3 Box3DPhysicsDirectBodyState3D::_get_contact_collider_velocity_at_position(int32_t p_index) const {
	const LocalVector<Box3DContactPoint3D>& contacts = body->get_contacts();
	ERR_FAIL_INDEX_V(p_index, (int32_t)contacts.size(), Vector3());
	return contacts[p_index].collider_velocity;
}

double Box3DPhysicsDirectBodyState3D::_get_step() const {
	if (body->get_space() != nullptr) {
		return body->get_space()->get_last_step();
	}
	return 0.0;
}

void Box3DPhysicsDirectBodyState3D::_integrate_forces() {
	const real_t step = _get_step();
	Vector3 linear_velocity = _get_linear_velocity() + _get_total_gravity() * step;
	Vector3 angular_velocity = _get_angular_velocity();

	const real_t linear_damp = MAX(0.0, 1.0 - step * _get_total_linear_damp());
	const real_t angular_damp = MAX(0.0, 1.0 - step * _get_total_angular_damp());
	linear_velocity *= linear_damp;
	angular_velocity *= angular_damp;

	_set_linear_velocity(linear_velocity);
	_set_angular_velocity(angular_velocity);
}

PhysicsDirectSpaceState3D* Box3DPhysicsDirectBodyState3D::_get_space_state() {
	if (body->get_space() != nullptr) {
		return body->get_space()->get_direct_state();
	}
	return nullptr;
}
