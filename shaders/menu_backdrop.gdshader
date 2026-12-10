shader_type canvas_item;
// The docked console's hangar backdrop. The image is drawn slightly zoomed so
// it can drift: a slow idle float plus a small parallax toward the pointer,
// both computed in MainMenu and passed in as drift (UV units). Cover
// stretching crops symmetrically, so zooming about the UV centre stays inside
// the texture. The fragment's COLOR already holds the unshifted texture
// sample, so only the vertex tint is kept and the shifted sample replaces it.

uniform float zoom = 1.035;
uniform vec2 drift = vec2(0.0);

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 uv = (UV - 0.5) / zoom + 0.5 + drift;
	COLOR = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0))) * tint;
}
