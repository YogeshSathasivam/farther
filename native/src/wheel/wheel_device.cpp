#include "wheel_device.h"

#include <godot_cpp/core/class_db.hpp>

#include <SDL3/SDL.h>

#include <algorithm>
#include <cmath>
#include <cstring>

using namespace godot;

namespace {

bool sdl_ready = false;
bool sdl_failed = false;

bool looks_like_wheel(Uint16 vendor, Uint16 product, SDL_JoystickType type, const char *name) {
	if (type == SDL_JOYSTICK_TYPE_WHEEL) {
		return true;
	}
	// Common wheel makers: Logitech wheels, Thrustmaster, Fanatec, Moza, Simucube, Simagic.
	if (vendor == 0x046d && ((product >= 0xc24f && product <= 0xc26e) || (product >= 0xc294 && product <= 0xc29c))) {
		return true;
	}
	if (vendor == 0x044f && product >= 0xb65d) {
		return true;
	}
	if (vendor == 0x0eb7 || vendor == 0x346e || vendor == 0x16d0 || vendor == 0x0483) {
		return true;
	}
	if (name) {
		String n = String(name).to_lower();
		if (n.contains("wheel") || n.contains("racing") || n.contains("g29") || n.contains("g920") || n.contains("g923")) {
			return true;
		}
	}
	return false;
}

// Logitech wheels whose rotation can be set with a plain command, while the system lets us write to them.
bool takes_range(Uint16 vendor, Uint16 product) {
#if defined(_WIN32)
	(void)vendor;
	(void)product;
	return false; // there it belongs to the maker's own program
#else
	return vendor == 0x046d && (product == 0xc24f || product == 0xc29b || product == 0xc299 || product == 0xc29a);
#endif
}

} // namespace

WheelDevice::WheelDevice() {}

WheelDevice::~WheelDevice() {
	close();
}

bool WheelDevice::init() {
	if (sdl_ready) {
		return true;
	}
	if (sdl_failed) {
		return false;
	}
	// The game window belongs to Godot, so SDL never has focus: allow input anyway.
	SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
#if defined(_WIN32)
	// On Windows the maker's driver (G HUB for Logitech) provides force feedback through DirectInput.
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_LG4FF, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_THREAD, "1");
#else
	// Elsewhere SDL talks to Logitech wheels directly.
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_LG4FF, "1");
#endif
	if (!SDL_Init(SDL_INIT_JOYSTICK | SDL_INIT_HAPTIC)) {
		last_error = String("SDL could not start: ") + SDL_GetError();
		sdl_failed = true;
		return false;
	}
	SDL_SetJoystickEventsEnabled(false);
	sdl_ready = true;
	return true;
}

Array WheelDevice::list_devices() {
	Array out;
	if (!init()) {
		return out;
	}
	SDL_UpdateJoysticks();
	int count = 0;
	SDL_JoystickID *ids = SDL_GetJoysticks(&count);
	for (int i = 0; ids && i < count; i++) {
		Dictionary d;
		const char *name = SDL_GetJoystickNameForID(ids[i]);
		Uint16 v = SDL_GetJoystickVendorForID(ids[i]), p = SDL_GetJoystickProductForID(ids[i]);
		SDL_JoystickType t = SDL_GetJoystickTypeForID(ids[i]);
		d["id"] = (int64_t)ids[i];
		d["name"] = name ? String(name) : String("Unknown device");
		d["vendor"] = (int64_t)v;
		d["product"] = (int64_t)p;
		d["is_wheel"] = looks_like_wheel(v, p, t, name);
		out.push_back(d);
	}
	if (ids) {
		SDL_free(ids);
	}
	return out;
}

bool WheelDevice::open(int64_t instance_id) {
	close();
	if (!init()) {
		return false;
	}
	joystick = SDL_OpenJoystick((SDL_JoystickID)instance_id);
	if (!joystick) {
		last_error = String("Could not open the device: ") + SDL_GetError();
		return false;
	}
	vendor = SDL_GetJoystickVendor(joystick);
	product = SDL_GetJoystickProduct(joystick);
	if (SDL_IsJoystickHaptic(joystick)) {
		haptic = SDL_OpenHapticFromJoystick(joystick);
		if (haptic) {
			features = SDL_GetHapticFeatures(haptic);
			if (features & SDL_HAPTIC_AUTOCENTER) {
				SDL_SetHapticAutocenter(haptic, 0);
			}
			if (features & SDL_HAPTIC_GAIN) {
				SDL_SetHapticGain(haptic, 100);
			}
			if (features & SDL_HAPTIC_CONSTANT) {
				SDL_HapticEffect e;
				SDL_zero(e);
				e.type = SDL_HAPTIC_CONSTANT;
				e.constant.direction.type = SDL_HAPTIC_STEERING_AXIS;
				e.constant.length = SDL_HAPTIC_INFINITY;
				e.constant.level = 0;
				fx_constant = SDL_CreateHapticEffect(haptic, &e);
				if (fx_constant >= 0) {
					SDL_RunHapticEffect(haptic, fx_constant, SDL_HAPTIC_INFINITY);
				} else {
					last_error = String("Force feedback effect failed: ") + SDL_GetError();
				}
			}
		} else {
			last_error = String("Force feedback could not start: ") + SDL_GetError();
		}
	}
	last_force = 0;
	last_damper = last_friction = last_spring = -1;
	last_leds = -1;
	// SDL turns these wheels to 900 degrees when it opens them.
	SDL_SetEnvironmentVariable(SDL_GetEnvironment(), "SDL_HIDAPI_LG4FF_RANGE", "900", true);
	range_deg = can_set_range() ? 900.0 : 0.0;
	return true;
}

void WheelDevice::close() {
	if (haptic) {
		ffb_stop();
		SDL_CloseHaptic(haptic);
		haptic = nullptr;
	}
	if (joystick) {
		if (range_deg > 0.0 && range_deg < 900.0) {
			set_range(900.0); // as other games expect to find it
		}
		SDL_CloseJoystick(joystick);
		joystick = nullptr;
	}
	range_deg = 0.0;
	fx_constant = fx_damper = fx_friction = fx_spring = -1;
	features = 0;
}

bool WheelDevice::poll() {
	if (!sdl_ready) {
		return false;
	}
	SDL_UpdateJoysticks();
	if (joystick && !SDL_JoystickConnected(joystick)) {
		// Unplugged: drop everything so no stale force is left behind.
		haptic = nullptr;
		SDL_CloseJoystick(joystick);
		joystick = nullptr;
		fx_constant = fx_damper = fx_friction = fx_spring = -1;
		last_error = "The wheel was disconnected.";
		return false;
	}
	return joystick != nullptr;
}

PackedFloat32Array WheelDevice::get_axes() const {
	PackedFloat32Array a;
	if (!joystick) {
		return a;
	}
	int n = SDL_GetNumJoystickAxes(joystick);
	a.resize(n);
	for (int i = 0; i < n; i++) {
		a.set(i, std::max(-1.0f, (float)SDL_GetJoystickAxis(joystick, i) / 32767.0f));
	}
	return a;
}

PackedByteArray WheelDevice::get_buttons() const {
	PackedByteArray b;
	if (!joystick) {
		return b;
	}
	int n = SDL_GetNumJoystickButtons(joystick);
	b.resize(n);
	for (int i = 0; i < n; i++) {
		b.set(i, SDL_GetJoystickButton(joystick, i) ? 1 : 0);
	}
	return b;
}

int64_t WheelDevice::get_hat(int64_t index) const {
	if (!joystick || index < 0 || index >= SDL_GetNumJoystickHats(joystick)) {
		return 0;
	}
	return SDL_GetJoystickHat(joystick, (int)index);
}

Dictionary WheelDevice::get_info() const {
	Dictionary d;
	d["open"] = joystick != nullptr;
	if (!joystick) {
		return d;
	}
	const char *name = SDL_GetJoystickName(joystick);
	d["name"] = name ? String(name) : String("Unknown device");
	d["vendor"] = (int64_t)vendor;
	d["product"] = (int64_t)product;
	d["axes"] = SDL_GetNumJoystickAxes(joystick);
	d["buttons"] = SDL_GetNumJoystickButtons(joystick);
	d["hats"] = SDL_GetNumJoystickHats(joystick);
	d["sets_range"] = can_set_range();
	d["range"] = range_deg;
	d["ffb"] = haptic != nullptr && fx_constant >= 0;
	d["ffb_constant"] = (features & SDL_HAPTIC_CONSTANT) != 0;
	d["ffb_damper"] = (features & SDL_HAPTIC_DAMPER) != 0;
	d["ffb_friction"] = (features & SDL_HAPTIC_FRICTION) != 0;
	d["ffb_spring"] = (features & SDL_HAPTIC_SPRING) != 0;
	d["ffb_gain"] = (features & SDL_HAPTIC_GAIN) != 0;
	return d;
}

void WheelDevice::ffb_set_force(double value) {
	if (!haptic || fx_constant < 0) {
		return;
	}
	int level = (int)std::lround(std::clamp(value, -1.0, 1.0) * 32767.0);
	if (level == last_force) {
		return;
	}
	SDL_HapticEffect e;
	SDL_zero(e);
	e.type = SDL_HAPTIC_CONSTANT;
	e.constant.direction.type = SDL_HAPTIC_STEERING_AXIS;
	e.constant.length = SDL_HAPTIC_INFINITY;
	e.constant.level = (Sint16)level;
	if (SDL_UpdateHapticEffect(haptic, fx_constant, &e)) {
		last_force = level;
		ffb_writes++;
	}
}

void WheelDevice::set_condition(int &effect, int &last, uint32_t type, double value, double centre) {
	if (!haptic || !(features & type)) {
		return;
	}
	int coeff = (int)std::lround(std::clamp(value, 0.0, 1.0) * 32767.0);
	int c = (int)std::lround(std::clamp(centre, -1.0, 1.0) * 32767.0);
	if (coeff == last && (type != SDL_HAPTIC_SPRING || c == last_centre)) {
		return;
	}
	SDL_HapticEffect e;
	SDL_zero(e);
	e.type = (SDL_HapticEffectType)type;
	e.condition.direction.type = SDL_HAPTIC_STEERING_AXIS;
	e.condition.length = SDL_HAPTIC_INFINITY;
	for (int i = 0; i < 3; i++) {
		e.condition.right_sat[i] = 0xFFFF;
		e.condition.left_sat[i] = 0xFFFF;
		e.condition.right_coeff[i] = (Sint16)coeff;
		e.condition.left_coeff[i] = (Sint16)coeff;
		e.condition.center[i] = (Sint16)c;
	}
	if (effect < 0) {
		effect = SDL_CreateHapticEffect(haptic, &e);
		if (effect >= 0) {
			SDL_RunHapticEffect(haptic, effect, SDL_HAPTIC_INFINITY);
		}
	} else {
		SDL_UpdateHapticEffect(haptic, effect, &e);
	}
	last = coeff;
	if (type == SDL_HAPTIC_SPRING) {
		last_centre = c;
	}
	ffb_writes++;
}

void WheelDevice::ffb_set_damper(double value) {
	set_condition(fx_damper, last_damper, SDL_HAPTIC_DAMPER, value, 0.0);
}

void WheelDevice::ffb_set_friction(double value) {
	set_condition(fx_friction, last_friction, SDL_HAPTIC_FRICTION, value, 0.0);
}

void WheelDevice::ffb_set_spring(double value, double centre) {
	set_condition(fx_spring, last_spring, SDL_HAPTIC_SPRING, value, centre);
}

void WheelDevice::ffb_set_gain(double value) {
	if (haptic && (features & SDL_HAPTIC_GAIN)) {
		SDL_SetHapticGain(haptic, (int)std::lround(std::clamp(value, 0.0, 1.0) * 100.0));
	}
}

void WheelDevice::ffb_stop() {
	if (!haptic) {
		return;
	}
	ffb_set_force(0.0);
	ffb_set_damper(0.0);
	ffb_set_friction(0.0);
	ffb_set_spring(0.0, 0.0);
}

void WheelDevice::set_rev_leds(int64_t count) {
	// Logitech rev lights, sent as a raw command. Only possible where the
	// system lets us write to the wheel directly, so not on Windows.
#if !defined(_WIN32)
	if (!joystick || vendor != 0x046d) {
		return;
	}
	int n = (int)std::clamp<int64_t>(count, 0, 5);
	if (n == last_leds) {
		return;
	}
	last_leds = n;
	SDL_hid_device *dev = SDL_hid_open(vendor, product, nullptr);
	if (dev) {
		unsigned char cmd[7] = { 0xf8, 0x12, (unsigned char)((1 << n) - 1), 0x00, 0x00, 0x00, 0x00 };
		SDL_hid_write(dev, cmd, sizeof(cmd));
		SDL_hid_close(dev);
	}
#else
	(void)count;
#endif
}

bool WheelDevice::can_set_range() const {
	return joystick != nullptr && takes_range(vendor, product);
}

// Sets how far the wheel turns from lock to lock. Its readings then cover the new range.
bool WheelDevice::set_range(double degrees) {
	if (!can_set_range()) {
		return false;
	}
	int range = (int)std::lround(std::clamp(degrees, 40.0, 900.0));
	if (range == (int)std::lround(range_deg)) {
		return true;
	}
	// SDL sends its own figure once, with the first news from the wheel. This makes it the same one.
	char text[8];
	SDL_snprintf(text, sizeof(text), "%d", range);
	SDL_SetEnvironmentVariable(SDL_GetEnvironment(), "SDL_HIDAPI_LG4FF_RANGE", text, true);
	unsigned char cmd[7] = { 0xf8, 0x81, (unsigned char)(range & 0xff), (unsigned char)(range >> 8), 0x00, 0x00, 0x00 };
	if (!SDL_SendJoystickEffect(joystick, cmd, sizeof(cmd))) {
		last_error = String("The wheel's rotation could not be set: ") + SDL_GetError();
		return false;
	}
	range_deg = range;
	return true;
}

void WheelDevice::_bind_methods() {
	ClassDB::bind_method(D_METHOD("init"), &WheelDevice::init);
	ClassDB::bind_method(D_METHOD("list_devices"), &WheelDevice::list_devices);
	ClassDB::bind_method(D_METHOD("open", "instance_id"), &WheelDevice::open);
	ClassDB::bind_method(D_METHOD("close"), &WheelDevice::close);
	ClassDB::bind_method(D_METHOD("is_open"), &WheelDevice::is_open);
	ClassDB::bind_method(D_METHOD("poll"), &WheelDevice::poll);
	ClassDB::bind_method(D_METHOD("get_axes"), &WheelDevice::get_axes);
	ClassDB::bind_method(D_METHOD("get_buttons"), &WheelDevice::get_buttons);
	ClassDB::bind_method(D_METHOD("get_hat", "index"), &WheelDevice::get_hat);
	ClassDB::bind_method(D_METHOD("get_info"), &WheelDevice::get_info);
	ClassDB::bind_method(D_METHOD("get_error"), &WheelDevice::get_error);
	ClassDB::bind_method(D_METHOD("ffb_available"), &WheelDevice::ffb_available);
	ClassDB::bind_method(D_METHOD("ffb_set_force", "value"), &WheelDevice::ffb_set_force);
	ClassDB::bind_method(D_METHOD("ffb_set_damper", "value"), &WheelDevice::ffb_set_damper);
	ClassDB::bind_method(D_METHOD("ffb_set_friction", "value"), &WheelDevice::ffb_set_friction);
	ClassDB::bind_method(D_METHOD("ffb_set_spring", "value", "centre"), &WheelDevice::ffb_set_spring);
	ClassDB::bind_method(D_METHOD("ffb_set_gain", "value"), &WheelDevice::ffb_set_gain);
	ClassDB::bind_method(D_METHOD("ffb_stop"), &WheelDevice::ffb_stop);
	ClassDB::bind_method(D_METHOD("set_rev_leds", "count"), &WheelDevice::set_rev_leds);
	ClassDB::bind_method(D_METHOD("can_set_range"), &WheelDevice::can_set_range);
	ClassDB::bind_method(D_METHOD("set_range", "degrees"), &WheelDevice::set_range);
	ClassDB::bind_method(D_METHOD("get_range"), &WheelDevice::get_range);
	ClassDB::bind_method(D_METHOD("get_ffb_writes"), &WheelDevice::get_ffb_writes);
}
