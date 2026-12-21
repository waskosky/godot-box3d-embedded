#pragma once

#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/templates/hash_set.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/templates/self_list.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/rid.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <box3d/types.h>

using namespace godot;

class Box3DAreaImpl3D;
class Box3DBodyImpl3D;
class Box3DPhysicsDirectSpaceState3D;
class Box3DShapedObjectImpl3D;
class Box3DShapeInstance3D;

// Wraps one b3WorldId 1:1. Owns per-step event draining: b3World_Step's event arrays are
// transient (Box3D documents them as becoming invalid once bodies/shapes are destroyed),
// and _step()/_flush_queries() are separate engine-driven calls, so every event is
// converted into a queued descriptor immediately after b3World_Step returns rather than
// held onto across the _step/_flush_queries boundary (see step()).
class Box3DSpace3D {
public:
	static constexpr int SUB_STEP_COUNT = 4;

	explicit Box3DSpace3D();

	~Box3DSpace3D();

	b3WorldId get_world_id() const { return world_id; }

	// Created lazily, shared by world joints, and destroyed with the native world.
	b3BodyId get_world_anchor_body();

	RID get_rid() const { return rid; }

	void set_rid(const RID& p_rid) { rid = p_rid; }

	bool is_active() const { return active; }

	void set_active(bool p_active) { active = p_active; }

	double get_param(PhysicsServer3D::SpaceParameter p_param) const;

	void set_param(PhysicsServer3D::SpaceParameter p_param, double p_value);

	Box3DAreaImpl3D* get_default_area() const { return default_area; }

	void set_default_area(Box3DAreaImpl3D* p_area);

	Box3DPhysicsDirectSpaceState3D* get_direct_state() const { return direct_state; }

	float get_last_step() const { return last_step; }
	uint64_t get_hit_step() const { return hit_step; }

	void request_free() { free_pending = true; }
	bool is_free_pending() const { return free_pending; }

	void register_body(Box3DBodyImpl3D* p_body);

	void unregister_body(Box3DBodyImpl3D* p_body);

	void update_contact_reporting(Box3DBodyImpl3D* p_body);
	void queue_contact_refresh(Box3DBodyImpl3D* p_body);
	void remove_contact_refresh(Box3DBodyImpl3D* p_body);
	void invalidate_body_contact_reports(Box3DBodyImpl3D* p_body, bool p_wake_neighbors = false, const Box3DShapeInstance3D* p_slot = nullptr);
	void invalidate_joint_contact_reports(Box3DBodyImpl3D* p_a, Box3DBodyImpl3D* p_b);
	// Conservative external-mutation epoch; no per-contact reverse graph is needed.
	void invalidate_contact_reports() { ++contact_report_revision; }
	uint64_t get_contact_report_revision() const { return contact_report_revision; }
	void update_surface_velocity(Box3DBodyImpl3D* p_body);
	void update_constant_load(Box3DBodyImpl3D* p_body);
	void update_body_callbacks(Box3DBodyImpl3D* p_body);
	void queue_pre_step(Box3DBodyImpl3D* p_body);
	void remove_pre_step(Box3DBodyImpl3D* p_body);
	void queue_kinematic_extents(b3BodyId p_body);
	void queue_compound_extents(SelfList<b3BodyId>& p_link);
	struct Buoyancy {
		b3BodyId body;
		b3Vec3 normal;
		b3Pos point;
		float density;
		b3Vec3 current;
		float linear_drag;
		float angular_drag;
		b3Vec3 gravity;
		bool wake;
	};
	void queue_buoyancy(const Buoyancy& p_load) {
		if (active && last_step > 0.0f) {
			pending_buoyancy.push_back(p_load);
		}
	}
	void queue_environment(SelfList<Box3DBodyImpl3D>* p_link) { environment_bodies.add_last(p_link); }

	int32_t get_active_body_count() const;

	void register_area(Box3DAreaImpl3D* p_area);

	void unregister_area(Box3DAreaImpl3D* p_area);
	void update_area_overrides(Box3DAreaImpl3D* p_area, bool p_membership_or_priority_changed);
	void queue_area_monitoring(Box3DAreaImpl3D* p_area, bool p_other_is_area);

	void set_hinge_motor_impulse(b3JointId p_joint, float p_impulse);
	void remove_hinge_motor_impulse(b3JointId p_joint);

	// Removes cached sensor overlap counts involving a fixture before it is destroyed.
	// Box3D end events may carry an invalid ID for either side after destruction.
	void remove_shape_overlaps(b3ShapeId p_shape_id);
	void refresh_shape_indices(Box3DShapedObjectImpl3D* p_object, int32_t p_first);

	// Only live heightmaps and backface-enabled concave fixtures need a second ray pass.
	void register_backface_fixture() { ++backface_fixture_count; }
	void unregister_backface_fixture() { --backface_fixture_count; }
	bool has_backface_fixtures() const { return backface_fixture_count != 0; }

	// Applies area gravity/damp overrides + constant-force accumulators, steps the world,
	// then consumes the transient body and sensor events used by the adapter.
	void step(float p_step);

	// Drains the pending queues, invoking every queued callable directly (this call *is*
	// the deferred point, so callables run synchronously here rather than via
	// call_deferred).
	void collect_body_queries(LocalVector<RID>& r_bodies);
	void flush_queries(const LocalVector<RID>& p_bodies);

	struct AreaOverrides {
		// Local areas plus a point-gravity default. Uniform world gravity is applied
		// by Box3D separately unless an override replaces it.
		Vector3 gravity;
		real_t linear_damp = 0.0;
		real_t angular_damp = 0.0;
		bool affects_gravity = false;
		bool replaces_world_gravity = false;
		bool position_dependent = false;
	};

	// Resolves the areas overlapping a body into the gravity and damping it should feel.
	AreaOverrides compute_area_overrides(Box3DBodyImpl3D* p_body) const;
	Vector3 get_uniform_gravity() const;

private:
	struct HingeMotorLimit {
		float impulse = 0.0f;
		float applied_torque = -1.0f;
	};

	void _update_hinge_motor_limits(float p_step);

	struct PendingAreaEvent {
		RID area_rid;
		PhysicsServer3D::AreaBodyStatus status = PhysicsServer3D::AREA_BODY_ADDED;
		RID other_rid;
		uint64_t other_instance_id = 0;
		uint64_t monitor_generation = 0;
		int32_t area_shape = -1;
		int32_t other_shape = -1;
		bool other_is_area = false;
		enum Delivery : uint8_t { QUEUED, DELIVERED, CANCELED };
		Delivery delivery = QUEUED;
	};

	// End events can name shapes that were already destroyed, so pairs are resolved from begin time.
	struct SensorPairKey {
		uint64_t sensor = 0;
		uint64_t visitor = 0;

		static uint32_t hash(const SensorPairKey& p_key) {
			return hash_fmix32(hash_murmur3_one_64(p_key.visitor, hash_murmur3_one_64(p_key.sensor)));
		}

		bool operator==(const SensorPairKey& p_other) const {
			return sensor == p_other.sensor && visitor == p_other.visitor;
		}
	};

	// HashMap's linked entries have stable addresses across rehashes. Each end of
	// a live pair is on its fixture's list; unlink both before erasing the entry.
	struct SensorLink {
		const SensorPairKey* key = nullptr;
		SensorLink* prev = nullptr;
		SensorLink* next = nullptr;
	};
	struct SensorPair {
		RID area;
		RID other;
		// Absolute queue position of this notification's enter. Zero means none.
		uint64_t enter_sequence = 0;
		uint64_t other_instance_id = 0;
		int32_t area_shape = -1;
		int32_t other_shape = -1;
		bool other_is_area = false;
		SensorLink sensor_link;
		SensorLink visitor_link;
	};

	void _remove_sensor_pair(SensorPairKey p_key);
	static void _link_sensor_shape(b3ShapeId p_shape, SensorLink& p_link, const SensorPairKey& p_key);
	static void _unlink_sensor_shape(b3ShapeId p_shape, SensorLink& p_link);
	void _set_body_override(Box3DBodyImpl3D* p_body, Box3DAreaImpl3D* p_area, bool p_enabled);

	void _call_body_queries(const LocalVector<RID>& p_bodies);
	void _refresh_contacts();

	void _apply_area_overrides();
	void _apply_constant_loads();
	void _apply_body_environment(Box3DBodyImpl3D* p_body);
	void _flush_kinematic_extents();
	void _apply_area_gravity(Box3DBodyImpl3D* p_body);
	AreaOverrides _compute_area_overrides(Box3DBodyImpl3D* p_body, const LocalVector<Box3DAreaImpl3D*>* p_areas) const;

	void _pull_body_events();
	void _pull_hit_events();

	void _pull_sensor_events();

	struct MonitorReplay {
		bool bodies = false;
		bool areas = false;
		bool includes(bool p_other_is_area) const { return p_other_is_area ? areas : bodies; }
	};
	void _replay_area_monitoring(Box3DAreaImpl3D* p_area, MonitorReplay p_initial);

	void _queue_area_event(
			const Box3DAreaImpl3D& p_area,
			SensorPair& p_pair,
			PhysicsServer3D::AreaBodyStatus p_status);

	void _remove_object_from_overlaps(Box3DShapedObjectImpl3D* p_object);

	RID rid;
	b3WorldId world_id = b3_nullWorldId;
	b3BodyId world_anchor_body = b3_nullBodyId;
	b3BodyId pending_kinematic_extents = b3_nullBodyId;
	SelfList<b3BodyId>::List pending_compound_extents;
	uint32_t backface_fixture_count = 0;
	Box3DPhysicsDirectSpaceState3D* direct_state = nullptr;
	Box3DAreaImpl3D* default_area = nullptr;

	HashSet<Box3DBodyImpl3D*> bodies;
	LocalVector<Box3DBodyImpl3D*> pre_step_bodies;
	LocalVector<Buoyancy> pending_buoyancy;
	HashSet<Box3DBodyImpl3D*> constant_load_bodies;
	SelfList<Box3DBodyImpl3D>::List environment_bodies;
	float last_default_linear_damp = 0.0f;
	float last_default_angular_damp = 0.0f;
	bool last_default_point_gravity = false;
	HashSet<Box3DBodyImpl3D*> contact_reporters;
	LocalVector<Box3DBodyImpl3D*> contact_step_bodies;
	LocalVector<b3ContactData> neighbor_contact_pairs;
	b3BodyId invalidated_support = b3_nullBodyId;
	HashSet<Box3DBodyImpl3D*> surface_velocity_bodies;
	uint64_t contact_report_revision = 1;
	uint64_t refreshed_contact_revision = 0;
	HashSet<RID> bodies_with_callbacks;
	SelfList<Box3DBodyImpl3D>::List pending_body_callbacks;
	LocalVector<b3BodyId> awake_body_ids;
	HashSet<Box3DAreaImpl3D*> areas;
	// Populated on first overlap, removed on last. Lists stay in evaluation order.
	HashMap<Box3DBodyImpl3D*, LocalVector<Box3DAreaImpl3D*>> body_override_areas;
	HashSet<Box3DBodyImpl3D*> area_gravity_bodies;
	HashMap<uint64_t, HingeMotorLimit> hinge_motor_limits;
	float hinge_motor_step = 0.0f;
	bool hinge_motor_limits_dirty = false;

	HashMap<SensorPairKey, SensorPair, SensorPairKey> sensor_pairs;
	HashMap<RID, MonitorReplay> pending_monitor_replays;
	LocalVector<PendingAreaEvent> pending_area_events;
	uint64_t first_area_event = 1;

	float last_step = 0.0f;
	uint64_t hit_step = 0;
	bool active = false;
	bool free_pending = false;
};
