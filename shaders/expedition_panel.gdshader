shader_type spatial;
render_mode skip_vertex_transform;

uniform sampler2D weather : repeat_enable, filter_linear_mipmap_anisotropic;
// Read the red channels as masks so both renderers get the same finish.
uniform sampler2D panels : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D plating : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float fault = 0.0;

const float HULL_RANGE = 1550.0;
// Eight metres for four courses of inset plates, 48 m for the broad finish.
const vec2 REPEATS = vec2(1.0 / 8.0, 1.0 / 48.0);
varying vec3 columns;
varying vec2 rows;
varying vec2 face;
varying vec2 half_span;
varying float power;
varying float patina;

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
	patina = fract(sin(phase) * 723.91);
	power = 0.0;
	if (COLOR.a < 0.9) {
		float beat = 0.86 + 0.14 * sin(phase + TIME * 2.4);
		float outage = smoothstep(-0.2, 0.3, sin(TIME * 4.0 + phase) + sin(TIME * 8.3));
		power = beat * mix(1.0, 0.07 + outage, fault) * (OUTPUT_IS_SRGB ? 0.86 : 1.23);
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
	// Keep broad, staggered armour courses readable after small fasteners
	// disappear. The footprint controls seam contrast on oblique surfaces.
	float range = 1.0 - smoothstep(850.0, HULL_RANGE, -VERTEX.z);
	float footprint = max(length(dx), length(dy));
	float detail = (1.0 - smoothstep(0.018, 0.06, footprint)) *
		(1.0 - smoothstep(240.0, 410.0, -VERTEX.z));
	vec2 edge = max(half_span - abs(face), vec2(0.0));
	float span = min(half_span.x, half_span.y);
	float border = min(edge.x, edge.y);
	float width = clamp(span * 0.12, 0.045, 1.05);
	float trim = 1.0 - smoothstep(0.0, width, border);
	vec2 slope = sign(face) * (1.0 - smoothstep(vec2(0.0), vec2(width), edge));
	float bevel = range * (1.0 - smoothstep(width, width * 4.0, footprint * 8.0));
	vec2 bump = slope * bevel * 0.94;
	float finish = 0.57 + patina * 0.20;
	float rough = 0.53;
	vec3 tint = COLOR.rgb;
	vec3 lit = vec3(0.0);
	if (COLOR.a < 0.9) {
		// Inset optical cells in a smoked surround. Fade ribs before they alias.
		float along = half_span.y > half_span.x ? plate_uv.y : plate_uv.x;
		float rib = smoothstep(0.31, 0.48, abs(fract(along * 5.0) - 0.5));
		float lens = smoothstep(0.06, 0.58, border / max(0.02, span));
		float core = mix(0.74, 0.12 + lens, range);
		core *= 1.0 - rib * 0.42 * detail;
		lit = mix(tint, vec3(1.0), lens * 0.12) * core * power;
		finish = 0.08;
		rough = 0.25;
	} else if (range > 0.0) {
		float grain = textureGrad(panels, hull_uv, hx, hy).r - 0.69;
		float wear = textureGrad(weather, hull_uv.yx, hx.yx, hy.yx).r - 0.61;
		finish = clamp(finish + (grain * 1.6 + wear * 0.91) * range, 0.18, 1.16);
		rough -= (wear + grain) * range * 0.53;
		if (COLOR.a < 0.98) {
			// Resonator enamel has flowing interference bands under glass.
			float angle = u.x * TAU + 1.4 * sin(rows.x * 3.1);
			float trace = pow(0.5 + 0.5 * cos(angle), 9.0) * range;
			float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
			lit = vec3(0.024, 0.38, 0.51) * (rim * 0.45 + trace * 0.16);
			rough = 0.28;
			bump.x += sin(angle) * detail * 0.24;
		} else {
			vec2 course = hull_uv * vec2(3.0, 6.0);
			course.x += 0.5 * mod(floor(course.y), 2.0);
			vec2 cell = abs(fract(course) - 0.5);
			float seam = max(cell.x, cell.y);
			float mask = (1.0 - smoothstep(0.045, 0.24, footprint)) * range;
			finish *= 1.0 - smoothstep(0.454, 0.50, seam) * mask * 0.72;
			if (detail > 0.0) {
				float paint = textureGrad(plating, plate_uv, dx, dy).r - 0.48;
				bump += (textureGrad(relief, plate_uv, dx, dy).rg * 2.0 - 1.0) * detail;
				finish *= 1.0 + paint * 1.65 * detail;
				rough -= paint * 0.75 * detail;
			}
		}
		// Grime gathers just inside the exposed metal lip.
		float reveal = trim * bevel;
		tint = mix(tint, vec3(0.48, 0.54, 0.61), reveal * 0.54);
		finish *= 1.0 - (1.0 - smoothstep(width, 2.8 * width, border)) * (1.0 - trim) * bevel * 0.48;
		rough -= reveal * 0.25;
	}
	NORMAL = normalize(NORMAL + TANGENT * bump.x + BINORMAL * bump.y);
	ALBEDO = tint * (OUTPUT_IS_SRGB ? sqrt(max(0.0, finish)) : finish);
	METALLIC = 0.48;
	ROUGHNESS = clamp(rough, 0.24, 0.86);
	EMISSION = lit;
}
