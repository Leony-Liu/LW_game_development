## 验证基地仓库、手动分解、v1 迁移与隔离基地场景交互。
## 仅使用 PID 独占测试槽与独立 SaveManager；结束时恢复全局 Entry 引用并清理全部测试文件。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const Calculator = preload("res://PlayerLoadoutSystem/warehouse_calculator.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")

const SHIELD := &"core:loot/iron_bound_shield"
const HAMMER := &"core:loot/discarded_hammer"
const GOBLET := &"core:loot/wooden_goblet"
const BOWL := &"core:loot/wooden_bowl"
const WOOD := &"core:material/wood"
const IRON := &"core:material/iron"

var _checks := 0
var _failures := 0
var _storage: Storage
var _player: Manager
var _slot := ""
var _path := ""
var _loot_defs := {}
var _material_defs := {}
var _base: Node3D
var _base_script: GDScript

func _initialize() -> void:
	_run.call_deferred()

# 记录断言，预期业务拒绝不写 push_error。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[WarehouseTest] " + label)

func _run() -> void:
	var runtime := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user.begins_with(runtime.trim_suffix("/") + "/"):
		push_error("[WarehouseTest] 必须通过隔离 CLI 运行。")
		quit(1)
		return
	_slot = "warehouse_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_path = Storage.SAVE_DIR + _slot + ".json"
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix) or DirAccess.dir_exists_absolute(_path + suffix):
			quit(1)
			return
	var catalog := root.get_node("ContentCatalog")
	for id in catalog.get_loot_ids():
		_loot_defs[id] = catalog.get_loot(id)
	for id in catalog.get_material_ids():
		_material_defs[id] = catalog.get_material(id)
	_test_calculator()
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(_storage, root.get_node("AllCardData").get_cards(),
		root.get_node("AllWeaponData").get_weapons(), _loot_defs, _material_defs,
		CONFIG.initial_warehouse_limit_grams)
	_player._slot_id = _slot
	if _player.open_profile(CONFIG):
		_test_dismantle_lifecycle()
		_test_persistence_and_migration()
		await _test_base_scene()
	else:
		_check(false, "初始化隔离玩家档")
	_cleanup()
	print("WAREHOUSE_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

# 纯计算组件与模型契约校验。
func _test_calculator() -> void:
	var calc := Calculator.new(_loot_defs, _material_defs)
	_check(calc._checked_add(Profile.MAX_COUNT, 1) == -1, "加法溢出保护")
	_check(calc._checked_multiply(1200, Profile.MAX_COUNT) == -1, "乘法溢出保护")
	_check(calc._checked_multiply(1200, 2) == 2400, "正常乘法")
	_check(calc.calculate_weight({SHIELD: 2, HAMMER: 1}) == 3150, "目标组合重量")
	_check(calc.calculate_weight({SHIELD: Profile.MAX_COUNT}) == -1, "总重溢出返回 -1")
	_check(not calc.validate_inventory({SHIELD: 0}), "库存拒绝 0 件")
	_check(not calc.validate_inventory({SHIELD: 1.5}), "库存拒绝小数件数")
	_check(not calc.validate_inventory({&"core:loot/not_exist": 1}), "库存拒绝未知 ID")
	var profile := Profile.new()
	profile.warehouse_limit_grams = 10000
	profile.warehouse_loot[SHIELD] = 2
	profile.soul = 500
	profile.materials[WOOD] = 300
	_check(profile.validate(), "含仓库模型通过校验")
	var copy := profile.clone()
	copy.warehouse_loot[SHIELD] = 1
	copy.warehouse_limit_grams = 9000
	_check(profile.warehouse_loot[SHIELD] == 2 and profile.warehouse_limit_grams == 10000, "仓库 clone 独立")
	var preview := calc.preview_dismantle(profile, Contracts.DismantleRequest.new({SHIELD: 1}, 0))
	_check(preview.valid and preview.remaining_weight_grams == 1200, "预览计算剩余重量")
	_check(profile.warehouse_loot[SHIELD] == 2 and profile.materials[WOOD] == 300, "预览不修改档案")

# 批量分解、部分保留、重复/过期/非法请求、重载与失败回滚。
func _test_dismantle_lifecycle() -> void:
	var first := _player.get_warehouse_snapshot()
	_check(first != null and first.items.is_empty() and first.limit_grams == 10000 and first.revision > 0, "新档空仓库与初始承重")
	_check(_player._module.get_schema_version(&"PROFILE") == 2, "模块 schema 为 v2")
	_seed_warehouse({SHIELD: 4, HAMMER: 3, BOWL: 1}, 10000)
	var before_text := FileAccess.get_file_as_string(_path)
	var snap := _player.get_warehouse_snapshot()
	var req := Contracts.DismantleRequest.new({SHIELD: 2, HAMMER: 1}, snap.revision)
	var preview := _player.preview_dismantle(req)
	_check(preview.valid and preview.released_weight_grams == 3150, "预览释放 3150 g")
	_check(preview.yields.get(WOOD, 0) == 14 and preview.yields.get(IRON, 0) == 12, "预览木材+14 铁+12")
	_check(preview.remaining_weight_grams == snap.total_weight_grams - 3150, "预览分解后重量")
	_check(FileAccess.get_file_as_string(_path) == before_text, "预览不写盘")
	snap.items[0].quantity = 999
	_check(_player.get_warehouse_snapshot().items[0].quantity != 999, "快照为独立副本")
	var result := _player.dismantle_loot(req)
	_check(result.success and result.snapshot != null, "整批分解成功")
	_check(result.snapshot.revision > req.revision, "提交后 revision 递增")
	_check(_find_item_quantity(result.snapshot, SHIELD) == 2 and _find_item_quantity(result.snapshot, HAMMER) == 2, "未选部分保留")
	_check(_balance(result.snapshot, WOOD) == 14 and _balance(result.snapshot, IRON) == 12, "分解后材料入账")
	_check(_player.dismantle_loot(req).success == false, "重复提交被版本拒绝")
	for bad_value in [0, -1, 1.5, "2", true]:
		var bad_req := Contracts.DismantleRequest.new({SHIELD: bad_value}, result.snapshot.revision)
		_check(not _player.preview_dismantle(bad_req).valid and not _player.dismantle_loot(bad_req).success, "拒绝非法件数 %s" % str(bad_value))
	var current_rev: int = _player.get_warehouse_snapshot().revision
	_check(not _player.dismantle_loot(Contracts.DismantleRequest.new({SHIELD: 99}, current_rev)).success, "拒绝超库存件数")
	_check(not _player.dismantle_loot(Contracts.DismantleRequest.new({&"core:loot/missing": 1}, current_rev)).success, "拒绝未知战利品")
	_check(not _player.dismantle_loot(Contracts.DismantleRequest.new({}, current_rev)).success, "拒绝空选择")
	var limited := _player.dismantle_loot(Contracts.DismantleRequest.new({SHIELD: 2, HAMMER: 1}, current_rev))
	_check(limited.success and _find_item_quantity(limited.snapshot, SHIELD) == 0 and _find_item_quantity(limited.snapshot, HAMMER) == 1, "归零删键并保留其他战利品")
	_check(not _player._module.current.warehouse_loot.has(SHIELD), "模型内部已删除零数量键")
	_check(_reload(), "分解后重载")
	_check(_player.get_warehouse_snapshot().total_weight_grams == _find_weight_sum({HAMMER: 1, BOWL: 1}), "重载重量与库存一致")
	var custom_cfg := NewGameConfig.new()
	custom_cfg.initial_weapon_id = CONFIG.initial_weapon_id
	custom_cfg.initial_warehouse_limit_grams = 7777
	_storage.unload_current_save()
	_check(_player.open_profile(custom_cfg) and _player.get_warehouse_snapshot().limit_grams == 10000, "v2 容量不被 NewGameConfig 重置")

	# 溢出拒绝：材料余额上限与库存重量上限。
	_check(_seed_warehouse({SHIELD: 1}, 10000, {WOOD: Profile.MAX_COUNT - 1}), "准备材料溢出样本")
	var overflow_snap := _player.get_warehouse_snapshot()
	var overflow_req := Contracts.DismantleRequest.new({SHIELD: 1}, overflow_snap.revision)
	_check(not _player.preview_dismantle(overflow_req).valid and not _player.dismantle_loot(overflow_req).success, "材料入账溢出拒绝分解")
	_check(_find_item_quantity(_player.get_warehouse_snapshot(), SHIELD) == 1, "溢出拒绝后库存未变")
	_check(_seed_warehouse({SHIELD: 2}, 10000), "恢复普通库存样本")
	var huge := _player._module.current.clone()
	huge.warehouse_loot[SHIELD] = Profile.MAX_COUNT
	_check(not _player._commit(huge), "超大总重库存拒绝落盘")
	_check(_player.get_warehouse_snapshot().items.size() == 1 and _find_item_quantity(_player.get_warehouse_snapshot(), SHIELD) == 2, "失败候选不影响当前档")

	# 写入失败整批回滚并解除 staged，可原地重试。
	var before_fail := _player.get_warehouse_snapshot()
	var saved_text := FileAccess.get_file_as_string(_path)
	var fail_req := Contracts.DismantleRequest.new({SHIELD: 1}, before_fail.revision)
	_block_write()
	var failed := _player.dismantle_loot(fail_req)
	_check(not failed.success and failed.snapshot != null, "写入失败返回明确失败")
	_check(_player._module.staged == null, "失败后解除 staged 锁")
	_check(_player.get_warehouse_snapshot().total_weight_grams == before_fail.total_weight_grams, "失败后内存重量不变")
	_check(FileAccess.get_file_as_string(_path) == saved_text, "失败后磁盘文件不变")
	_unblock_write()
	_storage.save_started.connect(_on_save_started_reentry, CONNECT_ONE_SHOT)
	var retried := _player.dismantle_loot(fail_req)
	_check(retried.success and _find_item_quantity(retried.snapshot, SHIELD) == 1, "解除故障后重试成功")

	# 远征活动标记下禁止分解；超重只拦新出征不拦中断恢复。
	_check(_player.save_with_expedition_marker(true), "进入活动标记")
	_check(not _player.dismantle_loot(Contracts.DismantleRequest.new({HAMMER: 1}, _player.get_warehouse_snapshot().revision)).success, "远征中拒绝分解")
	_check(_player.save_with_expedition_marker(false), "退出活动标记")

# save_started 回调内重入分解必须被拒绝，外层事务正常完成。
func _on_save_started_reentry() -> void:
	var rev: int = _player.get_warehouse_snapshot().revision
	_check(not _player.dismantle_loot(Contracts.DismantleRequest.new({SHIELD: 1}, rev)).success, "保存事务期间拒绝重入分解")

# v1 迁移不写回、正常保存才升级，以及坏档和未来版本保护。
func _test_persistence_and_migration() -> void:
	_check(_seed_warehouse({SHIELD: 3}, 10000, {IRON: 7}), "准备迁移源档案")
	var source_text := FileAccess.get_file_as_string(_path)
	var envelope: Dictionary = JSON.parse_string(source_text)
	var legacy_module: Dictionary = envelope.modules_data.player_profile.duplicate(true)
	legacy_module["schema_version"] = 1
	legacy_module.erase("warehouse_loot")
	legacy_module.erase("warehouse_limit_grams")
	envelope.modules_data["player_profile"] = legacy_module
	_storage.unload_current_save()
	var legacy_text := JSON.stringify(envelope)
	_write(legacy_text)
	_check(_player.open_profile(CONFIG), "v1 档案可加载迁移")
	var migrated := _player.get_warehouse_snapshot()
	_check(migrated.items.is_empty() and migrated.limit_grams == CONFIG.initial_warehouse_limit_grams, "v1 补空库存与批准容量")
	_check(_balance(migrated, IRON) == 7 and migrated.revision > 0, "v1 保留原武器材料字段")
	_check(FileAccess.get_file_as_string(_path) == legacy_text, "v1 迁移后不立即写盘")
	_check(_storage.save_game(), "迁移后正常保存")
	var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path)).modules_data.player_profile
	_check(upgraded.schema_version == 2 and upgraded.has("warehouse_loot") and upgraded.warehouse_limit_grams == 10000, "正常保存写入 v2")

	# 构造坏样本并确认原文件字节与内存均不被覆盖。
	_storage.unload_current_save()
	_check(_player.open_profile(CONFIG) and _player.save_with_expedition_marker(false), "生成有效 v2 基准文件")
	var valid_text := FileAccess.get_file_as_string(_path)
	for kind in ["future", "unknown_loot", "zero_qty", "float_qty", "zero_limit", "bad_v1",
			"v1_with_loot", "v1_with_limit", "v1_with_both"]:
		var env: Dictionary = JSON.parse_string(valid_text)
		var p: Dictionary = env.modules_data.player_profile
		match kind:
			"future": p.schema_version = 99
			"unknown_loot": p.warehouse_loot["other:loot/nope"] = 1
			"zero_qty": p.warehouse_loot[String(SHIELD)] = 0
			"float_qty": p.warehouse_loot[String(SHIELD)] = 1.5
			"zero_limit": p.warehouse_limit_grams = 0
			"v1_with_loot", "v1_with_limit", "v1_with_both":
				p.schema_version = 1
				p.warehouse_loot[String(SHIELD)] = 3
				if kind == "v1_with_loot":
					p.erase("warehouse_limit_grams")
				elif kind == "v1_with_limit":
					p.erase("warehouse_loot")
			"bad_v1":
				p.schema_version = 1
				p.erase("warehouse_loot")
				p.erase("warehouse_limit_grams")
				p.materials["core:material/unknown"] = 1
		var text := JSON.stringify(env)
		_write(text)
		_check(not _storage.load_slot(_slot), "拒绝坏样本 " + kind)
		_check(FileAccess.get_file_as_string(_path) == text, "拒绝后保留原文件 " + kind)
	_write(valid_text)
	_storage.unload_current_save()
	_check(_player.open_profile(CONFIG), "恢复有效档案")

# 在真实 Base.tscn 上通过替换内部 Manager 使用隔离存档，测试 E、ESC、面板与超重限制。
func _test_base_scene() -> void:
	_base_script = load("res://BaseSystem/Scripts/Base.gd") as GDScript
	_check(_base_script != null and _base_script.can_instantiate(), "Base 脚本可编译实例化")
	_seed_warehouse({}, 10000)
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_manager = entry._manager
	entry._manager = _player
	var packed := load("res://BaseSystem/Base.tscn") as PackedScene
	_base = packed.instantiate()
	root.add_child(_base)
	current_scene = _base
	await process_frame
	var warehouse_area: Area3D = _base.get_node("Facility/Warehouse/InteractionArea")
	var dismantle_area: Area3D = _base.get_node("Facility/DismantleStation/InteractionArea")
	var entrance_area: Area3D = _base.get_node("Facility/testentrance/InteractionArea")
	var editor_area: Area3D = _base.get_node("Facility/testcardeditor/InteractionArea")
	_check(warehouse_area != null and warehouse_area.get_node_or_null("CollisionShape3D") != null, "仓库 Area3D 与碰撞形状")
	_check(dismantle_area != null and dismantle_area.get_node_or_null("CollisionShape3D") != null, "分解台 Area3D 与碰撞形状")
	_check(_base.get("warehouse_area") == warehouse_area and _base.get("dismantle_area") == dismantle_area, "Base 导出设施引用绑定")
	var ui: CanvasLayer = _base.get("base_ui")
	var panel: Control = ui.get_node("%WarehousePanel")
	_check(ui.validate_configuration() and panel.validate_configuration(), "BaseUI 与仓库面板配置校验")

	# 空仓库 E 打开与 ESC 恢复控制。
	await _move_player_to(warehouse_area)
	_check(panel.get_node("%EmptyLabel") != null, "空状态控件存在")
	_press(_base,"interact")
	_check(_base.get("_modal") == _base_script.Modal.WAREHOUSE and panel.visible, "仓库 E 打开只读面板")
	_check(panel.get_node("%ItemsBox").get_child_count() == 0 and panel.get_node("%EmptyLabel").visible, "空档仓库显示空状态")
	_press(_base,"ui_cancel")
	_check(_base.get("_modal") == _base_script.Modal.NONE and not panel.visible, "仓库 ESC 关闭")
	_check(_controls_restored(), "仓库关闭恢复探索控制")

	# 20 种物品混合库存、总重、纵向滚动与关闭按钮切换。
	var mixed := {}
	var expected_weight := 0
	for id in _loot_defs.keys():
		mixed[id] = 2
		expected_weight += _loot_defs[id].get_weight_grams() * 2
	_seed_warehouse(mixed, 10000)
	await _move_player_to(warehouse_area)
	_press(_base,"interact")
	_check(panel.get_node("%ItemsBox").get_child_count() == 20, "20 种战利品全部列出")
	_check(panel.get_node("%WeightLabel").text.contains(str(expected_weight)), "列表总重与 CSV 汇总一致")
	_check(panel.get_node("%MaterialsLabel").text.contains("布料") and panel.get_node("%SoulLabel").text.contains("魂"), "显示五种材料与魂")
	await process_frame
	await process_frame
	var scroll: ScrollContainer = panel.get_node("%ItemsScroll")
	_check(scroll.get_v_scroll_bar().max_value > scroll.size.y, "20 项列表出现纵向滚动容量")
	scroll.scroll_vertical = 320
	await process_frame
	_check(scroll.scroll_vertical > 0, "滚动位置可更新")
	panel.get_node("%CloseButton").pressed.emit()
	_check(_base.get("_modal") == _base_script.Modal.NONE and _controls_restored(), "关闭按钮恢复控制")

	# 从仓库切到分解台，控件选择、实时预览、全选/清空与 ESC 放弃选择。
	_seed_warehouse({SHIELD: 6, HAMMER: 3, BOWL: 2}, 10000)
	await _move_player_to(warehouse_area)
	_press(_base,"interact")
	_press(_base,"ui_cancel")
	await _move_player_to(dismantle_area)
	_press(_base,"interact")
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE and panel.visible and panel.get_node("%PreviewPanel").visible, "分解台 E 打开分解模式")
	var clean_before := FileAccess.get_file_as_string(_path)
	panel._set_quantity(SHIELD, 2)
	panel._set_quantity(HAMMER, 1)
	_check(panel.get_node("%YieldLabel").text.contains("木材 +14") and panel.get_node("%YieldLabel").text.contains("铁 +12"), "UI 实时预览显示材料收益")
	_check(panel.get_node("%ReleaseLabel").text.contains("3150") and not panel.get_node("%SubmitButton").disabled, "UI 实时显示释放重量与可提交状态")
	var spins: Dictionary = panel._spinboxes
	_check(spins.has(SHIELD), "分解行数量 SpinBox 已建立")
	if spins.has(SHIELD):
		spins[SHIELD].value = 1.0
	_check(panel._selection.get(SHIELD, 0) == 1, "SpinBox 输入同步临时数量")
	panel.get_node("%SelectAllButton").pressed.emit()
	_check(panel._selection.get(HAMMER, 0) == 3, "全选按钮选择全部库存")
	panel.get_node("%ClearButton").pressed.emit()
	_check(panel._selection.is_empty() and panel.get_node("%SubmitButton").disabled, "清空选择按钮")
	_check(FileAccess.get_file_as_string(_path) == clean_before, "预览与清空不保存")
	panel._set_quantity(HAMMER, 2)
	_press(_base,"ui_cancel")
	_check(_base.get("_modal") == _base_script.Modal.NONE and _controls_restored(), "有选择时 ESC 放弃并恢复控制")
	await _move_player_to(dismantle_area)
	_press(_base,"interact")
	_check(panel._selection.is_empty(), "重新打开不残留旧选择")

	# 确认整批分解与顶部材料栏刷新。
	panel._set_quantity(SHIELD, 2)
	panel._set_quantity(HAMMER, 1)
	panel.get_node("%SubmitButton").pressed.emit()
	_check(_find_item_quantity(_player.get_warehouse_snapshot(), SHIELD) == 4, "面板确认分解扣减库存")
	_check(_balance(_player.get_warehouse_snapshot(), WOOD) == 14 and _balance(_player.get_warehouse_snapshot(), IRON) == 12, "面板确认后材料入账")
	_check(panel.get_node("%FeedbackLabel").text.contains("分解成功") and ui.get_node("%MaterialBalances").text.contains("木材 14"), "提交反馈与材料栏刷新")
	await _test_typed_quantity(panel, 4, 1)
	await _test_typed_quantity(panel, 1, 2)
	await _test_typed_quantity(panel, 0, 1)
	_press(_base,"ui_cancel")

	# 超重：仓库可整理，出征确认提示超重克数与分解台位置，中断恢复不误拦。
	_seed_warehouse({SHIELD: 8, GOBLET: 4}, 10000)
	_check(_player.get_warehouse_snapshot().total_weight_grams == 10400 and _player.get_warehouse_snapshot().overweight_grams == 400, "超重样本重量 10400")
	_check(_player.prepare_expedition() == null, "超重禁止新 prepare_expedition")
	_check(not _player.save_with_expedition_marker(true) and not _player.was_expedition_active(), "超重禁止新置活动标记")
	await _move_player_to(entrance_area)
	_press(_base,"interact")
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION, "入口 E 打开出征确认")
	ui.get_node("%ExpeditionConfirmation").get_ok_button().pressed.emit()
	var dialog_text: String = ui.get_node("%ExpeditionConfirmation").dialog_text
	_check(dialog_text.contains("400") and dialog_text.contains("分解台"), "超重提示需减轻克数与分解台位置")
	_check(_base.get("_modal") == _base_script.Modal.EXPEDITION and not _base.get("_entry_requested") and current_scene == _base, "超重确认不启动远征或切场")
	_press(_base,"ui_cancel")
	_check(_base.get("_modal") == _base_script.Modal.NONE and _controls_restored(), "超重确认窗 ESC 关闭恢复控制")

	# 模拟已有中断恢复标记：即使超重，prepare 与保存 active 均允许恢复路径。
	var recovering: Profile = _player._module.current.clone()
	recovering.expedition_was_active = true
	_check(_player._commit(recovering), "写入超重下的已有活动标记")
	_check(_player.prepare_expedition() != null, "超重中断恢复不被误拦截")
	_check(_player.save_with_expedition_marker(true), "恢复路径可重复保存 active")
	var base_only: Profile = _player._module.current.clone()
	base_only.expedition_was_active = false
	_check(_player._commit(base_only), "返回基地非活动状态")

	# 分解 2 个木制酒杯释放 400 g，恰好满载 10000 g 后解除阻止。
	await _move_player_to(dismantle_area)
	_press(_base,"interact")
	panel._set_quantity(GOBLET, 2)
	panel.get_node("%SubmitButton").pressed.emit()
	_check(_player.get_warehouse_snapshot().total_weight_grams == 10000 and _player.get_warehouse_snapshot().overweight_grams == 0, "分解后恰好满载 10000 g")
	_check(_player.get_expedition_block_reason().is_empty() and _player.prepare_expedition() != null, "恰好满载解除出征限制")
	_press(_base,"ui_cancel")

	# 材料与魂不占重；牌组编辑入口回归。
	_check(_seed_warehouse({BOWL: 2}, 10000, {WOOD: 50000}, 9999), "准备不占重材料与魂样本")
	_check(_player.get_warehouse_snapshot().total_weight_grams == 300 and _player.get_warehouse_snapshot().overweight_grams == 0, "材料与魂不占仓库承重")
	await _move_player_to(editor_area)
	_press(_base,"interact")
	_check(_base.get("_modal") == _base_script.Modal.DECK_EDITOR, "牌组编辑器 E 回归")
	_press(_base,"ui_cancel")
	_check(_base.get("_modal") == _base_script.Modal.NONE and _controls_restored(), "牌组编辑器 ESC 恢复控制")

	# 还原场景与全局 Entry 状态。
	current_scene = null
	_base.queue_free()
	_base = null
	await process_frame
	entry._manager = original_manager

# 通过视口同帧投递按下和松开，覆盖快速点击时焦点尚未完成转移的情况。
func _click(control: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = control.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)

# 直接键入数量后不按回车，检查预览、实际扣除和入账均按新值执行。
func _test_typed_quantity(panel: Control, previous: int, quantity: int) -> void:
	for frame in 5:
		await process_frame
	var before := _player.get_warehouse_snapshot()
	if not panel._spinboxes.has(SHIELD):
		_check(false, "手动输入前应仍有木盾")
		return
	panel._set_quantity(SHIELD, previous)
	var spin: SpinBox = panel._spinboxes[SHIELD]
	var edit := spin.get_line_edit()
	_click(edit)
	await process_frame
	edit.grab_focus()
	edit.edit()
	edit.select_all()
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_0 + quantity
		key.unicode = 48 + quantity
		key.pressed = down
		root.push_input(key, true)
	await process_frame
	_check(edit.text == str(quantity) and panel._selection.get(SHIELD) == quantity, "键入同步分解件数")
	_check(panel.get_node("%ReleaseLabel").text.contains(str(1200 * quantity)), "未失焦时预览按新件数计算")
	_click(panel.get_node("%SubmitButton"))
	await process_frame
	var after := _player.get_warehouse_snapshot()
	_check(_find_item_quantity(after, SHIELD) == _find_item_quantity(before, SHIELD) - quantity, "快速确认按键入数量扣除")
	_check(_balance(after, WOOD) == _balance(before, WOOD) + 6 * quantity, "快速确认按键入数量入账")

# 将玩家碰撞体移动到指定 Area3D 附近并等待物理重叠同步。
func _move_player_to(area: Area3D) -> void:
	var visual = _base.get("player_visual")
	visual.player.global_position = area.global_position + Vector3(0, -0.8, 0)
	visual.player.velocity = Vector3.ZERO
	for i in 6:
		await physics_frame
		if area.overlaps_body(visual.player):
			break
	_base._update_interaction_target()

# 构造 InputEventAction 按真实路由发送给 Base 的输入入口。
# 非独占弹窗走 Viewport 完整输入分发；独占 ConfirmationDialog 在 headless 下直接调用 Base 未处理输入入口。
func _press(base: Node, action: String) -> void:
	var event := InputEventAction.new()
	event.action = StringName(action)
	event.pressed = true
	if action == "ui_cancel" and _base.get("_modal") == _base_script.Modal.EXPEDITION:
		base._unhandled_input(event)
	else:
		base.get_viewport().push_input(event)

# 检查 PlayerVisual 已回到 explore 且玩家输入恢复激活。
func _controls_restored() -> bool:
	var visual = _base.get("player_visual")
	return visual != null and visual.current_mode == "explore" and visual.player.is_active

# 克隆当前档并替换测试仓库与材料后提交到隔离槽。
func _seed_warehouse(loot_map: Dictionary, limit: int, materials_map: Dictionary = {}, soul: int = 0) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_loot.clear()
	for key in loot_map:
		candidate.warehouse_loot[StringName(key)] = int(loot_map[key])
	candidate.warehouse_limit_grams = limit
	candidate.materials.clear()
	for key in materials_map:
		candidate.materials[StringName(key)] = int(materials_map[key])
	candidate.soul = soul
	candidate.expedition_was_active = false
	return _player._commit(candidate)

func _reload() -> bool:
	_storage.unload_current_save()
	return _player.open_profile(CONFIG)

func _block_write() -> void:
	_check(DirAccess.make_dir_absolute(_path + ".tmp") == OK, "模拟写入失败")

func _unblock_write() -> void:
	_check(DirAccess.remove_absolute(_path + ".tmp") == OK, "恢复临时路径")

func _write(text: String) -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	_check(file != null, "写入测试文件")
	if file != null:
		file.store_string(text)
		file.close()

func _find_item_quantity(snapshot: Contracts.WarehouseSnapshot, id: StringName) -> int:
	if snapshot == null:
		return -1
	for item in snapshot.items:
		if item.content_id == id:
			return item.quantity
	return 0

func _balance(snapshot: Contracts.WarehouseSnapshot, id: StringName) -> int:
	if snapshot == null:
		return -1
	for material in snapshot.materials:
		if material.content_id == id:
			return material.balance
	return -1

func _find_weight_sum(counts: Dictionary) -> int:
	var total := 0
	for key in counts:
		total += int(_loot_defs[StringName(key)].get_weight_grams()) * int(counts[key])
	return total

# 清理本次独占槽位、备份和临时路径。
func _cleanup() -> void:
	if _player != null and _storage != null:
		_storage.unload_current_save()
		_storage.delete_save(_slot)
		_storage.free()
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)
		elif DirAccess.dir_exists_absolute(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)
