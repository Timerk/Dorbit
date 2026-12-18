shader_type canvas_item;
// Restrained lens and film layer over the 3D view, below the HUD:
// radial chromatic aberration at the frame edges, a soft vignette and
// animated luminance-weighted grain.

// This pass samples the full-resolution screen at pixel scale. Bilinear
// filtering handles subpixel offsets without generating a mip chain per frame.
uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform float aberration = 0.0005;
uniform float vignette = 0.28;
uniform float grain = 0.014;
uniform float aspect = 1.7778;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centered = (uv - 0.5) * vec2(aspect, 1.0);
	float edge = dot(centered, centered);
	// Lateral aberration stays near zero over most of the frame and reaches
	// about 1.5 px of colour separation in the corners of a 1440 px frame.
	vec2 shift = (uv - 0.5) * edge * edge * aberration * 4.0;
	vec3 color;
	color.r = texture(screen, uv + shift).r;
	color.g = texture(screen, uv).g;
	color.b = texture(screen, uv - shift).b;
	color *= mix(1.0, 1.0 - smoothstep(0.15, 1.35, edge), vignette);
	// Grain is strongest in the mid-tones, so black space and HUD-bright cores stay clean.
	float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
	float noise = hash(FRAGCOORD.xy + fract(TIME * 7.13) * 917.0) - 0.5;
	color += noise * grain * (4.0 * luma * (1.0 - luma));
	COLOR = vec4(max(color, vec3(0.0)), 1.0);
}
