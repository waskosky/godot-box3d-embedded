#include "box3d_concave_polygon_shape_impl_3d.hpp"

#include "../misc/type_conversions.hpp"
#include "../objects/box3d_shaped_object_impl_3d.hpp"

#include <box3d/collision.h>
#include <godot_cpp/templates/hash_set.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/variant/vector3i.hpp>

namespace {
// Keep the first index for each exact key. The set stores entries contiguously
// and returns the existing entry on duplicate insertion.
template <typename T>
struct MeshEntry {
	T key;
	int32_t index = -1;

	static uint32_t hash(const MeshEntry& p_entry) {
		return HashMapHasherDefault::hash(p_entry.key);
	}

	bool operator==(const MeshEntry& p_other) const {
		return HashMapComparatorDefault<T>::compare(key, p_other.key);
	}
};

template <typename T>
using MeshIndex = HashSet<MeshEntry<T>, MeshEntry<T>>;
} // namespace

Box3DConcavePolygonShapeImpl3D::~Box3DConcavePolygonShapeImpl3D() {
	if (mesh != nullptr) {
		b3DestroyMesh(mesh);
		mesh = nullptr;
	}
}

Variant Box3DConcavePolygonShapeImpl3D::get_data() const {
	Dictionary data;
	data["faces"] = faces;
	data["backface_collision"] = backface_collision;
	return data;
}

void Box3DConcavePolygonShapeImpl3D::set_data(const Variant& p_data) {
	PackedVector3Array new_faces;
	bool new_backface_collision = false;
	if (p_data.get_type() == Variant::DICTIONARY) {
		const Dictionary data = p_data;
		ERR_FAIL_COND(!data.has("faces"));
		new_faces = data["faces"];
		new_backface_collision = data.get("backface_collision", false);
	} else {
		ERR_FAIL_COND(p_data.get_type() != Variant::PACKED_VECTOR3_ARRAY);
		new_faces = p_data;
	}
	if (faces != new_faces) {
		// Detach under the old flag and reattach under the new one.
		change_geometry([&] {
			faces = new_faces;
			backface_collision = new_backface_collision;
			_rebuild_mesh();
		});
	} else if (backface_collision != new_backface_collision) {
		// Only the ray pass changes. Preserve fixtures, contacts and sleep.
		backface_collision = new_backface_collision;
		for (const auto& entry : owner_ref_counts) {
			entry.key->shape_backfaces_changed(this, backface_collision);
		}
	}
}

b3MeshData* Box3DConcavePolygonShapeImpl3D::build_mesh(
		const PackedVector3Array& p_faces,
		const Transform3D& p_transform,
		LocalVector<int32_t>* p_input_faces) {
	if (p_input_faces != nullptr) {
		p_input_faces->clear();
	}
	const int face_count = p_faces.size();
	if (face_count < 3 || face_count % 3 != 0) {
		return nullptr;
	}

	const int triangle_count = face_count / 3;
	const Vector3* face_vertices = p_faces.ptr();

	LocalVector<b3Vec3> vertices;
	LocalVector<int32_t> indices;
	indices.resize(face_count);
	{
		// Index the untransformed points so adjacent faces share exact vertices
		// even on baked attachments. Release the table before building the BVH.
		MeshIndex<Vector3> shared_vertices;
		for (int i = 0; i < face_count; i++) {
			const Vector3& vertex = face_vertices[i];
			const int32_t next = (int32_t)vertices.size();
			const int32_t index = shared_vertices.insert({vertex, next})->index;
			if (index == next) {
				vertices.push_back(godot_to_b3(p_transform.xform(vertex)));
			}
			indices[i] = index;
		}
	}

	// Box3D meshes use the opposite winding order to Godot's concave shapes.
	for (int t = 0; t < triangle_count; t++) {
		const int32_t second = indices[t * 3 + 1];
		indices[t * 3 + 1] = indices[t * 3 + 2];
		indices[t * 3 + 2] = second;
	}

	b3MeshDef def = {};
	def.vertices = vertices.ptr();
	def.indices = indices.ptr();
	def.materialIndices = nullptr;
	def.weldTolerance = 0.0f;
	def.vertexCount = (int32_t)vertices.size();
	def.triangleCount = triangle_count;
	def.weldVertices = false;
	def.useMedianSplit = false;
	def.identifyEdges = true;

	b3MeshData* result = b3CreateMesh(&def, nullptr, 0);
	if (result != nullptr && p_input_faces != nullptr) {
		// The BVH reorders triangles and drops degenerates. Use the original
		// positions, including gaps, and keep the first identical input face.
		MeshIndex<Vector3i> source_triangles;
		source_triangles.reserve(result->triangleCount);
		for (int32_t t = 0; t < triangle_count; ++t) {
			const Vector3i triangle(indices[t * 3], indices[t * 3 + 1], indices[t * 3 + 2]);
			source_triangles.insert({triangle, t});
		}
		p_input_faces->resize(result->triangleCount);
		const b3MeshTriangle* triangles = b3GetMeshTriangles(result);
		for (int32_t t = 0; t < result->triangleCount; t++) {
			const b3MeshTriangle& triangle = triangles[t];
			const auto face = source_triangles.find({Vector3i(triangle.index1, triangle.index2, triangle.index3)});
			(*p_input_faces)[t] = face ? face->index : -1;
		}
	}
	return result;
}

void Box3DConcavePolygonShapeImpl3D::_rebuild_mesh() {
	if (mesh != nullptr) {
		b3DestroyMesh(mesh);
		mesh = nullptr;
	}
	input_faces.clear();

	const int face_count = faces.size();
	if (face_count < 3 || face_count % 3 != 0) {
		return;
	}

	const Vector3* face_vertices = faces.ptr();
	Vector3 min_point = face_vertices[0];
	Vector3 max_point = face_vertices[0];
	for (int i = 1; i < face_count; i++) {
		min_point = min_point.min(face_vertices[i]);
		max_point = max_point.max(face_vertices[i]);
	}

	aabb = AABB(min_point, max_point - min_point);
	mesh = build_mesh(faces, Transform3D(), &input_faces);
}
