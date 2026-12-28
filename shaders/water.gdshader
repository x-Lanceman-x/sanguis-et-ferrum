// Lakes and rivers. COLOR.r is depth, COLOR.g churned-up foam, UV the place in the hex, UV2 the current.
shader_type spatial;
render_mode depth_draw_opaque, cull_disabled;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 shallow : source_color;
uniform vec4 deep : source_color;
uniform vec4 foam : source_color;
uniform vec4 sky : source_color;
uniform vec4 grid : source_color;
uniform float grid_strength = 0.4;
uniform float ice = 0.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += (sin(wpos.x * 2.1 + TIME * 1.3) + sin(wpos.z * 2.7 - TIME * 1.1)) * 0.009 * COLOR.r;
}

float waves(vec2 p, vec2 flow) { // the current is faded in and out in two phases so it never stretches
	float a = fract(TIME * 0.35);
	float b = fract(TIME * 0.35 + 0.5);
	vec2 drift = vec2(0.023, 0.017) * TIME;
	float one = texture(noise, (p - flow * a * 1.5) * 0.42 + drift).r;
	float two = texture(noise, (p - flow * b * 1.5) * 0.42 + drift + 0.41).r;
	float still = texture(noise, p * 0.95 - drift * 1.7).r;
	return mix(one, two, abs(a * 2.0 - 1.0)) * 0.6 + still * 0.4;
}

void fragment() {
	float depth = COLOR.r;
	const float e = 0.07;
	float h = waves(wpos.xz, UV2);
	vec3 n = normalize(vec3((h - waves(wpos.xz + vec2(e, 0.0), UV2)) * 1.6, 1.0, (h - waves(wpos.xz + vec2(0.0, e), UV2)) * 1.6));
	vec3 vn = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fresnel = pow(1.0 - clamp(dot(vn, VIEW), 0.0, 1.0), 3.0);
	vec3 color = mix(shallow.rgb, deep.rgb, smoothstep(0.05, 0.75, depth));
	color *= 0.85 + 0.3 * h;
	color = mix(color, sky.rgb, clamp(fresnel * 0.75 + smoothstep(0.56, 0.8, h) * 0.16, 0.0, 0.8));

	// foam: a line that breathes against the shore, plus rapids and the foot of waterfalls
	float lap = 0.13 + 0.05 * sin(TIME * 0.9 + texture(noise, wpos.xz * 0.12).r * 14.0);
	float edge = 1.0 - smoothstep(lap * 0.35, lap, depth);
	float froth = texture(noise, wpos.xz * 1.9 - UV2 * fract(TIME * 0.35) * 0.6 + TIME * 0.03).r;
	float white = clamp(edge * smoothstep(0.34, 0.56, froth) + COLOR.g * smoothstep(0.3, 0.55, froth), 0.0, 1.0);
	color = mix(color, foam.rgb, white * 0.85);

	// ice shelving out from the banks, and a few floes
	float plates = texture(noise, wpos.xz * 0.33 + 0.2).r;
	float shelf = ice * smoothstep(0.0, 0.03, 0.34 * plates + 0.05 - depth) * (1.0 - COLOR.g);
	shelf = max(shelf, ice * smoothstep(0.64, 0.65, texture(noise, wpos.xz * 0.085 + vec2(TIME * 0.0008)).r + (plates - 0.5) * 0.12) * (1.0 - COLOR.g));
	float crack = smoothstep(0.02, 0.0, abs(texture(noise, wpos.xz * 0.5 + 0.7).r - 0.5));
	color = mix(color, mix(vec3(0.78, 0.88, 0.95), vec3(0.5, 0.68, 0.8), crack * 0.6), shelf);

	vec2 p = abs(UV);
	float d = max(p.y, p.x * 0.866 + p.y * 0.5);
	float w = max(fwidth(d), 0.004);
	color = mix(color, grid.rgb, smoothstep(0.866 - 0.012 - w * 1.6, 0.862, d) * grid_strength * 0.7);

	ALBEDO = color;
	NORMAL = mix(vn, normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz), shelf);
	ROUGHNESS = mix(0.12, 0.5, max(white, shelf));
	SPECULAR = 0.6;
	ALPHA = clamp(max(mix(0.45, 0.78, smoothstep(0.0, 0.7, depth)) + fresnel * 0.2, max(white * 0.9, shelf * 0.95)), 0.0, 1.0);
}
