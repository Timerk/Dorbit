// Shared motion of the pulsar over Sylith Hollow, so its beams, the ring they
// sweep and the ice they light always agree.

uniform vec3 star = vec3(0.0);
uniform vec3 spin_axis = vec3(0.0, 1.0, 0.0);
uniform vec3 beam_rest = vec3(0.0, 1.0, 0.0);
global uniform float sky_clock;

const float PULSAR_RATE = 0.36;

vec3 pulsar_beam() {
	float angle = sky_clock * PULSAR_RATE;
	return beam_rest * cos(angle) + cross(spin_axis, beam_rest) * sin(angle)
		+ spin_axis * dot(spin_axis, beam_rest) * (1.0 - cos(angle));
}

// Light left in the ice by the last pass of either pole: 1 under the beam,
// decaying over the half turn that follows. `outward` points away from the star.
float pulsar_afterglow(vec3 outward) {
	vec3 beam = pulsar_beam();
	vec3 flat_beam = normalize(beam - spin_axis * dot(beam, spin_axis));
	vec3 lead = cross(spin_axis, flat_beam);
	float behind = -atan(dot(outward, lead), dot(outward, flat_beam));
	float turn = fract(behind / PI);
	return exp(-turn * 3.9) + exp(-(1.0 - turn) * 34.0);
}
