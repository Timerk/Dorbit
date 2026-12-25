shader_type spatial;
render_mode cull_disabled;
// One section of a destroyed ship. Every section draws the ship's own mesh and keeps
// only its share of the hull: Voronoi cells around up to twelve sites, with a ragged
// boundary both sides share. HullFracture copies the live finish into the uniforms.
// Torn edges glow, cool through orange and dull red, and leave scorched paint.

uniform vec4 paint : source_color = vec4(1.0);
uniform sampler2D paint_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_strength = 1.0;
uniform sampler2D rough_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D metal_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 rough_channel = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 metal_channel = vec4(0.0, 0.0, 1.0, 0.0);
uniform vec4 ao_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform float specular = 0.5;
uniform vec4 glow : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform sampler2D glow_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float glow_energy = 0.0;
uniform bool glow_adds = false; // BaseMaterial3D's additive emission operator.
// Baked surfaces of the authored aliens; see alien_hull.gdshader for the channels.
uniform bool baked = false;
uniform sampler2D surface_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float paint_gain = 1.0;
uniform float wear = 1.0;
uniform vec4 bare_metal : source_color = vec4(0.62, 0.61, 0.59, 1.0);
uniform vec4 vein_glow : source_color = vec4(0.0, 0.0, 0.0, 1.0);
// Vertex pigment of the Orchard machines; alpha marks lenses. See orchard_machine.gdshader.
uniform bool vertex_paint = false;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);

uniform vec3 sites[12];
uniform int site_count = 1;
uniform float span = 8.0; // Hull diameter in metres; every width below follows it.
uniform float edge_gain = 1.0;

instance uniform vec4 rest_x = vec4(1.0, 0.0, 0.0, 0.0); // Mesh to hull space, by rows.
instance uniform vec4 rest_y = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 rest_z = vec4(0.0, 0.0, 1.0, 0.0);
instance uniform int cells = 4095; // Bit per site this section keeps.
instance uniform float power = 1.0; // Running lights and lit paint, dying with the reactor.
instance uniform float stress = 0.0; // Fire showing through seams that have not parted yet.
instance uniform float torn = 0.0; // Width eroded from the free edge.
instance uniform float heat = 0.0;
instance uniform float charring = 0.0;
instance uniform float burn = 0.0; // 0 to 1: the last scraps burn away.

varying vec3 hull;

float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float noise3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

vec3 incandescent(float t) {
	vec3 color = mix(vec3(0.0), vec3(0.42, 0.022, 0.003), smoothstep(0.02, 0.28, t));
	color = mix(color, vec3(1.7, 0.20, 0.014), smoothstep(0.25, 0.65, t));
	return mix(color, vec3(5.5, 2.2, 0.5), smoothstep(0.65, 1.05, t));
}

void vertex() {
	vec4 point = vec4(VERTEX, 1.0);
	hull = vec3(dot(rest_x, point), dot(rest_y, point), dot(rest_z, point));
	UV = UV * uv_scale.xy + uv_offset.xy;
}

void fragment() {
	// Metal is as thick on a dreadnought as on a fighter, so hot edges and seams
	// take up less of a big hull.
	float fine = pow(clamp(9.0 / span, 0.02, 1.0), 0.45);
	vec3 u = hull / span;
	int nearest = 0;
	float mine = 1e20;
	for (int i = 0; i < site_count; i++) {
		if (((cells >> i) & 1) == 1) {
			vec3 offset = hull - sites[i];
			float d = dot(offset, offset);
			if (d < mine) {
				mine = d;
				nearest = i;
			}
		}
	}
	// Most of the mesh belongs to other sections: drop it before the noise.
	float margin = 0.045 * span;
	for (int i = 0; i < site_count; i++) {
		if (((cells >> i) & 1) == 0) {
			vec3 offset = hull - sites[i];
			if (dot(offset, offset) - mine < -2.0 * margin * distance(sites[i], sites[nearest])) {
				discard;
			}
		}
	}
	// Plates tear in straight runs with sharp corners: two crossing sets of facets
	// of uneven length, broken by a finer grain.
	float grain = noise3(u * 74.0);
	float coarse = noise3(u * 17.0 + 3.7);
	float broad = noise3(u * 5.3 + 8.1);
	float facets = abs(fract(dot(u, vec3(5.1, 3.3, 6.7)) + broad * 1.9) - 0.5) * 0.6
		+ abs(fract(dot(u, vec3(-7.7, 11.9, 4.3)) + coarse * 1.3) - 0.5) * 0.4;
	float jag = ((facets - 0.25) * 0.085 + (grain - 0.5) * 0.013) * span * mix(0.6, 1.0, fine);
	// Distance to the closest free edge, and to the closest seam still holding.
	float edge = 1e20;
	float seam = 1e20;
	for (int i = 0; i < site_count; i++) {
		if (i == nearest) {
			continue;
		}
		vec3 offset = hull - sites[i];
		float gap = (dot(offset, offset) - mine) / (2.0 * max(distance(sites[i], sites[nearest]), 0.001));
		// Both sides see the same ragged line, once from either side.
		gap += jag * (i > nearest ? 1.0 : -1.0);
		if (((cells >> i) & 1) == 1) {
			seam = min(seam, abs(gap));
		} else {
			edge = min(edge, gap);
		}
	}
	edge -= torn * span * fine * (0.4 + 1.2 * coarse);
	if (edge < 0.0) {
		discard;
	}
	// The last scraps burn through from every edge at once.
	float ember = 0.0;
	if (burn > 0.0) {
		float hold = noise3(u * 21.0 / sqrt(fine) + 9.0) * 0.62 + grain * 0.38 + clamp(edge / span, 0.0, 0.2) - burn * 1.25;
		if (hold < 0.0) {
			discard;
		}
		ember = 1.0 - smoothstep(0.0, 0.09, hold);
	}
	float h = clamp(heat, 0.0, 1.0);
	float near = edge / span;
	vec4 base = texture(paint_map, UV) * paint;
	float shine = dot(texture(rough_map, UV), rough_channel) * roughness;
	float metal = dot(texture(metal_map, UV), metal_channel) * metallic;
	float shade = dot(texture(ao_map, UV), ao_channel);
	vec3 veins = vec3(0.0);
	if (baked) {
		vec4 finish = texture(surface_map, UV2);
		float tone = finish.a;
		if (vein_glow.r + vein_glow.b > 0.0) {
			veins = vein_glow.rgb * tone * tone * 1.6;
			tone = 0.62;
		}
		float bare = finish.g * wear;
		base.rgb = mix(base.rgb * paint_gain * (0.32 + 1.1 * tone), bare_metal.rgb * (0.55 + 0.5 * tone), bare);
		shine = clamp(mix(roughness + (0.62 - tone) * 0.45, 0.36, bare * 0.8), 0.06, 1.0);
		metal = mix(metallic, 0.62, bare);
		shade = finish.r;
	}
	if (vertex_paint) {
		base.rgb = COLOR.a > 0.75 ? vec3(0.035, 0.94, 0.31) : pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
		veins = COLOR.a > 0.25 ? base.rgb * 1.2 : vec3(0.0);
	}
	// Soot spreads from the break in patches and never quite covers the paint.
	float soot = clamp(charring * 1.5 - (0.35 + 0.9 * coarse) * smoothstep(0.0, 0.22, near) - grain * 0.12, 0.0, 1.0);
	float scorched = max(soot, (1.0 - smoothstep(0.0, 0.05 + 0.03 * coarse, near)) * min(1.0, charring * 6.0));
	vec3 surface = mix(base.rgb, vec3(0.018, 0.016, 0.015) + base.rgb * 0.07, scorched * 0.93);
	METALLIC = metal * (1.0 - 0.6 * scorched);
	ROUGHNESS = mix(shine, 0.9, scorched);
	SPECULAR = mix(specular, 0.25, scorched);
	AO = shade;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	vec3 lamp = texture(glow_map, UV).rgb;
	lamp = (glow_adds ? lamp + glow.rgb : lamp * glow.rgb) * glow_energy;
	vec3 shining = (lamp + veins) * power * (1.0 - scorched);
	// Hot metal: a bright lip, a wider dull band and a few cracks running inboard.
	float band = fine * (0.0035 + 0.014 * h * h * (0.3 + 1.1 * coarse));
	float lip = exp(-near / band);
	float crack = (1.0 - smoothstep(0.0, 0.024, abs(coarse - 0.5))) * exp(-near * 16.0 / fine) * mix(0.6, 1.0, fine);
	float temperature = h * max(lip * (0.72 + 0.45 * grain), crack * 0.72);
	temperature = max(temperature, ember * 0.5);
	// Before it parts, light leaks through the seams.
	float leak = exp(-max(seam, 0.0) / span / ((0.003 + 0.011 * stress) * fine));
	temperature = max(temperature, leak * smoothstep(0.0, 1.0, stress * 1.5 - coarse * 0.55) * 1.05);
	if (!FRONT_FACING) {
		// Inside the shell: dark frames and stringers lit by whatever still burns.
		vec3 frame = abs(fract(u * vec3(15.0, 15.0, 19.0)) - 0.5);
		float rib = smoothstep(0.36, 0.44, max(frame.x, frame.z));
		surface = mix(vec3(0.012, 0.011, 0.011), vec3(0.075, 0.068, 0.062), rib) * (0.5 + grain);
		METALLIC = 0.4;
		ROUGHNESS = 0.72;
		SPECULAR = 0.3;
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
		shining = vec3(0.0);
		temperature = max(temperature, h * h * (0.22 + 0.5 * grain) * exp(-near * 9.0 / fine) * (1.0 - 0.55 * rib));
	}
	ALBEDO = surface;
	EMISSION = shining + incandescent(temperature) * edge_gain;
}
