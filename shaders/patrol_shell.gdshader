shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled;

// Carapace of the alien collectors. COLOR stores sqrt(linear paint) and baked
// occlusion; UV stores the light of its own channels and the finish, 5 for a
// channel. The far view is a kilometre and more, so form comes from the mesh.
#include "res://shaders/sandstone.gdshaderinc"
uniform sampler2D kit_weather : filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 channel : source_color = vec3(0.22, 0.93, 0.86);
uniform float pulse = 1.0;

varying vec3 local;

void vertex() {
	PLACE
	local = VERTEX;
}

void fragment() {
	vec3 paint = COLOR.rgb * COLOR.rgb;
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_point);
	float radius = length(local.xy);
	// A slow swallow runs from the claws to the throat.
	float beat = 0.72 + 0.28 * sin(radius * 9.0 + TIME * 1.1 * pulse);
	vec3 emission = vec3(0.0);
	vec3 teal = channel;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Colour uniforms arrive display-encoded here. All sums below are linear.
	teal = pow(teal, vec3(2.2));
#endif
	if (UV.y > 4.5) {
		emission = teal * teal * 1.5 * beat;
		paint = vec3(0.01);
	} else {
		vec4 stain = texture(kit_weather, vec2(atan(local.y, local.x) * 1.4, radius * 1.9 + local.z * 2.3));
		vec4 fine = texture(kit_weather, vec2(local.x + local.z, local.y - local.z) * 4.7);
		paint *= 0.34 + 0.72 * stain.r * (0.6 + 0.8 * fine.b);
		float rim = 1.0 - clamp(dot(n, view), 0.0, 1.0);
		rim *= rim * rim;
		// Quarry dust greys the backs of the scales.
		paint = mix(paint, vec3(0.170, 0.120, 0.078), smoothstep(0.35, 0.95, n.y) * (0.20 + 0.35 * stain.g));
		emission = (paint + 0.012) * bounce(n, view, COLOR.a);
		emission += teal * (UV.x * UV.x * 0.26 * beat + rim * 0.035 * COLOR.a);
		ROUGHNESS = 0.30 + 0.35 * stain.b;
		METALLIC = 0.30;
	}
	paint *= mix(0.30, 1.0, COLOR.a);
	ALBEDO = encoded(paint);
	EMISSION = encoded(emission);
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.4;
	FOG = dust(world_point - CAMERA_POSITION_WORLD);
}
