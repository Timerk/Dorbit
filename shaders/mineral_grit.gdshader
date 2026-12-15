shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float span;
uniform vec3 sun_direction;
uniform vec4 mineral : source_color;
uniform vec3 station_position;
uniform float station_radius;

varying float opacity;
varying vec3 local_sun;

void vertex() {
	// All instances share the sector origin. Wrap in local metres before
	// projection so even the outer maps retain sub-pixel camera motion.
	vec3 camera = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	vec3 delta = mod(INSTANCE_CUSTOM.xyz * span - camera + 0.5 * span, vec3(span)) - 0.5 * span;
	vec3 center = mat3(VIEW_MATRIX) * delta;
	float range_m = length(delta);
	float size = length(MODEL_MATRIX[0].xyz);
	float angle = INSTANCE_CUSTOM.w * 6.2831853;
	vec2 axis = vec2(cos(angle), sin(angle));
	mat2 spin = mat2(axis, vec2(-axis.y, axis.x));
	vec2 aspect = vec2(1.0, mix(0.54, 0.94, INSTANCE_CUSTOM.y));
	center.xy += spin * (VERTEX.xy * aspect * size);
	POSITION = PROJECTION_MATRIX * vec4(center, 1.0);
	vec3 sun = mat3(VIEW_MATRIX) * sun_direction;
	local_sun = vec3(sun.xy * spin, sun.z);

	// Dissolve well before a close pass or a wrap. Thin the smallest chips
	// before they turn into sparkling single pixels during a turn.
	opacity = smoothstep(25.0, 62.0, range_m) * (1.0 - smoothstep(112.0, 0.49 * span, range_m));
	float pixels = size * aspect.y * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / max(1.0, -2.0 * center.z);
	opacity *= smoothstep(1.5, 4.5, pixels);
	if (station_radius > 0.0) {
		float clearance = distance(camera, station_position) - station_radius;
		opacity *= smoothstep(20.0, 85.0, clearance);
	}
	if (opacity <= 0.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, -2.0);
	// Chipped silhouette, a dark broken face and a broad sunlit bevel.
	float edge = max(abs(p.x + 0.19 * p.y), abs(p.y - 0.13 * p.x));
	edge = max(edge, (abs(p.x) + abs(p.y) + 0.16 * p.x) * 0.77);
	float width = max(0.08, fwidth(edge) * 0.65);
	float coverage = 1.0 - smoothstep(0.76 - width, 0.76 + width, edge);
	float bevel = smoothstep(0.24, 0.72, edge);
	vec3 face = normalize(vec3(p * (0.65 + bevel), 0.66 - bevel * 0.5));
	float light = smoothstep(-0.2, 0.85, dot(face, local_sun));
	ALBEDO = mineral.rgb * (0.12 + light * (0.68 + 0.56 * bevel));
	ALPHA = 0.72 * opacity * coverage;
}
