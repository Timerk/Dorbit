shader_type spatial;
render_mode skip_vertex_transform;

// Worked machinery at the Kepler hub and the M2 survey sites. Instanced boxes
// and tapered cylinders carry plates of the structure kit, laid out in metres,
// with chipped lips, soot and quarry dust. COLOR.a tags lamps and alien shell.
#include "res://assets/sector/surfaces/surface_kit.gdshaderinc"

uniform float fault = 0.0;
uniform vec3 dust_color : source_color = vec3(0.47, 0.33, 0.21);

const float NEAR_RANGE = 1550.0;
varying vec3 arc;
varying vec2 face;
varying vec2 half_span;
varying flat vec2 shift;
varying flat float phase;
varying flat float power;
varying vec3 world_up;

void vertex() {
	mat3 axes = mat3(MODELVIEW_MATRIX);
	vec3 scale_sq = vec3(dot(axes[0], axes[0]), dot(axes[1], axes[1]), dot(axes[2], axes[2]));
	vec3 size = sqrt(scale_sq);
	vec3 p = VERTEX * size;
	phase = dot(MODEL_MATRIX[3].xyz, vec3(0.018, 0.023, 0.011));
	// Box corners lie outside the unit cylinder. Only the curved walls need
	// angular coordinates, weighted by radius so a taper keeps straight seams.
	if (dot(VERTEX.xz, VERTEX.xz) < 0.26 && abs(NORMAL.y) < 0.99) {
		float slope = NORMAL.y / length(NORMAL.xz);
		float diameter = 0.5 * (size.x + size.z);
		float perimeter = PI * diameter * (1.0 - slope);
		float slant = length(vec2(size.y, diameter * slope));
		face = vec2(0.0, VERTEX.y * slant);
		half_span = vec2(perimeter * 0.5, slant * 0.5);
		arc = vec3(UV.x * perimeter, 0.0, 1.0) * length(VERTEX.xz);
	} else {
		vec3 up = cross(NORMAL, TANGENT);
		face = vec2(dot(p, TANGENT), dot(p, up));
		half_span = 0.5 * vec2(dot(size, abs(TANGENT)), dot(size, abs(up)));
		arc = vec3(face.x, 0.0, 1.0);
	}
	// Every part takes its own cut of the plate layout.
	shift = floor(vec2(fract(phase * 7.31), fract(phase * 3.17)) * 40.0) * 3.1;
	NORMAL = normalize(axes * (NORMAL / scale_sq));
	TANGENT = normalize(axes * TANGENT);
	BINORMAL = cross(NORMAL, TANGENT);
	world_up = VIEW_MATRIX[1].xyz;
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	power = 0.0;
	if (COLOR.a < 0.9) {
		float beat = 0.86 + 0.14 * sin(phase + TIME * 2.4);
		float outage = smoothstep(-0.2, 0.3, sin(TIME * 4.0 + phase) + sin(TIME * 8.3));
		power = beat * mix(1.0, 0.07 + outage, fault);
	}
}

void fragment() {
	vec2 p = vec2(arc.x / arc.z, face.y);
	float footprint = max(length(dFdx(p)), length(dFdy(p)));
	float range = 1.0 - smoothstep(850.0, NEAR_RANGE, -VERTEX.z);
	vec2 edge = max(half_span - abs(face), vec2(0.0));
	float span = min(half_span.x, half_span.y);
	float border = min(edge.x, edge.y);
	float width = clamp(span * 0.10, 0.04, 0.55);
	float seen = range * (1.0 - smoothstep(width, width * 4.0, footprint));
	float trim = (1.0 - smoothstep(0.0, width, border)) * seen;
	vec2 slope = sign(face) * (1.0 - smoothstep(vec2(0.0), vec2(width), edge)) * seen * 0.9;
	vec3 tint = COLOR.rgb;
	vec3 lit = vec3(0.0);
	float metal = 0.0;
	float rough = 0.6;
	if (COLOR.a < 0.9) {
		// Lamp cells in a smoked surround. Fade the ribs before they alias.
		float along = half_span.y > half_span.x ? p.y : p.x;
		float rib = smoothstep(0.31, 0.48, abs(fract(along * 0.62) - 0.5)) * (1.0 - smoothstep(0.12, 0.5, footprint));
		float lens = smoothstep(0.06, 0.58, border / max(0.02, span));
		float core = mix(0.74, 0.12 + lens, range) * (1.0 - rib * 0.42);
		lit = mix(tint, vec3(1.0), lens * 0.10) * core * power * 1.2;
		tint *= 0.08;
		rough = 0.25;
	} else if (COLOR.a < 0.98) {
		// Alien shell: overlapping scales in dark lacquer. Teal light escapes
		// where they lap, and the glaze throws a cold rim.
		vec2 scale = vec2(p.x / 5.2, p.y / 7.4) + shift;
		scale.x += 0.5 * mod(floor(scale.y), 2.0);
		vec2 cell = fract(scale) - 0.5;
		float lap = cell.y + 0.5 - 1.35 * cell.x * cell.x;
		float plate_seen = range * (1.0 - smoothstep(0.35, 1.9, footprint));
		float gap = (1.0 - smoothstep(0.0, 0.075, abs(lap - 0.10))) * plate_seen;
		vec4 stain = texture(kit_weather, p / vec2(17.0, 29.0) + shift);
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		float tone = 0.62 + 0.5 * kit_hash(floor(scale) + 3.7) * plate_seen + 0.5 * (stain.r - 0.5);
		tint = mix(tint, vec3(0.022, 0.115, 0.125), 0.55) * tone * (1.0 - 0.8 * gap);
		lit = vec3(0.02, 0.34, 0.36) * (rim * 0.34 + gap * (0.10 + 0.30 * stain.g));
		slope += vec2(cell.x * 0.55, (0.5 - fract(scale.y)) * 0.42) * plate_seen;
		metal = 0.35;
		rough = 0.24 + 0.36 * stain.b;
	} else {
		float bright = max(tint.r, max(tint.g, tint.b));
		float chroma = (bright - min(tint.r, min(tint.g, tint.b))) / max(bright, 0.001);
		bool pale = bright > 0.5 && chroma < 0.4;
		bool painted = chroma > 0.62;
		int finish = pale ? KIT_CERAMIC : (painted || bright < 0.12 ? KIT_PAINT : KIT_ALLOY);
		int atlas = pale || painted ? KIT_ARMOUR : KIT_HULL;
		// Small fittings show one plate, not a slice of a large one.
		vec2 pitch = min(vec2(6.4, 5.2), max(half_span * 2.0, vec2(1.6)));
		KitSurface s = kit_plate(p + shift * pitch, pitch, 0.34, atlas, finish, tint * (painted ? 0.70 : 0.85),
			footprint, p + shift * 5.0, abs(dot(NORMAL, world_up)) < 0.8);
		tint = s.albedo;
		metal = s.metal;
		rough = s.rough;
		slope += s.slope * range;
		// Bare metal along the lip, then a band of trapped soot.
		float chips = smoothstep(0.34, 0.66, texture(kit_weather, (p + shift) / 7.0).b);
		tint = mix(tint, vec3(0.31, 0.29, 0.27), trim * (0.25 + 0.55 * chips));
		metal = mix(metal, 0.8, trim * chips * 0.7);
		tint *= 1.0 - (1.0 - smoothstep(width, 3.5 * width, border)) * (1.0 - trim) * seen * 0.38;
	}
	NORMAL = normalize(NORMAL + TANGENT * slope.x + BINORMAL * slope.y);
	if (COLOR.a >= 0.98) {
		// Quarry dust lies on whatever faces up, thickest against the edges.
		float lie = smoothstep(0.35, 0.92, dot(NORMAL, world_up));
		lie *= 0.35 + 0.65 * texture(kit_weather, (p + shift) / vec2(13.0, 19.0)).r;
		tint = mix(tint, dust_color * 0.55, lie * 0.72);
		metal *= 1.0 - lie * 0.8;
		rough = mix(rough, 0.92, lie * 0.8);
	}
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(tint, vec3(0.0))) : tint;
	METALLIC = metal;
	ROUGHNESS = clamp(rough, 0.18, 0.95);
	EMISSION = OUTPUT_IS_SRGB ? sqrt(max(lit, vec3(0.0))) * 0.9 : lit;
}
