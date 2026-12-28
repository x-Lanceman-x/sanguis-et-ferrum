// Trees, cacti, grass and stones: they sway, vary in colour, and gather snow on top.
shader_type spatial;
render_mode cull_disabled;
uniform float sway = 0.03;
uniform float snow = 0.0;
uniform float grass = 0.0; // blades are lit like the ground they stand on
varying float up;
varying vec3 spot;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float gust = sin(TIME * 1.4 + at.x * 0.7 + at.z * 0.5) + 0.5 * sin(TIME * 3.1 + at.x * 2.3);
	VERTEX.xz += vec2(0.8, 0.5) * gust * sway * VERTEX.y * VERTEX.y * 2.0;
	spot = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	float clump = 0.5 + 0.25 * sin(spot.x * 23.0 + spot.y * 17.0) + 0.25 * sin(spot.z * 27.0 - spot.y * 31.0);
	ALBEDO = mix(COLOR.rgb, vec3(0.88, 0.93, 0.98), snow * 0.92 * smoothstep(0.3, 0.75, (FRONT_FACING ? up : -up) * 0.75 + clump * 0.45));
	if (grass > 0.5) NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
}
