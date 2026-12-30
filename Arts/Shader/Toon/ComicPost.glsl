#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0, rgba16f) uniform restrict writeonly image2D target;
layout(set = 0, binding = 1) uniform sampler2D scene;
layout(set = 0, binding = 2) uniform sampler2D depth_map;
layout(set = 0, binding = 3) uniform sampler2D normals;
layout(push_constant, std430) uniform Params {
	vec4 ink;       // linear RGB, opacity
	vec4 edges;     // radius, depth, normal, luminance
	vec4 fade;      // distance, wobble, projection z, projection w
	vec4 bands;     // steps, mix, softness, chroma steps
	vec4 protect;   // blacks, whites, grade mix, saturation
	vec4 shadows;   // RGB, exposure
	vec4 lights;    // RGB, contrast
	vec4 mids;      // RGB, balance
} p;

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// Forward+ reverse Z: reconstruct positive camera distance.
float distance_at(ivec2 at) {
	float z = texelFetch(depth_map, at, 0).r;
	return abs(p.fade.w) / max(abs(z + p.fade.z), 1e-7);
}

vec3 normal_at(ivec2 at) {
	vec3 n = texelFetch(normals, at, 0).xyz * 2.0 - 1.0;
	return n * inversesqrt(max(dot(n, n), 1e-6));
}

float edge_mask(ivec2 at, ivec2 size, float y) {
	float z = distance_at(at);
	float fade = 1.0 - smoothstep(p.fade.x * 0.14, p.fade.x, z);
	if (fade <= 0.0) return 0.0;
	vec3 n = normal_at(at);
	float wave = sin(at.x * 0.13 + at.y * 0.07) * cos(at.y * 0.14 - at.x * 0.04);
	int r = max(1, int(round(p.edges.x + p.fade.y * wave * 1.5)));
	const ivec2 dirs[4] = ivec2[](ivec2(1,0), ivec2(0,1), ivec2(-1,0), ivec2(0,-1));
	vec3 delta = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		ivec2 q = clamp(at + dirs[i] * r, ivec2(0), size - 1);
		float dz = (distance_at(q) - z) / max(z, 0.01);
		float dn = 1.0 - dot(n, normal_at(q));
		float dy = sqrt(max(luma(texelFetch(scene, q, 0).rgb), 0.0)) - sqrt(y);
		// Keep the stroke on the foreground and on the darker side of a light boundary.
		delta = max(delta, vec3(dz, dn, dy));
	}
	vec3 sensitivity = p.edges.yzw;
	vec3 threshold = mix(vec3(0.32, 1.5, 0.42), vec3(0.005, 0.03, 0.015), sqrt(sensitivity));
	vec3 strokes = smoothstep(threshold * 0.65, threshold, delta) * smoothstep(vec3(0), vec3(0.08), sensitivity);
	float detail = max(strokes.y, strokes.z) * mix(0.35, 1.0, fade);
	return max(strokes.x, detail) * fade * (1.0 - p.fade.y * (0.5 + 0.5 * wave) * 0.28);
}

vec3 quantize(vec3 c, float count) {
	vec3 v = c * (count - 1.0);
	float w = max(0.001, 0.5 * p.bands.z);
	return (floor(v) + smoothstep(vec3(0.5 - w), vec3(0.5 + w), fract(v))) / (count - 1.0);
}

vec3 posterize(vec3 c, float y) {
	// Expand the lower part of the HDR range before quantizing the dungeon.
	float level = pow(y, 0.3333333);
	float target_y = quantize(vec3(level), p.bands.x).x;
	vec3 band_color = c * (target_y * target_y * target_y / max(y, 1e-6));
	vec3 rgb = quantize(sqrt(band_color), p.bands.w);
	float mask = 1.0 - p.protect.x * (1.0 - smoothstep(0.001, 0.025, y));
	mask *= 1.0 - p.protect.y * smoothstep(0.22, 1.0, y);
	return mix(c, mix(band_color, rgb * rgb, 0.52), mask * p.bands.y);
}

vec3 grade(vec3 c) {
	vec3 exposed = c * exp2(p.shadows.w);
	float y = max(luma(exposed), 1e-6);
	float tone = sqrt(y) + p.mids.w;
	vec3 palette = mix(p.shadows.rgb, p.mids.rgb, smoothstep(0.07, 0.29, tone));
	palette = mix(palette, p.lights.rgb, smoothstep(0.29, 0.64, tone));
	vec3 color = mix(vec3(y), exposed, p.protect.w);
	vec3 tinted = mix(color, y * palette / max(luma(palette), 0.01), 0.48);
	tinted *= pow(max(y / 0.09, 0.0001), p.lights.w - 1.0);
	return mix(c, max(tinted, vec3(0.0)), p.protect.z);
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(target);
	if (any(greaterThanEqual(at, size))) return;
	vec4 src = texelFetch(scene, at, 0);
	if (p.edges.x < 0.0) { imageStore(target, at, src); return; }
	vec3 c = max(src.rgb, vec3(0.0));
	float y = luma(c);
	if (p.bands.y > 0.0) c = posterize(c, y);
	if (p.protect.z > 0.0) c = grade(c);
	if (p.ink.w > 0.0) c = mix(c, p.ink.rgb, edge_mask(at, size, y) * p.ink.w);
	imageStore(target, at, vec4(c, src.a));
}
