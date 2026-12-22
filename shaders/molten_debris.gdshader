shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
// Ejecta strung out from the breach, lit by the star and by the open core.
// INSTANCE_CUSTOM: heat, spin rate, phase, brightness.

uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 center = vec3(0.0);
uniform float reach = 1600.0;
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
uniform vec4 sunlight : source_color = vec4(1.0, 0.86, 0.72, 1.0);
uniform vec4 melt : source_color = vec4(1.0, 0.27, 0.035, 1.0);
global uniform float sky_clock;

varying vec3 world_place;
varying vec3 world_normal;
varying vec3 local;
varying vec4 traits;

void vertex() {
	traits = INSTANCE_CUSTOM;
	float angle = (traits.y - 0.5) * sky_clock * 0.12 + traits.z * TAU;
	mat2 turn = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
	VERTEX.xz = turn * VERTEX.xz;
	NORMAL.xz = turn * NORMAL.xz;
	local = VERTEX;
	world_place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 w = pow(abs(normalize(cross(dFdx(local), dFdy(local)))), vec3(3.0));
	w /= w.x + w.y + w.z;
	vec3 p = local * 0.7 + traits.z * 9.0;
	vec3 tone = texture(stone, p.yz).rgb * w.x + texture(stone, p.zx).rgb * w.y + texture(stone, p.xy).rgb * w.z;
	tone *= vec3(0.86, 0.68, 0.58) * (0.5 + traits.w);
	vec3 away = (world_place - center) / reach;
	float span = max(length(away), 0.4);
	float core = max(dot(n, -away / span) * 0.8 + 0.2, 0.0) / (span * span);
	vec3 light = sunlight.rgb * max(dot(n, sun_direction), 0.0) * 1.2 + melt.rgb * core * 2.2 + vec3(0.014, 0.010, 0.012);
	float crack = abs(celestial_noise(local * 2.7 + traits.z * 31.0) - 0.5);
	float glow = (1.0 - smoothstep(0.0, 0.045, crack)) * traits.x * traits.x * traits.x;
	ALBEDO = tone * light + mix(melt.rgb, vec3(1.0, 0.62, 0.24), traits.x * 0.6) * glow * 3.6;
}
