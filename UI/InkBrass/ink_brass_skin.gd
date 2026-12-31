## 枯笔暗金静态 UI 表现辅助：为现有按钮、面板、列表笔触、分割线和进度条安装局部共享材质装饰。
## 无全局节点表、无 SceneTree 扫描、无业务查询；重复安装幂等，支持 remove_skin 局部撤销。
class_name InkBrassSkin
extends RefCounted

const VisualScript = preload("res://UI/InkBrass/ink_brass_visual.gd")

const INK_BLACK := Color(0.031373, 0.039216, 0.047059, 1.0)
const CHARCOAL := Color(0.078431, 0.090196, 0.101961, 1.0)
const BONE := Color(0.894118, 0.913725, 0.847059, 1.0)
const BRASS := Color(0.619608, 0.458824, 0.247059, 1.0)
const RUST := Color(0.478431, 0.172549, 0.149020, 1.0)

const PANEL_VARIANT_STANDARD := 0
const PANEL_VARIANT_SECONDARY := 1
const PANEL_VARIANT_BUTTON := 2
const PANEL_VARIANT_KEYCAP := 3
const PANEL_VARIANT_TOOLTIP := 4
const PANEL_VARIANT_SELECTED := 5

const PATH_STROKE_BRASS := "res://Arts/UI/InkBrass/Materials/stroke_brass.tres"
const PATH_STROKE_BONE := "res://Arts/UI/InkBrass/Materials/stroke_bone.tres"
const PATH_STROKE_HP := "res://Arts/UI/InkBrass/Materials/stroke_hp.tres"
const PATH_STROKE_RESOURCE := "res://Arts/UI/InkBrass/Materials/stroke_resource.tres"
const PATH_STROKE_HOVER := "res://Arts/UI/InkBrass/Materials/stroke_hover.tres"
const PATH_STROKE_DIVIDER := "res://Arts/UI/InkBrass/Materials/stroke_divider.tres"
const PATH_STROKE_STAMINA := "res://Arts/UI/InkBrass/Materials/stroke_stamina.tres"
const PATH_SLOT_STANDARD := "res://Arts/UI/InkBrass/Materials/slot_standard.tres"
const PATH_PANEL_STANDARD := "res://Arts/UI/InkBrass/Materials/panel_standard.tres"
const PATH_PANEL_SECONDARY := "res://Arts/UI/InkBrass/Materials/panel_secondary.tres"
const PATH_PANEL_BUTTON := "res://Arts/UI/InkBrass/Materials/panel_button.tres"
const PATH_PANEL_KEYCAP := "res://Arts/UI/InkBrass/Materials/panel_keycap.tres"
const PATH_PANEL_TOOLTIP := "res://Arts/UI/InkBrass/Materials/panel_tooltip.tres"
const PATH_PANEL_SELECTED := "res://Arts/UI/InkBrass/Materials/panel_selected.tres"

const BUTTON_STYLE_KEYS := ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]
const PROGRESS_STYLE_KEYS := ["background", "fill"]

const _META_STYLES := &"_ink_brass_styles"
const _META_TEX := &"_ink_brass_tex"
const _META_COLOR := &"_ink_brass_color"
const _META_CONNS := &"_ink_brass_conns"
const _META_BTN_STATE := &"_ink_brass_btn_state"
const _META_BTN_DOWN := &"_ink_brass_btn_down"
const _META_PANEL_STYLED := &"_ink_brass_panel_styled"
const _META_PROG_BUF := &"_ink_brass_prog_buf"

const LAYER_FRAME := "InkBrassButtonFrame"
const LAYER_HOVER_BRUSH := "InkBrassHoverBrush"
const LAYER_PANEL := "InkBrassPanelLayer"
const LAYER_PROGRESS := "InkBrassProgressLayer"


# 加载并校验共享材质预设；失败时输出明确错误并返回 null。
static func load_preset(path: String) -> ShaderMaterial:
	if not ResourceLoader.exists(path):
		push_error("[InkBrassSkin] 材质资源不存在：%s" % path)
		return null
	var res := ResourceLoader.load(path)
	if not res is ShaderMaterial:
		push_error("[InkBrassSkin] 资源不是 ShaderMaterial：%s" % path)
		return null
	var mat := res as ShaderMaterial
	if mat.shader == null:
		push_error("[InkBrassSkin] 材质缺少 Shader：%s" % path)
		return null
	return mat


# 返回共享 1×1 白色绘制输入纹理。
static func white_texture() -> Texture2D:
	return VisualScript.white_texture()


# 为普通操作按钮安装断角外框与横向枯笔悬停刷，保留原生按钮属性、信号与文字覆盖层。
static func apply_button(button: Button) -> bool:
	if button == null or not is_instance_valid(button):
		push_error("[InkBrassSkin] apply_button 失败：按钮为空。")
		return false
	var frame_mat := load_preset(PATH_PANEL_BUTTON)
	var hover_mat := load_preset(PATH_STROKE_HOVER)
	if frame_mat == null or hover_mat == null:
		return false

	_capture_style_list(button, BUTTON_STYLE_KEYS)
	# 先创建悬停刷再创建外框，使外框断角与按压层绘制在悬停刷上方。
	var had_brush := _find_layer(button, LAYER_HOVER_BRUSH) != null
	var hover_vis := _ensure_visual_layer(button, LAYER_HOVER_BRUSH, hover_mat, true)
	var frame_vis := _ensure_visual_layer(button, LAYER_FRAME, frame_mat, true)
	if hover_vis == null or frame_vis == null:
		push_error("[InkBrassSkin] apply_button 安装装饰层失败，保留原按钮表现。")
		return false
	if not had_brush:
		hover_vis.set_hovered(false, false)

	make_button_styles_transparent(button)

	_bind_signal_once(button, "mouse_entered", Callable(InkBrassSkin, "_skin_on_btn_mouse_enter").bind(button))
	_bind_signal_once(button, "mouse_exited", Callable(InkBrassSkin, "_skin_on_btn_mouse_exit").bind(button))
	_bind_signal_once(button, "focus_entered", Callable(InkBrassSkin, "_skin_on_btn_focus_enter").bind(button))
	_bind_signal_once(button, "focus_exited", Callable(InkBrassSkin, "_skin_on_btn_focus_exit").bind(button))
	_bind_signal_once(button, "button_down", Callable(InkBrassSkin, "_skin_on_btn_down").bind(button))
	_bind_signal_once(button, "button_up", Callable(InkBrassSkin, "_skin_on_btn_up").bind(button))
	_bind_signal_once(button, "toggled", Callable(InkBrassSkin, "_skin_on_btn_toggled").bind(button))
	_bind_signal_once(button, "draw", Callable(InkBrassSkin, "_skin_on_btn_draw").bind(button))

	refresh_button(button)
	return true


# 按按钮当前禁用、按压、悬停、焦点与选中状态同步装饰层；状态未变时不重复写入。
static func refresh_button(button: Button) -> void:
	if button == null or not is_instance_valid(button):
		return
	var frame_vis := _find_layer(button, LAYER_FRAME)
	var hover_vis := _find_layer(button, LAYER_HOVER_BRUSH)
	if frame_vis == null or hover_vis == null:
		return

	var draw_mode := button.get_draw_mode()
	var down_flag := bool(button.get_meta(_META_BTN_DOWN, false))
	var pressed_vis := down_flag or draw_mode == BaseButton.DRAW_PRESSED or draw_mode == BaseButton.DRAW_HOVER_PRESSED
	if button.toggle_mode and not down_flag:
		pressed_vis = false
	var hovered := not button.disabled and not pressed_vis and (
		draw_mode == BaseButton.DRAW_HOVER or button.is_hovered() or (button.has_focus() and button.focus_mode != Control.FOCUS_NONE)
	)
	var state_key := [button.disabled, pressed_vis, hovered, button.button_pressed]
	var old_key: Variant = button.get_meta(_META_BTN_STATE) if button.has_meta(_META_BTN_STATE) else null
	if old_key is Array and (old_key as Array) == state_key:
		return
	button.set_meta(_META_BTN_STATE, state_key)

	frame_vis.set_disabled_visual(button.disabled)
	frame_vis.set_pressed_visual(pressed_vis and not button.disabled)
	frame_vis.set_selected_visual(button.button_pressed)
	hover_vis.set_disabled_visual(button.disabled)
	hover_vis.set_hovered(hovered and not button.disabled, true)


# 为 Panel、PanelContainer 或 ColorRect 安装共享面板表现，保留布局、边距、鼠标行为与原内容子节点。
# replace_stylebox=false 时只挂内部覆盖绘制层，不写入局部 theme_override_styles/panel（供要求局部覆盖为 null 的宿主）。
static func apply_panel(panel: Control, variant: int, replace_stylebox: bool = true, pad: float = 0.0) -> bool:
	if panel == null or not is_instance_valid(panel):
		push_error("[InkBrassSkin] apply_panel 失败：目标为空。")
		return false
	var path := _panel_path_for_variant(variant)
	var mat := load_preset(path)
	if mat == null:
		return false

	if replace_stylebox and not bool(panel.get_meta(_META_PANEL_STYLED, false)):
		if panel is ColorRect:
			if not panel.has_meta(_META_COLOR):
				panel.set_meta(_META_COLOR, (panel as ColorRect).color)
			(panel as ColorRect).color = Color(0.0, 0.0, 0.0, 0.0)
			panel.set_meta(_META_PANEL_STYLED, true)
		elif panel.has_theme_stylebox("panel") or panel.get("theme_override_styles/panel") != null or _is_panel_like(panel):
			_capture_style_list(panel, ["panel"])
			var info: Dictionary = (panel.get_meta(_META_STYLES) as Dictionary)["panel"]
			panel.add_theme_stylebox_override("panel", _make_transparent_style_from_info(info))
			panel.set_meta(_META_PANEL_STYLED, true)

	if pad > 0.0:
		panel.set_meta(&"_ib_panel_pad", pad)
	var vis := _ensure_visual_layer(panel, LAYER_PANEL, mat, false)
	if vis == null:
		return false
	if pad > 0.0:
		vis.position = Vector2(-pad, -pad) if vis.get_parent() is Node2D else Vector2.ZERO
		if vis.get_parent() is Node2D:
			vis.size = panel.size + Vector2(pad * 2.0, pad * 2.0)
		else:
			vis.offset_left = -pad
			vis.offset_top = -pad
			vis.offset_right = pad
			vis.offset_bottom = pad
	_bind_signal_once(panel, "mouse_entered", Callable(InkBrassSkin, "_skin_on_panel_hover").bind(panel, true))
	_bind_signal_once(panel, "mouse_exited", Callable(InkBrassSkin, "_skin_on_panel_hover").bind(panel, false))
	return true


# 仅将面板的局部 panel 样式替换为保留边距的透明替代，不添加装饰子节点。
static func make_panel_transparent(panel: Control) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	if bool(panel.get_meta(_META_PANEL_STYLED, false)):
		return
	_capture_style_list(panel, ["panel"])
	var info: Dictionary = (panel.get_meta(_META_STYLES) as Dictionary)["panel"]
	panel.add_theme_stylebox_override("panel", _make_transparent_style_from_info(info))
	panel.set_meta(_META_PANEL_STYLED, true)


# 接管原 SelectionInk 与 HoverInk 的非文字笔触，保留节点名称、类型、显隐与业务来源。
static func apply_selection(selection: CanvasItem, hover: CanvasItem) -> bool:
	if selection == null or not is_instance_valid(selection):
		push_error("[InkBrassSkin] apply_selection 失败：selection 为空。")
		return false
	var sel_mat := load_preset(PATH_PANEL_SELECTED)
	var hov_mat := load_preset(PATH_STROKE_BRASS)
	if sel_mat == null or hov_mat == null:
		return false
	if not _apply_tex_material(selection, sel_mat, 0.0):
		return false
	selection.set_instance_shader_parameter("selected_amount", 1.0)
	if hover != null and is_instance_valid(hover):
		if not _apply_tex_material(hover, hov_mat, 0.0):
			return false
	return true


# 将已有 TextureRect 接管为指定枯笔笔触材质（如 stroke_brass），保留节点显隐与尺寸契约。
static func apply_stroke(target: TextureRect, preset_path: String) -> bool:
	if target == null or not is_instance_valid(target):
		push_error("[InkBrassSkin] apply_stroke 失败：目标为空。")
		return false
	var mat := load_preset(preset_path)
	if mat == null:
		return false
	return _apply_tex_material(target, mat, 0.0)


# 将已有 TextureRect 接管为枯笔分割线；important 时显示中央骨白菱形，普通分割线不显示菱形。
static func apply_divider(target: TextureRect, important: bool = false) -> bool:
	if target == null or not is_instance_valid(target):
		push_error("[InkBrassSkin] apply_divider 失败：目标为空。")
		return false
	var mat := load_preset(PATH_STROKE_DIVIDER)
	if mat == null:
		return false
	if not _apply_tex_material(target, mat, 0.0):
		return false
	target.set_instance_shader_parameter("diamond_amount", 1.0 if important else 0.0)
	return true


# 为 HSeparator 保留原最小高度与间距，仅将可见线换为枯笔分割线。
static func apply_hseparator(target: Control, important: bool = false) -> bool:
	if target == null or not is_instance_valid(target):
		push_error("[InkBrassSkin] apply_hseparator 失败：目标为空。")
		return false
	var mat := load_preset(PATH_STROKE_DIVIDER)
	if mat == null:
		return false
	if target.has_theme_stylebox("separator"):
		_capture_style_list(target, ["separator"])
		var info: Dictionary = (target.get_meta(_META_STYLES) as Dictionary)["separator"]
		target.add_theme_stylebox_override("separator", _make_transparent_style_from_info(info))
	var vis := _ensure_visual_layer(target, LAYER_PANEL, mat, false)
	if vis == null:
		return false
	vis.set_instance_shader_parameter("diamond_amount", 1.0 if important else 0.0)
	vis.set_instance_shader_parameter("reveal", 1.0)
	return true


# 为 ProgressBar / TextureProgressBar 安装共享材质显示层，不替换原 Range，失败返回 null。
# buffered=true 时 Range 数值变化写入受损缓冲比例；即时状态由调用方用 set_progress(v, false) 同步。
static func apply_progress(target: Range, preset: ShaderMaterial, buffered: bool = false) -> VisualScript:
	if target == null or not is_instance_valid(target):
		push_error("[InkBrassSkin] apply_progress 失败：Range 目标为空。")
		return null
	if preset == null or not is_instance_valid(preset) or preset.shader == null:
		push_error("[InkBrassSkin] apply_progress 失败：preset 材质无效。")
		return null

	var vis := _find_layer(target, LAYER_PROGRESS)
	if vis == null:
		vis = VisualScript.new()
		vis.name = LAYER_PROGRESS
		if not vis.configure(preset):
			vis.free()
			return null
		target.add_child(vis, false, Node.INTERNAL_MODE_FRONT)
		_layout_full_rect(vis)
	else:
		if vis.material != preset:
			if not vis.configure(preset):
				return null
		_layout_full_rect(vis)

	if target is ProgressBar:
		_capture_style_list(target, PROGRESS_STYLE_KEYS)
		var saved: Dictionary = target.get_meta(_META_STYLES)
		for key: String in PROGRESS_STYLE_KEYS:
			target.add_theme_stylebox_override(key, _make_transparent_style_from_info(saved[key]))

	target.set_meta(_META_PROG_BUF, buffered)
	_bind_signal_once(target, "value_changed", Callable(InkBrassSkin, "_skin_on_range_value").bind(target))
	_bind_signal_once(target, "changed", Callable(InkBrassSkin, "_skin_on_range_changed").bind(target))
	vis.set_progress(target.ratio, false)
	return vis


# 移除本辅助在目标上创建的表现节点与信号，恢复原 StyleBox、颜色与纹理属性；不影响文字适配层。
static func remove_skin(target: Control) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target.has_meta(_META_CONNS):
		for entry: Dictionary in target.get_meta(_META_CONNS):
			var src: Object = entry.get("src") as Object
			if src != null and is_instance_valid(src) and src.has_signal(String(entry["sig"])):
				var cb: Callable = entry["cb"]
				if src.is_connected(String(entry["sig"]), cb):
					src.disconnect(String(entry["sig"]), cb)
		target.remove_meta(_META_CONNS)

	for layer_name: String in [LAYER_FRAME, LAYER_HOVER_BRUSH, LAYER_PANEL, LAYER_PROGRESS]:
		for ch in target.get_children(true):
			if ch.name == layer_name and ch is Node:
				var node := ch as Node
				if node is VisualScript:
					(node as VisualScript).reset_visual()
				target.remove_child(node)
				node.queue_free()
			elif ch is Node2D and ch.name == layer_name + "NodeHost":
				for sub in ch.get_children():
					if sub is VisualScript:
						(sub as VisualScript).reset_visual()
				target.remove_child(ch)
				ch.queue_free()

	if target.has_meta(_META_STYLES):
		var saved: Dictionary = target.get_meta(_META_STYLES)
		for key: String in saved:
			var info: Dictionary = saved[key]
			if bool(info["has"]):
				target.add_theme_stylebox_override(key, info["box"] as StyleBox)
			else:
				target.remove_theme_stylebox_override(key)
		target.remove_meta(_META_STYLES)

	if target.has_meta(_META_COLOR) and target is ColorRect:
		(target as ColorRect).color = target.get_meta(_META_COLOR)
		target.remove_meta(_META_COLOR)

	_restore_tex_material(target)
	if target.has_meta(_META_BTN_STATE):
		target.remove_meta(_META_BTN_STATE)
	if target.has_meta(_META_BTN_DOWN):
		target.remove_meta(_META_BTN_DOWN)
	if target.has_meta(_META_PANEL_STYLED):
		target.remove_meta(_META_PANEL_STYLED)
	if target.has_meta(_META_PROG_BUF):
		target.remove_meta(_META_PROG_BUF)


# 统一 Dimmer 的 RGB 为 ink_black，保留原 Alpha 与节点行为。
static func tint_dimmer(dimmer: ColorRect) -> void:
	if dimmer != null and is_instance_valid(dimmer):
		dimmer.color = Color(INK_BLACK.r, INK_BLACK.g, INK_BLACK.b, dimmer.color.a)


# 仅将按钮原生 StyleBox 换为保留边距的透明替代，供自绘外框复用。
static func make_button_styles_transparent(button: Button) -> void:
	if button == null or not is_instance_valid(button):
		return
	_capture_style_list(button, BUTTON_STYLE_KEYS)
	var saved: Dictionary = button.get_meta(_META_STYLES)
	for key: String in BUTTON_STYLE_KEYS:
		button.add_theme_stylebox_override(key, _make_transparent_style_from_info(saved[key]))


# 为内部含完整卡面贴图的候选按钮仅安装最外部断角框（画在卡面外缘，不用实心层遮卡面）。
static func apply_outer_frame_button(button: Button) -> bool:
	if button == null or not is_instance_valid(button):
		push_error("[InkBrassSkin] apply_outer_frame_button 失败：按钮为空。")
		return false
	var mat := load_preset(PATH_PANEL_BUTTON)
	if mat == null:
		return false
	make_button_styles_transparent(button)
	var vis := _find_layer(button, LAYER_FRAME)
	var is_new := vis == null
	if vis == null:
		vis = VisualScript.new()
		vis.name = LAYER_FRAME
		vis.show_behind_parent = false
		if not vis.configure(mat):
			vis.free()
			return false
		button.add_child(vis, false, Node.INTERNAL_MODE_BACK)
	_layout_full_rect(vis)
	vis.offset_left = -5.0
	vis.offset_top = -5.0
	vis.offset_right = 5.0
	vis.offset_bottom = 5.0
	if is_new:
		vis.set_hovered(false, false)
	_bind_signal_once(button, "mouse_entered", Callable(InkBrassSkin, "_skin_on_outer_btn_hover").bind(button, true))
	_bind_signal_once(button, "mouse_exited", Callable(InkBrassSkin, "_skin_on_outer_btn_hover").bind(button, false))
	_bind_signal_once(button, "focus_entered", Callable(InkBrassSkin, "_skin_on_outer_btn_focus").bind(button, true))
	_bind_signal_once(button, "focus_exited", Callable(InkBrassSkin, "_skin_on_outer_btn_focus").bind(button, false))
	_bind_signal_once(button, "draw", Callable(InkBrassSkin, "_skin_on_outer_btn_draw").bind(button))
	return true


# 为全屏遮罩型 PanelContainer 设置保留边距与原 Alpha 的 ink_black 底色替代。
static func apply_backdrop(panel: Control, fallback_alpha: float = 0.65) -> bool:
	if panel == null or not is_instance_valid(panel):
		push_error("[InkBrassSkin] apply_backdrop 失败：目标为空。")
		return false
	_capture_style_list(panel, ["panel"])
	var info: Dictionary = (panel.get_meta(_META_STYLES) as Dictionary)["panel"]
	var margins: Vector4 = info.get("margins", Vector4.ZERO)
	var alpha := float(info.get("alpha", fallback_alpha))
	var sb := _make_transparent_style(margins)
	sb.bg_color = Color(INK_BLACK.r, INK_BLACK.g, INK_BLACK.b, clampf(alpha, 0.25, 0.92))
	panel.add_theme_stylebox_override("panel", sb)
	return true


# 查找内部装饰层，按稳定节点名与类型匹配。
static func find_visual_layer(target: Node, layer_name: String) -> VisualScript:
	return _find_layer(target, layer_name)


static func _ensure_visual_layer(target: Control, layer_name: String, mat: ShaderMaterial, behind_parent: bool) -> VisualScript:
	# Box/Grid 等容器会给内部 Control 分配零尺寸槽位，此类宿主改用内部 Node2D 承载并由宿主尺寸驱动。
	var use_node_host := (target is Container and not target is PanelContainer and not target is MarginContainer)
	if use_node_host:
		var host_name := layer_name + "NodeHost"
		var host_node: Node2D = null
		for ch in target.get_children(true):
			if ch is Node2D and ch.name == host_name:
				host_node = ch as Node2D
				break
		if host_node == null:
			if not is_instance_valid(target) or mat == null:
				return null
			host_node = Node2D.new()
			host_node.name = host_name
			target.add_child(host_node, false, Node.INTERNAL_MODE_FRONT)
		var child_vis: VisualScript = null
		for sub in host_node.get_children():
			if sub is VisualScript and sub.name == layer_name:
				child_vis = sub as VisualScript
				break
		if child_vis == null:
			child_vis = VisualScript.new()
			child_vis.name = layer_name
			child_vis.show_behind_parent = false
			if not child_vis.configure(mat):
				child_vis.free()
				return null
			host_node.add_child(child_vis)
			_anchor_plain(child_vis)
		elif child_vis.material != mat:
			if not child_vis.configure(mat):
				return null
		var pad_v := float(target.get_meta(&"_ib_panel_pad", 0.0))
		child_vis.position = Vector2(-pad_v, -pad_v)
		child_vis.size = target.size + Vector2(pad_v * 2.0, pad_v * 2.0)
		_bind_signal_once(target, "resized", Callable(InkBrassSkin, "_skin_on_host_resized").bind(target, layer_name))
		return child_vis

	var existing := _find_layer(target, layer_name)
	if existing != null:
		if existing.material != mat:
			if not existing.configure(mat):
				return null
		existing.show_behind_parent = behind_parent
		_layout_full_rect(existing)
		return existing
	if not is_instance_valid(target) or mat == null:
		return null
	var vis := VisualScript.new()
	vis.name = layer_name
	vis.show_behind_parent = behind_parent
	if not vis.configure(mat):
		vis.free()
		return null
	target.add_child(vis, false, Node.INTERNAL_MODE_FRONT)
	_layout_full_rect(vis)
	vis.set_instance_shader_parameter("seed_offset", float(posmod(target.get_instance_id(), 991)) * 0.091)
	return vis


static func _anchor_plain(vis: Control) -> void:
	vis.anchor_left = 0.0
	vis.anchor_top = 0.0
	vis.anchor_right = 0.0
	vis.anchor_bottom = 0.0
	vis.offset_left = 0.0
	vis.offset_top = 0.0
	vis.offset_right = 0.0
	vis.offset_bottom = 0.0
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vis.focus_mode = Control.FOCUS_NONE


static func _find_layer(target: Node, layer_name: String) -> VisualScript:
	if target == null or not is_instance_valid(target):
		return null
	for ch in target.get_children(true):
		if ch is VisualScript and ch.name == layer_name:
			return ch as VisualScript
		if ch is Node2D:
			for sub in ch.get_children():
				if sub is VisualScript and sub.name == layer_name:
					return sub as VisualScript
	return null


static func _layout_full_rect(vis: Control) -> void:
	vis.anchor_left = 0.0
	vis.anchor_top = 0.0
	vis.anchor_right = 1.0
	vis.anchor_bottom = 1.0
	vis.offset_left = 0.0
	vis.offset_top = 0.0
	vis.offset_right = 0.0
	vis.offset_bottom = 0.0
	vis.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vis.grow_vertical = Control.GROW_DIRECTION_BOTH
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vis.focus_mode = Control.FOCUS_NONE


static func _apply_tex_material(target: CanvasItem, mat: ShaderMaterial, seed_v: float) -> bool:
	if target is TextureRect:
		var tex := target as TextureRect
		if not tex.has_meta(_META_TEX):
			tex.set_meta(_META_TEX, {
				"texture": tex.texture,
				"material": tex.material,
				"expand_mode": tex.expand_mode,
				"stretch_mode": tex.stretch_mode,
			})
		tex.texture = white_texture()
		tex.material = mat
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_SCALE
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tex.set_instance_shader_parameter("control_size", tex.size)
		tex.set_instance_shader_parameter("seed_offset", seed_v)
		_bind_signal_once(tex, "resized", Callable(InkBrassSkin, "_skin_on_tex_resized").bind(tex))
		return true
	if target is Control:
		return apply_panel(target as Control, PANEL_VARIANT_SELECTED)
	return false


static func _restore_tex_material(target: Control) -> void:
	if target.has_meta(_META_TEX) and target is TextureRect:
		var tex := target as TextureRect
		var info: Dictionary = tex.get_meta(_META_TEX)
		tex.texture = info["texture"] as Texture2D
		tex.material = info["material"] as Material
		tex.expand_mode = int(info["expand_mode"])
		tex.stretch_mode = int(info["stretch_mode"])
		tex.remove_meta(_META_TEX)


static func _capture_style_list(target: Control, keys: Array) -> void:
	if not target.has_meta(_META_STYLES):
		target.set_meta(_META_STYLES, {})
	var saved: Dictionary = target.get_meta(_META_STYLES)
	for key_v: Variant in keys:
		var key := String(key_v)
		if saved.has(key):
			continue
		var has_local := target.has_theme_stylebox_override(key)
		var local_box := target.get_theme_stylebox(key) if has_local else null
		var resolved := target.get_theme_stylebox(key)
		var orig_alpha := 0.85
		if resolved is StyleBoxFlat:
			orig_alpha = (resolved as StyleBoxFlat).bg_color.a
		saved[key] = {
			"has": has_local,
			"box": local_box,
			"margins": _style_margins(resolved),
			"alpha": orig_alpha,
		}


static func _style_margins(style: StyleBox) -> Vector4:
	if style == null:
		return Vector4.ZERO
	return Vector4(style.get_margin(SIDE_LEFT), style.get_margin(SIDE_TOP), style.get_margin(SIDE_RIGHT), style.get_margin(SIDE_BOTTOM))


static func _make_transparent_style_from_info(info: Dictionary) -> StyleBox:
	var margins: Vector4 = info.get("margins", Vector4.ZERO)
	return _make_transparent_style(margins)


# 根据原边距创建透明替代 StyleBox，完整保留影响布局的内容边距。
static func _make_transparent_style(margins: Vector4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.border_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(0)
	sb.shadow_size = 0
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb


static func _is_panel_like(panel: Control) -> bool:
	return panel is Panel or panel is PanelContainer


static func _panel_path_for_variant(variant: int) -> String:
	match variant:
		PANEL_VARIANT_SECONDARY:
			return PATH_PANEL_SECONDARY
		PANEL_VARIANT_BUTTON:
			return PATH_PANEL_BUTTON
		PANEL_VARIANT_KEYCAP:
			return PATH_PANEL_KEYCAP
		PANEL_VARIANT_TOOLTIP:
			return PATH_PANEL_TOOLTIP
		PANEL_VARIANT_SELECTED:
			return PATH_PANEL_SELECTED
	return PATH_PANEL_STANDARD


# 绑定辅助自身信号一次，并把回调记录到目标局部 meta 供 remove_skin 精确断开。
static func _bind_signal_once(target: Object, sig_name: String, cb: Callable) -> void:
	if target == null or not is_instance_valid(target) or not target.has_signal(sig_name):
		return
	if target.is_connected(sig_name, cb):
		return
	target.connect(sig_name, cb)
	var list: Array = target.get_meta(_META_CONNS, []) as Array
	list.append({"src": target, "sig": sig_name, "cb": cb})
	target.set_meta(_META_CONNS, list)


static func _skin_on_btn_mouse_enter(button: Button) -> void:
	refresh_button(button)


static func _skin_on_btn_mouse_exit(button: Button) -> void:
	refresh_button(button)


static func _skin_on_btn_focus_enter(button: Button) -> void:
	refresh_button(button)


static func _skin_on_btn_focus_exit(button: Button) -> void:
	refresh_button(button)


static func _skin_on_btn_down(button: Button) -> void:
	if button != null and is_instance_valid(button):
		button.set_meta(_META_BTN_DOWN, true)
		refresh_button(button)


static func _skin_on_btn_up(button: Button) -> void:
	if button != null and is_instance_valid(button):
		button.set_meta(_META_BTN_DOWN, false)
		refresh_button(button)


static func _skin_on_btn_toggled(_pressed_on: bool, button: Button) -> void:
	refresh_button(button)


static func _skin_on_btn_draw(button: Button) -> void:
	# draw 补充同步仅在状态变化时写入实例参数，不触发 queue_redraw。
	refresh_button(button)


static func _skin_on_panel_hover(panel: Control, active: bool) -> void:
	var vis := _find_layer(panel, LAYER_PANEL)
	if vis != null:
		vis.set_hovered(active, true)


static func _skin_on_outer_btn_hover(button: Button, _active: bool) -> void:
	_sync_outer_frame(button)


static func _skin_on_outer_btn_focus(button: Button, _active: bool) -> void:
	_sync_outer_frame(button)


static func _skin_on_outer_btn_draw(button: Button) -> void:
	_sync_outer_frame(button)


static func _sync_outer_frame(button: Button) -> void:
	if button == null or not is_instance_valid(button):
		return
	var vis := _find_layer(button, LAYER_FRAME)
	if vis == null:
		return
	var pointed := not button.disabled and (button.is_hovered() or (button.has_focus() and button.focus_mode != Control.FOCUS_NONE) or button.button_pressed)
	vis.set_hovered(pointed, true)




static func _skin_on_host_resized(target: Control, layer_name: String) -> void:
	if target == null or not is_instance_valid(target):
		return
	var vis := _find_layer(target, layer_name)
	if vis != null:
		var pad_v := float(target.get_meta(&"_ib_panel_pad", 0.0))
		vis.position = Vector2(-pad_v, -pad_v)
		vis.size = target.size + Vector2(pad_v * 2.0, pad_v * 2.0)


static func _skin_on_tex_resized(tex: TextureRect) -> void:
	if tex != null and is_instance_valid(tex):
		tex.set_instance_shader_parameter("control_size", tex.size)


static func _skin_on_range_value(_value: float, target: Range) -> void:
	if is_instance_valid(target):
		var vis := _find_layer(target, LAYER_PROGRESS)
		if vis != null:
			vis.set_progress(target.ratio, bool(target.get_meta(_META_PROG_BUF, false)))


static func _skin_on_range_changed(target: Range) -> void:
	if is_instance_valid(target):
		var vis := _find_layer(target, LAYER_PROGRESS)
		if vis != null:
			vis.set_progress(target.ratio, bool(target.get_meta(_META_PROG_BUF, false)))
