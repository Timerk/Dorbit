shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, depth_prepass_alpha;

#include "res://shaders/broken_works.gdshaderinc"

uniform vec3 sun_direction;

void fragment() {
	ALPHA = coverage;
	vec3 n = normalize(world_normal);
	vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
	bool rock = finish < 2.5;
	vec3 finish_color = works_paint(OUTPUT_IS_SRGB);
	// The underside of the cut is dark, with cold sky bounce along
	// exposed edges. White cladding and pipes catch sharper reflections.
	float exposed = smoothstep(-5.0, 6.0, dot(offset, sun_direction));
	float direct = max(0.0, dot(n, sun_direction));
	float edge = 1.0 - clamp(dot(eye, n), 0.0, 1.0);
	float spec = pow(max(dot(reflect(-sun_direction, n), eye), 0.0), 24.0);
	vec3 key = vec3(1.0, 0.78, 0.52) * (0.075 + 1.58 * exposed);
	// Cold light from below grazes the shadow side of the cut. Only
	// silhouettes turned into that light pick up the blue edge.
	float bounce = max(0.0, dot(n, vec3(0.74, -0.62, 0.26)));
	vec3 fill = vec3(0.025, 0.042, 0.079) + vec3(0.09, 0.19, 0.37) * bounce;
	vec3 lit = finish_color * (key * direct + fill) + key * spec * (rock ? 0.03 : 0.25);
	lit += edge * edge * edge * (vec3(0.14, 0.38, 0.68) * bounce + key * direct * 0.55);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(lit) : lit;
	if (finish > 6.5) {
		ALBEDO = running_light.rgb * 2.7;
	}
}
