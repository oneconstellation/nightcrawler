// Portret w oknie rozmowy jak kadr z czarno-białego kryminału: twarde czernie, kilka poziomów
// szarości z ditheringiem (jak paleta gry), ziarno taśmy i winieta. Kolor zostaje tylko czerwieni
// (neon, poświata wykrzyknika), więc ona jedna wybija się z kadru.
shader_type canvas_item;

// ile poziomów szarości zostaje po kwantyzacji
uniform float levels = 7.0;
uniform float contrast = 1.35;
uniform float grain = 0.07;
uniform float vignette = 0.55;
// 0..1: pojawianie się kadru przy otwarciu rozmowy (od czerni)
uniform float reveal = 1.0;

float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	int i = q.x + q.y * 4;
	float m[16] = float[16](0., 8., 2., 10., 12., 4., 14., 6., 3., 11., 1., 9., 15., 7., 13., 5.);
	return (m[i] + 0.5) / 16.0;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 tsize = vec2(textureSize(TEXTURE, 0));
	vec2 texel = floor(UV * tsize);
	vec3 c = texture(TEXTURE, (texel + 0.5) / tsize).rgb;

	float l = dot(c, vec3(0.3, 0.59, 0.11));
	l = clamp((l - 0.5) * contrast + 0.5 - 0.06, 0.0, 1.0);
	// ziarno zmienia się kilkanaście razy na sekundę, jak na starej taśmie
	float frame = floor(TIME * 12.0);
	l += (hash(texel + frame * 17.3) - 0.5) * grain;
	vec2 d = UV - 0.5;
	l *= 1.0 - dot(d, d) * vignette * 2.0;
	l = clamp(l, 0.0, 1.0);
	l = floor(l * levels + bayer4(texel)) / levels;
	// lekko ciepła biel i chłodna czerń, jak odbitka na papierze
	vec3 gray = mix(vec3(0.02, 0.025, 0.04), vec3(0.95, 0.92, 0.84), l);

	// czerwień przechodzi w kolorze (nasycona, bez szarości)
	// tylko jasna, nasycona czerwień (neon, wykrzyknik); skóra i ciemne brązy idą w szarość
	float sat = (c.r - max(c.g, c.b)) / max(c.r, 0.001);
	float red = smoothstep(0.55, 0.8, sat) * smoothstep(0.18, 0.35, c.r);
	vec3 red_col = vec3(0.85, 0.08, 0.06) * (0.4 + 1.2 * dot(c, vec3(0.6, 0.3, 0.1)));
	vec3 col = mix(gray, red_col, red);

	COLOR = vec4(col * reveal, 1.0);
}
