#include "vehicle_sim.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace {

const double PI = 3.14159265358979323846;
const double GRAVITY = 9.81;
const int SUBSTEPS = 8;
const double ABS_RATE = 30.0; // how fast anti-lock brings a wheel to the slip it wants, per second
const double LONG_RELAX = 0.16; // metres a tyre rolls to build most of its pull

struct SurfaceProps {
	double mu_dry, mu_wet, rolling, shape, peak_scale;
	bool loose;
};

// Indexed by the surface ids shared with the world generator, plus ice.
const SurfaceProps SURFACES[9] = {
	{ 1.00, 0.72, 0.012, 1.42, 1.0, false }, // asphalt
	{ 0.62, 0.55, 0.030, 1.25, 1.8, true }, // gravel
	{ 0.52, 0.34, 0.055, 1.30, 1.6, true }, // grass
	{ 0.58, 0.36, 0.045, 1.25, 1.8, true }, // dirt, mud when wet
	{ 0.46, 0.50, 0.150, 1.15, 2.4, true }, // sand
	{ 0.30, 0.28, 0.060, 1.20, 2.0, true }, // snow
	{ 0.80, 0.60, 0.020, 1.38, 1.2, false }, // rock
	{ 0.35, 0.35, 0.300, 1.20, 2.0, true }, // shallow water
	{ 0.12, 0.10, 0.010, 1.30, 1.0, false }, // ice
};

inline double clampd(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline double lerpd(double a, double b, double t) { return a + (b - a) * t; }
inline double smooth(double e0, double e1, double x) {
	double t = clampd((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}
inline double sgn(double v) { return v > 0.0 ? 1.0 : (v < 0.0 ? -1.0 : 0.0); }

double dget(const Dictionary &d, const char *k, double def) {
	return d.has(k) ? (double)d[k] : def;
}

} // namespace

VehicleSim::VehicleSim() {
	curve_rpm = { 800.0, 2500.0, 4500.0, 6500.0, 7000.0 };
	curve_torque = { 110.0, 180.0, 200.0, 170.0, 120.0 };
	gears = { 3.5, 2.1, 1.45, 1.1, 0.88, 0.72 };
}

void VehicleSim::configure(const Dictionary &cfg) {
	mass = dget(cfg, "mass", mass);
	cda = dget(cfg, "cda", cda);
	cda_side = dget(cfg, "cda_side", cda_side);
	cla_front = dget(cfg, "cla_front", 0.0);
	cla_rear = dget(cfg, "cla_rear", 0.0);
	cp_height = dget(cfg, "cp_height", 0.1);
	cp_forward = dget(cfg, "cp_forward", 0.0);
	max_steer = dget(cfg, "max_steer_deg", 34.0) * PI / 180.0;
	steer_ratio = dget(cfg, "steer_ratio", 14.0);

	mu_base = dget(cfg, "tyre_mu", 1.05);
	load_sens = dget(cfg, "tyre_load_sens", 0.12);
	peak_slip_ratio = dget(cfg, "tyre_peak_slip_ratio", 0.10);
	peak_slip_angle = dget(cfg, "tyre_peak_slip_angle_deg", 8.0) * PI / 180.0;
	tyre_offroad = dget(cfg, "tyre_offroad", 0.0);
	relax_length = dget(cfg, "tyre_relax_length", 0.35);
	roll_centre = dget(cfg, "roll_centre", 0.06);
	pneu_trail = dget(cfg, "pneumatic_trail", 0.035);
	mech_trail = dget(cfg, "mechanical_trail", 0.018);

	electric = cfg.has("electric") ? (bool)cfg["electric"] : false;
	if (cfg.has("torque_curve")) {
		PackedFloat32Array tc = cfg["torque_curve"];
		curve_rpm.clear();
		curve_torque.clear();
		for (int64_t i = 0; i + 1 < tc.size(); i += 2) {
			curve_rpm.push_back(tc[i]);
			curve_torque.push_back(tc[i + 1]);
		}
	}
	idle_rpm = dget(cfg, "idle_rpm", electric ? 0.0 : 850.0);
	redline_rpm = dget(cfg, "redline_rpm", 6800.0);
	stall_rpm = dget(cfg, "stall_rpm", 380.0);
	engine_inertia = dget(cfg, "engine_inertia", 0.16);
	engine_friction = dget(cfg, "engine_friction", 18.0);
	engine_friction_rpm = dget(cfg, "engine_friction_per_krpm", 9.0);
	turbo_gain = dget(cfg, "turbo_gain", 0.0);
	turbo_spool_lo = dget(cfg, "turbo_spool_lo", 1800.0);
	turbo_spool_hi = dget(cfg, "turbo_spool_hi", 3600.0);
	regen_torque = dget(cfg, "regen_torque", 0.0);
	if (cfg.has("gears")) {
		PackedFloat32Array g = cfg["gears"];
		gears.clear();
		for (int64_t i = 0; i < g.size(); i++) {
			gears.push_back(g[i]);
		}
	}
	reverse_ratio = dget(cfg, "reverse_ratio", 3.4);
	final_drive = dget(cfg, "final_drive", 3.9);
	low_range_ratio = dget(cfg, "low_range_ratio", 2.6);
	has_low_range = cfg.has("low_range_ratio");
	shift_time = dget(cfg, "shift_time", 0.25);
	clutch_capacity = dget(cfg, "clutch_capacity", 500.0);
	clutch_bite = dget(cfg, "clutch_bite", 0.5);
	lsd_preload = dget(cfg, "lsd_preload", 30.0);
	centre_lock = dget(cfg, "centre_lock", 0.0);

	towed = cfg.has("towed") ? (bool)cfg["towed"] : false;
	start_gear = std::clamp((int)dget(cfg, "start_gear", 1.0), 1, std::max(1, (int)gears.size()));
	clutch_span = dget(cfg, "clutch_span", 650.0);
	engine_brake = dget(cfg, "engine_brake", 0.0);
	brake_lag = dget(cfg, "brake_lag", 0.0);
	speed_limit = dget(cfg, "speed_limit_kmh", 0.0) / 3.6;
	rolling_scale = dget(cfg, "rolling_scale", 1.0);
	shift_band[0] = redline_rpm * 0.42;
	shift_band[1] = redline_rpm * 0.94;
	shift_band[2] = idle_rpm * 1.45;
	shift_band[3] = redline_rpm * 0.50;
	if (cfg.has("shift_band")) {
		PackedFloat32Array sb = cfg["shift_band"];
		for (int i = 0; i < 4 && i < sb.size(); i++) {
			shift_band[i] = sb[i];
		}
	}

	// --- Axles, from the front. See VehicleSpecs.axles for what each may say.
	Vector3 com = cfg.has("com") ? (Vector3)cfg["com"] : Vector3();
	com_z = com.z;
	Array list = cfg.has("axles") ? (Array)cfg["axles"] : Array();
	axle_count = std::clamp((int)list.size(), 1, MAX_AXLES);
	count = axle_count * 2;
	double brake_total = dget(cfg, "brake_torque", 6500.0);
	double hb = dget(cfg, "handbrake_torque", 2600.0);
	double zeta = dget(cfg, "damping_ratio", 0.65);
	for (int k = 0; k < axle_count; k++) {
		Dictionary d = k < list.size() ? (Dictionary)list[k] : Dictionary();
		Axle &ax = axles[k];
		ax.z = dget(d, "z", 0.0);
		ax.track = dget(d, "track", 1.55);
		ax.steer = dget(d, "steer", 0.0);
		ax.drive = dget(d, "drive", 0.0);
		ax.arb = dget(d, "arb", 10000.0);
		ax.lsd = dget(d, "lsd", 0.0);
		ax.rear = ax.z > com.z;
		ax.air = d.has("air") ? (bool)d["air"] : false;
		ax.group = std::clamp((int)dget(d, "group", k), 0, MAX_AXLES - 1);
		for (int j = 0; j < 2; j++) {
			Wheel &w = wheels[k * 2 + j];
			w.radius = dget(d, "radius", dget(cfg, "wheel_radius", 0.33));
			w.pos = Vector3((float)(ax.track * (j == 0 ? -0.5 : 0.5)), (float)w.radius, (float)ax.z);
			w.inertia = dget(d, "inertia", dget(cfg, "wheel_inertia", 1.3));
			w.travel_up = dget(cfg, "travel_up", 0.09);
			w.travel_down = dget(cfg, "travel_down", 0.11);
			// The load the springs and tyres are made for. Air springs are pumped to suit what is really on them.
			w.static_load = dget(d, "rated", dget(d, "load", mass / axle_count)) * GRAVITY * 0.5;
			double freq = dget(d, "freq", 1.6);
			double corner_mass = w.static_load / GRAVITY;
			w.spring = corner_mass * (2.0 * PI * freq) * (2.0 * PI * freq);
			double c_crit = 2.0 * std::sqrt(w.spring * corner_mass);
			w.damp_bump = zeta * c_crit * 0.75;
			w.damp_rebound = zeta * c_crit * 1.35;
			w.grip = dget(d, "grip", 1.0);
			w.unsprung = dget(cfg, "unsprung", 14.0 + corner_mass * 0.075);
			w.tyre_k = w.static_load * dget(cfg, "tyre_stiffness", 62.0);
			w.tyre_c = 2.0 * 0.12 * std::sqrt(w.tyre_k * w.unsprung);
			w.tyre_sag = w.static_load / w.tyre_k;
			w.steered = ax.steer != 0.0;
			w.drive_share = ax.drive * 0.5;
			w.brake_torque = brake_total * dget(d, "brake", 1.0 / axle_count) * 0.5;
			w.handbrake_torque = hb * dget(d, "handbrake", 0.0) * 0.5;
			w.ground_id = 0;
		}
		ax.load = dget(d, "load", mass / axle_count);
	}
	double sum = 0.0;
	int fixed = 0;
	for (int k = 0; k < axle_count; k++) {
		if (axles[k].steer == 0.0) {
			sum += axles[k].z;
			fixed++;
		}
	}
	fixed_z = fixed > 0 ? sum / fixed : axles[axle_count - 1].z;
	contacts.resize(count * CONTACT_STRIDE);
	contacts.fill(0.0f);
	points.resize(count);
	double wid = dget(cfg, "width", 1.8), len = dget(cfg, "length", std::fabs(axles[axle_count - 1].z - axles[0].z) * 1.6);
	body_inertia = mass * (len * len + wid * wid) / 12.0;
	carried = 0.0;
	update_arms();
	pump();
	reset_state();
}

void VehicleSim::reset_state() {
	for (int i = 0; i < count; i++) {
		Wheel &w = wheels[i];
		w.omega = 0.0;
		w.prev_g = w.travel_down;
		w.hub = w.travel_down;
		w.hub_vel = 0.0;
		w.ux = w.uy = 0.0;
		w.slip_angle = 0.0;
		w.temp = air_temp + 20.0;
		w.abs_slip = -1.0;
		w.esc_brake = 0.0;
		w.had_contact = false;
		w.angle = 0.0;
	}
	brake_now = 0.0;
	engine_omega = idle_rpm * 2.0 * PI / 60.0;
	boost = 0.0;
	gear = towed ? 0 : (electric ? 1 : (auto_gears ? start_gear : 0));
	pending_gear = gear;
	shift_timer = 0.0;
	drive_mode = 1;
	stalled = false;
	tc_mod = 1.0;
	bog_time = bog = 0.0;
	clutch_lock = 0.0;
	grind = false;
	ref_yaw = ref_side = 0.0;
	front_slide = rear_slide = 0.0;
	esc_over = esc_under = esc_lamp = abs_lamp = tc_lamp = 0.0;
	esc_over_on = esc_under_on = false;
}

void VehicleSim::set_inputs(double p_steer, double p_throttle, double p_brake, double p_clutch, double p_handbrake) {
	steer = clampd(p_steer, -1.0, 1.0);
	throttle = clampd(p_throttle, 0.0, 1.0);
	brake = clampd(p_brake, 0.0, 1.0);
	clutch = clampd(p_clutch, 0.0, 1.0);
	handbrake = clampd(p_handbrake, 0.0, 1.0);
}

void VehicleSim::set_assists(double p_abs, double p_tc, double p_esc, bool p_auto_gears, bool p_auto_clutch, bool p_allow_stall) {
	abs_level = p_abs;
	tc_level = p_tc;
	esc_level = p_esc;
	auto_gears = p_auto_gears;
	auto_clutch = p_auto_clutch || p_auto_gears;
	allow_stall = p_allow_stall && !auto_clutch;
}

void VehicleSim::set_environment(double p_air_density, const Vector3 &p_wind, double p_wetness, double p_snow, double p_air_temp) {
	air_density = p_air_density;
	wind = p_wind;
	wetness = clampd(p_wetness, 0.0, 1.0);
	snow = clampd(p_snow, 0.0, 1.0);
	air_temp = p_air_temp;
}

double VehicleSim::engine_curve(double rpm) const {
	if (curve_rpm.empty()) {
		return 0.0;
	}
	if (rpm <= curve_rpm.front()) {
		return curve_torque.front();
	}
	for (size_t i = 1; i < curve_rpm.size(); i++) {
		if (rpm <= curve_rpm[i]) {
			double t = (rpm - curve_rpm[i - 1]) / std::max(curve_rpm[i] - curve_rpm[i - 1], 1.0);
			return lerpd(curve_torque[i - 1], curve_torque[i], t);
		}
	}
	return curve_torque.back();
}

double VehicleSim::ratio_of(int g) const {
	double r = g < 0 ? -reverse_ratio : gears[(size_t)std::clamp<int>(g, 1, (int)gears.size()) - 1];
	return r * final_drive * (low_range && has_low_range ? low_range_ratio : 1.0);
}

double VehicleSim::total_ratio() const {
	if (gear == 0 || towed) {
		return 0.0;
	}
	if (electric) {
		double r = gears.empty() ? 9.0 : gears[0];
		return (gear < 0 ? -r : r) * final_drive;
	}
	return ratio_of(gear);
}

double VehicleSim::get_rpm() const {
	return engine_omega * 60.0 / (2.0 * PI);
}

void VehicleSim::shift_up() {
	if (electric || shift_timer > 0.0) {
		return;
	}
	int target = std::min<int>(gear + 1, (int)gears.size());
	if (target != gear) {
		pending_gear = target;
		shift_timer = gear == 0 || target == 0 ? 0.08 : shift_time;
	}
}

void VehicleSim::shift_down() {
	if (electric || shift_timer > 0.0) {
		return;
	}
	int target = std::max(gear - 1, -1);
	if (target == -1 && speed_fwd > 2.0) {
		return; // no reverse while rolling forwards
	}
	if (target >= 1) {
		// Refuse a downshift that would over-rev the engine.
		double r = ratio_of(target);
		double w = 0.0;
		for (int i = 0; i < count; i++) {
			w += wheels[i].omega * wheels[i].drive_share;
		}
		if (w * r * 60.0 / (2.0 * PI) > redline_rpm * 1.08) {
			return;
		}
	}
	if (target != gear) {
		pending_gear = target;
		shift_timer = gear == 0 || target == 0 ? 0.08 : shift_time;
	}
}

void VehicleSim::set_gear(int64_t g) {
	if (electric) {
		drive_mode = g > 0 ? 1 : (g < 0 ? -1 : 0);
		return;
	}
	int target = (int)std::clamp<int64_t>(g, -1, (int64_t)gears.size());
	if (target == gear) {
		return;
	}
	if (auto_clutch) {
		pending_gear = target;
		shift_timer = 0.12;
		return;
	}
	if (target != 0 && clutch < 0.55) {
		// Shifting without the clutch only works when the speeds already match.
		double r = ratio_of(target);
		double w = 0.0;
		for (int i = 0; i < count; i++) {
			w += wheels[i].omega * wheels[i].drive_share;
		}
		if (std::fabs(engine_omega - w * r) > 45.0) {
			grind = true;
			gear = 0;
			pending_gear = 0;
			return;
		}
	}
	gear = target;
	pending_gear = target;
}

void VehicleSim::set_drive_mode(int64_t mode) {
	drive_mode = mode > 0 ? 1 : (mode < 0 ? -1 : 0);
}

void VehicleSim::set_low_range(bool on) {
	low_range = on && has_low_range;
}

void VehicleSim::start_engine() {
	if (stalled) {
		stalled = false;
		engine_omega = idle_rpm * 2.0 * PI / 60.0;
	}
}

void VehicleSim::update_auto_gearbox(double dt) {
	shift_cooldown = std::max(0.0, shift_cooldown - dt);
	if (shift_timer > 0.0) {
		shift_timer -= dt;
		if (shift_timer <= shift_time * 0.5) {
			gear = pending_gear;
		}
		if (shift_timer <= 0.0) {
			shift_timer = 0.0;
			gear = pending_gear;
		}
	}
	if (towed) {
		gear = pending_gear = 0;
		return;
	}
	if (electric) {
		gear = drive_mode;
		pending_gear = gear;
		return;
	}
	if (!auto_gears || shift_timer > 0.0) {
		return;
	}
	if (drive_mode == 0) {
		gear = pending_gear = 0;
		return;
	}
	if (drive_mode < 0) {
		if (gear != -1) {
			pending_gear = -1;
			shift_timer = 0.15;
		}
		return;
	}
	if (gear < 1) {
		pending_gear = start_gear;
		shift_timer = 0.15;
		return;
	}
	if (shift_cooldown > 0.0) {
		return;
	}
	double rpm = get_rpm();
	double up_rpm = lerpd(shift_band[0], shift_band[1], throttle);
	double down_rpm = lerpd(shift_band[2], shift_band[3], throttle * throttle);
	int n = (int)gears.size();
	if (rpm > up_rpm && gear < n && clutch_lock > 0.9) {
		// Skip the shift if the wheels are spinning; it would only hunt.
		bool spinning = false;
		for (int i = 0; i < count; i++) {
			if (wheels[i].drive_share > 0.0 && wheels[i].slip_ratio > 0.25) {
				spinning = true;
			}
		}
		if (!spinning || rpm > redline_rpm * 0.97) {
			pending_gear = gear + 1;
			// A lorry's many gears are close together: take two or three at once when the engine will still pull.
			for (int skip = 2; skip <= 3 && gears.size() >= 9 && gear + skip <= n; skip++) {
				if (rpm * ratio_of(gear + skip) / ratio_of(gear) > down_rpm * lerpd(1.08, 1.22, throttle)) {
					pending_gear = gear + skip;
				}
			}
			shift_timer = shift_time;
			shift_cooldown = shift_time + 0.5;
		}
	} else if (rpm < down_rpm && gear > start_gear) {
		double after = rpm * gears[(size_t)gear - 2] / gears[(size_t)gear - 1];
		if (after < redline_rpm * 0.88) {
			pending_gear = gear - 1;
			for (int skip = 2; skip <= 4 && gears.size() >= 9 && gear - skip >= start_gear; skip++) {
				if (rpm * ratio_of(gear - skip + 1) / ratio_of(gear) < down_rpm && rpm * ratio_of(gear - skip) / ratio_of(gear) < shift_band[1] * 0.9) {
					pending_gear = gear - skip;
				}
			}
			shift_timer = shift_time;
			shift_cooldown = shift_time + 0.4;
		}
	}
}

// Grip from how far the contact patch is stretched. The pull rises to its peak
// and then falls away gently; pulling along and across share the same grip.
void VehicleSim::tyre_force(double mu, double shape_c, double peak_scale, double fz, double ux, double uy, double &fx, double &fy, double &rho) const {
	double sx = ux / (LONG_RELAX * peak_slip_ratio * peak_scale);
	double sy = uy / (relax_length * std::tan(peak_slip_angle * peak_scale));
	rho = std::sqrt(sx * sx + sy * sy);
	if (rho < 1e-7) {
		fx = fy = 0.0;
		return;
	}
	double b = std::tan(PI / (2.0 * shape_c));
	double f = mu * fz * std::sin(shape_c * std::atan(b * rho));
	fx = f * sx / rho;
	fy = -f * sy / rho;
}

// How a steady car of this weight and size would answer the steering: two axles, tyres that give way at the same
// slip as the real ones, and a rear that always holds. It has the lag, the understeer and the grip limit of the
// real car, so the two only part company when the real one is truly sliding.
void VehicleSim::update_reference(double dt, double delta, double yaw_rate, double v_right, const double *mu) {
	if (speed_fwd < 5.0 || mu[0] <= 0.0 || mu[1] <= 0.0) {
		ref_yaw = yaw_rate;
		ref_side = -v_right;
		return;
	}
	double v = speed_fwd;
	double heavy = mass + carried;
	double fzf = heavy * GRAVITY * arm_r / (arm_f + arm_r), fzr = heavy * GRAVITY * arm_f / (arm_f + arm_r);
	double shape = 1.4, b = std::tan(PI / (2.0 * shape));
	double tp = std::tan(peak_slip_angle);
	const int N = 4;
	double h = dt / N;
	for (int k = 0; k < N; k++) {
		// To the left is positive here.
		double af = std::tan(-delta) - (ref_side + arm_f * ref_yaw) / v;
		double ar = -(ref_side - arm_r * ref_yaw) / v;
		double sf = clampd(af / tp, -1.0, 1.0), sr = clampd(ar / tp, -1.0, 1.0);
		double ff = 0.94 * mu[0] * fzf * std::sin(shape * std::atan(b * sf));
		double fr = 1.02 * mu[1] * fzr * std::sin(shape * std::atan(b * sr));
		if (std::fabs(ar) > tp) {
			fr *= 1.0 + 0.6 * std::min(std::fabs(ar) / tp - 1.0, 1.0);
		}
		ref_side += h * ((ff + fr) / heavy - v * ref_yaw);
		ref_yaw += h * (arm_f * ff - arm_r * fr) / yaw_inertia;
	}
}

// Where the weight sits between the front and the rear axles, seen from above.
void VehicleSim::update_arms() {
	double heavy = mass + carried;
	double middle = (com_z * mass + carried_z * carried) / heavy;
	double z[2] = { 0.0, 0.0 };
	double n[2] = { 0.0, 0.0 };
	for (int k = 0; k < axle_count; k++) {
		z[axles[k].rear ? 1 : 0] += axles[k].z;
		n[axles[k].rear ? 1 : 0] += 1.0;
	}
	arm_f = n[0] > 0.0 ? std::max(middle - z[0] / n[0], 0.1) : 0.1;
	arm_r = n[1] > 0.0 ? std::max(z[1] / n[1] - middle, 0.1) : 0.1;
	double d = carried_z - middle, e = com_z - middle;
	yaw_inertia = body_inertia + mass * e * e + carried * d * d;
}

// A trailer resting on the vehicle: its weight counts when judging how the vehicle should turn.
void VehicleSim::set_carried(double p_mass, double p_z) {
	carried = std::max(p_mass, 0.0);
	carried_z = p_z;
	update_arms();
	pump();
}

// Pumps the air springs up for the load they are about to carry, so nothing jumps or sags when a trailer comes or
// goes. Steel springs always stand at 1.
void VehicleSim::pump() {
	double z[2] = { 0.0, 0.0 }, rated[2] = { 0.0, 0.0 };
	for (int k = 0; k < axle_count; k++) {
		int end = axles[k].rear ? 1 : 0;
		z[end] += axles[k].z * wheels[k * 2].static_load;
		rated[end] += wheels[k * 2].static_load;
	}
	double front = 0.0; // the front axles' share of what is carried
	if (rated[0] > 0.0 && rated[1] > 0.0) {
		front = (z[1] / rated[1] - carried_z) / (z[1] / rated[1] - z[0] / rated[0]);
	}
	for (int k = 0; k < axle_count; k++) {
		int end = axles[k].rear ? 1 : 0;
		double now = axles[k].load + carried * (end == 0 ? front : 1.0 - front) * wheels[k * 2].static_load / std::max(rated[end], 1.0);
		level[k] = axles[k].air ? clampd(now * GRAVITY * 0.5 / wheels[k * 2].static_load, 0.12, 1.6) : 1.0;
	}
}

// Air springs are pumped up or let down slowly until the vehicle stands level.
void VehicleSim::update_level(double dt) {
	double low[MAX_AXLES] = {}, n[MAX_AXLES] = {};
	for (int k = 0; k < axle_count; k++) {
		const Wheel &l = wheels[k * 2], &r = wheels[k * 2 + 1];
		if (axles[k].air && l.had_contact && r.had_contact) {
			low[axles[k].group] += (l.hub + r.hub) * 0.5 - l.travel_down;
			n[axles[k].group] += 1.0;
		}
	}
	for (int k = 0; k < axle_count; k++) {
		int g = axles[k].group;
		if (axles[k].air && n[g] > 0.0) {
			level[k] = clampd(level[k] * (1.0 + clampd(low[g] / n[g] * 9.0, -0.6, 0.6) * dt), 0.12, 1.6);
		}
	}
}

void VehicleSim::set_ground(const Callable &p_surface, const Callable &p_puddle) {
	surface_lookup = p_surface;
	puddle_lookup = p_puddle;
}

void VehicleSim::set_body(const RID &p_body, int64_t p_mask) {
	query.instantiate();
	query->set_collision_mask((uint32_t)p_mask);
	ignored.clear();
	ignored.push_back(p_body);
	query->set_exclude(ignored);
}

void VehicleSim::add_ignored(const RID &p_body) {
	ignored.push_back(p_body);
	query->set_exclude(ignored);
}

// Feels for the ground under each wheel with five rays along the tyre, so an edge is climbed a little at a time, as a
// round wheel climbs it. They start at the top of the tyre at full travel, never underground.
void VehicleSim::feel(PhysicsDirectSpaceState3D *space, const Transform3D &xf) {
	static const Variant K_POSITION = String("position"), K_NORMAL = String("normal"), K_COLLIDER = String("collider"), K_ID = String("collider_id");
	static const StringName SURFACE = "surface";
	static const double REACH[5] = { -0.42, 0.0, 0.42, 0.85, -0.85 }; // ahead of the axle, in wheel radii
	static const double RISE[5] = { 0.0925, 0.0, 0.0925, 0.4732, 0.4732 }; // how much higher a round tyre is there
	Vector3 up = xf.basis.get_column(1), fwd = -xf.basis.get_column(2);
	float *c = contacts.ptrw();
	Vector3 *pt = points.ptrw();
	for (int i = 0; i < count; i++, c += CONTACT_STRIDE) {
		Wheel &w = wheels[i];
		Vector3 top = xf.xform(w.pos + Vector3(0, 1, 0) * (float)(w.travel_up + w.radius));
		double length = w.travel_up + w.travel_down + w.radius * 2.0 + 0.05;
		Vector3 along = w.steered ? fwd.rotated(up, (float)-w.angle) : fwd;
		double axle = w.travel_up + w.radius + w.travel_down - w.hub;
		double best = -1e9;
		Vector3 pos, normal;
		Dictionary found;
		for (int k = 0; k < 5; k++) {
			double ahead = REACH[k] * w.radius;
			Vector3 from = top + along * (float)ahead;
			query->set_from(from);
			query->set_to(from - up * (float)length);
			Dictionary hit = space->intersect_ray(query);
			if (hit.is_empty()) {
				continue;
			}
			Vector3 n = hit[K_NORMAL];
			if (n.dot(up) < 0.25f) {
				continue; // a wall, not something to drive on
			}
			if (n.dot(up) < 0.85f) {
				// The side of a kerb: the tyre bends round its edge and is lifted, not pushed back down.
				Vector3 flat = (n - up * n.dot(up)).normalized();
				n = flat * 0.5268f + up * 0.85f;
			}
			Vector3 at = hit[K_POSITION];
			double down = from.distance_to(at);
			if (k != 1 && down < axle) {
				continue; // no wheel climbs what is higher than its own axle
			}
			// The tyre is round: its underside is higher ahead of and behind the middle.
			double compression = length - 0.05 - down - RISE[k] * w.radius;
			if (k < 3) {
				normal += n * (k == 1 ? 1.0f : 0.5f);
			} else if (compression > best && compression > 0.0) {
				normal += n * 0.5f;
			}
			if (compression > best) {
				best = compression;
				pos = at - along * (float)ahead;
				found = hit;
			}
		}
		if (best < -0.045) {
			c[0] = 0.0f;
			pt[i] = top - up * (float)length;
			continue;
		}
		normal.normalize();
		uint64_t id = (uint64_t)found[K_ID];
		if (id != w.ground_id) {
			w.ground_id = id;
			Object *what = found[K_COLLIDER];
			w.ground_surface = what != nullptr && what->has_meta(SURFACE) ? (int)what->get_meta(SURFACE) : -1;
		}
		int surface = w.ground_surface;
		if (surface < 0) {
			surface = surface_lookup.is_valid() ? (int)surface_lookup.call(pos) : 0;
		}
		c[0] = 1.0f;
		c[1] = (float)best;
		c[2] = pos.x;
		c[3] = pos.y;
		c[4] = pos.z;
		c[5] = normal.x;
		c[6] = normal.y;
		c[7] = normal.z;
		c[8] = (float)surface;
		c[9] = wetness > 0.3 && puddle_lookup.is_valid() ? (float)(double)puddle_lookup.call(pos) : 0.0f;
		pt[i] = pos;
	}
}

PackedFloat32Array VehicleSim::drive(PhysicsDirectSpaceState3D *space, double dt, const Transform3D &xf, const Vector3 &com_world, const Vector3 &lin_vel, const Vector3 &ang_vel) {
	if (space != nullptr && query.is_valid()) {
		feel(space, xf);
	}
	return step(dt, xf, com_world, lin_vel, ang_vel, contacts);
}

PackedFloat32Array VehicleSim::step(double dt, const Transform3D &xf, const Vector3 &com_world, const Vector3 &lin_vel, const Vector3 &ang_vel, const PackedFloat32Array &p_contacts) {
	PackedFloat32Array out;
	out.resize(OUT_HEADER + count * OUT_WHEEL_STRIDE);
	float *o = out.ptrw();
	if (p_contacts.size() < count * CONTACT_STRIDE || dt <= 0.0) {
		for (int64_t i = 0; i < out.size(); i++) {
			o[i] = 0.0f;
		}
		return out;
	}
	const float *c = p_contacts.ptr();
	Vector3 right = xf.basis.get_column(0), up = xf.basis.get_column(1), fwd = -xf.basis.get_column(2);
	speed_fwd = lin_vel.dot(fwd);
	double speed = lin_vel.length();
	double yaw_rate = ang_vel.dot(up);

	bool was_grinding = grind;
	update_auto_gearbox(dt);

	// Air brakes answer a moment after the pedal.
	brake_now = brake_lag > 0.0 ? brake_now + (brake - brake_now) * std::min(1.0, dt / (brake > brake_now ? brake_lag : brake_lag * 0.7)) : brake;
	if (brake_lag > 0.0 && brake_now < 0.01 && brake <= 0.0) {
		brake_now = 0.0;
	}

	// --- Steering geometry (Ackermann): every wheel points along its own circle round one middle, so the inner
	// one turns more.
	double delta = steer * max_steer;
	for (int k = 0; k < axle_count; k++) {
		Wheel &l = wheels[k * 2], &r = wheels[k * 2 + 1];
		l.angle = r.angle = 0.0;
		if (axles[k].steer == 0.0 || std::fabs(delta) <= 1e-4) {
			if (axles[k].steer != 0.0) {
				l.angle = r.angle = delta;
			}
			continue;
		}
		double base = fixed_z - axles[0].z, reach = fixed_z - axles[k].z;
		double rt = base / std::tan(std::fabs(delta));
		double inner = std::atan(reach / std::max(rt - axles[k].track * 0.5, 0.5)) * axles[k].steer;
		double outer = std::atan(reach / (rt + axles[k].track * 0.5)) * axles[k].steer;
		if (delta > 0.0) {
			r.angle = inner;
			l.angle = outer;
		} else {
			l.angle = -inner;
			r.angle = -outer;
		}
	}

	struct WS {
		bool contact = false;
		Vector3 n, f, s, r;
		double vx = 0, vy = 0, fz = 0, push = 0, mu = 1, shape = 1.4, peak = 1, rolling = 0.012;
		double fx_sum = 0, fy_sum = 0, rho_sum = 0;
	} ws[MAX_WHEELS];

	// --- Suspension. Each wheel has its own mass between the tyre's spring and the
	// suspension, so small bumps are soaked up by the tyre and never reach the body.
	update_level(dt);
	double susp[MAX_WHEELS], load[MAX_WHEELS], arb[MAX_WHEELS];
	const double climb = 0.6 + 0.1 * lin_vel.length(); // a slow wheel takes its time to roll up an edge
	for (int k = 0; k < axle_count; k++) {
		int l = k * 2, r = l + 1;
		double f = axles[k].arb * (wheels[l].hub - wheels[r].hub);
		arb[l] = f;
		arb[r] = -f;
	}
	for (int i = 0; i < count; i++) {
		Wheel &w = wheels[i];
		const float *ci = c + i * CONTACT_STRIDE;
		bool contact = ci[0] > 0.5f;
		double g1 = contact ? (double)ci[1] : -1.0;
		if (contact && w.had_contact) {
			// A tyre rolls up an edge and gives way to it, so the ground never comes up all at once. What the body does
			// itself, coming down on its wheels, counts in full.
			double down = -(lin_vel + ang_vel.cross(Vector3(ci[2], ci[3], ci[4]) - com_world)).dot(up);
			g1 = std::min(g1, w.prev_g + (climb + std::max(0.0, down) + 6.0 * (g1 - w.prev_g)) * dt);
		}
		double g0 = contact && w.had_contact ? clampd(w.prev_g, g1 - 6.0 * dt, g1 + 6.0 * dt) : g1;
		double gdot = contact ? (g1 - g0) / dt : 0.0;
		double total = w.travel_up + w.travel_down;
		double h = dt / SUBSTEPS;
		double fs_sum = 0.0, ft_sum = 0.0;
		double pumped = level[i / 2]; // air springs and their dampers follow the load; steel ones stay at 1
		for (int k = 0; k < SUBSTEPS; k++) {
			double g = lerpd(g0, g1, (k + 1.0) / SUBSTEPS);
			double v = w.hub_vel;
			// Dampers stiffen less and less as they move faster, so a sharp edge does not kick.
			double damp = (v > 0.0 ? w.damp_bump : w.damp_rebound) * v / (1.0 + 0.7 * std::fabs(v));
			double fs = (w.static_load + w.spring * (w.hub - w.travel_down) + damp) * pumped + arb[i];
			double into = w.hub - (total - 0.025);
			if (into > 0.0) {
				// The rubber stop swallows most of a blow: it does not throw the body back up.
				double back = v > 0.0 ? 1.0 : std::max(0.1, 1.0 + 1.5 * v);
				fs += w.spring * 4.0 * into * (1.0 + into * 60.0) * back + (v > 0.0 ? w.damp_bump * 1.5 * v : 0.0);
			}
			double squash = contact ? g - w.hub + w.tyre_sag : 0.0;
			double ft = squash > 0.0 ? std::max(0.0, w.tyre_k * squash + w.tyre_c * (gdot - v)) : 0.0;
			w.hub_vel += h * (ft - fs) / w.unsprung;
			w.hub += h * w.hub_vel;
			if (w.hub < 0.0) {
				w.hub = 0.0;
				w.hub_vel = std::max(w.hub_vel, 0.0);
			} else if (w.hub > total + 0.02) {
				w.hub = total + 0.02;
				w.hub_vel = std::min(w.hub_vel, 0.0);
			}
			fs_sum += fs;
			ft_sum += ft;
		}
		load[i] = ft_sum / SUBSTEPS;
		// The body feels the suspension. Once the tyre has left the ground, or the travel has
		// run out either way, it feels the tyre directly.
		bool at_stop = w.hub <= 0.0 || w.hub >= total + 0.0199;
		susp[i] = contact && load[i] > 0.0 ? (at_stop ? load[i] : std::max(0.0, fs_sum / SUBSTEPS)) : 0.0;
		ws[i].contact = contact && load[i] > 1.0;
		w.prev_g = g1;
		w.had_contact = contact;
		w.compression = w.hub;
		if (!ws[i].contact) {
			w.ux = w.uy = 0.0;
		}
	}

	// Gas on soft ground and it does not get away: the tyres dig in and the driven axles lock, until it rolls again.
	// Nobody has to be put back on the road for having left it. Whoever keeps moving never meets this.
	bool soft = false;
	for (int i = 0; i < count; i++) {
		int what = std::clamp((int)c[i * CONTACT_STRIDE + 8], 0, 8);
		soft = soft || (ws[i].contact && (SURFACES[what].loose || what == 6));
	}
	bool pulling = soft && gear != 0 && throttle > 0.3 && brake_now < 0.1 && handbrake < 0.1;
	double pace = lin_vel.dot(fwd) * (gear < 0 ? -1.0 : 1.0); // rolling back down a slope is not getting away either
	if (pulling && pace < 1.5) {
		bog_time = std::min(3.0, bog_time + dt);
	} else if (!pulling || pace > 3.0) {
		bog_time = std::max(0.0, bog_time - dt * 2.0);
	}
	bog = smooth(0.6, 1.8, bog_time) * (1.0 - smooth(3.0, 6.0, pace));

	double ws_mu[2] = { 0.0, 0.0 }; // average grip under the front and rear tyres
	int ws_mu_n[2] = { 0, 0 };
	for (int i = 0; i < count; i++) {
		Wheel &w = wheels[i];
		WS &s = ws[i];
		w.load = 0.0;
		if (!s.contact) {
			continue;
		}
		const float *ci = c + i * CONTACT_STRIDE;
		Vector3 point(ci[2], ci[3], ci[4]);
		s.n = Vector3(ci[5], ci[6], ci[7]);
		int surf = std::clamp((int)ci[8], 0, 8);
		double puddle = ci[9];
		w.surface = surf;
		double d = w.angle;
		Vector3 wf = fwd * (float)std::cos(d) + right * (float)std::sin(d);
		wf = wf - s.n * wf.dot(s.n);
		if (wf.length_squared() < 1e-8f) {
			s.contact = false;
			continue;
		}
		s.f = wf.normalized();
		s.s = s.f.cross(s.n).normalized();
		s.r = point - com_world;
		Vector3 v = lin_vel + ang_vel.cross(s.r);
		s.vx = v.dot(s.f);
		double vy = v.dot(s.s);
		s.vy = vy;
		s.fz = load[i];
		s.push = susp[i];
		w.load = s.fz;

		// Grip for this surface, weather, load, temperature and wear.
		const SurfaceProps &sp = SURFACES[surf];
		double mu = lerpd(sp.mu_dry, sp.mu_wet, wetness);
		double shape = sp.shape, peak = sp.peak_scale, rolling = sp.rolling;
		if (surf == 0 || surf == 1 || surf == 6) {
			// Snow settling on a hard surface: packed down by traffic, so
			// slippery but still climbable, unlike the deep snow off the road.
			mu = lerpd(mu, 0.42, snow);
			shape = lerpd(shape, 1.25, snow);
			peak = lerpd(peak, 1.8, snow);
			rolling = lerpd(rolling, 0.03, snow);
		}
		if (sp.loose) {
			mu *= 0.82 + 0.38 * tyre_offroad;
		} else {
			mu *= 1.0 - 0.12 * tyre_offroad;
		}
		mu *= mu_base * w.grip;
		if ((sp.loose || surf == 6) && bog > 0.0) {
			mu = lerpd(mu, std::max(mu, 1.1), bog);
			rolling *= 1.0 - 0.6 * bog;
		}
		mu *= clampd(1.0 - load_sens * (s.fz / std::max(w.static_load, 1.0) - 1.0), 0.6, 1.2);
		if (puddle > 0.0) {
			// Aquaplaning: above a critical speed the tyre rides on the water.
			mu *= 1.0 - 0.8 * puddle * smooth(19.0, 33.0, speed) * (1.0 - 0.5 * tyre_offroad);
		}
		double tdev = (w.temp - 85.0) / 70.0;
		mu *= clampd(1.0 - 0.10 * tdev * tdev, 0.86, 1.0);
		mu *= 1.0 - 0.10 * w.wear;
		s.mu = mu;
		int end = axles[i / 2].rear ? 1 : 0;
		ws_mu[end] += mu;
		ws_mu_n[end]++;
		s.shape = shape;
		s.peak = peak;
		s.rolling = rolling * rolling_scale;
		w.peak_scale = peak;
		w.peak_torque = mu * s.fz * w.radius;
	}

	for (int k = 0; k < 2; k++) {
		ws_mu[k] = ws_mu_n[k] > 0 ? ws_mu[k] / ws_mu_n[k] : 0.0;
	}

	// --- Driver assists, evaluated once per tick.
	double abs_work = 0.0;
	double worst_drive_slip = 0.0;
	for (int i = 0; i < count; i++) {
		Wheel &w = wheels[i];
		double peak_sr = peak_slip_ratio * w.peak_scale;
		// Anti-lock brakes: the slip to hold a wheel at, just past the peak of the grip curve. The brake itself is
		// metered in the small steps below, so it settles at that slip instead of pumping round it.
		bool watch = abs_level > 0.0 && brake_now > 0.05 && ws[i].contact && std::fabs(ws[i].vx) > 1.2;
		w.abs_slip = watch ? peak_sr * (1.05 + 0.9 * (1.0 - abs_level)) : -1.0;
		if (w.drive_share > 0.0 && ws[i].contact) {
			double spin = w.ux / LONG_RELAX * (w.omega != 0.0 ? sgn(w.omega) : sgn(w.ux));
			worst_drive_slip = std::max(worst_drive_slip, spin / peak_sr);
		}
		w.esc_brake = 0.0;
	}
	// Traction control: ease the throttle in proportion to how far past peak grip the driven wheels are.
	// It never cuts below the throttle that would hold the tyres at their peak,
	// so the car still pulls away on snow or a wet hill instead of bogging down.
	double tc_target = 1.05 + 1.6 * (1.0 - tc_level);
	double drive_peak = 0.0, drive_mu = 0.0;
	int drive_n = 0;
	for (int i = 0; i < count; i++) {
		if (wheels[i].drive_share > 0.0 && ws[i].contact) {
			drive_peak += wheels[i].peak_torque;
			drive_mu += ws[i].mu;
			drive_n++;
		}
	}
	// Grip already spent on cornering is not there for pulling.
	double side_use = drive_n > 0 ? clampd(std::fabs(yaw_rate * speed_fwd) / (drive_mu / drive_n * GRAVITY), 0.0, 1.0) : 0.0;
	drive_peak *= 0.8 * std::sqrt(std::max(0.04, 1.0 - side_use * side_use));
	double drive_avail = engine_curve(get_rpm()) * (1.0 + boost * turbo_gain) * std::fabs(total_ratio());
	double tc_floor = drive_avail > 1.0 ? clampd(drive_peak / drive_avail / std::max(throttle, 0.05), 0.03, 1.0) : 1.0;
	tc_floor *= lerpd(1.0, 0.7, smooth(3.0, 14.0, std::fabs(speed_fwd)));
	if (tc_level > 0.0 && throttle > 0.05) {
		double over = worst_drive_slip - tc_target;
		if (over > 0.0) {
			tc_mod = std::max(tc_floor, tc_mod * (1.0 - std::min(0.10, 0.075 * over)));
		} else {
			tc_mod = std::min(1.0, tc_mod + std::min(0.02, -0.05 * over));
		}
	} else {
		tc_mod = std::min(1.0, tc_mod + 0.03);
	}
	tc_lamp = tc_level > 0.0 && tc_mod < 0.95 && throttle > 0.05 ? 0.3 : std::max(0.0, tc_lamp - dt);
	tc_active = tc_lamp > 0.0;
	double esc_cut = 1.0;
	update_reference(dt, delta, yaw_rate, lin_vel.dot(right), ws_mu);
	{
		// Stability control compares the car's rotation with that of a well-behaved car given the same steering
		// (see update_reference), so an ordinary turn never sets it off. It comes in and goes out gradually, and
		// lets go later than it takes hold, so it cannot chatter.
		double err = yaw_rate - ref_yaw;
		double thresh = 0.10 + 0.08 * std::fabs(ref_yaw) + 0.16 * (1.0 - esc_level);
		double over = std::fabs(err) - thresh;
		bool can = esc_level > 0.0 && speed_fwd > 7.0;
		bool turning_in = yaw_rate * err > 0.0; // turning more than asked, or the other way altogether
		double tail = smooth(0.75, 1.15, std::fabs(rear_slide));
		double nose = smooth(1.35, 2.0, std::fabs(front_slide));
		esc_over_on = can && turning_in && tail > 0.0 && (over > 0.0 || (esc_over_on && over > -0.06));
		esc_under_on = can && !turning_in && nose > 0.0 && (over > 0.04 || (esc_under_on && over > -0.04));
		double want_over = esc_over_on ? clampd((over + 0.06) * 2.4, 0.0, 1.0) * tail * esc_level : 0.0;
		double want_under = esc_under_on ? clampd((over + 0.04) * 2.0, 0.0, 1.0) * nose * esc_level : 0.0;
		esc_over += clampd(want_over - esc_over, -4.0 * dt, 10.0 * dt);
		esc_under += clampd(want_under - esc_under, -3.0 * dt, 5.0 * dt);
		if (esc_over > 0.0) {
			// Brake the outer front wheel to pull the nose back.
			for (int k = 0; k < axle_count; k++) {
				if (!axles[k].rear) {
					wheels[k * 2 + (yaw_rate > 0.0 ? 1 : 0)].esc_brake = esc_over;
				}
			}
		}
		if (esc_under > 0.0) {
			// Brake the inner rear wheel and ease the throttle.
			for (int k = 0; k < axle_count; k++) {
				if (axles[k].rear) {
					wheels[k * 2 + (ref_yaw > 0.0 ? 0 : 1)].esc_brake = esc_under * 0.6;
				}
			}
			esc_cut = 1.0 - 0.7 * esc_under;
		}
		if (std::max(esc_over, esc_under) > 0.05) {
			esc_lamp = 0.35;
		}
		esc_lamp = std::max(0.0, esc_lamp - dt);
		esc_active = esc_lamp > 0.0;
	}

	// --- Clutch engagement.
	double ratio = total_ratio();
	double wheel_side = 0.0;
	for (int i = 0; i < count; i++) {
		wheel_side += wheels[i].omega * wheels[i].drive_share;
	}
	double gearbox_rpm = std::fabs(wheel_side * ratio) * 60.0 / (2.0 * PI);
	double rpm = get_rpm();
	double lock_target;
	if (electric) {
		lock_target = gear != 0 ? 1.0 : 0.0;
		clutch_lock = lock_target;
	} else if (gear == 0) {
		lock_target = 0.0;
		clutch_lock = 0.0;
	} else if (auto_clutch) {
		double span = clutch_span / 650.0;
		lock_target = gearbox_rpm > idle_rpm + 250.0 * span ? 1.0 : clampd((rpm - (idle_rpm + 150.0 * span)) / clutch_span, 0.0, 1.0);
		if (shift_timer > 0.0) {
			lock_target = 0.0;
		}
		if (throttle < 0.02 && gearbox_rpm < idle_rpm + 120.0 * span) {
			lock_target = 0.0;
		}
		clutch_lock += (lock_target - clutch_lock) * std::min(1.0, dt * (gearbox_rpm > idle_rpm + 250.0 * span ? 32.0 : 14.0));
	} else {
		clutch_lock = 1.0 - smooth(clutch_bite - 0.2, clutch_bite + 0.2, clutch);
		if (!allow_stall && rpm < idle_rpm * 0.7) {
			clutch_lock = 0.0;
		}
	}
	double clutch_max = electric ? 1e9 : clutch_capacity * clutch_lock * clutch_lock;

	// --- Engine, drivetrain and wheel rotation, in small steps.
	double thr = throttle * tc_mod * esc_cut;
	if (!electric && shift_timer > 0.0) {
		thr = 0.0;
		if (gears.size() >= 9 && pending_gear > 0) {
			// A lorry's gearbox brings the engine to the speed the next gear needs before it closes the clutch.
			double want = std::max(std::fabs(wheel_side * ratio_of(pending_gear)), idle_rpm * 2.0 * PI / 60.0);
			engine_omega += (want - engine_omega) * std::min(1.0, dt * 9.0);
		}
	}
	if (speed_limit > 0.0) {
		thr *= clampd((speed_limit - speed_fwd) * 0.9 + 0.5, 0.0, 1.0);
	}
	double slowing = retarder >= 0.0 ? retarder : clampd(brake_now * 2.5, 0.0, 1.0);
	double hold_back = throttle < 0.02 && shift_timer <= 0.0 ? engine_brake * slowing : 0.0;
	double h = dt / SUBSTEPS;
	double engine_torque_sum = 0.0;
	double spool_target_base = smooth(turbo_spool_lo, turbo_spool_hi, rpm);
	for (int sub = 0; sub < SUBSTEPS; sub++) {
		rpm = engine_omega * 60.0 / (2.0 * PI);
		double te;
		double thr_eff = thr;
		if (electric) {
			double full = engine_curve(rpm);
			te = thr_eff * full;
			if (thr_eff < 0.02 && rpm > 150.0) {
				te -= regen_torque * (1.0 - brake * 0.0);
			}
			te -= engine_friction * 0.2;
			if (rpm > redline_rpm) {
				te = std::min(te, 0.0);
			}
		} else if (stalled) {
			te = -(engine_friction * 3.0 + engine_friction_rpm * rpm / 1000.0);
		} else {
			if (rpm > redline_rpm) {
				limiter_timer = 0.05;
			}
			if (limiter_timer > 0.0) {
				limiter_timer -= h;
				thr_eff = 0.0;
			}
			if (rpm < idle_rpm * 1.08) {
				thr_eff = std::max(thr_eff, clampd((idle_rpm * 1.02 - rpm) * 0.004, 0.0, 0.45));
			}
			double fric = engine_friction + engine_friction_rpm * rpm / 1000.0;
			double full = engine_curve(rpm) * (1.0 + boost * turbo_gain);
			te = thr_eff * (full + fric) - fric - hold_back * smooth(idle_rpm * 1.2, redline_rpm * 0.85, rpm);
		}
		engine_torque_sum += te;
		if (turbo_gain > 0.0) {
			double target = thr_eff * spool_target_base;
			boost += (target - boost) * std::min(1.0, h / (target > boost ? 0.38 : 0.14));
		}

		// Tyre forces at the current wheel speeds, with their sensitivity to wheel speed.
		double fx[MAX_WHEELS], fy[MAX_WHEELS], dfx[MAX_WHEELS], ieff[MAX_WHEELS];
		for (int i = 0; i < count; i++) {
			Wheel &w = wheels[i];
			fx[i] = fy[i] = dfx[i] = 0.0;
			if (ws[i].contact && ws[i].fz > 0.0) {
				// The patch stretches with sliding and is renewed as the wheel rolls. Standing still
				// it simply holds, like rubber on a road.
				WS &s = ws[i];
				double roll = std::fabs(s.vx);
				double vsx = w.omega * w.radius - s.vx;
				double ux0 = w.ux;
				w.ux = (ux0 + h * vsx) / (1.0 + h * roll / LONG_RELAX);
				w.uy = (w.uy + h * s.vy) / (1.0 + h * roll / relax_length);
				double ux2 = (ux0 + h * (vsx + 0.25 * w.radius)) / (1.0 + h * roll / LONG_RELAX);
				double rho, fx2, fy2, rho2;
				tyre_force(s.mu, s.shape, s.peak, s.fz, w.ux, w.uy, fx[i], fy[i], rho);
				// A sliding patch cannot stretch without end: the slower the slide, the nearer it stays to its peak.
				double most = lerpd(1.05, 7.0, smooth(0.3, 5.0, std::max(roll, std::sqrt(vsx * vsx + s.vy * s.vy))));
				if (rho > most) {
					w.ux *= most / rho;
					w.uy *= most / rho;
				}
				tyre_force(s.mu, s.shape, s.peak, s.fz, ux2, w.uy, fx2, fy2, rho2);
				dfx[i] = std::max(0.0, (fx2 - fx[i]) / 0.25);
				s.fx_sum += fx[i];
				s.fy_sum += fy[i];
				s.rho_sum += rho;
			}
			ieff[i] = w.inertia + h * dfx[i] * w.radius;
		}

		// Clutch torque that would bring engine and gearbox to the same speed.
		double tc = 0.0;
		if (ratio != 0.0 && clutch_max > 0.0) {
			double a_term = 0.0, b_term = 0.0, wg = 0.0;
			for (int i = 0; i < count; i++) {
				const Wheel &w = wheels[i];
				if (w.drive_share <= 0.0) {
					continue;
				}
				wg += w.omega * w.drive_share;
				a_term += w.drive_share * w.drive_share / ieff[i];
				b_term += w.drive_share * fx[i] * w.radius / ieff[i];
			}
			wg *= ratio;
			a_term *= ratio * ratio;
			b_term *= ratio;
			tc = ((engine_omega - wg) / h + te / engine_inertia + b_term) / (a_term + 1.0 / engine_inertia);
			tc = clampd(tc, -clutch_max, clutch_max);
		}
		engine_omega += h * (te - tc) / engine_inertia;
		if (engine_omega < 0.0) {
			engine_omega = 0.0;
		}

		// Share the torque out through the differentials.
		double td[MAX_WHEELS];
		for (int i = 0; i < count; i++) {
			td[i] = tc * ratio * wheels[i].drive_share;
		}
		for (int k = 0; k < axle_count; k++) {
			int l = k * 2, r = l + 1;
			if ((axles[k].lsd > 0.0 || bog > 0.0) && axles[k].drive > 0.0) {
				double cap = (axles[k].lsd > 0.0 ? lsd_preload : 0.0) + std::max(axles[k].lsd, bog) * (std::fabs(td[l]) + std::fabs(td[r]));
				double t = clampd(280.0 * (wheels[l].omega - wheels[r].omega), -cap, cap);
				td[l] -= t;
				td[r] += t;
			}
		}
		// Driven axles are held together by the centre coupling, each with the next.
		double clock = centre_lock * (low_range ? 3.0 : 1.0);
		int last = -1;
		for (int k = 0; k < axle_count && clock > 0.0; k++) {
			if (axles[k].drive <= 0.0) {
				continue;
			}
			if (last >= 0) {
				int a = last * 2, b = k * 2;
				double t = clampd(300.0 * (0.5 * (wheels[a].omega + wheels[a + 1].omega) - 0.5 * (wheels[b].omega + wheels[b + 1].omega)), -clock, clock);
				td[a] -= t * 0.5;
				td[a + 1] -= t * 0.5;
				td[b] += t * 0.5;
				td[b + 1] += t * 0.5;
			}
			last = k;
		}

		for (int i = 0; i < count; i++) {
			Wheel &w = wheels[i];
			double wn = w.omega + h * (td[i] - fx[i] * w.radius) / ieff[i];
			double asked = w.brake_torque * brake_now;
			if (w.abs_slip > 0.0) {
				// Enough to match what the tyre is giving back, and a little more or less to bring the wheel to its slip.
				double aim = std::fabs(ws[i].vx) * (1.0 - std::min(w.abs_slip, 0.6)) / w.radius;
				double cap = std::max(0.0, std::fabs(fx[i]) * w.radius + ieff[i] * ABS_RATE * (std::fabs(w.omega) - aim));
				cap += (1.0 - smooth(1.2, 3.0, std::fabs(ws[i].vx))) * asked; // let the wheels stop at the very end
				if (cap < asked) {
					abs_work += (asked - cap) / (asked * SUBSTEPS);
					asked = cap;
				}
			}
			double tb = std::max(asked, w.brake_torque * w.esc_brake) + w.handbrake_torque * handbrake;
			if (tb > 0.0) {
				double dec = h * tb / ieff[i];
				wn = std::fabs(wn) <= dec ? 0.0 : wn - sgn(wn) * dec;
			}
			w.omega = wn;
		}
	}
	abs_lamp = abs_work > 0.03 ? 0.15 : std::max(0.0, abs_lamp - dt);
	abs_active = abs_lamp > 0.0;
	rpm = get_rpm();
	if (!electric && !stalled && allow_stall && rpm < stall_rpm && clutch_lock > 0.3 && gear != 0) {
		stalled = true;
	}
	if (!electric && !stalled && !allow_stall && engine_omega < idle_rpm * 0.5 * 2.0 * PI / 60.0) {
		engine_omega = idle_rpm * 0.5 * 2.0 * PI / 60.0;
	}

	// --- Sum up forces on the body.
	Vector3 force, torque;
	double steer_moment = 0.0, front_rho = 0.0, front_n = 0.0;
	double slide_sum[2] = { 0.0, 0.0 }, slide_load[2] = { 0.0, 0.0 };
	for (int i = 0; i < count; i++) {
		Wheel &w = wheels[i];
		WS &s = ws[i];
		if (!s.contact) {
			w.slip_ratio = 0.0;
			w.slip_speed = 0.0;
			w.fx = w.fy = 0.0;
			// A wheel in the air cools and slows gently.
			w.temp += (air_temp - w.temp) * std::min(1.0, dt * 0.05);
			continue;
		}
		double fx = s.fx_sum / SUBSTEPS, fy = s.fy_sum / SUBSTEPS, rho = s.rho_sum / SUBSTEPS;
		// At walking pace rubber also damps its own stretch, so the car settles instead of rocking.
		double slow = 1.0 - smooth(0.4, 4.0, std::fabs(s.vx));
		if (slow > 0.0) {
			double grip = s.mu * s.fz;
			double damp = 0.5 * std::sqrt(grip * 2.6 / (relax_length * std::tan(peak_slip_angle)) * w.static_load / GRAVITY) * slow;
			fy = clampd(fy - damp * s.vy, -grip, grip);
			if (brake_now > 0.05 || handbrake > 0.05 || std::fabs(w.omega) < 0.2) {
				fx = clampd(fx - damp * (s.vx - w.omega * w.radius), -grip, grip);
			}
		}
		double roll = -s.rolling * s.fz * clampd(s.vx / 0.5, -1.0, 1.0);
		if (w.surface == 4 || w.surface == 7) {
			roll -= s.vx * std::fabs(s.vx) * (w.surface == 7 ? 14.0 : 3.0); // ploughing through sand or water
		}
		Vector3 up_part = s.n * (float)s.push;
		Vector3 grip_part = s.f * (float)(fx + roll) + s.s * (float)fy;
		force += up_part + grip_part;
		// The linkage carries the road forces in a little above the ground, which calms roll and dive.
		torque += s.r.cross(up_part) + (s.r + s.n * (float)roll_centre).cross(grip_part);
		w.fx = fx;
		w.fy = fy;
		w.slip_ratio = w.ux / LONG_RELAX;
		w.slip_angle = std::atan(w.uy / relax_length);
		// Sideways slide as a share of the angle the tyre grips best at.
		double sy = w.uy / (relax_length * std::tan(peak_slip_angle * s.peak));
		int end = axles[i / 2].rear ? 1 : 0;
		slide_sum[end] += sy * s.fz;
		slide_load[end] += s.fz;
		double slide_x = w.omega * w.radius - s.vx;
		w.slip_speed = std::sqrt(slide_x * slide_x + s.vy * s.vy) * smooth(0.45, 1.15, rho);
		if (w.steered) {
			double trail = mech_trail + pneu_trail * std::sqrt(clampd(s.fz / std::max(w.static_load, 1.0), 0.0, 3.0)) * clampd(1.0 - rho * 0.92, -0.08, 1.0);
			steer_moment += -fy * trail;
			front_rho += rho;
			front_n += 1.0;
		}
		// Heat and wear from sliding.
		double heat = std::sqrt(fx * fx + fy * fy) * w.slip_speed;
		w.temp += dt * (heat * 0.00035 - (w.temp - air_temp - 12.0 * smooth(0.0, 30.0, speed)) * (0.03 + speed * 0.0012));
		w.temp = clampd(w.temp, -30.0, 220.0);
		if (wear_enabled) {
			w.wear = std::min(1.0, w.wear + dt * heat * 1.2e-9);
		}
	}

	if (bog > 0.0) {
		// Up a bank the driven wheels may lose the weight they pull with: the help also carries the vehicle up the slope,
		// by no more than what pulls it down. On level ground it does nothing.
		double dir = gear < 0 ? -1.0 : 1.0;
		double steep = clampd(fwd.y * dir, 0.0, 0.55);
		force += fwd * (float)(dir * bog * std::min(1.0, throttle * 1.5) * steep * mass * GRAVITY);
	}

	front_slide = slide_load[0] > 1.0 ? slide_sum[0] / slide_load[0] : 0.0;
	rear_slide = slide_load[1] > 1.0 ? slide_sum[1] / slide_load[1] : 0.0;

	// Aerodynamics: drag, side force from wind, and downforce at each axle.
	Vector3 air = lin_vel - wind;
	double af = air.dot(fwd), as = air.dot(right), au = air.dot(up);
	Vector3 drag = fwd * (float)(-0.5 * air_density * cda * std::fabs(af) * af) + up * (float)(-0.5 * air_density * cda * 1.5 * std::fabs(au) * au);
	force += drag;
	Vector3 side = right * (float)(-0.5 * air_density * cda_side * std::fabs(as) * as);
	force += side;
	torque += (up * (float)cp_height + fwd * (float)cp_forward).cross(side);
	if (cla_front > 0.0 || cla_rear > 0.0) {
		double q = 0.5 * air_density * af * af;
		Vector3 pf = xf.basis.xform((wheels[0].pos + wheels[1].pos) * 0.5f) + xf.origin - com_world;
		Vector3 pr = xf.basis.xform((wheels[count - 2].pos + wheels[count - 1].pos) * 0.5f) + xf.origin - com_world;
		Vector3 ff = -up * (float)(q * cla_front), fr = -up * (float)(q * cla_rear);
		force += ff + fr;
		torque += pf.cross(ff) + pr.cross(fr);
	}

	out_steer_torque = steer_moment / steer_ratio;
	out_engine_torque = engine_torque_sum / SUBSTEPS;
	out_throttle = thr;

	o[0] = force.x;
	o[1] = force.y;
	o[2] = force.z;
	o[3] = torque.x;
	o[4] = torque.y;
	o[5] = torque.z;
	o[6] = (float)rpm;
	o[7] = (float)gear;
	o[8] = (float)speed_fwd;
	o[9] = (float)out_steer_torque;
	o[10] = abs_active ? 1.0f : 0.0f;
	o[11] = tc_active ? 1.0f : 0.0f;
	o[12] = esc_active ? 1.0f : 0.0f;
	o[13] = (float)clutch_lock;
	o[14] = (float)boost;
	o[15] = (float)thr;
	o[16] = stalled ? 1.0f : 0.0f;
	o[17] = (grind || was_grinding) ? 1.0f : 0.0f;
	o[18] = (float)out_engine_torque;
	o[19] = (float)(front_n > 0.0 ? front_rho / front_n : 0.0);
	o[20] = shift_timer > 0.0 ? 1.0f : 0.0f;
	o[21] = (float)yaw_rate;
	o[22] = (float)wheels[0].angle;
	o[23] = (float)wheels[1].angle;
	o[24] = (float)rear_slide;
	o[25] = (float)ref_yaw;
	o[26] = (float)std::max(esc_over, esc_under);
	o[27] = 1.0f - (float)tc_mod;
	o[28] = (float)front_slide;
	grind = false;
	for (int i = 0; i < count; i++) {
		Wheel &w = wheels[i];
		w.turned = std::fmod(w.turned + w.omega * dt, 2.0 * PI);
		float *ow = o + OUT_HEADER + i * OUT_WHEEL_STRIDE;
		ow[0] = (float)w.omega;
		ow[1] = (float)w.slip_ratio;
		ow[2] = (float)w.slip_angle;
		ow[3] = (float)w.load;
		ow[4] = (float)w.compression;
		ow[5] = (float)w.slip_speed;
		ow[6] = (float)w.temp;
		ow[7] = (float)w.surface;
		ow[8] = (float)w.fx;
		ow[9] = (float)w.fy;
		ow[10] = (float)w.angle;
		ow[11] = (float)w.turned;
	}
	return out;
}

PackedFloat32Array VehicleSim::get_ray_setup() const {
	// Per wheel: centre x, y, z at ride height, travel up, travel down, radius.
	PackedFloat32Array a;
	a.resize(count * 6);
	for (int i = 0; i < count; i++) {
		const Wheel &w = wheels[i];
		a.set(i * 6 + 0, w.pos.x);
		a.set(i * 6 + 1, w.pos.y);
		a.set(i * 6 + 2, w.pos.z);
		a.set(i * 6 + 3, (float)w.travel_up);
		a.set(i * 6 + 4, (float)w.travel_down);
		a.set(i * 6 + 5, (float)w.radius);
	}
	return a;
}

PackedInt32Array VehicleSim::get_surfaces() const {
	PackedInt32Array a;
	a.resize(count);
	for (int i = 0; i < count; i++) {
		a.set(i, wheels[i].surface);
	}
	return a;
}

PackedFloat32Array VehicleSim::get_spins() const {
	PackedFloat32Array a;
	a.resize(count);
	for (int i = 0; i < count; i++) {
		a.set(i, (float)wheels[i].turned);
	}
	return a;
}

Dictionary VehicleSim::get_telemetry() const {
	Dictionary d;
	d["rpm"] = get_rpm();
	d["gear"] = gear;
	d["speed"] = speed_fwd;
	d["boost"] = boost;
	d["stalled"] = stalled;
	d["clutch_lock"] = clutch_lock;
	d["engine_torque"] = out_engine_torque;
	d["throttle"] = out_throttle;
	d["steer_torque"] = out_steer_torque;
	d["abs"] = abs_active;
	d["tc"] = tc_active;
	d["bog"] = bog;
	d["esc"] = esc_active;
	d["low_range"] = low_range;
	d["redline"] = redline_rpm;
	d["idle"] = idle_rpm;
	d["gear_count"] = (int64_t)gears.size();
	d["electric"] = electric;
	d["wheels"] = count;
	Array temps, wear, loads;
	for (int i = 0; i < count; i++) {
		temps.push_back(wheels[i].temp);
		wear.push_back(wheels[i].wear);
		loads.push_back(wheels[i].load);
	}
	d["tyre_temp"] = temps;
	d["tyre_wear"] = wear;
	d["tyre_load"] = loads;
	return d;
}

void VehicleSim::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "config"), &VehicleSim::configure);
	ClassDB::bind_method(D_METHOD("reset_state"), &VehicleSim::reset_state);
	ClassDB::bind_method(D_METHOD("set_inputs", "steer", "throttle", "brake", "clutch", "handbrake"), &VehicleSim::set_inputs);
	ClassDB::bind_method(D_METHOD("set_assists", "abs", "tc", "esc", "auto_gears", "auto_clutch", "allow_stall"), &VehicleSim::set_assists);
	ClassDB::bind_method(D_METHOD("set_environment", "air_density", "wind", "wetness", "snow", "air_temp"), &VehicleSim::set_environment);
	ClassDB::bind_method(D_METHOD("shift_up"), &VehicleSim::shift_up);
	ClassDB::bind_method(D_METHOD("shift_down"), &VehicleSim::shift_down);
	ClassDB::bind_method(D_METHOD("set_gear", "gear"), &VehicleSim::set_gear);
	ClassDB::bind_method(D_METHOD("set_drive_mode", "mode"), &VehicleSim::set_drive_mode);
	ClassDB::bind_method(D_METHOD("set_low_range", "on"), &VehicleSim::set_low_range);
	ClassDB::bind_method(D_METHOD("start_engine"), &VehicleSim::start_engine);
	ClassDB::bind_method(D_METHOD("set_ground", "surface", "puddle"), &VehicleSim::set_ground);
	ClassDB::bind_method(D_METHOD("set_body", "body", "mask"), &VehicleSim::set_body);
	ClassDB::bind_method(D_METHOD("add_ignored", "body"), &VehicleSim::add_ignored);
	ClassDB::bind_method(D_METHOD("set_carried", "mass", "z"), &VehicleSim::set_carried);
	ClassDB::bind_method(D_METHOD("set_retarder", "level"), &VehicleSim::set_retarder);
	ClassDB::bind_method(D_METHOD("drive", "space", "dt", "transform", "com_world", "linear_velocity", "angular_velocity"), &VehicleSim::drive);
	ClassDB::bind_method(D_METHOD("get_wheel_count"), &VehicleSim::get_wheel_count);
	ClassDB::bind_method(D_METHOD("get_contacts"), &VehicleSim::get_contacts);
	ClassDB::bind_method(D_METHOD("get_contact_points"), &VehicleSim::get_contact_points);
	ClassDB::bind_method(D_METHOD("get_surfaces"), &VehicleSim::get_surfaces);
	ClassDB::bind_method(D_METHOD("get_spins"), &VehicleSim::get_spins);
	ClassDB::bind_method(D_METHOD("step", "dt", "transform", "com_world", "linear_velocity", "angular_velocity", "contacts"), &VehicleSim::step);
	ClassDB::bind_method(D_METHOD("get_telemetry"), &VehicleSim::get_telemetry);
	ClassDB::bind_method(D_METHOD("get_rpm"), &VehicleSim::get_rpm);
	ClassDB::bind_method(D_METHOD("get_gear"), &VehicleSim::get_gear);
	ClassDB::bind_method(D_METHOD("get_wheel_omega", "index"), &VehicleSim::get_wheel_omega);
	ClassDB::bind_method(D_METHOD("get_ray_setup"), &VehicleSim::get_ray_setup);
	ClassDB::bind_method(D_METHOD("get_max_steer"), &VehicleSim::get_max_steer);
	ClassDB::bind_method(D_METHOD("set_tyre_wear_enabled", "on"), &VehicleSim::set_tyre_wear_enabled);
}
