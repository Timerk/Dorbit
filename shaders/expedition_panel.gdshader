shader_type spatial;
render_mode skip_vertex_transform;

// Read the red channels as masks so both renderers get the same finish.
uniform sampler2D panels : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D plating : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float fault = 0.0;

const float HULL_RANGE = 740.0;
// Eight metres for four courses of inset plates, 48 m for the broad finish.
const vec2 REPEATS = vec2(1.0 / 8.0, 1.0 / 48.0);
varying vec3 columns;
varying vec2 rows;
varying vec2 face;
varying vec2 half_span;
varying float power;

void vertex() {
	mat3 axes = mat3(MODELVIEW_MATRIX);
	vec3 scale_sq = vec3(dot(axes[0], axes[0]), dot(axes[1], axes[1]), dot(axes[2], axes[2]));
	float phase = dot(MODEL_MATRIX[3].xyz, vec3(0.018, 0.023, 0.011));
	// Skip mapping when the entire instance lies beyond the finish fade.
	float radius = 0.5 * sqrt(dot(scale_sq, vec3(1.0)));
	if (-MODELVIEW_MATRIX[3].z - radius > HULL_RANGE) {
		columns = vec3(0.0, 0.0, 1.0);
		rows = vec2(0.0);
		face = vec2(0.0);
		half_span = vec2(0.0);
	} else {
		vec3 size = sqrt(scale_sq);
		vec3 p = VERTEX * size;
		vec2 offset = fract(phase * vec2(0.31, 0.17));
		// Box corners lie outside the unit cylinder. Only the curved walls
		// need angular UVs. Round both repeat counts to close the wrap.
		if (dot(VERTEX.xz, VERTEX.xz) < 0.26 && abs(NORMAL.y) < 0.99) {
			float slope = NORMAL.y / length(NORMAL.xz);
			float diameter = 0.5 * (size.x + size.z);
			float perimeter = PI * diameter * (1.0 - slope);
			float slant = length(vec2(size.y, diameter * slope));
			face = vec2(0.0, VERTEX.y * slant);
			half_span = vec2(perimeter * 0.5, slant * 0.5);
			// Weight U by the local radius so a straight seam stays straight
			// across both triangles of a tapered side.
			vec2 wraps = max(vec2(1.0), round(perimeter * REPEATS));
			columns = vec3(UV.x * wraps + offset, 1.0) * length(VERTEX.xz);
		} else {
			vec3 up = cross(NORMAL, TANGENT);
			face = vec2(dot(p, TANGENT), dot(p, up));
			half_span = 0.5 * vec2(dot(size, abs(TANGENT)), dot(size, abs(up)));
			columns = vec3(face.x * REPEATS + offset, 1.0);
		}
		rows = -face.y * REPEATS + fract(phase * vec2(0.73, 0.19));
	}
	// Orthogonal, non-uniform instance axes. Transform normals by the inverse
	// transpose and reconstruct the bitangent after stretching the profile.
	NORMAL = normalize(axes * (NORMAL / scale_sq));
	TANGENT = normalize(axes * TANGENT);
	BINORMAL = cross(NORMAL, TANGENT);
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	}
	power = 0.0;
	if (COLOR.a < 0.9) {
		float beat = 0.86 + 0.14 * sin(phase + TIME * 2.4);
		float outage = smoothstep(-0.2, 0.3, sin(TIME * 4.0 + phase) + sin(TIME * 8.3));
		power = beat * mix(1.0, 0.07 + outage, fault) * (OUTPUT_IS_SRGB ? 1.05 : 1.38);
	}
}

void fragment() {
	vec2 u = columns.xy / columns.z;
	vec2 plate_uv = vec2(u.x, rows.x);
	vec2 dx = dFdx(plate_uv);
	vec2 dy = dFdy(plate_uv);
	vec2 hull_uv = vec2(u.y, rows.y);
	vec2 hx = dFdx(hull_uv);
	vec2 hy = dFdy(hull_uv);
	float grain = 0.0;
	if (-VERTEX.z < HULL_RANGE) {
		grain = textureGrad(panels, hull_uv, hx, hy).r - 0.7;
		grain *= 1.0 - smoothstep(380.0, HULL_RANGE, -VERTEX.z);
	}
	float finish = 0.78 + grain * 1.1;
	float rough = 0.55 - grain * 0.55;
	float light = power;
	// Fade the fasteners, seams and bevels together before the courses
	// shrink to a few pixels.
	float footprint = max(dot(dx, dx), dot(dy, dy));
	float detail = 1.0 - smoothstep(0.0002, 0.0025, footprint);
	detail *= 1.0 - smoothstep(220.0, 380.0, -VERTEX.z);
	if (detail > 0.0) {
		vec2 edge = half_span - abs(face);
		vec2 bevel = 1.0 - smoothstep(vec2(0.0), vec2(0.16), edge);
		vec2 bump = sign(face) * bevel * 0.68;
		if (COLOR.a < 0.9) {
			float border = min(edge.x, edge.y);
			float lens = 0.28 + 0.82 * smoothstep(0.0, 0.32, border);
			// Small ribs run across the strip and disappear below six pixels.
			float along = half_span.y > half_span.x ? plate_uv.y : plate_uv.x;
			float rib = smoothstep(0.35, 0.5, abs(fract(along * 8.0) - 0.5));
			lens -= rib * 0.14 * (1.0 - smoothstep(0.00008, 0.0004, footprint));
			light *= mix(1.0, lens, detail);
		} else {
			float paint = textureGrad(plating, plate_uv, dx, dy).r - 0.48;
			bump += (textureGrad(relief, plate_uv, dx, dy).rg * 2.0 - 1.0) * 0.8;
			finish *= 1.0 + paint * 1.4 * detail;
			rough -= paint * 0.75 * detail;
		}
		NORMAL = normalize(NORMAL + (TANGENT * bump.x + BINORMAL * bump.y) * detail);
	}
	float base = COLOR.a < 0.9 ? 0.11 : finish;
	ALBEDO = COLOR.rgb * (OUTPUT_IS_SRGB ? sqrt(base) : base);
	METALLIC = 0.36;
	ROUGHNESS = clamp(rough, 0.36, 0.85);
	EMISSION = COLOR.rgb * light;
}
