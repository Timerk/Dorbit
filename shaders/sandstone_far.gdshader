shader_type spatial;
// The bounce term in sandstone.gdshaderinc stands in for sky light.
render_mode ambient_light_disabled;

// Instanced rubble and distant rock. Hard facets do the work far off. Up close
// one more sample of the scan breaks their planes into beds and chips.
#include "res://shaders/sandstone.gdshaderinc"

// Range, in sizes of the piece, where it has shrunk to a few pixels.
uniform float vanish = 400.0;

// Metres over which the relief sample gives way to the plain facets.
uniform vec2 relief_range = vec2(320.0, 760.0);
// How strongly the coloured beds show. Far boulders turn to wood grain at 1.
uniform float bedding = 1.0;

varying flat float shade;

void vertex() {
	PLACE
	shade = COLOR.r;
	float size = length(MODEL_MATRIX[0].xyz);
	float room = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	// Loose stone clears the hull and never smears across the lens. Pieces
	// smaller than a pixel would only shimmer.
	float show = smoothstep(18.0 + size, 34.0 + size * 1.5, room);
	show *= 1.0 - smoothstep(vanish * 0.82, vanish, room / max(size, 0.01));
	VERTEX *= show;
}

void fragment() {
	vec3 w = abs(normalize(grain_facing));
	vec3 p = grain_point / (grain_size * 0.62);
	vec2 uv = w.x > max(w.y, w.z) ? vec2(p.z, -p.y) : (w.y > w.z ? p.xz : vec2(p.x, -p.y));
	vec3 grain = texture(stone, uv).rgb;
	float range_m = distance(world_point, CAMERA_POSITION_WORLD);
	float relief = close_grain ? 1.0 - smoothstep(relief_range.x, relief_range.y, range_m) : 0.0;
	float cut = 1.0;
	if (relief > 0.0) {
		vec2 fine = uv * 2.6 + shade;
		vec2 slope = (texture(stone_normal, fine).rg * 2.0 - 1.0) * relief;
		cut = mix(1.0, 0.35 + texture(stone, fine).g * 2.6, relief * 0.75);
		vec3 lean = w.x > max(w.y, w.z) ? vec3(0.0, slope.y, slope.x) : (w.y > w.z ? vec3(slope.x, 0.0, -slope.y) : vec3(slope, 0.0));
		mat3 axes = mat3(MODEL_MATRIX);
		lean = normalize(axes[0]) * lean.x + normalize(axes[1]) * lean.y + normalize(axes[2]) * lean.z;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * lean * 1.25);
	}
	vec3 paint = mix(vec3(0.190, 0.112, 0.066), beds(grain_point), bedding) * (0.14 + mottle(grain) * 2.7) * (0.62 + 0.66 * shade) * cut;
	ALBEDO = encoded(paint);
	ROUGHNESS = 0.90;
	SPECULAR = 0.35;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	EMISSION = encoded((paint + 0.008) * bounce(mat3(INV_VIEW_MATRIX) * NORMAL, view, 0.8));
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
