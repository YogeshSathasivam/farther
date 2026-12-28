#include "people_rig.h"

#include <algorithm>
#include <cmath>

namespace people {

const int PARENT[BONES] = {
	-1, PELVIS, SPINE1, SPINE2, CHEST, NECK, HEAD, HEAD,
	CHEST, CLAV_L, UARM_L, FARM_L, FARM_L, HAND_L, FING_L, HAND_L,
	CHEST, CLAV_R, UARM_R, FARM_R, FARM_R, HAND_R, FING_R, HAND_R,
	PELVIS, THIGH_L, CALF_L, FOOT_L,
	PELVIS, THIGH_R, CALF_R, FOOT_R
};

static constexpr float RAD = 0.017453292f;

Quaternion rx(float d) { return Quaternion(std::sin(d * RAD * 0.5f), 0.0f, 0.0f, std::cos(d * RAD * 0.5f)); }
Quaternion ry(float d) { return Quaternion(0.0f, std::sin(d * RAD * 0.5f), 0.0f, std::cos(d * RAD * 0.5f)); }
Quaternion rz(float d) { return Quaternion(0.0f, 0.0f, std::sin(d * RAD * 0.5f), std::cos(d * RAD * 0.5f)); }

static inline Quaternion mix(const Quaternion &a, const Quaternion &b, float t) {
	const float s = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w < 0.0f ? -t : t;
	const float k = 1.0f - t;
	Quaternion q(a.x * k + b.x * s, a.y * k + b.y * s, a.z * k + b.z * s, a.w * k + b.w * s);
	const float n = 1.0f / std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
	return Quaternion(q.x * n, q.y * n, q.z * n, q.w * n);
}

void Rig::prepare() {
	offset[0] = joint[0];
	for (int b = 1; b < BONES; b++) {
		const int p = PARENT[b];
		offset[b] = fix[p].xform(joint[b] - joint[p]);
	}
	upper = offset[CALF_L].length();
	lower = offset[FOOT_L].length();
	leg = upper + lower;
	arm_u = offset[FARM_L].length();
	arm_f = offset[HAND_L].length();
	ankle = joint[FOOT_L].y;
	ball = joint[TOE_L] - joint[FOOT_L];
	ball.x = 0.0f;
	hip_drop = -offset[THIGH_L].y;
	stand = leg + ankle + hip_drop;
}

void blend(Pose &a, const Pose &b, float t) {
	if (t <= 0.0f) {
		return;
	}
	for (int i = 0; i < BONES; i++) {
		a.rot[i] = mix(a.rot[i], b.rot[i], t);
	}
	a.root += (b.root - a.root) * t;
	for (int s = 0; s < 2; s++) {
		a.ball[s] += (b.ball[s] - a.ball[s]) * t;
		a.foot[s] = mix(a.foot[s], b.foot[s], t);
		a.knee_out[s] += (b.knee_out[s] - a.knee_out[s]) * t;
	}
}

void sample(const std::vector<Pose> &frames, bool loop, float at, Pose &out) {
	const int n = (int)frames.size();
	if (n == 1) {
		out = frames[0];
		return;
	}
	float f;
	int i, j;
	if (loop) {
		f = (at - std::floor(at)) * n;
		i = std::min((int)f, n - 1);
		j = (i + 1) % n;
	} else {
		f = std::clamp(at, 0.0f, 1.0f) * (n - 1);
		i = std::min((int)f, n - 2);
		j = i + 1;
	}
	out = frames[i];
	blend(out, frames[j], f - i);
}

void lay_over(Pose &p, const Over &o, float at, float share) {
	if (share <= 0.0f || o.frames.empty()) {
		return;
	}
	const int n = (int)o.frames.size();
	const float f = o.loop ? (at - std::floor(at)) * n : std::clamp(at, 0.0f, 1.0f) * (n - 1);
	const int i = std::min((int)f, n - 1);
	const int j = o.loop ? (i + 1) % n : std::min(i + 1, n - 1);
	const float t = f - i;
	for (int b = 0; b < BONES; b++) {
		const float w = o.share[b] * share;
		if (w > 0.001f) {
			p.rot[b] = mix(p.rot[b], mix(o.frames[i].rot[b], o.frames[j].rot[b], t), w);
		}
	}
}

static inline Basis axes(const Vector3 &down, const Vector3 &x) {
	// The turn that takes "down" to the first and the hinge (to the right) to the second.
	const Vector3 y = -down;
	const Vector3 z = x.cross(y);
	Basis b;
	b.set_column(0, x);
	b.set_column(1, y);
	b.set_column(2, z);
	return b;
}

// Bends two bones so the end of the second reaches the target. fwd: the way the middle joint points.
static void two_bones(const Vector3 &from, Vector3 to, float a, float b, const Vector3 &fwd, float bend, Basis &ga, Basis &gb, Vector3 &mid, Vector3 &end) {
	Vector3 d = to - from;
	float l = d.length();
	const float most = (a + b) * 0.9985f;
	const float least = std::fabs(a - b) + 0.02f;
	if (l < 1e-5f) {
		d = Vector3(0, -1, 0);
		l = 1.0f;
	}
	const Vector3 dir = d / l;
	l = std::clamp(l, least, most);
	Vector3 h = dir.cross(fwd);
	const float hl = h.length();
	h = hl > 1e-4f ? h / hl : Vector3(1, 0, 0);
	const float ca = std::clamp((a * a + l * l - b * b) / (2.0f * a * l), -1.0f, 1.0f);
	const float sa = std::sqrt(1.0f - ca * ca) * bend;
	// Turning about the hinge by a positive angle swings "down" towards "forward".
	const Vector3 side = h.cross(dir);
	const Vector3 da = dir * ca + side * sa;
	mid = from + da * a;
	end = from + dir * l;
	const Vector3 db = (end - mid) / b;
	ga = axes(da, h);
	gb = axes(db.normalized(), h);
}

void solve(const Rig &rig, const Pose &pose, const Asks &asks, float *out) {
	Basis g[BONES];
	Vector3 p[BONES];
	const float leg = rig.leg;
	p[PELVIS] = Vector3(pose.root.x * leg, rig.stand + pose.root.y * leg, pose.root.z * leg);
	g[PELVIS] = Basis(pose.rot[PELVIS]);
	// Looking somewhere: mostly the head, a little neck and chest, and the eyes lead.
	const float ly = asks.look_yaw, lp = asks.look_pitch;
	for (int b = 1; b < THIGH_L; b++) {
		const int up = PARENT[b];
		Quaternion q = pose.rot[b];
		if (b == HEAD) {
			q = q * ry(ly * 0.55f) * rx(lp * 0.6f);
		} else if (b == NECK) {
			q = q * ry(ly * 0.32f) * rx(lp * 0.3f);
		} else if (b == CHEST) {
			q = q * ry(ly * 0.13f);
		} else if (b == SPINE1) {
			q = q * rx(-asks.lean) * rz(asks.roll);
		} else if (b == EYE_L || b == EYE_R) {
			q = ry(asks.eye_yaw) * rx(asks.eye_pitch);
		}
		p[b] = p[up] + g[up].xform(rig.offset[b]);
		if (b == TWIST_L || b == TWIST_R) {
			// Half of the hand's roll about the forearm.
			const Quaternion &h = pose.rot[b + 1];
			g[b] = g[up] * Basis(ry(std::atan2(h.y, h.w) * 57.29578f));
		} else {
			g[b] = g[up] * Basis(q);
		}
	}
	for (int s = 0; s < 2; s++) {
		const float w = asks.hand_share[s];
		if (!asks.hand_on[s] || w <= 0.001f) {
			continue;
		}
		const int u = UARM_L + s * ARM;
		const Vector3 want = p[u + 3] + (asks.hand[s] - p[u + 3]) * w;
		// The elbow keeps pointing the way the movement has it.
		Vector3 pole = p[u + 1] - (p[u] + p[u + 3]) * 0.5f;
		if (pole.length() < 0.01f) {
			pole = g[u].xform(Vector3(0, 0, 1));
		}
		Basis a, b;
		Vector3 mid, end;
		two_bones(p[u], want, rig.arm_u, rig.arm_f, -pole.normalized(), -1.0f, a, b, mid, end);
		const Basis turn = b * g[u + 1].transposed();
		g[u] = a;
		g[u + 1] = b;
		p[u + 1] = mid;
		for (int k = u + 2; k < CLAV_L + (s + 1) * ARM; k++) {
			g[k] = turn * g[k];
			p[k] = k == u + 2 ? mid : (k == u + 3 ? end : p[PARENT[k]] + g[PARENT[k]].xform(rig.offset[k]));
		}
	}
	for (int s = 0; s < 2; s++) {
		const int t = THIGH_L + s * LEG;
		p[t] = p[PELVIS] + g[PELVIS].xform(rig.offset[t]);
		const Basis foot(pose.foot[s]);
		const Vector3 ball(pose.ball[s].x * leg, rig.ankle + rig.ball.y + pose.ball[s].y * leg + asks.ground[s], pose.ball[s].z * leg + rig.ball.z);
		const Vector3 want = ball - foot.xform(rig.ball);
		// The knee points the way the foot does, seen from above, less so when the foot hangs down.
		Vector3 fwd = foot.get_column(2) * -0.6f + g[PELVIS].get_column(2) * -0.6f + g[PELVIS].get_column(1) * 0.35f;
		const float side = s == 0 ? -1.0f : 1.0f;
		fwd += g[PELVIS].get_column(0) * (side * pose.knee_out[s]);
		Vector3 mid, end;
		two_bones(p[t], want, rig.upper, rig.lower, fwd.normalized(), 1.0f, g[t], g[t + 1], mid, end);
		p[t + 1] = mid;
		p[t + 2] = end;
		g[t + 2] = foot;
		p[t + 3] = end + foot.xform(rig.offset[t + 3]);
		g[t + 3] = foot * Basis(pose.rot[t + 3]);
	}
	for (int b = 0; b < BONES; b++) {
		const Basis m = g[b] * rig.fix[b];
		const Vector3 o = p[b] - m.xform(rig.joint[b]);
		float *q = out + b * 12;
		for (int r = 0; r < 3; r++) {
			q[r * 4] = m.rows[r].x;
			q[r * 4 + 1] = m.rows[r].y;
			q[r * 4 + 2] = m.rows[r].z;
			q[r * 4 + 3] = o[r];
		}
	}
	// The palm lies a little below the wrist and in front of the bones.
	for (int h = 0; h < HOLDS; h++) {
		Basis m;
		Vector3 o;
		if (h == H_HAND_R || h == H_HAND_L) {
			const int b = h == H_HAND_R ? HAND_R : HAND_L;
			const float k = h == H_HAND_R ? -1.0f : 1.0f;
			m = g[b];
			o = p[b] + g[b].xform(Vector3(k * 0.030f, -0.085f, -0.005f));
		} else if (h == H_UPRIGHT) {
			o = p[HAND_R] + g[HAND_R].xform(Vector3(-0.030f, -0.085f, -0.005f));
			m = Basis(rx(asks.prop_tilt) * rz(asks.prop_roll));
		} else if (h == H_BACK) {
			m = g[CHEST];
			o = p[CHEST];
		} else {
			o = Vector3(p[PELVIS].x * 0.3f, 0.0f, 0.0f);
		}
		float *q = out + (BONES + h) * 12;
		for (int r = 0; r < 3; r++) {
			q[r * 4] = m.rows[r].x;
			q[r * 4 + 1] = m.rows[r].y;
			q[r * 4 + 2] = m.rows[r].z;
			q[r * 4 + 3] = o[r];
		}
	}
}

Vector3 joint_at(const Rig &rig, const float *out, int b) {
	const float *q = out + b * 12;
	const Vector3 &j = rig.joint[b];
	return Vector3(q[0] * j.x + q[1] * j.y + q[2] * j.z + q[3], q[4] * j.x + q[5] * j.y + q[6] * j.z + q[7], q[8] * j.x + q[9] * j.y + q[10] * j.z + q[11]);
}

} // namespace people
