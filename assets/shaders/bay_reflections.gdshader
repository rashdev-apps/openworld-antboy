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
	vec3 ceiling = vec3(0.135, 0.155, 0.19) * max(direction.y, 0.0);
	float key = softbox(direction, normalize(vec3(0.66, 0.62, -0.68)), 0.35, 0.23);
	float rim = softbox(direction, normalize(vec3(-0.42, 0.55, 0.77)), 0.48, 0.20);
	COLOR = vec3(0.065, 0.079, 0.102) + ceiling
		+ key * vec3(2.35, 2.12, 1.77)
		+ rim * vec3(0.65, 1.21, 1.92);
}
