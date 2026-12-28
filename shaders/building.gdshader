// Building fronts. COLOR is the wall, UV counts windows across and up, UV2.x is 1 on walls with windows,
// UV2.y how shot-up the block is.
shader_type spatial;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform float snow = 0.0;
varying vec3 wpos;
varying vec3 wn;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5); }

void fragment() {
	vec2 wall = vec2(wpos.x + wpos.z, wpos.y);
	float grime = texture(noise, wall * vec2(0.9, 0.5)).r;
	vec3 color = COLOR.rgb * (0.8 + 0.4 * grime);
	float rough = 0.9;
	vec3 glow = vec3(0.0);
	float hole = smoothstep(0.62 - 0.3 * UV2.y, 0.66 - 0.3 * UV2.y, texture(noise, wall * 0.75 + 0.2).r) * step(0.01, UV2.y);
	if (UV2.x > 0.5) {
		vec2 cell = floor(UV);
		vec2 q = abs(fract(UV) - 0.5);
		vec2 soft = fwidth(UV);
		float pane = (1.0 - smoothstep(0.3 - soft.x, 0.3 + soft.x, q.x)) * (1.0 - smoothstep(0.27 - soft.y, 0.27 + soft.y, q.y));
		pane *= 1.0 - smoothstep(0.5, 1.2, max(soft.x, soft.y)) * 0.6;
		float pick = hash(cell + floor(COLOR.rg * 97.0));
		vec3 glass = mix(vec3(0.10, 0.14, 0.2), vec3(0.34, 0.45, 0.56), pick * 0.6);
		color = mix(color, glass, pane);
		rough = mix(rough, 0.25, pane);
		glow = vec3(1.0, 0.78, 0.42) * step(0.86, pick) * pane * 0.55 * (1.0 - UV2.y);
		color *= 1.0 - 0.18 * step(fract(UV.y), 0.07);
	}
	color = mix(color, vec3(0.05, 0.045, 0.04), hole * 0.92);
	color *= 1.0 - 0.45 * UV2.y * smoothstep(0.45, 0.7, grime);
	ALBEDO = mix(color, vec3(0.88, 0.93, 0.98), snow * smoothstep(0.5, 0.8, wn.y) * 0.9);
	EMISSION = glow * (1.0 - hole);
	ROUGHNESS = rough;
	SPECULAR = 0.35;
}
