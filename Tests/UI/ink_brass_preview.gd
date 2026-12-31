## UI01-A 独立效果展示场景脚本，生成几何测试剪影并搭建 A1～A7 样板。
## 不读取存档、物品数据库或任何业务系统，不参与正式游戏运行。
extends Control

const BrassVisual = preload("res://UI/InkBrass/ink_brass_visual.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const InkStyle = preload("res://UI/InkTextStyle.gd")

const BG_COLORS := [
	Color("080A0C"),
	Color("747474"),
	Color("C2B9A1"),
	Color("503922"),
	Color("080A0C"),
]
const BG_NAMES := ["#080A0C 暗背景", "#747474 中灰背景", "#C2B9A1 亮墙背景", "#503922 暖提灯背景", "高对比几何纹理"]
const BG_SHORT := ["暗底", "中灰", "亮墙", "暖灯", "纹理"]

var _bg_color: ColorRect
var _bg_pattern: TextureRect
var _content: Control
var _hp_demo: BrassVisual
var _hp_value := 0.78
var _bg_label: Label
var _sil_cache: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_color = ColorRect.new()
	_bg_color.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_color.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg_color)

	_bg_pattern = TextureRect.new()
	_bg_pattern.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_pattern.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_pattern.stretch_mode = TextureRect.STRETCH_TILE
	_bg_pattern.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_pattern.texture = _make_pattern_tex()
	_bg_pattern.visible = false
	add_child(_bg_pattern)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(scroll)

	_content = Control.new()
	_content.custom_minimum_size = Vector2(1900, 1090)
	_content.size = Vector2(1900, 1090)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(_content)

	_build_examples()
	_set_background(0)
	_handle_cli_capture()


# 生成运行期白色单色几何剪影 ImageTexture（0 菱形、1 十字、2 三角、3 带镂空菱形环），不写 PNG 文件。
func _make_test_silhouette(kind: int, size: int) -> Texture2D:
	var key := "%d_%d" % [kind, size]
	if _sil_cache.has(key):
		return _sil_cache[key]
	var s := maxi(size, 4)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var c := (float(s) - 1.0) * 0.5
	var r_out := float(s) * 0.37
	var r_in := r_out * 0.46
	for y in range(s):
		for x in range(s):
			var dx := float(x) - c
			var dy := float(y) - c
			var man := absf(dx) + absf(dy)
			var hit := false
			match kind:
				0:
					hit = man <= r_out
				1:
					var t := maxf(float(s) * 0.11, 1.0)
					hit = (absf(dx) <= t and absf(dy) <= r_out) or (absf(dy) <= t and absf(dx) <= r_out)
				2:
					var top_y := -r_out
					var bot_y := r_out * 0.82
					if dy >= top_y and dy <= bot_y:
						var half_w := (dy - top_y) / maxf(bot_y - top_y, 1.0) * r_out * 0.95
						hit = absf(dx) <= half_w
				_:
					hit = man <= r_out and man >= r_in
			if hit:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0))
	var tex := ImageTexture.create_from_image(img)
	_sil_cache[key] = tex
	return tex


# 创建 A1～A7 全部展示样板。
func _build_examples() -> void:
	_label(_content, Vector2(24, 14), Vector2(420, 34), "UI01 简约枯笔暗金 · 视觉样板", 24, &"heading")

	for i in range(BG_SHORT.size()):
		var b := _action_btn(BG_SHORT[i], Vector2(560 + i * 92.0, 12), Vector2(82, 38), 18)
		b.pressed.connect(_set_background.bind(i))

	var dec_b := _action_btn("减血", Vector2(1040, 12), Vector2(84, 38), 18)
	dec_b.pressed.connect(_change_hp.bind(-0.20))
	var inc_b := _action_btn("恢复", Vector2(1136, 12), Vector2(84, 38), 18)
	inc_b.pressed.connect(_change_hp.bind(0.15))
	var zero_b := _action_btn("归零", Vector2(1232, 12), Vector2(84, 38), 18)
	zero_b.pressed.connect(func() -> void:
		_hp_value = 0.0
		if is_instance_valid(_hp_demo):
			_hp_demo.set_progress(0.0, true))
	var rst_b := _action_btn("重置", Vector2(1328, 12), Vector2(84, 38), 18)
	rst_b.pressed.connect(_reset_preview)
	_label(_content, Vector2(1440, 16), Vector2(430, 28), "右上血条按钮驱动实时损失缓冲演示", 15, &"compact")

	# A1 基础笔触（x 28..960）
	_section_title(Vector2(24, 62), "A1 基础笔触 · 120/240/480 枯笔、分割线、尺寸")
	var lens := [120.0, 240.0, 480.0]
	for i in range(3):
		_stroke(BrassSkin.PATH_STROKE_BRASS, Vector2(24, 100 + i * 30), Vector2(lens[i], 22), 1.0)
		_label(_content, Vector2(516, 100 + i * 30), Vector2(60, 22), "%d" % int(lens[i]), 14, &"compact")
		_stroke(BrassSkin.PATH_STROKE_BONE, Vector2(24, 192 + i * 28), Vector2(lens[i], 20), 1.0)
		_label(_content, Vector2(516, 192 + i * 28), Vector2(80, 22), "%d 骨白" % int(lens[i]), 13, &"compact")
	_label(_content, Vector2(24, 272), Vector2(400, 20), "上三行：暗金；下三行：骨白", 13, &"compact")

	var d_plain := _stroke(BrassSkin.PATH_STROKE_DIVIDER, Vector2(600, 114), Vector2(360, 10), 1.0)
	d_plain.set_instance_shader_parameter("diamond_amount", 0.0)
	_label(_content, Vector2(600, 90), Vector2(340, 22), "普通分割线（无菱形）", 13, &"compact")
	var d_imp := _stroke(BrassSkin.PATH_STROKE_DIVIDER, Vector2(600, 160), Vector2(360, 12), 1.0)
	d_imp.set_instance_shader_parameter("diamond_amount", 1.0)
	_label(_content, Vector2(600, 134), Vector2(340, 22), "重要分割线（中央骨白菱形）", 13, &"compact")
	_stroke(BrassSkin.PATH_STROKE_BRASS, Vector2(600, 208), Vector2(120, 26), 1.0)
	_stroke(BrassSkin.PATH_STROKE_BRASS, Vector2(740, 202), Vector2(220, 38), 1.0)
	_label(_content, Vector2(600, 248), Vector2(360, 22), "两种尺寸枯笔笔触（120 与 220）", 13, &"compact")

	# A2 血条
	_section_title(Vector2(24, 298), "A2 血条 · 0/1/25/50/75/100% 与 250ms 损失缓冲")
	var ratios := [0.0, 0.01, 0.25, 0.5, 0.75, 1.0]
	for i in range(ratios.size()):
		var row_y := 330.0 + i * 27.0
		var hp := _stroke(BrassSkin.PATH_STROKE_HP, Vector2(24, row_y), Vector2(400, 22), 1.0)
		hp.set_progress(float(ratios[i]), false)
		_label(_content, Vector2(434, row_y - 3), Vector2(56, 24), "%d%%" % roundi(float(ratios[i]) * 100.0), 14, &"compact")
	_hp_demo = _stroke(BrassSkin.PATH_STROKE_HP, Vector2(520, 330), Vector2(440, 26), 1.0)
	_hp_demo.set_progress(_hp_value, false)
	_label(_content, Vector2(520, 362), Vector2(440, 22), "实时缓冲演示（顶部减血/恢复/归零）", 14, &"compact")
	for i in range(12):
		var inst_bar := _stroke(BrassSkin.PATH_STROKE_HP, Vector2(520 + (i % 4) * 114, 394 + (i / 4) * 28), Vector2(102, 20), 1.0)
		inst_bar.set_progress(fmod(i * 0.17 + 0.11, 1.0), false)
	_label(_content, Vector2(520, 482), Vector2(450, 22), "同一共享 stroke_hp 材质 ≥12 实例各自比例", 13, &"compact")

	# A3 按钮四态 + 真实交互
	_section_title(Vector2(24, 514), "A3 按钮 · Default / Hover / Pressed / Disabled 与交互")
	var state_names := ["Default", "Hover", "Pressed", "Disabled"]
	for i in range(4):
		_static_button_sample(Vector2(24 + i * 236.0, 548), Vector2(216, 58), state_names[i])
		_label(_content, Vector2(24 + i * 236.0, 608), Vector2(216, 20), state_names[i], 13, &"compact")

	var b1 := _action_btn("普通按钮", Vector2(24, 640), Vector2(150, 50), 20)
	var b2 := _action_btn("短按", Vector2(184, 640), Vector2(82, 50), 20)
	var b3 := _action_btn("枯笔长按钮展开验证", Vector2(276, 640), Vector2(330, 50), 20)
	var b4 := _action_btn("键盘焦点 Tab", Vector2(616, 640), Vector2(140, 50), 18)
	var b5 := _action_btn("切换禁用", Vector2(766, 640), Vector2(110, 50), 17)
	var dis_target := _action_btn("目标按钮", Vector2(886, 640), Vector2(108, 50), 17)
	b5.pressed.connect(func() -> void:
		dis_target.disabled = not dis_target.disabled
		InkStyle.refresh_button_style(dis_target)
		BrassSkin.refresh_button(dis_target))
	var _refs := [b1, b2, b3, b4]

	# A4 快捷槽位
	_section_title(Vector2(24, 712), "A4 快捷槽位 · 同一镂空菱形剪影下的九种状态")
	var slot_names := ["Normal", "Hover", "Selected", "CD 25%", "CD 50%", "CD 75%", "Locked", "Lock+CD", "Empty"]
	var sil := _make_test_silhouette(3, 96)
	for i in range(9):
		var pos := Vector2(24 + i * 106.0, 750)
		var sv := BrassVisual.new()
		sv.size = Vector2(88, 88)
		sv.position = pos
		sv.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD), sil)
		_content.add_child(sv)
		_apply_preview_state(sv, slot_names[i])
		_label(_content, Vector2(pos.x - 8, pos.y + 92), Vector2(108, 22), slot_names[i], 13, &"compact")

	_bg_label = _label(_content, Vector2(24, 866), Vector2(900, 28), "当前全局背景：" + BG_NAMES[0] + "（可用右上按钮切换）", 16, &"body")

	# 右栏 A5 图标侵蚀
	_section_title(Vector2(1030, 62), "A5 图标版画侵蚀 · 上原图 / 下处理（尺寸 24～96）")
	var sizes := [24, 32, 48, 64, 96]
	for i in range(sizes.size()):
		var s: int = sizes[i]
		var cx := 1088.0 + i * 168.0
		_label_center(_content, Rect2(cx - 66, 94, 132, 22), "%d×%d" % [s, s], 15)
		var raw := TextureRect.new()
		raw.texture = _make_test_silhouette(3, s)
		raw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		raw.stretch_mode = TextureRect.STRETCH_SCALE
		raw.size = Vector2(s, s)
		raw.position = Vector2(cx - s * 0.5, 122 + (92.0 - float(s)) * 0.5)
		raw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_content.add_child(raw)

		var pv := BrassVisual.new()
		pv.size = Vector2(s, s)
		pv.position = Vector2(cx - s * 0.5, 226 + (92.0 - float(s)) * 0.5)
		pv.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD), _make_test_silhouette(3, s))
		pv.set_instance_shader_parameter("show_ring", 0.0)
		pv.set_instance_shader_parameter("icon_fill", 1.0 / 0.72)
		_content.add_child(pv)
	_label(_content, Vector2(1030, 324), Vector2(400, 20), "几何类型补充：菱形 / 十字 / 三角（64px 处理）", 13, &"compact")
	var kinds := [0, 1, 2]
	for k in range(3):
		var x0 := 1030.0 + k * 280.0
		var v2 := BrassVisual.new()
		v2.size = Vector2(64, 64)
		v2.position = Vector2(x0, 348)
		v2.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD), _make_test_silhouette(kinds[k], 64))
		v2.set_instance_shader_parameter("icon_fill", 1.0 / 0.72)
		_content.add_child(v2)
		_label(_content, Vector2(x0 + 74, 368), Vector2(170, 24), ["实心菱形", "十字", "三角形"][k], 15, &"compact")

	# A6 面板
	_section_title(Vector2(1030, 428), "A6 面板 · 主面板 / 次级 / Tooltip / F 键框 / 列表行")
	var main_p := Panel.new()
	main_p.position = Vector2(1030, 462)
	main_p.size = Vector2(276, 114)
	BrassSkin.apply_panel(main_p, BrassSkin.PANEL_VARIANT_STANDARD)
	_content.add_child(main_p)
	_label(main_p, Vector2(16, 12), Vector2(244, 26), "主面板 panel_standard", 18, &"heading")
	_label(main_p, Vector2(16, 46), Vector2(244, 54), "深炭 92% 底，5px 微损内框\n四角 12px 短笔与切角", 14, &"compact")

	var sec_p := Panel.new()
	sec_p.position = Vector2(1320, 462)
	sec_p.size = Vector2(246, 114)
	BrassSkin.apply_panel(sec_p, BrassSkin.PANEL_VARIANT_SECONDARY)
	_content.add_child(sec_p)
	_label(sec_p, Vector2(14, 12), Vector2(220, 24), "次级面板 0.45 底", 16, &"compact")
	_label(sec_p, Vector2(14, 44), Vector2(220, 54), "细框 0.30，不重复\n四角装饰", 14, &"compact")

	var tip_p := Panel.new()
	tip_p.position = Vector2(1580, 462)
	tip_p.size = Vector2(300, 114)
	BrassSkin.apply_panel(tip_p, BrassSkin.PANEL_VARIANT_TOOLTIP)
	_content.add_child(tip_p)
	_label(tip_p, Vector2(14, 12), Vector2(272, 90), "Tooltip · panel_tooltip\nAlpha 0.95 / 细框 0.55\n四角长度 8px", 14, &"compact")

	var key_p := Panel.new()
	key_p.position = Vector2(1030, 590)
	key_p.size = Vector2(62, 58)
	BrassSkin.apply_panel(key_p, BrassSkin.PANEL_VARIANT_KEYCAP)
	_content.add_child(key_p)
	var kl := _label(key_p, Vector2(0, 0), Vector2(62, 58), "F", 28, &"heading")
	kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var sel_tex := TextureRect.new()
	sel_tex.position = Vector2(1104, 590)
	sel_tex.size = Vector2(420, 54)
	sel_tex.visible = true
	BrassSkin.apply_selection(sel_tex, null)
	_content.add_child(sel_tex)
	var sl := _label(sel_tex, Vector2(18, 0), Vector2(388, 54), "选中行：深字反显 + 黄铜安全底衬", 18, &"body")
	sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	InkStyle.set_inverse_text(sl, true, BrassSkin.BONE)

	var hov_row := Control.new()
	hov_row.position = Vector2(1104, 652)
	hov_row.size = Vector2(420, 38)
	hov_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(hov_row)
	_stroke(BrassSkin.PATH_STROKE_BRASS, Vector2(0, 6), Vector2(420, 26), 1.0, hov_row)
	var hl := _label(hov_row, Vector2(18, 0), Vector2(388, 36), "另一行悬停：暗金横向枯笔笔触", 16, &"body")
	hl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	# A7 背景适应
	_section_title(Vector2(1030, 704), "A7 背景适应 · 五种测试背景同屏小样")
	for i in range(5):
		var sx := 1030.0 + (i % 3) * 286.0
		var sy := 738.0 + (i / 3) * 162.0
		var sw := Control.new()
		sw.position = Vector2(sx, sy)
		sw.size = Vector2(268, 124)
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_content.add_child(sw)
		if i < 4:
			var bgc := ColorRect.new()
			bgc.color = BG_COLORS[i]
			bgc.size = sw.size
			bgc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sw.add_child(bgc)
		else:
			var pat := TextureRect.new()
			pat.texture = _bg_pattern.texture
			pat.size = sw.size
			pat.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pat.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sw.add_child(pat)
		_stroke(BrassSkin.PATH_STROKE_HP, Vector2(12, 18), Vector2(154, 18), 1.0, sw).set_progress(0.65, false)
		_stroke(BrassSkin.PATH_STROKE_DIVIDER, Vector2(12, 46), Vector2(210, 10), 1.0, sw).set_instance_shader_parameter("diamond_amount", 1.0)
		_stroke(BrassSkin.PATH_STROKE_BRASS, Vector2(12, 70), Vector2(130, 20), 1.0, sw)
		_stroke(BrassSkin.PATH_STROKE_BONE, Vector2(12, 98), Vector2(96, 16), 1.0, sw)
		var sv2 := BrassVisual.new()
		sv2.position = Vector2(194, 12)
		sv2.size = Vector2(58, 58)
		sv2.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD), _make_test_silhouette(1, 32))
		sw.add_child(sv2)
		_label(_content, Vector2(sx, sy + 128), Vector2(268, 24), BG_NAMES[i], 13, &"compact")


# 切换测试背景（0～4），仅作用于展示背景层。
func _set_background(index: int) -> void:
	var idx := clampi(index, 0, BG_COLORS.size() - 1)
	_bg_color.color = BG_COLORS[idx]
	_bg_pattern.visible = idx == 4
	if is_instance_valid(_bg_label):
		_bg_label.text = "当前全局背景：" + BG_NAMES[idx] + "（可用右上按钮切换）"


# 直接写入样板测试状态，不调用任何玩法逻辑。
func _apply_preview_state(vis: BrassVisual, state_name: String) -> void:
	match state_name:
		"Hover":
			vis.set_hovered(true, false)
		"Selected":
			vis.set_selected_visual(true)
		"CD 25%":
			vis.set_slot_visual(true, false, 0.25, false, vis.texture)
		"CD 50%":
			vis.set_slot_visual(true, false, 0.50, false, vis.texture)
		"CD 75%":
			vis.set_slot_visual(true, false, 0.75, false, vis.texture)
		"Locked":
			vis.set_slot_visual(true, true, 0.0, false, vis.texture)
		"Lock+CD":
			vis.set_slot_visual(true, true, 0.45, false, vis.texture)
		"Empty":
			vis.set_slot_visual(false, false, 0.0, false, null)


# 停止测试动画并恢复固定初始状态。
func _reset_preview() -> void:
	_hp_value = 0.78
	if is_instance_valid(_hp_demo):
		_hp_demo.reset_visual()
		_hp_demo.set_progress(_hp_value, false)
	_set_background(0)


func _change_hp(delta_ratio: float) -> void:
	_hp_value = clampf(_hp_value + delta_ratio, 0.0, 1.0)
	if is_instance_valid(_hp_demo):
		_hp_demo.set_progress(_hp_value, true)


func _static_button_sample(pos: Vector2, size_v: Vector2, state_name: String) -> void:
	var holder := Control.new()
	holder.position = pos
	holder.size = size_v
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(holder)

	var hover_b := BrassVisual.new()
	hover_b.size = holder.size
	hover_b.configure(BrassSkin.load_preset(BrassSkin.PATH_STROKE_HOVER))
	holder.add_child(hover_b)
	hover_b.set_hovered(state_name == "Hover", false)

	var frame := BrassVisual.new()
	frame.size = holder.size
	frame.configure(BrassSkin.load_preset(BrassSkin.PATH_PANEL_BUTTON))
	holder.add_child(frame)
	frame.set_disabled_visual(state_name == "Disabled")
	if state_name == "Pressed":
		frame.set_pressed_visual(true)
	frame.set_hovered(state_name == "Hover", false)

	var lbl := _label(holder, Vector2(0, 0), holder.size, "暗金按钮" if state_name != "Disabled" else "禁用按钮", 20, &"action")
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if state_name == "Disabled":
		lbl.modulate = Color(1, 1, 1, 0.55)


func _action_btn(text_v: String, pos: Vector2, size_v: Vector2, font_sz: int = 22) -> Button:
	var b := Button.new()
	b.text = text_v
	b.size = size_v
	b.add_theme_font_size_override("font_size", font_sz)
	InkStyle.apply_button(b, &"action")
	BrassSkin.apply_button(b)
	_content.add_child(b)
	b.position = pos
	b.size = size_v
	return b


func _section_title(pos: Vector2, text_v: String) -> Label:
	return _label(_content, pos, Vector2(940, 28), text_v, 18, &"heading")


func _label_center(parent: Node, rect: Rect2, text_v: String, font_sz: int) -> Label:
	var l := _label(parent, rect.position, rect.size, text_v, font_sz, &"compact")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _label(parent: Node, pos: Vector2, size_v: Vector2, text_v: String, font_sz: int, usage: StringName) -> Label:
	var l := Label.new()
	l.text = text_v
	l.size = size_v
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_sz)
	InkStyle.apply_label(l, usage)
	parent.add_child(l)
	l.position = pos
	l.size = size_v
	return l


func _stroke(path: String, pos: Vector2, size_v: Vector2, progress_v: float, parent: Node = null) -> BrassVisual:
	var v := BrassVisual.new()
	v.size = size_v
	v.configure(BrassSkin.load_preset(path))
	v.set_progress(progress_v, false)
	v.set_instance_shader_parameter("seed_offset", float(pos.x * 0.013 + pos.y * 0.007))
	if parent == null:
		_content.add_child(v)
	else:
		parent.add_child(v)
	v.position = pos
	v.size = size_v
	return v


func _make_pattern_tex() -> Texture2D:
	var pimg := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(32):
			var v := ((x / 4) + (y / 4)) % 2 == 0
			pimg.set_pixel(x, y, Color(0.85, 0.86, 0.82, 1.0) if v else Color(0.04, 0.05, 0.06, 1.0))
	return ImageTexture.create_from_image(pimg)


func _handle_cli_capture() -> void:
	var args := OS.get_cmdline_user_args()
	var shot_path := OS.get_environment("UI01_PREVIEW_SHOT")
	var bg_idx := int(OS.get_environment("UI01_PREVIEW_BG")) if OS.get_environment("UI01_PREVIEW_BG") != "" else 0
	var auto_quit := shot_path != "" or OS.get_environment("UI01_PREVIEW_AUTOQUIT") == "1"
	for a: String in args:
		if a.begins_with("--ui01-shot="):
			shot_path = a.trim_prefix("--ui01-shot=")
			auto_quit = true
		elif a.begins_with("--ui01-bg="):
			bg_idx = int(a.trim_prefix("--ui01-bg="))
		elif a == "--ui01-quit":
			auto_quit = true
	_set_background(bg_idx)
	if auto_quit:
		_capture_and_exit.bind(shot_path).call_deferred()


func _capture_and_exit(shot_path: String) -> void:
	for i in range(10):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not shot_path.is_empty():
		if not shot_path.begins_with("res://") and not shot_path.begins_with("user://") and not shot_path.begins_with("/") and shot_path.substr(1, 1) != ":":
			shot_path = "res://" + shot_path.trim_prefix("./")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shot_path.get_base_dir()))
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)
		print("UI01_PREVIEW_SHOT path=", shot_path, " size=", img.get_size(), " window=", DisplayServer.window_get_size(), " renderer=", RenderingServer.get_current_rendering_method())
	get_tree().quit(0)

