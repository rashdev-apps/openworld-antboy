shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

void fragment() {
	vec2 center = (UV - vec2(0.5)) * 2.0;
	float radius = length(center);
	float angle = atan(center.y, center.x);
	float band = smoothstep(0.17, 0.31, radius) * (1.0 - smoothstep(0.92, 1.0, radius));
	float streak = 0.48 + 0.52 * pow(0.5 + 0.5 * sin(angle * 4.0 - radius * 7.0 + TIME * 52.0), 5.0);
	float paint = smoothstep(0.81, 0.86, radius) * (1.0 - smoothstep(0.92, 0.96, radius));
	ALBEDO = mix(vec3(0.16, 0.19, 0.22), vec3(0.7, 0.73, 0.67), paint);
	ALPHA = band * streak * (0.27 + paint * 0.27);
}
