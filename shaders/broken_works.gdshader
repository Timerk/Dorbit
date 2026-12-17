shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, depth_prepass_alpha;

uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D plate : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 sun_direction;
uniform vec4 mineral : source_color;
uniform vec4 running_light : source_color;
uniform vec4 target;
uniform bool patrol_cut = false;

varying flat float coverage;
varying flat float finish;
varying vec3 local;
varying vec3 facet;
varying vec3 offset;
varying vec3 unit;
varying vec3 world_normal;

void vertex() {
	// All the ribs, lamps and ore in one assembly share a pivot. Let the
	// whole silhouette recede together if the pilot turns to fly through it.
	vec3 pivot = MODEL_MATRIX[3].xyz + INSTANCE_CUSTOM.xyz;
	vec3 delta = pivot - CAMERA_POSITION_WORLD;
	float range_m = length(delta);
	vec3 sight = mat3(VIEW_MATRIX) * delta;
	coverage = smoothstep(28.0, 43.0, range_m) * (1.0 - smoothstep(213.0, 319.0, range_m));
	coverage *= smoothstep(0.10, 0.185, length(sight.xy) / max(1.0, range_m));
	if (target.w > 0.0) {
		vec3 ray = target.xyz - CAMERA_POSITION_WORLD;
		vec3 closest = ray * clamp(dot(delta, ray) / max(dot(ray, ray), 0.01), 0.0, 1.0);
		coverage *= smoothstep(36.0, 53.0, length(delta - closest));
	}
	if (coverage <= 0.0) {
		VERTEX = vec3(0.0);
	}
	finish = INSTANCE_CUSTOM.w;
	unit = VERTEX;
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 scale = vec3(length(axes[0]), length(axes[1]), length(axes[2]));
	local = VERTEX * scale;
	// Instance axes are orthogonal but very differently scaled, especially
	// on stretched strata. Transform normals by the inverse transpose.
	world_normal = normalize(axes * (NORMAL / (scale * scale)));
	facet = abs(NORMAL);
	offset = axes * VERTEX - INSTANCE_CUSTOM.xyz;
}

void fragment() {
	// A translucent cut loses depth testing between its superimposed layers
	// as soon as it falls below the opaque prepass threshold. Use the same
	// coverage mask for every bucket, spoke and rock at a given pixel.
	ALPHA = coverage;
	if (patrol_cut) {
		float threshold = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (coverage <= threshold) {
			discard;
		}
		ALPHA = 1.0;
	}
	vec3 n = normalize(world_normal);
	vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
	vec2 uv = facet.z > max(facet.x, facet.y) ? local.xy : (facet.x > facet.y ? local.yz : local.xz);
	bool rock = finish < 2.5;
	vec3 grain = rock ? texture(stone, uv * 0.06).rgb : texture(plate, uv * 0.18).rgb;
	if (OUTPUT_IS_SRGB) {
		grain *= grain;
	}
	vec3 paint = mix(mineral.rgb, vec3(0.85, 0.73, 0.53), finish * 0.32);
	if (!rock) {
		paint = finish < 3.5 ? vec3(0.085, 0.122, 0.18) : vec3(0.34, 0.45, 0.58);
		if (finish > 4.5) {
			paint = finish < 5.5 ? vec3(0.93, 0.82, 0.67) : vec3(0.95, 0.32, 0.08);
		}
	}
	// The underside of the cut is dark, with cold sky bounce along
	// exposed edges. White cladding and pipes catch sharper reflections.
	float exposed = smoothstep(-5.0, 6.0, dot(offset, sun_direction));
	float direct = max(0.0, dot(n, sun_direction));
	float edge = 1.0 - clamp(dot(eye, n), 0.0, 1.0);
	float spec = pow(max(dot(reflect(-sun_direction, n), eye), 0.0), 24.0);
	vec3 key = vec3(1.0, 0.78, 0.52) * (0.075 + 1.58 * exposed);
	// Cold light from below grazes the shadow side of the cut. Only
	// silhouettes turned into that light pick up the blue edge.
	float bounce = max(0.0, dot(n, vec3(0.74, -0.62, 0.26)));
	vec3 fill = vec3(0.025, 0.042, 0.079) + vec3(0.09, 0.19, 0.37) * bounce;
	vec3 finish_color = paint * (rock ? 0.11 + grain * 1.28 : 0.19 + grain * 1.8);
	if (!rock) {
		// Inset access covers and a retaining strip on the exposed flanks.
		vec2 face = facet.z > max(facet.x, facet.y) ? unit.xy : (facet.x > facet.y ? unit.yz : unit.xz);
		vec2 box = abs(face) - vec2(0.32, 0.38);
		float border = max(box.x, box.y);
		float aa = max(fwidth(border), 0.004);
		float seam = 1.0 - smoothstep(0.012, 0.012 + aa, abs(border));
		float cover = smoothstep(-aa, aa, -border);
		finish_color *= (0.62 + 0.54 * cover) * (1.0 - 0.78 * seam);
		if (finish > 5.5) {
			float band = 1.0 - smoothstep(0.052, 0.052 + aa, abs(face.y - 0.16));
			finish_color = mix(finish_color, vec3(0.78, 0.69, 0.54), band * cover);
		}
	}
	vec3 lit = finish_color * (key * direct + fill) + key * spec * (rock ? 0.03 : 0.25);
	lit += edge * edge * edge * (vec3(0.14, 0.38, 0.68) * bounce + key * direct * 0.55);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(lit) : lit;
	if (finish > 6.5) {
		ALBEDO = running_light.rgb * 2.7;
	}
}
