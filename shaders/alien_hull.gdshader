shader_type spatial;
// Every hull surface of the authored aliens (AlienFinish picks the settings per role).
// UV is the shared tile atlas that carries paint colour. UV2 is a unique unwrap for the
// baked surface map from tools/bake_alien_surfaces.py: R contact shade, G bare metal,
// B height, A tone (or the light inside Vashar crystal).
//
// Hulls stay readable at combat range through light with a direction, never flat glow:
// a soft key above the camera's shoulder and a faction-coloured rim. Both follow the
// surface normals and the baked shade, and grow with distance, where chipped paint and
// metal also lean toward the type colour that a few pixels must name. The drives wash
// the plates around the nozzles without a dynamic light.

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D surface_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float gain = 1.0; // Paint exposure; the atlas is authored for a bright studio.
uniform float rough = 0.5;
uniform float metal = 0.3;
uniform float coat = 0.0;
uniform vec4 bare_metal : source_color = vec4(0.62, 0.61, 0.59, 1.0);
uniform float wear = 1.0;
uniform float relief = 0.03; // Depth of a panel seam in metres.
uniform vec4 type_color : source_color = vec4(1.0);
uniform float recall = 0.5; // How far the hull leans to its type colour at range.
uniform float fill_near = 0.1;
uniform float fill_far = 0.8;
uniform float rim_near = 0.1;
uniform float rim_far = 1.0;
uniform float hull_size = 10.0; // Metres; big hulls keep their close-up shading for longer.
uniform vec4 glow : source_color = vec4(0.0, 0.0, 0.0, 1.0); // Light behind crystal veins.
uniform vec4 drive_tint : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec4 ports[4]; // Nozzles in model space: position and radius.
uniform int port_count = 0;
instance uniform float thrust = 0.0;

varying vec3 place;
varying vec3 facing;

void vertex() {
	place = VERTEX;
	facing = NORMAL;
}

void fragment() {
	vec4 surface = texture(surface_map, UV2);
	float shade = surface.r;
	float distance_to_view = length(VERTEX);
	float near = 4.0 + hull_size * 1.2;
	float far = smoothstep(near, near + 50.0 + hull_size, distance_to_view);
	float bare = surface.g * wear * (1.0 - 0.65 * far);
	vec3 normal = normalize(NORMAL);

	// Bump from the height channel. It needs no tangents for the second UV set and
	// fades out before a seam gets thinner than a pixel.
	vec2 step_x = dFdx(UV2);
	vec2 step_y = dFdy(UV2);
	float footprint = max(length(step_x), length(step_y)) * float(textureSize(surface_map, 0).x);
	float detail = 1.0 - smoothstep(1.2, 4.0, footprint);
	if (detail > 0.0) {
		float rise_x = texture(surface_map, UV2 + step_x).b - surface.b;
		float rise_y = texture(surface_map, UV2 + step_y).b - surface.b;
		vec3 along_x = dFdx(VERTEX);
		vec3 along_y = dFdy(VERTEX);
		vec3 side_x = cross(along_y, normal);
		vec3 side_y = cross(normal, along_x);
		float area = dot(along_x, side_x);
		vec3 slope = sign(area) * (rise_x * side_x + rise_y * side_y);
		normal = normalize(abs(area) * normal - relief * detail * slope);
	}
	NORMAL = normal;

	vec3 paint = texture(albedo_map, UV).rgb * tint.rgb * gain;
	float tone = surface.a;
	vec3 veins = vec3(0.0);
	if (glow.r + glow.b > 0.0) {
		veins = glow.rgb * tone * tone * 1.6;
		tone = 0.62;
		// Light caught inside the facets, so the glass is violet rather than black.
		paint += glow.rgb * 0.045;
	}
	paint *= 0.32 + 1.1 * tone;
	vec3 base = mix(paint, bare_metal.rgb * (0.55 + 0.5 * tone), bare);
	float brightness = dot(base, vec3(0.2126, 0.7152, 0.0722));
	base = mix(base, type_color.rgb * (brightness * 1.5 + 0.02), recall * far);
	ALBEDO = base;
	ROUGHNESS = clamp(mix(rough + (0.62 - tone) * 0.45, 0.36, bare * 0.8), 0.06, 1.0);
	METALLIC = mix(metal, 0.62, bare);
	SPECULAR = 0.5 * mix(0.35, 1.0, shade);
	CLEARCOAT = coat * (1.0 - bare) * shade;
	CLEARCOAT_ROUGHNESS = 0.3;
	AO = shade;
	AO_LIGHT_AFFECT = 0.45;

	float glance = 1.0 - clamp(dot(normal, VIEW), 0.0, 1.0);
	// Wrapped key over the camera's left shoulder, plus the sheen it leaves on metal.
	const vec3 KEY = vec3(-0.4851, 0.6929, 0.5335);
	float key = max(dot(normal, KEY) * 0.62 + 0.38, 0.0);
	float sheen = pow(max(dot(normal, normalize(KEY + VIEW)), 0.0), 26.0) * (1.0 - ROUGHNESS * 0.8);
	vec3 lit = base * key * key * mix(fill_near, fill_far, far);
	lit += base * sheen * mix(fill_near, fill_far, far) * 1.5;
	// A thin sky-lit edge from behind; under-surfaces get less so hulls keep a top and bottom.
	float rim = pow(glance, 3.2) * (0.55 + 0.45 * normal.y);
	lit += type_color.rgb * rim * mix(rim_near, rim_far, far) * (0.25 + 0.75 * shade);
	EMISSION = lit * mix(0.3, 1.0, shade) + veins * mix(1.0, 1.5, far);

	vec3 wash = vec3(0.0);
	for (int i = 0; i < port_count; i++) {
		vec3 reach = ports[i].xyz + vec3(0.0, 0.0, ports[i].w * 1.6) - place;
		float span = dot(reach, reach);
		float size = ports[i].w * ports[i].w;
		wash += max(dot(normalize(facing), reach / sqrt(span + 0.0001)), 0.0) * size / (span + size * 0.6);
	}
	EMISSION += drive_tint.rgb * wash * (0.12 + 0.88 * thrust) * (base * 2.2 + 0.02) * (0.3 + 0.7 * shade);
}
