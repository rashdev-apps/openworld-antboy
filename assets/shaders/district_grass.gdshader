shader_type spatial;
render_mode cull_disabled;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float strength = max(0.0, VERTEX.y);
	VERTEX.x += sin(TIME * 1.7 + world.x * 0.70 + world.z * 0.34) * strength * 0.14;
	VERTEX.z += cos(TIME * 1.3 + world.z * 0.62) * strength * 0.09;
}

void fragment() {
	ALBEDO = vec3(0.28, 0.47, 0.15);
	ROUGHNESS = 0.94;
}
