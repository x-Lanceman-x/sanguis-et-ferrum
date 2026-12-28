// Waterfalls. UV.x runs across, UV.y down in hex units; COLOR.a fades it out below the board's edge.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec4 shallow : source_color;
uniform vec4 foam : source_color;

void fragment() {
	float fast = texture(noise, vec2(UV.x * 0.55, UV.y * 0.16 - TIME * 0.42)).r;
	float slow = texture(noise, vec2(UV.x * 0.23 + 0.4, UV.y * 0.09 - TIME * 0.27)).r;
	float streak = smoothstep(0.38, 0.66, fast * 0.6 + slow * 0.4);
	ALBEDO = mix(shallow.rgb * 0.9, foam.rgb, 0.3 + 0.7 * streak);
	float side = 1.0 - smoothstep(0.55 + 0.4 * slow, 1.0, abs(UV.x * 2.0 - 1.0));
	ALPHA = side * COLOR.a * (0.62 + 0.38 * streak);
	ROUGHNESS = 0.35;
}
