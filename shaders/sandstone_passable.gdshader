shader_type spatial;
// The bounce term in sandstone.gdshaderinc stands in for sky light.
render_mode ambient_light_disabled;

#define PASSABLE
#include "res://shaders/sandstone.gdshaderinc"
#include "res://shaders/sandstone_body.gdshaderinc"
