shader_type spatial;
render_mode cull_disabled;

uniform sampler2D base_map : source_color, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness = 0.9;
uniform float metalness = 0.0;
uniform int levels = 5;
uniform float softness = 0.15;
uniform float blend_amount = 0.85;
uniform float offset_light = 0.0;
uniform float shadow_strength = 0.65;
uniform vec4 shadow_tint : source_color = vec4(0.48, 0.56, 0.72, 1.0);
uniform float shine = 0.3;
uniform float highlight_width = 0.25;
uniform float texture_weight = 1.0;
uniform float saturation = 1.0;

void fragment() {
	vec3 base = tint.rgb * mix(vec3(1.0), texture(base_map, UV).rgb, texture_weight);
	float gray = dot(base, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = max(mix(vec3(gray), base, saturation), vec3(0.0));
	ROUGHNESS = roughness;
	METALLIC = metalness;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}

void light() {
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	float steps = float(levels - 1);
	float x = clamp(ndl + offset_light, 0.0, 1.0) * steps;
	float w = max(0.001, softness * 0.5);
	float band = (floor(x) + smoothstep(0.5 - w, 0.5 + w, fract(x))) / steps;
	float shade = mix(ndl, band, blend_amount);
	vec3 tone = mix(vec3(1.0), shadow_tint.rgb, shadow_strength * (1.0 - shade));
	// 保留连续距离衰减和遮挡，避免提灯周围出现同心色带。
	vec3 energy = LIGHT_COLOR * ATTENUATION / PI;
	DIFFUSE_LIGHT += energy * tone * shade * (1.0 - METALLIC);
	float nh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float edge = 0.999 - highlight_width * 0.32;
	float spec = smoothstep(edge - 0.02, edge, nh) * ndl * shine;
	SPECULAR_LIGHT += energy * spec * mix(vec3(0.12), ALBEDO, METALLIC) * (1.0 - ROUGHNESS * 0.8);
}
