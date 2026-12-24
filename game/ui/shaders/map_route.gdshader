shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
// The route: seen through whatever stands in front of it.
#include "map_line.gdshaderinc"
