// Roads. UV.x runs -1 to 1 across, UV.y along in hex units; COLOR.r is 1 where a centre line is painted.
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 road : source_color;
uniform vec4 line : source_color;
uniform vec4 drift : source_color; // sand, snow or dirt blown over it
uniform float drifted = 0.2;
varying vec3 wpos;

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	float grit = texture(noise, wpos.xz * 1.7).r;
	float blot = texture(noise, wpos.xz * 0.27).r;
	float x = abs(UV.x);
	vec3 color = road.rgb * (0.72 + 0.35 * grit + 0.25 * blot);
	color *= 1.0 - 0.16 * smoothstep(0.12, 0.0, abs(x - 0.45)); // wheel tracks
	float mark = COLOR.r * step(x, 0.055) * step(fract(UV.y * 3.0), 0.55);
	mark = max(mark, smoothstep(0.03, 0.015, abs(x - 0.8)) * 0.75);
	color = mix(color, line.rgb, mark * smoothstep(0.32, 0.5, grit + 0.12));
	color *= 1.0 - 0.45 * smoothstep(0.018, 0.0, abs(texture(noise, wpos.xz * 0.6 + 0.3).r - 0.52)); // cracks
	float cover = smoothstep(0.62, 0.74, blot * 0.5 + grit * 0.25 + x * 0.16 + drifted * 0.45);
	color = mix(color, drift.rgb * (0.75 + 0.5 * grit), cover);
	ALBEDO = color;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
	ALPHA = 1.0 - smoothstep(0.86, 1.0, x + (grit - 0.5) * 0.3);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
