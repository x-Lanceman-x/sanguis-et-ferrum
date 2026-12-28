// The board: ground on top, rock on the cliffs. COLOR.a is wet bank, UV the place in the hex (radius 1),
// UV2.x is 1 on cliffs and UV2.y how far the spot lies under water.
shader_type spatial;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 patch_color : source_color;
uniform vec4 bank : source_color;
uniform vec4 rock : source_color;
uniform vec4 rock_dark : source_color;
uniform vec4 grid : source_color;
uniform float grid_strength = 0.5;
uniform float ripple = 0.0;
uniform float sparkle = 0.0;
uniform float snow = 0.0;
varying vec3 wpos;
varying vec3 wn;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float bumps(vec2 p) {
	float h = texture(noise, p * 0.23).r * 0.6 + texture(noise, p * 0.91).r * 0.3 + texture(noise, p * 2.7).r * 0.1;
	if (ripple > 0.0) { // wind ripples
		float warp = texture(noise, p * 0.06).r * 7.0;
		h += ripple * 0.13 * sin(p.x * 13.0 + p.y * 7.0 + warp * 5.0) * smoothstep(0.35, 0.65, texture(noise, p * 0.05 + 0.3).r);
	}
	return h;
}

void fragment() {
	float big = texture(noise, wpos.xz * 0.045).r;
	float mid = texture(noise, wpos.xz * 0.21 + 0.37).r;
	float fine = texture(noise, wpos.xz * 1.35).r;
	float cliff = max(UV2.x, smoothstep(0.72, 0.5, wn.y) * (1.0 - step(0.001, UV2.y)));

	// --- ground
	vec3 top = mix(COLOR.rgb, patch_color.rgb * (0.6 + 0.4 * COLOR.g / max(patch_color.g, 0.01)), smoothstep(0.5, 0.72, mix(big, mid, 0.45)) * 0.6);
	top *= 0.72 + 0.56 * mix(mid, fine, 0.6);
	float shore = smoothstep(0.25, 0.75, COLOR.a + (mid - 0.5) * 0.5);
	top = mix(top, bank.rgb * (0.7 + 0.6 * fine), shore);
	if (UV2.y > 0.0) { // light dancing on the bed
		vec2 q = wpos.xz * 0.55;
		float a = texture(noise, q + TIME * 0.021).r;
		float b = texture(noise, q * 1.13 - TIME * 0.017).r;
		float web = pow(1.0 - abs(a - b) * 2.0, 14.0);
		top = top * (1.0 - 0.45 * UV2.y) + web * 0.22 * (1.0 - UV2.y);
	}

	// --- cliffs: layered rock
	vec2 along = vec2(wpos.x + wpos.z * 0.8, wpos.y);
	float grit = texture(noise, along * vec2(0.4, 0.9)).r * 0.65 + texture(noise, along * vec2(1.9, 3.3)).r * 0.35;
	float layer = texture(noise, vec2(0.13 + along.x * 0.015, wpos.y * 0.55 + (big - 0.5) * 0.25)).r;
	vec3 stone = mix(rock_dark.rgb, rock.rgb, smoothstep(0.32, 0.66, layer * 0.65 + grit * 0.35)) * (0.7 + 0.6 * grit);
	stone = mix(stone, patch_color.rgb, snow * smoothstep(0.52, 0.62, grit * 0.6 + layer * 0.4) * 0.75); // snow caught on ledges

	vec3 color = mix(top, stone, cliff);

	// --- hex outline, kept one or two pixels wide at any distance
	vec2 p = abs(UV);
	float d = max(p.y, p.x * 0.866 + p.y * 0.5);
	float w = max(fwidth(d), 0.004);
	float line = smoothstep(0.866 - 0.012 - w * 1.6, 0.866 - 0.004, d) * (1.0 - cliff);
	color = mix(color, grid.rgb, line * grid_strength);

	// --- drifting cloud shadows
	color *= 1.0 - 0.2 * smoothstep(0.52, 0.68, texture(noise, wpos.xz * 0.011 + vec2(TIME * 0.0016, TIME * 0.0007)).r);

	// --- small-scale relief
	const float e = 0.05;
	vec3 n = wn;
	if (cliff < 0.5) {
		float h = bumps(wpos.xz);
		n += vec3(h - bumps(wpos.xz + vec2(e, 0.0)), 0.0, h - bumps(wpos.xz + vec2(0.0, e))) * 1.5;
	} else {
		vec2 k = vec2(0.9, 1.7);
		float here = texture(noise, along * k).r;
		float up = texture(noise, (along + vec2(0.0, e)) * k).r;
		float across = texture(noise, (along + vec2(e, 0.0)) * k).r;
		n += vec3((here - across) * 2.0, (here - up) * 2.0, (here - across) * 2.0);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n), 0.0)).xyz);
	ALBEDO = color;
	ROUGHNESS = mix(0.95, 0.55, shore * 0.6);
	SPECULAR = 0.2 * (1.0 - cliff);
	if (sparkle > 0.0) {
		float g = texture(noise, wpos.xz * 5.3 + VIEW.xy * 0.35).r;
		EMISSION = vec3(0.75, 0.85, 1.0) * smoothstep(0.76, 0.84, g) * sparkle * 0.35 * (1.0 - cliff) * (1.0 - shore);
	}
}
