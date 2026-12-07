shader_type sky;

uniform vec3 sun_direction = vec3(0.55, 0.72, -0.42);
uniform float daylight : hint_range(0.0, 1.0) = 1.0;
uniform float twilight : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.15;
uniform bool lightweight = false;

float grain(vec2 seed) {
	return fract(sin(dot(seed, vec2(31.37, 97.19))) * 43758.54);
}

float cloud_shape(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	float lower = mix(grain(i), grain(i + vec2(1.0, 0.0)), f.x);
	float upper = mix(grain(i + vec2(0.0, 1.0)), grain(i + vec2(1.0, 1.0)), f.x);
	return mix(lower, upper, f.y);
}

void sky() {
	vec3 direction = EYEDIR;
	float horizon = pow(1.0 - clamp(direction.y, 0.0, 1.0), 2.4);
	vec3 deep_night = vec3(0.05, 0.09, 0.18);
	vec3 top = mix(deep_night, vec3(0.13, 0.34, 0.67), daylight);
	vec3 edge = mix(vec3(0.14, 0.21, 0.34), vec3(0.66, 0.79, 0.90), daylight);
	float toward_sun = max(dot(direction, sun_direction), 0.0);
	edge = mix(edge, vec3(0.95, 0.44, 0.23), twilight * (0.35 + 0.6 * pow(toward_sun, 3.0)));
	vec3 sky_color = mix(top, edge, horizon);
	float ground_fade = 1.0 - smoothstep(-0.45, 0.0, direction.y);
	vec3 ground_bounce = mix(vec3(0.14, 0.17, 0.24), vec3(0.40, 0.41, 0.39), daylight);
	sky_color = mix(sky_color, ground_bounce, ground_fade);
	if (!AT_CUBEMAP_PASS) {
		vec2 cloud_uv = direction.xz / max(0.19, direction.y + 0.24);
		float shape = cloud_shape(cloud_uv * 2.8);
		if (!lightweight) {
			shape = mix(shape, cloud_shape(cloud_uv * 7.7 + vec2(0.4, -1.7)), 0.37);
		}
		float clouds = smoothstep(0.63 - cloud_cover * 0.28, 0.79 - cloud_cover * 0.19, shape);
		clouds *= smoothstep(-0.04, 0.28, direction.y);
		vec3 vapor = mix(vec3(0.085, 0.105, 0.16), vec3(0.80, 0.85, 0.90), daylight);
		sky_color = mix(sky_color, vapor, clouds * (0.28 + cloud_cover * 0.59));
		float star = step(0.9982, grain(floor(SKY_COORDS * vec2(1078.0, 590.0))));
		sky_color += star * smoothstep(0.16, 0.42, direction.y) * (1.0 - daylight) * (1.0 - clouds) * 0.67;
		float sun = smoothstep(0.99835, 0.9992, toward_sun);
		float moon = smoothstep(0.99931, 0.99965, dot(direction, -sun_direction));
		sky_color += vec3(1.0, 0.7, 0.39) * (sun * 1.8 + pow(toward_sun, 22.0) * 0.18)
			* smoothstep(-0.04, 0.04, sun_direction.y) * (1.0 - cloud_cover * 0.7);
		sky_color += vec3(0.5, 0.69, 0.95) * moon * (1.0 - daylight) * (1.0 - cloud_cover * 0.62);
	}
	COLOR = sky_color;
}
