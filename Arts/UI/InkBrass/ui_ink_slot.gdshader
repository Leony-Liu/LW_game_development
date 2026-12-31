shader_type canvas_item;
render_mode unshaded;

group_uniforms Ring;
uniform float ring_radius : hint_range(0.25, 0.49, 0.005) = 0.425;
uniform float ring_width : hint_range(0.005, 0.10, 0.005) = 0.032;
uniform float ring_roughness : hint_range(0.00, 0.05, 0.005) = 0.012;
uniform float ring_gap_strength : hint_range(0.00, 0.60, 0.01) = 0.18;
uniform float ring_tip_length : hint_range(0.01, 0.35, 0.01) = 0.12;
group_uniforms;

group_uniforms Icon;
uniform float icon_scale : hint_range(0.30, 0.90, 0.01) = 0.72;
uniform float icon_erosion : hint_range(0.00, 0.35, 0.01) = 0.09;
uniform float icon_threshold : hint_range(0.10, 0.90, 0.01) = 0.50;
uniform float interior_damage : hint_range(0.00, 0.20, 0.01) = 0.045;
group_uniforms;

group_uniforms States;
uniform float cooldown_brightness : hint_range(0.10, 1.00, 0.01) = 0.35;
uniform float cooldown_opacity : hint_range(0.00, 1.00, 0.01) = 0.62;
uniform float scratch_width : hint_range(0.005, 0.12, 0.005) = 0.038;
uniform float hover_scale : hint_range(1.00, 1.15, 0.01) = 1.05;
uniform float burst_strength : hint_range(0.00, 1.00, 0.01) = 0.45;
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

instance uniform vec2 control_size = vec2(64.0, 64.0);
instance uniform float has_icon = 0.0;
instance uniform float is_empty = 0.0;
instance uniform float is_locked = 0.0;
instance uniform float is_selected = 0.0;
instance uniform float hover_amount = 0.0;
instance uniform float cooldown_ratio = 0.0;
instance uniform float seed_offset = 0.0;
instance uniform float show_ring = 1.0;
instance uniform float show_silhouette = 1.0;
instance uniform float icon_fill = 1.0;

vec4 slot_over(vec4 under, vec4 over_col) {
	float a = clamp(over_col.a + under.a * (1.0 - over_col.a), 0.0, 1.0);
	vec3 rgb = (over_col.rgb * over_col.a + under.rgb * under.a * (1.0 - over_col.a)) / max(a, 0.0001);
	return vec4(rgb, a);
}

float slot_arc(float deg, float r, float start_a, float end_a, float side_px, float n_arc, float n_gap) {
	float u = (deg - start_a) / max(end_a - start_a, 1.0);
	if (u < 0.0 || u > 1.0) {
		return 0.0;
	}
	float tip_frac = clamp(ring_tip_length, 0.01, 0.45);
	float taper = smoothstep(0.0, tip_frac, u) * (1.0 - smoothstep(1.0 - tip_frac, 1.0, u));
	taper = pow(max(taper, 0.0), 0.62);
	float w_half = ring_width * 0.5 * (0.80 + 0.40 * n_arc) * (0.28 + 0.72 * taper);
	float jitter = (n_arc - 0.5) * 2.0 * ring_roughness * 0.65;
	float dr = abs(r - ring_radius - jitter);
	float aa = 1.25 / max(side_px, 1.0);
	float m = 1.0 - smoothstep(max(w_half - aa, 0.0004), w_half + aa, dr);
	float gap_cut = smoothstep(max(0.30 - ring_gap_strength * 0.45, 0.05), max(0.52 - ring_gap_strength * 0.25, 0.12), n_gap);
	if (textureSize(brush_mask, 0).x > 8) {
		float pressure = pow(max(sin(u * 3.14159), 0.0), 0.45) * (1.32 - 0.56 * u);
		float width = max(ring_width * pressure, 1.2 / max(1.0, side_px));
		float radial = (r - ring_radius - jitter * 0.6) / width;
		float fibers = textureLod(brush_mask, vec2(0.11 + u * 0.81, 0.5 + radial * 0.71), 0.0).a;
		float track = 1.0 - smoothstep(0.22, 0.5, abs(radial));
		float hair = 1.0 - smoothstep(0.055, 0.21, abs(radial - 0.74));
		hair *= smoothstep(0.4, 0.74, u) * smoothstep(0.28, 0.55, n_gap);
		return max(hair, max(track * 0.86, fibers)) * sqrt(taper) * mix(0.76, 1.0, gap_cut);
	}
	return clamp(m * taper * mix(0.25, 1.0, gap_cut), 0.0, 1.0);
}

float slot_spike(float deg, float r, float center_a, float side_px) {
	float ad = abs(mod(deg - center_a + 180.0, 360.0) - 180.0);
	float perp_px = ad * 0.0174533 * r * side_px;
	bool painted = textureSize(brush_mask, 0).x > 8;
	float r0 = ring_radius + ring_width * (painted ? -1.9 : 0.7);
	float r1 = painted ? min(0.495, ring_radius + 0.075) : min(0.492, ring_radius + 0.058);
	float u = (r - r0) / max(r1 - r0, 0.005);
	if (u < 0.0 || u > 1.0) {
		return 0.0;
	}
	float taper = pow(max(0.0, sin(u * 3.14159265)), 0.8);
	float hw_px = max(1.3, side_px * 0.014) * taper;
	if (painted) {
		float brush_side = (mod(deg - center_a + 180.0, 360.0) - 180.0) * 0.0174533 * r;
		float lance = abs(brush_side - (u - 0.5) * 0.027);
		float fleck = abs(brush_side + 0.035 - u * 0.012);
		return max(1.0 - smoothstep(0.012 * taper, 0.029 * taper + 0.001, lance),
			(1.0 - smoothstep(0.001, 0.010, fleck)) * step(0.28, u)) * taper;
	}
	float m = 1.0 - smoothstep(hw_px * 0.6, hw_px, perp_px);
	return m * (1.0 - smoothstep(0.75, 1.0, u));
}

float lock_stroke(vec2 d, float angle_deg, float half_len, float side_px, float n_cut) {
	float rad = radians(angle_deg);
	vec2 dir = vec2(cos(rad), sin(rad));
	float along = dot(d, dir);
	float perp = abs(dot(d, vec2(-dir.y, dir.x)));
	float u = along / max(half_len, 0.05);
	if (abs(u) >= 1.0) {
		return 0.0;
	}
	float taper = pow(max(0.0, 1.0 - u * u), 0.55);
	float hw = max(2.1 / max(side_px, 1.0), 0.023) * (0.62 + 0.38 * taper);
	float m = 1.0 - smoothstep(hw * 0.6, hw, perp);
	float dry = 0.78 + 0.22 * smoothstep(0.22, 0.62, n_cut);
	if (textureSize(brush_mask, 0).x > 8) {
		float cross_axis = dot(d, vec2(-dir.y, dir.x));
		float width = max(0.015, scratch_width * (0.72 + abs(u) * 0.9));
		float slash = textureLod(brush_mask, vec2(0.50 + u * 0.46, 0.5 + cross_axis / width), 0.0).a;
		return max(slash * dry, m * 0.78) * sqrt(taper);
	}
	return m * taper * dry;
}

void fragment() {
	if (control_size.x < 0.5 || control_size.y < 0.5) {
		COLOR = vec4(0.0);
	} else {
		float side_px = min(control_size.x, control_size.y);
		vec2 center = control_size * 0.5;
		vec2 p = (UV * control_size - center) / max(side_px, 1.0);
		float r = length(p);
		float deg = mod(degrees(atan(p.x, -p.y)) + 360.0, 360.0);
		float sd = fract(seed_offset * 0.173) * 6.31;

		float n_ring = textureLod(noise_tex, vec2(deg * 0.0042, r * 1.85) + vec2(sd, seed_offset * 0.07), 0.0).r;
		float n_gap = textureLod(noise_tex, vec2(deg * 0.0135 + 0.31, r * 4.2 + sd), 0.0).r;
		float n_icon = textureLod(noise_tex, UV * 0.55 + vec2(sd * 0.41, seed_offset * 0.11), 0.0).r;
		float n_scr = textureLod(noise_tex, vec2(UV.x * 0.22 + UV.y * 0.16, UV.y * 0.95 - UV.x * 0.55) + vec2(seed_offset * 0.19, sd), 0.0).r;
		float n_cut = textureLod(noise_tex, p * 1.6 + vec2(sd, 0.27), 0.0).r;

		float empty_f = step(0.5, is_empty);
		float locked_f = step(0.5, is_locked) * (1.0 - empty_f);
		float selected_f = step(0.5, is_selected) * (1.0 - empty_f);
		float cr = clamp(cooldown_ratio, 0.0, 1.0) * (1.0 - empty_f);
		float cool_on = step(0.0005, cr);
		float hov = clamp(hover_amount, 0.0, 1.0) * (1.0 - max(locked_f, max(selected_f, cool_on)));

		vec4 col = vec4(0.0);

		float show_ic = step(0.5, has_icon) * step(0.5, show_silhouette) * (1.0 - empty_f);
		float icon_a = 0.0;
		if (show_ic > 0.5) {
			float icon_frac = max(icon_scale * icon_fill, 0.05);
			float min_icon_px = side_px * icon_frac;
			float size_f = min_icon_px >= 64.0 ? 1.0 : (min_icon_px >= 32.0 ? 0.60 : 0.25);
			float scr_amt = min_icon_px >= 32.0 ? interior_damage : 0.0;
			float zoom = mix(1.0, hover_scale, max(hov, selected_f * 0.5));
			vec2 icon_uv = (p / icon_frac) / zoom + 0.5;
			float inside = step(0.0, icon_uv.x) * step(icon_uv.x, 1.0) * step(0.0, icon_uv.y) * step(icon_uv.y, 1.0);
			if (inside > 0.5) {
				float t0 = texture(TEXTURE, icon_uv).a;
				vec2 off = vec2(1.7, 1.3) * TEXTURE_PIXEL_SIZE;
				float t1 = texture(TEXTURE, icon_uv + off).a;
				float t2 = texture(TEXTURE, icon_uv - off).a;
				float edge_band = clamp(max(max(t0, t1), t2) - min(min(t0, t1), t2), 0.0, 1.0);
				float thr_e = clamp(icon_threshold + (0.5 - icon_threshold) * 0.4, 0.05, 0.95);
				float erode = (1.0 - smoothstep(thr_e - 0.10, thr_e + 0.10, n_icon)) * icon_erosion * size_f * 3.0;
				erode = clamp(erode * clamp(edge_band * 2.5, 0.0, 1.0), 0.0, 0.92);
				float scr_thr = 1.0 - scr_amt * 2.2 - icon_erosion * 0.08;
				float scr = smoothstep(scr_thr, scr_thr + 0.035, n_scr) * step(0.0, scr_amt - 0.0001);
				scr *= smoothstep(0.4, 0.8, t0);
				icon_a = clamp(t0 * (1.0 - erode) * (1.0 - scr), 0.0, 1.0);
			}
		}
		float icon_bright = 1.0;
		if (cool_on > 0.5) {
			icon_bright = cooldown_brightness;
		} else if (locked_f > 0.5) {
			icon_bright = 0.55;
		}
		col = slot_over(col, vec4(bone.rgb * icon_bright, icon_a));

		if (cr > 0.0005) {
			float sector = cr >= 0.9995 ? 1.0 : (1.0 - smoothstep(cr * 360.0 - 0.9, cr * 360.0 + 0.2, deg));
			float rad_mask = 1.0 - smoothstep(ring_radius + ring_width * 0.4 - 0.004, ring_radius + ring_width * 0.4, r);
			float sec_a = sector * rad_mask * cooldown_opacity;
			col = slot_over(col, vec4(ink_black.rgb, sec_a));
		}

		float a1 = slot_arc(deg, r, 12.0, 104.0, side_px, n_ring, n_gap);
		float a2 = slot_arc(deg, r, 119.0, 242.0, side_px, n_ring, n_gap);
		float a3 = slot_arc(deg, r, 258.0, 344.0, side_px, n_ring, n_gap);
		float ring_m = clamp(max(max(a1, a2), a3) * step(0.5, show_ring), 0.0, 1.0);
		float ring_hl = clamp(max(selected_f, hov), 0.0, 1.0);
		vec3 ring_rgb = mix(brass.rgb, bone.rgb, ring_hl);
		float ring_alpha = empty_f > 0.5 ? 0.30 : (0.80 + 0.20 * ring_hl);
		if (locked_f > 0.5 && selected_f < 0.5) {
			ring_rgb = mix(brass.rgb, bone.rgb, 0.0);
			ring_alpha = 0.80;
		}
		col = slot_over(col, vec4(ring_rgb, ring_m * ring_alpha));

		if (hov > 0.005) {
			float sp = max(max(slot_spike(deg, r, 35.0, side_px), slot_spike(deg, r, 128.0, side_px)), max(slot_spike(deg, r, 221.0, side_px), slot_spike(deg, r, 308.0, side_px)));
			float burst_alpha = clamp(hov * (0.65 + burst_strength), 0.0, 1.0);
			col = slot_over(col, vec4(bone.rgb, sp * burst_alpha));
		}

		if (locked_f > 0.5) {
			float half_l = min(0.49, ring_radius + 0.035);
			float s1 = lock_stroke(p, 42.0, half_l, side_px, n_cut);
			float s2 = lock_stroke(p, -42.0, half_l, side_px, n_cut);
			float slash_a = clamp(max(s1, s2), 0.0, 1.0) * 0.96;
			col = slot_over(col, vec4(rust.rgb, slash_a));
		}

		COLOR = vec4(pow(max(col.rgb, vec3(0.0)), vec3(1.0 / 2.2)), clamp(col.a, 0.0, 1.0));
	}
}
