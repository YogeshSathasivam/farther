#include "people_sim.h"

#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace godot {

using namespace people;

static constexpr float DEG = 57.29578f;
static constexpr int STRIDE = 16; // numbers for each drawn person: a place and four of our own

PeopleSim::PeopleSim() {
	library();
	pose_bytes.resize(WIDE * MOST * 16);
	look_bytes.resize(LOOK * MOST * 16);
	memset(pose_bytes.ptrw(), 0, pose_bytes.size());
	memset(look_bytes.ptrw(), 0, look_bytes.size());
	RenderingServer *rs = RenderingServer::get_singleton();
	pose_tex = rs->texture_2d_create(Image::create_from_data(WIDE, MOST, false, Image::FORMAT_RGBAF, pose_bytes));
	look_tex = rs->texture_2d_create(Image::create_from_data(LOOK, MOST, false, Image::FORMAT_RGBAF, look_bytes));
}

PeopleSim::~PeopleSim() { free_all(); }

void PeopleSim::free_all() {
	RenderingServer *rs = RenderingServer::get_singleton();
	if (!rs) {
		return;
	}
	auto drop = [&](Batch &b) {
		if (b.inst.is_valid()) {
			rs->free_rid(b.inst);
		}
		if (b.mm.is_valid()) {
			rs->free_rid(b.mm);
		}
		b = Batch();
	};
	for (Batch &b : near_batches) {
		drop(b);
	}
	for (Batch &b : mid_batches) {
		drop(b);
	}
	for (Batch &b : far_batches) {
		drop(b);
	}
	drop(shadow_batch);
	for (Batch &b : prop_batches) {
		drop(b);
	}
	if (pose_tex.is_valid()) {
		rs->free_rid(pose_tex);
		rs->free_rid(look_tex);
		pose_tex = RID();
		look_tex = RID();
	}
}

int PeopleSim::add_model(const PackedFloat32Array &joints, const PackedFloat32Array &fix, double tall) {
	ERR_FAIL_COND_V(joints.size() != BONES * 3 || fix.size() != BONES * 9, -1);
	Model m;
	for (int b = 0; b < BONES; b++) {
		m.rig.joint[b] = Vector3(joints[b * 3], joints[b * 3 + 1], joints[b * 3 + 2]);
		for (int r = 0; r < 3; r++) {
			m.rig.fix[b].rows[r] = Vector3(fix[b * 9 + r * 3], fix[b * 9 + r * 3 + 1], fix[b * 9 + r * 3 + 2]);
		}
	}
	m.rig.prepare();
	m.tall = (float)tall;
	models.push_back(m);
	near_batches.emplace_back();
	mid_batches.emplace_back();
	return (int)models.size() - 1;
}

void PeopleSim::set_scenario(const RID &p_scenario, int p_layers) {
	scenario = p_scenario;
	layers = (uint32_t)p_layers;
}

PeopleSim::Batch PeopleSim::make_batch(const RID &mesh, bool shadow) {
	RenderingServer *rs = RenderingServer::get_singleton();
	Batch b;
	b.mm = rs->multimesh_create();
	rs->multimesh_set_mesh(b.mm, mesh);
	b.inst = rs->instance_create2(b.mm, scenario);
	rs->instance_set_layer_mask(b.inst, layers);
	rs->instance_geometry_set_cast_shadows_setting(b.inst, shadow ? RenderingServer::SHADOW_CASTING_SETTING_ON : RenderingServer::SHADOW_CASTING_SETTING_OFF);
	rs->instance_set_visible(b.inst, false);
	return b;
}

void PeopleSim::set_model_mesh(int model, int level, const RID &mesh) {
	ERR_FAIL_INDEX(model, (int)models.size());
	(level == 0 ? near_batches : mid_batches)[model] = make_batch(mesh, true);
}

void PeopleSim::set_far_mesh(int level, const RID &mesh) {
	ERR_FAIL_INDEX(level, FAR_LEVELS);
	far_batches[level] = make_batch(mesh, level == 0 && !coarse_shadows);
	if (level == FAR_LEVELS - 1) {
		shadow_batch = make_batch(mesh, true);
		RenderingServer::get_singleton()->instance_geometry_set_cast_shadows_setting(shadow_batch.inst, RenderingServer::SHADOW_CASTING_SETTING_SHADOWS_ONLY);
	}
}

void PeopleSim::set_shadows(bool coarse, double reach) {
	coarse_shadows = coarse;
	shadow_reach = (float)reach;
	RenderingServer *rs = RenderingServer::get_singleton();
	const RenderingServer::ShadowCastingSetting own = coarse ? RenderingServer::SHADOW_CASTING_SETTING_OFF : RenderingServer::SHADOW_CASTING_SETTING_ON;
	for (const Batch &b : mid_batches) {
		if (b.inst.is_valid()) {
			rs->instance_geometry_set_cast_shadows_setting(b.inst, own);
		}
	}
	if (far_batches[0].inst.is_valid()) {
		rs->instance_geometry_set_cast_shadows_setting(far_batches[0].inst, own);
	}
}

void PeopleSim::set_prop_mesh(int prop, const RID &mesh, double reach) {
	ERR_FAIL_INDEX(prop, PROPS);
	prop_batches[prop] = make_batch(mesh, true);
	prop_reach[prop] = (float)reach;
	prop_set[prop] = true;
}

void PeopleSim::set_reach(double a, double b, double c, double d) {
	reach_near = (float)a;
	reach_mid = (float)b;
	reach_far = (float)c;
	reach_gone = (float)d;
}

float PeopleSim::roll(Folk &f) {
	f.rng ^= f.rng << 13;
	f.rng ^= f.rng >> 17;
	f.rng ^= f.rng << 5;
	return (float)(f.rng & 0xffffff) / 16777216.0f;
}

int PeopleSim::add(int model, double x, double y, double z, double yaw, double scale, const PackedFloat32Array &look, int seed) {
	ERR_FAIL_INDEX_V(model, (int)models.size(), -1);
	ERR_FAIL_COND_V(look.size() != LOOK * 4, -1);
	int id = 0;
	while (id < MOST && folk[id].used) {
		id++;
	}
	if (id == MOST) {
		return -1;
	}
	Folk f;
	f.used = true;
	f.loose = true;
	f.model = model;
	f.x = x;
	f.y = (float)y;
	f.z = z;
	f.yaw = (float)yaw;
	f.scale = (float)scale;
	f.rng = (uint32_t)seed * 2654435761u | 1u;
	f.phase = roll(f);
	f.clip_at = roll(f);
	f.over_at[0] = roll(f);
	f.over_at[1] = roll(f);
	f.blink_wait = 0.5f + 4.0f * roll(f);
	folk[id] = f;
	living++;
	memcpy(look_bytes.ptrw() + id * LOOK * 16, look.ptr(), LOOK * 16);
	look_dirty = true;
	return id;
}

void PeopleSim::remove(int id) {
	if (alive(id)) {
		folk[id].used = false;
		living--;
	}
}

void PeopleSim::clear() {
	for (Folk &f : folk) {
		f.used = false;
	}
	living = 0;
	posts.clear();
}

void PeopleSim::place(int id, double x, double y, double z, double yaw) {
	ERR_FAIL_COND(!alive(id));
	Folk &f = folk[id];
	f.x = x;
	f.y = (float)y;
	f.z = z;
	f.yaw = (float)yaw;
	f.frame = -1;
	f.homing = false;
}

void PeopleSim::play(int id, int clip, double fade) {
	ERR_FAIL_COND(!alive(id));
	ERR_FAIL_INDEX(clip, CLIPS);
	folk[id].doing = BUSY;
	folk[id].homing = false;
	change(folk[id], clip, (float)fade);
}

void PeopleSim::change(Folk &f, int clip, float fade) {
	if (f.clip == clip) {
		return;
	}
	f.old_clip = f.clip;
	f.old_at = f.clip_at;
	f.clip = clip;
	f.clip_at = library().clips[clip].loop ? f.clip_at : 0.0f;
	f.mix = fade > 0.0 ? 0.0f : 1.0f;
	f.mix_rate = fade > 0.0 ? (float)(1.0 / fade) : 0.0f;
}

void PeopleSim::set_clip_time(int id, double at) {
	ERR_FAIL_COND(!alive(id));
	folk[id].clip_at = folk[id].phase = (float)at;
}

void PeopleSim::overlay(int id, int slot, int o, double fade) {
	ERR_FAIL_COND(!alive(id));
	ERR_FAIL_INDEX(o, OVERS);
	ERR_FAIL_INDEX(slot, 2);
	Folk &f = folk[id];
	if (f.over[slot] == o) {
		return;
	}
	f.old_over[slot] = f.over[slot];
	f.over[slot] = o;
	f.over_mix[slot] = fade > 0.0 ? 0.0f : 1.0f;
	f.over_rate[slot] = fade > 0.0 ? (float)(1.0 / fade) : 0.0f;
}

int PeopleSim::get_overlay(int id, int slot) const {
	ERR_FAIL_COND_V(!alive(id), 0);
	ERR_FAIL_INDEX_V(slot, 2, 0);
	return folk[id].over[slot];
}

void PeopleSim::set_props(int id, int mask) {
	ERR_FAIL_COND(!alive(id));
	folk[id].props = mask;
}

void PeopleSim::set_speed(int id, double speed) {
	ERR_FAIL_COND(!alive(id));
	folk[id].speed = (float)speed;
}

void PeopleSim::look_at(int id, double yaw, double pitch) {
	ERR_FAIL_COND(!alive(id));
	folk[id].want_yaw = (float)yaw;
	folk[id].want_pitch = (float)pitch;
}

// Hips at this height over the feet, reached in some seconds; below 0 they stand up again.
void PeopleSim::set_sit(int id, double height, double forward, double seconds) {
	ERR_FAIL_COND(!alive(id));
	Folk &f = folk[id];
	if (height >= 0.0) {
		f.sit = (float)height;
		f.sit_out = (float)forward;
	}
	f.sit_to = height >= 0.0 ? 1.0f : 0.0f;
	f.sit_rate = seconds > 0.0 ? 1.0f / (float)seconds : 1e6f;
}

void PeopleSim::set_talking(int id, bool on) {
	ERR_FAIL_COND(!alive(id));
	folk[id].talking = on;
}

void PeopleSim::set_tilt(int id, double forward, double right) {
	ERR_FAIL_COND(!alive(id));
	folk[id].asks.prop_tilt = (float)-forward;
	folk[id].asks.prop_roll = (float)-right;
}

void PeopleSim::set_visible(int id, double share) {
	ERR_FAIL_COND(!alive(id));
	folk[id].shown = (float)share;
}

void PeopleSim::set_hand(int id, int side, bool on, const Vector3 &at) {
	ERR_FAIL_COND(!alive(id));
	ERR_FAIL_INDEX(side, 2);
	folk[id].asks.hand_on[side] = on;
	folk[id].asks.hand_share[side] = on ? 1.0f : 0.0f;
	folk[id].asks.hand[side] = at;
}

void PeopleSim::set_frame(int id, int frame, const Vector3 &at, double yaw) {
	ERR_FAIL_COND(!alive(id));
	folk[id].frame = frame;
	folk[id].at = at;
	folk[id].yaw = (float)yaw;
}

void PeopleSim::move_frame(int frame, const Transform3D &xf) {
	ERR_FAIL_COND(frame < 0 || frame > 255);
	if ((int)frames.size() <= frame) {
		frames.resize(frame + 1);
	}
	frames[frame] = xf;
}

Vector3 PeopleSim::get_joint(int id, int bone) const {
	ERR_FAIL_COND_V(!alive(id), Vector3());
	ERR_FAIL_INDEX_V(bone, BONES, Vector3());
	const float *m = (const float *)(pose_bytes.ptr() + id * WIDE * 16);
	return joint_at(models[folk[id].model].rig, m, bone) * folk[id].scale;
}

PackedFloat64Array PeopleSim::get_place(int id) const {
	PackedFloat64Array a;
	ERR_FAIL_COND_V(!alive(id), a);
	const Folk &f = folk[id];
	a.push_back(f.x);
	a.push_back(f.y);
	a.push_back(f.z);
	a.push_back(f.yaw);
	return a;
}

static inline float towards(float a, float b, float rate, float dt) { return a + (b - a) * (1.0f - std::exp(-rate * dt)); }

#include "people_walk.inc"

void PeopleSim::pose(Folk &f, int id, float dt, bool close) {
	const Library &lib = library();
	const Rig &rig = models[f.model].rig;
	const Clip &c = lib.clips[f.clip];
	const Clip &old = lib.clips[f.old_clip];
	const float leg = rig.leg * f.scale;
	// Steps keep time with the ground covered.
	const float stride = c.stride > 0.0f ? c.stride : old.stride;
	if (stride > 0.0f) {
		f.phase += f.speed * dt / (stride * leg);
		f.phase -= std::floor(f.phase);
	}
	f.clip_at += dt / c.seconds;
	f.old_at += dt / old.seconds;
	if (c.loop) {
		f.clip_at -= std::floor(f.clip_at);
	}
	f.mix = std::min(1.0f, f.mix + f.mix_rate * dt);
	Pose p;
	sample(c.frames, c.loop, c.stride > 0.0f ? f.phase : f.clip_at, p);
	if (f.mix < 1.0f) {
		Pose q;
		sample(old.frames, old.loop, old.stride > 0.0f ? f.phase : f.old_at, q);
		const float t = f.mix * f.mix * (3.0f - 2.0f * f.mix);
		blend(q, p, t);
		p = q;
	}
	for (int s = 0; s < 2; s++) {
		f.over_mix[s] = std::min(1.0f, f.over_mix[s] + f.over_rate[s] * dt);
		const Over &o = lib.overs[f.over[s]];
		f.over_at[s] += dt / o.seconds;
		f.over_at[s] -= std::floor(f.over_at[s]);
		const float t = f.over_mix[s] * f.over_mix[s] * (3.0f - 2.0f * f.over_mix[s]);
		if (f.old_over[s] && t < 1.0f) {
			const Over &was = lib.overs[f.old_over[s]];
			lay_over(p, was, was.with_step ? f.phase : f.over_at[s], f.over[s] ? 1.0f : 1.0f - t);
		}
		if (f.over[s]) {
			lay_over(p, o, o.with_step ? f.phase : f.over_at[s], t);
		}
	}
	f.sit_share += std::clamp(f.sit_to - f.sit_share, -f.sit_rate * dt, f.sit_rate * dt);
	if (f.sit_share > 0.0f) {
		// On a seat of this height, over the floor the feet are on.
		const float t = f.sit_share * f.sit_share * (3.0f - 2.0f * f.sit_share);
		p.root.y += ((f.sit / f.scale - rig.stand) / rig.leg - p.root.y) * t;
		if (f.sit_out > 0.0f) {
			for (int s = 0; s < 2; s++) {
				p.ball[s].z += (-f.sit_out / leg + (s ? 0.03f : -0.02f) - p.ball[s].z) * t;
			}
		}
	}
	// The eyes go first, the head follows.
	Asks &a = f.asks;
	a.look_yaw = towards(a.look_yaw, f.want_yaw + (f.want_yaw == 0.0f ? f.glance : 0.0f), 5.0f, dt);
	a.look_pitch = towards(a.look_pitch, f.want_pitch, 5.0f, dt);
	if (close) {
		f.glance_wait -= dt;
		if (f.glance_wait < 0.0f) {
			f.glance_wait = 0.5f + 2.6f * roll(f);
			a.eye_yaw = (roll(f) - 0.5f) * 15.0f;
			a.eye_pitch = (roll(f) - 0.62f) * 7.0f;
			// Whoever is not busy with their hands or talking looks about.
			f.glance = !f.talking && !f.over[0] && roll(f) < 0.3f ? (roll(f) - 0.5f) * 70.0f : 0.0f;
			if (roll(f) < 0.35f) {
				f.blink_wait = 0.0f; // people blink as they look elsewhere
			}
		}
		f.blink_wait -= dt;
		if (f.blink_wait < 0.0f) {
			f.blink = 1.0f;
			f.blink_wait = 1.8f + 4.5f * roll(f);
		}
		f.blink = std::max(0.0f, f.blink - dt / 0.17f);
		if (f.talking) {
			f.mouth_at += dt * (5.0f + 3.0f * std::sin(f.clip_at * 40.0f));
			const float w = std::sin(f.mouth_at * 2.7f) * 0.5f + std::sin(f.mouth_at * 4.3f + 1.0f) * 0.35f + 0.25f;
			f.mouth = towards(f.mouth, std::max(0.0f, w), 24.0f, dt);
		} else {
			f.mouth = towards(f.mouth, 0.0f, 10.0f, dt);
		}
	}
	float *out = (float *)(pose_bytes.ptrw() + id * WIDE * 16);
	solve(rig, p, a, out);
	float *extra = out + (BONES + HOLDS) * 12;
	// A blink shuts quickly and opens a little slower.
	const float b = f.blink;
	extra[0] = b > 0.65f ? (1.0f - b) / 0.35f : b / 0.65f;
	extra[1] = f.mouth;
	extra[2] = std::min(f.wet, 1.0f) * 0.98f + std::floor(f.lit * 16.0f + 0.5f); // both in one number: see person.gdshaderinc
	extra[3] = f.shown;
}

void PeopleSim::fill(Batch &b) {
	RenderingServer *rs = RenderingServer::get_singleton();
	if (!b.mm.is_valid()) {
		b.data.clear();
		return;
	}
	const int n = (int)b.data.size() / STRIDE;
	if (n > b.room) {
		b.room = std::max(8, n + n / 2);
		rs->multimesh_allocate_data(b.mm, b.room, RenderingServer::MULTIMESH_TRANSFORM_3D, false, true);
		b.box = AABB(); // it goes with the old data
	}
	if (n > 0) {
		// The renderer leaves out a group whose box is out of view, so the box lies close round the people in it, wherever
		// they are: the scene's origin can be more than a kilometre away. It has room to spare, so that it seldom changes.
		AABB tight(Vector3(b.data[3], b.data[7], b.data[11]), Vector3());
		for (int i = 1; i < n; i++) {
			const float *row = b.data.data() + i * STRIDE;
			tight.expand_to(Vector3(row[3], row[7], row[11]));
		}
		const Vector3 spare = b.box.size - tight.size;
		if (!b.box.encloses(tight.grow(SPREAD)) || std::max(spare.x, std::max(spare.y, spare.z)) > 24.0f) {
			b.box = tight.grow(SPREAD + 3.0f);
			rs->multimesh_set_custom_aabb(b.mm, b.box);
		}
		PackedFloat32Array buf;
		buf.resize(b.room * STRIDE);
		memcpy(buf.ptrw(), b.data.data(), b.data.size() * sizeof(float));
		memset(buf.ptrw() + b.data.size(), 0, (buf.size() - b.data.size()) * sizeof(float));
		rs->multimesh_set_buffer(b.mm, buf);
	}
	if (n != b.shown) {
		if (n > 0) {
			rs->multimesh_set_visible_instances(b.mm, n);
		}
		if ((n > 0) != (b.shown > 0) || b.shown < 0) {
			rs->instance_set_visible(b.inst, n > 0);
		}
		b.shown = n;
	}
	b.data.clear();
}

void PeopleSim::draw(double p_dt, const Vector3 &eye, double origin_x, double origin_z) {
	const uint64_t from = Time::get_singleton()->get_ticks_usec();
	const float dt = (float)std::min(p_dt, 0.1);
	RenderingServer *rs = RenderingServer::get_singleton();
	Vector3 middle;
	int top = 0;
	tick++;
	for (int id = 0; id < MOST; id++) {
		Folk &f = folk[id];
		if (!f.used) {
			continue;
		}
		// Far away a step can be bigger. Whoever is getting clear of a car moves every frame.
		const int rest = f.doing >= CLEARING || f.level < 2 ? 1 : (f.level == 2 ? rest_third : rest_last);
		f.owed += dt;
		const bool moves = rest <= 1 || !f.posed || (tick + id) % rest == 0;
		f.posed = true;
		const float step = std::min(f.owed, 0.15f);
		if (moves) {
			f.owed = 0.0f;
		}
		if (moves && f.loose && f.frame < 0) {
			walk(f, id, step);
		}
		if (!f.used) {
			continue;
		}
		Basis turn(Vector3(0, 1, 0), f.yaw);
		Vector3 at;
		if (f.frame >= 0) {
			if (f.frame >= (int)frames.size()) {
				continue;
			}
			turn = frames[f.frame].basis * turn;
			at = frames[f.frame].xform(f.at);
		} else {
			at = Vector3((float)(f.x - origin_x), f.y, (float)(f.z - origin_z));
		}
		const float d = at.distance_to(eye);
		// A little past each line before changing back, so nobody flickers between two shapes.
		const float near = f.level == 0 ? reach_near * 1.12f : reach_near;
		const float mid = f.level <= 1 ? reach_mid * 1.08f : reach_mid;
		const float far = f.level <= 2 ? reach_far * 1.06f : reach_far;
		f.level = d < near ? 0 : (d < mid ? 1 : (d < far ? 2 : (d < reach_gone ? 3 : 4)));
		f.wet = towards(f.wet, (f.props & 1) ? wet * 0.25f : wet, 0.15f, dt);
		f.lit_left -= dt;
		f.lit = towards(f.lit, f.lit_left > 0.0f ? f.lit_want : 0.0f, 4.0f, dt);
		if (moves) {
			pose(f, id, step, f.level < 2);
		} else {
			((float *)(pose_bytes.ptrw() + id * WIDE * 16))[(BONES + HOLDS) * 12 + 3] = f.shown;
		}
		if (f.level > 3 || f.shown <= 0.0f) {
			continue;
		}
		top = std::max(top, id + 1);
		const float s = f.scale;
		const float row[STRIDE] = {
			turn.rows[0].x * s, turn.rows[0].y * s, turn.rows[0].z * s, at.x,
			turn.rows[1].x * s, turn.rows[1].y * s, turn.rows[1].z * s, at.y,
			turn.rows[2].x * s, turn.rows[2].y * s, turn.rows[2].z * s, at.z,
			(float)id, (float)f.model, 0.0f, 0.0f
		};
		Batch &b = f.level == 0 ? near_batches[f.model] : (f.level == 1 ? mid_batches[f.model] : far_batches[f.level - 2]);
		b.data.insert(b.data.end(), row, row + STRIDE);
		if (coarse_shadows && f.level > 0 && d < shadow_reach) {
			shadow_batch.data.insert(shadow_batch.data.end(), row, row + STRIDE);
		}
		for (int k = 0; f.props >> k; k++) {
			if ((f.props >> k & 1) && k < PROPS && prop_set[k] && d < prop_reach[k]) {
				prop_batches[k].data.insert(prop_batches[k].data.end(), row, row + STRIDE);
			}
		}
	}
	if (top > 0) {
		rs->texture_2d_update(pose_tex, Image::create_from_data(WIDE, MOST, false, Image::FORMAT_RGBAF, pose_bytes), 0);
	}
	if (look_dirty) {
		look_dirty = false;
		rs->texture_2d_update(look_tex, Image::create_from_data(LOOK, MOST, false, Image::FORMAT_RGBAF, look_bytes), 0);
	}
	for (Batch &b : near_batches) {
		fill(b);
	}
	for (Batch &b : mid_batches) {
		fill(b);
	}
	for (Batch &b : far_batches) {
		fill(b);
	}
	fill(shadow_batch);
	for (Batch &b : prop_batches) {
		fill(b);
	}
	usec = (double)(Time::get_singleton()->get_ticks_usec() - from);
}

void PeopleSim::set_lit(int id, double share) {
	ERR_FAIL_COND(!alive(id));
	Folk &f = folk[id];
	if (f.lit_left <= 0.0f && f.lit < 0.01f && f.shown < 0.01f) {
		f.lit = (float)share;
	}
	f.lit_want = (float)share;
	f.lit_left = 1.0f;
}

void PeopleSim::set_kept(int id, bool on) {
	ERR_FAIL_COND(!alive(id));
	folk[id].kept = on;
}

void PeopleSim::set_pushing(int id, bool on) {
	ERR_FAIL_COND(!alive(id));
	folk[id].pushing = on;
}

void PeopleSim::set_rests(int third, int last) {
	rest_third = std::max(third, 1);
	rest_last = std::max(last, 1);
}

bool PeopleSim::in_box(int id, double origin_x, double origin_z) const {
	ERR_FAIL_COND_V(!alive(id), false);
	const Folk &f = folk[id];
	if (f.level > 3 || f.shown <= 0.0f || f.frame >= 0) {
		return true;
	}
	const Batch &b = f.level == 0 ? near_batches[f.model] : (f.level == 1 ? mid_batches[f.model] : far_batches[f.level - 2]);
	return b.box.grow(-1.0f).has_point(Vector3((float)(f.x - origin_x), f.y, (float)(f.z - origin_z)));
}

PackedFloat32Array PeopleSim::distances(double x, double z) const {
	PackedFloat32Array a;
	a.resize(MOST);
	float *w = a.ptrw();
	for (int i = 0; i < MOST; i++) {
		const Folk &f = folk[i];
		w[i] = f.used ? (float)std::sqrt((f.x - x) * (f.x - x) + (f.z - z) * (f.z - z)) : -1.0f;
	}
	return a;
}

PackedInt32Array PeopleSim::drawn() const {
	PackedInt32Array a;
	a.resize(5);
	for (int i = 0; i < 5; i++) {
		a[i] = 0;
	}
	for (const Folk &f : folk) {
		if (f.used) {
			a[std::min(f.level, 4)] += 1;
		}
	}
	return a;
}

void PeopleSim::_bind_methods() {
	ClassDB::bind_method(D_METHOD("add_model", "joints", "fix", "tall"), &PeopleSim::add_model);
	ClassDB::bind_method(D_METHOD("set_scenario", "scenario", "layers"), &PeopleSim::set_scenario);
	ClassDB::bind_method(D_METHOD("set_model_mesh", "model", "level", "mesh"), &PeopleSim::set_model_mesh);
	ClassDB::bind_method(D_METHOD("set_far_mesh", "level", "mesh"), &PeopleSim::set_far_mesh);
	ClassDB::bind_method(D_METHOD("set_prop_mesh", "prop", "mesh", "reach"), &PeopleSim::set_prop_mesh);
	ClassDB::bind_method(D_METHOD("set_reach", "near", "mid", "far", "gone"), &PeopleSim::set_reach);
	ClassDB::bind_method(D_METHOD("get_pose_texture"), &PeopleSim::get_pose_texture);
	ClassDB::bind_method(D_METHOD("get_look_texture"), &PeopleSim::get_look_texture);
	ClassDB::bind_method(D_METHOD("add", "model", "x", "y", "z", "yaw", "scale", "look", "seed"), &PeopleSim::add);
	ClassDB::bind_method(D_METHOD("remove", "id"), &PeopleSim::remove);
	ClassDB::bind_method(D_METHOD("clear"), &PeopleSim::clear);
	ClassDB::bind_method(D_METHOD("alive", "id"), &PeopleSim::alive);
	ClassDB::bind_method(D_METHOD("count"), &PeopleSim::count);
	ClassDB::bind_method(D_METHOD("place", "id", "x", "y", "z", "yaw"), &PeopleSim::place);
	ClassDB::bind_method(D_METHOD("play", "id", "clip", "fade"), &PeopleSim::play);
	ClassDB::bind_method(D_METHOD("set_clip_time", "id", "at"), &PeopleSim::set_clip_time);
	ClassDB::bind_method(D_METHOD("get_overlay", "id", "slot"), &PeopleSim::get_overlay);
	ClassDB::bind_method(D_METHOD("overlay", "id", "slot", "over", "fade"), &PeopleSim::overlay);
	ClassDB::bind_method(D_METHOD("set_props", "id", "mask"), &PeopleSim::set_props);
	ClassDB::bind_method(D_METHOD("set_speed", "id", "speed"), &PeopleSim::set_speed);
	ClassDB::bind_method(D_METHOD("look_at", "id", "yaw", "pitch"), &PeopleSim::look_at);
	ClassDB::bind_method(D_METHOD("set_sit", "id", "height", "forward", "seconds"), &PeopleSim::set_sit, DEFVAL(0.0));
	ClassDB::bind_method(D_METHOD("set_talking", "id", "on"), &PeopleSim::set_talking);
	ClassDB::bind_method(D_METHOD("set_tilt", "id", "forward", "right"), &PeopleSim::set_tilt);
	ClassDB::bind_method(D_METHOD("set_visible", "id", "share"), &PeopleSim::set_visible);
	ClassDB::bind_method(D_METHOD("set_hand", "id", "side", "on", "at"), &PeopleSim::set_hand);
	ClassDB::bind_method(D_METHOD("follow", "id", "points", "speed", "lat", "room_left", "room_right"), &PeopleSim::follow);
	ClassDB::bind_method(D_METHOD("add_posts", "way", "list"), &PeopleSim::add_posts);
	ClassDB::bind_method(D_METHOD("drop_posts", "way"), &PeopleSim::drop_posts);
	ClassDB::bind_method(D_METHOD("set_kerb", "id", "at", "drop"), &PeopleSim::set_kerb);
	ClassDB::bind_method(D_METHOD("hold", "id", "at"), &PeopleSim::hold);
	ClassDB::bind_method(D_METHOD("set_gait", "id", "style", "idle"), &PeopleSim::set_gait);
	ClassDB::bind_method(D_METHOD("path_left", "id"), &PeopleSim::path_left);
	ClassDB::bind_method(D_METHOD("path_done", "id"), &PeopleSim::path_done);
	ClassDB::bind_method(D_METHOD("doing", "id"), &PeopleSim::doing);
	ClassDB::bind_method(D_METHOD("set_threats", "list"), &PeopleSim::set_threats);
	ClassDB::bind_method(D_METHOD("set_loose", "id", "on"), &PeopleSim::set_loose);
	ClassDB::bind_method(D_METHOD("take_news"), &PeopleSim::take_news);
	ClassDB::bind_method(D_METHOD("near_line", "from_to", "half_width"), &PeopleSim::near_line);
	ClassDB::bind_method(D_METHOD("set_frame", "id", "frame", "at", "yaw"), &PeopleSim::set_frame);
	ClassDB::bind_method(D_METHOD("move_frame", "frame", "xf"), &PeopleSim::move_frame);
	ClassDB::bind_method(D_METHOD("get_joint", "id", "bone"), &PeopleSim::get_joint);
	ClassDB::bind_method(D_METHOD("get_place", "id"), &PeopleSim::get_place);
	ClassDB::bind_method(D_METHOD("draw", "dt", "eye", "origin_x", "origin_z"), &PeopleSim::draw);
	ClassDB::bind_method(D_METHOD("set_wet", "wet"), &PeopleSim::set_wet);
	ClassDB::bind_method(D_METHOD("set_lit", "id", "share"), &PeopleSim::set_lit);
	ClassDB::bind_method(D_METHOD("set_shadows", "coarse", "reach"), &PeopleSim::set_shadows);
	ClassDB::bind_method(D_METHOD("distances", "x", "z"), &PeopleSim::distances);
	ClassDB::bind_method(D_METHOD("set_kept", "id", "on"), &PeopleSim::set_kept);
	ClassDB::bind_method(D_METHOD("set_pushing", "id", "on"), &PeopleSim::set_pushing);
	ClassDB::bind_method(D_METHOD("set_rests", "third", "last"), &PeopleSim::set_rests);
	ClassDB::bind_method(D_METHOD("drawn"), &PeopleSim::drawn);
	ClassDB::bind_method(D_METHOD("in_box", "id", "origin_x", "origin_z"), &PeopleSim::in_box);
	ClassDB::bind_method(D_METHOD("get_usec"), &PeopleSim::get_usec);
}

} // namespace godot
