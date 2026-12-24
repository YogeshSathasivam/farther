#include "vehicle_sim.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace {

const double PI = 3.14159265358979323846;
const double GRAVITY = 9.81;
const int SUBSTEPS = 8;

struct SurfaceProps {
	double mu_dry, mu_wet, rolling, shape, peak_scale;
	bool loose;
};

// Indexed by the surface ids shared with the world generator, plus ice.
const SurfaceProps SURFACES[9] = {
	{ 1.00, 0.72, 0.012, 1.65, 1.0, false }, // asphalt
	{ 0.62, 0.55, 0.030, 1.25, 1.8, true }, // gravel
	{ 0.52, 0.34, 0.055, 1.30, 1.6, true }, // grass
	{ 0.58, 0.36, 0.045, 1.25, 1.8, true }, // dirt, mud when wet
	{ 0.46, 0.50, 0.150, 1.15, 2.4, true }, // sand
	{ 0.30, 0.28, 0.060, 1.20, 2.0, true }, // snow
	{ 0.80, 0.60, 0.020, 1.50, 1.2, false }, // rock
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
	arb_front = dget(cfg, "arb_front", 12000.0);
	arb_rear = dget(cfg, "arb_rear", 8000.0);

	mu_base = dget(cfg, "tyre_mu", 1.05);
	load_sens = dget(cfg, "tyre_load_sens", 0.12);
	peak_slip_ratio = dget(cfg, "tyre_peak_slip_ratio", 0.10);
	peak_slip_angle = dget(cfg, "tyre_peak_slip_angle_deg", 8.0) * PI / 180.0;
	tyre_offroad = dget(cfg, "tyre_offroad", 0.0);
	relax_length = dget(cfg, "tyre_relax_length", 0.35);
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
	lsd_front = dget(cfg, "lsd_front", 0.0);
	lsd_rear = dget(cfg, "lsd_rear", 0.0);
	lsd_preload = dget(cfg, "lsd_preload", 30.0);
	centre_lock = dget(cfg, "centre_lock", 0.0);

	Vector3 com = cfg.has("com") ? (Vector3)cfg["com"] : Vector3();
	Array wp = cfg.has("wheel_pos") ? (Array)cfg["wheel_pos"] : Array();
	for (int i = 0; i < WHEELS; i++) {
		if (i < wp.size()) {
			wheels[i].pos = wp[i];
		}
	}
	wheelbase = std::fabs((double)wheels[0].pos.z - (double)wheels[2].pos.z);
	track_f = std::fabs((double)wheels[0].pos.x - (double)wheels[1].pos.x);
	track_r = std::fabs((double)wheels[2].pos.x - (double)wheels[3].pos.x);
	double a = std::fabs((double)wheels[0].pos.z - (double)com.z);
	double b = std::fabs((double)wheels[2].pos.z - (double)com.z);
	double front_load = mass * GRAVITY * b / std::max(a + b, 0.1) * 0.5;
	double rear_load = mass * GRAVITY * a / std::max(a + b, 0.1) * 0.5;

	String drive = cfg.has("drive") ? (String)cfg["drive"] : String("FWD");
	double front_share = drive == "FWD" ? 1.0 : (drive == "RWD" ? 0.0 : dget(cfg, "awd_front_share", 0.4));
	double brake_total = dget(cfg, "brake_torque", 6500.0);
	double brake_bias = dget(cfg, "brake_bias_front", 0.64);
	double hb = dget(cfg, "handbrake_torque", 2600.0);
	double zeta = dget(cfg, "damping_ratio", 0.65);
	for (int i = 0; i < WHEELS; i++) {
		Wheel &w = wheels[i];
		bool front = i < 2;
		w.radius = dget(cfg, front ? "wheel_radius_front" : "wheel_radius_rear", dget(cfg, "wheel_radius", 0.33));
		w.inertia = dget(cfg, "wheel_inertia", 1.3);
		w.travel_up = dget(cfg, "travel_up", 0.09);
		w.travel_down = dget(cfg, "travel_down", 0.11);
		w.static_load = front ? front_load : rear_load;
		double freq = dget(cfg, front ? "ride_freq_front" : "ride_freq_rear", front ? 1.5 : 1.7);
		double corner_mass = w.static_load / GRAVITY;
		w.spring = corner_mass * (2.0 * PI * freq) * (2.0 * PI * freq);
		double c_crit = 2.0 * std::sqrt(w.spring * corner_mass);
		w.damp_bump = zeta * c_crit * 0.75;
		w.damp_rebound = zeta * c_crit * 1.35;
		w.steered = front;
		w.drive_share = (front ? front_share : 1.0 - front_share) * 0.5;
		w.brake_torque = brake_total * (front ? brake_bias : 1.0 - brake_bias) * 0.5;
		w.handbrake_torque = front ? 0.0 : hb * 0.5;
	}
	reset_state();
}

void VehicleSim::reset_state() {
	for (int i = 0; i < WHEELS; i++) {
		Wheel &w = wheels[i];
		w.omega = 0.0;
		w.prev_x = w.travel_down;
		w.slip_angle = 0.0;
		w.temp = air_temp + 20.0;
		w.abs_limit = 1e9;
		w.esc_brake = 0.0;
		w.had_contact = false;
	}
	engine_omega = idle_rpm * 2.0 * PI / 60.0;
	boost = 0.0;
	gear = electric ? 1 : (auto_gears ? 1 : 0);
	pending_gear = gear;
	shift_timer = 0.0;
	drive_mode = 1;
	stalled = false;
	tc_mod = 1.0;
	clutch_lock = 0.0;
	grind = false;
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

double VehicleSim::total_ratio() const {
	if (gear == 0) {
		return 0.0;
	}
	double r;
	if (electric) {
		r = gears.empty() ? 9.0 : gears[0];
		return (gear < 0 ? -r : r) * final_drive;
	}
	if (gear < 0) {
		r = -reverse_ratio;
	} else {
		r = gears[(size_t)std::min<int>(gear, (int)gears.size()) - 1];
	}
	return r * final_drive * (low_range && has_low_range ? low_range_ratio : 1.0);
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
		double r = gears[(size_t)target - 1] * final_drive * (low_range && has_low_range ? low_range_ratio : 1.0);
		double w = 0.0;
		for (int i = 0; i < WHEELS; i++) {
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
		double r = (target < 0 ? -reverse_ratio : gears[(size_t)target - 1]) * final_drive * (low_range && has_low_range ? low_range_ratio : 1.0);
		double w = 0.0;
		for (int i = 0; i < WHEELS; i++) {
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
		pending_gear = 1;
		shift_timer = 0.15;
		return;
	}
	if (shift_cooldown > 0.0) {
		return;
	}
	double rpm = get_rpm();
	double up_rpm = lerpd(redline_rpm * 0.42, redline_rpm * 0.94, throttle);
	double down_rpm = lerpd(idle_rpm * 1.45, redline_rpm * 0.50, throttle * throttle);
	int n = (int)gears.size();
	if (rpm > up_rpm && gear < n && clutch_lock > 0.9) {
		// Skip the shift if the wheels are spinning; it would only hunt.
		bool spinning = false;
		for (int i = 0; i < WHEELS; i++) {
			if (wheels[i].drive_share > 0.0 && wheels[i].slip_ratio > 0.25) {
				spinning = true;
			}
		}
		if (!spinning || rpm > redline_rpm * 0.97) {
			pending_gear = gear + 1;
			shift_timer = shift_time;
			shift_cooldown = shift_time + 0.5;
		}
	} else if (rpm < down_rpm && gear > 1) {
		double after = rpm * gears[(size_t)gear - 2] / gears[(size_t)gear - 1];
		if (after < redline_rpm * 0.88) {
			pending_gear = gear - 1;
			shift_timer = shift_time;
			shift_cooldown = shift_time + 0.4;
		}
	}
}

void VehicleSim::tyre_force(const Wheel &w, double mu, double shape_c, double peak_scale, double fz, double vx, double vy_tan, double omega, double &fx, double &fy, double &rho) const {
	double sr = (omega * w.radius - vx) / std::max(std::fabs(vx), 1.0);
	double sx = sr / (peak_slip_ratio * peak_scale);
	double sy = vy_tan / std::tan(peak_slip_angle * peak_scale);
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

PackedFloat32Array VehicleSim::step(double dt, const Transform3D &xf, const Vector3 &com_world, const Vector3 &lin_vel, const Vector3 &ang_vel, const PackedFloat32Array &contacts) {
	PackedFloat32Array out;
	out.resize(OUT_HEADER + WHEELS * OUT_WHEEL_STRIDE);
	float *o = out.ptrw();
	if (contacts.size() < WHEELS * CONTACT_STRIDE || dt <= 0.0) {
		for (int64_t i = 0; i < out.size(); i++) {
			o[i] = 0.0f;
		}
		return out;
	}
	const float *c = contacts.ptr();
	Vector3 right = xf.basis.get_column(0), up = xf.basis.get_column(1), fwd = -xf.basis.get_column(2);
	speed_fwd = lin_vel.dot(fwd);
	double speed = lin_vel.length();
	double yaw_rate = ang_vel.dot(up);

	bool was_grinding = grind;
	update_auto_gearbox(dt);

	// --- Steering geometry (Ackermann): the inner wheel turns more.
	double delta = steer * max_steer;
	double dl = delta, dr = delta;
	if (std::fabs(delta) > 1e-4) {
		double rt = wheelbase / std::tan(std::fabs(delta));
		double inner = std::atan(wheelbase / std::max(rt - track_f * 0.5, 0.5));
		double outer = std::atan(wheelbase / (rt + track_f * 0.5));
		if (delta > 0.0) {
			dr = inner;
			dl = outer;
		} else {
			dl = -inner;
			dr = -outer;
		}
	}

	struct WS {
		bool contact = false;
		Vector3 n, f, s, r;
		double vx = 0, vy_tan = 0, fz = 0, mu = 1, shape = 1.6, peak = 1, rolling = 0.012;
		double fx_sum = 0, fy_sum = 0, rho_sum = 0;
	} ws[WHEELS];

	// --- Suspension and contact frames.
	double susp[WHEELS];
	for (int i = 0; i < WHEELS; i++) {
		Wheel &w = wheels[i];
		const float *ci = c + i * CONTACT_STRIDE;
		ws[i].contact = ci[0] > 0.5f;
		susp[i] = 0.0;
		if (!ws[i].contact) {
			w.had_contact = false;
			w.prev_x = 0.0;
			w.compression = 0.0;
			continue;
		}
		double x = ci[1];
		double total = w.travel_up + w.travel_down;
		double xdot = w.had_contact ? clampd((x - w.prev_x) / dt, -6.0, 6.0) : 0.0;
		double f = w.static_load + w.spring * (x - w.travel_down) + (xdot > 0.0 ? w.damp_bump : w.damp_rebound) * xdot;
		if (x > total - 0.015) {
			f += w.spring * 5.0 * (x - (total - 0.015)) + (xdot > 0.0 ? w.damp_bump * 2.0 * xdot : 0.0);
		}
		susp[i] = f;
		w.prev_x = x;
		w.had_contact = true;
		w.compression = x;
	}
	// Anti-roll bars move load from the inner to the outer wheel.
	for (int axle = 0; axle < 2; axle++) {
		int l = axle * 2, r = l + 1;
		if (ws[l].contact || ws[r].contact) {
			double k = axle == 0 ? arb_front : arb_rear;
			double xl = ws[l].contact ? wheels[l].compression : 0.0;
			double xr = ws[r].contact ? wheels[r].compression : 0.0;
			double f = k * (xl - xr);
			if (ws[l].contact) {
				susp[l] += f;
			}
			if (ws[r].contact) {
				susp[r] -= f;
			}
		}
	}

	double esc_target = 0.0;
	for (int i = 0; i < WHEELS; i++) {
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
		double d = !w.steered ? 0.0 : (i == 0 ? dl : dr);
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
		s.fz = std::max(0.0, susp[i]);
		w.load = s.fz;

		// Slip angle, with a little lag so the tyre takes time to build force.
		double target = std::atan2(vy, std::max(std::fabs(s.vx), 2.0));
		double rate = std::max(std::fabs(s.vx), 3.0) / relax_length;
		w.slip_angle += (target - w.slip_angle) * std::min(1.0, rate * dt);
		double alpha = lerpd(target, w.slip_angle, smooth(2.0, 8.0, std::fabs(s.vx)));
		s.vy_tan = std::tan(clampd(alpha, -1.45, 1.45));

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
		mu *= mu_base;
		mu *= clampd(1.0 - load_sens * (s.fz / std::max(w.static_load, 1.0) - 1.0), 0.6, 1.2);
		if (puddle > 0.0) {
			// Aquaplaning: above a critical speed the tyre rides on the water.
			mu *= 1.0 - 0.8 * puddle * smooth(19.0, 33.0, speed) * (1.0 - 0.5 * tyre_offroad);
		}
		double tdev = (w.temp - 85.0) / 70.0;
		mu *= clampd(1.0 - 0.10 * tdev * tdev, 0.86, 1.0);
		mu *= 1.0 - 0.10 * w.wear;
		s.mu = mu;
		s.shape = shape;
		s.peak = peak;
		s.rolling = rolling;
		w.peak_scale = peak;
		w.peak_torque = mu * s.fz * w.radius;
	}

	// --- Driver assists, evaluated once per tick.
	abs_active = false;
	esc_active = false;
	double worst_drive_slip = 0.0;
	for (int i = 0; i < WHEELS; i++) {
		Wheel &w = wheels[i];
		double peak_sr = peak_slip_ratio * w.peak_scale;
		// Anti-lock brakes: when a wheel passes peak grip, drop its brake torque
		// to just under what the tyre can take, then let it build again.
		if (abs_level > 0.0 && brake > 0.05 && ws[i].contact && std::fabs(ws[i].vx) > 1.5) {
			double asked = w.brake_torque * brake;
			double applied = std::min(asked, w.abs_limit);
			if (w.slip_ratio < -peak_sr * (1.3 + 0.9 * (1.0 - abs_level))) {
				w.abs_limit = std::min(applied, w.peak_torque * 1.04) * 0.87;
			} else {
				w.abs_limit = std::min(w.abs_limit + w.peak_torque * 0.02, asked * 1.01);
			}
			if (w.abs_limit < asked) {
				abs_active = true;
			}
		} else {
			w.abs_limit = 1e9;
		}
		if (w.drive_share > 0.0 && ws[i].contact) {
			double spin = (w.omega * w.radius - ws[i].vx) / std::max(std::fabs(ws[i].vx), 1.0) * sgn(w.omega);
			worst_drive_slip = std::max(worst_drive_slip, spin / peak_sr);
		}
		w.esc_brake = 0.0;
	}
	// Traction control: ease the throttle in proportion to how far past peak grip the driven wheels are.
	// It never cuts below the throttle that would hold the tyres at their peak,
	// so the car still pulls away on snow or a wet hill instead of bogging down.
	double tc_target = 1.15 + 0.9 * (1.0 - tc_level);
	double drive_peak = 0.0, drive_mu = 0.0;
	int drive_n = 0;
	for (int i = 0; i < WHEELS; i++) {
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
	// Only when pulling away: at speed a spinning wheel needs the power taken right off.
	tc_floor = lerpd(tc_floor, 0.03, smooth(2.5, 9.0, std::fabs(speed_fwd)));
	if (tc_level > 0.0 && throttle > 0.05 && worst_drive_slip > tc_target) {
		tc_mod = std::max(tc_floor, tc_mod - std::min(0.16, 0.07 * (worst_drive_slip - tc_target) + 0.02));
	} else {
		tc_mod = std::min(1.0, tc_mod + 0.03);
	}
	tc_active = tc_level > 0.0 && tc_mod < 0.97 && throttle > 0.05;
	double esc_cut = 1.0;
	if (esc_level > 0.0 && speed_fwd > 8.0) {
		// Compare the car's rotation with what the steering asks for.
		esc_target = -speed_fwd * std::tan(delta) / wheelbase;
		double limit = 1.5 * GRAVITY / speed_fwd;
		esc_target = clampd(esc_target, -limit, limit);
		double err = yaw_rate - esc_target;
		double thresh = 0.10 + 0.16 * (1.0 - esc_level);
		if (std::fabs(err) > thresh) {
			esc_active = true;
			double strength = clampd((std::fabs(err) - thresh) * 2.4, 0.0, 1.0) * esc_level;
			bool oversteer = std::fabs(yaw_rate) > std::fabs(esc_target) && yaw_rate * err > 0.0;
			if (oversteer) {
				// Brake the outer front wheel to pull the nose back.
				int outer_front = yaw_rate > 0.0 ? 1 : 0;
				wheels[outer_front].esc_brake = strength;
			} else {
				// Understeer: brake the inner rear wheel and ease the throttle.
				int inner_rear = esc_target > 0.0 ? 2 : 3;
				wheels[inner_rear].esc_brake = strength * 0.7;
				esc_cut = 1.0 - 0.7 * strength;
			}
		}
	}

	// --- Clutch engagement.
	double ratio = total_ratio();
	double wheel_side = 0.0;
	for (int i = 0; i < WHEELS; i++) {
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
		lock_target = gearbox_rpm > idle_rpm + 250.0 ? 1.0 : clampd((rpm - (idle_rpm + 150.0)) / 650.0, 0.0, 1.0);
		if (shift_timer > 0.0) {
			lock_target = 0.0;
		}
		if (throttle < 0.02 && gearbox_rpm < idle_rpm + 120.0) {
			lock_target = 0.0;
		}
		clutch_lock += (lock_target - clutch_lock) * std::min(1.0, dt * 14.0);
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
	}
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
			te = thr_eff * (full + fric) - fric;
		}
		engine_torque_sum += te;
		if (turbo_gain > 0.0) {
			double target = thr_eff * spool_target_base;
			boost += (target - boost) * std::min(1.0, h / (target > boost ? 0.38 : 0.14));
		}

		// Tyre forces at the current wheel speeds, with their sensitivity to wheel speed.
		double fx[WHEELS], fy[WHEELS], dfx[WHEELS], ieff[WHEELS];
		for (int i = 0; i < WHEELS; i++) {
			Wheel &w = wheels[i];
			fx[i] = fy[i] = dfx[i] = 0.0;
			if (ws[i].contact && ws[i].fz > 0.0) {
				double rho, fx2, fy2, rho2;
				tyre_force(w, ws[i].mu, ws[i].shape, ws[i].peak, ws[i].fz, ws[i].vx, ws[i].vy_tan, w.omega, fx[i], fy[i], rho);
				tyre_force(w, ws[i].mu, ws[i].shape, ws[i].peak, ws[i].fz, ws[i].vx, ws[i].vy_tan, w.omega + 0.25, fx2, fy2, rho2);
				dfx[i] = std::max(0.0, (fx2 - fx[i]) / 0.25);
				ws[i].fx_sum += fx[i];
				ws[i].fy_sum += fy[i];
				ws[i].rho_sum += rho;
			}
			ieff[i] = w.inertia + h * dfx[i] * w.radius;
		}

		// Clutch torque that would bring engine and gearbox to the same speed.
		double tc = 0.0;
		if (ratio != 0.0 && clutch_max > 0.0) {
			double a_term = 0.0, b_term = 0.0, wg = 0.0;
			for (int i = 0; i < WHEELS; i++) {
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
		double td[WHEELS];
		for (int i = 0; i < WHEELS; i++) {
			td[i] = tc * ratio * wheels[i].drive_share;
		}
		for (int axle = 0; axle < 2; axle++) {
			int l = axle * 2, r = l + 1;
			double lsd = axle == 0 ? lsd_front : lsd_rear;
			if (lsd > 0.0 && wheels[l].drive_share > 0.0) {
				double cap = lsd_preload + lsd * (std::fabs(td[l]) + std::fabs(td[r]));
				double t = clampd(280.0 * (wheels[l].omega - wheels[r].omega), -cap, cap);
				td[l] -= t;
				td[r] += t;
			}
		}
		double clock = centre_lock * (low_range ? 3.0 : 1.0);
		if (clock > 0.0 && wheels[0].drive_share > 0.0 && wheels[2].drive_share > 0.0) {
			double wf_avg = 0.5 * (wheels[0].omega + wheels[1].omega), wr_avg = 0.5 * (wheels[2].omega + wheels[3].omega);
			double t = clampd(300.0 * (wf_avg - wr_avg), -clock, clock);
			td[0] -= t * 0.5;
			td[1] -= t * 0.5;
			td[2] += t * 0.5;
			td[3] += t * 0.5;
		}

		for (int i = 0; i < WHEELS; i++) {
			Wheel &w = wheels[i];
			double wn = w.omega + h * (td[i] - fx[i] * w.radius) / ieff[i];
			double tb = std::max(std::min(w.brake_torque * brake, w.abs_limit), w.brake_torque * w.esc_brake) + w.handbrake_torque * handbrake;
			if (tb > 0.0) {
				double dec = h * tb / ieff[i];
				wn = std::fabs(wn) <= dec ? 0.0 : wn - sgn(wn) * dec;
			}
			w.omega = wn;
		}
	}
	rpm = get_rpm();
	if (!electric && !stalled && allow_stall && rpm < stall_rpm && clutch_lock > 0.3 && gear != 0) {
		stalled = true;
	}
	if (!electric && !stalled && !allow_stall && engine_omega < idle_rpm * 0.5 * 2.0 * PI / 60.0) {
		engine_omega = idle_rpm * 0.5 * 2.0 * PI / 60.0;
	}

	// --- Sum up forces on the body.
	Vector3 force, torque;
	double steer_moment = 0.0, front_rho = 0.0;
	for (int i = 0; i < WHEELS; i++) {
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
		double roll = -s.rolling * s.fz * clampd(s.vx / 0.5, -1.0, 1.0);
		if (w.surface == 4 || w.surface == 7) {
			roll -= s.vx * std::fabs(s.vx) * (w.surface == 7 ? 14.0 : 3.0); // ploughing through sand or water
		}
		Vector3 fw = s.n * (float)s.fz + s.f * (float)(fx + roll) + s.s * (float)fy;
		force += fw;
		torque += s.r.cross(fw);
		w.fx = fx;
		w.fy = fy;
		w.slip_ratio = (w.omega * w.radius - s.vx) / std::max(std::fabs(s.vx), 1.0);
		double slide_x = w.omega * w.radius - s.vx;
		double slide_y = s.vy_tan * std::max(std::fabs(s.vx), 2.0);
		w.slip_speed = std::sqrt(slide_x * slide_x + slide_y * slide_y) * clampd(rho, 0.0, 1.0);
		if (w.steered) {
			double trail = mech_trail + pneu_trail * std::sqrt(clampd(s.fz / std::max(w.static_load, 1.0), 0.0, 3.0)) * clampd(1.0 - rho * 0.92, -0.08, 1.0);
			steer_moment += -fy * trail;
			front_rho += rho * 0.5;
		}
		// Heat and wear from sliding.
		double heat = std::sqrt(fx * fx + fy * fy) * w.slip_speed;
		w.temp += dt * (heat * 0.00035 - (w.temp - air_temp - 12.0 * smooth(0.0, 30.0, speed)) * (0.03 + speed * 0.0012));
		w.temp = clampd(w.temp, -30.0, 220.0);
		if (wear_enabled) {
			w.wear = std::min(1.0, w.wear + dt * heat * 1.2e-9);
		}
	}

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
		Vector3 pr = xf.basis.xform((wheels[2].pos + wheels[3].pos) * 0.5f) + xf.origin - com_world;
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
	o[19] = (float)front_rho;
	o[20] = shift_timer > 0.0 ? 1.0f : 0.0f;
	o[21] = (float)yaw_rate;
	o[22] = (float)dl;
	o[23] = (float)dr;
	grind = false;
	for (int i = 0; i < WHEELS; i++) {
		const Wheel &w = wheels[i];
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
	}
	return out;
}

PackedFloat32Array VehicleSim::get_ray_setup() const {
	// Per wheel: centre x, y, z at ride height, travel up, travel down, radius.
	PackedFloat32Array a;
	a.resize(WHEELS * 6);
	for (int i = 0; i < WHEELS; i++) {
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
	d["esc"] = esc_active;
	d["low_range"] = low_range;
	d["redline"] = redline_rpm;
	d["idle"] = idle_rpm;
	d["gear_count"] = (int64_t)gears.size();
	d["electric"] = electric;
	Array temps, wear, loads;
	for (int i = 0; i < WHEELS; i++) {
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
	ClassDB::bind_method(D_METHOD("step", "dt", "transform", "com_world", "linear_velocity", "angular_velocity", "contacts"), &VehicleSim::step);
	ClassDB::bind_method(D_METHOD("get_telemetry"), &VehicleSim::get_telemetry);
	ClassDB::bind_method(D_METHOD("get_rpm"), &VehicleSim::get_rpm);
	ClassDB::bind_method(D_METHOD("get_gear"), &VehicleSim::get_gear);
	ClassDB::bind_method(D_METHOD("get_wheel_omega", "index"), &VehicleSim::get_wheel_omega);
	ClassDB::bind_method(D_METHOD("get_ray_setup"), &VehicleSim::get_ray_setup);
	ClassDB::bind_method(D_METHOD("get_max_steer"), &VehicleSim::get_max_steer);
	ClassDB::bind_method(D_METHOD("set_tyre_wear_enabled", "on"), &VehicleSim::set_tyre_wear_enabled);
}
