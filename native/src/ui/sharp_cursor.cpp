#include "sharp_cursor.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

#ifdef __APPLE__
#include <CoreGraphics/CGGeometry.h>
#include <objc/message.h>
#include <objc/runtime.h>

static double dots_now = 1.0;
typedef id (*InitCursor)(id, SEL, id, CGPoint);
static InitCursor original = nullptr;

static id init_cursor(id self, SEL cmd, id image, CGPoint spot) {
	if (dots_now > 1.0 && image) {
		CGSize size = ((CGSize(*)(id, SEL))objc_msgSend)(image, sel_registerName("size"));
		size.width /= dots_now;
		size.height /= dots_now;
		((void (*)(id, SEL, CGSize))objc_msgSend)(image, sel_registerName("setSize:"), size);
		spot.x /= dots_now;
		spot.y /= dots_now;
	}
	return original(self, cmd, image, spot);
}

bool SharpCursor::set_dots_per_point(double dots) {
#if defined(__arm64__)
	if (!original) {
		Class c = objc_getClass("NSCursor");
		Method m = c ? class_getInstanceMethod(c, sel_registerName("initWithImage:hotSpot:")) : nullptr;
		if (!m) {
			return false;
		}
		original = (InitCursor)method_getImplementation(m);
		method_setImplementation(m, (IMP)init_cursor);
	}
	dots_now = dots;
	return true;
#else
	return false; // sizes come back another way there
#endif
}
#else
bool SharpCursor::set_dots_per_point(double dots) {
	return false;
}
#endif

void SharpCursor::_bind_methods() {
	ClassDB::bind_static_method("SharpCursor", D_METHOD("set_dots_per_point", "dots"), &SharpCursor::set_dots_per_point);
}
