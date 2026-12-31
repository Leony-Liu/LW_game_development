## V05-B2 全局文字风格统一专项测试。
## 验证 GlobalTheme 默认 Label、Ink Variation、LabelSettings、InkTextStyle 各静态适配与真实场景动态文字。
## 仅使用 PID 独占测试存档槽与独立 Storage/Manager；验证前后核对默认存档与视觉/布局预设未变，结束清理测试文件。
extends SceneTree

const InkStyle = preload("res://UI/InkTextStyle.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const WarehouseContracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const LootContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionLootContracts.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")

const GLOBAL_THEME_PATH := "res://Arts/Theme/GlobalTheme.tres"
const CARD_FONT := "res://Arts/Fort/平方塞北体.ttf"
const FONT_HEAVY := "res://Arts/Fort/SourceHanSansSC-Heavy.otf"
const FONT_BOLD := "res://Arts/Fort/SourceHanSansSC-Bold.otf"
const FONT_MEDIUM := "res://Arts/Fort/SourceHanSansSC-Medium.otf"
const EXPEDITION_PATH := "res://ExpeditionSystem/ExpeditionSystem.tscn"

const VARIATIONS := {
	"InkHeavyLarge": [FONT_HEAVY, Vector2i(-4, 4)],
	"InkHeavyMedium": [FONT_HEAVY, Vector2i(-3, 3)],
	"InkHeavySmall": [FONT_HEAVY, Vector2i(-2, 2)],
	"InkBoldMedium": [FONT_BOLD, Vector2i(-3, 3)],
	"InkBoldBody": [FONT_BOLD, Vector2i(-2, 2)],
	"InkBoldSmall": [FONT_BOLD, Vector2i(-1, 1)],
	"InkCompact": [FONT_MEDIUM, Vector2i(-1, 1)],
}

var _checks := 0
var _failures := 0
var _section := "init"
var _section_stats: Dictionary = {}
var _temp_nodes: Array[Node] = []

var _storage: Storage
var _player: Manager
var _slot := ""
var _path := ""
var _entry: Node
var _original_manager: Variant
var _gm: Node
var _default_save_path := ""
var _default_save_existed := false
var _default_save_hash := ""
var _visual_preset_path := "user://debug/render_tuning.cfg"
var _visual_existed := false
var _visual_hash := ""
var _combat_preset_path := "user://debug/combat_ui_tuning.cfg"
var _combat_preset_existed := false
var _combat_preset_hash := ""


func _initialize() -> void:
	_run.call_deferred()


func _begin_section(name: String) -> void:
	_section = name
	_section_stats[name] = [0, 0]
	print("[InkTextStyleTest] 开始分区: ", name)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not _section_stats.has(_section):
		_section_stats[_section] = [0, 0]
	_section_stats[_section][0] += 1
	if not ok:
		_failures += 1
		_section_stats[_section][1] += 1
		print("INK_FAIL [%s] %s" % [_section, label])


func _track(node: Node) -> Node:
	if node.get_parent() == null:
		root.add_child(node)
	_temp_nodes.append(node)
	return node


func _clear_temp() -> void:
	for node in _temp_nodes:
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
	_temp_nodes.clear()
	await process_frame
	await process_frame


func _file_sha256(file_path: String) -> String:
	if not FileAccess.file_exists(file_path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(file_path))
	return ctx.finish().hex_encode()


func _snapshot_unchanged(path: String, existed: bool, hash_value: String) -> bool:
	if FileAccess.file_exists(path) != existed:
		return false
	return true if not existed else _file_sha256(path) == hash_value


func _label_ink_ok(label: Label, expected_font_path: String = "") -> bool:
	if label == null or not is_instance_valid(label) or label.label_settings != null:
		return false
	var font := label.get_theme_font("font")
	if font == null or (expected_font_path.is_empty() and font.resource_path not in [FONT_HEAVY, FONT_BOLD, FONT_MEDIUM]):
		return false
	if expected_font_path != "" and font.resource_path != expected_font_path:
		return false
	var fc := label.get_theme_color("font_color")
	if fc.a <= 0.0:
		return false
	var sc := label.get_theme_color("font_shadow_color")
	if _test_luma(fc) <= 0.3:
		return sc.a == 0.0 and label.get_theme_constant("outline_size") == 0
	if sc.r != 0.0 or sc.g != 0.0 or sc.b != 0.0 or sc.a <= 0.0 or sc.a > fc.a + 0.01:
		return false
	var ox := label.get_theme_constant("shadow_offset_x")
	var oy := label.get_theme_constant("shadow_offset_y")
	if ox >= 0 or oy <= 0:
		return false
	if label.get_theme_constant("outline_size") != 0 or label.get_theme_constant("shadow_outline_size") != 0:
		return false
	return true


func _settings_ink_ok(ls: LabelSettings, expected_font: String, offset: Vector2) -> bool:
	if ls == null or ls.font == null or ls.font.resource_path != expected_font:
		return false
	if ls.font_color != Color(1.0, 1.0, 1.0, 1.0):
		return false
	if ls.shadow_color != Color(0.0, 0.0, 0.0, 1.0):
		return false
	if ls.shadow_offset != offset or ls.shadow_size != 0 or ls.outline_size != 0:
		return false
	if ls.stacked_shadow_count != 0 or ls.stacked_outline_count != 0:
		return false
	return true


func _button_overlay(button: Button) -> Label:
	return button.get_node_or_null("InkButtonTextOverlay") as Label


func _button_ink_ok(button: Button, expected_font: String = "") -> bool:
	if button == null or not is_instance_valid(button):
		return false
	var overlay := _button_overlay(button)
	if overlay == null or not _label_ink_ok(overlay, expected_font):
		return false
	if overlay.mouse_filter != Control.MOUSE_FILTER_IGNORE or overlay.focus_mode != Control.FOCUS_NONE:
		return false
	if overlay.text != button.text or button.text.is_empty():
		return false
	if button.get_theme_color("font_color").a > 0.001:
		return false
	if button.get_theme_color("font_outline_color").a > 0.001 or button.get_theme_constant("outline_size") != 0:
		return false
	return true


func _test_luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


func _expect_accent(orig: Color) -> Color:
	if _test_luma(orig) >= 0.55 or orig.a < 0.99:
		return orig
	return Color(1.0, 0.86, 0.42, orig.a)


func _expect_disabled(orig: Color) -> Color:
	return orig if orig.a < 0.99 or _test_luma(orig) >= 0.45 else Color(1.0, 1.0, 1.0, 0.55)


func _push_key(keycode: Key, unicode_value: int = 0, ctrl: bool = false) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.device = 16
		ev.keycode = keycode
		ev.physical_keycode = keycode
		ev.unicode = unicode_value if down else 0
		ev.pressed = down
		ev.ctrl_pressed = ctrl
		root.push_input(ev, true)


func _push_unicode_char(ch: String) -> void:
	var u := ch.unicode_at(0)
	_push_key(KEY_NONE, u, false)


func _push_mouse_pos(global_pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.device = 16
	mm.position = global_pos
	mm.global_position = global_pos
	root.push_input(mm, true)


func _push_mouse_button_global(global_pos: Vector2, button_index: MouseButton, pressed: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.device = 16
	mb.position = global_pos
	mb.global_position = global_pos
	mb.button_index = button_index
	mb.pressed = pressed
	mb.factor = 1.0
	root.push_input(mb, true)


func _click_control(ctrl: Control) -> void:
	var center := ctrl.get_global_rect().get_center()
	_push_mouse_button_global(center, MOUSE_BUTTON_LEFT, true)
	_push_mouse_button_global(center, MOUSE_BUTTON_LEFT, false)


func _wait_until(predicate: Callable, max_frames: int = 600) -> bool:
	for i in max_frames:
		if predicate.call():
			return true
		await process_frame
	return bool(predicate.call())


func _descendant_count(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _descendant_count(child)
	return total


func _run() -> void:
	var runtime_dir := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user_dir.begins_with(runtime_dir.trim_suffix("/") + "/"):
		push_error("[InkTextStyleTest] 必须通过隔离 godot_cli.ps1 运行，禁止触碰真实用户目录。")
		quit(1)
		return

	_default_save_path = ProjectSettings.globalize_path("user://saves/player_profile.json")
	_default_save_existed = FileAccess.file_exists(_default_save_path)
	_default_save_hash = _file_sha256(_default_save_path)
	_visual_existed = FileAccess.file_exists(_visual_preset_path)
	_visual_hash = _file_sha256(_visual_preset_path)
	_combat_preset_existed = FileAccess.file_exists(_combat_preset_path)
	_combat_preset_hash = _file_sha256(_combat_preset_path)

	_slot = "ink_text_style_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_path = Storage.SAVE_DIR + _slot + ".json"
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			quit(1)
			return

	var catalog: Node = root.get_node("ContentCatalog")
	var loot_defs := {}
	var material_defs := {}
	var consumable_defs := {}
	var base_recipes := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)
	for id in catalog.get_material_ids():
		material_defs[id] = catalog.get_material(id)
	for id in catalog.get_consumable_ids():
		consumable_defs[id] = catalog.get_consumable(id)
	for id in catalog.get_base_recipe_ids():
		base_recipes[id] = catalog.get_base_recipe(id)
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(
		_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		loot_defs, material_defs, CONFIG.initial_warehouse_limit_grams, consumable_defs, base_recipes
	)
	_player._slot_id = _slot
	_check(_player.open_profile(CONFIG), "隔离测试玩家档创建并打开")

	_test_theme_and_mapping()
	await _test_labels_and_b1_compat()
	await _test_label_settings_and_player_menu()
	await _test_dynamic_lists_and_warehouse()
	await _test_button_states_and_idempotency()
	await _test_line_edit_input()
	await _test_spin_box_behaviors()
	await _test_tab_bar_and_containers()
	await _test_lifecycle_and_cleanup_adapter()
	await _test_real_scenes_combat_menu_cards()
	await _test_real_expedition_and_tuner()
	await _cleanup_all()

	_begin_section("隔离与存档保护")
	var expected_min := {
			"init": 1,
			"Theme 基础": 22,
			"Label 样式": 20,
			"LabelSettings": 11,
			"动态文字": 15,
			"Button": 22,
			"LineEdit": 17,
			"SpinBox": 6,
			"TabBar": 14,
			"生命周期": 16,
			"真实场景与B1兼容": 13,
			"真实远征与修改器": 30,
	}
	for sec_name: String in expected_min.keys():
		var recorded: Array = _section_stats.get(sec_name, [0, 0])
		_check(int(recorded[0]) >= int(expected_min[sec_name]), "分区 %s 断言完整执行 (%d >= %d)" % [sec_name, int(recorded[0]), int(expected_min[sec_name])])
	_check(_entry == null or (_entry._manager == _original_manager and _original_manager != null), "恢复 PlayerLoadoutSystem 原 Manager 引用")
	_check(current_scene == null, "测试结束当前场景已释放")
	_check(_snapshot_unchanged(_default_save_path, _default_save_existed, _default_save_hash), "默认玩家存档未创建或哈希未变")
	_check(_snapshot_unchanged(_visual_preset_path, _visual_existed, _visual_hash), "视觉预设 render_tuning.cfg 未触碰")
	_check(_snapshot_unchanged(_combat_preset_path, _combat_preset_existed, _combat_preset_hash), "战斗布局预设 combat_ui_tuning.cfg 未触碰")
	for suffix in ["", ".tmp", ".bak"]:
		_check(not FileAccess.file_exists(_path + suffix), "测试槽文件无残留 " + suffix)

	print("INK_TEXT_STYLE_RESULT checks=%d failures=%d" % [_checks, _failures])
	for key: String in _section_stats:
		var pair: Array = _section_stats[key]
		print("INK_TEXT_STYLE_SECTION section=%s checks=%d failures=%d" % [key, int(pair[0]), int(pair[1])])
	quit(0 if _failures == 0 else 1)


func _cleanup_all() -> void:
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if current_scene != null and is_instance_valid(current_scene):
		var old := current_scene
		current_scene = null
		old.queue_free()
	await _clear_temp()
	await process_frame
	await process_frame
	if _entry != null and _original_manager != null:
		_entry._manager = _original_manager
	if _player != null and _storage != null:
		_storage.unload_current_save()
		_storage.delete_save(_slot)
		_storage.free()
		_storage = null
		_player = null
	for suffix: String in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _all_labels_ink_ok(node: Node) -> bool:
	var ok := true
	if node is Label and node.label_settings == null:
		if not _label_ink_ok(node as Label):
			ok = false
	for child in node.get_children():
		if not _all_labels_ink_ok(child):
			ok = false
	return ok


func _collect_buttons_with_text(node: Node) -> Array[Button]:
	var result: Array[Button] = []
	if node is Button and not (node as Button).text.is_empty():
		result.append(node as Button)
	for child in node.get_children():
		result.append_array(_collect_buttons_with_text(child))
	return result


func _collect_spinboxes(node: Node) -> Array[SpinBox]:
	var result: Array[SpinBox] = []
	if node is SpinBox:
		result.append(node as SpinBox)
	for child in node.get_children():
		result.append_array(_collect_spinboxes(child))
	return result


func _test_theme_and_mapping() -> void:
	_begin_section("Theme 基础")
	var theme := load(GLOBAL_THEME_PATH) as Theme
	_check(theme != null, "GlobalTheme.tres 加载成功")
	if theme == null:
		return
	_check(theme.default_font_size == 32, "default_font_size 保留原值 32")
	for vname: String in VARIATIONS.keys():
		var spec: Array = VARIATIONS[vname]
		_check(theme.get_type_variation_base(vname) == &"Label", vname + " base_type 为 Label")
		_check(theme.has_font("font", vname) and theme.get_font("font", vname).resource_path == spec[0], vname + " 字体正确")
		_check(theme.get_color("font_color", vname) == Color(1, 1, 1, 1), vname + " 主体白色")
		_check(theme.get_color("font_shadow_color", vname) == Color(0, 0, 0, 1), vname + " 阴影纯黑不透明")
		var ox := theme.get_constant("shadow_offset_x", vname)
		var oy := theme.get_constant("shadow_offset_y", vname)
		var off: Vector2i = spec[1]
		_check(ox == off.x and oy == off.y and ox < 0 and oy > 0, vname + " 左下偏移精确")
		_check(theme.get_constant("outline_size", vname) == 0 and theme.get_constant("shadow_outline_size", vname) == 0, vname + " 无描边与阴影描边")
	_check(theme.get_font("font", "Label") != null and theme.get_font("font", "Label").resource_path == FONT_BOLD, "GlobalTheme 默认 Label 字体为 Bold")
	_check(theme.get_color("font_color", "Label") == Color(1, 1, 1, 1), "默认 Label 颜色白色")
	_check(theme.get_color("font_shadow_color", "Label") == Color(0, 0, 0, 1), "默认 Label 阴影纯黑")
	_check(theme.get_constant("shadow_offset_x", "Label") == -2 and theme.get_constant("shadow_offset_y", "Label") == 2, "默认 Label 偏移 (-2,2)")
	_check(theme.get_constant("outline_size", "Label") == 0 and theme.get_constant("shadow_outline_size", "Label") == 0, "默认 Label 双描边为 0")

	var offset_cases := [
		[12, Vector2i(-1, 1)], [15, Vector2i(-1, 1)], [17, Vector2i(-1, 1)],
		[18, Vector2i(-2, 2)], [25, Vector2i(-2, 2)],
		[26, Vector2i(-3, 3)], [35, Vector2i(-3, 3)],
		[36, Vector2i(-4, 4)], [47, Vector2i(-4, 4)],
		[48, Vector2i(-5, 5)], [59, Vector2i(-5, 5)],
		[60, Vector2i(-6, 6)], [71, Vector2i(-6, 6)],
		[72, Vector2i(-7, 7)], [89, Vector2i(-7, 7)],
	]
	for pair: Array in offset_cases:
		_check(InkStyle.get_shadow_offset(pair[0]) == pair[1], "字号 %d 偏移分级" % pair[0])
	var o90 := InkStyle.get_shadow_offset(90)
	_check(o90.x < 0 and o90.y > 0 and o90.y >= 7 and o90.y <= 8, "90 号偏移约 8%～9%")
	_check(InkStyle.get_label_variation(38, &"card_name") == &"InkHeavyLarge", "卡牌名称选择 HeavyLarge")
	_check(InkStyle.get_label_variation(28, &"value") == &"InkHeavyMedium", "重要数值选择 HeavyMedium")
	_check(InkStyle.get_label_variation(20, &"key") == &"InkHeavySmall", "快捷键数字选择 HeavySmall")
	_check(InkStyle.get_label_variation(28, &"action") == &"InkBoldMedium", "主要操作选择 BoldMedium")
	_check(InkStyle.get_label_variation(20, &"body") == &"InkBoldBody", "正文选择 BoldBody")
	_check(InkStyle.get_label_variation(15, &"body") == &"InkBoldSmall", "15 号文字选择 BoldSmall")
	_check(InkStyle.get_label_variation(21, &"compact") == &"InkCompact", "密集说明选择 Compact")


func _test_labels_and_b1_compat() -> void:
	_begin_section("Label 样式")
	var plain := Label.new()
	plain.text = "普通 Label"
	_track(plain)
	await process_frame
	_check(_label_ink_ok(plain, FONT_BOLD), "未设局部覆盖的普通 Label 进入 SceneTree 获得 Bold+硬阴影")
	_check(plain.get_theme_font_size("font_size") == 32, "普通 Label 默认字号 32")
	_check(plain.get_theme_color("font_color") == Color(1, 1, 1, 1), "普通 Label 默认白色")
	_check(plain.get_theme_constant("shadow_offset_x") == -2 and plain.get_theme_constant("shadow_offset_y") == 2, "普通 Label 运行时偏移 (-2,2)")

	var conflict := Label.new()
	conflict.text = "功能红字"
	conflict.add_theme_font_override("font", load("res://Arts/Fort/SourceHanSansSC-Regular.otf"))
	conflict.add_theme_font_size_override("font_size", 25)
	conflict.add_theme_color_override("font_color", Color(1, 0.2, 0.2, 1))
	conflict.add_theme_color_override("font_outline_color", Color(0.5, 0, 0, 1))
	conflict.add_theme_constant_override("outline_size", 5)
	conflict.add_theme_constant_override("shadow_offset_x", 2)
	conflict.add_theme_constant_override("shadow_offset_y", 2)
	_track(conflict)
	InkStyle.apply_label(conflict, &"body")
	await process_frame
	_check(_label_ink_ok(conflict, FONT_BOLD), "apply_label 清理 Regular/右下偏移/旧描边并保留 Bold 样式")
	_check(conflict.get_theme_color("font_color") == Color(1, 0.2, 0.2, 1), "apply_label 保留功能红色 font_color")
	_check(conflict.get_theme_font_size("font_size") == 25 and conflict.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT, "apply_label 保留字号 25")

	var dup := plain.duplicate() as Label
	_track(dup)
	await process_frame
	_check(dup.theme_type_variation == plain.theme_type_variation and _label_ink_ok(dup, FONT_BOLD), "Label 模板 duplicate 继承样式")

	# B1 交互提示保持不变。
	var prompt_scene := load("res://UI/InteractionPrompt.tscn") as PackedScene
	var prompt := _track(prompt_scene.instantiate()) as Control
	await process_frame
	prompt.call("show_action", "查看仓库")
	var item_name := prompt.get_node("%ItemName") as Label
	var action_lbl := prompt.get_node("%Action") as Label
	_check(item_name.theme_type_variation == &"InkHeavyMedium" and item_name.get_theme_font_size("font_size") == 32, "B1 ItemName Variation 与字号不变")
	_check(action_lbl.theme_type_variation == &"InkBoldMedium" and action_lbl.get_theme_font_size("font_size") == 30, "B1 Action Variation 与字号不变")
	_check(_label_ink_ok(item_name, FONT_HEAVY) and _label_ink_ok(action_lbl, FONT_BOLD), "B1 交互提示运行时字体阴影正确")
	prompt.call("hide_prompt")

	# B1 战斗卡牌与动态卡面刷新。
	var card_scene := load("res://ExpeditionSystem/BattleSystem/CardSystem/Card.tscn") as PackedScene
	var card := card_scene.instantiate() as Control
	card.set("presentation_only", true)
	_track(card)
	await process_frame
	var cards: Array = (root.get_node("AllCardData").get_cards() as Dictionary).values()
	var cd = cards[0]
	card.call("display_card_data", cd)
	await process_frame
	var c_name := card.get("name_label") as Label
	var c_desc := card.get("description") as Label
	var c_cost := card.get("cost_digits").get_node("Digit") as Label
	_check(c_name.theme_type_variation == &"InkHeavyLarge" and c_name.get_theme_font_size("font_size") == 50 and _label_ink_ok(c_name, CARD_FONT), "B1 卡牌名称 HeavyLarge 50 (-4,4)")
	_check(c_cost.theme_type_variation == &"InkHeavyMedium" and c_cost.get_theme_font_size("font_size") == 52 and _label_ink_ok(c_cost, CARD_FONT), "B1 卡牌费用 HeavyMedium 52 (-3,3)")
	_check(c_desc.theme_type_variation == &"InkBoldBody" and c_desc.get_theme_font_size("font_size") == 30 and _label_ink_ok(c_desc, CARD_FONT), "B1 卡牌描述 BoldBody 30 (-2,2)")
	_check(c_desc.get_theme_constant("line_spacing") == 4 and card.custom_minimum_size == Vector2(240, 360), "B1 行距 4 与卡面 240x360 不变")
	card.modulate = Color(1.0, 0.5, 0.5, 0.8)
	card.call("_display_data", "动态测试名称", "第一行效果，并使第二项", 12, 0)
	_check(c_name.text == "动态测试名称" and c_cost.text == "12" and c_name.theme_type_variation == &"InkHeavyLarge" and c_cost.theme_type_variation == &"InkHeavyMedium", "卡牌动态名称/多位数费用/描述刷新不恢复旧样式")
	_check(card.get_node("Visuals/VBoxContainer/MarginContainer4").visible == false, "隐藏 TypeLabel 容器保持隐藏未动")
	card.modulate = Color.WHITE

	# 基地材料余额与状态栏静态 Label 场景实例检查。
	var base_ui := (load("res://BaseSystem/UI/BaseUI.tscn") as PackedScene).instantiate() as CanvasLayer
	_track(base_ui)
	await process_frame
	var mat_bal := base_ui.get_node("%MaterialBalances") as Label
	_check(_label_ink_ok(mat_bal, FONT_BOLD) and mat_bal.get_theme_font_size("font_size") == 23 and mat_bal.get_theme_color("font_color") == Color(1, 1, 1, 1), "BaseUI MaterialBalances 米白+4描边已换为 Bold 白字黑影")
	var dialog := base_ui.get_node("%ExpeditionConfirmation") as ConfirmationDialog
	_check(_button_ink_ok(dialog.get_ok_button()) and _button_ink_ok(dialog.get_cancel_button()), "出征确认弹窗 OK/取消按钮已适配且按钮文字保留")
	_check(_label_ink_ok(dialog.get_label(), FONT_BOLD), "出征确认弹窗正文 Label 具有 Ink 样式")


func _test_label_settings_and_player_menu() -> void:
	_begin_section("LabelSettings")
	var menu := (load("res://BaseSystem/UI/PlayerMenu.tscn") as PackedScene).instantiate() as Control
	_track(menu)
	await process_frame
	var orig_ls := menu.get("_orig_fact_settings") as LabelSettings
	var compact_ls := menu.get("_compact_fact_settings") as LabelSettings
	var hint_ls := menu.get("_compact_hint_settings") as LabelSettings
	_check(_settings_ink_ok(orig_ls, FONT_BOLD, Vector2(-2, 2)) and orig_ls.font_size == 24 and orig_ls.line_spacing == 14.0, "_orig_fact_settings Bold 24 (-2,2) 行距 14 无描边硬阴影")
	_check(_settings_ink_ok(compact_ls, FONT_MEDIUM, Vector2(-1, 1)) and compact_ls.font_size == 21 and compact_ls.line_spacing == 3.0, "_compact_fact_settings Medium 21 (-1,1) 行距 3")
	_check(_settings_ink_ok(hint_ls, FONT_MEDIUM, Vector2(-1, 1)) and hint_ls.font_size == 18 and hint_ls.line_spacing == 2.0, "_compact_hint_settings Medium 18 (-1,1) 行距 2")
	_check((menu.get_node("%FactLabels") as Label).label_settings == orig_ls, "初始普通背包属性使用原 FactStyle")

	# 合成两件战利品背包用于 open_menu 动态产出测试。
	var y1 := LootContracts.ExpeditionLootYieldView.new(&"core:material/wood", "木材", 2)
	var y2 := LootContracts.ExpeditionLootYieldView.new(&"core:material/iron", "铁", 1)
	var loot_views: Array = [
		LootContracts.ExpeditionLootView.new(&"core:loot/wooden_bowl", "测试木碗", null, 3, 150, 1, [y1]),
		LootContracts.ExpeditionLootView.new(&"core:loot/iron_bound_shield", "镶铁木盾长名称测试", null, 2, 1200, 2, [y1, y2]),
	]
	var backpack_view := LootContracts.ExpeditionLootContainerView.new(loot_views, 2850, 2000)
	var no_cards: Array[CardInstance] = []
	menu.call("open_menu", no_cards, backpack_view)
	await process_frame
	_check((menu.get_node("%FactLabels") as Label).label_settings == orig_ls and (menu.get_node("%FactValues") as Label).label_settings == orig_ls, "战利品背包页 FactLabels/Values 使用原 LabelSettings")
	var yield_ls_ok := true
	var yield_label_count := 0
	for row in (menu.get_node("%ItemYield") as Node).get_children():
		for ch in row.get_children():
			if ch is Label:
				yield_label_count += 1
				var l := ch as Label
				if l.label_settings == null or l.label_settings.font == null or l.label_settings.font.resource_path != FONT_BOLD or l.label_settings.shadow_offset != Vector2(-2, 2) or l.label_settings.outline_size != 0:
					yield_ls_ok = false
	_check(yield_label_count > 0 and yield_ls_ok, "动态分解产出 Label 继承配置后的 FactStyle")

	# 切到消耗品模式与武器页来回切换。
	var snap := _player.get_consumable_snapshot()
	var empty_cards: Array[CardInstance] = []
	menu.call("open_base_menu", empty_cards, snap)
	await process_frame
	var fl := menu.get_node("%FactLabels") as Label
	var fv := menu.get_node("%FactValues") as Label
	_check(fl.label_settings == compact_ls and fv.label_settings == compact_ls, "基地消耗品页使用紧凑 LabelSettings")
	var eq_b0 := menu.get_node("%EquipSlotButton") as Button
	if eq_b0.disabled:
		_check(_button_overlay(eq_b0).get_theme_color("font_color").is_equal_approx(Color(0.74, 0.73, 0.7, 1.0)), "显式亮色局部禁用色原样保留且配黑影")
	var hint_labels_ok := true
	var hint_seen := 0
	for ch in (menu.get_node("%ItemYield") as Node).get_children():
		if ch is Label:
			hint_seen += 1
			var hl := ch as Label
			if hl.label_settings == null or hl.label_settings.font == null or hl.label_settings.font.resource_path != FONT_MEDIUM or hl.label_settings.shadow_offset != Vector2(-1, 1) or hl.label_settings.outline_size != 0:
				hint_labels_ok = false
	_check(hint_labels_ok and hint_seen > 0, "消耗品详情提示 Label 使用紧凑 Medium 设置")
	menu.call("_show_weapon")
	await process_frame
	_check((menu.get_node("%WeaponView") as Control).visible, "切换到武器页正常显示")
	menu.call("_show_backpack")
	await process_frame
	_check(fl.label_settings == compact_ls and _settings_ink_ok(fl.label_settings as LabelSettings, FONT_MEDIUM, Vector2(-1, 1)), "切回背包页紧凑设置不恢复旧 Regular/描边")

	# 页面重复打开关闭 10 次验证不创建新 LabelSettings 且不丢样式。
	var stable := true
	for i in 10:
		menu.call("close_menu")
		menu.call("open_base_menu", empty_cards, snap)
		if fl.label_settings != compact_ls or fl.label_settings != menu.get("_compact_fact_settings"):
			stable = false
		var btns: Array[Button] = _collect_buttons_with_text(menu)
		# 背包行内部为自定义 Label 的 Button 原生 text 为空；其余文本按钮均应 1 个覆盖层。
		for b in btns:
			var ov_count := 0
			for child in b.get_children():
				if child is Label and child.name == "InkButtonTextOverlay":
					ov_count += 1
			if ov_count != 1 or not _button_ink_ok(b):
				stable = false
	_check(stable, "PlayerMenu 10 次开关后紧凑设置对象复用且按钮覆盖层唯一")
	menu.call("close_menu")


func _test_dynamic_lists_and_warehouse() -> void:
	_begin_section("动态文字")
	var wh_script: GDScript = load("res://BaseSystem/UI/Scripts/WarehousePanel.gd")
	var panel := (load("res://BaseSystem/UI/WarehousePanel.tscn") as PackedScene).instantiate() as Control
	_track(panel)
	await process_frame

	var ws := WarehouseContracts.WarehouseSnapshot.new()
	ws.materials = _player.get_warehouse_snapshot().materials
	ws.limit_grams = 100000
	ws.revision = 1
	var total_w := 0
	var ids: Array[StringName] = []
	var loot_id_pool: Array = root.get_node("ContentCatalog").get_loot_ids()
	for i in 20:
		var id := StringName(loot_id_pool[i % loot_id_pool.size()])
		var label_text := "战利品长名称测试第%d号镶铁大件" % (i + 1)
		var yields: Dictionary[StringName, int] = {&"core:material/wood": i + 2}
		var item := WarehouseContracts.WarehouseItemView.new(id, label_text, null, 120 + i * 7, 150 + i * 30, (150 + i * 30) * (120 + i * 7), yields)
		ws.items.append(item)
		total_w += item.total_weight_grams
		if i < 3:
			ids.append(id)
	ws.total_weight_grams = total_w

	panel.call("open_panel", ws, wh_script.Mode.DISMANTLE, _player.get_consumable_snapshot())
	await process_frame
	_check(panel.get_node("%ItemsBox").get_child_count() == 20, "仓库分解模式生成 20 行动态列表")
	_check(_all_labels_ink_ok(panel.get_node("%ItemsBox")), "仓库动态行全部 Label 具有思源字重与左下黑影且无描边")
	var row_btns_ok := true
	var row_spins_ok := true
	for b in _collect_buttons_with_text(panel.get_node("%ItemsBox")):
		if not _button_ink_ok(b):
			row_btns_ok = false
	for spin in _collect_spinboxes(panel.get_node("%ItemsBox")):
		var le := spin.get_line_edit()
		var wrap := le.get_node_or_null("InkLineEditOverlay") as Control
		if wrap == null or wrap.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			row_spins_ok = false
		else:
			var ll := wrap.get_node("InkText") as Label
			if ll == null or ll.text != le.text or not _label_ink_ok(ll, FONT_MEDIUM):
				row_spins_ok = false
	_check(row_btns_ok, "仓库动态 +/- 与全部按钮全部适配且文本同步")
	_check(row_spins_ok, "仓库动态 SpinBox 内部 LineEdit 覆盖文字与格式化字符串一致")

	# 直接输入多位数与数量刷新保持样式与字符串同步。
	if ids.size() == 1:
		panel.call("_set_quantity", ids[0], 123)
		var spin_map: Dictionary = panel.get("_spinboxes")
		if spin_map.has(ids[0]):
			var le := (spin_map[ids[0]] as SpinBox).get_line_edit()
			le.edit()
			await process_frame
			le.unedit()
			le.release_focus()
			await process_frame
			await process_frame
			InkStyle.refresh_line_edit(le)
			var ll := le.get_node("InkLineEditOverlay/InkText") as Label
			_check(ll.text == le.text, "设置多位数数量后覆盖文字与 SpinBox LineEdit 实际字符串一致 (%s vs %s)" % [ll.text, le.text])

	# 消耗品分类与切回战利品。
	panel.call("open_panel", _player.get_warehouse_snapshot(), wh_script.Mode.VIEW, _player.get_consumable_snapshot())
	panel.call("_show_category", wh_script.Category.CONSUMABLE)
	await process_frame
	_check(_all_labels_ink_ok(panel.get_node("%ItemsBox")) and _all_labels_ink_ok(panel.get_node("%BagItemsBox")), "仓库消耗品列表行文字样式统一")
	_check(_collect_buttons_with_text(panel.get_node("%ItemsBox")).size() > 0, "仓库消耗品动态转存按钮存在")
	panel.call("_show_category", wh_script.Category.LOOT)
	_check(panel.get_node("%ListHeader").text == "完整战利品（只读）", "切回战利品分类文案与逻辑正常")

	# 空仓库与满载/超重状态保留语义。
	var empty_ws := WarehouseContracts.WarehouseSnapshot.new()
	empty_ws.limit_grams = 10000
	empty_ws.total_weight_grams = 12000
	empty_ws.overweight_grams = 2000
	panel.call("open_panel", empty_ws, wh_script.Mode.VIEW, null)
	_check(panel.get_node("%EmptyLabel").visible and panel.get_node("%ItemsBox").get_child_count() == 0, "空仓库空状态文字显示")
	_check((panel.get_node("%WeightLabel") as Label).modulate.r > 1.0 or (panel.get_node("%WeightLabel") as Label).modulate.g < 0.9, "超重状态 modulate 功能色保留且随节点同步到文字阴影")

	# 医疗台动态配方与材料告警颜色。
	var med := (load("res://BaseSystem/UI/MedicalStationPanel.tscn") as PackedScene).instantiate() as Control
	_track(med)
	await process_frame
	var craft_snap := _player.get_base_craft_snapshot()
	med.call("open_panel", craft_snap)
	await process_frame
	var row_buttons: Dictionary = med.get("_row_buttons")
	_check(row_buttons.size() > 0, "医疗台动态配方行生成")
	var med_rows_ok := true
	for id_key in row_buttons.keys():
		var rb := row_buttons[id_key] as Button
		if rb == null or not rb.text.is_empty() or _button_overlay(rb) != null:
			med_rows_ok = false
			continue
		for path_l in [
			"Margin/Content/IconPlaceholder", "Margin/Content/Info/NameLabel", "Margin/Content/Info/HealLabel",
			"Margin/Content/Stats/StockLabel", "Margin/Content/Stats/MaxLabel",
		]:
			var l := rb.get_node(path_l) as Label
			if not _label_ink_ok(l):
				med_rows_ok = false
	_check(med_rows_ok, "医疗台配方行自定义三栏 Label 全部 Ink 化且原生行按钮不叠空文字")

	var warn_const: Color = med.get_script().get_script_constant_map()["WARN_COLOR"]
	var m1 := ConsumableContracts.BaseCraftMaterialView.new(&"core:material/wood", "木材", 4, 40, 100, 0)
	var m2 := ConsumableContracts.BaseCraftMaterialView.new(&"core:material/iron", "铁", 8, 80, 10, 70)
	med.call("_render_material_lines", _mat_array(m1, m2))
	await process_frame
	var warn_checked := false
	var mat_cells_ok := true
	for row in (med.get_node("%MaterialsBox") as Node).get_children():
		for ch in row.get_children():
			if ch is Label:
				var ml := ch as Label
				if not _label_ink_ok(ml):
					mat_cells_ok = false
				if ml.name == "MissingQty" and ml.text != "0" and ml.get_theme_color("font_color").is_equal_approx(warn_const):
					warn_checked = true
	_check(mat_cells_ok, "医疗台动态材料表单元格全部应用 Bold 黑影样式")
	_check(warn_checked, "材料缺少告警颜色 WARN_COLOR 保留且叠加黑色偏移阴影")

	med.call("_set_quantity_value", 3)
	_check(_button_ink_ok(med.get_node("%CraftButton") as Button) and (med.get_node("%CraftButton") as Control).get_node("InkButtonTextOverlay").get("text") == (med.get_node("%CraftButton") as Button).text, "制作数量改变后 CraftButton 覆盖文字同步")
	var med_stable := true
	for i in 5:
		med.call("close_panel")
		med.call("open_panel", craft_snap)
		var wq := (med.get_node("%QuantitySpin") as SpinBox).get_line_edit()
		if _button_overlay(med.get_node("%CraftButton") as Button) == null or wq.get_node_or_null("InkLineEditOverlay") == null:
			med_stable = false
	_check(med_stable, "医疗台 5 次开关后按钮/输入框覆盖层不丢失不重复")


func _mat_array(a: RefCounted, b: RefCounted) -> Array[ConsumableContracts.BaseCraftMaterialView]:
	var out: Array[ConsumableContracts.BaseCraftMaterialView] = [a as ConsumableContracts.BaseCraftMaterialView, b as ConsumableContracts.BaseCraftMaterialView]
	return out


var _button_click_count := 0
var _switch_toggle_count := 0


func _on_test_button_pressed() -> void:
	_button_click_count += 1


func _on_test_switch_toggled(_on: bool) -> void:
	_switch_toggle_count += 1


func _test_button_states_and_idempotency() -> void:
	_begin_section("Button")
	await _clear_temp()
	var b := Button.new()
	b.text = "抽牌"
	b.custom_minimum_size = Vector2(200, 64)
	b.position = Vector2(100, 100)
	b.size = Vector2(200, 64)
	b.add_theme_font_size_override("font_size", 28)
	root.add_child(b)
	_temp_nodes.append(b)
	await process_frame

	var orig_theme_normal := b.get_theme_color("font_color")
	var orig_hover := b.get_theme_color("font_hover_color")
	var orig_pressed := b.get_theme_color("font_pressed_color")
	var orig_hover_pressed := b.get_theme_color("font_hover_pressed_color")
	var orig_disabled := b.get_theme_color("font_disabled_color")
	var orig_focus := b.get_theme_color("font_focus_color")
	var min_before := b.get_combined_minimum_size()
	var pos_before := b.position
	var draw_conn_before := b.get_signal_connection_list("draw").size()
	_check(draw_conn_before == 0, "测试按钮初始无 draw 连接")

	for i in 20:
		InkStyle.apply_button(b, &"button")
	b.pressed.connect(_on_test_button_pressed)
	_check(b.position == pos_before and b.get_combined_minimum_size() == min_before and b.size == Vector2(200, 64), "按钮覆盖适配不改变按钮位置/尺寸/最小尺寸")
	var ov_count := 0
	for ch in b.get_children():
		if ch is Label and ch.name == "InkButtonTextOverlay":
			ov_count += 1
	_check(ov_count == 1, "重复应用 20 次仅 1 个视觉覆盖 Label")
	_check(b.get_signal_connection_list("draw").size() == 1 and b.get_signal_connection_list("toggled").size() == 1, "重复应用 20 次无重复 draw/toggled 信号连接")
	_check(_button_ink_ok(b, FONT_BOLD), "按钮覆盖 Label 使用 Bold Ink 样式且原生文字/描边透明隐藏")
	var ol := _button_overlay(b)
	_check(ol.get_theme_font_size("font_size") == 28 and ol.get_theme_constant("shadow_offset_x") == -3 and ol.get_theme_constant("shadow_offset_y") == 3, "28 号按钮文字保持 28 字号与 (-3,3) 偏移")
	_check(ol.get_theme_color("font_color") == Color(1, 1, 1, 1), "无局部颜色覆盖按钮默认主体纯白")

	# Normal -> Hover -> Pressed 状态颜色。
	_push_mouse_pos(b.get_global_rect().get_center())
	await process_frame
	await process_frame
	_check(b.is_hovered() and ol.get_theme_color("font_color").is_equal_approx(_expect_accent(orig_hover)) and not ol.get_theme_color("font_color").is_equal_approx(Color.WHITE), "按钮鼠标悬浮覆盖文字使用高对比暖金且与默认白字区分")

	var center := b.get_global_rect().get_center()
	_push_mouse_button_global(center, MOUSE_BUTTON_LEFT, true)
	await process_frame
	await process_frame
	var mode_down := b.get_draw_mode()
	var expected_press_col := _expect_accent(orig_pressed)
	if mode_down == BaseButton.DRAW_HOVER_PRESSED:
		expected_press_col = _expect_accent(orig_hover_pressed)
	_check(ol.get_theme_color("font_color").is_equal_approx(expected_press_col), "按钮按下态覆盖文字匹配原按下/悬浮按下颜色")
	_push_mouse_button_global(center, MOUSE_BUTTON_LEFT, false)
	await process_frame
	await process_frame
	_check(_button_click_count == 1, "真实鼠标点击按钮 pressed 信号恰好触发一次")

	# 点击移出并释放焦点后恢复普通色。
	b.release_focus()
	_push_mouse_pos(Vector2(20, 20))
	await process_frame
	await process_frame
	_check(ol.get_theme_color("font_color") == Color(1, 1, 1, 1), "鼠标移出后恢复默认白色主体")

	# Disabled / Focus / Toggle / 动态语义颜色。
	b.disabled = true
	InkStyle.refresh_button_style(b)
	_check(ol.get_theme_color("font_color").is_equal_approx(_expect_disabled(orig_disabled)) and ol.get_theme_color("font_shadow_color").a <= ol.get_theme_color("font_color").a + 0.01 and b.get_theme_color("font_disabled_color").a == 0.0, "禁用状态与可用白字区分且阴影随透明度同步")
	b.disabled = false
	b.focus_mode = Control.FOCUS_ALL
	b.grab_focus()
	await process_frame
	InkStyle.refresh_button_style(b)
	_check(ol.get_theme_color("font_color").is_equal_approx(_expect_accent(orig_focus)) and not ol.get_theme_color("font_color").is_equal_approx(Color.WHITE), "键盘焦点状态使用高对比焦点强调色与默认白字区分")
	b.release_focus()

	b.toggle_mode = true
	b.button_pressed = true
	InkStyle.refresh_button_style(b)
	_check(b.button_pressed and ol.get_theme_color("font_color").is_equal_approx(_expect_accent(orig_pressed)), "Toggle 选中态保留原选中强调色且不改变选中值")
	b.toggle_mode = false
	b.button_pressed = false
	b.release_focus()
	_push_mouse_pos(Vector2(20, 20))
	InkStyle.refresh_button_style(b)

	b.add_theme_color_override("font_color", Color(0.2, 1.0, 0.5, 1.0))
	await process_frame
	await process_frame
	_check(ol.get_theme_color("font_color").is_equal_approx(Color(0.2, 1.0, 0.5, 1.0)) and b.get_theme_color("font_color").a == 0.0, "适配后外部写入功能色自动同步到覆盖 Label 且原生仍透明")
	b.toggle_mode = false
	b.add_theme_color_override("font_color", Color(1, 1, 1, 1))

	# 动态文字（无手动 refresh 等待一帧 + 显式 refresh 立即生效）。
	b.text = "弃牌：剩余 12"
	InkStyle.refresh_button_style(b)
	_check(ol.text == "弃牌：剩余 12" and b.text == "弃牌：剩余 12", "refresh_button_style 立即同步动态 Button.text 且原生 text 保留")
	b.text = "自动同步的更长文字内容"
	await process_frame
	await process_frame
	InkStyle.refresh_button_style(b)
	_check(ol.text == b.text, "Button.text 变更后覆盖文字同步一致")

	# 动态尺寸调整与图标+文字。
	var pre_size := ol.size
	b.size = Vector2(340, 96)
	await process_frame
	_check(ol.size.x > pre_size.x and ol.position.x < b.size.x and ol.size.x <= b.size.x, "按钮尺寸动态调整后覆盖文字区域同步更新")
	b.icon = _make_test_icon()
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	InkStyle.refresh_button_style(b)
	_check(b.icon != null and ol.position.x >= 16.0, "图标+文字按钮覆盖文字为图标留出空间且图标属性不变")
	b.icon = null

	# CheckButton 开关图标空间与单次切换。
	var cb := CheckButton.new()
	cb.text = "敌人无敌"
	cb.custom_minimum_size = Vector2(220, 40)
	cb.size = Vector2(220, 40)
	cb.position = Vector2(100, 300)
	root.add_child(cb)
	_temp_nodes.append(cb)
	await process_frame
	InkStyle.apply_button(cb, &"button")
	cb.toggled.connect(_on_test_switch_toggled)
	var col := _button_overlay(cb)
	var icon_w: float = cb.get_theme_icon("checked").get_width()
	_check(_button_ink_ok(col.get_parent() as Button) and col.position.x + col.size.x <= cb.size.x - icon_w + 0.5, "CheckButton 覆盖文字避开右侧开关图标区域")
	_click_control(cb)
	await process_frame
	await process_frame
	_check(_switch_toggle_count == 1 and cb.button_pressed == true, "CheckButton 真实点击 toggled 只触发一次且 checked 状态正确翻转")

	# 自定义子 Label 且原生 text 为空的按钮不创建多余覆盖 Label。
	var bare_btn := Button.new()
	bare_btn.text = ""
	var child_l := Label.new()
	child_l.text = "自定义行文字"
	bare_btn.add_child(child_l)
	root.add_child(bare_btn)
	_temp_nodes.append(bare_btn)
	InkStyle.apply_button(bare_btn)
	_check(_button_overlay(bare_btn) == null and child_l.text == "自定义行文字", "原生 text 为空的自定义按钮不叠加多余文字层")

	await _clear_temp()


func _make_test_icon() -> Texture2D:
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.9, 0.4, 0.2, 1.0))
	return ImageTexture.create_from_image(img)


func _test_line_edit_input() -> void:
	_begin_section("LineEdit")
	await _clear_temp()
	var le := LineEdit.new()
	le.text = "1234567890"
	le.placeholder_text = "输入生命值"
	le.position = Vector2(60, 60)
	le.size = Vector2(320, 44)
	root.add_child(le)
	_temp_nodes.append(le)
	await process_frame

	for i in 20:
		InkStyle.apply_line_edit(le, &"compact")
	await process_frame
	var wrap_count := 0
	for ch in le.get_children():
		if ch is Control and ch.name == "InkLineEditOverlay":
			wrap_count += 1
	_check(wrap_count == 1, "LineEdit 重复适配 20 次只有 1 个覆盖容器")
	var wrap := le.get_node("InkLineEditOverlay") as Control
	var ll := le.get_node("InkLineEditOverlay/InkText") as Label
	_check(wrap.visible and ll.text == "1234567890" and _label_ink_ok(ll, FONT_MEDIUM), "非编辑态显示 Ink 覆盖文字")
	_check(ll.get_theme_constant("shadow_offset_x") == -1 and ll.get_theme_constant("shadow_offset_y") == 1, "输入框小字偏移 (-1,1)")
	_check(le.get_theme_color("font_color").a == 0.0, "非编辑态原生文字隐藏避免双字重叠")
	_check(wrap.mouse_filter == Control.MOUSE_FILTER_IGNORE and ll.mouse_filter == Control.MOUSE_FILTER_IGNORE, "覆盖层不拦截鼠标事件")

	le.text = ""
	InkStyle.refresh_line_edit(le)
	_check(ll.text == "输入生命值" and _label_ink_ok(ll, FONT_MEDIUM), "空文字时覆盖层显示 placeholder 提示")
	le.text = "1234567890"
	InkStyle.refresh_line_edit(le)

	# 鼠标点击 LineEdit 左侧进入编辑并定位光标。
	var r := le.get_global_rect()
	var click_pos := Vector2(r.position.x + 20.0, r.get_center().y)
	_push_mouse_pos(click_pos)
	_push_mouse_button_global(click_pos, MOUSE_BUTTON_LEFT, true)
	_push_mouse_button_global(click_pos, MOUSE_BUTTON_LEFT, false)
	await process_frame
	await process_frame
	_check(le.has_focus() and le.is_editing(), "鼠标点击原生 LineEdit 正常进入编辑状态")
	_check(le.caret_column < 8, "鼠标点击左侧定位光标到靠前字符附近（caret=%d）" % le.caret_column)
	_check(not wrap.visible and le.get_theme_color("font_color").a > 0.5, "编辑态隐藏展示 Label 并恢复完整原生文字绘制")

	# 输入普通数字与小数、负数、全选替换、删除、中文。
	le.text = ""
	le.caret_column = 0
	_push_key(KEY_1, 49)
	_push_key(KEY_2, 50)
	_push_key(KEY_PERIOD, 46)
	_push_key(KEY_5, 53)
	await process_frame
	_check(le.text == "12.5", "输入数字与小数成功 text=%s" % le.text)
	le.caret_column = 0
	_push_key(KEY_MINUS, 45)
	await process_frame
	_check(le.text == "-12.5", "输入负数负号成功 text=%s" % le.text)

	le.select_all()
	_push_key(KEY_7, 55)
	await process_frame
	_check(le.text == "7", "全选后输入替换整段文字成功 text=%s" % le.text)
	le.select_all()
	_push_key(KEY_BACKSPACE, 0)
	await process_frame
	_check(le.text == "", "全选 Backspace 删除成功")

	_push_unicode_char("血")
	_push_unicode_char("针")
	await process_frame
	_check(le.text == "血针", "中文 Unicode 输入成功 text=%s" % le.text)

	# 复制粘贴（真实快捷键）。
	le.text = "88"
	le.select_all()
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set("INIT_CLIP")
		_push_key(KEY_C, 0, true)
		await process_frame
		var clip_after_copy := DisplayServer.clipboard_get()
		le.deselect()
		le.caret_column = le.text.length()
		_push_key(KEY_V, 0, true)
		await process_frame
		_check(clip_after_copy == "88" and le.text == "8888", "Ctrl+C / Ctrl+V 复制粘贴正常 clip=%s text=%s" % [clip_after_copy, le.text])
	else:
		print("[InkTextStyleTest] headless 无 OS 剪贴板，复制粘贴留待真实窗口探针验证；选区与删除已由上文覆盖")
		le.deselect()

	# 失去焦点后重新显示 Ink Label 并同步最终文字。
	le.release_focus()
	await process_frame
	await process_frame
	await process_frame
	_check(not le.is_editing() and wrap.visible and ll.text == le.text and le.get_theme_color("font_color").a == 0.0, "焦点退出恢复非编辑 Ink 展示且原生文字再次透明")
	_check(le.text.contains("88") or not le.text.is_empty(), "失去焦点未清空输入内容")

	# 全选删除空内容后 placeholder 再验证。
	le.text = ""
	InkStyle.refresh_line_edit(le)
	_check(ll.text == le.placeholder_text, "清空后 placeholder 再次正确同步")
	await _clear_temp()


func _test_spin_box_behaviors() -> void:
	_begin_section("SpinBox")
	await _clear_temp()
	var spin := SpinBox.new()
	spin.min_value = -50.0
	spin.max_value = 500.0
	spin.step = 0.05
	spin.position = Vector2(80, 80)
	spin.size = Vector2(180, 40)
	spin.custom_minimum_size = Vector2(180, 40)
	spin.value = 1.25
	root.add_child(spin)
	_temp_nodes.append(spin)
	await process_frame
	InkStyle.apply_spin_box(spin)
	await process_frame
	var le := spin.get_line_edit()
	var ll := le.get_node("InkLineEditOverlay/InkText") as Label
	var wrap := le.get_node("InkLineEditOverlay") as Control
	_check(_label_ink_ok(ll, FONT_MEDIUM) and ll.text == le.text, "SpinBox 非编辑态覆盖文字等于内部格式化字符串")

	spin.set_value_no_signal(2.55)
	await process_frame
	le.edit()
	await process_frame
	le.unedit()
	le.release_focus()
	await process_frame
	await process_frame
	InkStyle.refresh_line_edit(le)
	_check(ll.text == le.text, "set_value_no_signal 经原生焦点刷新后覆盖字符串与 SpinBox 文本一致 (%s)" % le.text)

	# 非编辑态滚轮不改变数值（原生规则），编辑态滚轮按步长调整。
	var v_idle := spin.value
	_push_mouse_wheel_at(spin.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_UP)
	await process_frame
	_check(is_equal_approx(spin.value, v_idle), "未编辑态滚轮遵守原生不调整规则")

	print("[InkTextStyleTest] SpinBox 箭头点击与滚轮格式化字符串检查在真实 Forward+ 窗口探针中验证（无头不派发 SpinBox DRAW）")

	le.edit()
	await process_frame
	var v_edit := spin.value
	_push_mouse_wheel_at(le.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_UP)
	await process_frame
	await process_frame
	_check(spin.value > v_edit, "编辑态鼠标滚轮向上按步长增加")
	le.unedit()
	le.release_focus()
	await process_frame
	await process_frame
	await process_frame
	InkStyle.refresh_line_edit(le)
	_check(ll.text == le.text and wrap.visible and not le.is_editing(), "编辑结束后覆盖 Label 显示最终格式化字符串")

	# 覆盖层始终直接镜像内部 LineEdit 字符串，不自行拼接或改写格式。
	spin.set_value_no_signal(2.6)
	InkStyle.refresh_line_edit(le)
	_check(ll.text == le.text, "覆盖层直接镜像 SpinBox 内部 LineEdit 字符串 (%s)" % ll.text)
	await _clear_temp()


func _push_mouse_wheel_at(global_pos: Vector2, button_index: MouseButton) -> void:
	var mm := InputEventMouseMotion.new()
	mm.device = 16
	mm.position = global_pos
	mm.global_position = global_pos
	root.push_input(mm, true)
	var mb := InputEventMouseButton.new()
	mb.device = 16
	mb.position = global_pos
	mb.global_position = global_pos
	mb.button_index = button_index
	mb.pressed = true
	mb.factor = 1.0
	root.push_input(mb, true)
	mb.pressed = false
	root.push_input(mb, true)


func _test_tab_bar_and_containers() -> void:
	_begin_section("TabBar")
	await _clear_temp()
	var tb := TabBar.new()
	tb.size = Vector2(560, 42)
	tb.position = Vector2(60, 60)
	tb.clip_tabs = true
	root.add_child(tb)
	_temp_nodes.append(tb)
	for t in ["渲染调整", "手部调整", "玩家数据", "战斗 UI 调整", "额外标签E", "额外标签F"]:
		tb.add_tab(t)
	await process_frame
	await process_frame

	var widths_before: Array[float] = []
	for i in tb.tab_count:
		widths_before.append(tb.get_tab_rect(i).size.x)
	var orig_sel := tb.get_theme_color("font_selected_color")
	var orig_uns := tb.get_theme_color("font_unselected_color")
	var orig_dis := tb.get_theme_color("font_disabled_color")

	for i in 20:
		InkStyle.apply_tab_bar(tb, &"InkBoldSmall")
	_check(tb.tab_count == 6 and tb.get_tab_title(0) == "渲染调整", "TabBar 标题数据与数量不被修改")
	var wrapper_count := 0
	for ch in tb.get_children():
		if ch is Control and ch.name == "InkTabBarOverlay":
			wrapper_count += 1
	_check(wrapper_count == 1, "TabBar 重复适配 20 次只有 1 个外层覆盖容器")
	var widths_same := true
	for i in tb.tab_count:
		if absf(tb.get_tab_rect(i).size.x - widths_before[i]) > 0.01:
			widths_same = false
	_check(widths_same, "TabBar 原生标签宽度计算完全不变")
	var w := tb.get_node("InkTabBarOverlay") as Control
	_check(w.mouse_filter == Control.MOUSE_FILTER_IGNORE, "TabBar 覆盖容器不拦截鼠标")
	_check(_label_ink_ok(w.get_child(0) as Label, FONT_BOLD) and (w.get_child(0) as Label).text == "渲染调整", "可见标签覆盖文字使用 Bold Ink 样式")

	var selected_found := false
	var unselected_found := false
	for i in tb.tab_count:
		var l := w.get_child(i) as Label
		if not l.visible:
			continue
		if i == tb.current_tab and l.get_theme_color("font_color").is_equal_approx(orig_sel):
			selected_found = true
		if i != tb.current_tab and l.get_theme_color("font_color").is_equal_approx(orig_uns):
			unselected_found = true
	_check(selected_found and unselected_found and not orig_sel.is_equal_approx(orig_uns), "TabBar 选中与未选中文字颜色区分保留")

	tb.current_tab = 1
	await process_frame
	await process_frame
	InkStyle.refresh_tab_bar(tb)
	var l1 := w.get_child(1) as Label
	_check(l1.visible and l1.get_theme_color("font_color").is_equal_approx(orig_sel), "切换标签后选中颜色跟随当前标签")

	tb.set_tab_title(0, "新渲染页")
	InkStyle.refresh_tab_bar(tb)
	_check(tb.get_tab_title(0) == "新渲染页" and (w.get_child(0) as Label).text == "新渲染页", "标签名称变化同步覆盖文字且原生标题更新")

	tb.set_tab_disabled(1, true)
	InkStyle.refresh_tab_bar(tb)
	_check((w.get_child(1) as Label).get_theme_color("font_color").is_equal_approx(orig_dis), "禁用标签覆盖文字保留禁用颜色")
	tb.set_tab_disabled(1, false)

	tb.set_tab_hidden(5, true)
	InkStyle.refresh_tab_bar(tb)
	_check(tb.is_tab_hidden(5) and not (w.get_child(5) as Label).visible, "隐藏标签的覆盖文字同步隐藏")
	tb.set_tab_hidden(5, false)
	tb.ensure_tab_visible(5)
	await process_frame
	await process_frame
	InkStyle.refresh_tab_bar(tb)
	_check((w.get_child(5) as Label).text == "额外标签F" and _label_ink_ok(w.get_child(5) as Label), "滚动确保标签可见后覆盖文字位置与样式正确")

	# TabContainer 原生点击切换与多页标题。
	var tc := TabContainer.new()
	tc.position = Vector2(60, 180)
	tc.size = Vector2(420, 280)
	root.add_child(tc)
	_temp_nodes.append(tc)
	for title in ["玩家信息", "敌人信息", "手牌布局", "战斗操作"]:
		var page := Control.new()
		page.name = title
		tc.add_child(page)
	await process_frame
	await process_frame
	var itb := tc.get_tab_bar()
	InkStyle.apply_tab_bar(itb, &"InkBoldSmall")
	await process_frame
	InkStyle.refresh_tab_bar(itb)
	_check(itb.tab_count == 4 and itb.get_tab_title(3) == "战斗操作", "TabContainer 内部 TabBar 页标题完整保留")
	var tab1_rect := itb.get_tab_rect(1)
	var click_pt: Vector2 = itb.get_global_rect().position + tab1_rect.get_center()
	_push_mouse_pos(click_pt)
	_push_mouse_button_global(click_pt, MOUSE_BUTTON_LEFT, true)
	_push_mouse_button_global(click_pt, MOUSE_BUTTON_LEFT, false)
	await process_frame
	await process_frame
	_check(tc.current_tab == 1, "鼠标点击标签页仍由原生 TabBar 切换 current_tab（当前=%d）" % tc.current_tab)
	_check(itb.get_signal_connection_list("draw").size() == 1, "TabBar draw 同步连接仅 1 个")
	await _clear_temp()


func _test_lifecycle_and_cleanup_adapter() -> void:
	_begin_section("生命周期")
	await _clear_temp()

	# Button 恢复原始覆盖与信号连接。
	var b := Button.new()
	b.text = "可恢复按钮"
	b.size = Vector2(220, 52)
	b.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9, 1.0))
	b.add_theme_constant_override("outline_size", 4)
	root.add_child(b)
	_temp_nodes.append(b)
	await process_frame
	var b_theme_conns_before := b.get_signal_connection_list("theme_changed").size()
	InkStyle.apply_button(b)
	_check(b.get_theme_constant("outline_size") == 0 and b.get_theme_color("font_color").a == 0.0, "Button 适配后原生文字覆盖临时透明且描边置 0")
	InkStyle.remove_style_adapter(b)
	InkStyle.remove_style_adapter(b)
	_check(_button_overlay(b) == null, "remove_style_adapter 移除视觉 Label 且重复移除幂等")
	_check(b.has_theme_color_override("font_color") and b.get_theme_color("font_color") == Color(0.7, 0.8, 0.9, 1.0), "remove_style_adapter 恢复原 font_color 覆盖存在性与颜色值")
	_check(b.get_theme_constant("outline_size") == 4, "remove_style_adapter 恢复原 outline_size = 4")
	_check(b.get_signal_connection_list("draw").size() == 0 and b.get_signal_connection_list("theme_changed").size() == b_theme_conns_before, "remove_style_adapter 断开全部适配信号连接且不残留重复连接")
	InkStyle.apply_button(b)
	var ov_before_free := _button_overlay(b)
	_check(ov_before_free != null, "卸载后重新适配可再次创建有效覆盖层")
	b.queue_free()
	await process_frame
	await process_frame
	_check(not is_instance_valid(ov_before_free), "Button 释放后视觉 Label 随之释放")

	# LineEdit 恢复。
	var le := LineEdit.new()
	le.text = "原文字"
	le.size = Vector2(200, 40)
	le.add_theme_color_override("font_color", Color(0.9, 0.5, 0.5, 1.0))
	root.add_child(le)
	_temp_nodes.append(le)
	await process_frame
	var le_edit_conns_before := le.get_signal_connection_list("editing_toggled").size()
	InkStyle.apply_line_edit(le)
	_check(le.has_meta("_ink_le_style_backup"), "LineEdit 适配记录局部备份元数据")
	InkStyle.remove_style_adapter(le)
	_check(le.get_node_or_null("InkLineEditOverlay") == null and le.has_theme_color_override("font_color") and le.get_theme_color("font_color") == Color(0.9, 0.5, 0.5, 1.0), "LineEdit 卸载恢复原始 font_color 覆盖")
	_check(not le.has_theme_font_override("font"), "LineEdit 卸载移除临时 font 覆盖")
	_check(le.get_signal_connection_list("editing_toggled").size() == le_edit_conns_before, "LineEdit 卸载后 editing_toggled 连接恢复原数量")

	# TabBar 恢复。
	var tb := TabBar.new()
	tb.add_tab("标签甲")
	tb.add_tab("标签乙")
	tb.size = Vector2(240, 40)
	root.add_child(tb)
	_temp_nodes.append(tb)
	await process_frame
	InkStyle.apply_tab_bar(tb)
	_check(tb.has_theme_color_override("font_selected_color") and tb.get_theme_color("font_selected_color").a == 0.0, "TabBar 适配后原生文字颜色透明")
	InkStyle.remove_style_adapter(tb)
	_check(tb.get_node_or_null("InkTabBarOverlay") == null and not tb.has_theme_color_override("font_selected_color") and tb.get_theme_color("font_selected_color").a > 0.5, "TabBar 卸载移除透明覆盖并恢复原生选中色")
	_check(tb.get_signal_connection_list("draw").size() == 0 and tb.get_signal_connection_list("tab_changed").size() == 0, "TabBar 卸载断开全部适配信号")
	await _clear_temp()

	# 父容器整体释放后适配层自动释放，根树无游离覆盖节点。
	var box := Control.new()
	box.size = Vector2(500, 400)
	root.add_child(box)
	var refs: Array[Node] = []
	for i in 5:
		var cb_btn := Button.new()
		cb_btn.text = "容器按钮%d" % i
		cb_btn.position = Vector2(10, 10 + i * 50)
		cb_btn.size = Vector2(160, 40)
		box.add_child(cb_btn)
		InkStyle.apply_button(cb_btn)
		refs.append(_button_overlay(cb_btn))
	var le_in := LineEdit.new()
	le_in.text = "内嵌"
	box.add_child(le_in)
	InkStyle.apply_line_edit(le_in)
	refs.append(le_in.get_node("InkLineEditOverlay/InkText"))
	box.queue_free()
	await process_frame
	await process_frame
	await process_frame
	var all_freed := not is_instance_valid(box)
	for r in refs:
		if is_instance_valid(r):
			all_freed = false
	_check(all_freed, "父容器释放后其内部全部适配覆盖 Label 一并释放")
	_check(_count_overlay_named(root, "InkButtonTextOverlay") == 0 and _count_overlay_named(root, "InkLineEditOverlay") == 0 and _count_overlay_named(root, "InkTabBarOverlay") == 0, "全 SceneTree 无游离残留的文字适配节点")


func _count_overlay_named(node: Node, target_name: String) -> int:
	var count := 0
	if node.name == target_name:
		count += 1
	for ch in node.get_children():
		count += _count_overlay_named(ch, target_name)
	return count


func _test_real_scenes_combat_menu_cards() -> void:
	_begin_section("真实场景与B1兼容")
	await _clear_temp()

	# WeaponDeckCard 与基地卡牌缩放。
	var card_insts: Array[CardInstance] = []
	var templates: Array = (root.get_node("AllCardData").get_cards() as Dictionary).values()
	for i in 3:
		var tpl = templates[i % templates.size()]
		card_insts.append(CardInstance.new(int(tpl.get("id")), tpl as CardData, "ink_test_%d" % i))

	var wdc := (load("res://BaseSystem/UI/WeaponDeckCard.tscn") as PackedScene).instantiate() as Control
	_track(wdc)
	wdc.call("display_card", card_insts[0], "combat_deck", 1)
	await process_frame
	var cv := wdc.get_node("%CardView") as Control
	var cv_name := cv.get("name_label") as Label
	var cv_cost := cv.get("cost_digits").get_node("Digit") as Label
	var cv_desc := cv.get("description") as Label
	var scales_ok := true
	for s: float in [0.7, 0.9, 1.0, 1.2]:
		wdc.call("set_card_scale", s)
		if cv.scale != Vector2.ONE * s or cv_name.get_theme_font_size("font_size") != 50 or cv_name.get_theme_constant("shadow_offset_x") != -4:
			scales_ok = false
	_check(cv_name.theme_type_variation == &"InkHeavyLarge" and cv_cost.theme_type_variation == &"InkHeavyMedium" and cv_desc.theme_type_variation == &"InkBoldBody", "WeaponDeckCard 复用 B1 卡面三种 Variation")
	_check(scales_ok and _label_ink_ok(cv_name, CARD_FONT) and _label_ink_ok(cv_desc, CARD_FONT), "卡牌 0.7/0.9/1.0/1.2 缩放保持逻辑字号/偏移不变且阴影随缩放")

	var editor := (load("res://BaseSystem/UI/WeaponDeckEditor.tscn") as PackedScene).instantiate() as Control
	_track(editor)
	await process_frame
	editor.call("open_combat_view", card_insts, false)
	await process_frame
	await process_frame
	_check(editor.get_node("%CombatGrid").get_child_count() == 3, "WeaponDeckEditor 填充 3 张真实卡牌实例")
	var wn_l := editor.get_node("%WeaponName") as Label
	var hp_l := editor.get_node("Window/Content/Help") as Label
	_check(_label_ink_ok(wn_l, FONT_HEAVY) and _label_ink_ok(hp_l, FONT_BOLD), "牌组编辑器标题与说明 Label 统一 Ink 样式")
	_check(_button_ink_ok(editor.get_node("%CloseButton") as Button), "牌组编辑器关闭按钮文字适配")
	editor.call("close_editor")

	# ConversionStoragePanel 动态行。
	var csp := (load("res://ExpeditionSystem/UISystem/ConversionStoragePanel.tscn") as PackedScene).instantiate() as Control
	_track(csp)
	await process_frame
	var loot_a: Array = [
		LootContracts.ExpeditionLootView.new(&"core:loot/wooden_bowl", "木碗", null, 2, 150, 101),
		LootContracts.ExpeditionLootView.new(&"core:loot/iron_bound_shield", "镶铁木盾", null, 1, 1200, 102),
		LootContracts.ExpeditionLootView.new(&"core:loot/discarded_hammer", "废弃铁锤", null, 1, 800, 103),
	]
	var loot_b: Array = [
		LootContracts.ExpeditionLootView.new(&"core:loot/goblet", "高脚杯", null, 1, 400, 201),
	]
	var carried_v := LootContracts.ExpeditionLootContainerView.new(loot_a, 1100, 2000)
	var storage_v := LootContracts.ExpeditionLootContainerView.new(loot_b, 400, 5000)
	csp.call("open_panel", carried_v, storage_v)
	csp.call("refresh", carried_v, storage_v, "转存提示：容量充足")
	await process_frame
	_check(csp.get_node("%CarriedRows").get_child_count() == 3 and csp.get_node("%StorageRows").get_child_count() == 1, "转存面板按实例生成左右列表行")
	var storage_rows_ok := true
	for i in csp.get_node("%CarriedRows").get_child_count():
		var ch := csp.get_node("%CarriedRows").get_child(i)
		if ch is Button:
			var cb_row := ch as Button
			var ov := _button_overlay(cb_row)
			if not _button_ink_ok(cb_row, FONT_BOLD) or ov.horizontal_alignment != HORIZONTAL_ALIGNMENT_LEFT:
				storage_rows_ok = false
	for ch in csp.get_node("%StorageRows").get_children():
		if ch is Label and not _label_ink_ok(ch as Label, FONT_BOLD):
			storage_rows_ok = false
	_check(storage_rows_ok, "转存动态行 Button 左对齐覆盖与只读 Label 全部统一 Ink 样式")
	var status_csp := csp.get_node("%Status") as Label
	_check(status_csp.text == "转存提示：容量充足" and _label_ink_ok(status_csp, FONT_BOLD) and status_csp.get_theme_color("font_color").is_equal_approx(Color(0.96, 0.78, 0.52, 1.0)), "转存 Status 橙色状态色与 Variation 黑影并存")

	var empty_v := LootContracts.ExpeditionLootContainerView.new([], 0, 2000)
	csp.call("refresh", empty_v, empty_v, "")
	await process_frame
	var empty_lbl := csp.get_node("%CarriedRows").get_child(0) as Label
	_check(csp.get_node("%CarriedRows").get_child_count() == 1 and empty_lbl != null and _label_ink_ok(empty_lbl) and (csp.get_node("%DepositAll") as Button).disabled, "空容器转存空行样式与按钮禁用逻辑正常")
	csp.call("close_panel")

	# CardWorkbench 静态控件与候选卡牌按钮。
	var wb := (load("res://ExpeditionSystem/UISystem/CardWorkbench.tscn") as PackedScene).instantiate() as Control
	_track(wb)
	await process_frame
	var wb_btns_ok := true
	for path_b in ["%Close", "%Draw", "%Delete", "%Adjust", "%Confirm", "%Cancel"]:
		var b := wb.get_node(path_b) as Button
		if not _button_ink_ok(b, FONT_BOLD):
			wb_btns_ok = false
	_check(wb_btns_ok, "卡牌工作台 6 个操作按钮全部适配文字")
	var candidates_clean := true
	for i in 3:
		var cand := (wb.get_node("%Candidates") as Node).get_child(i) as Button
		if cand == null or cand.text != "" or _button_overlay(cand) != null:
			candidates_clean = false
	_check(candidates_clean, "卡牌候选 Button 保留原生空 text 和子卡面，不叠加多余文字层")
	_check(_label_ink_ok(wb.get_node("%Soul") as Label, FONT_BOLD) and _label_ink_ok(wb.get_node("%Status") as Label, FONT_BOLD), "工作台 Soul 与 Status Label 统一 Ink 样式")
	wb.call("_on_soul_changed", 27)
	wb.call("show_status", "Soul 不足，抽卡需要 3 Soul。")
	_check((wb.get_node("%Soul") as Label).text == "Soul：27" and (wb.get_node("%Status") as Label).text.contains("Soul"), "工作台动态文本更新保持样式与业务字符串")

	await _clear_temp()


func _test_real_expedition_and_tuner() -> void:
	_begin_section("真实远征与修改器")
	_entry = root.get_node("PlayerLoadoutSystem")
	_original_manager = _entry._manager
	_entry._manager = _player
	_gm = root.get_node("GameManager")

	paused = false
	var started := bool(_gm.call("start_expedition"))
	_check(started, "GameManager.start_expedition 在隔离玩家 Manager 下启动")
	if not started:
		return
	var wm_const: Dictionary = load("res://ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd").get_script_constant_map()["WorldState"]
	var explore_state := int(wm_const.get("EXPLORE", 1))
	var ok: bool = await _wait_until(func() -> bool:
		var sc := current_scene
		if sc == null or sc.scene_file_path != EXPEDITION_PATH or _gm.get("_transition_in_progress"):
			return false
		var em_node: Node = sc.get("_expedition_manager")
		if em_node == null or not em_node.get("_deck_initialized") or em_node.get("world_manager") == null:
			return false
		return em_node.get("world_manager").get("current_state") == explore_state and bool(em_node.call("_can_begin_terminal_operation"))
	, 1800)
	_check(ok, "真实 ExpeditionSystem 进入空闲探索且初始化完成")
	if not ok:
		return
	for i in 4:
		await process_frame
	var exp := current_scene
	var em: Node = exp.get("_expedition_manager")

	# 真实 CombatHUD 按钮与 V05-A 包装。
	var hud: Control = em.get("battle_manager").get("combat_hud") as Control
	var draw_b := hud.get("draw_button") as Button
	var disc_b := hud.get("discard_button") as Button
	var adv_b := hud.get("advance_button") as Button
	var wrappers_ok := true
	var btn_fonts_ok := true
	for pair: Array in [[draw_b, "DrawLayout"], [disc_b, "DiscardLayout"], [adv_b, "AdvanceLayout"]]:
		var btn: Button = pair[0]
		var wrap := btn.get_parent() as Control
		if wrap == null or wrap.name != pair[1] or wrap.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			wrappers_ok = false
		if not _button_ink_ok(btn, FONT_BOLD) or btn.get_theme_font_size("font_size") != 28 or _button_overlay(btn).get_theme_constant("shadow_offset_x") != -3:
			btn_fonts_ok = false
	_check(wrappers_ok, "V05-A 三个按钮独立包装节点名称与 mouse_filter 保持不变")
	_check(btn_fonts_ok, "战斗抽牌/弃牌/推进按钮覆盖文字 Bold 28 (-3,3) 白字黑影")

	var orig_dis_entry: Dictionary = (draw_b.get_meta("_ink_button_style_backup") as Dictionary)["colors"]
	var expected_dis_raw: Color = (orig_dis_entry["font_disabled_color"] as Dictionary)["resolved"]
	var expected_dis := _expect_disabled(expected_dis_raw)
	var input_allowed_orig: bool = hud.get("_input_allowed")
	hud.set("_input_allowed", true)
	hud.call("set_discard_mode", true)
	_check(draw_b.disabled and not disc_b.disabled and _button_overlay(draw_b).get_theme_color("font_color").is_equal_approx(expected_dis), "弃牌模式禁用抽牌按钮且覆盖文字同步禁用色 actual=%s expected=%s" % [str(_button_overlay(draw_b).get_theme_color("font_color")), str(expected_dis)])
	hud.call("set_discard_mode", false)
	_check(not draw_b.disabled and _button_overlay(draw_b).get_theme_color("font_color") == Color(1, 1, 1, 1), "退出弃牌模式按钮恢复可用与白色文字 actual=%s disabled=%s" % [str(_button_overlay(draw_b).get_theme_color("font_color")), str(draw_b.disabled)])
	hud.set("_input_allowed", input_allowed_orig)
	hud.call("_update_buttons")

	var layout_base = hud.call("get_layout_defaults")
	var mod_layout = hud.call("get_layout_defaults")
	mod_layout.set("draw_x", 24.0)
	mod_layout.set("draw_scale", 1.15)
	var apply_ok := bool(hud.call("apply_layout", mod_layout))
	await process_frame
	var ol_d := _button_overlay(draw_b)
	var center_delta := absf((ol_d.position.x + ol_d.size.x * 0.5) - draw_b.size.x * 0.5)
	_check(apply_ok and center_delta <= 2.5 and absf(draw_b.scale.x - 1.0) > 0.05, "V05-A 按钮偏移/缩放应用后覆盖文字仍居中跟随按钮不漂移")
	hud.call("apply_layout", layout_base)
	await process_frame

	_check(_label_ink_ok(hud.get("player_hp_label") as Label, FONT_HEAVY) and _label_ink_ok(hud.get("enemy_hp_label") as Label, FONT_HEAVY), "B1 玩家/敌人血量 Label 样式未退化")
	_check((hud.get("resource_values_label") as Label).theme_type_variation == &"InkCompact", "B1 资源数值 Compact Variation 未变")

	# 开发修改器：反引号真实按键打开/关闭、51 参数行、TabBar、预设按钮文案切换。
	var tuner: Node = em.get("runtime_tuner")
	_check(tuner != null and is_instance_valid(tuner), "远征开发修改器实例存在")
	if tuner != null and is_instance_valid(tuner):
		_check(await _wait_until(func() -> bool: return (tuner.get("_combat_rows") as Dictionary).size() == 51, 120), "开发修改器生成 51 个战斗 UI 参数行")
		_push_key(KEY_QUOTELEFT, 0)
		await process_frame
		await process_frame
		_check(tuner.visible and paused, "反引号键打开修改器并按原机制暂停 SceneTree")

		await _test_text_tuning(tuner)
		var cat_bar: TabBar = tuner.get("_category") as TabBar
		_check(cat_bar.get_tab_title(0) == "渲染调整" and cat_bar.get_tab_title(3) == "战斗 UI 调整", "修改器一级分类标题文本保留")
		InkStyle.refresh_tab_bar(cat_bar)
		var cat_wrap := cat_bar.get_node("InkTabBarOverlay") as Control
		var cat_labels_ok := true
		for i in cat_wrap.get_child_count():
			var l := cat_wrap.get_child(i) as Label
			if l.visible and not _label_ink_ok(l, FONT_BOLD):
				cat_labels_ok = false
		_check(cat_labels_ok, "一级分类 TabBar 可见标签覆盖文字使用 Bold Ink 样式")

		var rows: Dictionary = tuner.get("_combat_rows")
		var row_caption_ok := true
		var row_spin_ok := true
		var row_reset_ok := true
		for id_key in rows.keys():
			var row: Control = rows[id_key]
			var cap := row.get_node("Header/Caption") as Label
			if cap.theme_type_variation != &"InkCompact" or not _label_ink_ok(cap, FONT_MEDIUM):
				row_caption_ok = false
			var sb := row.get_node("Header/Number") as SpinBox
			var sle := sb.get_line_edit()
			var sll := sle.get_node_or_null("InkLineEditOverlay/InkText") as Label
			if sll == null or sll.text != sle.text or not _label_ink_ok(sll, FONT_MEDIUM):
				row_spin_ok = false
			var reset_b := row.get_node_or_null("Header/ResetOne") as Button
			if reset_b == null or reset_b.text != "↺" or not _button_ink_ok(reset_b):
				row_reset_ok = false
		_check(row_caption_ok, "全部 51 项参数名称 Label 使用 Medium 紧凑 Ink 样式")
		_check(row_spin_ok, "全部 51 项数值输入 SpinBox 覆盖文字与格式化文本一致")
		_check(row_reset_ok, "全部 51 项 ↺ 单项恢复按钮文字保留且覆盖层适配")

		# 只读行静默更新不改参数模型值。
		var tuning_model: RefCounted = tuner.get("_combat_ui") as RefCounted
		# 通过公开方法读取避免动态调用歧义。
		var before_vals: Dictionary = tuning_model.call("get_values")
		var first_id: String = rows.keys()[0]
		var first_row: Control = rows[first_id]
		var orig_v: Variant = before_vals[first_id]
		first_row.call("set_value_silent", 0.25 if float(orig_v) != 0.25 else 0.5)
		var after_vals: Dictionary = tuning_model.call("get_values")
		_check(after_vals[first_id] == orig_v, "set_value_silent 不修改参数模型数值（静默同步保护）")
		var s_line := (first_row.get_node("Header/Number") as SpinBox).get_line_edit()
		_check((s_line.get_node("InkLineEditOverlay/InkText") as Label).text == s_line.text, "静默更新后行内 SpinBox 覆盖文字即时匹配")
		first_row.call("set_value_silent", orig_v)

		# 切到战斗 UI 分类：先验证新「行动力」调参页底部预设按钮覆盖同步，再切到布局页验证布局按钮覆盖同步。
		tuner.call("_select_group", 4)
		tuner.call("_select_page", 1)
		await process_frame
		var save_b := (tuner.get("_body") as Node).get_node("Actions/Save") as Button
		var reset_gb := (tuner.get("_body") as Node).get_node("Actions/Reset") as Button
		_check(save_b.text == "保存预设" and _button_overlay(save_b).text == "保存预设" and reset_gb.text == "恢复默认" and _button_overlay(reset_gb).text == "恢复默认", "行动力调参页底部按钮文案切换同步到覆盖 Label")
		tuner.call("_select_page", 3)
		cat_bar.current_tab = 3
		tuner.call("_select_category", 3)
		await process_frame
		_check(save_b.text == "保存布局" and _button_overlay(save_b).text == "保存布局" and reset_gb.text == "恢复全部默认" and _button_overlay(reset_gb).text == "恢复全部默认", "战斗 UI 分类底部按钮文案切换同步到覆盖 Label")
		cat_bar.current_tab = 0
		tuner.call("_select_category", 0)
		_check(save_b.text == "保存" and _button_overlay(save_b).text == "保存", "切回渲染分类底部按钮恢复原文案与覆盖文字")

		var title_l := (tuner.get("_body") as Node).get_node("Top/Title") as Label
		_check(_label_ink_ok(title_l, FONT_HEAVY) and title_l.get_theme_font_size("font_size") == 25 and title_l.mouse_filter == Control.MOUSE_FILTER_STOP and title_l.get_signal_connection_list("gui_input").size() == 1, "修改器标题 Ink 样式且拖动命中/mouse_filter/gui_input 不变")

		# 浮窗尺寸保持原 _fit_frame 规则，不大幅扩张。
		var area := root.get_visible_rect().size
		var frame: Control = tuner.get("_frame") as Control
		var expected_w := minf(maxf(area.x * 0.25, 410.0), area.x)
		_check(absf(frame.size.x - expected_w) <= 1.0 and absf(frame.size.y - area.y * 0.9) <= 1.0, "修改器窗口宽高保持原 25%/90% 规则不扩张")

		# 输入框玩家数据页适配存在。
		var fields: Dictionary = tuner.get("_fields")
		var tuner_fields_ok := true
		for key_f in fields.keys():
			var fle := fields[key_f] as LineEdit
			if fle.get_node_or_null("InkLineEditOverlay") == null:
				tuner_fields_ok = false
		_check(fields.size() >= 2 and tuner_fields_ok, "玩家数据页数值输入 LineEdit 全部建立文字适配")

		_push_key(KEY_QUOTELEFT, 0)
		await process_frame
		await process_frame
		_check(not tuner.visible and not paused, "反引号键关闭修改器并恢复原非暂停状态")

	# 真实结算 UI 的各面板与隐藏同步。
	var result_ui: Node = exp.get_node("UISystem")
	result_ui.call("show_result", true)
	var vp_title := result_ui.get("victory_panel").get_node("CenterContainer/PanelContainer/VBoxContainer/Title") as Label
	var confirm_btn := result_ui.get("confirm_button") as Button
	_check((result_ui.get("victory_panel") as Control).visible and vp_title.theme_type_variation == &"InkHeavyMedium" and _label_ink_ok(vp_title, FONT_HEAVY) and _button_ink_ok(confirm_btn), "胜利面板标题 Heavy 与确认按钮覆盖样式生效")

	result_ui.call("show_return_retry", "战利品已入库", "暂时无法切换场景，请重试返回基地。")
	var retry_panel: Control = result_ui.get("extraction_retry_panel")
	var retry_btn := result_ui.get("extraction_retry_button") as Button
	_check(retry_panel.visible and _button_ink_ok(retry_btn) and _button_overlay(retry_btn).text == retry_btn.text, "撤离重试面板标题/说明与重试按钮覆盖文字同步")

	result_ui.call("show_death_return_status", "测试死亡返回失败原因：隔离写盘异常")
	var gp_panel: Control = result_ui.get("game_over_panel")
	var status_lbl := gp_panel.get_node("CenterContainer/PanelContainer/VBoxContainer/StatusLabel") as Label
	_check(gp_panel.visible and status_lbl.visible and status_lbl.text == "测试死亡返回失败原因：隔离写盘异常" and _label_ink_ok(status_lbl, FONT_BOLD), "失败面板状态原因文字更新且使用 Bold 左下黑影")

	result_ui.call("hide_result")
	_check(not vp_panel_visible(result_ui) and not retry_panel.visible and not gp_panel.visible and not _button_overlay(confirm_btn).is_visible_in_tree() and not _button_overlay(retry_btn).is_visible_in_tree(), "结算面板隐藏后适配覆盖文字同步隐藏无残留")

	# 清理真实远征场景并恢复全局引用，保证后续哈希核对干净。
	paused = false
	if current_scene != null and is_instance_valid(current_scene):
		var old := current_scene
		current_scene = null
		old.queue_free()
	await process_frame
	await process_frame
	await process_frame
	_entry._manager = _original_manager
	_check(_entry._manager == _original_manager, "真实远征测试结束恢复全局 Entry Manager")


# 验证选中单层、恢复亮字、下拉切页和独立预设，不写用户预设。
func _test_text_tuning(tuner) -> void:
	var slot = load("res://BaseSystem/UI/QuickSlotView.tscn").instantiate()
	root.add_child(slot)
	slot.setup_slot(0, null, true)
	var label := slot.get_node("%SlotNameLabel") as Label
	_check(label.get_theme_color("font_shadow_color").a == 0 and label.get_theme_constant("outline_size") == 0, "反白深字仅一层")
	slot.set_selected_state(false)
	_check(_label_ink_ok(label), "取消反白后恢复亮字阴影")
	slot.queue_free()
	var saved_path: String = tuner._text_path
	var path := "user://%s_ink.cfg" % _slot
	_check(not FileAccess.file_exists(path), "独占文字预设")
	if FileAccess.file_exists(path):
		return
	tuner._text_path = path
	tuner._group.item_selected.emit(5)
	_check(tuner._text_tabs.visible and not tuner._category.visible and not tuner._tabs.tabs_visible, "下拉选择界面文字")
	tuner._text_rows.distance.get_node("Slider").value = 4
	tuner._text_rows.opacity.get_node("Slider").value = 0.5
	tuner._weight.item_selected.emit(3)
	await process_frame
	var bright: Label = tuner._dark_example.get_parent().get_parent().get_child(0).get_child(0)
	_check(bright.get_theme_color("font_shadow_color").a == 0.5 and bright.get_theme_constant("shadow_offset_x") == -4
		and bright.get_theme_font("font").resource_path == FONT_HEAVY, "亮字偏移透明度和字重同步")
	_check(tuner._dark_example.get_theme_color("font_shadow_color").a == 0, "反白预览始终单层")
	var expected := InkStyle.text_style()
	tuner._save_preset()
	tuner._reset_defaults()
	_check(InkStyle.text_style() == InkStyle.text_defaults(), "文字恢复默认")
	tuner._load_preset()
	_check(InkStyle.text_style() == expected, "文字预设往返")
	var invalid := expected.duplicate()
	invalid.ink = Color.WHITE
	_check(not InkStyle.apply_text_style(invalid) and InkStyle.text_style() == expected, "拒绝低对比反白色")
	tuner._text_rows.shadow.get_node("Header/Switch").button_pressed = false
	_check(bright.get_theme_color("font_shadow_color").a == 0, "关闭阴影")
	tuner._reset_defaults()
	tuner._text_path = saved_path
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "清理文字预设")
	tuner._group.item_selected.emit(0)
	await process_frame


func vp_panel_visible(result_ui: Node) -> bool:
	return (result_ui.get("victory_panel") as Control).visible
