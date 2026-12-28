// Vehicle dynamics solver: wheel ray casts, tyres, suspension, drivetrain, aerodynamics and driver assists, for
// anything with two to six axles, with an engine or towed. drive() feels for the ground and returns the total
// force and torque to apply to the body.
#pragma once

#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <vector>

namespace godot {

class VehicleSim : public RefCounted {
	GDCLASS(VehicleSim, RefCounted)

public:
	static constexpr int MAX_AXLES = 6;
	static constexpr int MAX_WHEELS = MAX_AXLES * 2; // axle by axle from the front, left wheel then right
	static constexpr int CONTACT_STRIDE = 10; // hit, compression, point xyz, normal xyz, surface, puddle
	static constexpr int OUT_HEADER = 32;
	static constexpr int OUT_WHEEL_STRIDE = 12;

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
		double angle = 0.0, turned = 0.0; // how far it is steered, and how far it has rolled round, radians
		uint64_t ground_id = 0; // what it stood on last, and that thing's surface (-1: ask the world)
		int ground_surface = -1;
		// Telemetry from the last step
		double load = 0.0, slip_ratio = 0.0, slip_speed = 0.0, compression = 0.0, fx = 0.0, fy = 0.0;
		int surface = 0;
	};

	struct Axle {
		double z = 0.0, track = 1.55; // where it is along the body (forward is negative), and wheel to wheel
		double steer = 0.0; // 1 follows the turn exactly, 0 is fixed
		double drive = 0.0; // share of the engine's pull
		double arb = 0.0, lsd = 0.0;
		bool rear = false; // behind the middle of the weight
		bool air = false; // air springs, which pump themselves level whatever the load
		int group = 0; // axles of one group share their load
		double load = 0.0; // kg it carries at rest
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
	void set_ground(const Callable &p_surface, const Callable &p_puddle);
	void set_body(const RID &p_body, int64_t p_mask);
	void add_ignored(const RID &p_body);
	void set_carried(double p_mass, double p_z);
	void set_retarder(double p_level) { retarder = p_level; }
	PackedFloat32Array drive(PhysicsDirectSpaceState3D *space, double dt, const Transform3D &xf, const Vector3 &com_world, const Vector3 &lin_vel, const Vector3 &ang_vel);
	PackedFloat32Array step(double dt, const Transform3D &xf, const Vector3 &com_world, const Vector3 &lin_vel, const Vector3 &ang_vel, const PackedFloat32Array &contacts);
	Dictionary get_telemetry() const;
	double get_rpm() const;
	int64_t get_gear() const { return gear; }
	double get_wheel_omega(int64_t i) const { return i >= 0 && i < count ? wheels[i].omega : 0.0; }
	int64_t get_wheel_count() const { return count; }
	PackedFloat32Array get_ray_setup() const;
	PackedFloat32Array get_contacts() const { return contacts; }
	PackedVector3Array get_contact_points() const { return points; }
	PackedInt32Array get_surfaces() const;
	PackedFloat32Array get_spins() const;
	double get_max_steer() const { return max_steer; }
	void set_tyre_wear_enabled(bool on) { wear_enabled = on; }

protected:
	static void _bind_methods();

private:
	Wheel wheels[MAX_WHEELS];
	Axle axles[MAX_AXLES];
	int count = 4, axle_count = 2;
	double level[MAX_AXLES]; // how hard each group of air springs is pumped up, 1 for its rated load
	double fixed_z = 1.3; // the vehicle turns about this line: the middle of the axles that do not steer

	// Feeling for the ground
	Ref<PhysicsRayQueryParameters3D> query;
	TypedArray<RID> ignored;
	Callable surface_lookup, puddle_lookup;
	PackedFloat32Array contacts;
	PackedVector3Array points;
	void feel(PhysicsDirectSpaceState3D *space, const Transform3D &xf);

	// Body
	double mass = 1300.0;
	double carried = 0.0, carried_z = 0.0, com_z = 0.0, body_inertia = 2000.0; // a trailer resting on it
	double cda = 0.68, cda_side = 1.8, cla_front = 0.0, cla_rear = 0.0;
	double cp_height = 0.1, cp_forward = 0.0; // centre of side pressure, relative to the centre of mass
	double max_steer = 0.6;
	double steer_ratio = 14.0;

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
	double lsd_preload = 30.0, centre_lock = 0.0;
	bool has_low_range = false;
	bool towed = false; // no engine at all
	int start_gear = 1;
	double clutch_span = 650.0; // engine speed over which an automatic clutch closes
	double shift_band[4] = { 0, 0, 0, 0 }; // change up at (gently, flat out) and down at (gently, flat out), rpm
	double engine_brake = 0.0, retarder = -1.0; // strongest engine braking, and how much of it: -1 with the pedal
	double brake_lag = 0.0, brake_now = 0.0; // air brakes answer late
	double speed_limit = 0.0, rolling_scale = 1.0;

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
	double bog_time = 0.0, bog = 0.0; // seconds of gas without getting away on soft ground, and the help given for it, 0 to 1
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
	double ratio_of(int g) const;
	void update_level(double dt);
	void update_arms();
	void pump();
	void tyre_force(double mu, double shape_c, double peak_scale, double fz, double ux, double uy, double &fx, double &fy, double &rho) const;
	void update_auto_gearbox(double dt);
	void update_reference(double dt, double delta, double yaw_rate, double v_right, const double *mu);
};

} // namespace godot
