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
#include <unordered_map>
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
	static constexpr float SPREAD = 2.6f; // how far anybody, or what they carry, can reach from the spot they stand on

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
	int get_overlay(int id, int slot) const;
	void set_props(int id, int mask);
	void set_speed(int id, double speed);
	void look_at(int id, double yaw, double pitch);
	void set_sit(int id, double height, double forward, double seconds);
	void set_talking(int id, bool on);
	void set_tilt(int id, double forward, double right);
	void set_visible(int id, double share);
	void set_hand(int id, int side, bool on, const Vector3 &at);
	// Walking on its own: along points (x, y, z in the world), keeping lat metres to the right of the line.
	void follow(int id, const PackedFloat64Array &points, double speed, double lat, double room_left, double room_right);
	// Solid things people walk round, as x, z and radius each, kept under the number of the way they stand on.
	void add_posts(int way, const PackedFloat64Array &list);
	void drop_posts(int way);
	void set_kerb(int id, double at, double drop);
	void hold(int id, double at);
	void set_gait(int id, int style, int idle);
	double path_left(int id) const;
	double path_done(int id) const;
	int doing(int id) const;
	// Whatever may run somebody over: x, z, velocity x, z, heading x, z, half length, half width, 1 if the player's.
	void set_threats(const PackedFloat64Array &list);
	void set_loose(int id, bool on);
	PackedInt32Array take_news();
	PackedInt32Array near_line(const PackedFloat64Array &from_to, double half_width) const;
	void set_frame(int id, int frame, const Vector3 &at, double yaw);
	void move_frame(int frame, const Transform3D &xf);
	Vector3 get_joint(int id, int bone) const;
	PackedFloat64Array get_place(int id) const;

	void draw(double dt, const Vector3 &eye, double origin_x, double origin_z);
	void set_wet(double w) { wet = (float)w; }
	// Light from a lamp close above, 0 to 1. It fades away unless it is told again within a second.
	void set_lit(int id, double share);
	// Somebody a job needs: when a car leaves them nowhere to go they are hidden for a moment, never taken away.
	void set_kept(int id, bool on);
	// With coarse, all but the nearest people throw the shadow of the coarsest shape, as far as reach.
	void set_shadows(bool coarse, double reach);
	// Walks on through whoever and whatever stands in the way, but never through a car.
	void set_pushing(int id, bool on);
	// People further off are moved only every so many frames: those of the third shape, and those of the last.
	void set_rests(int third, int last);
	// Metres from a place in the world to everyone, by id; -1 where there is nobody.
	PackedFloat32Array distances(double x, double z) const;
	PackedInt32Array drawn() const;
	// Whether the renderer looks for somebody where they are.
	bool in_box(int id, double origin_x, double origin_z) const;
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
		AABB box; // where the renderer takes them to be
		std::vector<float> data;
	};
	enum Doing { BUSY, WALKING, HELD, ARRIVED, CLEARING, SHAKEN, BACK };
	enum News { N_ARRIVED, N_HELD, N_FRIGHT, N_LEAP, N_GONE, N_HIDDEN };
	struct Threat {
		double x, z;
		float vx, vz, hx, hz, half_l, half_w;
		bool player;
		float bend = 0.0f, tx = 0.0f, tz = 0.0f; // how much its way turns per metre, and the way it went when that was measured
	};
	struct Post {
		double x, z;
		float r;
		int way;
	};
	struct Spot {
		double x, z;
		float y, at; // metres from the start
	};
	struct Folk {
		bool used = false;
		// Walking
		std::vector<Spot> path;
		int leg_i = 0;
		float gone = 0.0f, lat = 0.0f, lat_want = 0.0f, lat_own = 0.0f, lat_free = 0.0f, room_l = 0.0f, room_r = 0.0f;
		float kerb = 1e9f, drop = 0.0f, y_off = 0.0f;
		float hold_at = 1e9f, pace = 1.35f, now = 0.0f; // the speed wanted, and the speed reached
		int doing = BUSY, gait = 0, idle = people::C_STAND, slow_for = 0;
		bool loose = true; // looks after itself: walks, makes room, gets clear of cars
		float flee_x = 0.0f, flee_z = 0.0f, flee_v = 0.0f, flee_t = 0.0f, calm = 0.0f;
		int flee_from = -1;
		bool homing = false; // stood here when a car came: goes back to it
		double home_x = 0.0, home_z = 0.0;
		float home_yaw = 0.0f;
		bool told_held = false;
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
		float sit = -1.0f, sit_out = 0.0f, sit_share = 0.0f, sit_to = 0.0f, sit_rate = 0.0f;
		float stuck = 0.0f; // seconds they could not get past somebody
		float blink = 0.0f, blink_wait = 2.0f, glance_wait = 1.0f;
		bool talking = false;
		float mouth = 0.0f, mouth_at = 0.0f;
		float shown = 1.0f;
		float wet = 0.0f;
		float lit = 0.0f, lit_want = 0.0f, lit_left = 0.0f;
		float glance = 0.0f; // degrees the head turns by itself, now and then
		float owed = 0.0f; // time not yet moved through
		bool kept = false; // a job needs them
		bool pushing = false;
		bool posed = false; // has had a first pose
		int level = 3;
		uint32_t rng = 1;
	};

	void walk(Folk &f, int id, float dt);
	void make_room(Folk &f, int id);
	void look_for_posts(Folk &f);
	void keep_off_posts(Folk &f);
	bool walled(const Folk &f, float dx, float dz, float far) const;
	bool get_clear(Folk &f, int id, float dt);
	void keep_out(Folk &f, int id, float dt);
	Spot on_path(Folk &f, float at, Vector3 &dir) const;
	void gait_clip(Folk &f, float speed);
	void change(Folk &f, int clip, float fade);
	float roll(Folk &f); // 0 to 1
	void pose(Folk &f, int id, float dt, bool close);
	void fill(Batch &b);
	Batch make_batch(const RID &mesh, bool shadow);
	void free_all();

	std::vector<Model> models;
	std::vector<Batch> near_batches, mid_batches; // by model
	Batch far_batches[FAR_LEVELS];
	Batch shadow_batch; // only seen by the lights
	bool coarse_shadows = false;
	float shadow_reach = 90.0f;
	Batch prop_batches[PROPS];
	float prop_reach[PROPS] = {};
	bool prop_set[PROPS] = {};
	Folk folk[MOST];
	int living = 0;
	std::vector<Transform3D> frames;
	std::vector<Threat> threats;
	std::unordered_map<int64_t, std::vector<Post>> posts; // by square of the map
	int tick = 0;
	PackedInt32Array news;
	RID scenario;
	uint32_t layers = 1;
	RID pose_tex, look_tex;
	PackedByteArray pose_bytes, look_bytes;
	bool look_dirty = true;
	float reach_near = 9.0f, reach_mid = 32.0f, reach_far = 90.0f, reach_gone = 260.0f;
	int rest_third = 1, rest_last = 1;
	float wet = 0.0f;
	double usec = 0.0;
};

} // namespace godot
