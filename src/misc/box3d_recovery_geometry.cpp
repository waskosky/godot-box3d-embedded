#include "box3d_recovery_geometry.hpp"

#include "../shapes/box3d_shape_impl_3d.hpp"

#include <box3d/collision.h>
#include <box3d/math_functions.h>

namespace {

struct Geometry {
	b3ShapeType type;
	b3Sphere sphere{};
	b3Capsule capsule{};
	const b3HullData* hull = nullptr;

	explicit Geometry(b3ShapeId p_id) : type(b3Shape_GetType(p_id)) {
		switch (type) {
			case b3_sphereShape: sphere = b3Shape_GetSphere(p_id); break;
			case b3_capsuleShape: capsule = b3Shape_GetCapsule(p_id); break;
			case b3_hullShape: hull = b3Shape_GetHull(p_id); break;
			default: break;
		}
	}

	Geometry(const b3ShapeProxy& p_proxy, const b3HullData* p_hull) :
			type(p_proxy.count == 1 ? b3_sphereShape : p_proxy.count == 2 ? b3_capsuleShape : b3_hullShape) {
		if (type == b3_sphereShape) {
			sphere = {p_proxy.points[0], p_proxy.radius};
		} else if (type == b3_capsuleShape) {
			capsule = {p_proxy.points[0], p_proxy.points[1], p_proxy.radius};
		} else {
			hull = p_hull;
		}
	}

	b3ShapeProxy proxy() const {
		switch (type) {
			case b3_sphereShape: return b3ShapeProxy{&sphere.center, 1, sphere.radius};
			case b3_capsuleShape: return b3ShapeProxy{&capsule.center1, 2, capsule.radius};
			case b3_hullShape: return hull ? b3ShapeProxy{b3GetHullPoints(hull), hull->vertexCount, 0.0f} : b3ShapeProxy{};
			default: return b3ShapeProxy{};
		}
	}

	b3Vec3 center() const {
		// Match the native one-sided triangle manifolds, including local offsets.
		switch (type) {
			case b3_sphereShape: return sphere.center;
			case b3_capsuleShape: return b3Lerp(capsule.center1, capsule.center2, 0.5f);
			case b3_hullShape: return hull != nullptr ? hull->center : b3Vec3_zero;
			default: return b3Vec3_zero;
		}
	}

	int rank() const {
		return type == b3_hullShape ? 2 : type == b3_capsuleShape ? 1 : 0;
	}
};

constexpr float CONTACT_EPSILON = 1e-5f;
constexpr float MARGIN_ENTRY_FACTOR = 1.25f;

void append_manifold(const b3LocalManifold& p_manifold, b3Transform p_transform,
		bool p_flip, float p_margin, godot::LocalVector<Box3DRecoveryContact>& r_contacts) {
	const b3Vec3 normal = b3RotateVector(p_transform.q, p_manifold.normal);
	if (b3LengthSquared(normal) < 0.5f) {
		return;
	}
	for (int i = 0; i < p_manifold.pointCount; i++) {
		const b3LocalManifoldPoint& point = p_manifold.points[i];
		if (point.separation <= p_margin + CONTACT_EPSILON) {
			r_contacts.push_back({b3TransformPoint(p_transform, point.point),
					p_flip ? b3Neg(normal) : normal, point.separation});
		}
	}
}

// A clipped face manifold can miss a rounded cap touching an edge. Use
// separated core witnesses for the margin shell and shallow rounded contacts.
// When the cores overlap, only a native manifold can supply penetration.
void append_margin_contact(b3ShapeProxy p_target, b3ShapeProxy p_query,
		b3Transform p_query_to_target, b3Transform p_target_transform, float p_margin,
		godot::LocalVector<Box3DRecoveryContact>& r_contacts, bool p_direct_triangle = false) {
	b3DistanceInput input{};
	input.proxyA = p_target;
	input.proxyB = p_query;
	input.transform = p_query_to_target;
	input.useRadii = !p_direct_triangle;
	b3SimplexCache cache{};
	const b3DistanceOutput output = b3ShapeDistance(&input, &cache, nullptr, 0);
	const float radius = p_direct_triangle ? p_query.radius : 0.0f;
	const float separation = output.distance - radius;
	if (output.distance > 1e-6f && separation <= p_margin) {
		const b3Vec3 normal = b3Normalize(b3Sub(output.pointB, output.pointA));
		const b3Vec3 midpoint = b3MulAdd(b3Lerp(output.pointA, output.pointB, 0.5f), -0.5f * radius, normal);
		r_contacts.push_back({b3TransformPoint(p_target_transform, midpoint),
				b3RotateVector(p_target_transform.q, normal), separation});
	}
}

struct TriangleContext {
	const Geometry* query;
	b3Transform target_to_query;
	b3Transform query_transform;
	float margin;
	bool direct;
	godot::LocalVector<Box3DRecoveryContact>* contacts;
	uint32_t limit;
};

bool triangle_contact(b3Vec3 p_a, b3Vec3 p_b, b3Vec3 p_c, int, void* p_context) {
	auto& ctx = *static_cast<TriangleContext*>(p_context);
	const b3Vec3 triangle[] = {b3TransformPoint(ctx.target_to_query, p_a),
			b3TransformPoint(ctx.target_to_query, p_b), b3TransformPoint(ctx.target_to_query, p_c)};
	b3LocalManifoldPoint points[32];
	b3LocalManifold manifold{};
	manifold.points = points;
	b3SimplexCache simplex_cache{};
	b3SATCache sat_cache{};
	const Geometry& query = *ctx.query;
	const float margin = ctx.margin + (ctx.direct ? CONTACT_EPSILON : 0.0f);
	bool check_margin = true;
	if (query.type == b3_sphereShape) {
		b3CollideTriangleAndSphere(&manifold, 32, triangle, &query.sphere);
	} else if (query.type == b3_capsuleShape) {
		// The fallback starts from the same triangle and segment with an empty
		// simplex. Only run it when the first distance permits a margin contact
		// or the native one-sided test skipped the distance calculation.
		const float distance = b3CollideTriangleAndCapsuleWithDistance(&manifold, 32, triangle, &query.capsule, &simplex_cache);
		check_margin = distance < 0.0f || distance - query.capsule.radius <= margin;
	} else if (query.type == b3_hullShape) {
		b3CollideTriangleAndHull(&manifold, 32, triangle[0], triangle[1], triangle[2], query.hull, &sat_cache, true);
	}
	const uint32_t count_before = ctx.contacts->size();
	append_manifold(manifold, ctx.query_transform, false, ctx.margin, *ctx.contacts);
	if (ctx.contacts->size() == count_before && check_margin) {
		// Terrain is one-sided, like the simulated fixtures. Margin contacts on
		// the back of a triangle must not create a second, opposing surface.
		const b3Vec3 face_normal = b3Normalize(b3Cross(b3Sub(triangle[1], triangle[0]), b3Sub(triangle[2], triangle[0])));
		const b3ShapeProxy proxy = query.proxy();
		if (b3Dot(face_normal, b3Sub(query.center(), triangle[0])) >= 0.0f) {
			append_margin_contact({triangle, 3, 0.0f}, proxy, b3Transform_identity, ctx.query_transform,
					margin, *ctx.contacts, ctx.direct);
		}
	}
	// Count accepted contacts, not candidate triangles. The caller clips the last manifold.
	return ctx.contacts->size() < ctx.limit;
}

using NearContact = Box3DCastContact;

void consider_hit(NearContact hit, NearContact& r_best, Box3DCastTies* r_ties) {
	if (hit.fraction < 0.0f) {
		return;
	}
	if (r_best.fraction < 0.0f || hit.fraction < r_best.fraction) {
		const NearContact previous = r_best;
		r_best = hit;
		hit = previous;
	}
	if (r_ties && hit.fraction >= 0.0f && hit.fraction <= r_best.fraction + r_ties->tolerance) {
		r_ties->contacts.push_back(hit);
	}
}

float cast_epsilon(b3Vec3 p_motion) {
	return b3MaxFloat(FLT_EPSILON, 1e-6f / b3Length(p_motion));
}

// A nearly coplanar hull pair can leave GJK with a tiny tangential
// residual even after crossing the face. Require a real clipped contact,
// not a speculative manifold point or just a small positive distance.
bool hulls_touch(const b3HullData* p_target, const b3HullData* p_query, b3Transform p_relative) {
	b3LocalManifoldPoint points[32];
	b3LocalManifold manifold{};
	manifold.points = points;
	b3SATCache cache{};
	b3CollideHulls(&manifold, 32, p_target, p_query, p_relative, &cache);
	for (int i = 0; i < manifold.pointCount; ++i) {
		if (points[i].separation <= 0.0f) {
			return true;
		}
	}
	return false;
}

// Body motion has a positive recovery margin: require actual touch but report
// the earlier margin crossing. Direct casts include the margin in the proxy
// and have no recovery phase: report the first touching pose itself.
void advance_to_contact(b3ShapeProxy p_target, b3ShapeProxy p_query, b3Transform p_query_to_target,
		b3Vec3 p_motion, float p_margin, NearContact& r_best, Box3DCastTies* r_ties,
		const b3HullData* p_target_hull = nullptr, const b3HullData* p_query_hull = nullptr) {
	b3DistanceInput input{};
	input.proxyA = p_target;
	input.proxyB = p_query;
	input.transform = p_query_to_target;
	input.useRadii = true;
	b3SimplexCache cache{};
	const float touch = 0.25f * p_margin;
	float fraction = 0.0f;
	float margin_fraction = -1.0f;
	for (int i = 0; i < 20 && fraction <= 1.0f; i++) {
		// Fractions only advance. Keep equal entries for multi-contact queries.
		// Once inside the margin always finish the full-motion touch check.
		if (margin_fraction < 0.0f && r_best.fraction >= 0.0f && fraction >= r_best.fraction &&
				(!r_ties || fraction > r_best.fraction + r_ties->tolerance)) {
			return;
		}
		input.transform.p = b3MulAdd(p_query_to_target.p, fraction, p_motion);
		const b3DistanceOutput output = b3ShapeDistance(&input, &cache, nullptr, 0);
		const float closing = -b3Dot(output.normal, p_motion);
		if (output.distance <= 0.0f) {
			// Keep a verified zero until the whole direct-cast target has
			// been considered. A later triangle cannot undo an initial overlap.
			if (p_margin == 0.0f) {
				r_best.fraction = fraction;
			}
			return;
		}
		if (closing <= FLT_EPSILON) {
			if (p_margin == 0.0f && fraction > 0.0f && output.distance <= CONTACT_EPSILON &&
					p_target_hull && p_query_hull && hulls_touch(p_target_hull, p_query_hull, input.transform)) {
				r_best.fraction = fraction;
			}
			return;
		}
		// Project onto the normal to exclude tangential GJK witness error on large hulls.
		const float separation = b3Dot(b3Sub(output.pointB, output.pointA), output.normal);
		if (p_margin == 0.0f) {
			// Step just across the separating plane so the unsafe pose also
			// works for a subsequent rest query. Never extend the user's cast.
			if (fraction >= 1.0f) {
				return;
			}
			const float step = b3MaxFloat(separation, 0.0f) / closing;
			fraction = b3MinFloat(1.0f, fraction + step + cast_epsilon(p_motion));
			continue;
		}
		if (margin_fraction < 0.0f && separation <= MARGIN_ENTRY_FACTOR * p_margin) {
			margin_fraction = fraction;
		}
		if (separation <= touch) {
			// Godot drops sub-margin recovery, so travel past the margin from a recovered start would sink.
			consider_hit({margin_fraction, output.normal, output.pointA}, r_best, r_ties);
			return;
		}
		fraction += (separation - (margin_fraction < 0.0f ? p_margin : 0.5f * touch)) / closing;
	}
}

struct NearTriangleContext {
	b3ShapeProxy query;
	b3Transform query_to_target;
	b3Vec3 query_center;
	b3Vec3 motion;
	float margin;
	NearContact* best;
	bool any_hit;
	Box3DCastTies* ties = nullptr;
	int tested_triangle = -1;
	NearContact seed{};
	bool has_plane = false;
	b3Vec3 plane_normal{};
	b3Vec3 plane_point{};
	bool check_path = false;
	b3Vec3 box_center{};
	b3Vec3 box_extent{};

	// The swept box projects to a fixed interval on each axis perpendicular
	// to motion. Reject only triangles whose entire AABB misses such an interval.
	bool off_path(b3Vec3 a, b3Vec3 b, b3Vec3 c) const {
		const b3AABB triangle{b3Min(a, b3Min(b, c)), b3Max(a, b3Max(b, c))};
		const b3Vec3 offset = b3Sub(b3AABB_Center(triangle), box_center);
		const b3Vec3 reach = b3Add(b3AABB_Extents(triangle), box_extent);
		const b3Vec3 d = b3Abs(b3Cross(offset, motion));
		const b3Vec3 v = b3Abs(motion);
		return d.x > reach.y * v.z + reach.z * v.y ||
				d.y > reach.z * v.x + reach.x * v.z ||
				d.z > reach.x * v.y + reach.y * v.x;
	}

	bool behind_plane(b3Vec3 p_vertex) const {
		return b3Dot(plane_normal, b3Sub(p_vertex, plane_point)) <= 0.0f;
	}
};

bool near_triangle(b3Vec3 p_a, b3Vec3 p_b, b3Vec3 p_c, int p_index, void* p_context) {
	auto& ctx = *static_cast<NearTriangleContext*>(p_context);
	if (p_index == ctx.tested_triangle) {
		// Replay the verified body contact in traversal order. Equal-time
		// contacts must keep the same first normal as an unbounded search.
		consider_hit(ctx.seed, *ctx.best, ctx.ties);
		ctx.seed = {};
		return true;
	}
	if (ctx.has_plane && ctx.behind_plane(p_a) && ctx.behind_plane(p_b) && ctx.behind_plane(p_c)) {
		return true;
	}
	if (ctx.check_path && ctx.off_path(p_a, p_b, p_c)) {
		return true;
	}
	const b3Vec3 triangle[] = {p_a, p_b, p_c};
	const b3Vec3 face_normal = b3Cross(b3Sub(p_b, p_a), b3Sub(p_c, p_a));
	if (b3Dot(face_normal, b3Sub(ctx.query_center, p_a)) >= 0.0f) {
		const float previous = ctx.best->fraction;
		advance_to_contact({triangle, 3, 0.0f}, ctx.query, ctx.query_to_target, ctx.motion, ctx.margin, *ctx.best, ctx.ties);
		// A sweep through a hole can reach an edge from behind. Use the
		// same one-sided center test as the rest query at the new hit pose.
		if (ctx.margin == 0.0f && ctx.best->fraction > 0.0f && ctx.best->fraction != previous) {
			const b3Vec3 center = b3MulAdd(ctx.query_center, ctx.best->fraction, ctx.motion);
			if (b3Dot(face_normal, b3Sub(center, p_a)) < 0.0f) {
				ctx.best->fraction = previous;
			}
		}
	}
	return ctx.margin == 0.0f ? ctx.best->fraction != 0.0f : !ctx.any_hit || ctx.best->fraction < 0.0f;
}

// A native triangle is a hint, not a hit. Refine it against the actual query.
// Only when it hits as early as its infinite plane can we skip all triangles
// on or behind that plane. Edge hits still bound how far to search.
bool mesh_cast_bound(const b3Mesh& p_mesh, int p_index, NearTriangleContext& ctx) {
	// The adapter bakes local transforms into unit-scale meshes. Leave any
	// scaled/reflected mesh to the regular native traversal.
	if (p_index < 0 || p_index >= p_mesh.data->triangleCount ||
			p_mesh.scale.x != 1.0f || p_mesh.scale.y != 1.0f || p_mesh.scale.z != 1.0f) {
		return false;
	}
	const b3MeshTriangle& tri = b3GetMeshTriangles(p_mesh.data)[p_index];
	const b3Vec3* vertices = b3GetMeshVertices(p_mesh.data);
	const b3Vec3 a = vertices[tri.index1], b = vertices[tri.index2], c = vertices[tri.index3];
	if (!near_triangle(a, b, c, p_index, &ctx)) {
		return true; // Initial direct overlap or verified boolean hit.
	}
	ctx.tested_triangle = p_index;
	if (ctx.margin > 0.0f) {
		// A body's reported fraction is margin entry, not plane impact.
		ctx.seed = *ctx.best;
		*ctx.best = {};
		return false;
	}
	if (ctx.best->fraction < 0.0f) {
		return false;
	}

	const b3Vec3 n = b3Cross(b3Sub(b, a), b3Sub(c, a));
	const float speed = -b3Dot(n, ctx.motion);
	if (speed <= 0.0f) {
		return false;
	}
	const b3Vec3 local = b3InvRotateVector(ctx.query_to_target.q, n);
	float support = b3Dot(local, ctx.query.points[0]);
	for (int i = 1; i < ctx.query.count; ++i) {
		support = b3MinFloat(support, b3Dot(local, ctx.query.points[i]));
	}
	const float gap = b3Dot(n, b3Sub(ctx.query_to_target.p, a)) + support - ctx.query.radius * b3Length(n);
	if (gap <= 0.0f || gap / speed + cast_epsilon(ctx.motion) < ctx.best->fraction) {
		return false;
	}
	ctx.has_plane = true;
	ctx.plane_normal = n;
	ctx.plane_point = a;
	const b3AABB& bounds = p_mesh.data->bounds;
	return ctx.behind_plane({n.x > 0 ? bounds.upperBound.x : bounds.lowerBound.x,
			n.y > 0 ? bounds.upperBound.y : bounds.lowerBound.y,
			n.z > 0 ? bounds.upperBound.z : bounds.lowerBound.z});
}

void geometry_contacts(const Geometry& query, b3Transform p_query_transform,
		b3ShapeId p_target, float p_margin, godot::LocalVector<Box3DRecoveryContact>& r_contacts, bool p_direct,
		uint32_t p_terrain_limit) {
	const Geometry target(p_target);
	if (query.proxy().count == 0) {
		return;
	}
	const b3Transform target_transform = b3Body_GetTransform(b3Shape_GetBody(p_target));
	if (target.type == b3_meshShape || target.type == b3_heightShape) {
		const b3Transform query_to_target = b3InvMulTransforms(target_transform, p_query_transform);
		const b3ShapeProxy proxy = query.proxy();
		b3Vec3 lower = b3TransformPoint(query_to_target, proxy.points[0]);
		b3Vec3 upper = lower;
		for (int i = 1; i < proxy.count; i++) {
			const b3Vec3 point = b3TransformPoint(query_to_target, proxy.points[i]);
			lower = b3Min(lower, point);
			upper = b3Max(upper, point);
		}
		// Keep direct terrain bounds and witnesses consistent with the
		// manifold tolerance when reconstructing the cast pose in world space.
		const float radius = proxy.radius + p_margin + (p_direct ? CONTACT_EPSILON : 0.0f);
		const b3Vec3 inflation{radius, radius, radius};
		const b3AABB bounds{b3Sub(lower, inflation), b3Add(upper, inflation)};
		TriangleContext ctx{&query, b3InvMulTransforms(p_query_transform, target_transform), p_query_transform,
				p_margin, p_direct, &r_contacts, p_terrain_limit};
		if (target.type == b3_meshShape) {
			const b3Mesh mesh = b3Shape_GetMesh(p_target);
			b3QueryMesh(&mesh, bounds, triangle_contact, &ctx);
		} else {
			b3QueryHeightField(b3Shape_GetHeightField(p_target), bounds, triangle_contact, &ctx);
		}
		return;
	}

	// Box3D's public pair routines require hull > capsule > sphere ordering.
	const bool flip = target.rank() < query.rank();
	const Geometry& a = flip ? query : target;
	const Geometry& b = flip ? target : query;
	const b3Transform transform_a = flip ? p_query_transform : target_transform;
	const b3Transform transform_b = flip ? target_transform : p_query_transform;
	const b3Transform b_to_a = b3InvMulTransforms(transform_a, transform_b);
	b3LocalManifoldPoint points[32];
	b3LocalManifold manifold{};
	manifold.points = points;
	b3SimplexCache simplex_cache{};
	b3SATCache sat_cache{};
	if (a.type == b3_sphereShape && b.type == b3_sphereShape) {
		b3CollideSpheres(&manifold, 32, &a.sphere, &b.sphere, b_to_a);
	} else if (a.type == b3_capsuleShape && b.type == b3_sphereShape) {
		b3CollideCapsuleAndSphere(&manifold, 32, &a.capsule, &b.sphere, b_to_a);
	} else if (a.type == b3_capsuleShape && b.type == b3_capsuleShape) {
		b3CollideCapsules(&manifold, 32, &a.capsule, &b.capsule, b_to_a);
	} else if (a.type == b3_hullShape && b.type == b3_sphereShape) {
		b3CollideHullAndSphere(&manifold, 32, a.hull, &b.sphere, b_to_a, &simplex_cache);
	} else if (a.type == b3_hullShape && b.type == b3_capsuleShape) {
		b3CollideHullAndCapsule(&manifold, 32, a.hull, &b.capsule, b_to_a, &simplex_cache);
	} else if (a.type == b3_hullShape && b.type == b3_hullShape) {
		b3CollideHulls(&manifold, 32, a.hull, b.hull, b_to_a, &sat_cache);
		// Native manifold reduction can retain speculative points while dropping
		// the deepest point of a many-sided hull on a slope. The SAT cache keeps
		// the actual clipped-face separation; recover that geometric constraint
		// using its support vertex rather than treating the reduced set as clear.
		if (manifold.pointCount > 0 && sat_cache.separation <= p_margin &&
				(sat_cache.type == b3_faceAxisA || sat_cache.type == b3_faceAxisB)) {
			const b3Vec3 support = sat_cache.type == b3_faceAxisA ?
					b3TransformPoint(b_to_a, b3GetHullPoints(b.hull)[sat_cache.indexB]) :
					b3GetHullPoints(a.hull)[sat_cache.indexA];
			const float direction = sat_cache.type == b3_faceAxisA ? -0.5f : 0.5f;
			const b3Vec3 point = b3MulAdd(support, direction * sat_cache.separation, manifold.normal);
			const b3Vec3 normal = b3RotateVector(transform_a.q, manifold.normal);
			r_contacts.push_back({b3TransformPoint(transform_a, point), flip ? b3Neg(normal) : normal, sat_cache.separation});
		}
	}
	const uint32_t count_before = r_contacts.size();
	append_manifold(manifold, transform_a, flip, p_margin, r_contacts);
	if (r_contacts.size() == count_before && target.proxy().count > 0) {
		append_margin_contact(target.proxy(), query.proxy(), b3InvMulTransforms(target_transform, p_query_transform),
				target_transform, p_margin, r_contacts);
	}
}

// Until the expanded moving bounds reach the target on every axis, no
// triangle can participate. This skips the empty start of long oblique casts.
float sweep_entry(b3AABB p_box, b3AABB p_target, b3Vec3 p_sweep) {
	const b3Vec3 to_min = b3Sub(p_target.lowerBound, p_box.upperBound);
	const b3Vec3 to_max = b3Sub(p_target.upperBound, p_box.lowerBound);
	auto entry = [](float lo, float hi, float delta) {
		if (delta > 0.0f && lo > 0.0f) {
			return lo / delta;
		}
		if (delta < 0.0f && hi < 0.0f) {
			return hi / delta;
		}
		return 0.0f;
	};
	const float start = b3MaxFloat(entry(to_min.x, to_max.x, p_sweep.x),
			b3MaxFloat(entry(to_min.y, to_max.y, p_sweep.y), entry(to_min.z, to_max.z, p_sweep.z)));
	return b3ClampFloat(start - 4.0f * FLT_EPSILON, 0.0f, 1.0f);
}

float cast_geometry(b3ShapeProxy query_proxy, const Geometry& query, b3Transform p_query_transform, b3Vec3 p_motion,
		b3ShapeId p_target, float p_margin, Box3DRecoveryContact* r_contact, int p_triangle, Box3DCastTies* r_ties = nullptr) {
	const Geometry target(p_target);
	if (query_proxy.count == 0) {
		return -1.0f;
	}
	const b3Transform target_transform = b3Body_GetTransform(b3Shape_GetBody(p_target));
	const b3Transform query_to_target = b3InvMulTransforms(target_transform, p_query_transform);
	const b3Vec3 motion = b3InvRotateVector(target_transform.q, p_motion);
	NearContact best;
	if (target.type == b3_meshShape || target.type == b3_heightShape) {
		NearTriangleContext ctx{query_proxy, query_to_target, b3TransformPoint(query_to_target, query.center()),
				motion, p_margin, &best, p_margin > 0.0f && !r_contact, r_ties};
		b3Mesh mesh{};
		if (target.type == b3_meshShape) {
			mesh = b3Shape_GetMesh(p_target);
			if (mesh_cast_bound(mesh, p_triangle, ctx)) {
				return best.fraction;
			}
		}
		// Once a triangle is verified, only earlier entries can win. Clip
		// the broad search, not the motion passed to advance_to_contact:
		// a body can enter its margin early and touch much later.
		const float limit = p_margin > 0.0f ? ctx.seed.fraction : best.fraction;
		const b3Vec3 sweep = limit >= 0.0f ? b3MulSV(limit, motion) : motion;
		b3Vec3 lower = b3TransformPoint(query_to_target, query_proxy.points[0]);
		b3Vec3 upper = lower;
		for (int i = 1; i < query_proxy.count; i++) {
			const b3Vec3 point = b3TransformPoint(query_to_target, query_proxy.points[i]);
			lower = b3Min(lower, point);
			upper = b3Max(upper, point);
		}
		const b3HeightFieldData* field = target.type == b3_heightShape ? b3Shape_GetHeightField(p_target) : nullptr;
		const b3AABB target_bounds = field ? field->aabb : b3ComputeMeshAABB(mesh.data, b3Transform_identity, mesh.scale);
		// Round outwards for the new rejection tests only. In particular a
		// long diagonal can nearly cancel both products of a cross component.
		const b3Vec3 scale = b3Add(b3Abs(sweep), b3Max(b3Abs(lower), b3Abs(upper)));
		const b3Vec3 guard = b3MulSV(8.0f * FLT_EPSILON, scale);
		const b3AABB box = b3AABB_Inflate({b3Sub(lower, guard), b3Add(upper, guard)},
				query_proxy.radius + MARGIN_ENTRY_FACTOR * p_margin + CONTACT_EPSILON);
		const float start = sweep_entry(box, target_bounds, sweep);
		const b3Vec3 span = b3Abs(b3MulSV(1.0f - start, sweep));
		const b3Vec3 width = b3Sub(box.upperBound, box.lowerBound);
		// Short or axial paths already have a tight query box.
		if ((span.x > width.x) + (span.y > width.y) + (span.z > width.z) >= 2) {
			ctx.check_path = true;
			ctx.box_center = b3MulAdd(b3AABB_Center(box), start, sweep);
			ctx.box_extent = b3AABB_Extents(box);
		}
		lower = b3Min(b3MulAdd(lower, start, sweep), b3Add(lower, sweep));
		upper = b3Max(b3MulAdd(upper, start, sweep), b3Add(upper, sweep));
		const float radius = query_proxy.radius + (limit >= 0.0f ? MARGIN_ENTRY_FACTOR * p_margin + CONTACT_EPSILON : p_margin);
		const b3Vec3 inflation{radius, radius, radius};
		const b3AABB bounds{b3Sub(lower, inflation), b3Add(upper, inflation)};
		if (target.type == b3_meshShape) {
			b3QueryMesh(&mesh, bounds, near_triangle, &ctx);
			consider_hit(ctx.seed, best, r_ties); // The verified triangle may lie on a rounded boundary.
		} else {
			b3QueryHeightField(field, bounds, near_triangle, &ctx);
		}
	} else if (target.proxy().count > 0) {
		advance_to_contact(target.proxy(), query_proxy, query_to_target, motion, p_margin, best, nullptr, target.hull, query.hull);
	}
	if (r_contact != nullptr && best.fraction >= 0.0f) {
		*r_contact = {b3TransformPoint(target_transform, best.point), b3RotateVector(target_transform.q, best.normal), 0.0f};
		if (r_ties) {
			for (NearContact& hit : r_ties->contacts) {
				hit.point = b3TransformPoint(target_transform, hit.point);
				hit.normal = b3RotateVector(target_transform.q, hit.normal);
			}
		}
	}
	return best.fraction;
}

} // namespace

float box3d_cast_to_contact(b3ShapeId p_query, b3Transform p_query_transform, b3Vec3 p_motion,
		b3ShapeId p_target, float p_margin, int p_triangle, Box3DRecoveryContact* r_contact, Box3DCastTies* r_ties) {
	const Geometry query(p_query);
	return cast_geometry(query.proxy(), query, p_query_transform, p_motion, p_target, p_margin, r_contact, p_triangle, r_ties);
}

float Box3DContactQuery3D::cast_fraction(b3Transform p_transform, b3Vec3 p_motion, b3ShapeId p_target, float p_margin, int p_triangle) const {
	b3ShapeProxy proxy = local_proxy.get_proxy();
	proxy.radius += p_margin;
	const float fraction = cast_geometry(proxy, Geometry(proxy, hull), p_transform, p_motion, p_target, 0.0f, nullptr, p_triangle);
	return fraction > 0.0f ? fraction : -1.0f;
}

float Box3DContactQuery3D::unsafe_fraction(b3Transform p_transform, b3Vec3 p_motion, b3ShapeId p_target,
		float p_margin, float p_fraction) const {
	// The cast ran in target space. Adding travel to a large world origin
	// can round the rest pose back out of contact. Keep the geometric hit
	// for ordering and safe travel; only adjust an unrepresentable witness.
	const b3Vec3 travel = b3MulSV(p_fraction, p_motion);
	b3Transform pose = p_transform;
	pose.p = b3Add(p_transform.p, travel);
	const b3Vec3 error = b3Sub(b3Sub(pose.p, p_transform.p), travel);
	if (b3LengthSquared(error) <= CONTACT_EPSILON * CONTACT_EPSILON) {
		return p_fraction;
	}
	godot::LocalVector<Box3DRecoveryContact> witnesses;
	contacts(pose, p_target, p_margin, witnesses, 1);
	if (!witnesses.is_empty()) {
		return p_fraction;
	}
	float step = b3MaxFloat(FLT_EPSILON, b3Length(error) / b3Length(p_motion));
	for (int i = 0; i < 4 && p_fraction + step < 1.0f; ++i, step *= 2.0f) {
		const b3Vec3 next = b3MulAdd(p_transform.p, p_fraction + step, p_motion);
		if (b3LengthSquared(b3Sub(next, pose.p)) == 0.0f) {
			continue;
		}
		pose.p = next;
		contacts(pose, p_target, p_margin, witnesses, 1);
		if (!witnesses.is_empty()) {
			return p_fraction + step;
		}
	}
	return p_fraction;
}

Box3DContactQuery3D::Box3DContactQuery3D(const Box3DShapeImpl3D* p_shape) :
		local_proxy(p_shape, godot::Transform3D()) {
	const b3ShapeProxy& proxy = local_proxy.get_proxy();
	if (proxy.count >= 4) {
		hull = p_shape->get_contact_query_hull(proxy);
	}
}

void Box3DContactQuery3D::contacts(b3Transform p_transform, b3ShapeId p_target, float p_margin,
		godot::LocalVector<Box3DRecoveryContact>& r_contacts, uint32_t p_terrain_limit) const {
	const b3ShapeProxy& proxy = local_proxy.get_proxy();
	if (proxy.count <= 0) {
		return;
	}
	geometry_contacts(Geometry(proxy, hull), p_transform, p_target, p_margin, r_contacts, true, p_terrain_limit);
}

void box3d_recovery_contacts(b3ShapeId p_query, b3Transform p_query_transform,
		b3ShapeId p_target, float p_margin, godot::LocalVector<Box3DRecoveryContact>& r_contacts) {
	geometry_contacts(Geometry(p_query), p_query_transform, p_target, p_margin, r_contacts, false, UINT32_MAX);
}
