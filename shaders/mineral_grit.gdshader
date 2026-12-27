shader_type spatial;
render_mode unshaded, depth_draw_never, cull_back, shadows_disabled;

uniform float span;
uniform mat3 wrap_basis;
uniform vec3 sun_direction;
uniform vec4 mineral : source_color;
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 station_position;
uniform float station_radius;
uniform bool close_chips;
// Light scattered by the sector's gas onto each shadowed facet and its wake.
uniform vec3 scatter = vec3(0.29, 0.48, 0.72);
// Unweathered mineral on the smallest chips, and the rim light beside the hull.
uniform vec3 fresh = vec3(0.57, 0.72, 0.89);
uniform vec3 rim = vec3(0.06, 0.12, 0.21);

varying float opacity;
varying vec3 lighting;
varying vec2 stone_uv;

void vertex() {
	// Subtract the sector origin before wrapping, even on the outer maps.
	vec3 camera = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	// The smallest chip from each cluster occupies a second, nearer volume.
	// Its parallax comes entirely from flight, including braking and reverse.
	bool near_field = close_chips && INSTANCE_ID % 3 == 2;
	float extent = near_field ? 148.0 : span;
	vec3 cell = INSTANCE_CUSTOM.xyz * extent - transpose(wrap_basis) * camera;
	vec3 delta = wrap_basis * (mod(cell + extent * 0.5, vec3(extent)) - extent * 0.5);
	vec3 center = mat3(VIEW_MATRIX) * delta;
	float range_m = length(delta);
	mat3 axes = mat3(MODEL_MATRIX);
	vec3 size = vec3(length(axes[0]), length(axes[1]), length(axes[2]));
	float depth = max(1.0, -center.z);

	// Clear the reticle and chase hull. Fade out before either a close pass
	// or a cell boundary and retire the smallest chips before they shimmer.
	vec2 sight = center.xy * vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) / depth;
	opacity = smoothstep(0.20, 0.48, length(sight * vec2(1.0, 0.60)));
	opacity *= near_field ? smoothstep(14.0, 28.0, range_m) * (1.0 - smoothstep(46.0, 70.0, range_m))
		: smoothstep(32.0, 66.0, range_m) * (1.0 - smoothstep(121.0, 0.49 * span, range_m));
	float pixels = size.y * PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y / (2.0 * depth);
	opacity *= smoothstep(1.3, 4.0, abs(pixels));
	if (station_radius > 0.0) {
		float clearance = distance(camera, station_position) - station_radius;
		opacity *= smoothstep(20.0, 85.0, clearance);
	}

	vec3 point = center;
	lighting = vec3(0.0);
	if (UV.x >= 0.0) {
		// Feather a cool wake along the projected fracture axis. A head-on
		// wake collapses instead of flipping as the camera passes its end.
		vec2 trail = (mat3(VIEW_MATRIX) * axes[0]).xy;
		point.xy += trail * (UV.x * 6.0 - 1.5) + vec2(-trail.y, trail.x) * (UV.y - 0.5) * 2.4;
		opacity *= smoothstep(3.0, 4.4, size.x);
		stone_uv = UV;
	} else {
		point += mat3(VIEW_MATRIX) * axes * VERTEX;
		// Inverse transpose for an orthogonal, nonuniformly scaled instance.
		vec3 n = normalize(axes * (NORMAL / (size * size)));
		float sun = max(dot(n, sun_direction), 0.0);
		float edge = 1.0 - abs(dot(n, delta / max(0.001, range_m)));
		float chip = 1.0 - smoothstep(1.0, 3.5, size.x);
		vec3 tint = mix(mineral.rgb, fresh, chip);
		lighting = vec3(0.062, 0.075, 0.103) * scatter * (0.55 + edge * edge * 2.5);
		lighting += tint * vec3(1.0, 0.88, 0.75) * sun * (0.83 + edge * edge * 1.95);
		if (near_field) {
			// A rim on the broken facet stays visible past the dark dust lanes.
			lighting += rim * (0.4 + 1.9 * edge * edge);
		}
		// Planar coordinates per facet keep the grain fixed as we fly past.
		vec3 axis = abs(NORMAL);
		stone_uv = axis.z > max(axis.x, axis.y) ? VERTEX.xy : (axis.x > axis.y ? VERTEX.yz : VERTEX.xz);
	}
	stone_uv += INSTANCE_CUSTOM.ww;
	POSITION = PROJECTION_MATRIX * vec4(point, 1.0);
	if (opacity <= 0.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	vec3 grain = texture(stone, stone_uv).rgb;
	if (UV.x >= 0.0) {
		vec2 p = UV * 2.0 - 1.0;
		p.y += (grain.g - 0.3) * 0.45;
		float haze = max(0.0, 1.0 - dot(p, p));
		ALBEDO = scatter;
		ALPHA = opacity * haze * haze * (0.055 + 0.23 * grain.g);
	} else {
		ALBEDO = lighting * (0.36 + grain * 2.1);
		ALPHA = opacity * 0.95;
	}
}
