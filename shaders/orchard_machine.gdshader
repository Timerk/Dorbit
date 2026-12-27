shader_type spatial;
// Pigment and function are baked per shell. The seven signal lenses alone
// change colour on the server's firing cue, even with motion and bloom off.
instance uniform float armed = 0.0;

void fragment() {
	float t = UV.y;
	float a = TAU * UV.x;
	float lens = step(0.25, COLOR.a);
	float signal_lens = step(0.75, COLOR.a);
	vec3 pigment = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	vec3 signal = mix(vec3(0.035, 0.94, 0.31), vec3(1.0, 0.17, 0.004), armed);
	pigment = mix(pigment, signal, signal_lens);

	// Fluted enamel, with scored transverse joints and fine growth lines.
	// Retire the fine grooves before they alias at weapons range.
	float facet = cos(5.0 * a + 1.6 * t);
	float seam = abs(fract(4.0 * t + 0.16 * facet) - 0.5);
	float fade = 1.0 - smoothstep(0.012, 0.055, fwidth(t));
	float ridge = (1.0 - smoothstep(0.01, 0.065, seam)) * fade;
	float grain = sin(27.0 * a + 12.0 * t + 2.0 * facet) * (1.0 - smoothstep(0.005, 0.025, fwidth(UV.x)));
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float ribs = smoothstep(0.66, 1.0, facet) * fade;
	vec3 enamel = pigment * (0.72 + 0.21 * facet + 0.06 * grain) * (1.0 - 0.77 * ridge);
	vec3 sap = pigment * (0.58 + 0.29 * facet + 0.13 * grain);
	vec3 paint = mix(enamel, sap, lens);
	vec3 glow = enamel * (0.16 + 0.36 * edge + 0.17 * ribs);
	glow = mix(glow, sap * (1.4 + edge + 1.5 * armed * signal_lens) + vec3(0.23) * ribs, lens);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(paint) : paint;
	METALLIC = mix(0.52, 0.1, lens);
	ROUGHNESS = 0.34 + 0.22 * ridge - 0.06 * facet;
	EMISSION = OUTPUT_IS_SRGB ? sqrt(glow) : glow;
}
