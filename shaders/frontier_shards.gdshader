shader_type spatial;
#include "res://shaders/basalt.gdshaderinc"
uniform float vanish = 440.0;

void vertex() {
	PLACE
	float size = max(place_size.x, max(place_size.y, place_size.z));
	float room = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	float show = smoothstep(16.0 + size, 36.0 + size * 1.5, room);
	show *= 1.0 - smoothstep(vanish * 0.8, vanish, room / max(size, 0.01));
	VERTEX *= show;
}

void fragment() {
	vec3 p = grain_point / grain_size;
	vec3 w = abs(grain_facing);
	vec2 uv = w.x > max(w.y, w.z) ? p.zy : (w.y > w.z ? p.xz : p.xy);
	float grain = texture(stone, uv).g;
	if (crumbled(world_point - CAMERA_POSITION_WORLD, CAMERA_POSITION_WORLD, grain, FRAGCOORD.xy)) {
		discard;
	}
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mineral * (grain * 1.12 + 0.22 + rim * 1.85);
	ROUGHNESS = 0.54;
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
