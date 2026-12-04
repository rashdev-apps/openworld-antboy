shader_type sky;

float softbox(vec3 direction, vec3 axis, float width, float height) {
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), axis));
	vec3 up = cross(axis, right);
	float depth = max(dot(direction, axis), 0.0);
	float horizontal = abs(dot(direction, right));
	float vertical = abs(dot(direction, up));
	return smoothstep(0.0, 0.4, depth)
		* (1.0 - smoothstep(width * 0.75, width, horizontal))
		* (1.0 - smoothstep(height * 0.65, height, vertical));
}

void sky() {
	vec3 direction = EYEDIR;
	float up_factor = smoothstep(-0.25, 0.75, direction.y);
	vec3 floor_bounce = vec3(0.20, 0.23, 0.28);
	vec3 ceiling = vec3(0.36, 0.42, 0.50);
	vec3 base = mix(floor_bounce, ceiling, up_factor);
	float key = softbox(direction, normalize(vec3(0.66, 0.58, -0.64)), 0.58, 0.42);
	float rim = softbox(direction, normalize(vec3(-0.46, 0.52, 0.74)), 0.65, 0.36);
	float fill = softbox(direction, normalize(vec3(-0.62, 0.28, -0.58)), 0.70, 0.45);
	COLOR = base
		+ key * vec3(0.55, 0.52, 0.46)
		+ rim * vec3(0.28, 0.40, 0.58)
		+ fill * vec3(0.24, 0.28, 0.34);
}
