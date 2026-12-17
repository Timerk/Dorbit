shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Shield break: the hex cells around the impact tear off the bubble and fly outward as
// spinning, cooling shards. One shared mesh holds a cap of hex plates on a unit sphere
// around +Z (CombatVfx.shield_shards); NORMAL carries each plate's centre direction,
// UV its position inside the hexagon and UV2 (random, distance from the hit).

instance uniform float progress = 0.0;
instance uniform vec4 tint : source_color = vec4(0.4, 0.88, 1.0, 1.0);
// Renderer tuning set on the shared material. Forward+ lifts these thin additive rims
// through ACES and spreads them over the plates, so it runs them dimmer.
uniform float hdr_gain = 1.0;

const vec2 HEX = vec2(1.0, 1.7320508);

instance uniform float peel = 0.0;
instance uniform bool splinters = false;
varying float life;
varying float heat;
varying float flicker_seed;

vec3 rotate(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}

void vertex() {
	float t = clamp(progress, 0.0, 1.0);
	float rnd = UV2.x;
	float ring = UV2.y;
	// Cells nearest the hit tear away first; the break runs outward across the patch.
	float start = ring * 0.16 + rnd * 0.05;
	start += peel * (NORMAL.x + 0.8) * 0.055;
	life = clamp((t - start) / (1.0 - start), 0.0, 1.0);
	float eased = 1.0 - pow(1.0 - life, 2.2);
	vec3 center = normalize(NORMAL);
	vec3 axis = normalize(vec3(rnd - 0.5, fract(rnd * 7.31) - 0.5, fract(rnd * 13.7) - 0.5) + vec3(0.001));
	vec3 local = VERTEX - center;
	local = rotate(local, axis, eased * (2.5 + rnd * 5.0) * (rnd > 0.5 ? 1.0 : -1.0));
	local *= 1.0 - eased * (0.55 - peel * 0.48);
	// Blown outward from the dome and along the shot, faster near the hit.
	float travel = eased * (0.45 + rnd * 0.55) * (1.3 - ring * 0.5);
	VERTEX = center * (1.0 + travel) + vec3(0.0, 0.0, travel * 0.35) + local;
	// The upper and lower banks part and slide off the breach together.
	float bank = step(0.0, center.y + center.x * 0.26) * 2.0 - 1.0;
	VERTEX.xy += peel * eased * vec2(-0.78 - rnd * 0.92, bank * 0.74 + 0.38);
	if (splinters) {
		vec3 fleck = local * vec3(0.34, 0.085, 0.12) * step(0.56, rnd);
		VERTEX = center + fleck + eased * vec3(sign(center.x) * (0.78 + rnd * 0.62), center.y * 0.63, -0.5);
	}
	heat = 1.0 - smoothstep(0.0, 0.45, life);
	flicker_seed = rnd * 37.0;
}

void fragment() {
	vec2 a = abs(UV);
	float edge_distance = 0.5 - max(dot(a, HEX * 0.5), a.x);
	float edges = 1.0 - smoothstep(0.0, 0.05 + clamp(fwidth(edge_distance), 0.02, 0.2), edge_distance);
	float flicker = 0.75 + 0.25 * sin(TIME * 47.0 + flicker_seed);
	float fade = 1.0 - smoothstep(0.18, 0.86, life);
	// Glass plates: a faint cyan body the ship shows through, and hot rims that start
	// white for a moment and cool to the shield's colour. Solid white bodies summed
	// over the whole patch read as one overexposed ball hiding the ship.
	vec3 white = vec3(0.85, 0.97, 1.0);
	vec3 rim_color = mix(tint.rgb * vec3(0.35, 0.9, 1.0), white, heat * 0.09);
	float rim = edges * (1.85 + 0.45 * heat) * hdr_gain;
	float body = (0.15 + 0.08 * heat) * hdr_gain;
	float gain = (1.0 + peel * (0.5 + 0.65 * life)) * mix(0.48, 1.0, smoothstep(25.0, 90.0, -VERTEX.z));
	ALBEDO = (rim_color * rim + tint.rgb * body) * fade * flicker * gain;
	ALPHA = 1.0;
}
