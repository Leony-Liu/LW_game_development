shader_type canvas_item;
render_mode unshaded;

group_uniforms Mode;
uniform int mode : hint_range(0, 5, 1) = 0;
group_uniforms;

group_uniforms Palette;
uniform vec4 ink_black : source_color = vec4(0.031373, 0.039216, 0.047059, 1.0);
uniform vec4 charcoal : source_color = vec4(0.078431, 0.090196, 0.101961, 1.0);
uniform vec4 bone : source_color = vec4(0.894118, 0.913725, 0.847059, 1.0);
uniform vec4 brass : source_color = vec4(0.619608, 0.458824, 0.247059, 1.0);
uniform vec4 rust : source_color = vec4(0.478431, 0.172549, 0.149020, 1.0);
uniform sampler2D brush_mask : repeat_disable, filter_linear, hint_default_white;
uniform sampler2D noise_tex : repeat_enable, filter_linear, hint_default_white;
uniform vec4 fill_color : source_color = vec4(0.619608, 0.458824, 0.247059, 1.0);
group_uniforms;

group_uniforms StrokeShape;
uniform float edge_erosion : hint_range(0.00, 0.60, 0.01) = 0.18;
uniform float edge_frequency : hint_range(0.10, 12.00, 0.10) = 2.50;
uniform float streak_scale_x : hint_range(0.10, 12.00, 0.10) = 2.00;
uniform float streak_scale_y : hint_range(1.00, 100.00, 0.10) = 32.00;
uniform float dry_threshold : hint_range(0.00, 1.00, 0.01) = 0.46;
uniform float dry_strength : hint_range(0.00, 0.80, 0.01) = 0.22;
uniform float tip_length : hint_range(0.00, 0.45, 0.01) = 0.14;
uniform float tip_power : hint_range(0.50, 4.00, 0.01) = 1.40;
uniform float core_protection : hint_range(0.00, 1.00, 0.01) = 0.62;
uniform float border_width : hint_range(0.00, 5.00, 0.01) = 1.50;
uniform float diamond_size : hint_range(0.00, 20.00, 0.50) = 6.00;
uniform float rough_front : hint_range(0.00, 0.15, 0.01) = 0.035;
group_uniforms;

instance uniform vec2 control_size = vec2(100.0, 10.0);
instance uniform float progress = 1.0;
instance uniform float buffered_progress = 0.0;
instance uniform float reveal = 1.0;
instance uniform float hover_amount = 0.0;
instance uniform float seed_offset = 0.0;
instance uniform vec4 fill_tint = vec4(1.0, 1.0, 1.0, 0.0);
instance uniform vec4 empty_tint = vec4(1.0, 1.0, 1.0, 0.0);
instance uniform float alert_amount = 0.0;
instance uniform float split_ratio = 0.0;
instance uniform float outline_px = 0.0;
instance uniform float diamond_amount = 0.0;

vec3 ink_lin(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 ink_srgb(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

vec2 ink_seed() {
	return vec2(fract(seed_offset * 0.137 + 0.17), fract(seed_offset * 0.291 + 0.53)) * 3.17;
}

vec4 over(vec4 under, vec4 over_col) {
	float a = clamp(over_col.a + under.a * (1.0 - over_col.a), 0.0, 1.0);
	vec3 rgb = (over_col.rgb * over_col.a + under.rgb * under.a * (1.0 - over_col.a)) / max(a, 0.0001);
	return vec4(rgb, a);
}

void fragment() {
	if (control_size.x < 0.5 || control_size.y < 0.5) {
		COLOR = vec4(0.0);
	} else {
		vec2 sz = control_size;
		vec2 p = UV * sz;
		vec2 sd = ink_seed();
		float n_edge = textureLod(noise_tex, vec2(UV.x * edge_frequency * 0.22, UV.y * 0.07) + sd * 0.21, 0.0).r;
		// 用本地像素控制刷毛方向，避免短按钮把噪点挤成斑块。
		bool painted = textureSize(brush_mask, 0).x > 8;
		vec2 grain = p * vec2(streak_scale_x, streak_scale_y) / 920.0;
		vec2 coarse_uv = painted ? grain : UV * vec2(streak_scale_x * 0.28, streak_scale_y * 0.0072);
		vec2 fine_uv = painted ? grain * 2.15 : UV * vec2(streak_scale_x * 0.62, streak_scale_y * 0.018) + vec2(0.0, 0.41);
		float n_str = textureLod(noise_tex, coarse_uv + sd, 0.0).r;
		float n_fine = textureLod(noise_tex, fine_uv + sd.yx, 0.0).r;
		float p01 = clamp(progress, 0.0, 1.0);
		vec4 col = vec4(0.0);

		if (mode == 1) {
			float end_d = min(p.x, sz.x - p.x);
			float tip_zone = clamp(end_d / max(sz.x * max(tip_length, 0.03), 3.0), 0.0, 1.0);
			float taper = pow(tip_zone, clamp(tip_power * 0.5, 0.3, 2.0));
			float line_half = max(min(sz.y * 0.28, border_width * 0.95), 0.65) * taper * (0.78 + 0.44 * n_edge);
			if (painted) {
				float pressure = pow(max(0.0, 1.0 - abs(UV.x * 2.0 - 1.0)), 0.65);
				line_half *= 0.28 + 1.55 * pressure;
			}
			float dist_y = abs(p.y - sz.y * 0.5);
			float line_mask = 1.0 - smoothstep(max(line_half - 0.55, 0.0), line_half + 0.5, dist_y);
			float dry_gap = smoothstep(max(dry_threshold - 0.28, 0.03), max(dry_threshold - 0.04, 0.08), n_str);
			line_mask *= mix(0.30, 1.0, dry_gap);
			if (painted) {
				float tooth = texture(brush_mask, vec2(0.1 + UV.x * 0.8, 0.5 + (p.y - sz.y * 0.5) / max(2.9 * line_half, 1.0))).a;
				line_mask *= 0.65 + 0.35 * tooth;
			}
			float show_d = clamp(diamond_amount, 0.0, 1.0) * step(0.5, diamond_size);
			vec2 dc = p - sz * 0.5;
			float dm = abs(dc.x) + abs(dc.y);
			float diamond = (1.0 - smoothstep(diamond_size - 0.5, diamond_size + 0.5, dm)) * show_d;
			float d_gap = mix(1.0, smoothstep(diamond_size * 0.85, diamond_size * 1.32, dm), show_d);
			vec4 line_col = vec4(fill_color.rgb, clamp(fill_color.a * line_mask * d_gap, 0.0, 1.0));
			vec4 dia_col = vec4(bone.rgb, diamond);
			col = over(line_col, dia_col);
		} else if (mode == 2) {
			float tip_w = max(sz.x * max(tip_length, 0.03), 4.0);
			float end_d = min(p.x, sz.x - p.x);
			float reach = clamp((n_str - 0.22) / 0.62, 0.0, 1.0);
			float need_w = tip_w * mix(1.30, 0.35, reach);
			float tip_env = pow(clamp(end_d / max(need_w, 1.0), 0.0, 1.0), 0.65);
			float half_h = sz.y * 0.44 * mix(0.42, 1.0, tip_env);
			float edge_off = ((n_edge - 0.5) * 2.0 * edge_erosion + (n_fine - 0.5) * edge_erosion * 0.8) * sz.y * 0.5;
			float dy = abs(p.y - sz.y * 0.5);
			float body = 1.0 - smoothstep(max(half_h + edge_off - 0.7, 0.0), half_h + edge_off + 0.7, dy);
			float safe_x = smoothstep(0.13, 0.17, UV.x) * (1.0 - smoothstep(0.83, 0.87, UV.x));
			float safe_y = smoothstep(0.21, 0.25, UV.y) * (1.0 - smoothstep(0.75, 0.79, UV.y));
			float safe_zone = safe_x * safe_y;
			float hole = (1.0 - smoothstep(max(dry_threshold - 0.10, 0.0), min(dry_threshold + 0.12, 1.0), n_fine)) * (1.0 - core_protection);
			float dry_alpha = clamp(1.0 - hole * (1.2 + dry_strength * 2.0) * (1.0 - safe_zone * 0.97), 0.0, 1.0);
			float bristle = smoothstep(0.56, 0.80, n_str) * (1.0 - smoothstep(0.4, 1.0, tip_env)) * 0.75;
			float coverage = clamp(max(body * dry_alpha, body * bristle), 0.0, 1.0);
			if (painted) {
				// 首尾错开，让上下两束刷毛在不同的位置收锋。
				float lean = (UV.y - 0.5) * 0.10;
				float drag = smoothstep(0.26, 0.48, UV.y) - smoothstep(0.56, 0.65, UV.y);
				vec2 stroke_uv = UV + vec2(lean + (n_str - 0.5) * 0.058, edge_off / sz.y * 0.18);
				stroke_uv.x += (0.04 - drag * 0.08) * (UV.x - 0.5);
				float imprint = texture(brush_mask, stroke_uv).a;
				coverage = max(imprint, safe_zone) * mix(1.0, dry_alpha, 0.12);
			}
			float rv = clamp(reveal, 0.0, 1.0);
			float wipe = rv <= 0.0005 ? 0.0 : (rv >= 0.9995 ? 1.0 : clamp((rv * (1.0 + rough_front * 3.0) - UV.x) / max(rough_front * 3.0, 0.02), 0.0, 1.0));
			float alpha = coverage * wipe * fill_color.a * (0.94 + 0.06 * hover_amount);
			col = vec4(fill_color.rgb, alpha);
		} else if (mode == 0 || mode == 4) {
			if (mode == 0) {
				float tip_w = max(sz.x * max(tip_length, 0.02), 3.0);
				float end_d = min(p.x, sz.x - p.x);
				float reach = clamp((n_str - 0.20) / 0.64, 0.0, 1.0);
				float need_w = tip_w * mix(1.45, 0.28, reach);
				float tip_env = pow(clamp(end_d / max(need_w, 1.0), 0.0, 1.0), clamp(0.55 * tip_power, 0.3, 2.0));
				float half_h = sz.y * 0.46 * mix(0.34, 1.0, tip_env);
				float edge_off = ((n_edge - 0.5) * 2.0 * edge_erosion + (n_fine - 0.5) * edge_erosion * 1.1) * sz.y * 0.55;
				float dy = abs(p.y - sz.y * 0.5);
				float body = 1.0 - smoothstep(max(half_h + edge_off - 0.6, 0.0), half_h + edge_off + 0.6, dy);
				float inner = 1.0 - smoothstep(0.28, 0.95, dy / max(sz.y * 0.5, 1.0));
				float thr = dry_threshold + (n_fine - 0.5) * 0.18;
				float hole = 1.0 - smoothstep(max(thr - 0.09, 0.0), min(thr + 0.09, 1.0), n_str);
				float dry_alpha = clamp(1.0 - hole * (0.9 + dry_strength * 3.0) * (1.0 - core_protection * inner), 0.0, 1.0);
				float hair = smoothstep(0.62, 0.82, n_str) * (1.0 - tip_env) * (1.0 - dy / max(sz.y * 0.5, 1.0)) * 0.7;
				float rv = clamp(reveal, 0.0, 1.0);
				float wipe = rv <= 0.0005 ? 0.0 : (rv >= 0.9995 ? 1.0 : clamp((rv * 1.04 - UV.x) / 0.04, 0.0, 1.0));
				vec3 base_col = fill_tint.a > 0.001 ? mix(fill_color.rgb, ink_lin(fill_tint.rgb), clamp(fill_tint.a, 0.0, 1.0)) : fill_color.rgb;
				float tip_accent = pow(max(0.0, 1.0 - min(UV.x, 1.0 - UV.x) * 14.0), 2.0) * 0.42;
				base_col = mix(base_col, bone.rgb, tip_accent);
				float ink = max(body * dry_alpha, body * hair);
				if (painted) {
					float fibers = texture(brush_mask, vec2(UV.x, UV.y + edge_off / sz.y * 0.22)).a;
					ink = fibers * (0.84 + 0.16 * dry_alpha);
				}
				col = vec4(base_col, clamp(ink * fill_color.a * wipe, 0.0, 1.0));
			} else {
				float inset = max(0.0, outline_px);
				float inner_h = max(sz.y - inset * 2.0, 1.0);
				float y_edge = min(p.y - inset, sz.y - inset - p.y);
				float track_edge = 1.0 - smoothstep(-0.6, 0.8, -y_edge + (n_edge - 0.5) * edge_erosion * inner_h * 0.6);
				vec3 track_rgb = empty_tint.a > 0.001 ? ink_lin(empty_tint.rgb) : ink_black.rgb;
				col = vec4(track_rgb, clamp(track_edge, 0.0, 1.0));
				if (p01 > 0.0005) {
					float rough = (n_str - 0.5) * rough_front * sz.x * 2.0;
					float end_guard = smoothstep(0.0, 0.03, p01) * (1.0 - smoothstep(0.97, 1.0, p01));
					float fx = p01 * sz.x + rough * end_guard;
					if (p01 >= 0.999) {
						fx = sz.x - inset;
					} else {
						fx = min(max(fx, min(2.0, sz.x * p01)), sz.x - inset);
					}
					float x_fill = 1.0 - smoothstep(fx - 0.6, fx + 0.6, p.x);
					float y_fill = smoothstep(-0.4, 1.0, y_edge + (n_fine - 0.5) * edge_erosion * inner_h * 0.4);
					float fill_a = x_fill * y_fill * (0.92 + 0.08 * n_str);
					vec3 fill_rgb = fill_tint.a > 0.001 ? ink_lin(fill_tint.rgb) : fill_color.rgb;
					col = over(col, vec4(fill_rgb, clamp(fill_a, 0.0, 1.0)));
					float cap_w = max(1.1, border_width * 0.8);
					float cap = (1.0 - smoothstep(cap_w * 0.4, cap_w, abs(p.x - fx))) * (1.0 - step(0.999, p01));
					float cap_taper = 1.0 - smoothstep(inner_h * 0.32, inner_h * 0.5, abs(p.y - sz.y * 0.5));
					col = over(col, vec4(bone.rgb, cap * cap_taper * 0.92));
				}
				float line_half = max(min(inset * 0.65, 1.3), 0.6);
				float by_dist = abs(p.y - (sz.y - line_half * 0.6));
				float tip_taper = pow(clamp(min(p.x, sz.x - p.x) / max(sz.x * tip_length, 3.0), 0.0, 1.0), 0.6);
				float bottom_line = (1.0 - smoothstep(line_half * tip_taper, line_half * tip_taper + 0.6, by_dist)) * tip_taper * smoothstep(5.0, 9.0, sz.y);
				col = over(col, vec4(bone.rgb, bottom_line * 0.60));
			}
		} else if (mode == 3) {
			float inset = max(border_width, 1.0);
			float edge_n = (n_edge - 0.5) * edge_erosion * sz.y * 0.4;
			float y_dist = min(p.y, sz.y - p.y);
			float outer = smoothstep(inset * 0.2 - 0.5, inset * 0.2 + 0.8, y_dist + edge_n * 0.35);
			vec3 track_rgb = empty_tint.a > 0.001 ? ink_lin(empty_tint.rgb) : ink_black.rgb;
			col = vec4(track_rgb, outer);

			// 红条和缓冲共用斜切后的有效长度，避免接近满血时提前填满。
			float bevel_px = (painted && sz.y >= 7.0) ? UV.y * min(sz.y * 0.83, sz.x * 0.05) : 0.0;
			float usable = sz.x - bevel_px;
			float band_top = inset + 0.9 + edge_n * 0.25;
			float band_h = max(sz.y - band_top * 2.0, 1.0);
			float band_mid = band_top + band_h * 0.5;
			float in_band = 1.0 - smoothstep(band_h * 0.5 - 0.8, band_h * 0.5 + 0.4, abs(p.y - band_mid) + (n_fine - 0.5) * edge_erosion * band_h * 0.3);
			if (p01 > 0.0005) {
				float rough = (n_str - 0.5) * rough_front * sz.x * 2.0;
				float end_guard = smoothstep(0.0, 0.03, p01) * (1.0 - smoothstep(0.97, 1.0, p01));
				float fx = p01 * usable + rough * end_guard;
				if (p01 >= 0.999) {
					fx = usable - inset * 0.5;
				} else {
					fx = min(max(fx, min(2.5, usable * p01)), usable - inset);
				}
				float fill_x = 1.0 - smoothstep(fx - 0.5, fx + 0.5, p.x);
				if (painted && end_guard > 0.0) {
					float bristles = texture(brush_mask, vec2(0.92 + (p.x - fx) / max(3.0, sz.x * 0.22), 0.18 + UV.y * 0.64)).a;
					fill_x = mix(fill_x, bristles, end_guard * smoothstep(-max(0.035 * sz.x, 2.0), -1.0, p.x - fx));
				}
				float fill_a = fill_x * in_band * (0.94 + 0.06 * n_str);
				vec3 hp_rgb = fill_tint.a > 0.001 ? ink_lin(fill_tint.rgb) : fill_color.rgb;
				col = over(col, vec4(hp_rgb, fill_a));

				float bp = clamp(buffered_progress, 0.0, 1.0);
				if (bp > p01 + 0.0005) {
					float bfx = bp * (usable - inset * 0.5);
					float buf_x = (1.0 - smoothstep(bfx - 0.8, bfx + 0.8, p.x)) * smoothstep(fx - 0.4, fx + 0.6, p.x);
					col = over(col, vec4(bone.rgb, buf_x * in_band * (0.88 + 0.12 * n_str) * 0.65));
				}
			}

			float bw = max(border_width, 0.8);
			float top_y = bw * 0.65 + (n_edge - 0.5) * edge_erosion * sz.y * 0.25;
			float bot_y = sz.y - bw * 0.65 - (n_edge - 0.5) * edge_erosion * sz.y * 0.25;
			float tip_taper = pow(clamp(min(p.x, sz.x - p.x) / max(sz.x * 0.06, 3.0), 0.0, 1.0), 0.5);
			float lw = max(bw * 0.55 * (0.65 + 0.35 * tip_taper), 0.5);
			float top_line = 1.0 - smoothstep(lw - 0.3, lw + 0.6, abs(p.y - top_y));
			float bot_line = 1.0 - smoothstep(lw - 0.3, lw + 0.6, abs(p.y - bot_y));
			float outline_a = max(top_line, bot_line) * mix(0.70, 1.0, n_fine) * tip_taper * 0.96;
			if (painted && sz.y >= 7.0) {
				float bevel = usable - p.x;
				float pitch = min(0.23, sz.y * 0.012);
				float edge = min(p.y, sz.y - p.y);
				float rail = (edge - bw * 0.91 + (n_edge - 0.5) * 0.55) / (bw * 2.25);
				float rake = texture(brush_mask, vec2(0.14 + UV.x * 0.79, 0.5 + rail)).a;
				float cut = 1.0 - smoothstep(0.2, 1.1, abs(bevel + (n_str - 0.5) * 2.6));
				float fray = smoothstep(0.68, 0.96, UV.x) * (n_str - 0.5) * 18.0;
				col.a *= smoothstep(-0.5, 0.6, bevel);
				outline_a = max(cut, max(rake * (0.78 + pitch * n_fine), outline_a * 0.74) * smoothstep(-5.0, 1.0, bevel + fray));
			}
			col = over(col, vec4(bone.rgb, outline_a));
		} else if (mode == 5) {
			float small_scale = clamp(sz.y / 14.0, 0.25, 1.0);
			float out_px = clamp(outline_px, 0.0, min(sz.x, sz.y) * 0.3);
			float n_small = (n_edge - 0.5) * edge_erosion * 0.4 * small_scale;
			float dx_in = min(p.x, sz.x - p.x) + n_small * sz.y;
			float dy_in = min(p.y, sz.y - p.y) + n_small * sz.y;
			float outer_mask = smoothstep(-0.3, 0.8, min(dx_in, dy_in));
			vec3 track_rgb = empty_tint.a > 0.001 ? ink_lin(empty_tint.rgb) : charcoal.rgb;
			track_rgb = mix(track_rgb, rust.rgb, clamp(alert_amount, 0.0, 1.0));
			col = vec4(track_rgb, outer_mask * 0.96);

			float inner_w = max(sz.x - out_px * 2.0, 1.0);
			if (p01 > 0.0005) {
				float fx = out_px + inner_w * p01;
				if (p01 >= 0.999) {
					fx = sz.x - out_px;
				} else {
					float rough = (n_str - 0.5) * min(sz.x * rough_front, 2.0);
					fx = clamp(fx + rough, out_px + min(1.2, inner_w * p01), sz.x - out_px);
				}
				float fx_mask = 1.0 - smoothstep(fx - 0.5, fx + 0.5, p.x);
				float fy_mask = smoothstep(out_px - 0.5, out_px + 0.8, p.y) * (1.0 - smoothstep(sz.y - out_px - 0.8, sz.y - out_px + 0.5, p.y));
				vec3 fill_rgb = fill_tint.a > 0.001 ? ink_lin(fill_tint.rgb) : fill_color.rgb;
				col = over(col, vec4(fill_rgb, clamp(fx_mask * fy_mask * outer_mask, 0.0, 1.0)));
			}

			if (out_px > 0.05) {
				float od = min(min(p.x, sz.x - p.x), min(p.y, sz.y - p.y));
				float ring = 1.0 - smoothstep(out_px - 0.4, out_px + 0.3, od);
				col = over(col, vec4(ink_black.rgb, ring * outer_mask * 0.95));
			}

			if (split_ratio > 0.001 && split_ratio < 0.999) {
				float sx = sz.x * clamp(split_ratio, 0.0, 1.0);
				float sw = min(1.5, sz.x * 0.03);
				float sm = 1.0 - smoothstep(sw, sw + 0.7, abs(p.x - sx));
				col = over(col, vec4(ink_black.rgb, sm * outer_mask * 0.95));
			}
		}

		COLOR = vec4(ink_srgb(col.rgb), clamp(col.a, 0.0, 1.0));
	}
}
