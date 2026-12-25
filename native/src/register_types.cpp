#include "audio/sound_forge.h"
#include "audio/synth_stream.h"
#include "people/people_sim.h"
#include "ui/map_mesher.h"
#include "ui/sharp_cursor.h"
#include "util/own_time.h"
#include "util/quick_lock.h"
#include "util/app_swap.h"
#include "vehicle/vehicle_sim.h"
#include "wheel/wheel_device.h"
#include "world/building_kit.h"
#include "world/rail_path.h"
#include "world/world_gen.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static void initialize_farther(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	QuickLock::main_thread = std::this_thread::get_id();
	GDREGISTER_ABSTRACT_CLASS(OwnTime);
	GDREGISTER_CLASS(RailPath);
	GDREGISTER_CLASS(WorldGen);
	GDREGISTER_CLASS(BuildingKit);
	GDREGISTER_CLASS(VehicleSim);
	GDREGISTER_CLASS(WheelDevice);
	GDREGISTER_CLASS(SynthPlayback);
	GDREGISTER_CLASS(SynthStream);
	GDREGISTER_CLASS(SoundForge);
	GDREGISTER_CLASS(MapMesher);
	GDREGISTER_CLASS(PeopleSim);
	GDREGISTER_ABSTRACT_CLASS(SharpCursor);
	GDREGISTER_ABSTRACT_CLASS(AppSwap);
}

static void uninitialize_farther(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		AppSwap::the_end(); // an update, if one is waiting: the scene and everything that reads files is gone by now
	}
}

extern "C" {
GDExtensionBool GDE_EXPORT farther_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address, const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_farther);
	init_obj.register_terminator(uninitialize_farther);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
