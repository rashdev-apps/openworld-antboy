shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform float strength : hint_range(0.0, 1.0) = 0.28;

void fragment() {
	vec2 offset = UV * 2.0 - 1.0;
	float radius = dot(offset, offset);
	ALBEDO = vec3(0.025, 0.035, 0.032);
	ALPHA = (1.0 - smoothstep(0.04, 1.0, radius)) * strength;
}
