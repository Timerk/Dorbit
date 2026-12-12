shader_type canvas_item;
// Item thumbnails in station menus. The equipment atlas and extras renders
// carry a flat navy studio backdrop; this fades pixels close to it, so the
// item sits on the card's own graphite instead of a navy square. Transparent
// renders (ammunition, rockets, ships) pass through unchanged.
//
// The three equipment families share a two-by-two atlas. Keep the studio
// lighting on the metal and lay rank stripes across its midtones.

uniform vec3 backdrop : source_color = vec3(0.031, 0.078, 0.124);
uniform float inner = 0.025;
uniform float outer = 0.085;
uniform vec3 glow_tint : source_color = vec3(1.0);
uniform float rank = 0.0;

void fragment() {
	vec3 color = COLOR.rgb;
	float key = distance(color, backdrop);
	float high = max(color.r, max(color.g, color.b));
	float low = min(color.r, min(color.g, color.b));
	float saturation = high > 0.0 ? (high - low) / high : 0.0;
	float glow = smoothstep(0.4, 0.75, saturation) * smoothstep(0.3, 0.75, high);
	float light = dot(color, vec3(0.299, 0.587, 0.114));
	vec3 recoloured = min(glow_tint * (light * 1.55 + 0.12), vec3(1.0));
	if (rank > 0.0) {
		vec2 local = fract(UV * 2.0);
		float across = local.x + 0.32 * local.y - 0.71;
		float band = (across + rank * 0.035) / 0.07;
		float stripe = 1.0 - smoothstep(0.19, 0.36, abs(fract(band) - 0.5));
		float paint = stripe * step(0.0, band) * (1.0 - step(rank, band));
		paint *= smoothstep(0.08, 0.24, high) * (1.0 - smoothstep(0.70, 0.98, high));
		vec3 enamel = glow_tint * (light * 1.32 + 0.07);
		COLOR.rgb = mix(mix(color, enamel, paint * 0.85), recoloured, glow);
	}
	COLOR.a *= smoothstep(inner, outer, key);
}
