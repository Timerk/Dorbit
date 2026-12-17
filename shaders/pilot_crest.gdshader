shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Local +Z points into the shot, +Y follows the bank. See through both
// sides of the wave, but let the opaque ship mask the far side.
instance uniform float progress = 0.0;
instance uniform float shatter = 0.0;
instance uniform float charge = 1.0;
varying vec3 shell;
varying float front;

void vertex() {
	shell = normalize(VERTEX);
	float t = progress;
	// Hold a tight dimple for the first two frames before it fans out.
	float travel = t * smoothstep(0.0, 0.18, t);
	front = 1.96 * (1.0 - pow(1.0 - travel, 3.1));
	float a = acos(clamp(shell.z, -1.0, 1.0));
	float fold = exp(-12.0 * (a - front) * (a - front));
	float dent = exp(-a * a * 16.0 - t * 9.0);
	VERTEX *= 1.0 + 0.095 * fold - 0.17 * dent;
	VERTEX.y *= 0.74;
	// Stretch the torn lips out along the wings, rolling them down as
	// they leave the field. The widening hole hides the joined vertices.
	float peel = shatter * (1.0 - pow(1.0 - t, 3.0));
	VERTEX.x += smoothstep(-0.42, 0.42, shell.x) * peel - 0.5 * peel;
	VERTEX.y -= peel * (0.15 + 0.24 * abs(shell.x));
}

void fragment() {
	vec3 d = normalize(shell);
	float t = progress;
	float angle = acos(clamp(d.z, -1.0, 1.0));
	float phase = d.x * 8.0 + d.y * 5.0 - t * 6.0;
	float roll = sin(phase + sin(d.y * 13.0 + t * 7.0)) + 0.42 * sin(phase * 2.8 + d.z * 11.0);
	float grain = sin(phase * 5.0 + roll * 3.2) + 0.48 * sin(d.x * 95.0 + d.y * 56.0 - t * 22.0);
	float u = angle - front + 0.08 * roll + 0.013 * grain;
	float crown = smoothstep(-0.49, 0.22, d.y + 0.15 * abs(d.x));
	float ridge = exp(-abs(u) * 31.0) + 0.54 * exp(-abs(u + 0.22 + 0.09 * roll) * 41.0);
	float veil = exp(-abs(u + 0.16) * 5.2);
	float gain = crown * (1.0 - smoothstep(0.33, 0.93, t)) * (0.79 + 0.21 * charge);
	gain *= smoothstep(0.0, 0.12, t);
	float crack = 0.0;
	if (shatter > 0.5) {
		float gap = 0.04 + 0.96 * smoothstep(0.0, 0.75, t);
		float torn = abs(d.x) - gap - max(d.y, 0.0) * 0.38 + 0.041 * grain + 0.038 * roll;
		crack = 1.0 - smoothstep(0.003, 0.023 + min(0.018, fwidth(torn)), abs(torn));
		float lip = smoothstep(-0.01, 0.045, torn);
		float fold = angle + roll * 0.09 - 1.35 - t * 0.75;
		ridge = lip * (exp(-abs(fold) * 18.0) + 0.6 * exp(-abs(fold + 0.38) * 26.0));
		veil = lip * (0.55 + 0.24 * roll) * (1.0 - smoothstep(1.38, 1.92, angle));
		gain = crown * (1.0 - smoothstep(1.52, 2.04, angle)) * (1.0 - smoothstep(0.12, 0.78, t));
	}
	float glint = 0.80 + 0.43 * roll + 0.28 * grain;
	float contact = exp(-angle * angle * 57.0 - t * 12.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Carry the thin trailing fold in the absence of HDR glow.
	ridge *= 1.38;
#endif
	vec3 blue = mix(vec3(0.012, 0.14, 0.96), vec3(0.13, 0.79, 1.0), smoothstep(0.3, 1.48, glint));
	vec3 light = blue * (0.17 * veil + 1.85 * ridge) * glint;
	light += vec3(0.44, 0.53, 1.0) * (crack * (1.05 + glint) + ridge * smoothstep(1.0, 1.75, glint));
	ALBEDO = max(light, vec3(0.0)) * gain + vec3(1.7, 3.2, 4.0) * contact;
	ALPHA = clamp((veil * 0.51 + ridge + crack) * gain + contact, 0.0, 0.92);
}
