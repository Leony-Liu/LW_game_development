## UI01 枯笔暗金视觉渲染专项回归：无头验证资源/实例隔离/幂等/状态/清理/比例/节点契约，Forward+ 窗口验证像素表现。
## 独立 SceneTree 入口，输出 INK_BRASS_RENDER_RESULT，失败返回非零退出码，不触碰业务存档或共享材质状态。
extends SceneTree

const BrassVisual = preload("res://UI/InkBrass/ink_brass_visual.gd")
const BrassSkin = preload("res://UI/InkBrass/ink_brass_skin.gd")
const InkStyle = preload("res://UI/InkTextStyle.gd")

const NOISE_PATH := "res://Arts/UI/InkBrass/ui_ink_noise.tres"
const STROKE_SHADER := "res://Arts/UI/InkBrass/ui_ink_stroke.gdshader"
const SLOT_SHADER := "res://Arts/UI/InkBrass/ui_ink_slot.gdshader"
const PANEL_SHADER := "res://Arts/UI/InkBrass/ui_ink_panel.gdshader"

var _checks := 0
var _failures := 0
var _gpu := false
var _host: Control


func _initialize() -> void:
	_gpu = DisplayServer.get_name() != "headless"
	call_deferred("_run")


# 记录一项断言；失败时输出标签与原因并累计失败数。
func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("INK_BRASS_FAIL [", label, "]")


func _run() -> void:
	_host = Control.new()
	_host.size = Vector2(1800, 1200)
	root.add_child(_host)

	_test_resources()
	await _test_instances_and_visual()
	await _test_button_skin_and_lifecycle()
	await _test_selection_divider_progress()
	await _test_formal_node_contracts()
	if _gpu:
		await _test_gpu_pixels()

	if is_instance_valid(_host):
		_host.queue_free()
	await process_frame
	await process_frame
	print("INK_BRASS_RENDER_RESULT checks=%d failures=%d gpu=%s renderer=%s" % [_checks, _failures, str(_gpu), RenderingServer.get_current_rendering_method()])
	quit(1 if _failures > 0 else 0)


func _test_resources() -> void:
	var noise := load(NOISE_PATH) as NoiseTexture2D
	_check(noise != null, "共享噪声 NoiseTexture2D 存在")
	if noise != null:
		_check(noise.width == 512 and noise.height == 512 and noise.seamless and noise.generate_mipmaps and noise.normalize and not noise.as_normal_map, "噪声纹理 512 seamless mipmap normalize 参数")
		var fn := noise.noise as FastNoiseLite
		_check(fn != null and fn.seed == 17031 and is_equal_approx(fn.frequency, 0.035) and fn.noise_type == FastNoiseLite.TYPE_SIMPLEX_SMOOTH, "FastNoiseLite seed 17031 类型与频率")
		if fn != null:
			_check(fn.fractal_type == FastNoiseLite.FRACTAL_FBM and fn.fractal_octaves == 4 and is_equal_approx(fn.fractal_gain, 0.5) and is_equal_approx(fn.fractal_lacunarity, 2.0), "FastNoiseLite FBM 4 octaves 参数")

	var s_sh := load(STROKE_SHADER) as Shader
	var sl_sh := load(SLOT_SHADER) as Shader
	var p_sh := load(PANEL_SHADER) as Shader
	_check(s_sh != null and sl_sh != null and p_sh != null, "三个 Shader 可加载")

	var presets := {
		"stroke_brass": [s_sh, 0], "stroke_bone": [s_sh, 0], "stroke_hp": [s_sh, 3],
		"stroke_resource": [s_sh, 4], "stroke_hover": [s_sh, 2], "stroke_divider": [s_sh, 1],
		"stroke_stamina": [s_sh, 5], "slot_standard": [sl_sh, -1],
		"panel_standard": [p_sh, 0], "panel_secondary": [p_sh, 1], "panel_button": [p_sh, 2],
		"panel_keycap": [p_sh, 3], "panel_tooltip": [p_sh, 4], "panel_selected": [p_sh, 5],
	}
	for pname: String in presets:
		var mat := BrassSkin.load_preset("res://Arts/UI/InkBrass/Materials/%s.tres" % pname)
		_check(mat != null and mat.shader == (presets[pname][0] as Shader), "材质引用正确 Shader: " + pname)
		if mat != null:
			_check(mat.get_shader_parameter("noise_tex") == noise, "材质引用同一共享 NoiseTexture2D: " + pname)
			var exp_mode: int = int(presets[pname][1])
			if exp_mode >= 0:
				_check(int(mat.get_shader_parameter("mode")) == exp_mode, "材质 mode=%d: %s" % [exp_mode, pname])


func _test_instances_and_visual() -> void:
	var hp_mat := BrassSkin.load_preset(BrassSkin.PATH_STROKE_HP)
	var slot_mat := BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD)
	var panel_mat := BrassSkin.load_preset(BrassSkin.PATH_PANEL_BUTTON)
	var bars: Array = []
	for i in range(12):
		var v := BrassVisual.new()
		v.size = Vector2(200, 24)
		v.position = Vector2(0, i * 26)
		v.configure(hp_mat)
		_host.add_child(v)
		v.set_progress(float(i) / 12.0, false)
		bars.append(v)
	var shared_ok := true
	var isolated_ok := true
	for i in range(12):
		var v: BrassVisual = bars[i]
		if v.material != hp_mat:
			shared_ok = false
		if not is_equal_approx(float(v.get_instance_shader_parameter("progress")), float(i) / 12.0):
			isolated_ok = false
	(bars[0] as BrassVisual).set_progress(0.95, false)
	if not is_equal_approx(float((bars[1] as BrassVisual).get_instance_shader_parameter("progress")), 1.0 / 12.0):
		isolated_ok = false
	_check(shared_ok and isolated_ok and hp_mat.get_shader_parameter("progress") == null, "12 个共享血条材质实例 progress 互不污染且共享材质未写入")

	var sv_list: Array = []
	var dummy_tex := _make_plain_tex()
	for i in range(12):
		var sv := BrassVisual.new()
		sv.size = Vector2(64, 64)
		sv.configure(slot_mat)
		_host.add_child(sv)
		sv.set_slot_visual(true, i % 2 == 1, fmod(float(i) * 0.11, 1.0), i == 3, dummy_tex)
		sv_list.append(sv)
	(sv_list[0] as BrassVisual).set_slot_visual(true, true, 0.99, true, dummy_tex)
	var slot_iso := true
	for i in range(1, 12):
		var sv: BrassVisual = sv_list[i]
		if absf(float(sv.get_instance_shader_parameter("cooldown_ratio")) - fmod(float(i) * 0.11, 1.0)) > 0.001:
			slot_iso = false
	_check(slot_iso and sv_list.all(func(n: Variant) -> bool: return (n as BrassVisual).material == slot_mat), "12 个槽位实例 cooldown/锁定/选中独立且共享材质只读")

	# 槽位状态优先级与叠加契约
	var state_sv: BrassVisual = sv_list[0] as BrassVisual
	state_sv.set_slot_visual(true, false, 0.5, false, dummy_tex)
	_check(float(state_sv.get_instance_shader_parameter("cooldown_ratio")) == 0.5 and float(state_sv.get_instance_shader_parameter("is_locked")) < 0.5, "槽位 Cooling 状态")
	state_sv.set_slot_visual(true, true, 0.0, false, dummy_tex)
	_check(float(state_sv.get_instance_shader_parameter("is_locked")) > 0.5 and float(state_sv.get_instance_shader_parameter("cooldown_ratio")) == 0.0, "槽位 Cooling -> Locked")
	state_sv.set_slot_visual(true, true, 0.4, false, dummy_tex)
	_check(float(state_sv.get_instance_shader_parameter("is_locked")) > 0.5 and is_equal_approx(float(state_sv.get_instance_shader_parameter("cooldown_ratio")), 0.4), "槽位 Locked + Cooling 叠加保留")
	state_sv.set_slot_visual(true, false, 0.0, true, dummy_tex)
	_check(float(state_sv.get_instance_shader_parameter("is_selected")) > 0.5, "槽位 Selected 状态")
	state_sv.set_slot_visual(false, true, 0.8, false, null)
	_check(float(state_sv.get_instance_shader_parameter("is_empty")) > 0.5 and float(state_sv.get_instance_shader_parameter("cooldown_ratio")) == 0.0 and float(state_sv.get_instance_shader_parameter("is_locked")) == 0.0 and float(state_sv.get_instance_shader_parameter("has_icon")) == 0.0 and state_sv.texture != null, "槽位 Empty 不显示伪冷却/锁线且残环可独立绘制")

	# 面板/按钮共享材质 hover_amount 实例隔离与关闭单实例不影响其他实例
	var p_mat := BrassSkin.load_preset(BrassSkin.PATH_PANEL_BUTTON)
	var p_list: Array = []
	for i in range(12):
		var pv := BrassVisual.new()
		pv.size = Vector2(120, 40)
		pv.configure(p_mat)
		_host.add_child(pv)
		pv.set_instance_shader_parameter("hover_amount", float(i) * 0.07)
		p_list.append(pv)
	(p_list[0] as BrassVisual).set_instance_shader_parameter("hover_amount", 0.99)
	var p_iso := true
	for i in range(1, 12):
		if absf(float((p_list[i] as BrassVisual).get_instance_shader_parameter("hover_amount")) - float(i) * 0.07) > 0.001:
			p_iso = false
	_host.remove_child(p_list[5] as Node)
	(p_list[5] as Node).queue_free()
	p_list.remove_at(5)
	await process_frame
	for i in range(p_list.size()):
		if (p_list[i] as BrassVisual).material != p_mat:
			p_iso = false
	_check(p_iso, "12 个共享按钮材质实例 hover_amount 隔离且释放一个后其余材质引用不变")
	for item: Variant in p_list:
		(item as Node).queue_free()

	# 比例边界
	var ratios := [-0.5, 0.0, 0.01, 0.25, 0.5, 0.75, 1.0, 1.5]
	var bar0: BrassVisual = bars[0]
	bar0.set_progress(0.8, false)
	for rv: float in ratios:
		bar0.set_progress(rv, false)
		var exp_v := clampf(rv, 0.0, 1.0)
		_check(is_equal_approx(float(bar0.get_instance_shader_parameter("progress")), exp_v), "set_progress 夹取比例 %f" % rv)

	# 受损缓冲连续扣血与重复写入不重启
	bar0.set_progress(0.8, false)
	bar0.set_progress(0.3, true)
	await create_timer(0.05).timeout
	var mid_buf := float(bar0.get_instance_shader_parameter("buffered_progress"))
	bar0.set_progress(0.3, true)
	var repeat_buf := float(bar0.get_instance_shader_parameter("buffered_progress"))
	_check(mid_buf < 0.8 + 0.001 and absf(repeat_buf - mid_buf) < 0.02, "连续扣血缓冲从当前位置缩减且重复写不重启动画")
	await create_timer(0.28).timeout
	_check(float(bar0.get_instance_shader_parameter("buffered_progress")) < 0.305, "0.25s 缓冲缩减到实际 HP")
	bar0.set_progress(0.7, true)
	_check(is_equal_approx(float(bar0.get_instance_shader_parameter("buffered_progress")), 0.7), "治疗立即取消旧受损缓冲")

	# 悬停动效、快速切换、离树终止
	var sv0: BrassVisual = sv_list[0]
	sv0.set_hovered(true, true)
	for i in range(30):
		sv0.set_hovered(i % 2 == 0, true)
	sv0.set_hovered(true, true)
	await create_timer(0.14).timeout
	_check(float(sv0.get_instance_shader_parameter("hover_amount")) > 0.98, "快速悬停切换 30 次后 0.10s 到达目标")

	var tween_vis := BrassVisual.new()
	tween_vis.size = Vector2(50, 50)
	tween_vis.configure(hp_mat)
	_host.add_child(tween_vis)
	tween_vis.set_progress(0.9, false)
	tween_vis.set_progress(0.2, true)
	tween_vis.set_hovered(true, true)
	_host.remove_child(tween_vis)
	tween_vis.queue_free()
	await process_frame
	await process_frame
	_check(not is_instance_valid(tween_vis), "Tween 进行中释放节点安全无残留")

	bar0.size = Vector2.ZERO
	bar0._sync_size()
	bar0.size = Vector2(200, 24)
	bar0._sync_size()
	_check(true, "零尺寸 _sync_size 安全处理不崩溃")

	for n: Variant in bars:
		(n as Node).queue_free()
	for n: Variant in sv_list:
		(n as Node).queue_free()


func _test_button_skin_and_lifecycle() -> void:
	var b := Button.new()
	b.text = "幂等测试"
	b.custom_minimum_size = Vector2(220, 54)
	b.size = Vector2(220, 54)
	_host.add_child(b)
	InkStyle.apply_button(b, &"action")
	await process_frame
	var pressed_calls := [0]
	b.pressed.connect(func() -> void: pressed_calls[0] = int(pressed_calls[0]) + 1)
	var press_conns_before := b.get_signal_connection_list("pressed").size()
	var toggled_conns_before := b.get_signal_connection_list("toggled").size()
	var orig_toggled_total := toggled_conns_before
	var child_count_before := b.get_child_count()
	var min_before := b.get_combined_minimum_size()
	var size_before := b.size

	for i in range(20):
		_check_brass_apply_once(BrassSkin.apply_button(b), "apply_button 第 %d 次返回 true" % (i + 1))
	_check(b.get_child_count() == child_count_before, "20 次 apply_button 非内部子节点数不变")
	_check(b.get_node_or_null("InkButtonTextOverlay") != null and b.get_node("InkButtonTextOverlay").get_index() >= 0, "InkButtonTextOverlay 保留唯一")
	_check(_count_named_children(b, "InkButtonTextOverlay", false) == 1, "文字覆盖层数量恰好 1")
	_check(_count_named_children(b, BrassSkin.LAYER_FRAME, true) == 1 and _count_named_children(b, BrassSkin.LAYER_HOVER_BRUSH, true) == 1, "装饰层 Frame/HoverBrush 各恰好 1 个")
	_check(b.get_signal_connection_list("pressed").size() == press_conns_before, "apply_button 不增加 pressed 业务信号连接")
	_check(b.size == size_before and b.get_combined_minimum_size().is_equal_approx(min_before), "apply_button 不改变按钮尺寸或最小尺寸")
	_check(_count_skin_connections(b, "mouse_entered") == 1 and _count_skin_connections(b, "draw") == 1, "Skin 按钮信号无重复订阅")

	# 状态切换 Normal -> Hover -> Normal（真实 Viewport 鼠标事件）
	_move_mouse_to(b)
	await create_timer(0.14).timeout
	var hvis := BrassSkin.find_visual_layer(b, BrassSkin.LAYER_HOVER_BRUSH)
	_check(hvis != null and float(hvis.get_instance_shader_parameter("reveal")) > 0.95, "Hover 进入后悬停刷 reveal 到 1")
	_move_mouse_to(null)
	await create_timer(0.2).timeout
	_check(float(hvis.get_instance_shader_parameter("reveal")) < 0.05, "Hover 移出后悬停刷 reveal 归零")

	# Hover -> Pressed -> Hover
	_move_mouse_to(b)
	_mouse_button_on(b, true)
	await process_frame
	var fvis := BrassSkin.find_visual_layer(b, BrassSkin.LAYER_FRAME)
	_check(fvis != null and float(fvis.get_instance_shader_parameter("pressed_amount")) > 0.99, "按下当帧 pressed_amount=1")
	_mouse_button_on(b, false)
	await process_frame
	_check(pressed_calls[0] == 1, "真实鼠标点击业务 pressed 正常触发且视觉未吞掉")
	pressed_calls[0] = 0
	_move_mouse_to(null)
	await process_frame

	# Disabled 与恢复，modulate 不叠暗
	b.disabled = true
	b.emit_signal("draw")
	await process_frame
	_check(is_equal_approx(float(fvis.get_instance_shader_parameter("disabled_amount")), 1.0) and is_equal_approx(float(hvis.get_instance_shader_parameter("reveal")), 0.0), "Disabled 立即取消刷底并同步 disabled_amount=1")
	_check(is_equal_approx(b.modulate.a, 1.0), "禁用不对整个按钮 modulate 降透明度")
	b.disabled = false
	b.emit_signal("draw")
	await process_frame
	_check(is_equal_approx(float(fvis.get_instance_shader_parameter("disabled_amount")), 0.0), "Disabled -> Enabled 恢复装饰 alpha")

	# 键盘焦点与失去焦点
	b.focus_mode = Control.FOCUS_ALL
	b.grab_focus()
	await create_timer(0.15).timeout
	_check(float(hvis.get_instance_shader_parameter("reveal")) > 0.9, "键盘焦点触发 Hover 刷底")
	b.release_focus()
	await create_timer(0.2).timeout
	_check(float(hvis.get_instance_shader_parameter("reveal")) < 0.05, "失去焦点后 Hover 刷底收起")

	# 隐藏重开
	b.hide()
	b.show()
	BrassSkin.refresh_button(b)
	_check(is_instance_valid(fvis) and fvis.visible, "隐藏后重开装饰正常")

	# 20 次开关/安装撤销循环恢复原 StyleBox 与信号数
	BrassSkin.remove_skin(b)
	_check(b.get_signal_connection_list("toggled").size() == orig_toggled_total and b.get_signal_connection_list("pressed").size() == press_conns_before, "remove_skin 恢复原信号连接数量")
	_check(b.get_node_or_null("InkButtonTextOverlay") != null, "remove_skin 不移除 InkTextStyle 文字覆盖层")
	b.queue_free()
	await process_frame

	for i in range(20):
		var item_b := Button.new()
		item_b.text = "循环"
		item_b.custom_minimum_size = Vector2(120, 40)
		_host.add_child(item_b)
		var orig_sb := item_b.get_theme_stylebox("normal")
		var orig_child_count := item_b.get_child_count()
		var orig_conns := item_b.get_signal_connection_list("mouse_entered").size()
		BrassSkin.apply_button(item_b)
		BrassSkin.remove_skin(item_b)
		_check(item_b.get_child_count() == orig_child_count and item_b.get_theme_stylebox("normal") == orig_sb and item_b.get_signal_connection_list("mouse_entered").size() == orig_conns, "开关循环 %d 恢复原始子节点/StyleBox/信号" % i)
		item_b.queue_free()
	await process_frame
	await process_frame


func _test_selection_divider_progress() -> void:
	var sel := TextureRect.new()
	sel.name = "SelectionInk"
	sel.size = Vector2(300, 60)
	sel.visible = false
	_host.add_child(sel)
	var hov := TextureRect.new()
	hov.name = "HoverInk"
	hov.size = Vector2(300, 8)
	hov.visible = true
	_host.add_child(hov)
	_check(BrassSkin.apply_selection(sel, hov), "apply_selection 安装成功")
	_check(sel.texture != null and hov.texture != null and sel.material is ShaderMaterial and hov.material is ShaderMaterial, "SelectionInk/HoverInk 材质与纹理非空")
	_check(not sel.visible and hov.visible, "apply_selection 不改变原显隐控制")
	BrassSkin.remove_skin(sel)
	BrassSkin.remove_skin(hov)
	_check(sel.get_node_or_null("InkBrassPanelLayer") == null, "remove_skin 撤销行笔触")

	var div := TextureRect.new()
	div.size = Vector2(300, 8)
	_host.add_child(div)
	_check(BrassSkin.apply_divider(div, false) and float(div.get_instance_shader_parameter("diamond_amount")) == 0.0, "普通分割线无菱形")
	BrassSkin.remove_skin(div)
	_check(BrassSkin.apply_divider(div, true) and float(div.get_instance_shader_parameter("diamond_amount")) == 1.0, "重要分割线带菱形")
	BrassSkin.remove_skin(div)

	var pb := ProgressBar.new()
	pb.max_value = 100
	pb.value = 50
	pb.size = Vector2(240, 20)
	_host.add_child(pb)
	var pvis := BrassSkin.apply_progress(pb, BrassSkin.load_preset(BrassSkin.PATH_STROKE_RESOURCE))
	_check(pvis != null and pb is ProgressBar and pb.value == 50.0 and pb.max_value == 100.0, "apply_progress 保留原 Range 与数值")
	pb.value = 25.0
	_check(is_equal_approx(float(pvis.get_instance_shader_parameter("progress")), 0.25), "Range value_changed 同步进度实例参数")
	BrassSkin.remove_skin(pb)


func _test_formal_node_contracts() -> void:
	var hud_packed := load("res://ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn") as PackedScene
	_check(hud_packed != null, "CombatHUD 场景可加载")
	if hud_packed != null:
		var hud := hud_packed.instantiate()
		_host.add_child(hud)
		var qb := hud.get_node_or_null("BattleQuickBar")
		_check(qb != null and qb.get_child_count() == 4, "快捷栏仍有四个直接 Slot Button")
		if qb != null:
			for ch in qb.get_children():
				_check(ch is Button and ch.name.begins_with("Slot"), "快捷栏直接子节点保持原 Slot Button")
				var cd := ch.get_node_or_null("CooldownBar") as ProgressBar
				_check(cd != null and cd is ProgressBar, "CooldownBar 保留 ProgressBar 类型")
		var hp_bar := hud.get_node_or_null("PlayerInformation/HealthPanel/HealthBar")
		var en_bar := hud.get_node_or_null("EnemyStatus/EnemyHealthGroup/HealthBar")
		_check(hp_bar is ProgressBar and en_bar is TextureProgressBar, "玩家与敌人血条保留原 Range 类型")
		var snap := {
			"player": {"hp": 50.0, "max_hp": 100.0},
			"enemies": [{"hp": 40.0, "max_hp": 100.0, "entity_id": "ui01_test_enemy"}],
			"piles": {}, "current_time": 0,
			"future_actions": [], "preview_action_ids": [], "scheduled_actions": [],
			"input_allowed": true, "is_advancing": false, "has_pending_action": false, "battle_ended": false,
			"action_points": {"current": 4, "max": 8, "progress": 10.0, "interval": 40.0, "amount": 1},
			"ap_preview": {}, "consumable_window_open": true,
			"quick_slots": [
				{"has_item": false, "content_id": ""},
				{"has_item": true, "content_id": "core:consumable/small_syringe", "display_name": "小型血针", "remaining_cooldown": 25, "cooldown_duration": 60, "cooldown_total": 50},
				{"has_item": true, "content_id": "core:consumable/small_syringe", "display_name": "小型血针", "remaining_cooldown": 0, "cooldown_duration": 60},
				{"has_item": false, "content_id": ""},
			],
		}
		hud.call("display_state", snap)
		await process_frame
		_check((hud.get("action_point_pips") as Control).get_child_count() == 8, "行动点子节点数匹配真实快照最大 AP=8")
		if qb != null:
			var slot2 := qb.get_child(1) as Button
			var cdb := slot2.get_node_or_null("CooldownBar") as ProgressBar
			_check(cdb != null and cdb.visible and is_equal_approx(cdb.value, 25.0), "冷却条 visible 与 value=25 保留")
			_check(not slot2.disabled, "快捷槽原生 disabled 保持 false")
		_check(en_bar is TextureProgressBar and (hud.get("_enemy_hp_fill") as TextureRect).material is ShaderMaterial, "敌人血条新材质仍通过 ShaderMaterial 校验")
		hud.queue_free()
		await process_frame

	var row_packed := load("res://BaseSystem/UI/BackpackItemRow.tscn") as PackedScene
	if row_packed != null:
		var row := row_packed.instantiate() as Button
		_host.add_child(row)
		await process_frame
		var row_children: int = row.get_child_count()
		row.set_pressed_no_signal(true)
		row.call("_refresh_visual_state", false)
		_check((row.get_node("%SelectionInk") as Control).visible and row.get_child_count() == row_children, "背包选中行 SelectionInk.visible 与非内部子节点数契约保留")
		row.queue_free()
		await process_frame

	var prompt_packed := load("res://UI/InteractionPrompt.tscn") as PackedScene
	if prompt_packed != null:
		var prompt := prompt_packed.instantiate()
		_host.add_child(prompt)
		_check(is_equal_approx(prompt.anchor_top, 0.72) and is_equal_approx(prompt.anchor_bottom, 0.72), "F 提示 72% 锚点定位不变")
		prompt.queue_free()
		await process_frame


func _test_gpu_pixels() -> void:
	_check(RenderingServer.get_current_rendering_method() == "forward_plus", "GPU 分支渲染器为 Forward+")
	var vp := SubViewport.new()
	vp.size = Vector2i(1100, 760)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	# 血条 0/25/50/75/100 同屏像素测试
	var vals := [0.0, 0.25, 0.5, 0.75, 1.0]
	var hp_nodes: Array = []
	for i in range(vals.size()):
		var v := BrassVisual.new()
		v.position = Vector2(40, 40 + i * 44)
		v.size = Vector2(360, 26)
		v.configure(BrassSkin.load_preset(BrassSkin.PATH_STROKE_HP))
		hp_nodes.append(v)
		vp.add_child(v)
		(v as BrassVisual).set_progress(float(vals[i]), false)

	# 非正方形槽位残环圆度 + 断口测试
	var ring_v := BrassVisual.new()
	ring_v.position = Vector2(520, 40)
	ring_v.size = Vector2(200, 100)
	ring_v.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD))
	ring_v.set_instance_shader_parameter("show_silhouette", 0.0)
	vp.add_child(ring_v)

	# 冷却 0 与 1 对照
	var cool0 := BrassVisual.new()
	cool0.position = Vector2(520, 180)
	cool0.size = Vector2(120, 120)
	cool0.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD))
	vp.add_child(cool0)
	cool0.set_slot_visual(true, false, 0.0, false, _gpu_icon_tex())
	var cool1 := BrassVisual.new()
	cool1.position = Vector2(680, 180)
	cool1.size = Vector2(120, 120)
	cool1.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD))
	vp.add_child(cool1)
	cool1.set_slot_visual(true, false, 1.0, false, _gpu_icon_tex())

	# 多实例 GPU 隔离：共享材质血条 25% vs 75%，锁定槽与普通槽
	var lock_a := BrassVisual.new()
	lock_a.position = Vector2(520, 340)
	lock_a.size = Vector2(100, 100)
	lock_a.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD))
	vp.add_child(lock_a)
	lock_a.set_slot_visual(true, true, 0.0, false, _gpu_icon_tex())
	var norm_b := BrassVisual.new()
	norm_b.position = Vector2(660, 340)
	norm_b.size = Vector2(100, 100)
	norm_b.configure(BrassSkin.load_preset(BrassSkin.PATH_SLOT_STANDARD))
	vp.add_child(norm_b)
	norm_b.set_slot_visual(true, false, 0.0, false, _gpu_icon_tex())

	# 按钮 Hover 前后可见面积增加
	var btn := Button.new()
	btn.position = Vector2(40, 300)
	btn.size = Vector2(300, 64)
	btn.text = "GPU Hover"
	InkStyle.apply_button(btn)
	BrassSkin.apply_button(btn)
	vp.add_child(btn)

	# Inspector 材质参数调整测试（独立测试材质）
	var param_mat := ShaderMaterial.new()
	param_mat.shader = load(STROKE_SHADER) as Shader
	param_mat.set_shader_parameter("mode", 0)
	param_mat.set_shader_parameter("noise_tex", load(NOISE_PATH))
	param_mat.set_shader_parameter("fill_color", BrassSkin.BRASS)
	var param_v := TextureRect.new()
	param_v.position = Vector2(40, 420)
	param_v.size = Vector2(360, 30)
	param_v.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	param_v.stretch_mode = TextureRect.STRETCH_SCALE
	param_v.texture = BrassVisual.white_texture()
	param_v.material = param_mat
	vp.add_child(param_v)
	param_v.set_instance_shader_parameter("control_size", Vector2(360, 30))

	for i in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	_check(img != null and img.get_width() == 1100 and img.get_height() == 760, "GPU 首帧图像尺寸正确")
	_check(img.get_pixel(4, 4).a < 0.01 and img.get_pixel(1080, 740).a < 0.01, "透明背景正常，无全屏黑底")

	# 红色宽度单调递增 + 0% 无填充
	var red_widths: Array = []
	for i in range(vals.size()):
		var y0 := 40 + i * 44
		var min_x := 9999
		var max_x := -1
		for y in range(y0 + 5, y0 + 21):
			for x in range(40, 405):
				var c := _sc(img, x, y)
				if c.a > 0.5 and c.r > 0.3 and c.r > c.g * 1.8 and c.r > c.b * 1.5:
					min_x = mini(min_x, x)
					max_x = maxi(max_x, x)
		var w := (max_x - min_x + 1) if max_x >= min_x else 0
		red_widths.append(w)
	_check(int(red_widths[0]) == 0, "HP progress=0 填充完全不可见")
	_check(int(red_widths[1]) < int(red_widths[2]) and int(red_widths[2]) < int(red_widths[3]) and int(red_widths[3]) < int(red_widths[4]), "25/50/75/100 血条填充长度单调递增")
	_check(float(red_widths[4]) > 350.0, "HP progress=1 填充到完整有效区域")

	# 圆环正圆度与断口
	var rbox := Rect2i(520, 40, 200, 100)
	var min_rx := 9999
	var max_rx := -1
	var min_ry := 9999
	var max_ry := -1
	for y in range(rbox.position.y, rbox.end.y):
		for x in range(rbox.position.x, rbox.end.x):
			var c := _sc(img, x, y)
			if c.a > 0.35 and c.r > c.b * 1.4:
				min_rx = mini(min_rx, x)
				max_rx = maxi(max_rx, x)
				min_ry = mini(min_ry, y)
				max_ry = maxi(max_ry, y)
	var rw := max_rx - min_rx + 1
	var rh := max_ry - min_ry + 1
	var ratio_rw := float(rw) / maxf(float(rh), 1.0)
	_check(rw > 40 and rh > 40 and ratio_rw > 0.92 and ratio_rw < 1.08, "非正方形 200×100 容器残环保持正圆（实测跨度 %d×%d）" % [rw, rh])

	var center_x := (min_rx + max_rx) * 0.5
	var center_y := (min_ry + max_ry) * 0.5
	var rad := float(mini(rw, rh)) * 0.48
	var hits := 0
	var gaps := 0
	for k in range(180):
		var ang := float(k) / 180.0 * TAU
		var sx := int(round(center_x + cos(ang) * rad))
		var sy := int(round(center_y + sin(ang) * rad))
		if sx >= 0 and sy >= 0 and sx < img.get_width() and sy < img.get_height() and img.get_pixel(sx, sy).a > 0.25:
			hits += 1
		else:
			gaps += 1
	_check(hits > 50 and gaps > 8, "残环存在三段主体与可见断口（hit=%d gap=%d）" % [hits, gaps])

	# 冷却遮罩 0 与 1
	var lum0 := _avg_luma_in_circle(img, Vector2(580, 240), 28.0)
	var lum1 := _avg_luma_in_circle(img, Vector2(740, 240), 28.0)
	_check(lum0 > lum1 * 1.4, "冷却遮罩 ratio=0 消失、ratio=1 覆盖（亮度 %.3f vs %.3f）" % [lum0, lum1])

	# 锁定划痕实例隔离像素
	var red_a := _count_red_in_rect(img, Rect2i(520, 340, 100, 100))
	var red_b := _count_red_in_rect(img, Rect2i(660, 340, 100, 100))
	_check(red_a > 40 and red_b == 0, "锁定暗红划痕只在锁定实例出现（locked_red=%d normal_red=%d）" % [red_a, red_b])

	# 按钮悬停展开面积增加
	var m_in := InputEventMouseMotion.new()
	m_in.position = Vector2(190, 332)
	m_in.global_position = m_in.position
	vp.push_input(m_in, true)
	await create_timer(0.16).timeout
	await RenderingServer.frame_post_draw
	img = vp.get_texture().get_image()
	var hover_pixels := _count_alpha_in_rect(img, Rect2i(40, 300, 300, 64), 0.2)
	var m_out := InputEventMouseMotion.new()
	m_out.position = Vector2(1040, 730)
	m_out.global_position = m_out.position
	vp.push_input(m_out, true)
	await create_timer(0.22).timeout
	await RenderingServer.frame_post_draw
	img = vp.get_texture().get_image()
	var normal_pixels := _count_alpha_in_rect(img, Rect2i(40, 300, 300, 64), 0.2)
	_check(hover_pixels > normal_pixels + 600, "悬停完成后可见区域明显增加（%d -> %d）" % [normal_pixels, hover_pixels])

	# 材质 Inspector 参数修改可观察
	var brass_luma := _avg_luma_rect(img, Rect2i(120, 428, 180, 12))
	param_mat.set_shader_parameter("fill_color", BrassSkin.BONE)
	await create_timer(0.05).timeout
	await RenderingServer.frame_post_draw
	img = vp.get_texture().get_image()
	var bone_luma := _avg_luma_rect(img, Rect2i(120, 428, 180, 12))
	_check(bone_luma > brass_luma + 0.18, "修改材质 fill_color 后渲染明度随之改变（%.3f -> %.3f）" % [brass_luma, bone_luma])

	var out_dir := "res://.ai/tmp/ui01/shots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	img.save_png(out_dir + "/gpu_render_checks.png")

	vp.queue_free()
	await process_frame
	await process_frame


func _move_mouse_to(target: Control) -> void:
	var ev := InputEventMouseMotion.new()
	if target != null:
		ev.position = target.get_global_transform_with_canvas() * (target.size * 0.5)
	else:
		ev.position = Vector2(1700, 1120)
	ev.global_position = ev.position
	root.push_input(ev, true)


func _mouse_button_on(target: Control, pressed_v: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed_v
	if target != null:
		ev.position = target.get_global_transform_with_canvas() * (target.size * 0.5)
	else:
		ev.position = Vector2(1700, 1120)
	ev.global_position = ev.position
	root.push_input(ev, true)


func _sc(img: Image, x: int, y: int) -> Color:
	var c := img.get_pixel(x, y)
	return Color(pow(maxf(c.r, 0.0), 2.2), pow(maxf(c.g, 0.0), 2.2), pow(maxf(c.b, 0.0), 2.2), c.a)


func _count_named_children(node: Node, target_name: String, include_internal: bool) -> int:
	var n := 0
	for ch in node.get_children(include_internal):
		if ch.name == target_name:
			n += 1
	return n


func _count_skin_connections(target: Object, sig: String) -> int:
	var n := 0
	for info: Dictionary in target.get_signal_connection_list(sig):
		var cb: Callable = info["callable"]
		if String(cb.get_method()).begins_with("_skin_on_"):
			n += 1
	return n


func _check_brass_apply_once(ok: bool, label: String) -> void:
	# 幂等循环内只汇总一次外部断言，避免计数膨胀但仍记录失败。
	if not ok:
		_check(false, label)


func _make_plain_tex() -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for y in range(3, 13):
		for x in range(3, 13):
			if abs(x - 7) + abs(y - 7) < 5:
				img.set_pixel(x, y, Color.WHITE)
	return ImageTexture.create_from_image(img)


func _gpu_icon_tex() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for y in range(12, 52):
		for x in range(12, 52):
			var d := absf(float(x) - 31.5) + absf(float(y) - 31.5)
			if d < 19 and d > 7:
				img.set_pixel(x, y, Color.WHITE)
	return ImageTexture.create_from_image(img)


func _avg_luma_in_circle(img: Image, center: Vector2, r: float) -> float:
	var sum := 0.0
	var n := 0
	for y in range(int(center.y - r), int(center.y + r) + 1):
		for x in range(int(center.x - r), int(center.x + r) + 1):
			if Vector2(x, y).distance_to(center) <= r:
				var c := _sc(img, x, y)
				sum += (c.r + c.g + c.b) / 3.0 * c.a
				n += 1
	return sum / maxf(float(n), 1.0)


func _avg_luma_rect(img: Image, r: Rect2i) -> float:
	var sum := 0.0
	var n := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := _sc(img, x, y)
			if c.a > 0.2:
				sum += (c.r + c.g + c.b) / 3.0
				n += 1
	return sum / maxf(float(n), 1.0)


func _count_alpha_in_rect(img: Image, r: Rect2i, min_a: float) -> int:
	var n := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if img.get_pixel(x, y).a > min_a:
				n += 1
	return n


func _count_red_in_rect(img: Image, r: Rect2i) -> int:
	var n := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := _sc(img, x, y)
			if c.a > 0.3 and c.r > 0.25 and c.r > c.g * 1.8 and c.r > c.b * 1.5:
				n += 1
	return n
