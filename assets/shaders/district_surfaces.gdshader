shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D material_atlas : source_color, filter_linear_mipmap;
uniform float finish_roughness : hint_range(0.0, 1.0) = 0.82;

varying flat vec2 atlas_tile;

void vertex() {
	atlas_tile = floor(clamp(UV2, vec2(0.0), vec2(0.99)) * vec2(4.0, 2.0));
}

void fragment() {
	vec2 scale = vec2(0.1875, 0.375);
	vec2 uv_dx = dFdx(UV);
	vec2 uv_dy = dFdy(UV);
	float footprint = max(length(uv_dx), length(uv_dy));
	vec2 atlas_uv = (atlas_tile + 0.125) * vec2(0.25, 0.5) + fract(UV) * scale;
	float blend = (1.0 - smoothstep(0.07, 0.4, footprint))
		* (1.0 - smoothstep(42.0, 90.0, -VERTEX.z));
	float detail = 0.48;
	if (blend > 0.001) {
		detail = textureGrad(material_atlas, atlas_uv, uv_dx * scale, uv_dy * scale).r;
	}
	ALBEDO = COLOR.rgb * mix(1.0, clamp(0.65 + detail * 0.72, 0.65, 1.33), blend);
	ROUGHNESS = clamp(finish_roughness + (0.48 - detail) * blend * 0.20, 0.18, 1.0);
	SPECULAR = 0.38;
}
