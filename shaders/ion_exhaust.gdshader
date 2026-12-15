shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Ion drive plume on an open unit tube: +Y is the nozzle, -Y the tail. The vertex stage
// shapes the tube into a tapering jet that sways with turbulence and trails behind the
// ship's motion (ShipExhaust sets `bend` from its turning and sideways drift).

uniform vec4 core_color : source_color = vec4(0.78, 0.97, 1.0, 1.0);
uniform vec4 plume_color : source_color = vec4(0.18, 0.5, 1.0, 1.0);
uniform vec4 boost_color : source_color = vec4(0.45, 0.78, 1.0, 1.0); // Boost runs hotter blue, not a new hue.
// A needle pinches just after the lip. Broad drives hold their section further aft.
uniform float neck_power = 0.75;
instance uniform float throttle = 0.0;
instance uniform float boost = 0.0;
instance uniform bool retro = false;
// Where the tail has drifted, sideways from the nozzle axis, in plume radii (local x, z).
instance uniform vec2 bend = vec2(0.0);
instance uniform float seed = 0.0;

varying float along;
varying vec3 axis;

float hash1(float x) {
	return fract(sin(x * 127.1) * 43758.5453);
}
float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash1(i), hash1(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	along = 0.5 - VERTEX.y;
	// A tight collimated neck that narrows to a fine tail, with a slow throb.
	float throb = 1.0 + 0.1 * sin(along * 9.0 - TIME * 14.0 + seed * 6.0) * along;
	VERTEX.xz *= mix(1.0, 0.1, pow(along, neck_power)) * throb;
	// Turbulence sways the far plume; motion bends it into a curve that trails the ship.
	float speed = mix(5.0, 8.0, boost);
	vec2 sway = vec2(noise1(along * 2.6 - TIME * speed + seed * 11.0), noise1(along * 2.6 - TIME * speed * 0.87 + seed * 7.0 + 31.0)) - 0.5;
	VERTEX.xz += bend * along * along + sway * along * along * (0.6 + 0.6 * boost);
	axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	// Bright through the middle and soft at the silhouette, like a glowing gas column.
	float facing = abs(dot(NORMAL, VIEW));
	// Along the exhaust axis the tube layers overlap in the chase view. Keep the
	// gas faint there so the lens and cooling vanes stay visible behind it.
	float end_on = smoothstep(0.70, 0.98, abs(dot(axis, VIEW)));
	float body = max(pow(facing, 1.6), 0.26);
	// Fades in at the nozzle and dissolves softly toward the tail.
	// A turning puff leaves the short forward-canted ports intact. Delay
	// the hot main stream until it clears the dark baffles around the lens.
	float fade = retro ? pow(1.0 - along, 1.2) * smoothstep(0.0, 0.05, along)
		: pow(1.0 - along, 2.2) * smoothstep(0.03, 0.17, along);
	// Pulses travel down the plume and spread as it stretches; boost packs them tighter and faster.
	float pulse = pow(0.5 + 0.5 * sin((along * mix(3.0, 5.0, boost) - TIME * mix(2.5, 4.5, boost)) * TAU), 6.0);
	// Helical filaments read as a magnetically confined stream instead of flame.
	float filaments = 0.75 + 0.25 * sin(UV.x * TAU * 5.0 + along * 9.0 - TIME * 11.0);
	// The tail breaks up into flickering wisps instead of ending in a clean cut.
	float wisps = mix(1.0, noise1(UV.x * 7.0 + along * 5.0 - TIME * 9.0 + seed * 13.0) * 1.4, smoothstep(0.25, 0.9, along));
	float flicker = 0.86 + 0.14 * noise1(TIME * 28.0 + seed * 17.0);
	vec3 tail = mix(plume_color.rgb, boost_color.rgb, boost);
	ALBEDO = mix(core_color.rgb, tail, smoothstep(0.0, 0.35, along));
	float glow = body * filaments * 0.8 + pulse * (0.3 + 0.5 * body);
	float opacity = throttle * (1.0 + 0.4 * boost) * mix(1.0, OUTPUT_IS_SRGB ? 0.09 : 0.15, end_on);
	ALPHA = clamp(glow * fade * wisps * flicker * opacity, 0.0, 1.0);
}
