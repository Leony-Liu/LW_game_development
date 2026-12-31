shader_type canvas_item;
render_mode unshaded;

group_uniforms Mode;
uniform int mode : hint_range(0, 5, 1) = 0;
group_uniforms;

group_uniforms PanelStyle;
uniform float background_alpha : hint_range(0.00, 1.00, 0.01) = 0.92;
uniform float border_width : hint_range(0.00, 4.00, 0.01) = 1.00;
uniform float border_alpha : hint_range(0.00, 1.00, 0.01) = 0.45;
uniform float inner_margin : hint_range(0.00, 16.00, 0.50) = 5.00;
uniform float corner_length : hint_range(2.00, 32.00, 0.50) = 12.00;
uniform float corner_width : hint_range(0.50, 5.00, 0.50) = 2.00;
uniform float corner_cut : hint_range(0.00, 16.00, 0.50) = 4.00;
uniform float edge_erosion : hint_range(0.00, 0.40, 0.01) = 0.12;
uniform float edge_jitter : hint_range(0.00, 3.00, 0.10) = 0.80;
uniform float corner_alpha : hint_range(0.00, 1.00, 0.01) = 0.80;
group_uniforms;

group_uniforms Palette;
uniform vec4 ink_black : source_color = vec4(0.031373, 0.039216, 0.047059, 1.0);
uniform vec4 charcoal : source_color = vec4(0.078431, 0.090196, 0.101961, 1.0);
uniform vec4 bone : source_color = vec4(0.894118, 0.913725, 0.847059, 1.0);
uniform vec4 brass : source_color = vec4(0.619608, 0.458824, 0.247059, 1.0);
uniform vec4 rust : source_color = vec4(0.478431, 0.172549, 0.149020, 1.0);
uniform sampler2D brush_mask : repeat_disable, filter_linear, hint_default_white;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap, hint_default_white;
group_uniforms;

instance uniform vec2 control_size = vec2(200.0, 80.0);
instance uniform float hover_amount = 0.0;
instance uniform float pressed_amount = 0.0;
instance uniform float selected_amount = 0.0;
instance uniform float disabled_amount = 0.0;
instance uniform float seed_offset = 0.0;

vec4 panel_over(vec4 under, vec4 over_col) {
	float a = clamp(over_col.a + under.a * (1.0 - over_col.a), 0.0, 1.0);
	vec3 rgb = (over_col.rgb * over_col.a + under.rgb * under.a * (1.0 - over_col.a)) / max(a, 0.0001);
	return vec4(rgb, a);
}

float sd_box_cut(vec2 p, vec2 half_sz, float cut) {
	vec2 q = abs(p);
	float box_d = max(q.x - half_sz.x, q.y - half_sz.y);
	float diag_d = (q.x + q.y - (half_sz.x + half_sz.y - cut)) * 0.70710678;
	return max(box_d, diag_d);
}

float blade_mask(vec2 p, vec2 a, vec2 b, float hw_base, float n_edge) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float u = dot(pa, ba) / max(dot(ba, ba), 0.0001);
	if (u < 0.0 || u > 1.0) {
		return 0.0;
	}
	float perp = length(pa - ba * u);
	float taper = pow(max(sin(u * 3.14159265), 0.0), 0.7);
	float hw = max(hw_base * taper, 0.15);
	if (textureSize(brush_mask, 0).x > 8) {
		float dist = dot(pa, normalize(vec2(-ba.y, ba.x)));
		float ink = textureLod(brush_mask, vec2(0.1 + 0.83 * u, 0.5 + dist / (3.2 * hw)), 0.0).a;
		float filament = 1.0 - smoothstep(0.18, 0.72, abs(dist - hw * 1.7 - 0.8));
		float notch = smoothstep(0.35, 0.65, u) * (1.0 - smoothstep(0.0, 0.85, abs(dist + 0.48 * hw)));
		return max(ink * (1.0 - notch), filament * 0.75) * (0.88 + n_edge * 0.12);
	}
	return (1.0 - smoothstep(hw * 0.6, hw + 0.35, perp)) * (0.82 + 0.18 * n_edge);
}

void fragment() {
	if (control_size.x < 0.5 || control_size.y < 0.5) {
		COLOR = vec4(0.0);
	} else {
		vec2 sz = control_size;
		vec2 p = UV * sz;
		vec2 sd = vec2(fract(seed_offset * 0.113 + 0.21), fract(seed_offset * 0.271 + 0.61)) * 5.7;
		float n_edge = textureLod(noise_tex, vec2(UV.x * 0.9 + UV.y * 0.15, UV.y * 0.35) + sd * 0.11, 0.0).r;
		float n_fine = textureLod(noise_tex, vec2(UV.x * 1.4, UV.y * 0.6) + sd * 0.37, 0.0).r;

		bool painted = textureSize(brush_mask, 0).x > 8;
		float dis_alpha = 1.0 - clamp(disabled_amount, 0.0, 1.0) * 0.60;
		float hov = clamp(hover_amount, 0.0, 1.0);
		float press = clamp(pressed_amount, 0.0, 1.0);
		float short_s = min(sz.x, sz.y);
		vec4 col = vec4(0.0);

		if (mode == 0 || mode == 1 || mode == 4) {
			float im = clamp(inner_margin, 0.0, short_s * 0.3);
			float cut = min(corner_cut, short_s * 0.22);
			vec2 half_inner = max(sz * 0.5 - vec2(im), vec2(1.0));
			float jag = (n_edge - 0.5) * edge_jitter * 2.0 + (n_fine - 0.5) * edge_jitter;
			float d_in = sd_box_cut(p - sz * 0.5 + vec2(jag * 0.45, -jag * 0.35), half_inner, cut);

			float bg_d = sd_box_cut(p - sz * 0.5, sz * 0.5, cut);
			float bg_mask = 1.0 - smoothstep(-0.6, 0.6, bg_d);
			float bg_a = background_alpha * (0.97 + 0.03 * n_fine);
			col = vec4(charcoal.rgb, bg_a * bg_mask);

			if (border_width > 0.01) {
				float bw = border_width * (0.78 + 0.44 * n_edge);
				float line = 1.0 - smoothstep(max(bw - 0.45, 0.05), bw + 0.55, abs(d_in));
				float wear = mix(0.58, 1.0, smoothstep(0.20, 0.48, n_fine));
				if (painted) {
					vec2 reach = min(UV, vec2(1.0) - UV);
					float arm = min(p.y, sz.y - p.y) < min(p.x, sz.x - p.x) ? reach.x : reach.y;
					float tip = 1.0 - smoothstep(0.065, 0.29, arm);
					wear *= tip * texture(brush_mask, vec2(arm * 2.5 + 0.16, 0.5 + d_in / max(3.1 * bw * tip, 0.1))).a;
				}
				float b_a = border_alpha * line * wear * (1.0 + 0.12 * hov);
				col = panel_over(col, vec4(brass.rgb, clamp(b_a, 0.0, 1.0)));
			}

			if (corner_alpha > 0.005 && mode != 1) {
				float clen = min(corner_length, short_s * 0.30);
				float cw = max(corner_width * 0.5, 0.55);
				vec2 local_c = (sz * 0.5 - vec2(1.5)) - abs(p - sz * 0.5);
				float in_range = step(-0.6, local_c.x) * step(local_c.x, clen) * step(-0.6, local_c.y) * step(local_c.y, clen);
				float arm_h = (1.0 - smoothstep(cw * 0.6, cw + 0.3, abs(local_c.y))) * (1.0 - smoothstep(clen * 0.78, clen, local_c.x));
				float arm_v = (1.0 - smoothstep(cw * 0.6, cw + 0.3, abs(local_c.x))) * (1.0 - smoothstep(clen * 0.78, clen, local_c.y));
				if (painted) {
					float rail_width = max(0.5, cw * 1.6);
					float square = max(abs(local_c.x - 4.0), abs(local_c.y - 4.0));
					float rivet = 1.0 - smoothstep(0.35, 1.05, abs(square - 2.7));
					arm_h = max(rivet, (1.0 - smoothstep(rail_width, rail_width + 0.5, abs(local_c.y - 4.0))) * step(7.0, local_c.x));
					arm_v = (1.0 - smoothstep(rail_width, rail_width + 0.5, abs(local_c.x - 4.0))) * step(7.0, local_c.y);
				}
				float corner_m = max(arm_h, arm_v) * in_range * (0.85 + 0.15 * n_fine);
				col = panel_over(col, vec4(brass.rgb, clamp(corner_m * corner_alpha, 0.0, 1.0)));
			}
		} else if (mode == 2) {
			if (press > 0.01) {
				float cut = min(corner_cut, short_s * 0.22);
				float bg_d = sd_box_cut(p - sz * 0.5, sz * 0.5, cut);
				float bg_m = 1.0 - smoothstep(-0.5, 0.5, bg_d);
				vec4 p_bg = vec4(charcoal.rgb, clamp(bg_m * max(background_alpha, 0.92) * press, 0.0, 1.0));
				float slash_l = painted ? min(sz.x * 0.32, sz.y * 1.35) : min(sz.x * 0.12, 24.0);
				float ang = radians(painted ? -40.0 : 36.0);
				vec2 dir = vec2(cos(ang), sin(ang));
				vec2 c1 = vec2(sz.x * 0.13, sz.y * 0.25);
				vec2 c2 = vec2(sz.x * 0.87, sz.y * 0.75);
				float hw = clamp(short_s * 0.032, 1.3, 2.6);
				if (painted) {
					c1 = vec2(sz.x * 0.14, sz.y * 0.46);
					c2 = vec2(sz.x * 0.86, sz.y * 0.80);
					hw *= 1.65;
				}
				float s1 = blade_mask(p, c1 - dir * slash_l * 0.5, c1 + dir * slash_l * 0.5, hw, n_edge);
				float secondary = painted ? 0.62 : 1.0;
				float s2 = blade_mask(p, c2 - dir * slash_l * 0.5 * secondary, c2 + dir * slash_l * 0.5 * secondary, hw * secondary, n_edge);
				if (painted) {
					float rail = min(p.y, sz.y - p.y);
					float u = UV.y < 0.5 ? UV.x : 1.0 - UV.x;
					float hair = texture(brush_mask, vec2(u * 1.22, (rail - 0.5) / 3.5)).a;
					s1 = max(s1, hair * (1.0 - smoothstep(0.34, 0.8, u)));
				}
				p_bg = panel_over(p_bg, vec4(bone.rgb, clamp(max(s1, s2) * press * 0.94, 0.0, 1.0)));
				col = p_bg;
			}

			float clen = min(min(corner_length, 10.0), short_s * 0.25);
			float cw = max(corner_width * 0.5, 0.75);
			vec2 local_c = (sz * 0.5 - vec2(2.0)) - abs(p - sz * 0.5);
			float in_range = step(-0.6, local_c.x) * step(local_c.x, clen) * step(-0.6, local_c.y) * step(local_c.y, clen);
			float arm_h = (1.0 - smoothstep(cw * 0.65, cw + 0.3, abs(local_c.y))) * (1.0 - smoothstep(clen * 0.72, clen, local_c.x));
			float arm_v = (1.0 - smoothstep(cw * 0.65, cw + 0.3, abs(local_c.x))) * (1.0 - smoothstep(clen * 0.72, clen, local_c.y));
			float sel_v = clamp(selected_amount, 0.0, 1.0) * (1.0 - step(0.01, press));
			if (sel_v > 0.005) {
				float cut_s = min(corner_cut, short_s * 0.22);
				float bg_sd = sd_box_cut(p - sz * 0.5, sz * 0.5, cut_s);
				float bg_mask_s = 1.0 - smoothstep(-0.5, 0.5, bg_sd);
				float inner_sd = abs(sd_box_cut(p - sz * 0.5, max(sz * 0.5 - vec2(3.0), vec2(0.5)), cut_s));
				float inner_line = 1.0 - smoothstep(0.4, 1.3, inner_sd);
				vec4 s_bg = vec4(mix(charcoal.rgb, brass.rgb, 0.16), bg_mask_s * 0.88 * sel_v);
				s_bg = panel_over(s_bg, vec4(brass.rgb, inner_line * 0.62 * sel_v));
				col = panel_over(s_bg, col);
			}

			float corners = max(arm_h, arm_v) * in_range * (0.88 + 0.12 * n_fine);
			if (painted) {
				float arm = max(local_c.x, local_c.y);
				float width = cw * (0.4 + 2.3 * pow(clamp(1.0 - arm / clen, 0.0, 1.0), 1.8));
				corners = in_range * (1.0 - smoothstep(width - 0.35, width + 0.5, min(local_c.x, local_c.y))) * (0.82 + 0.18 * n_fine);
			}
			vec3 corner_rgb = mix(brass.rgb, bone.rgb, hov * 0.35);
			col = panel_over(col, vec4(corner_rgb, clamp(corners * max(corner_alpha, 0.9), 0.0, 1.0)));
			col.a *= dis_alpha;
		} else if (mode == 3) {
			float im = clamp(inner_margin, 1.0, short_s * 0.25);
			float cut = min(corner_cut, short_s * 0.2);
			float bg_d = sd_box_cut(p - sz * 0.5, sz * 0.5, cut);
			float bg_m = 1.0 - smoothstep(-0.5, 0.5, bg_d);
			col = vec4(charcoal.rgb, background_alpha * bg_m);
			float b_d = abs(sd_box_cut(p - sz * 0.5, max(sz * 0.5 - vec2(im), vec2(0.5)), cut));
			float bw = border_width * (0.75 + 0.5 * n_edge);
			float line = 1.0 - smoothstep(bw * 0.8, bw + 0.5, b_d);
			float rough_edge = mix(0.62, 1.0, smoothstep(0.22, 0.52, n_fine));
			col = panel_over(col, vec4(brass.rgb, clamp(line * rough_edge * border_alpha, 0.0, 1.0)));
			float clen = min(corner_length, short_s * 0.28);
			float cw = max(corner_width * 0.55, 0.8);
			vec2 local_c = (sz * 0.5 - vec2(1.5)) - abs(p - sz * 0.5);
			float line_x = (1.0 - smoothstep(cw, cw + 0.6, abs(local_c.y))) * step(-0.5, local_c.x) * step(local_c.x, clen) * (1.0 - smoothstep(clen * 0.7, clen, local_c.x));
			float line_y = (1.0 - smoothstep(cw, cw + 0.6, abs(local_c.x))) * step(-0.5, local_c.y) * step(local_c.y, clen) * (1.0 - smoothstep(clen * 0.7, clen, local_c.y));
			float cm = max(line_x, line_y);
			col = panel_over(col, vec4(brass.rgb, clamp(cm * corner_alpha * (0.85 + 0.15 * n_edge), 0.0, 1.0)));
			col.a *= dis_alpha;
		} else if (mode == 5) {
			float tip_zone = clamp(min(p.x, sz.x - p.x) / max(sz.x * 0.06, 4.0), 0.0, 1.0);
			float taper = pow(tip_zone, 0.35);
			float dy = abs(p.y - sz.y * 0.5) / max(sz.y * 0.5, 1.0);
			float edge_n = (n_edge - 0.5) * edge_erosion * 1.6 + (n_fine - 0.5) * edge_erosion * 0.8;
			float outer_band = 1.0 - smoothstep(0.92 + edge_n, 1.02 + edge_n, dy);
			float outer_a = outer_band * mix(0.50, 1.0, taper) * (0.84 + 0.16 * n_fine);

			float sx_in = smoothstep(sz.x * 0.11 + edge_n * 6.0, sz.x * 0.14 + edge_n * 6.0, p.x) * (1.0 - smoothstep(sz.x * 0.86 + edge_n * 6.0, sz.x * 0.89 + edge_n * 6.0, p.x));
			float sy_in = smoothstep(sz.y * 0.13 + edge_n * 4.0, sz.y * 0.21 + edge_n * 4.0, p.y) * (1.0 - smoothstep(sz.y * 0.79 + edge_n * 4.0, sz.y * 0.87 + edge_n * 4.0, p.y));
			float safe_zone = sx_in * sy_in;
			vec3 brass_body = brass.rgb * (0.90 + 0.10 * n_fine);
			vec3 b_srgb = pow(max(brass.rgb, vec3(0.0)), vec3(1.0 / 2.2));
			vec3 n_srgb = pow(max(bone.rgb, vec3(0.0)), vec3(1.0 / 2.2));
			vec3 light_mix = pow(mix(b_srgb, n_srgb, 0.55), vec3(2.2));
			vec3 body_rgb = mix(brass_body, light_mix, safe_zone);
			float alpha_v = outer_a * mix(0.80, 0.97, safe_zone);
			if (painted) {
				float stamp = texture(brush_mask, vec2(0.08 + UV.x * 0.84, UV.y * 0.87 + 0.055)).a;
				body_rgb = mix(brass_body, light_mix, 0.70 + 0.22 * safe_zone);
				alpha_v = max(stamp, safe_zone) * 0.97;
			}
			col = vec4(body_rgb, clamp(alpha_v, 0.0, 1.0));
			col.a *= dis_alpha;
		}

		COLOR = vec4(pow(max(col.rgb, vec3(0.0)), vec3(1.0 / 2.2)), clamp(col.a, 0.0, 1.0));
	}
}
