shader_type canvas_item;
render_mode unshaded;

uniform sampler2D background : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float influence = 0.72;
uniform float floor_light = 0.19;
uniform float warmth = 0.9;
uniform float power = 1.0;

void fragment() {
	// 低频背景亮度避免砖缝和描边直接投到手上。
	vec3 ambient = textureLod(background, SCREEN_UV, 7.0).rgb;
	float lum = dot(ambient, vec3(0.2126, 0.7152, 0.0722));
	float light = mix(floor_light, 1.05, smoothstep(0.0, 0.19, lum));
	vec2 pixel = UV * vec2(1024.0, 1536.0);
	float reach = 1.0 - smoothstep(80.0, 940.0, distance(pixel, vec2(722.0, 1060.0)));
	float bounce = power * warmth * reach;
	COLOR.rgb *= vec3(mix(1.0, light, influence)) + bounce * vec3(0.95, 0.49, 0.13);
	COLOR.rgb += bounce * vec3(0.095, 0.036, 0.004) * smoothstep(0.01, 0.13, COLOR.r);
}
