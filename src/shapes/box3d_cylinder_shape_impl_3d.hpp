#pragma once

#include "box3d_shape_impl_3d.hpp"
#include <box3d/types.h>

class Box3DCylinderShapeImpl3D final : public Box3DShapeImpl3D {
public:
	static constexpr int HULL_SIDES = 24;
	~Box3DCylinderShapeImpl3D() override;
	b3HullData* acquire_fixture_hull();
	void release_fixture_hull(b3HullData* p_hull) const;

	ShapeType get_type() const override { return PhysicsServer3D::SHAPE_CYLINDER; }

	Variant get_data() const override;

	void set_data(const Variant& p_data) override;

	AABB get_aabb() const override;

	real_t get_radius() const { return radius; }

	real_t get_height() const { return height; }

private:
	// Only the serialized fixture-mutation path uses this cache. Direct-space
	// query threads retain their own shape proxy; there is no global lookup.
	b3HullData* fixture_hull = nullptr;
	void _clear_fixture_hull();

	real_t radius = 0.5;
	real_t height = 2.0;
};
