#pragma once

#include "box3d_object_impl_3d.hpp"

#include "../shapes/box3d_shape_instance_3d.hpp"

#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/templates/self_list.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <box3d/id.h>
#include <memory>

class Box3DShapeImpl3D;

// Base for anything backed by one b3BodyId with a list of shape attachments: bodies and
// areas (areas are backed by a kinematic body whose shapes are all sensors, see
// Box3DAreaImpl3D). Owns the b3BodyId lifecycle relative to shape (re)creation: Box3D
// requires a valid world before a body can be created, so the b3BodyId only exists while
// this object has a space (see set_space()).
class Box3DShapedObjectImpl3D : public Box3DObjectImpl3D {
public:
	~Box3DShapedObjectImpl3D() override;

	b3BodyId get_body_id() const { return body_id; }

	bool has_body_id() const { return B3_IS_NON_NULL(body_id); }

	Transform3D get_transform() const;

	virtual void set_transform(const Transform3D& p_transform);

	void set_collision_layer(uint32_t p_layer) override;

	void set_collision_mask(uint32_t p_mask) override;

	void add_shape(Box3DShapeImpl3D* p_shape, const Transform3D& p_transform, bool p_disabled);

	void remove_shape(const Box3DShapeImpl3D* p_shape);

	void remove_shape(int32_t p_index);

	void set_shape(int32_t p_index, Box3DShapeImpl3D* p_shape);

	void clear_shapes();

	// Capture contacts and detach borrowed meshes before a shared resource changes.
	// Update each remaining convex fixture without losing the native sensor pair.
	void shape_data_will_change(const Box3DShapeImpl3D* p_shape, bool p_single_slot);

	void shape_data_changed(const Box3DShapeImpl3D* p_shape);

	void shape_backfaces_changed(const Box3DShapeImpl3D* p_shape, bool p_enabled);

	int32_t get_shape_count() const { return (int32_t)shapes.size(); }

	Box3DShapeImpl3D* get_shape(int32_t p_index) const;

	Transform3D get_shape_transform(int32_t p_index) const;

	b3ShapeId get_shape_id(int32_t p_index) const;

	int32_t find_shape_index(b3ShapeId p_shape_id) const;

	int32_t get_input_face_index(int32_t p_slot, int32_t p_triangle) const;

	bool has_shape_id(int32_t p_index) const;

	void set_shape_transform(int32_t p_index, const Transform3D& p_transform);

	bool is_shape_disabled(int32_t p_index) const;

	void set_shape_disabled(int32_t p_index, bool p_disabled);

	void set_space(Box3DSpace3D* p_space) override;

	// Rebuilds every live b3ShapeId for the current body (used after (re)attaching to a
	// space, and after body type transitions that need shapes recreated).
	void rebuild_shapes();

protected:
	bool _matches_transform(const Transform3D& p_current, const Transform3D& p_requested) const;

	// Creates the underlying b3BodyId in the given world using the cached construction
	// state (transform, velocities, ...). Subclasses fill in body-type-specific fields.
	virtual b3BodyId _create_body_id(b3WorldId p_world_id) = 0;

	// Areas back themselves with a kinematic body whose every shape is a Box3D sensor
	// shape (see Box3DAreaImpl3D); regular bodies return false.
	virtual bool _is_sensor_body() const { return false; }
	virtual bool _sensor_events_enabled() const { return true; }
	virtual bool _sensor_visitor_only() const { return false; }
	virtual bool _hit_events_enabled() const { return false; }
	virtual uint32_t _shape_collision_mask() const { return collision_mask; }
	void _update_shape_filters();

	// Capture touching reporters once per edit, before any pair can be unlinked.
	virtual void _before_contact_change(bool p_pose_changed = false, const Box3DShapeInstance3D* p_slot = nullptr) {}

	// Only live edits change mass/extents or wake the owner.
	void _finish_shape_mutation(bool p_live_change);
	void _apply_shape_mass();
	virtual void _on_geometry_change() {}
	virtual void _apply_mass_overrides() {}

	// Bodies override these with their BODY_PARAM_FRICTION/BOUNCE values; areas keep the
	// Box3D defaults since sensors never generate a collision response.
	virtual float _get_shape_friction() const { return 0.6f; }

	virtual float _get_shape_restitution() const { return 0.0f; }

	void _destroy_body_id();

	b3BodyId body_id = b3_nullBodyId;

private:
	void _sync_shape_instance(Box3DShapeInstance3D& p_instance);

	void _unlink_shape_instance(const Box3DShapeInstance3D& p_instance);
	void _destroy_shape_instance(Box3DShapeInstance3D& p_instance);

	LocalVector<Box3DShapeInstance3D> shapes;
	// Small bodies need no allocation. Index live IDs on mutation, never on a query.
	static constexpr uint32_t INDEXED_SHAPE_COUNT = 64;
	struct ShapeSlots {
		HashMap<uint64_t, uint64_t> order; // Native ID -> stable attachment order.
		SelfList<b3BodyId> pending_extents;

		explicit ShapeSlots(b3BodyId* p_id) : pending_extents(p_id) {}
	};
	std::unique_ptr<ShapeSlots> shape_slots;

	// Cached so the transform is available even while detached from a space (no body_id).
	Transform3D cached_transform;
};
