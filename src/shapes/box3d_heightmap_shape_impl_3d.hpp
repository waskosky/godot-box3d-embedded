#pragma once

#include "box3d_shape_impl_3d.hpp"

#include <godot_cpp/variant/packed_float32_array.hpp>

#include <box3d/types.h>

// Godot centers the grid on its shape origin. Box3D's height-field API only creates
// corner-origin fixtures without a local transform, so use a centered static mesh.
// Identity attachments share a mesh on demand. Transformed attachments build
// only the geometry they own, directly from the original samples.
class Box3DHeightMapShapeImpl3D final : public Box3DShapeImpl3D {
public:
	~Box3DHeightMapShapeImpl3D() override;

	ShapeType get_type() const override { return PhysicsServer3D::SHAPE_HEIGHTMAP; }

	bool is_backface_collision_enabled() const override { return true; }

	Variant get_data() const override;

	void set_data(const Variant& p_data) override;

	AABB get_aabb() const override;

	const b3MeshData* get_mesh() const;

	static bool is_grid_basis(const Basis& p_basis);

	b3MeshData* build_mesh(const Transform3D& p_transform) const;

	int get_width() const { return width; }

	int get_depth() const { return depth; }

private:
	void _clear_mesh();

	PackedFloat32Array heights;
	int width = 0;
	int depth = 0;
	mutable std::atomic<b3MeshData*> mesh{nullptr};
};
