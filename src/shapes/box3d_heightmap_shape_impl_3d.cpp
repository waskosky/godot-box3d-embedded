#include "box3d_heightmap_shape_impl_3d.hpp"

#include "../misc/type_conversions.hpp"

#include <box3d/collision.h>
#include <godot_cpp/templates/local_vector.hpp>

#include <algorithm>
#include <limits>

Box3DHeightMapShapeImpl3D::~Box3DHeightMapShapeImpl3D() {
	if (mesh != nullptr) {
		b3DestroyMesh(mesh);
		mesh = nullptr;
	}
}

Variant Box3DHeightMapShapeImpl3D::get_data() const {
	Dictionary data;
	data["width"] = width;
	data["depth"] = depth;
	data["heights"] = heights;
	return data;
}

void Box3DHeightMapShapeImpl3D::set_data(const Variant& p_data) {
	ERR_FAIL_COND(p_data.get_type() != Variant::DICTIONARY);

	const Dictionary data = p_data;

	const Variant maybe_heights = data.get("heights", Variant());
	ERR_FAIL_COND(maybe_heights.get_type() != Variant::PACKED_FLOAT32_ARRAY && maybe_heights.get_type() != Variant::PACKED_FLOAT64_ARRAY);

	const Variant maybe_width = data.get("width", Variant());
	ERR_FAIL_COND(maybe_width.get_type() != Variant::INT);

	const Variant maybe_depth = data.get("depth", Variant());
	ERR_FAIL_COND(maybe_depth.get_type() != Variant::INT);

	if (maybe_heights.get_type() == Variant::PACKED_FLOAT64_ARRAY) {
		const PackedFloat64Array heights64 = maybe_heights;
		heights.resize(heights64.size());
		for (int i = 0; i < heights64.size(); i++) {
			heights.set(i, (float)heights64[i]);
		}
	} else {
		heights = maybe_heights;
	}

	width = maybe_width;
	depth = maybe_depth;

	_rebuild();
}

void Box3DHeightMapShapeImpl3D::_rebuild() {
	if (mesh != nullptr) {
		b3DestroyMesh(mesh);
	}
	mesh = build_mesh(Transform3D());
}

AABB Box3DHeightMapShapeImpl3D::get_aabb() const {
	return mesh ? b3_to_godot(mesh->bounds) : AABB();
}

b3MeshData* Box3DHeightMapShapeImpl3D::build_mesh(const Transform3D& p_transform) const {
	const int64_t samples = int64_t(width) * depth;
	if (width < 2 || depth < 2 || heights.size() != samples || samples > std::numeric_limits<int32_t>::max()) {
		return nullptr;
	}
	const int64_t cells = int64_t(width - 1) * (depth - 1);
	if (cells > std::numeric_limits<int32_t>::max() / 6) {
		return nullptr; // Box3D uses int for its triangle index buffer size.
	}
	const float* values = heights.ptr();
	const real_t half_x = (real_t)(width - 1) * 0.5;
	const real_t half_z = (real_t)(depth - 1) * 0.5;
	LocalVector<int32_t> vertex_ids;
	vertex_ids.resize((uint32_t)samples);
	std::fill_n(vertex_ids.ptr(), vertex_ids.size(), -1);
	LocalVector<b3Vec3> vertices;
	LocalVector<int32_t> indices;
	auto vertex_id = [&](int32_t sample) {
		int32_t& id = vertex_ids[sample];
		if (id < 0) {
			id = (int32_t)vertices.size();
			Vector3 point(sample % width - half_x, values[sample], sample / width - half_z);
			vertices.push_back(godot_to_b3(p_transform.xform(point)));
		}
		return id;
	};
	auto add_triangle = [&](int32_t a, int32_t b, int32_t c) {
		if (Math::is_finite(values[a]) && Math::is_finite(values[b]) && Math::is_finite(values[c])) {
			const int32_t first = vertex_id(a);
			const int32_t second = vertex_id(b);
			const int32_t third = vertex_id(c);
			// Keep Godot's cell diagonal, reversing its winding for Box3D.
			indices.push_back(first);
			indices.push_back(third);
			indices.push_back(second);
		}
	};
	for (int z = 0; z < depth - 1; z++) {
		for (int x = 0; x < width - 1; x++) {
			const int a = z * width + x;
			add_triangle(a, a + 1, a + width);
			add_triangle(a + 1, a + width + 1, a + width);
		}
	}
	if (indices.is_empty()) {
		return nullptr;
	}
	b3MeshDef def{};
	def.vertices = vertices.ptr();
	def.vertexCount = (int)vertices.size();
	def.indices = indices.ptr();
	def.triangleCount = (int)(indices.size() / 3);
	def.identifyEdges = true;
	return b3CreateMesh(&def, nullptr, 0);
}
