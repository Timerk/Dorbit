shader_type canvas_item;

// Tint only the blue and green emissive bands in station artwork UVs,
// retaining the highlights and metal around each refinery drum.
uniform vec3 jadesteel : source_color;
uniform vec3 sunsteel : source_color;

void fragment() {
	if (UV.x > 0.65 && UV.x < 0.70 && UV.y > 0.36 && UV.y < 0.62) {
		bool upper = UV.y < 0.49;
		vec3 rgb = COLOR.rgb;
		float glow = upper ? rgb.b - rgb.r : rgb.g - max(rgb.r, rgb.b);
		float light = max(rgb.g, rgb.b);
		vec3 tint = upper ? jadesteel : sunsteel;
		COLOR.rgb = mix(rgb, tint * light, smoothstep(0.035, 0.15, glow));
	}
}
