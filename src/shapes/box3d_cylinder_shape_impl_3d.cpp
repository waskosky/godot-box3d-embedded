#include "box3d_cylinder_shape_impl_3d.hpp"
#include <box3d/box3d.h>

Box3DCylinderShapeImpl3D::~Box3DCylinderShapeImpl3D() {
	_clear_fixture_hull();
}

void Box3DCylinderShapeImpl3D::_clear_fixture_hull() {
	if (fixture_hull != nullptr) {
		b3DestroyHull(fixture_hull);
		fixture_hull = nullptr;
	}
}

b3ShapeId Box3DCylinderShapeImpl3D::create_fixture(b3BodyId p_body, const b3ShapeDef& p_def, b3Transform p_local) {
	b3HullData* hull = fixture_hull;
	if (hull == nullptr) {
		hull = b3CreateCylinder((float)height, (float)radius, -0.5f * (float)height, HULL_SIDES);
		ERR_FAIL_NULL_V(hull, b3_nullShapeId);
		// Keep an extra source hull only for an actually shared RID. Reattaching
		// a lone fixture is not sharing; repeated slots on one owner are.
		const uint32_t owners = owner_ref_counts.size();
		if (owners > 1 || (owners == 1 && owner_ref_counts.begin()->value > 1)) {
			fixture_hull = hull;
		}
	}
	const b3ShapeId id = b3CreateTransformedHullShape(p_body, &p_def, hull, p_local, b3Vec3{1.0f, 1.0f, 1.0f});
	if (hull != fixture_hull) {
		b3DestroyHull(hull);
	}
	return id;
}

Variant Box3DCylinderShapeImpl3D::get_data() const {
	Dictionary data;
	data["radius"] = radius;
	data["height"] = height;
	return data;
}

void Box3DCylinderShapeImpl3D::set_data(const Variant& p_data) {
	ERR_FAIL_COND(p_data.get_type() != Variant::DICTIONARY);
	const Dictionary data = p_data;
	ERR_FAIL_COND(!data.has("radius"));
	ERR_FAIL_COND(!data.has("height"));
	const real_t new_radius = data["radius"];
	const real_t new_height = data["height"];
	if (radius != new_radius || height != new_height) {
		change_geometry([&] {
			_clear_fixture_hull();
			radius = new_radius;
			height = new_height;
		});
	}
}

AABB Box3DCylinderShapeImpl3D::get_aabb() const {
	const Vector3 half(radius, height * 0.5, radius);
	return AABB(-half, half * 2.0);
}
