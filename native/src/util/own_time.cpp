#include "own_time.h"

#include "quick_lock.h"

#include <godot_cpp/core/class_db.hpp>

#ifdef _WIN32
#include <windows.h>
#else
#include <time.h>
#endif

using namespace godot;

int64_t OwnTime::usec() {
#ifdef _WIN32
	// In steps of about a sixty-fourth of a second.
	FILETIME made, ended, kernel, user;
	if (!GetThreadTimes(GetCurrentThread(), &made, &ended, &kernel, &user)) {
		return 0;
	}
	auto ticks = [](const FILETIME &t) { return ((int64_t)t.dwHighDateTime << 32) | t.dwLowDateTime; };
	return (ticks(kernel) + ticks(user)) / 10;
#else
	timespec t;
	if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t) != 0) {
		return 0;
	}
	return (int64_t)t.tv_sec * 1000000 + t.tv_nsec / 1000;
#endif
}

int64_t OwnTime::waited() {
	return QuickLock::waited;
}

void OwnTime::_bind_methods() {
	ClassDB::bind_static_method("OwnTime", D_METHOD("waited"), &OwnTime::waited);
	ClassDB::bind_static_method("OwnTime", D_METHOD("usec"), &OwnTime::usec);
}
