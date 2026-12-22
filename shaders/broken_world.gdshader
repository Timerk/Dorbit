shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;
#include "res://shaders/celestial_noise.gdshaderinc"
// The forge world over Korrath Bastion. The mesh stores an unbroken crust and the
// plate each vertex belongs to; this shader throws the plates off the molten core.
// See tools/build_broken_world.py for the vertex layout.

uniform sampler2D surface_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 breach = vec3(0.0, 0.0, 1.0);
uniform vec3 sun_direction = vec3(-0.49, 0.5, 0.71);
uniform vec4 sunlight : source_color = vec4(1.0, 0.86, 0.72, 1.0);
uniform vec4 melt : source_color = vec4(1.0, 0.27, 0.035, 1.0);
uniform vec4 white_heat : source_color = vec4(1.0, 0.74, 0.34, 1.0);
global uniform float sky_clock;

varying vec3 home;
varying vec3 placed;
varying vec3 home_normal;
varying float thrown;

mat3 turn_about(vec3 axis, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	vec3 t = axis * (1.0 - c);
	return mat3(
		vec3(t.x * axis.x + c, t.x * axis.y + s * axis.z, t.x * axis.z - s * axis.y),
		vec3(t.y * axis.x - s * axis.z, t.y * axis.y + c, t.y * axis.z + s * axis.x),
		vec3(t.z * axis.x + s * axis.y, t.z * axis.y - s * axis.x, t.z * axis.z + c));
}

void vertex() {
	home = VERTEX;
	home_normal = NORMAL;
	vec3 plate = normalize(COLOR.rgb * 2.0 - 1.0);
	float seed = COLOR.a;
	float angle = UV.y * PI;
	// Plates near the breach have drifted clear; the far crust is only parted
	// enough for light to leak through its seams.
	float reach = angle / 0.50;
	thrown = 0.80 * exp(-reach * reach) * (0.22 + 1.2 * seed * seed) + 0.018 * exp(-angle * 1.7);
	vec3 axis = normalize(vec3(fract(seed * 7.31), fract(seed * 13.7), fract(seed * 29.3)) - 0.5);
	float spin = fract(seed * 53.1) - 0.5;
	mat3 turned = turn_about(axis, thrown * (2.1 * spin + sky_clock * 0.016 * sign(spin)));
	vec3 pivot = plate * 0.90;
	vec3 path = normalize(plate + breach * 0.45);
	float sway = sin(sky_clock * 0.05 + seed * TAU) * 0.03 * thrown;
	placed = pivot + turned * (VERTEX - pivot) + path * (thrown + sway);
	VERTEX = placed;
	NORMAL = turned * NORMAL;
}

vec3 rock_tone(vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	return texture(stone, p.yz).rgb * w.x + texture(stone, p.zx).rgb * w.y + texture(stone, p.xy).rgb * w.z;
}

vec3 heat_color(float heat) {
	vec3 glow = mix(vec3(0.20, 0.008, 0.0), melt.rgb, smoothstep(0.05, 0.50, heat));
	glow = mix(glow, white_heat.rgb, smoothstep(0.52, 1.0, heat));
	return glow * heat * heat * 5.0;
}

void fragment() {
	float radius = length(home);
	vec3 d = home / radius;
	vec3 n = normalize(home_normal);
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float fracture = UV.x;
	float angle = UV.y * PI;

	// Outer skin, wrapped like the other planets, against broken faces.
	float skin = smoothstep(0.976, 0.988, radius) * smoothstep(0.35, 0.75, dot(n, d));
	vec2 raw = vec2(atan(d.x, d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec2 dx = dFdx(raw);
	vec2 dy = dFdy(raw);
	dx.x -= round(dx.x);
	dy.x -= round(dy.x);
	vec3 terrain = textureGrad(surface_map, raw, dx, dy).rgb;
	terrain = mix(vec3(dot(terrain, vec3(0.3, 0.55, 0.15))), terrain, 0.40) * vec3(0.92, 0.82, 0.78);
	float shelves = celestial_noise(d * 9.0);
	float grain = celestial_noise(d * 64.0);
	float grit = celestial_noise(d * 171.0);
	vec3 weathered = rock_tone(d * 7.0, d) * 0.55 + rock_tone(d * 19.0, d) * 0.45;
	terrain = mix(terrain * 0.8, weathered * vec3(0.62, 0.52, 0.48), 0.52);
	terrain *= 0.52 + 0.44 * shelves + 0.40 * (grain - 0.5) + 0.42 * (grit - 0.5);
	// Ash fell thickest downwind of the breach.
	terrain *= mix(0.42, 1.0, smoothstep(0.35, 1.25, angle + (shelves - 0.5) * 0.5));

	// Broken faces expose strata that bend with the crust and darken with depth.
	vec3 rough = rock_tone(home * 3.3, n) * 0.45 + rock_tone(home * 9.1, n) * 0.33 + rock_tone(home * 27.0, n) * 0.22;
	float fold = celestial_noise(d * 5.0) * 0.045 + celestial_noise(d * 17.0) * 0.012;
	float layers = celestial_noise(vec3((radius + fold) * 62.0, shelves * 1.4, 3.0));
	float seams = celestial_noise(vec3((radius + fold) * 170.0, 9.0, shelves * 2.0));
	vec3 cut = rough * mix(vec3(0.33, 0.25, 0.22), vec3(0.98, 0.74, 0.58), layers) * (0.52 + 0.62 * seams);
	vec3 albedo = mix(cut, terrain, skin);

	// Relief for the light, from the same noise that colours the surface.
	vec3 lean = vec3(celestial_noise(home * 58.0), celestial_noise(home * 58.0 + 31.0), celestial_noise(home * 58.0 + 67.0)) - 0.5;
	lean += (vec3(celestial_noise(home * 21.0 + 7.0), celestial_noise(home * 21.0 + 43.0), celestial_noise(home * 21.0 + 81.0)) - 0.5) * 0.8;
	vec3 relief = normalize(world_normal + lean * mix(0.85, 0.34, skin));

	float sun = max(dot(relief, sun_direction), 0.0) * smoothstep(-0.12, 0.10, dot(world_normal, sun_direction));
	vec3 light = sunlight.rgb * sun * 1.7 + vec3(0.052, 0.026, 0.024);

	// The core is a hemisphere of light as seen from a face turned towards it.
	float span = length(placed);
	vec3 to_core = -placed / span;
	float facing = dot(relief, to_core);
	float exposed = smoothstep(0.02, 0.45, thrown) + 0.35 * (1.0 - skin);
	float core = max(facing * 0.72 + 0.28, 0.0) * exposed * 0.62 / max(span * span, 0.32);
	light += melt.rgb * core * 3.4 + white_heat.rgb * core * core * 1.1;
	vec3 color = albedo * light;

	// Deep rock still glows. Plates thrown further out have had time to cool.
	float depth = clamp((0.990 - radius) / 0.21, 0.0, 1.0);
	float mottled = celestial_noise(home * 11.0) * 0.6 + celestial_noise(home * 27.0) * 0.4;
	float heat = depth * 1.22 - 0.42 + (mottled - 0.5) * 0.70 - layers * 0.24 - thrown * 0.55;
	color += heat_color(clamp(heat, 0.0, 1.0)) * (1.0 - skin);

	// Rifts run back from the broken edges and thin out over the intact side.
	float stress = exp(-max(angle - 0.42, 0.0) * 2.1);
	vec3 tangle = d * 15.0 + vec3(shelves, grain, shelves * grain) * 0.75;
	float web = celestial_cells(tangle);
	float fine = celestial_cells(tangle * 2.9 + 5.0);
	float patchy = celestial_noise(d * 6.0 + 13.0);
	float width = max(fwidth(web) * 1.1, 0.020);
	float reached = smoothstep(0.50, 0.98, patchy * 0.72 + stress * 0.52);
	float rift = (1.0 - smoothstep(0.0, width + 0.045 * reached * grit, web)) * reached;
	rift += (1.0 - smoothstep(0.0, 0.070, fine)) * 0.34 * smoothstep(0.62, 1.05, stress * 0.85 + (patchy - 0.4) * 0.6);
	float ember = exp(-web * 9.0) * reached * 0.22;
	float lip = exp(-fracture * 9.0) * stress;
	float breathing = 0.84 + 0.16 * sin(sky_clock * 0.45 + shelves * 17.0);
	color += heat_color(clamp(rift * (0.30 + 0.32 * stress) + ember + lip * 0.55 * mottled, 0.0, 0.86)) * skin * breathing;

	// Ash hangs over the limb and catches both the star and the breach.
	vec3 view = normalize(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(placed, 1.0)).xyz);
	float rim = pow(1.0 - clamp(dot(world_normal, view), 0.0, 1.0), 3.5);
	color += mix(melt.rgb, sunlight.rgb, 0.25) * rim * skin * (0.03 + 0.95 * max(dot(world_normal, sun_direction) + 0.18, 0.0) + 0.16 * stress);
	ALBEDO = color;
}
