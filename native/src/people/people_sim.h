// Everyone in the streets: moves them, poses them and hands them to the graphics card, a few hundred at a time.
// game/people/people.gd decides who appears where and why; this does the work of every frame.
#pragma once

#include "people_rig.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/rid.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class PeopleSim : public RefCounted {
	GDCLASS(PeopleSim, RefCounted)

public:
	static constexpr int MOST = 384; // people at once
	static constexpr int LOOK = 8; // colours a person has
	static constexpr int WIDE = (people::BONES + people::HOLDS) * 3 + 1; // of the pose texture
	static constexpr int FAR_LEVELS = 2;
	static constexpr int PROPS = 24;

	PeopleSim();
	~PeopleSim();

	int add_model(const PackedFloat32Array &joints, const PackedFloat32Array &fix, double tall);
	// The shapes to draw: near and middling ones for each model, the same far ones for all.
	void set_scenario(const RID &scenario, int layers);
	void set_model_mesh(int model, int level, const RID &mesh);
	void set_far_mesh(int level, const RID &mesh);
	void set_prop_mesh(int prop, const RID &mesh, double reach);
	void set_reach(double near, double mid, double far, double gone);
	RID get_pose_texture() const { return pose_tex; }
	RID get_look_texture() const { return look_tex; }

	int add(int model, double x, double y, double z, double yaw, double scale, const PackedFloat32Array &look, int seed);
	void remove(int id);
	void clear();
	bool alive(int id) const { return id >= 0 && id < MOST && folk[id].used; }
	int count() const { return living; }

	void place(int id, double x, double y, double z, double yaw);
	void play(int id, int clip, double fade);
	void set_clip_time(int id, double at);
	void overlay(int id, int slot, int over, double fade);
	void set_props(int id, int mask);
	void set_speed(int id, double speed);
	void look_at(int id, double yaw, double pitch);
	void set_sit(int id, double height, double forward);
	void set_talking(int id, bool on);
	void set_tilt(int id, double forward, double right);
	void set_visible(int id, double share);
	void set_hand(int id, int side, bool on, const Vector3 &at);
	void set_frame(int id, int frame, const Vector3 &at, double yaw);
	void move_frame(int frame, const Transform3D &xf);
	Vector3 get_joint(int id, int bone) const;
	PackedFloat64Array get_place(int id) const;

	void draw(double dt, const Vector3 &eye, double origin_x, double origin_z);
	void set_wet(double w) { wet = (float)w; }
	PackedInt32Array drawn() const;
	double get_usec() const { return usec; }

protected:
	static void _bind_methods();

private:
	struct Model {
		people::Rig rig;
		float tall = 1.75f;
		RID mesh[2];
	};
	struct Batch {
		RID mm, inst;
		int room = 0;
		int shown = -1;
		std::vector<float> data;
	};
	struct Folk {
		bool used = false;
		int model = 0;
		float scale = 1.0f;
		double x = 0.0, z = 0.0;
		float y = 0.0f, yaw = 0.0f;
		int frame = -1; // riding in something: place and yaw are then its own
		Vector3 at;
		int clip = people::C_STAND, old_clip = people::C_STAND;
		float mix = 1.0f, mix_rate = 0.0f;
		float phase = 0.0f, clip_at = 0.0f, old_at = 0.0f; // steps keep one phase; other clips run on their own time
		float speed = 0.0f;
		int over[2] = { 0, 0 }, old_over[2] = { 0, 0 };
		float over_mix[2] = { 1.0f, 1.0f }, over_rate[2] = { 0.0f, 0.0f }, over_at[2] = { 0.0f, 0.0f };
		int props = 0;
		people::Asks asks;
		float want_yaw = 0.0f, want_pitch = 0.0f;
		float sit = -1.0f, sit_out = 0.0f;
		float blink = 0.0f, blink_wait = 2.0f, glance_wait = 1.0f;
		bool talking = false;
		float mouth = 0.0f, mouth_at = 0.0f;
		float shown = 1.0f;
		float wet = 0.0f;
		int level = 3;
		uint32_t rng = 1;
	};

	float roll(Folk &f); // 0 to 1
	void pose(Folk &f, int id, float dt, bool close);
	void fill(Batch &b);
	Batch make_batch(const RID &mesh, bool shadow);
	void free_all();

	std::vector<Model> models;
	std::vector<Batch> near_batches, mid_batches; // by model
	Batch far_batches[FAR_LEVELS];
	Batch prop_batches[PROPS];
	float prop_reach[PROPS] = {};
	bool prop_set[PROPS] = {};
	Folk folk[MOST];
	int living = 0;
	std::vector<Transform3D> frames;
	RID scenario;
	uint32_t layers = 1;
	RID pose_tex, look_tex;
	PackedByteArray pose_bytes, look_bytes;
	bool look_dirty = true;
	float reach_near = 9.0f, reach_mid = 32.0f, reach_far = 90.0f, reach_gone = 260.0f;
	float wet = 0.0f;
	double usec = 0.0;
};

} // namespace godot
