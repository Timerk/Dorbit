shader_type spatial;
render_mode unshaded, shadows_disabled;

// The export carries linear paint in COLOR and a per-face finish in UV.x.
// Rock, steel and lamps share a surface so small fittings stay in one draw.
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D plate : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 sun_direction;
varying vec3 local;
varying vec3 normal_world;
varying vec3 face;

void vertex() {
	local = VERTEX;
	face = abs(NORMAL);
	normal_world = mat3(MODEL_MATRIX) * NORMAL;
}

void fragment() {
	vec3 n = normalize(normal_world);
	vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
	vec2 p = face.z > max(face.x, face.y) ? local.xy : (face.x > face.y ? local.zy : local.xz);
	bool rock = UV.x < 0.25;
	vec3 grain = rock ? texture(stone, p * 0.003).rgb : texture(plate, p * 0.009).rgb;
	if (OUTPUT_IS_SRGB) {
		grain *= grain;
	}
	float key = max(dot(n, sun_direction), 0.0);
	float rim = pow(1.0 - clamp(dot(eye, n), 0.0, 1.0), 4.0);
	float spec = pow(max(dot(reflect(-sun_direction, n), eye), 0.0), 18.0);
	vec3 sun = vec3(1.0, 0.71, 0.41);
	vec3 sky = vec3(0.10, 0.15, 0.24);
	vec3 paint = COLOR.rgb * (0.20 + grain * 2.45);
	vec3 lit = paint * (sky + sun * key * 1.8);
	lit += (sun * spec + rim * (sky + sun * key)) * (rock ? 0.1 : 0.52);
	if (rock) {
		// Warm spill from the bench haul roads, falling away down the rock face.
		float seam = sin(local.y * 0.14 + local.x * 0.025 + grain.r * 10.0);
		float shelf = smoothstep(0.61, 0.96, cos((local.y + 110.0) * 0.030 + grain.g));
		float dust = smoothstep(140.0, 500.0, local.z) * smoothstep(-1490.0, -980.0, local.y)
			* (1.0 - smoothstep(-185.0, 0.0, local.y));
		lit += paint * (vec3(0.31, 0.38, 0.5) + vec3(3.2, 1.25, 0.23) * shelf * dust);
		lit *= 0.9 + 0.19 * seam;
	} else {
		lit *= vec3(0.59, 0.52, 0.42);
	}
	if (UV.x > 0.75) {
		lit = COLOR.rgb * 3.8;
	}
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(lit) : lit;
}
