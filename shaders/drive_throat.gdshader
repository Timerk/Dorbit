shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// A fixed aperture inside the imported vanes. Blend over the baked lens only
// within its radius, so the dark baffles survive an emissive atlas underneath.
instance uniform int drive = 0; // ShipFinish.Drive
instance uniform vec4 tint : source_color = vec4(0.25, 0.8, 1.0, 1.0);
instance uniform float opacity = 0.0;
instance uniform float energy = 1.0;

void fragment() {
	vec2 local = (UV - 0.5) * 4.0; // Nozzle radii.
	vec2 p = abs(local);
	float r = length(p);
	float d;
	if (drive == 0) { // Horizontal slot.
		d = length(vec2(max(0.0, p.x - 0.55), p.y)) - 0.23;
	} else if (drive == 1) { // Turbine with a dark hub.
		d = abs(r - 0.59) - 0.19;
	} else if (drive == 2) { // Tall diamond.
		d = p.x + 0.58 * p.y - 0.48;
	} else { // Paired reactor elements.
		d = length(vec2(p.x - 0.39, max(0.0, p.y - 0.37))) - 0.21;
	}
	// At chase distance a small lens can be only five pixels across.
	vec2 pixel = fwidth(local);
	float aa = clamp(0.55 * max(pixel.x, pixel.y), 0.035, 0.38);
	float aperture = 1.0 - smoothstep(-aa, aa, d);
	float hot = 1.0 - smoothstep(-0.19 - aa, 0.01 + aa, d);
	float plate = 0.94 * (1.0 - smoothstep(0.77, 1.02, r));
	float halo = opacity * exp(-r * r * 1.35) * (1.0 - plate);
	vec3 core = mix(tint.rgb, vec3(0.85, 1.0, 1.0), hot * (0.32 + opacity * 0.42));
	float gain = OUTPUT_IS_SRGB ? 0.85 : 1.45;
	vec3 lens = tint.rgb * 0.065 + core * aperture * gain * (0.42 + energy);
	ALBEDO = (lens * plate + tint.rgb * halo) / max(0.001, plate + halo);
	ALPHA = plate + halo;
}
