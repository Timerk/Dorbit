shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
#include "res://shaders/pulsar.gdshaderinc"
// Ice shards of the ring. Clear ice carries light through to its shadowed side.
// INSTANCE_CUSTOM: tint, spin rate, phase, clarity.

uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform float reach = 1900.0;
uniform vec4 ice : source_color = vec4(0.46, 0.92, 0.92, 1.0);
varying vec3 world_place;
varying vec3 world_normal;
varying vec3 local;
varying vec4 traits;

void vertex() {
	traits = INSTANCE_CUSTOM;
	float angle = (traits.y - 0.5) * sky_clock * 0.16 + traits.z * TAU;
	mat2 turn = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
	VERTEX.xz = turn * VERTEX.xz;
	NORMAL.xz = turn * NORMAL.xz;
	local = VERTEX;
	world_place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 away = world_place - star;
	float span = length(away) / reach;
	vec3 to_star = -normalize(away);
	// Broken faces, from the facets of the low-detail mesh.
	vec3 facet = normalize(cross(dFdy(world_place), dFdx(world_place)));
	vec3 n = normalize(mix(normalize(world_normal), facet, 0.65));
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_place);
	float grain = texture(stone, local.xy * 0.6 + local.z * 0.4 + traits.z).g;
	vec3 tone = mix(vec3(0.17, 0.27, 0.36), vec3(0.62, 0.84, 0.90), traits.x) * (0.45 + grain * 1.5);
	float fall = 0.24 / (span * span + 0.10);
	float glow = pulsar_afterglow(-to_star);
	float lit = max(dot(n, to_star), 0.0);
	float through = pow(max(dot(-view, to_star), 0.0), 3.0) * traits.w;
	float glint = pow(max(dot(reflect(-view, n), to_star), 0.0), 26.0);
	float rim = pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 3.0);
	vec3 light = vec3(0.60, 0.82, 1.0) * lit * fall * 0.75 + vec3(0.012, 0.024, 0.040);
	light += ice.rgb * glow * (0.35 + 1.1 * lit) * (0.55 + fall);
	ALBEDO = tone * light + ice.rgb * (through * 0.34 + rim * 0.16) * (0.25 + 1.4 * glow) * min(fall, 1.5)
		+ vec3(0.85, 1.0, 1.0) * glint * (0.35 + 1.7 * glow) * min(fall, 2.0);
}
