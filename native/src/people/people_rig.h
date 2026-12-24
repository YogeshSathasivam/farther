// The people's skeleton, their movements and how a pose becomes the numbers the graphics card needs.
// Everyone shares the same movements; legs are solved for each person, so feet stay where they are put.
#pragma once

#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <vector>

namespace people {

using godot::Basis;
using godot::Quaternion;
using godot::Vector3;

// The same order as BONES in tools/art/people/mh.py.
enum Bone {
	PELVIS, SPINE1, SPINE2, CHEST, NECK, HEAD, EYE_L, EYE_R,
	CLAV_L, UARM_L, FARM_L, TWIST_L, HAND_L, FING_L, TIPS_L, THUMB_L,
	CLAV_R, UARM_R, FARM_R, TWIST_R, HAND_R, FING_R, TIPS_R, THUMB_R,
	THIGH_L, CALF_L, FOOT_L, TOE_L,
	THIGH_R, CALF_R, FOOT_R, TOE_R,
	BONES
};
constexpr int ARM = 8; // bones from one arm to the other
constexpr int LEG = 4;
extern const int PARENT[BONES];

struct Rig {
	Vector3 joint[BONES]; // where each bone turns, as modelled
	Basis fix[BONES]; // from the modelled pose to standing with arms hanging
	Vector3 offset[BONES]; // from the parent's joint, standing with arms hanging
	float upper = 0.42f, lower = 0.42f, leg = 0.84f; // thigh, shin, both
	float arm_u = 0.28f, arm_f = 0.25f;
	float ankle = 0.07f; // height of the ankle over the sole
	Vector3 ball; // from the ankle to the ball of the foot
	float hip_drop = 0.0f; // from the pelvis joint down to the hips
	float stand = 0.93f; // height of the pelvis joint with straight legs
	void prepare();
};

// One moment of a movement. Lengths are shares of the leg's length, so they fit everyone.
struct Pose {
	Quaternion rot[BONES]; // against the parent, standing with arms hanging being none
	Vector3 root; // of the pelvis, from standing straight
	Vector3 ball[2]; // ball of each foot, over its place when standing flat (x is absolute)
	Quaternion foot[2]; // which way each foot points
	float knee_out[2] = { 0.0f, 0.0f };
};

struct Clip {
	std::vector<Pose> frames;
	float seconds = 1.0f; // of the whole movement at its own pace
	float stride = 0.0f; // leg lengths covered in one round; 0 when it stays in place
	bool loop = true;
};

enum ClipId {
	C_WALK_SLOW, C_WALK, C_WALK_FAST, C_WALK_F, C_WALK_F_FAST, C_WALK_OLD, C_WALK_CHILD, C_JOG, C_RUN,
	C_STAND, C_STAND_F, C_STAND_OLD, C_SHIFT, C_LOOK,
	C_SIT, C_SIT_CAR, C_SIT_BUS, C_STARTLE, C_JUMP, C_CROUCH, C_STEP_SIDE_L, C_STEP_SIDE_R,
	CLIPS
};

// Movements of the upper body laid over any of the above.
enum OverId {
	O_NONE, O_PHONE_EAR, O_PHONE_READ, O_UMBRELLA, O_BAG, O_STICK, O_PRAM, O_POCKETS, O_CROSSED, O_TALK, O_TALK_B, O_LISTEN,
	O_WAVE, O_HAIL, O_POLE, O_LAP, O_HANDS_UP, O_POINT, O_HAND_HELD, O_CLASP, O_LEAD,
	OVERS
};

struct Over {
	std::vector<Pose> frames;
	float seconds = 1.0f;
	float share[BONES] = {}; // how much of each bone it takes over
	bool loop = true;
	bool with_step = false; // keeps time with the feet
};

struct Library {
	Clip clips[CLIPS];
	Over overs[OVERS];
	Library();
};
const Library &library();

Quaternion rx(float deg);
Quaternion ry(float deg);
Quaternion rz(float deg);
void blend(Pose &a, const Pose &b, float t); // a becomes the mix
void sample(const std::vector<Pose> &frames, bool loop, float at, Pose &out); // at: 0 to 1
void lay_over(Pose &p, const Over &o, float at, float share);

// What is asked of one person this frame beyond their movement.
struct Asks {
	float look_yaw = 0.0f, look_pitch = 0.0f; // of the head and eyes, degrees
	float eye_yaw = 0.0f, eye_pitch = 0.0f;
	float lean = 0.0f, roll = 0.0f;
	bool hand_on[2] = { false, false };
	Vector3 hand[2]; // where a hand should be, in the person's own space, metres
	float hand_share[2] = { 0.0f, 0.0f };
	float prop_tilt = 0.0f, prop_roll = 0.0f; // of what is held upright: forward, to the right
	float ground[2] = { 0.0f, 0.0f }; // height under each foot against the person's own
};

// Where things that are carried or worn hang: after the bones, each like a bone of its own.
enum Hold { H_HAND_R, H_HAND_L, H_UPRIGHT, H_BACK, H_GROUND, HOLDS };
// H_HAND: in the palm, turning with it. H_UPRIGHT: in the right palm but standing up (umbrella, stick).
// H_BACK: between the shoulders. H_GROUND: on the floor under the person (pram).

// out: 12 floats a bone and hold, the rows of a 3 by 4 matrix from the modelled place to the person's own space.
void solve(const Rig &rig, const Pose &pose, const Asks &asks, float *out);
// The same for one bone's joint, after solve: used for hands holding things and for tests.
Vector3 joint_at(const Rig &rig, const float *out, int bone);

} // namespace people
