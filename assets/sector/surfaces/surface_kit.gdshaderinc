// Dorbit structure surfaces. See README.md in this folder.
//
// Large joints come from a procedural layout in metres. Each cell of that
// layout shows one complete plate from a 4 x 4 atlas, so nothing repeats on a
// grid and every texture edge falls inside a joint.

uniform sampler2DArray kit_normals : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray kit_masks : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D kit_weather : filter_linear_mipmap_anisotropic, repeat_enable;

const int KIT_ARMOUR = 0; // Calm ceramic slabs, some with hatches or services.
const int KIT_HULL = 1;   // Working structure: louvres, covers and stiffeners.
const int KIT_DECK = 2;   // Floor plates, tread, gratings and tie-downs.

const int KIT_CERAMIC = 0;
const int KIT_PAINT = 1;
const int KIT_ALLOY = 2;
const int KIT_WORN_DECK = 3;

struct KitSurface {
	vec3 albedo;
	float metal;
	float rough;
	vec2 slope;    // Add slope.x * u + slope.y * v to the surface normal.
	float cavity;  // 1 open, 0 deep in a joint. Scale ambient and spill by it.
	float bare;    // Exposed metal.
	vec2 plate;    // Stable random pair for the plate under this pixel.
};

float kit_hash(vec2 p) {
	vec3 a = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

// Orthonormal axes on a flat face. The second points up the face, or along
// +Z on floors and ceilings. Compute both in vertex() and pass them as flat.
vec3 kit_across(vec3 face) {
	return abs(face.y) > 0.92 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(face.z, 0.0, -face.x));
}

vec3 kit_up(vec3 face) {
	return abs(face.y) > 0.92 ? vec3(0.0, 0.0, 1.0) : cross(face, kit_across(face));
}

// Irregular spans on a line: index, start and length in cells.
vec3 kit_span(float x, float salt, float jitter) {
	float i = floor(x);
	float a = i + jitter * (kit_hash(vec2(i, salt)) - 0.5);
	float b = i + 1.0 + jitter * (kit_hash(vec2(i + 1.0, salt)) - 0.5);
	if (x < a) {
		b = a;
		i -= 1.0;
		a = i + jitter * (kit_hash(vec2(i, salt)) - 0.5);
	} else if (x > b) {
		a = b;
		i += 1.0;
		b = i + 1.0 + jitter * (kit_hash(vec2(i + 1.0, salt)) - 0.5);
	}
	return vec3(i, a, b - a);
}

// p, pitch and footprint in metres. seams is the metric position for
// weathering; it differs from p when a face warps the layout.
KitSurface kit_plate(vec2 p, vec2 pitch, float jitter, int atlas, int finish,
		vec3 tint, float footprint, vec2 seams, bool standing) {
	// Rows line up around a structure like storeys. Columns hold for three
	// rows, which keeps long vertical joints and avoids a masonry bond.
	vec3 row = kit_span(p.y / pitch.y, 3.7, jitter);
	vec3 column = kit_span(p.x / pitch.x, floor(row.x / 3.0) * 17.0 + 5.1, jitter);
	vec2 at = vec2(p.x / pitch.x - column.y, p.y / pitch.y - row.y) / vec2(column.z, row.z);
	vec2 size = pitch * vec2(column.z, row.z);
	vec2 edge = min(at, 1.0 - at) * size;
	float below = (1.0 - at.y) * size.y;
	vec2 id = vec2(column.x, row.x);
	float cut = kit_hash(id + 0.37);
	float ratio = mix(0.32, 0.68, floor(3.0 * kit_hash(id + 4.21)) * 0.5);
	bool floor_plate = atlas == KIT_DECK;
	if (atlas == KIT_HULL && kit_hash(id + 8.83) < 0.5) {
		atlas = KIT_ARMOUR; // Rest areas between the busy service bays.
	}
	if (cut > (floor_plate ? 0.72 : 0.30)) {
		bool tall = cut < 0.56 || floor_plate;
		float c = tall ? at.x : at.y;
		bool far = c > ratio;
		c = far ? (c - ratio) / (1.0 - ratio) : c / ratio;
		float share = far ? 1.0 - ratio : ratio;
		id += (far ? 91.7 : 43.1) * vec2(1.0, 0.61);
		if (tall) {
			at.x = c;
			size.x *= share;
		} else {
			at.y = c;
			size.y *= share;
		}
		if (cut > 0.82 && far && !floor_plate) {
			// The larger half splits again across the other axis.
			c = tall ? at.y : at.x;
			far = c > 0.5;
			c = fract(c * 2.0);
			id += far ? 7.3 : 2.9;
			if (tall) {
				at.y = c;
				size.y *= 0.5;
			} else {
				at.x = c;
				size.x *= 0.5;
			}
		}
	}
	vec2 random = vec2(kit_hash(id + 11.3), kit_hash(id.yx + 27.9));
	float turn = random.y > 0.5 ? -1.0 : 1.0;
	// Favour the calm half of the armour atlas.
	float pick = atlas == KIT_ARMOUR ? pow(random.x, 1.45) : random.x;
	float index = min(floor(pick * 16.0), 15.0);
	if (floor_plate && index == 10.0 && random.y > 0.3) {
		index = 0.0; // Keep most drains out of the traffic lanes.
	}
	vec2 sheet = vec2(mod(index, 4.0), floor(index * 0.25));
	vec2 uv = vec2(turn > 0.0 ? at.x : 1.0 - at.x, 1.0 - at.y);
	uv = (sheet + clamp(uv, 0.001, 0.999)) * 0.25;
	// Continuous derivatives, so joints do not select a blurred mip.
	vec2 scale = vec2(turn, -1.0) * 0.25 / size;
	vec2 dx = dFdx(p) * scale;
	vec2 dy = dFdy(p) * scale;
	vec4 mask = textureGrad(kit_masks, vec3(uv, float(atlas)), dx, dy);
	vec4 packed = textureGrad(kit_normals, vec3(uv, float(atlas)), dx, dy);
	vec2 slope = (packed.ag * 2.0 - 1.0) * vec2(turn, 1.0);
	slope /= sqrt(max(1.0 - dot(slope, slope), 0.2));

	// Structural expansion joint around the parent cell. Integrate its width
	// over the pixel instead of letting it alias.
	float gap = min(edge.x, edge.y);
	float soft = max(footprint, 0.012);
	float width = floor_plate ? 0.02 : 0.05;
	float joint = clamp((width + soft * 0.5 - gap) / soft, 0.0, 1.0) * min(1.0, 2.0 * width / soft);
	float shoulder = (1.0 - smoothstep(width, width + 0.10 + soft, gap)) * min(1.0, 0.15 / soft);

	vec4 broad = texture(kit_weather, seams / 41.0 + 0.23);
	vec4 near = texture(kit_weather, seams / vec2(9.0, 13.0));
	float cloud = broad.r * 0.6 + near.r * 0.4;
	float run = near.g * 0.55 + texture(kit_weather, seams / vec2(31.0, 47.0)).g * 0.45;
	float dirt = mask.b * 0.85;
	if (standing) {
		// Run-off starts under each joint and thins down the plate.
		float fall = exp(-below / (0.22 * pitch.y));
		dirt += smoothstep(0.36, 0.78, run) * (0.34 + 0.75 * fall) + 0.18 * fall;
	} else {
		dirt += smoothstep(0.52, 0.80, cloud) * 0.5;
	}
	dirt += 0.24 * smoothstep(0.40, 0.85, cloud) + 0.24 * shoulder;
	float bare = clamp(mask.a * 0.85 + 0.30 * shoulder * smoothstep(0.55, 0.75, near.b), 0.0, 1.0);
	float grain = near.b - 0.5;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	float close = 1.0 - smoothstep(0.006, 0.03, footprint);
	if (close > 0.0) {
		vec4 fine = texture(kit_weather, seams / vec2(2.3, 2.7));
		grain += (fine.b - 0.5) * close * 0.8;
		slope += (fine.rg - 0.5) * close * 0.05;
	}
#endif
	float tone = (mask.g - 0.5) + 0.5 * (random.x - 0.5) * 0.36;

	KitSurface s;
	s.plate = random;
	s.slope = slope * 1.15;
	s.cavity = mask.r * (1.0 - 0.85 * joint);
	vec3 steel = vec3(0.30, 0.32, 0.34);
	if (finish == KIT_CERAMIC) {
		dirt = min(dirt, 1.0);
		s.albedo = tint * 0.84 * (1.0 + tone * 0.9) * mix(vec3(1.0), vec3(1.03, 0.98, 0.90), random.y);
		// Dust settles warm; soot in the joints is nearly neutral.
		s.albedo *= mix(vec3(1.0), vec3(0.47, 0.41, 0.35), dirt * 0.82);
		s.metal = 0.0;
		s.rough = 0.56 + 0.16 * dirt + 0.13 * grain - 0.10 * tone;
		bare *= 0.75;
	} else if (finish == KIT_PAINT) {
		dirt = min(dirt, 1.0);
		s.albedo = tint * (1.0 + tone * 1.1);
		s.albedo = mix(s.albedo, vec3(0.040, 0.040, 0.043), dirt * 0.34);
		s.metal = 0.0;
		s.rough = 0.33 + 0.30 * dirt + 0.20 * grain + 0.12 * tone;
	} else if (finish == KIT_ALLOY) {
		dirt = min(dirt, 1.0);
		s.albedo = mix(tint, sqrt(tint), 0.35) * (1.0 + tone * 0.8);
		s.albedo *= 1.0 - 0.55 * dirt;
		s.metal = 0.88 - 0.45 * dirt;
		s.rough = 0.34 + 0.27 * dirt + 0.26 * grain + 0.18 * tone;
	} else {
		dirt = min(dirt, 1.0);
		// Oil and condensation leave broad polished islands in a dull skin.
		float wet = smoothstep(0.30, 0.74, broad.r * 0.40 + near.r * 0.35 + 0.25 * random.x);
		s.albedo = tint * (0.92 + tone * 1.1) * (1.0 - 0.30 * wet);
		s.albedo = mix(s.albedo, vec3(0.075, 0.070, 0.066), dirt * 0.32 * (1.0 - wet));
		s.metal = 0.55;
		s.rough = mix(0.42, 0.17, wet) + 0.12 * dirt * (1.0 - wet) + 0.16 * grain + 0.10 * tone;
		s.slope *= mix(1.0, 0.65, wet);
		steel = vec3(0.21, 0.225, 0.24);
		bare *= 0.75;
	}
	// Primer and heat-stained metal show through dark paint, not chrome.
	steel = min(steel, tint * 3.0 + 0.035);
	s.albedo = mix(s.albedo, steel, bare * 0.8);
	s.metal = mix(s.metal, 0.85, bare);
	s.rough = mix(s.rough, 0.34, bare * 0.8);
	s.albedo *= mix(0.16, 1.0, s.cavity);
	s.rough = mix(0.8, s.rough, s.cavity);
	// Relief lost to minification returns as a wider highlight.
	s.rough = clamp(s.rough + 0.10 * smoothstep(0.02, 0.25, footprint), 0.10, 0.92);
	s.bare = bare;
	return s;
}
