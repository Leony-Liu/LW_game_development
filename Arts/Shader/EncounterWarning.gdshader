shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float fill_progress : hint_range(0.0, 1.0) = 0.0;
uniform vec3 yellow : source_color = vec3(1.0, 0.8, 0.08);
uniform vec3 red : source_color = vec3(1.0, 0.08, 0.03);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	// 圆点和笔画共用自下而上的硬分界。
	vec2 p = vec2((UV.x - 0.5) * 0.5, 1.0 - UV.y);
	float dot_dist = length(p - vec2(0.0, 0.17)) - 0.10;
	float stem = max(abs(p.x) - (0.055 + 0.07 * p.y), abs(p.y - 0.635) - 0.295);
	float d = min(dot_dist, stem);
	if (d > 0.055) discard;
	vec3 ink = p.y <= mix(0.07, 0.93, fill_progress) ? red : yellow;
	ALBEDO = d > 0.0 ? vec3(0.004) : ink;
}
