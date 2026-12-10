shader_type canvas_item;
// Item thumbnails in station menus. The equipment atlas and extras renders
// carry a flat navy studio backdrop; this fades pixels close to it, so the
// item sits on the card's own graphite instead of a navy square. Transparent
// renders (ammunition, rockets, ships) pass through unchanged.

uniform vec3 backdrop : source_color = vec3(0.031, 0.078, 0.124);
uniform float inner = 0.025;
uniform float outer = 0.085;

void fragment() {
	float key = distance(COLOR.rgb, backdrop);
	COLOR.a *= smoothstep(inner, outer, key);
}
