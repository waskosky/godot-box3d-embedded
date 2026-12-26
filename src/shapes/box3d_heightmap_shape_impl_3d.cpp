#include "box3d_heightmap_shape_impl_3d.hpp"

#include "../misc/type_conversions.hpp"

#include <box3d/collision.h>
#include <godot_cpp/templates/local_vector.hpp>

#include <algorithm>
#include <limits>

namespace {
bool same_height_samples(const PackedFloat32Array& p_a, const PackedFloat32Array& p_b) {
	const int64_t size = p_a.size();
	if (size != p_b.size()) {
		return false;
	}
	const float* a = p_a.ptr();
	const float* b = p_b.ptr();
	if (a != b) {
		for (int64_t i = 0; i < size; ++i) {
			if (a[i] != b[i] && !(Math::is_nan(a[i]) && Math::is_nan(b[i]))) {
				return false;
			}
		}
	}
	return true;
}

// Only the interior of a run of identical complete lines can disappear.
// Between equal rows the surface varies only in X, and vice versa. Keeping
// both ends of each run preserves every slope and leaves no T-junctions.
void retain_grid_lines(LocalVector<int>& r_lines, const float* p_samples, int p_count, int p_length,
		int p_line_stride, int p_sample_stride) {
	r_lines.reserve(p_count);
	r_lines.push_back(0);
	bool previous_equal = false;
	for (int i = 0; i < p_count - 1; ++i) {
		const float* line = p_samples + i * p_line_stride;
		bool equal = true;
		for (int j = 0; j < p_length; ++j) {
			const int index = j * p_sample_stride;
			if (line[index] != line[index + p_line_stride] || !Math::is_finite(line[index])) {
				equal = false;
				break;
			}
		}
		if (i > 0 && !(previous_equal && equal)) {
			r_lines.push_back(i);
		}
		previous_equal = equal;
	}
	r_lines.push_back(p_count - 1);
}
} // namespace

Box3DHeightMapShapeImpl3D::~Box3DHeightMapShapeImpl3D() {
	_clear_mesh();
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

	PackedFloat32Array new_heights;
	if (maybe_heights.get_type() == Variant::PACKED_FLOAT64_ARRAY) {
		const PackedFloat64Array heights64 = maybe_heights;
		new_heights.resize(heights64.size());
		if (!heights64.is_empty()) {
			std::copy_n(heights64.ptr(), heights64.size(), new_heights.ptrw());
		}
	} else {
		new_heights = maybe_heights;
	}

	const int new_width = maybe_width;
	const int new_depth = maybe_depth;
	if (width != new_width || depth != new_depth || !same_height_samples(heights, new_heights)) {
		change_geometry([&] {
			width = new_width;
			depth = new_depth;
			heights = new_heights;
			_clear_mesh();
		});
	}
}

void Box3DHeightMapShapeImpl3D::_clear_mesh() {
	if (b3MeshData* old = mesh.exchange(nullptr)) {
		b3DestroyMesh(old);
	}
}

const b3MeshData* Box3DHeightMapShapeImpl3D::get_mesh() const {
	// Multiple readers can share the immutable result. As with the underlying
	// sample buffer, owner detachment must precede edits or destruction.
	b3MeshData* cached = mesh.load(std::memory_order_acquire);
	if (cached != nullptr) {
		return cached;
	}
	b3MeshData* created = build_mesh(Transform3D());
	if (created == nullptr || mesh.compare_exchange_strong(cached, created, std::memory_order_acq_rel)) {
		return created;
	}
	b3DestroyMesh(created);
	return cached;
}

AABB Box3DHeightMapShapeImpl3D::get_aabb() const {
	const b3MeshData* data = get_mesh();
	return data ? b3_to_godot(data->bounds) : AABB();
}

bool Box3DHeightMapShapeImpl3D::is_grid_basis(const Basis& p_basis) {
	return p_basis.is_finite() && p_basis[0].x > 0 && p_basis[2].z > 0 &&
			p_basis[0] == Vector3(p_basis[0].x, 0, 0) && p_basis[1] == Vector3(0, 1, 0) &&
			p_basis[2] == Vector3(0, 0, p_basis[2].z);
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
	LocalVector<int> columns;
	LocalVector<int> rows;
	if (is_grid_basis(p_transform.basis)) {
		retain_grid_lines(columns, values, width, depth, 1, width);
		retain_grid_lines(rows, values, depth, width, width, 1);
	}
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
	const int nz = rows.is_empty() ? depth : (int)rows.size();
	const int nx = columns.is_empty() ? width : (int)columns.size();
	for (int z = 0; z < nz - 1; ++z) {
		const int top = (rows.is_empty() ? z : rows[z]) * width;
		const int bottom = (rows.is_empty() ? z + 1 : rows[z + 1]) * width;
		for (int x = 0; x < nx - 1; ++x) {
			const int left = columns.is_empty() ? x : columns[x];
			const int right = columns.is_empty() ? x + 1 : columns[x + 1];
			add_triangle(top + left, top + right, bottom + left);
			add_triangle(top + right, bottom + right, bottom + left);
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
	// Only a complete axis-aligned grid has two successive faces per cell
	// in X/Z order. Keep the ordinary tree for holes and rotated copies.
	if (!columns.is_empty() && def.triangleCount == 2 * (nx - 1) * (nz - 1)) {
		return b3CreateStructuredMesh(&def, nx - 1);
	}
	return b3CreateMesh(&def, nullptr, 0);
}
