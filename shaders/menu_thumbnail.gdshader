shader_type canvas_item;
// Item thumbnails in station menus. The equipment atlas and extras renders
// carry a flat navy studio backdrop; this fades pixels close to it, so the
// item sits on the card's own graphite instead of a navy square. Transparent
// renders (ammunition, rockets, ships) pass through unchanged.
//
// Tiers that share one atlas render (Tern I-V, Ward I-VI, Vector I-VI) recolour
// only the saturated, bright glow (muzzles, coils, exhausts) toward a tier
// colour, keeping its brightness; metal and shading stay untouched.

uniform vec3 backdrop : source_color = vec3(0.031, 0.078, 0.124);
uniform float inner = 0.025;
uniform float outer = 0.085;
uniform vec3 glow_tint : source_color = vec3(1.0);
uniform float tint = 0.0;

void fragment() {
	vec3 color = COLOR.rgb;
	float key = distance(color, backdrop);
	float high = max(color.r, max(color.g, color.b));
	float low = min(color.r, min(color.g, color.b));
	float saturation = high > 0.0 ? (high - low) / high : 0.0;
	float glow = smoothstep(0.4, 0.75, saturation) * smoothstep(0.3, 0.75, high);
	float light = dot(color, vec3(0.299, 0.587, 0.114));
	vec3 recoloured = min(glow_tint * (light * 1.55 + 0.12), vec3(1.0));
	COLOR.rgb = mix(color, recoloured, glow * tint);
	COLOR.a *= smoothstep(inner, outer, key);
}
