shader_type spatial;
render_mode specular_schlick_ggx;

uniform vec4 deep_color : source_color = vec4(0.02, 0.08, 0.15, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.05, 0.18, 0.26, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.72, 0.48, 0.30, 1.0);
uniform float wave_speed = 0.65;

void fragment() {
	vec2 uv = UV * 110.0;
	float w1 = sin(uv.x * 1.5 + TIME * wave_speed) * cos(uv.y * 1.3 - TIME * wave_speed * 0.8);
	float w2 = sin((uv.x - uv.y) * 2.8 - TIME * wave_speed * 1.3) * 0.5;
	float w3 = cos((uv.x * 0.8 + uv.y * 2.2) + TIME * wave_speed * 1.0) * 0.35;
	float wave = (w1 + w2 + w3) * 0.33;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 water_col = mix(deep_color.rgb, shallow_color.rgb, clamp(wave * 0.5 + 0.5, 0.0, 1.0));
	ALBEDO = mix(water_col, sky_tint.rgb, clamp(fresnel * 0.55, 0.0, 0.62));
	ROUGHNESS = 0.12 + abs(wave) * 0.08;
	METALLIC = 0.18;
	SPECULAR = 0.85;
	NORMAL_MAP = normalize(vec3(wave * 0.16 + 0.5, (w2 - w3) * 0.16 + 0.5, 1.0));
}
