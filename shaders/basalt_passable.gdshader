shader_type spatial;
// The bounce term in basalt.gdshaderinc stands in for sky light.
render_mode ambient_light_disabled;

#define PASSABLE
#include "res://shaders/basalt.gdshaderinc"
#include "res://shaders/basalt_body.gdshaderinc"
