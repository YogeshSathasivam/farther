// Vehicle dynamics solver: tyres, suspension, drivetrain, aerodynamics and
// driver assists. The game does the wheel ray casts and hands the contacts to
// step(), which returns the total force and torque to apply to the body.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <vector>

namespace godot {

class VehicleSim : public RefCounted {
	GDCLASS(VehicleSim, RefCounted)

public:
	static constexpr int WHEELS = 4; // FL, FR, RL, RR
	static constexpr int CONTACT_STRIDE = 10; // hit, compression, point xyz, normal xyz, surface, puddle
	static constexpr int OUT_HEADER = 32;
	static constexpr int OUT_WHEEL_STRIDE = 10;

	struct Wheel {
		// Configuration
		Vector3 pos; // wheel centre at ride height, body space
		double radius = 0.33;
		double inertia = 1.2;
		double travel_up = 0.09, travel_down = 0.11;
		double spring = 30000.0, damp_bump = 2500.0, damp_rebound = 4000.0;
		double static_load = 3500.0;
		double brake_torque = 2000.0;
		double handbrake_torque = 0.0;
		double drive_share = 0.0; // share of gearbox torque, sums to 1 over all wheels
		bool steered = false;
		// State
		double omega = 0.0;
		double prev_g = 0.0; // ground height under the wheel at the last tick, as compression
		double hub = 0.0, hub_vel = 0.0; // the wheel's own travel, separate from the body
		double ux = 0.0, uy = 0.0; // stretch of the tyre's contact patch along and across the wheel, metres
		double unsprung = 38.0, tyre_k = 210000.0, tyre_c = 900.0, tyre_sag = 0.016;
		double grip = 1.0; // wider tyres at one end grip better
		double slip_angle = 0.0;
		double temp = 40.0;
		double wear = 0.0;
		double abs_slip = -1.0; // the slip anti-lock holds this wheel at, below 0 when it is not needed
		double peak_scale = 1.0;
		double peak_torque = 0.0;
		double esc_brake = 0.0;
		bool had_contact = false;
		// Telemetry from the last step
		double load = 0.0, slip_ratio = 0.0, slip_speed = 0.0, compression = 0.0, fx = 0.0, fy = 0.0;
		int surface = 0;
	};

	VehicleSim();

	void configure(const Dictionary &cfg);
	void reset_state();
	void set_inputs(double p_steer, double p_throttle, double p_brake, double p_clutch, double p_handbrake);
	void set_assists(double p_abs, double p_tc, double p_esc, bool p_auto_gears, bool p_auto_clutch, bool p_allow_stall);
	void set_environment(double p_air_density, const Vector3 &p_wind, double p_wetness, double p_snow, double p_air_temp);
	void shift_up();
	void shift_down();
	void set_gear(int64_t g);
	void set_drive_mode(int64_t mode); // 1 drive, 0 neutral, -1 reverse (automatic gearbox)
	void set_low_range(bool on);
	void start_engine();
	PackedFloat32Array step(double dt, const Transform3D &xf, const Vector3 &com_world, const Vector3 &lin_vel, const Vector3 &ang_vel, const PackedFloat32Array &contacts);
	Dictionary get_telemetry() const;
	double get_rpm() const;
	int64_t get_gear() const { return gear; }
	double get_wheel_omega(int64_t i) const { return i >= 0 && i < WHEELS ? wheels[i].omega : 0.0; }
	PackedFloat32Array get_ray_setup() const;
	double get_max_steer() const { return max_steer; }
	void set_tyre_wear_enabled(bool on) { wear_enabled = on; }

protected:
	static void _bind_methods();

private:
	Wheel wheels[WHEELS];

	// Body
	double mass = 1300.0;
	double wheelbase = 2.6, track_f = 1.55, track_r = 1.55;
	double cda = 0.68, cda_side = 1.8, cla_front = 0.0, cla_rear = 0.0;
	double cp_height = 0.1, cp_forward = 0.0; // centre of side pressure, relative to the centre of mass
	double max_steer = 0.6;
	double steer_ratio = 14.0;
	double arb_front = 12000.0, arb_rear = 8000.0;

	// Tyres
	double mu_base = 1.05;
	double load_sens = 0.12;
	double peak_slip_ratio = 0.10, peak_slip_angle = 0.14;
	double tyre_offroad = 0.0;
	double relax_length = 0.35;
	double roll_centre = 0.06; // height the side forces act through, above the road
	double pneu_trail = 0.035, mech_trail = 0.018;
	bool wear_enabled = true;

	// Engine and drivetrain
	bool electric = false;
	std::vector<double> curve_rpm, curve_torque;
	double idle_rpm = 850.0, redline_rpm = 6800.0, stall_rpm = 380.0;
	double engine_inertia = 0.16;
	double engine_friction = 18.0, engine_friction_rpm = 9.0;
	double turbo_gain = 0.0, turbo_spool_lo = 1800.0, turbo_spool_hi = 3600.0;
	double regen_torque = 0.0;
	std::vector<double> gears; // forward ratios, gears[0] is first
	double reverse_ratio = 3.4, final_drive = 3.9, low_range_ratio = 2.6;
	double shift_time = 0.25;
	double clutch_capacity = 500.0, clutch_bite = 0.5;
	double lsd_front = 0.0, lsd_rear = 0.0, lsd_preload = 30.0, centre_lock = 0.0;
	bool has_low_range = false;

	// Inputs and settings
	double steer = 0.0, throttle = 0.0, brake = 0.0, clutch = 0.0, handbrake = 0.0;
	double abs_level = 1.0, tc_level = 1.0, esc_level = 1.0;
	bool auto_gears = true, auto_clutch = true, allow_stall = false;
	double air_density = 1.2, wetness = 0.0, snow = 0.0, air_temp = 18.0;
	Vector3 wind;

	// State
	double engine_omega = 90.0;
	double boost = 0.0;
	int gear = 1; // -1 reverse, 0 neutral, 1.. forward
	int pending_gear = 1;
	double shift_timer = 0.0;
	int drive_mode = 1;
	bool low_range = false;
	bool stalled = false;
	double limiter_timer = 0.0;
	double tc_mod = 1.0;
	double clutch_lock = 0.0;
	bool grind = false;
	double shift_cooldown = 0.0;
	double arm_f = 1.3, arm_r = 1.3, yaw_inertia = 2000.0; // the car seen from above, for stability control
	double ref_yaw = 0.0, ref_side = 0.0; // how a steady car would be turning and drifting, left positive
	double front_slide = 0.0, rear_slide = 0.0; // sideways slip of each end; 1 is the most grip
	double esc_over = 0.0, esc_under = 0.0, esc_lamp = 0.0, abs_lamp = 0.0, tc_lamp = 0.0;
	bool esc_over_on = false, esc_under_on = false;

	// Telemetry
	double out_steer_torque = 0.0, out_engine_torque = 0.0, out_throttle = 0.0;
	bool abs_active = false, tc_active = false, esc_active = false;
	double speed_fwd = 0.0;

	double engine_curve(double rpm) const;
	double total_ratio() const;
	void tyre_force(double mu, double shape_c, double peak_scale, double fz, double ux, double uy, double &fx, double &fy, double &rho) const;
	void update_auto_gearbox(double dt);
	void update_reference(double dt, double delta, double yaw_rate, double v_right, const double *mu);
};

} // namespace godot
