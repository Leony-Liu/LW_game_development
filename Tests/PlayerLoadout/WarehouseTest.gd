## 验证基地仓库、手动分解、v1 迁移与隔离基地场景交互。
## 仅使用 PID 独占测试槽与独立 SaveManager；结束时恢复全局 Entry 引用并清理全部测试文件。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const Calculator = preload("res://PlayerLoadoutSystem/warehouse_calculator.gd")
const ConsumableCalc = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")
const WeaponInst = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const RackContracts = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const DeckEditorScene = preload("res://BaseSystem/UI/WeaponDeckEditor.tscn")
const CONFIG = preload("res://Scripts/NewGame.tres")

const SHIELD := &"core:loot/iron_bound_shield"
const HAMMER := &"core:loot/discarded_hammer"
const GOBLET := &"core:loot/wooden_goblet"
const BOWL := &"core:loot/wooden_bowl"
const WOOD := &"core:material/wood"
const IRON := &"core:material/iron"
const SMALL := &"core:consumable/small_syringe"
const MEDIUM := &"core:consumable/medium_syringe"
const STEEL := &"core:material/steel"
const LEATHER := &"core:material/leather"
const CLOTH := &"core:material/cloth"

var _checks := 0
var _failures := 0
var _storage: Storage
var _player: Manager
var _slot := ""
var _path := ""
var _loot_defs := {}
var _material_defs := {}
var _consumable_defs := {}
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
	for id in catalog.get_consumable_ids():
		_consumable_defs[id] = catalog.get_consumable(id)
	_test_calculator()
	_test_consumable_calculator()
	_storage = Storage.new()
	root.add_child(_storage)
	_player = Manager.new(_storage, root.get_node("AllCardData").get_cards(),
		root.get_node("AllWeaponData").get_weapons(), _loot_defs, _material_defs,
		CONFIG.initial_warehouse_limit_grams, _consumable_defs, _mc_base_recipes())
	_player._slot_id = _slot
	if _player.open_profile(CONFIG):
		_test_dismantle_lifecycle()
		_test_persistence_and_migration()
		_test_consumable_migration_and_bad_saves()
		await _test_base_scene()
		await _test_base_consumable_ui()
		await _test_medical_station_ui()
		_rack_ui_completed = false
		await _test_weapon_rack_ui()
		_check(_rack_ui_completed, "06B 武器架 UI 专项场景完整执行至末尾未被脚本错误中断")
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
	_check(_player._module.get_schema_version(&"PROFILE") == 3, "模块 schema 为 v3")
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
	_check(_player.open_profile(custom_cfg) and _player.get_warehouse_snapshot().limit_grams == 10000, "已保存容量不被 NewGameConfig 重置")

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
	legacy_module.erase("warehouse_consumables")
	legacy_module.erase("backpack_consumables")
	legacy_module.erase("quick_slots")
	envelope.modules_data["player_profile"] = legacy_module
	_storage.unload_current_save()
	var legacy_text := JSON.stringify(envelope)
	_write(legacy_text)
	_check(_player.open_profile(CONFIG), "v1 档案可加载迁移")
	var migrated := _player.get_warehouse_snapshot()
	_check(migrated.items.is_empty() and migrated.limit_grams == CONFIG.initial_warehouse_limit_grams, "v1 补空库存与批准容量")
	_check(_consumables_empty(_player.get_consumable_snapshot()), "v1 迁移不补发赠品且消耗品为空")
	_check(_balance(migrated, IRON) == 7 and migrated.revision > 0, "v1 保留原武器材料字段")
	_check(FileAccess.get_file_as_string(_path) == legacy_text, "v1 迁移后不立即写盘")
	_check(_storage.save_game(), "迁移后正常保存")
	var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path)).modules_data.player_profile
	_check(
		upgraded.schema_version == 3 and upgraded.has("warehouse_loot") and upgraded.warehouse_limit_grams == 10000
		and upgraded.has("warehouse_consumables") and upgraded.has("backpack_consumables") and upgraded.has("quick_slots"),
		"正常保存写入 v3"
	)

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

func _consumables_empty(snapshot) -> bool:
	if snapshot == null or snapshot.warehouse_items.size() != 0 or snapshot.backpack_unequipped_items.size() != 0:
		return false
	return snapshot.slots.size() == 4 and snapshot.total_carried_count == 0 and _slots_all_empty(snapshot.slots)

func _slots_all_empty(slots: Array) -> bool:
	for slot_id in slots:
		if String(slot_id) != "":
			return false
	return true

# 纯消耗品计算组件：原始校验、快照隔离、赠品与 MAX_COUNT 堆叠溢出。
func _test_consumable_calculator() -> void:
	var calc := ConsumableCalc.new(_consumable_defs)
	_check(calc.validate_raw_map({String(SMALL): 2}) and calc.validate_raw_map({String(SMALL): 2.0}), "原始数量接受 int 与整数值 JSON 数")
	_check(not calc.validate_raw_map({SMALL: 1, MEDIUM: 0}), "原始字典含零件数项整体拒绝")
	_check(not calc.validate_raw_map({String(SMALL): 2.5}) and not calc.validate_raw_map({String(SMALL): 0}), "原始字典拒绝小数与零件数")
	_check(calc.validate_raw_slots([String(SMALL), "", "", ""]) and calc.validate_raw_slots(["", "", "", ""]), "原始槽位合法通过")
	_check(not calc.validate_raw_slots(["", ""]) and not calc.validate_raw_slots(["", "", "", "", ""]), "原始槽位拒绝非四长度")
	_check(calc.validate_gift({}) and calc.validate_gift({String(SMALL): 2}) and not calc.validate_gift({String(SMALL): 0}), "赠品配置校验规则正确")

	var profile := Profile.new()
	profile.warehouse_limit_grams = 10000
	profile.warehouse_consumables[SMALL] = 3
	profile.backpack_consumables[SMALL] = 1
	profile.quick_slots[0] = SMALL
	_check(profile.validate() and calc.validate_profile(profile), "纯模型与引用双层校验均通过")
	profile.warehouse_consumables[&"core:consumable/nope"] = 1
	_check(profile.validate() and not calc.validate_profile(profile), "未知 ID 由定义引用层拦截")
	profile.warehouse_consumables.erase(&"core:consumable/nope")
	var snap = calc.build_snapshot(profile, 7)
	snap.warehouse_items[0].quantity = 99
	snap.slots[0] = &""
	var snap_again = calc.build_snapshot(profile, 7)
	_check(snap_again.warehouse_items[0].quantity == 3 and snap_again.slots[0] == SMALL and profile.quick_slots[0] == SMALL, "快照深拷贝不影响模型与后续快照")
	_check(snap_again.slot_views.size() == 4 and snap_again.slot_views[1] == null and snap_again.get_slot_view(3) == null and snap_again.get_slot_view(9) == null, "slot_views 固定四槽且空槽越界安全返回 null")
	_check(snap_again.get_slot_view(0) != null and snap_again.get_slot_view(0).heal_amount == 15 and snap_again.get_slot_view(0).cooldown_duration == 20 and snap_again.warehouse_items[0].heal_amount == 15 and snap_again.warehouse_items[0].cooldown_duration == 20, "槽视图与列表视图携带治疗量与冷却时长")

	profile.backpack_consumables[SMALL] = 1
	profile.warehouse_consumables[SMALL] = Profile.MAX_COUNT
	_check(calc.apply_deposit(profile, {SMALL: 1}) != "" and profile.warehouse_consumables[SMALL] == Profile.MAX_COUNT and profile.backpack_consumables[SMALL] == 1, "仓库堆叠满 MAX_COUNT 时存回拒绝且不部分写入")
	profile.warehouse_consumables[SMALL] = Profile.MAX_COUNT - 1
	profile.backpack_consumables[SMALL] = 2
	_check(calc.apply_deposit(profile, {SMALL: 2}) != "" and profile.warehouse_consumables[SMALL] == Profile.MAX_COUNT - 1 and profile.backpack_consumables[SMALL] == 2, "存回跨 MAX_COUNT 溢出拒绝且候选不变")

# 验收 3、12：v1/v2 迁移到 v3 不补赠品、资产完整；.bak 旧版本恢复；35+ 种坏档拒绝且不覆盖。
func _test_consumable_migration_and_bad_saves() -> void:
	_check(_seed_warehouse({SHIELD: 2, HAMMER: 1}, 7777, {IRON: 11}, 42), "准备迁移资产基线")
	var seeded: Profile = _player._module.current.clone()
	seeded.prototype_gold = 9
	_check(_player._commit(seeded), "写入基线 prototype_gold")
	var weapon_before: Dictionary = _player.get_weapon_snapshot().to_dictionary()
	var source_json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))

	# v2 -> v3 迁移：保留自定义承重 7777 与全部资产，消耗品为空。
	var v2_env: Dictionary = source_json.duplicate(true)
	var v2_p: Dictionary = v2_env.modules_data.player_profile
	v2_p["schema_version"] = 2
	v2_p.erase("warehouse_consumables")
	v2_p.erase("backpack_consumables")
	v2_p.erase("quick_slots")
	_storage.unload_current_save()
	var v2_text := JSON.stringify(v2_env)
	_write(v2_text)
	_check(_player.open_profile(CONFIG), "合法 v2 存档可加载迁移")
	var ws_v2 = _player.get_warehouse_snapshot()
	_check(
		ws_v2 != null and ws_v2.limit_grams == 7777 and ws_v2.total_weight_grams == 3150 and _balance(ws_v2, IRON) == 11 and ws_v2.soul == 42
		and _find_item_quantity(ws_v2, SHIELD) == 2 and _find_item_quantity(ws_v2, HAMMER) == 1 and _player.get_material_balances().get("gold", 0) == 9,
		"v2 迁移保留仓库战利品、上限、材料、魂与黄金"
	)
	_check(_player.get_weapon_snapshot() != null and _player.get_weapon_snapshot().to_dictionary() == weapon_before, "v2 迁移保留武器与牌组 UID")
	_check(_consumables_empty(_player.get_consumable_snapshot()), "v2 迁移后消耗品库存背包与快捷槽为空且无赠品")
	_check(FileAccess.get_file_as_string(_path) == v2_text, "v2 迁移后不立即改写文件")
	_check(_player.save_with_expedition_marker(false), "v2 迁移后正常提交写盘")
	var upgraded: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path)).modules_data.player_profile
	_check(upgraded.schema_version == 3 and upgraded.warehouse_consumables.is_empty() and upgraded.quick_slots == ["", "", "", ""], "正常提交写入 v3 且通过写后回读")
	_check(FileAccess.get_file_as_string(_path + ".bak") == v2_text, "提交后 .bak 保存上一版 v2 原文")

	# 从仍为 v2 的 .bak 备份恢复，同样走迁移且不补赠品。
	_storage.unload_current_save()
	_check(DirAccess.remove_absolute(_path) == OK and _player.open_profile(CONFIG), "主档缺失从 v2 .bak 备份恢复")
	_check(_player.get_warehouse_snapshot().limit_grams == 7777 and _consumables_empty(_player.get_consumable_snapshot()), "v2 备份恢复资产保留且无赠品")

	# 纯 v1 -> v3 迁移：补空战利品与批准容量，不补赠品，原其余字段完整。
	var v1_env: Dictionary = source_json.duplicate(true)
	var v1_p: Dictionary = v1_env.modules_data.player_profile
	v1_p["schema_version"] = 1
	v1_p.erase("warehouse_loot")
	v1_p.erase("warehouse_limit_grams")
	v1_p.erase("warehouse_consumables")
	v1_p.erase("backpack_consumables")
	v1_p.erase("quick_slots")
	_storage.unload_current_save()
	var v1_text := JSON.stringify(v1_env)
	_write(v1_text)
	_check(_player.open_profile(CONFIG), "合法 v1 存档迁移到 v3 可读")
	var ws_v1 = _player.get_warehouse_snapshot()
	_check(
		ws_v1 != null and ws_v1.items.is_empty() and ws_v1.limit_grams == CONFIG.initial_warehouse_limit_grams
		and _balance(ws_v1, IRON) == 11 and ws_v1.soul == 42 and _player.get_material_balances().get("gold", 0) == 9,
		"v1 迁移保留材料、魂、黄金并补批准仓库容量"
	)
	_check(_player.get_weapon_snapshot() != null and _player.get_weapon_snapshot().to_dictionary() == weapon_before, "v1 迁移保留武器牌组")
	_check(_consumables_empty(_player.get_consumable_snapshot()) and FileAccess.get_file_as_string(_path) == v1_text, "v1 迁移消耗品为空、无赠品且不立即写盘")
	_check(_storage.save_game(), "v1 迁移后正常保存升级 v3")
	_check(_reload(), "迁移写盘后重载 v3 成功")
	_check(_consumables_empty(_player.get_consumable_snapshot()) and _player.get_material_balances().get("gold", 0) == 9, "迁移写盘重载仍不补赠品且资产完整")

	var valid_text := FileAccess.get_file_as_string(_path)
	var current_ref = _player._module.current
	var bad_kinds := [
		"future_99", "version_0", "version_neg",
		"v1_with_v3_only", "v2_missing_loot",
		"v2_only_wh_cons", "v2_only_bp_cons", "v2_only_slots", "v2_all_v3",
		"v3_missing_wh_cons", "v3_missing_bp_cons", "v3_missing_slots",
		"wh_cons_unknown", "wh_cons_loot_id", "bp_cons_material_id",
		"wh_cons_zero", "wh_cons_neg", "wh_cons_float", "bp_cons_str_num", "wh_cons_over_max",
		"wh_cons_not_dict", "bp_cons_not_dict",
		"slots_not_array", "slots_len_3", "slots_len_5", "slots_num_elem", "slots_unknown_id", "slots_loot_id",
		"over_capacity_9", "over_capacity_12", "schema_string",
	]
	var small_str := String(SMALL)
	for kind in bad_kinds:
		var env: Dictionary = JSON.parse_string(valid_text)
		var p: Dictionary = env.modules_data.player_profile
		match kind:
			"future_99": p.schema_version = 99
			"version_0": p.schema_version = 0
			"version_neg": p.schema_version = -1
			"schema_string": p.schema_version = "3"
			"v1_with_v3_only":
				p.schema_version = 1
				p.erase("warehouse_loot")
				p.erase("warehouse_limit_grams")
			"v2_missing_loot":
				p.schema_version = 2
				p.erase("warehouse_loot")
				p.erase("warehouse_limit_grams")
				_erase_v3_fields(p)
			"v2_all_v3": p.schema_version = 2
			"v2_only_wh_cons", "v2_only_bp_cons", "v2_only_slots":
				p.schema_version = 2
				if kind != "v2_only_wh_cons":
					p.erase("warehouse_consumables")
				if kind != "v2_only_bp_cons":
					p.erase("backpack_consumables")
				if kind != "v2_only_slots":
					p.erase("quick_slots")
			"v3_missing_wh_cons": p.erase("warehouse_consumables")
			"v3_missing_bp_cons": p.erase("backpack_consumables")
			"v3_missing_slots": p.erase("quick_slots")
			"wh_cons_unknown": p.warehouse_consumables = {"core:consumable/nope": 1}
			"wh_cons_loot_id": p.warehouse_consumables = {String(SHIELD): 1}
			"bp_cons_material_id": p.backpack_consumables = {"core:material/iron": 1}
			"wh_cons_zero": p.warehouse_consumables = {small_str: 0}
			"wh_cons_neg": p.warehouse_consumables = {small_str: -1}
			"wh_cons_float": p.warehouse_consumables = {small_str: 1.5}
			"bp_cons_str_num": p.backpack_consumables = {small_str: "2"}
			"wh_cons_over_max": p.warehouse_consumables = {small_str: Profile.MAX_COUNT + 1}
			"wh_cons_not_dict": p.warehouse_consumables = [1]
			"bp_cons_not_dict": p.backpack_consumables = "bad"
			"slots_not_array": p.quick_slots = "x"
			"slots_len_3": p.quick_slots = ["", "", ""]
			"slots_len_5": p.quick_slots = ["", "", "", "", ""]
			"slots_num_elem": p.quick_slots = [0, "", "", ""]
			"slots_unknown_id": p.quick_slots = ["core:consumable/nope", "", "", ""]
			"slots_loot_id": p.quick_slots = [String(SHIELD), "", "", ""]
			"over_capacity_9":
				p.backpack_consumables = {small_str: 8}
				p.quick_slots = [small_str, "", "", ""]
			"over_capacity_12":
				p.backpack_consumables = {small_str: 8}
				p.quick_slots = [small_str, small_str, small_str, small_str]
		var text := JSON.stringify(env)
		_write(text)
		_check(not _storage.load_slot(_slot), "拒绝非法 v3/混合版本存档 " + kind)
		_check(FileAccess.get_file_as_string(_path) == text and _player._module.current == current_ref, "拒绝后保留原文件与当前内存 " + kind)

	# 边界恰好 8（含槽内 3 件）合法可加载。
	var exact_env: Dictionary = JSON.parse_string(valid_text)
	var exact_p: Dictionary = exact_env.modules_data.player_profile
	exact_p.backpack_consumables = {small_str: 5}
	exact_p.quick_slots = [String(MEDIUM), String(MEDIUM), String(MEDIUM), ""]
	exact_p.warehouse_consumables = {String(MEDIUM): 12}
	_write(JSON.stringify(exact_env))
	_check(_storage.load_slot(_slot), "含槽恰好 8 件的合法 v3 存档可加载")
	var exact_snap = _player.get_consumable_snapshot()
	_check(
		exact_snap != null and exact_snap.total_carried_count == 8 and exact_snap.get_backpack_total(SMALL) == 5
		and exact_snap.get_warehouse_quantity(MEDIUM) == 12 and exact_snap.slots[2] == MEDIUM,
		"含槽合法 v3 还原数量与槽位一致"
	)

	_write(valid_text)
	_check(_reload() and not _player.was_expedition_active(), "恢复有效 v3 档案供后续 Base 场景测试")

func _erase_v3_fields(p: Dictionary) -> void:
	p.erase("warehouse_consumables")
	p.erase("backpack_consumables")
	p.erase("quick_slots")

const LARGE := &"core:consumable/large_syringe"

var _ui_storage: Storage
var _ui_mgr: Manager
var _ui_slot := ""
var _ui_path := ""
var _ui_base: Node3D
var _ui_native_headless_started := false

# 真实键盘 InputEventKey 路由到 Viewport（与远征端到端测试相同方式）。
func _press_real_key(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.device = 16
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		root.push_input(event, true)

# 真实鼠标事件序列驱动的 Viewport 原生拖放；返回过程中是否进入引擎拖拽状态。
func _native_mouse_drag(from_node: Control, to_pos: Vector2) -> bool:
	var start_pos: Vector2 = from_node.get_global_rect().get_center()
	var press := InputEventMouseButton.new()
	press.device = 16
	press.position = start_pos
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(press, true)
	var started := false
	for target in [start_pos + Vector2(40, 0), start_pos.lerp(to_pos, 0.6), to_pos]:
		var motion := InputEventMouseMotion.new()
		motion.device = 16
		motion.position = target
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.relative = target - start_pos
		root.push_input(motion, true)
		if root.gui_is_dragging():
			started = true
	var release := InputEventMouseButton.new()
	release.device = 16
	release.position = to_pos
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.button_mask = 0
	root.push_input(release, true)
	return started

func _find_consumable_row(container: Node, id: StringName) -> Control:
	if container == null:
		return null
	for child in container.get_children():
		if child.has_meta("consumable_id") and StringName(child.get_meta("consumable_id")) == id:
			return child
	return null

func _count_meta_rows(container: Node) -> int:
	var count := 0
	if container == null:
		return -1
	for child in container.get_children():
		if child.has_meta("consumable_id"):
			count += 1
	return count

func _ui_snapshot():
	return _ui_mgr.get_consumable_snapshot() if _ui_mgr != null else null

func _ui_seed_consumables(wh: Dictionary, bp: Dictionary, slots: Array) -> bool:
	var candidate: Profile = _ui_mgr._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_consumables.clear()
	for key in wh:
		candidate.warehouse_consumables[StringName(key)] = int(wh[key])
	candidate.backpack_consumables.clear()
	for key in bp:
		candidate.backpack_consumables[StringName(key)] = int(bp[key])
	candidate.quick_slots = [&"", &"", &"", &""]
	for i in mini(slots.size(), 4):
		candidate.quick_slots[i] = StringName(slots[i])
	candidate.expedition_was_active = false
	return _ui_mgr._commit(candidate)

func _ui_reload() -> bool:
	_ui_storage.unload_current_save()
	return _ui_mgr.open_profile(CONFIG)

func _ui_block_write() -> void:
	_check(DirAccess.make_dir_absolute(_ui_path + ".tmp") == OK, "消耗品 UI 模拟写盘失败")

func _ui_unblock_write() -> void:
	if DirAccess.dir_exists_absolute(_ui_path + ".tmp"):
		_check(DirAccess.remove_absolute(_ui_path + ".tmp") == OK, "恢复消耗品 UI 临时路径")

func _ui_open_warehouse(area: Area3D) -> void:
	_base = _ui_base
	if _ui_base.get("_modal") != _base_script.Modal.NONE:
		await _ui_close_via_esc()
	await _move_player_to(area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame

func _ui_open_menu() -> void:
	if _ui_base.get("_modal") != _base_script.Modal.NONE:
		await _ui_close_via_esc()
	_press_real_key(KEY_TAB)
	await process_frame
	await process_frame

func _ui_close_via_esc() -> void:
	_press_real_key(KEY_ESCAPE)
	await process_frame
	await process_frame

func _ui_slot_names(menu: Node) -> Array[String]:
	var result: Array[String] = []
	for node_name in ["%Slot1", "%Slot2", "%Slot3", "%Slot4"]:
		result.append(String(menu.get_node(node_name).get_node("%SlotNameLabel").text))
	return result

# 主入口：在真实 Base.tscn 与独立 SaveManager/Manager 上完成全部消耗品 UI 验收。
func _test_base_consumable_ui() -> void:
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_manager = entry._manager
	var saved_base := _base
	_ui_storage = Storage.new()
	root.add_child(_ui_storage)
	_ui_slot = "consumable_ui_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_ui_path = Storage.SAVE_DIR + _ui_slot + ".json"
	var slot_free := true
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_ui_path + suffix):
			slot_free = false
	_check(slot_free, "消耗品 UI 独占槽未被占用")
	var catalog := root.get_node("ContentCatalog")
	var loot_defs := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)
	var material_defs := {}
	for id in catalog.get_material_ids():
		material_defs[id] = catalog.get_material(id)
	var consumable_defs := {}
	for id in catalog.get_consumable_ids():
		consumable_defs[id] = catalog.get_consumable(id)
	_ui_mgr = Manager.new(
		_ui_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		loot_defs, material_defs, CONFIG.initial_warehouse_limit_grams, consumable_defs, _mc_base_recipes()
	)
	_ui_mgr._slot_id = _ui_slot
	var opened_new: bool = _ui_mgr.open_profile(CONFIG)
	_check(opened_new and _ui_snapshot().get_warehouse_quantity(SMALL) == 2, "隔离新档初始获得两支小型血针")

	entry._manager = _ui_mgr
	_base_script = load("res://BaseSystem/Scripts/Base.gd")
	var packed := load("res://BaseSystem/Base.tscn") as PackedScene
	_ui_base = packed.instantiate()
	root.add_child(_ui_base)
	current_scene = _ui_base
	_base = _ui_base
	await process_frame
	await process_frame
	var ui: CanvasLayer = _ui_base.get("base_ui")
	_check(ui.validate_configuration() and ui.get_node("%WarehousePanel").validate_configuration() and ui.get_node("%PlayerMenu").validate_configuration(), "消耗品 UI 场景配置完整")

	await _ui_phase_gift_and_modal(ui)
	await _ui_phase_warehouse_capacity(ui)
	await _ui_phase_menu_journey_and_slots(ui)
	await _ui_phase_drag_invalid_and_rapid(ui)
	await _ui_phase_equipped_deposit_and_failures(ui)
	await _ui_phase_modal_navigation_and_persistence(ui)
	await _ui_phase_null_snapshot_safety(ui)

	if _ui_base != null and _ui_base.get("_modal") != _base_script.Modal.NONE:
		_ui_base._close_modal()
	current_scene = null
	if _ui_base != null:
		_ui_base.queue_free()
		_ui_base = null
	await process_frame
	entry._manager = original_manager
	_base = saved_base
	_check(entry._manager == original_manager, "消耗品 UI 测试后恢复全局 Entry Manager")
	if _ui_storage != null:
		_ui_storage.unload_current_save()
		_ui_storage.delete_save(_ui_slot)
		_ui_storage.free()
		_ui_storage = null
	_ui_unblock_write()
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_ui_path + suffix):
			_check(DirAccess.remove_absolute(_ui_path + suffix) == OK, "清理消耗品 UI 槽文件 " + suffix)
		_check(not FileAccess.file_exists(_ui_path + suffix), "消耗品 UI 槽无残留 " + suffix)

# 验收 1、12、14 与数字键不绑定：新档两支赠品展示、占位与承重隔离。
func _ui_phase_gift_and_modal(ui: CanvasLayer) -> void:
	var panel: Control = ui.get_node("%WarehousePanel")
	var area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")
	var mouse_before := Input.mouse_mode
	await _ui_open_warehouse(area)
	_check(_ui_base.get("_modal") == _base_script.Modal.WAREHOUSE and panel.visible, "真实 F 键打开仓库模态")
	_check(panel.get_node("%ListHeader").text == "完整战利品（只读）" and _count_meta_rows(panel.get_node("%ItemsBox")) == 0 and panel.get_node("%EmptyLabel").visible, "仓库默认战利品分类不混入消耗品")
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	await process_frame
	_check(panel.get_node("%ConsumableSidePanel").visible and panel.get_node("%ListHeader").text.contains("仓库消耗品"), "点击切换到消耗品分类")
	_check(panel.get_node("%ConsumableSummaryLabel").text.contains("0 / 8"), "仓库分类显示背包容量 0/8")
	var row := _find_consumable_row(panel.get_node("%ItemsBox"), SMALL)
	_check(_count_meta_rows(panel.get_node("%ItemsBox")) == 1 and row != null, "仓库显示一行小型血针赠品")
	if row != null:
		_check(row.get_node("Margin/RowLine/Info/NameLabel").text == "小型血针  ×2", "新档赠品名称与数量 2 正确显示")
		_check(row.get_node("Margin/RowLine/Info/DetailLabel").text == "恢复 15 HP   冷却 20 逻辑时间", "赠品显示治疗效果与逻辑时间冷却且无虚假重量")
		var ph = row.get_node_or_null("Margin/RowLine/IconPlaceholder")
		_check(ph != null and ph.text == "[消耗品]" and row.get_node_or_null("Margin/RowLine/IconView") == null, "空图标显示白墨占位标签")
	_check(panel.get_node("%WeightLabel").text == "仓库用量：0 / 10000 g    超重值：0 g", "战利品承重不受消耗品影响")
	_check(String(panel.get_node("%SlotOverviewLabel").text).contains("1 空槽"), "仓库内快捷槽概览显示空槽")
	var before_keys: int = _ui_snapshot().get_warehouse_quantity(SMALL)
	for key in [KEY_1, KEY_2, KEY_3, KEY_4]:
		_press_real_key(key)
	await process_frame
	_press_real_key(KEY_F)
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.WAREHOUSE and _ui_snapshot().get_warehouse_quantity(SMALL) == before_keys and _ui_snapshot().total_carried_count == 0, "模态中 F 与数字 1–4 不使用道具也不改库存")
	await _ui_close_via_esc()
	_check(_ui_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _controls_restored() and Input.mouse_mode == mouse_before, "Esc 关闭仓库恢复移动、视角与鼠标模式")

# 验收 4、5、6、11、12：取消数量不提交、单件与批量取出、8/8 与第 9 件拒绝。
func _ui_phase_warehouse_capacity(ui: CanvasLayer) -> void:
	var panel: Control = ui.get_node("%WarehousePanel")
	var area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")
	_check(_ui_seed_consumables({SMALL: 10, MEDIUM: 5}, {}, ["", "", "", ""]), "准备仓库批量取出样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	panel._take_spinboxes[SMALL].value = 2
	var file_before := FileAccess.get_file_as_string(_ui_path)
	_click(panel.get_node("%TakeClearButton"))
	await process_frame
	_check(FileAccess.get_file_as_string(_ui_path) == file_before and _ui_snapshot().get_warehouse_quantity(SMALL) == 10 and _ui_snapshot().total_carried_count == 0, "清空数量选择不提交写盘")
	panel._take_spinboxes[SMALL].value = 2
	await _ui_close_via_esc()
	_check(_ui_snapshot().total_carried_count == 0, "Esc 放弃未确认的数量选择")

	# 关重开后临时选择归零，走完整取出流程。
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(panel._take_spinboxes.has(SMALL) and panel._take_spinboxes[SMALL].value == 0, "重开仓库无残留临时数量")
	_click(panel._take_spinboxes[SMALL].get_parent().get_node("QuickButton"))
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == 9 and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 1 and String(panel.get_node("%ConsumableFeedback").text).contains("已取出"), "真实点击取 1 按钮取出单件并刷新")
	_check(String(panel.get_node("%ConsumableSummaryLabel").text).contains("1 / 8"), "取出后仓库内容量文本更新为 1/8")

	panel._take_spinboxes[SMALL].value = 2
	panel._take_spinboxes[MEDIUM].value = 1
	_click(panel.get_node("%TakeSelectedButton"))
	await process_frame
	_check(
		_ui_snapshot().get_warehouse_quantity(SMALL) == 7 and _ui_snapshot().get_warehouse_quantity(MEDIUM) == 4
		and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 3 and _ui_snapshot().get_backpack_unequipped_quantity(MEDIUM) == 1
		and _ui_snapshot().total_carried_count == 4,
		"SpinBox 批量选择两种共 3 件一次取出正确"
	)
	panel._take_spinboxes[SMALL].value = 4
	_click(panel.get_node("%TakeSelectedButton"))
	await process_frame
	_check(_ui_snapshot().total_carried_count == 8 and String(panel.get_node("%ConsumableSummaryLabel").text).contains("8 / 8"), "恰好装满 8/8 成功")
	var before_full_state: int = _ui_snapshot().get_backpack_total(SMALL)
	panel._take_spinboxes[SMALL].value = 1
	_click(panel.get_node("%TakeSelectedButton"))
	await process_frame
	_check(String(panel.get_node("%ConsumableFeedback").text).contains("容量不足"), "第 9 件通过真实 UI 提交被拒绝并显示真实容量原因")
	_check(_ui_snapshot().total_carried_count == 8 and _ui_snapshot().get_backpack_total(SMALL) == before_full_state and String(_find_consumable_row(panel.get_node("%ItemsBox"), SMALL).get_node("Margin/RowLine/Info/NameLabel").text) == "小型血针  ×3", "第 9 件失败后权威库存与 UI 行数一致未变")
	_check(_ui_mgr.get_warehouse_snapshot().total_weight_grams == 0 and _ui_mgr.get_warehouse_snapshot().items.is_empty(), "取出消耗品不改变战利品仓库与承重")
	await _ui_close_via_esc()

# 验收 2、3、4、8：完整用户旅程、全部装入槽内后详情、替换/交换/卸下与守恒。
func _ui_phase_menu_journey_and_slots(ui: CanvasLayer) -> void:
	var panel: Control = ui.get_node("%WarehousePanel")
	var menu: Control = ui.get_node("%PlayerMenu")
	var area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")

	# 按需求旅程：仓库取出两支 -> Tab 背包 -> 装到两个不同槽。
	_check(_ui_seed_consumables({SMALL: 8, MEDIUM: 4}, {}, ["", "", "", ""]), "准备完整旅程样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	for i in 2:
		_click(_find_consumable_row(panel.get_node("%ItemsBox"), SMALL).get_node("Margin/RowLine/Controls/QuickButton"))
		await process_frame
	_check(_ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 2, "从仓库取出两支到背包")
	await _ui_close_via_esc()
	_check(_controls_restored(), "离开仓库后恢复探索控制")
	await _ui_open_menu()
	_check(_ui_base.get("_modal") == _base_script.Modal.PLAYER_MENU and menu.visible and menu.get_node("%QuickBarPanel").visible and menu.get_node("%WeaponTab").visible, "真实 Tab 打开基地菜单并显示四槽与共享导航")

	# 用点击替代装备到槽 1（索引 0）与槽 3（索引 2）。
	await _ui_click_equip_unequipped(menu, SMALL, 0)
	await _ui_click_equip_unequipped(menu, SMALL, 2)
	_check(_ui_snapshot().slots == [SMALL, &"", SMALL, &""] and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 0, "两支血针装备到两个不同槽位")
	_check(_ui_slot_names(menu) == ["小型血针", "空槽", "小型血针", "空槽"], "菜单四槽名称即时刷新")

	# 构造只存在于快捷槽、仓库与未装备都没有的血针来验证 slot_views 详情。
	await _ui_close_via_esc()
	_check(_ui_seed_consumables({}, {MEDIUM: 2}, [SMALL, SMALL, "", ""]), "构造全在槽内前置（仓库无中型血针）")
	await _ui_open_menu()
	await _ui_click_equip_unequipped(menu, MEDIUM, 2)
	await _ui_click_equip_unequipped(menu, MEDIUM, 3)
	_check(_ui_snapshot().warehouse_items.is_empty() and _ui_snapshot().backpack_unequipped_items.is_empty(), "仓库与未装备列表均无任何物品展示项")
	_check(_ui_snapshot().slots == [SMALL, SMALL, MEDIUM, MEDIUM] and _ui_snapshot().total_carried_count == 4, "四槽全满且总量 4 不重复计算")
	_check(String(menu.get_node("%Weight").text) == "4 / 8 件" and _count_meta_rows(menu.get_node("%LootList")) == 0 and menu.get_node("%ConsumableEmptyHint").visible, "全装备后容量为 4/8 且列表给出未装备空提示")
	_check(_ui_slot_names(menu) == ["小型血针", "小型血针", "中型血针", "中型血针"], "全装备后四槽仍正确显示名称")
	_click(menu.get_node("%Slot4"))
	await process_frame
	_check(menu.get_node("%ItemName").text == "中型血针" and menu.get_node("%Detail").visible, "仅存在于槽内的中型血针仍可显示详情名称")
	_check(menu.get_node("%Slot4").get_node("%SelectionBox").visible and not menu.get_node("%Slot1").get_node("%SelectionBox").visible, "点击槽 4 后白底高亮同步切到槽 4")
	_check(String(menu.get_node("%FactValues").text).contains("30 HP") and String(menu.get_node("%FactValues").text).contains("40 逻辑时间") and String(menu.get_node("%FactValues").text).contains("2 件"), "槽内血针详情显示正确治疗量、冷却和背包持有数")
	_check(String(menu.get_node("%YieldHeading").text) == "消耗品说明" and menu.get_node("%ConsumableIconPlaceholder").visible, "消耗品详情不显示分解收益且图标空时显示占位")

	# 槽间拖放回调 = 交换，未装备拖到占用槽 = 替换，槽拖回未装备区 = 卸下。
	var rev_before_ops: int = _ui_snapshot().revision
	menu._receive_slot_drop(Vector2.ZERO, menu._make_slot_payload(0), 2)
	await process_frame
	_check(_ui_snapshot().slots == [MEDIUM, SMALL, SMALL, MEDIUM] and _ui_snapshot().revision == rev_before_ops + 1, "槽 0 小型针与槽 2 中型针拖放执行交换")
	_check(_ui_seed_consumables({SMALL: 4, LARGE: 4}, {LARGE: 1}, [SMALL, SMALL, MEDIUM, ""]), "准备替换与交换区分样本")
	await _ui_open_menu()
	menu._receive_slot_drop(Vector2.ZERO, menu._make_slot_payload(1), 2)
	await process_frame
	_check(_ui_snapshot().slots == [SMALL, MEDIUM, SMALL, &""] and _ui_slot_names(menu) == ["小型血针", "中型血针", "小型血针", "空槽"], "不同物品槽间交换结果精确刷新")

	var slot_totals_before: int = _ui_snapshot().get_backpack_total(LARGE)
	var small_total_before: int = _ui_snapshot().get_backpack_total(SMALL)
	menu._receive_slot_drop(Vector2.ZERO, menu._make_unequipped_payload(LARGE), 0)
	await process_frame
	_check(
		_ui_snapshot().slots[0] == LARGE and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 1
		and _ui_snapshot().get_backpack_total(LARGE) == slot_totals_before and _ui_snapshot().get_backpack_total(SMALL) == small_total_before,
		"未装备拖入占用槽执行替换且原槽物品退回未装备池"
	)
	menu._receive_backpack_drop(Vector2.ZERO, menu._make_slot_payload(2))
	await process_frame
	_check(_ui_snapshot().get_slot_view(2) == null and _ui_slot_names(menu)[2] == "空槽" and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 2, "槽位拖回未装备区域执行卸下且不自动补位")

	# 点击替代卸下、替换与交换选取取消/完成。
	_click(menu.get_node("%Slot1"))
	await process_frame
	_click(menu.get_node("%UnequipSlotButton"))
	await process_frame
	_check(_ui_snapshot().get_slot_view(0) == null, "点击按钮卸下槽 1")
	var click_swap_state: Array = _ui_snapshot().slots.duplicate()
	_click(menu.get_node("%Slot3"))
	await process_frame
	_click(menu.get_node("%SwapSlotButton"))
	await process_frame
	_check(menu._swap_source_slot == 2, "点击按钮进入交换选取")
	_click(menu.get_node("%SwapSlotButton"))
	await process_frame
	_check(menu._swap_source_slot == -1 and _ui_snapshot().slots == click_swap_state, "再次点击取消交换且不修改槽位")
	_click(menu.get_node("%SwapSlotButton"))
	await process_frame
	_click(menu.get_node("%Slot3"))
	await process_frame
	_check(menu._swap_source_slot == -1 and _ui_snapshot().slots == click_swap_state, "交换中点回原槽取消且不改库存")

	# 同种 4 支装四槽不重复计数。
	_check(_ui_seed_consumables({SMALL: 6}, {SMALL: 4}, ["", "", "", ""]), "准备同种四槽计数样本")
	await _ui_open_menu()
	for i in 4:
		await _ui_click_equip_unequipped(menu, SMALL, i)
	_check(_ui_snapshot().total_carried_count == 4 and _ui_snapshot().get_backpack_total(SMALL) == 4 and _ui_snapshot().get_equipped_count(SMALL) == 4 and String(menu.get_node("%Weight").text) == "4 / 8 件", "同种四槽装备不会重复计数")
	await _ui_close_via_esc()

# 用真实鼠标点击序列完成一次「选未装备行 -> 选目标槽 -> 装备/替换」。
func _ui_click_equip_unequipped(menu: Node, id: StringName, slot_index: int) -> void:
	var row := _find_consumable_row(menu.get_node("%LootList"), id)
	if row != null:
		_click(row)
		await process_frame
	var slot_names := ["%Slot1", "%Slot2", "%Slot3", "%Slot4"]
	_click(menu.get_node(slot_names[slot_index]))
	await process_frame
	_click(menu.get_node("%EquipSlotButton"))
	await process_frame

# 验收 8、9：四槽同种 8/8、拖放取消/无效落点/旧会话、快速重复点击与原生鼠标拖拽。
func _ui_phase_drag_invalid_and_rapid(ui: CanvasLayer) -> void:
	var panel: Control = ui.get_node("%WarehousePanel")
	var menu: Control = ui.get_node("%PlayerMenu")
	var area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")
	# 四槽装满同种 4 件 + 未装备 4 件 = 8/8。
	_check(_ui_seed_consumables({SMALL: 10}, {}, ["", "", "", ""]), "准备 8/8 混合槽位样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	panel._take_spinboxes[SMALL].value = 8
	_click(panel.get_node("%TakeSelectedButton"))
	await process_frame
	await _ui_close_via_esc()
	await _ui_open_menu()
	for i in 4:
		await _ui_click_equip_unequipped(menu, SMALL, i)
	_check(_ui_snapshot().get_equipped_count(SMALL) == 4 and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 4 and _ui_snapshot().total_carried_count == 8 and String(menu.get_node("%Weight").text) == "8 / 8 件" and menu.get_node("%Full").visible, "四槽同种 4 件加未装备 4 件总计 8/8 满载且不重复计数")
	await _ui_close_via_esc()

	# 无效/伪造/自拖放载荷一律不改库存与磁盘文件。
	_check(_ui_seed_consumables({}, {SMALL: 2, MEDIUM: 1}, [LARGE, &"", &"", &""]), "准备拖放异常样本")
	await _ui_open_menu()
	var state_before := _ui_state_fingerprint()
	var file_before := FileAccess.get_file_as_string(_ui_path)
	var slot_payload: Dictionary = menu._make_slot_payload(0)
	_check(not menu._can_slot_drop(Vector2.ZERO, slot_payload, 0), "槽位拖到自身槽 can_drop 拒绝")
	menu._receive_slot_drop(Vector2.ZERO, slot_payload, 0)
	var forged_session: Dictionary = slot_payload.duplicate()
	forged_session["session"] = int(forged_session["session"]) + 99
	_check(not menu._can_slot_drop(Vector2.ZERO, forged_session, 1), "旧 session 拖放载荷拒绝")
	menu._receive_slot_drop(Vector2.ZERO, forged_session, 1)
	var forged_panel: Dictionary = slot_payload.duplicate()
	forged_panel["panel"] = -12345
	_check(not menu._can_slot_drop(Vector2.ZERO, forged_panel, 1) and not menu._can_backpack_drop(Vector2.ZERO, forged_panel), "跨窗口伪造 panel 载荷拒绝")
	_check(menu._make_slot_payload(1).is_empty() and menu._make_unequipped_payload(&"core:consumable/missing").is_empty(), "空槽与不存在物品不生成拖拽载荷")
	var unequip_row_payload: Dictionary = menu._make_unequipped_payload(SMALL)
	_check(not menu._can_backpack_drop(Vector2.ZERO, unequip_row_payload), "未装备物品拖回未装备区不属于卸下目标")
	menu._receive_backpack_drop(Vector2.ZERO, unequip_row_payload)
	var wrong_kind := slot_payload.duplicate()
	wrong_kind["kind"] = "weapon_deck_card"
	menu._receive_slot_drop(Vector2.ZERO, wrong_kind, 1)
	_check(_ui_state_fingerprint() == state_before and FileAccess.get_file_as_string(_ui_path) == file_before, "全部无效与取消拖放后库存、槽位与文件零变化")

	# 原生 Viewport 鼠标拖拽事件序列：有效落点（若 headless 驱动支持原生拖拽启动）与无效落点取消。
	var row := _find_consumable_row(menu.get_node("%LootList"), SMALL)
	var slot_node: Control = menu.get_node("%Slot2")
	_ui_native_headless_started = _native_mouse_drag(row, slot_node.get_global_rect().get_center())
	await process_frame
	print("[WarehouseTest] headless native drag started=", _ui_native_headless_started)
	if _ui_native_headless_started:
		_check(_ui_snapshot().get_slot_view(1) != null and _ui_snapshot().get_slot_view(1).content_id == SMALL, "headless 原生鼠标拖拽到槽位完成装备")
		# 无效落点取消：从未装备行拖到顶部 Header（非投放目标）。
		var row2 := _find_consumable_row(menu.get_node("%LootList"), MEDIUM)
		if row2 != null:
			var snap_before_invalid := _ui_state_fingerprint()
			_native_mouse_drag(row2, menu.get_node("%WeaponTab").get_global_rect().get_center())
			await process_frame
			_check(_ui_state_fingerprint() == snap_before_invalid and not root.gui_is_dragging(), "原生拖拽落到无效区域取消且不改变库存")
	else:
		# 若未进入引擎拖拽状态，释放已结束且库存不受影响；原生启动由窗口化探针强校验。
		_check(not root.gui_is_dragging() and _ui_state_fingerprint() == state_before, "headless 未启动原生拖拽时完整鼠标序列零副作用")
	await _ui_close_via_esc()

	# 快速重复触发取 1 按钮：库存 2 支时 5 次快速触发仅前 2 次成功。
	_check(_ui_seed_consumables({SMALL: 2}, {}, ["", "", "", ""]), "准备快速重复取件样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	var quick_btn: Control = _find_consumable_row(panel.get_node("%ItemsBox"), SMALL).get_node("Margin/RowLine/Controls/QuickButton")
	for i in 5:
		quick_btn.pressed.emit()
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == 0 and _ui_snapshot().get_backpack_unequipped_quantity(SMALL) == 2 and _ui_snapshot().total_carried_count == 2, "库存 2 支快速连点 5 次取 1 恰好只取出 2 支且无负数或丢失")
	_check(panel.get_node("%EmptyLabel").visible and String(panel.get_node("%ConsumableFeedback").text) != "", "快速重复后 UI 回到权威空仓库状态并保留反馈")
	await _ui_close_via_esc()

func _ui_state_fingerprint() -> Dictionary:
	var s = _ui_snapshot()
	if s == null:
		return {}
	var wh := {}
	for item in s.warehouse_items:
		wh[item.content_id] = item.quantity
	var bp := {}
	for item in s.backpack_unequipped_items:
		bp[item.content_id] = item.quantity
	return {"wh": wh, "bp": bp, "slots": s.slots.duplicate(), "total": s.total_carried_count, "rev": s.revision}

# 验收 7、10：已装备存回约束、过期 revision UI 恢复与写盘失败回滚恢复。
func _ui_phase_equipped_deposit_and_failures(ui: CanvasLayer) -> void:
	var panel: Control = ui.get_node("%WarehousePanel")
	var menu: Control = ui.get_node("%PlayerMenu")
	var area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")

	_check(_ui_seed_consumables({SMALL: 10}, {SMALL: 4}, [SMALL, SMALL, SMALL, SMALL]), "准备四槽装备与未装备存回样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(panel._return_spinboxes[SMALL].max_value == 4, "存回 SpinBox 上限仅为未装备 4 件而非含槽总数 8")
	var bag_row := _find_consumable_row(panel.get_node("%BagItemsBox"), SMALL)
	_check(bag_row != null and String(bag_row.get_node("Margin/RowLine/Info/NoteLabel").text).contains("4 件"), "背包行明确提示槽内已装备数量需先卸下")

	_check(not _ui_mgr.deposit_consumables(_make_transfer_req({SMALL: 5}, _ui_snapshot().revision)).success, "脚本直接尝试存回含装备超额数量被 Entry 拒绝")
	panel._return_spinboxes[SMALL].value = 4
	_click(panel.get_node("%DepositSelectedButton"))
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == 14 and _ui_snapshot().get_equipped_count(SMALL) == 4 and _ui_snapshot().slots == [SMALL, SMALL, SMALL, SMALL], "存回 4 件未装备后槽内四支保持不变且无悬空引用")
	_check(_ui_slot_names_from_overview(panel).contains("小型血针"), "存回后仓库内快捷槽概览仍显示装备")

	# 过期 revision：面板未刷新期间外部改变库存，再走真实 UI 按钮提交。
	_check(_ui_seed_consumables({SMALL: 5, MEDIUM: 3}, {}, ["", "", "", ""]), "准备仓库过期 revision 样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(_ui_mgr.withdraw_consumables(_make_transfer_req({SMALL: 1}, _ui_snapshot().revision)).success, "后台推进一次库存使面板 revision 过期")
	_check(panel._consumable_snapshot.revision != _ui_snapshot().revision, "测试确认面板持有过期快照")
	panel._take_spinboxes[SMALL].value = 1
	_click(panel.get_node("%TakeSelectedButton"))
	await process_frame
	_check(String(panel.get_node("%ConsumableFeedback").text).contains("请求过期"), "过期请求 UI 显示后端真实过期原因")
	_check(panel._consumable_snapshot.revision == _ui_snapshot().revision and String(_find_consumable_row(panel.get_node("%ItemsBox"), SMALL).get_node("Margin/RowLine/Info/NameLabel").text) == "小型血针  ×4", "过期失败后 UI 用返回的最新权威快照恢复显示")

	# 写盘失败：仓库取出与菜单装备在 .tmp 阻塞下回滚，解除后 UI 重试成功。
	_check(_ui_seed_consumables({SMALL: 4}, {MEDIUM: 1}, ["", "", "", ""]), "准备写盘失败样本")
	await _ui_open_warehouse(area)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	var wh_before_fail := _ui_snapshot().get_warehouse_quantity(SMALL)
	var file_before_fail := FileAccess.get_file_as_string(_ui_path)
	_ui_block_write()
	_click(_find_consumable_row(panel.get_node("%ItemsBox"), SMALL).get_node("Margin/RowLine/Controls/QuickButton"))
	await process_frame
	_check(String(panel.get_node("%ConsumableFeedback").text).contains("保存失败"), "仓库取 1 写盘失败显示明确原因")
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == wh_before_fail and FileAccess.get_file_as_string(_ui_path) == file_before_fail, "仓库写盘失败后库存与磁盘文件完全未变")
	_ui_unblock_write()
	_click(_find_consumable_row(panel.get_node("%ItemsBox"), SMALL).get_node("Margin/RowLine/Controls/QuickButton"))
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == wh_before_fail - 1, "解除写盘故障后仓库 UI 原地重试成功")
	await _ui_close_via_esc()

	await _ui_open_menu()
	# 确保有可装备源与目标槽（选槽 2 空槽，选 MEDIUM 未装备）。
	_click(menu.get_node("%Slot2"))
	await process_frame
	if menu.get_node("%EquipSlotButton").disabled:
		var row := _find_consumable_row(menu.get_node("%LootList"), SMALL)
		if row != null:
			_click(row)
			await process_frame
	_click(menu.get_node("%Slot2"))
	await process_frame
	var slots_before_fail: Array = _ui_snapshot().slots.duplicate()
	file_before_fail = FileAccess.get_file_as_string(_ui_path)
	_ui_block_write()
	_click(menu.get_node("%EquipSlotButton"))
	await process_frame
	_check(String(menu.get_node("%ConsumableFeedback").text).contains("保存失败"), "菜单装备写盘失败显示真实原因")
	_check(_ui_snapshot().slots == slots_before_fail and FileAccess.get_file_as_string(_ui_path) == file_before_fail, "菜单写盘失败后槽位与文件恢复不变")
	_ui_unblock_write()
	_click(menu.get_node("%EquipSlotButton"))
	await process_frame
	_check(_ui_snapshot().get_slot_view(1) != null, "解除写盘故障后菜单装备重试成功")

	# 菜单过期 revision：后台推进 revision 后，按菜单持有的旧快照点击一个仍非空的槽并卸下。
	var bump_res = _ui_mgr.swap_quick_slots(_make_swap_req(1, 2, _ui_snapshot().revision)) if _ui_snapshot().get_slot_view(2) == null else _ui_mgr.swap_quick_slots(_make_swap_req(0, 1, _ui_snapshot().revision))
	_check(bump_res.success, "后台推进菜单测试 revision")
	var stale_slot := -1
	for i in 4:
		if menu._consumable_snapshot.get_slot_view(i) != null:
			stale_slot = i
			break
	_check(stale_slot >= 0, "菜单旧快照存在非空槽可触发过期卸下")
	if stale_slot >= 0:
		_click(menu.get_node(["%Slot1", "%Slot2", "%Slot3", "%Slot4"][stale_slot]))
		await process_frame
		_click(menu.get_node("%UnequipSlotButton"))
		await process_frame
		_check(String(menu.get_node("%ConsumableFeedback").text).contains("请求过期") and menu._consumable_snapshot.revision == _ui_snapshot().revision, "菜单过期请求失败显示原因并同步最新快照 revision")
	await _ui_close_via_esc()

func _make_transfer_req(map: Dictionary, rev: int):
	return load("res://PlayerLoadoutSystem/consumable_contracts.gd").ConsumableTransferRequest.new(map, rev)

func _make_swap_req(a: int, b: int, rev: int):
	return load("res://PlayerLoadoutSystem/consumable_contracts.gd").ConsumableSwapRequest.new(a, b, rev)

func _ui_slot_names_from_overview(panel: Control) -> String:
	return String(panel.get_node("%SlotOverviewLabel").text)

# 验收 11、12、13、14：重载一致、模态互斥、武器页与旧交互兼容、关闭按钮与鼠标恢复。
func _ui_phase_modal_navigation_and_persistence(ui: CanvasLayer) -> void:
	var menu: Control = ui.get_node("%PlayerMenu")
	var panel: Control = ui.get_node("%WarehousePanel")
	var mouse_before := Input.mouse_mode
	await _ui_open_menu()
	_click(menu.get_node("%WeaponTab"))
	await process_frame
	await process_frame
	_check(menu.get_node("%WeaponView").visible and not menu.get_node("%BackpackPage").visible and not menu.get_node("%QuickBarPanel").visible, "基地菜单切到武器页保留共享牌组视图并收起四槽栏")
	_click(menu.get_node("%WeaponTab"))
	_press_real_key(KEY_F)
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.PLAYER_MENU, "菜单模态中 F 不触发设施且模态互斥保持")
	_click(menu.get_node("%BackpackTab"))
	await process_frame
	_check(menu.get_node("%BackpackPage").visible and menu.get_node("%QuickBarPanel").visible, "切回背包页恢复消耗品与四槽显示")
	_click(menu.get_node("%CloseButton"))
	await process_frame
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.NONE and not menu.visible and _controls_restored() and Input.mouse_mode == mouse_before, "点击关闭按钮恢复移动、视角与鼠标")

	# 同一 PlayerMenu 实例切回旧式 open_menu 调用时无消耗品残留（兼容远征调用方式）。
	var cards: Array[CardInstance] = []
	menu.open_menu(cards, {})
	_check(not menu.get_node("%QuickBarPanel").visible and not menu.get_node("%ConsumableIconPlaceholder").visible and not menu.get_node("%ConsumableEmptyHint").visible and menu.get_node("%ListHeader").get_node("WeightHeading").text == "总重量" and menu.get_node("%FactLabels").text == "数量\n单件重量\n总重量", "旧式 open_menu 兼容路径隐藏全部消耗品控件并恢复原文本")
	menu.close_menu()

	# 重载存档后 UI 数量与槽位一致且不补赠品。
	var persisted_slots: Array = _ui_snapshot().slots.duplicate()
	var persisted_total: int = _ui_snapshot().total_carried_count
	_check(_ui_reload(), "隔离档 unload 后重新 open_profile 重载成功")
	await _ui_open_menu()
	_check(_ui_slot_names(menu).size() == 4 and _ui_snapshot().slots == persisted_slots and _ui_snapshot().total_carried_count == persisted_total, "重载后菜单槽位与携带总量与持久化一致")
	await _ui_close_via_esc()

	# 仓库战利品与分解台旧界面不受分类添加影响（在本 UI 测试独占档上复核）。
	var seeded: Profile = _ui_mgr._module.current.clone()
	seeded.warehouse_loot.clear()
	seeded.warehouse_loot[SHIELD] = 2
	_check(_ui_mgr._commit(seeded), "写入两件战利品验证旧面板")
	var warehouse_area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")
	await _ui_open_warehouse(warehouse_area)
	_check(panel.get_node("%ItemsBox").get_child_count() == 1 and panel.get_node("%WeightLabel").text.contains("2400"), "仓库战利品行数与承重显示不受消耗品影响")
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	_click(panel.get_node("%LootCategoryButton"))
	await process_frame
	_check(panel.get_node("%ItemsBox").get_child_count() == 1 and panel.get_node("%ListHeader").text == "完整战利品（只读）", "消耗品分类切回战利品分类完整恢复")
	await _ui_close_via_esc()

	var dismantle_area: Area3D = _ui_base.get_node("Facility/DismantleStation/InteractionArea")
	_base = _ui_base
	await _move_player_to(dismantle_area)
	_press_real_key(KEY_F)
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.DISMANTLE and panel.get_node("%PreviewPanel").visible and not panel.get_node("%CategoryBar").visible and not panel.get_node("%ConsumableSidePanel").visible, "分解台不显示仓库分类与消耗品面板")
	await _ui_close_via_esc()

	var editor_area: Area3D = _ui_base.get_node("Facility/testcardeditor/InteractionArea")
	await _move_player_to(editor_area)
	_press_real_key(KEY_F)
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.DECK_EDITOR, "牌组编辑设施模态不受影响")
	await _ui_close_via_esc()
	_check(_controls_restored(), "牌组编辑关闭后恢复探索控制")

# 空快照与初始化失败安全降级：不崩溃、不伪造数量、控件禁用且可正常关闭。
func _ui_phase_null_snapshot_safety(ui: CanvasLayer) -> void:
	var panel: Control = ui.get_node("%WarehousePanel")
	var menu: Control = ui.get_node("%PlayerMenu")
	var warehouse_area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")
	await _ui_open_warehouse(warehouse_area)
	panel.open_panel(_ui_mgr.get_warehouse_snapshot(), load("res://BaseSystem/UI/Scripts/WarehousePanel.gd").Mode.VIEW, null)
	_click(panel.get_node("%ConsumableCategoryButton"))
	await process_frame
	_check(panel.get_node("%EmptyLabel").text.contains("不可用") and panel.get_node("%TakeSelectedButton").disabled and panel.get_node("%DepositSelectedButton").disabled and panel.get_node("%SlotOverviewLabel").text.contains("不可用"), "仓库收到空消耗品快照时显示不可用并禁用提交按钮")
	await _ui_close_via_esc()
	_check(_controls_restored(), "空消耗品快照仓库可正常 Esc 关闭恢复控制")

	await _ui_open_menu()
	var cards: Array[CardInstance] = []
	menu.open_base_menu(cards, null)
	await process_frame
	_check(menu.get_node("%Slot1").get_node("%SlotNameLabel").text == "不可用" and menu.get_node("%EquipSlotButton").disabled and menu.get_node("%UnequipSlotButton").disabled and menu.get_node("%SwapSlotButton").disabled, "菜单空快照时四槽标记不可用且全部操作按钮禁用")
	menu.open_base_menu(cards, null)
	_click(menu.get_node("%WeaponTab"))
	await process_frame
	_check(menu.get_node("%WeaponView").visible, "空快照菜单武器页仍可正常查看")
	await _ui_close_via_esc()
	_check(_ui_base.get("_modal") == _base_script.Modal.NONE and _controls_restored(), "空快照菜单 Esc 关闭恢复控制")

# 05C 基地医疗台场景、模态、UI 反馈、无效快照与取出装备验收（20–23 及第 6 节）。
func _mc_base_recipes() -> Dictionary:
	var out := {}
	var catalog := root.get_node("ContentCatalog")
	for id in catalog.get_base_recipe_ids():
		out[id] = catalog.get_base_recipe(id)
	return out

func _mc_seed(materials_map: Dictionary, wh_c: Dictionary = {}, bp_c: Dictionary = {}, slots: Array = [&"", &"", &"", &""], loot_map: Dictionary = {}, soul_value: int = 0) -> bool:
	var candidate: Profile = _ui_mgr._module.current.clone()
	if candidate == null:
		return false
	candidate.materials.clear()
	for key in materials_map:
		candidate.materials[StringName(key)] = int(materials_map[key])
	candidate.warehouse_consumables.clear()
	for key in wh_c:
		candidate.warehouse_consumables[StringName(key)] = int(wh_c[key])
	candidate.backpack_consumables.clear()
	for key in bp_c:
		candidate.backpack_consumables[StringName(key)] = int(bp_c[key])
	candidate.quick_slots = [&"", &"", &"", &""]
	for i in mini(slots.size(), 4):
		candidate.quick_slots[i] = StringName(slots[i])
	candidate.warehouse_loot.clear()
	for key in loot_map:
		candidate.warehouse_loot[StringName(key)] = int(loot_map[key])
	candidate.soul = soul_value
	candidate.expedition_was_active = false
	return _ui_mgr._commit(candidate)

func _mc_row(panel: Control, id: StringName) -> Button:
	return _find_consumable_row(panel.get_node("%RecipeList"), id) as Button

func _mc_mat_row(panel: Control, mat_id: StringName) -> Control:
	for child in panel.get_node("%MaterialsBox").get_children():
		if child.has_meta("material_id") and StringName(child.get_meta("material_id")) == mat_id:
			return child as Control
	return null

func _mc_set_line_text(panel: Control, digits: Array) -> void:
	var spin: SpinBox = panel.get_node("%QuantitySpin")
	var edit: LineEdit = spin.get_line_edit()
	_click(edit)
	await process_frame
	edit.grab_focus()
	edit.edit()
	edit.select_all()
	for ch in digits:
		var code: int = int(ch)
		var key := InputEventKey.new()
		key.device = 16
		key.keycode = code
		key.physical_keycode = code
		key.unicode = code
		key.pressed = true
		root.push_input(key, true)
		var release := InputEventKey.new()
		release.device = 16
		release.keycode = code
		release.physical_keycode = code
		release.pressed = false
		root.push_input(release, true)
	await process_frame

func _test_medical_station_ui() -> void:
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_entry_mgr = entry._manager
	var saved_base: Node3D = _base
	var saved_ui_base: Node3D = _ui_base
	var saved_ui_mgr = _ui_mgr
	var saved_ui_storage = _ui_storage
	var saved_ui_slot := _ui_slot
	var saved_ui_path := _ui_path

	_ui_storage = Storage.new()
	root.add_child(_ui_storage)
	_ui_slot = "medical_ui_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_ui_path = Storage.SAVE_DIR + _ui_slot + ".json"
	var path_free := true
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_ui_path + suffix) or DirAccess.dir_exists_absolute(_ui_path + suffix):
			path_free = false
	_check(path_free, "医疗台 UI 独占测试槽未被占用")
	_ui_mgr = Manager.new(
		_ui_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		_loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, _consumable_defs, _mc_base_recipes()
	)
	_ui_mgr._slot_id = _ui_slot
	var opened := _ui_mgr.open_profile(CONFIG)
	_check(opened, "医疗台 UI 隔离档创建成功")
	entry._manager = _ui_mgr
	_base_script = load("res://BaseSystem/Scripts/Base.gd")
	var packed := load("res://BaseSystem/Base.tscn") as PackedScene
	_ui_base = packed.instantiate()
	_base = _ui_base
	_med_base = _ui_base
	root.add_child(_ui_base)
	current_scene = _ui_base
	await process_frame
	await process_frame

	if opened:
		_check(_mc_seed({CLOTH: 10, IRON: 3, LEATHER: 3, STEEL: 0, WOOD: 10}, {}, {}, [&"", &"", &"", &""], {BOWL: 1}, 8), "准备医疗台初始材料与魂样本")
		var ui: CanvasLayer = _ui_base.get("base_ui")
		var panel: Control = ui.get_node("%MedicalStationPanel")
		_check(ui.validate_configuration() and panel.validate_configuration(), "BaseUI 与医疗台面板配置校验通过")
		_check(String(ui.get_node("%MedicalStationPanel").name) == "MedicalStationPanel", "医疗台面板挂载路径正确")

		# 场景位置、交互半径、最近目标与出生点无提示。
		var med_area: Area3D = _ui_base.get_node("Facility/MedicalStation/InteractionArea")
		var med_shape: CollisionShape3D = med_area.get_node("CollisionShape3D") as CollisionShape3D
		_check(med_area != null and med_shape != null and med_shape.shape is SphereShape3D and is_equal_approx((med_shape.shape as SphereShape3D).radius, 2.5), "医疗台 Area3D 与半径 2.5 交互球存在")
		_check(_ui_base.get("medical_station_area") == med_area and _ui_base.get_node_or_null("Facility/MedicalStation/Visual") != null, "Base 导出 medical_station_area 与占位模型绑定")
		await _move_player_to(med_area)
		_check(med_area.overlaps_body(_ui_base.get("player_visual").player), "玩家在医疗台交互范围内")
		var other_overlap := false
		for other_name in ["testentrance", "testcardeditor", "Warehouse", "DismantleStation"]:
			var other_area: Area3D = _ui_base.get_node("Facility/" + other_name + "/InteractionArea")
			if other_area.overlaps_body(_ui_base.get("player_visual").player):
				other_overlap = true
		_check(not other_overlap and _ui_base.get("_selected_area") == med_area, "医疗台范围内无其他设施区域重叠且最近目标唯一")
		_check(ui.get_node("Prompt").visible and String(ui.get_node("Prompt/Action").text).contains("使用医疗台") and String(ui.get_node("Prompt/Action").text).contains("[F]"), "接近医疗台显示白墨 F 提示")

		var mouse_before := Input.mouse_mode
		# 验收 21、22：真实 F 打开、模态锁定、互斥、Esc 恢复。
		_press_real_key(KEY_F)
		await process_frame
		await process_frame
		_check(_ui_base.get("_modal") == _base_script.Modal.MEDICAL_STATION and panel.visible and not ui.get_node("Prompt").visible, "真实 F 打开医疗台并隐藏 F 提示")
		var visual = _ui_base.get("player_visual")
		_check(visual.current_mode == "modal" and not visual.player.is_active and not visual.head.is_active and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "打开医疗台锁定移动/视角并释放鼠标")
		_check(not ui.get_node("%WarehousePanel").visible and not ui.get_node("%PlayerMenu").visible and not ui.get_node("%WeaponRackPanel").visible, "打开医疗台时其他面板全部隐藏")
		_check(int(panel.get("_quantity")) == 1 and panel.get("_selected_id") == SMALL, "医疗台默认选中第一项且数量为 1")

		_press_real_key(KEY_TAB)
		await process_frame
		_press_real_key(KEY_F)
		await process_frame
		_ui_base._open_player_menu()
		_ui_base._open_facility(_ui_base.get("warehouse_area"))
		_ui_base._open_facility(_ui_base.get("dismantle_area"))
		_ui_base._open_facility(_ui_base.get("entrance_area"))
		_ui_base._open_facility(_ui_base.get("editor_area"))
		_check(_ui_base.get("_modal") == _base_script.Modal.MEDICAL_STATION and not ui.get_node("%PlayerMenu").visible and not ui.get_node("%WarehousePanel").visible, "医疗台模态中 Tab/F/其他设施打开请求全部互斥")

		await _ui_close_via_esc()
		_check(_ui_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _controls_restored(), "Esc 关闭医疗台恢复探索控制")
		_check(visual.head.is_active and Input.mouse_mode == mouse_before and ui.get_node("Prompt").visible, "Esc 关闭后视角激活、鼠标模式恢复且提示重新显示")

		# 验收 21 反向：先开其他五种模态时，医疗台均不能叠开。
		await _move_player_to(_ui_base.get("warehouse_area"))
		_press(_ui_base, "interact")
		_check(_ui_base.get("_modal") == _base_script.Modal.WAREHOUSE and not panel.visible, "仓库模态打开时医疗台不显示")
		_ui_base._open_facility(med_area)
		_check(_ui_base.get("_modal") == _base_script.Modal.WAREHOUSE and not panel.visible, "仓库模态中请求打开医疗台被拒绝")
		_press(_ui_base, "ui_cancel")
		await process_frame

		await _move_player_to(_ui_base.get("dismantle_area"))
		_press(_ui_base, "interact")
		_check(_ui_base.get("_modal") == _base_script.Modal.DISMANTLE and not panel.visible, "分解台模态打开时医疗台不显示")
		_ui_base._open_facility(med_area)
		_check(_ui_base.get("_modal") == _base_script.Modal.DISMANTLE and not panel.visible, "分解台模态中请求打开医疗台被拒绝")
		_press(_ui_base, "ui_cancel")
		await process_frame

		await _move_player_to(_ui_base.get("entrance_area"))
		_press(_ui_base, "interact")
		_check(_ui_base.get("_modal") == _base_script.Modal.EXPEDITION and not panel.visible, "远征确认打开时医疗台不显示")
		_ui_base._open_facility(med_area)
		_check(_ui_base.get("_modal") == _base_script.Modal.EXPEDITION and not panel.visible, "远征确认中请求打开医疗台被拒绝")
		_press(_ui_base, "ui_cancel")
		await process_frame

		await _move_player_to(_ui_base.get("editor_area"))
		_press(_ui_base, "interact")
		_check(_ui_base.get("_modal") == _base_script.Modal.DECK_EDITOR and not panel.visible, "牌组编辑打开时医疗台不显示")
		_ui_base._open_facility(med_area)
		_check(_ui_base.get("_modal") == _base_script.Modal.DECK_EDITOR and not panel.visible, "牌组编辑中请求打开医疗台被拒绝")
		_press(_ui_base, "ui_cancel")
		await process_frame

		await _ui_open_menu()
		_check(_ui_base.get("_modal") == _base_script.Modal.PLAYER_MENU and not panel.visible, "Tab 背包打开时医疗台不显示")
		_ui_base._open_facility(med_area)
		_check(_ui_base.get("_modal") == _base_script.Modal.PLAYER_MENU and not panel.visible, "Tab 背包中请求打开医疗台被拒绝")
		await _ui_close_via_esc()
		_check(_controls_restored(), "Tab 背包 Esc 关闭恢复控制")

		# 未确认数量关闭不提交、不保存；重开恢复默认 1 且不重复发放。
		await _move_player_to(med_area)
		_press_real_key(KEY_F)
		await process_frame
		var stock_before_close := _ui_snapshot().get_warehouse_quantity(SMALL)
		var mats_before_close := _mc_mat_map()
		var file_before_close := FileAccess.get_file_as_string(_ui_path)
		_click(panel.get_node("%PlusButton"))
		_click(panel.get_node("%PlusButton"))
		_check(int(panel.get("_quantity")) == 3, "加减按钮增加本地选择到 3")
		_click(panel.get_node("%CloseButton"))
		await process_frame
		_check(_ui_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _controls_restored() and Input.mouse_mode == mouse_before, "关闭按钮点击关闭并恢复鼠标与玩家控制")
		_check(_ui_snapshot().get_warehouse_quantity(SMALL) == stock_before_close and _mc_mat_map() == mats_before_close and FileAccess.get_file_as_string(_ui_path) == file_before_close, "带未确认数量关闭不扣材料、不产成品、不写盘")
		for i in 3:
			_press_real_key(KEY_F)
			await process_frame
			_check(int(panel.get("_quantity")) == 1 and panel.visible and panel.get("_selected_id") == SMALL, "重复打开默认数量 1 且不重复发放")
			await _ui_close_via_esc()
		_check(_ui_snapshot().get_warehouse_quantity(SMALL) == stock_before_close, "多次开关后仓库血针数保持不变")

		# 列表与详情字段、白墨选中、材料不足与最大数量、同步加减预览。
		await _med_ui_craft_interactions(ui, panel, med_area)
		# 无效快照、不可用状态、静态依赖边界与 Entry null Manager 安全。
		await _med_ui_invalid_snapshot_and_safety(ui, panel, med_area)
		# 制作结果经现有仓库取出并经现有 Tab 背包装备。
		await _med_ui_withdraw_and_equip(panel, med_area, mouse_before)
		_check(_med_phase_done == ["interactions", "invalid", "withdraw_equip"], "医疗台三个 UI 子阶段全部完整执行未被脚本错误中断")
	_check(opened and _med_phase_done.size() == 3, "医疗台 UI 主流程与子阶段全部完整跑完")

	# 还原所有全局引用与场景，再清理隔离槽全部文件。
	if _ui_base != null and _ui_base.get("_modal") != _base_script.Modal.NONE:
		_ui_base._close_modal()
	current_scene = null
	if is_instance_valid(_ui_base):
		_ui_base.queue_free()
		_ui_base = null
	await process_frame
	entry._manager = original_entry_mgr
	_check(entry._manager == original_entry_mgr and original_entry_mgr != null, "医疗台 UI 测试恢复全局 Entry 原 Manager")
	if _ui_storage != null:
		_ui_storage.unload_current_save()
		_ui_storage.delete_save(_ui_slot)
	_ui_unblock_write()
	_ui_storage.free()
	for suffix in ["", ".tmp", ".bak"]:
		var target: String = _ui_path + String(suffix)
		if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
			DirAccess.remove_absolute(target)
		_check(not FileAccess.file_exists(target) and not DirAccess.dir_exists_absolute(target), "医疗台 UI 测试槽无残留 " + suffix)
	_ui_base = saved_ui_base
	_ui_mgr = saved_ui_mgr
	_ui_storage = saved_ui_storage
	_ui_slot = saved_ui_slot
	_ui_path = saved_ui_path
	_base = saved_base
	_med_base = null

var _med_base: Node3D
var _med_phase_done: Array[String] = []
var _rack_ui_completed: bool = false

func _mc_mat_map() -> Dictionary:
	var out := {}
	for m in _ui_mgr.get_warehouse_snapshot().materials:
		out[m.content_id] = m.balance
	return out

func _med_ui_craft_interactions(ui: CanvasLayer, panel: Control, med_area: Area3D) -> void:
	# 左侧列表顺序、占位、字段与不足标识。
	await _move_player_to(med_area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	var list_box: VBoxContainer = panel.get_node("%RecipeList")
	_check(list_box.get_child_count() == 4, "左侧血针列表固定 4 项")
	var ids: Array[StringName] = [SMALL, MEDIUM, &"core:consumable/large_syringe", &"core:consumable/special_syringe"]
	var order_ok := list_box.get_child_count() == 4
	for i in mini(4, list_box.get_child_count()):
		if StringName(list_box.get_child(i).get_meta("consumable_id")) != ids[i]:
			order_ok = false
	_check(order_ok, "左列表行顺序为小、中、大、特")
	var small_row := _mc_row(panel, SMALL)
	var large_id := &"core:consumable/large_syringe"
	var special_id := &"core:consumable/special_syringe"
	var large_row := _mc_row(panel, large_id)
	var special_row := _mc_row(panel, special_id)
	_check(small_row != null and String(small_row.get_node("Margin/Content/IconPlaceholder").text) == "[消耗品]" and String(small_row.get_node("Margin/Content/IconPlaceholder").text) != "", "无图标行显示统一占位文本")
	_check(small_row.get_node("Margin/Content/Info/NameLabel").text == "小型血针" and small_row.get_node("Margin/Content/Info/HealLabel").text.contains("15"), "左行显示名称与恢复 HP")
	_check(String(small_row.get_node("Margin/Content/Stats/StockLabel").text).contains("仓库") and String(small_row.get_node("Margin/Content/Stats/MaxLabel").text) == "最多 3", "左行显示仓库数量与最大可制 3")
	_check(String(special_row.get_node("Margin/Content/Stats/MaxLabel").text).contains("材料不足") and String(special_row.get_node("Margin/Content/Stats/MaxLabel").text).contains("0"), "材料不足项左行明确显示材料不足与 0")
	_check(small_row.button_pressed and small_row.get_node("SelectionInk").visible and not large_row.get_node("SelectionInk").visible, "默认首行白墨反显且其他行不反显")

	# 真实鼠标点击第三行大型血针：选中反显切换、数量重置 1、右侧详情与材料表刷新。
	_click(large_row)
	await process_frame
	_check(panel.get("_selected_id") == large_id and large_row.button_pressed and large_row.get_node("SelectionInk").visible and not small_row.get_node("SelectionInk").visible, "点击切换配方后白墨选中转移到大型血针")
	_check(panel.get_node("%DetailNameLabel").text == "大型血针" and panel.get_node("%EffectLabel").text.contains("50") and panel.get_node("%EffectLabel").text.contains("60"), "右侧显示名称、恢复 50 HP 与冷却 60")
	_check(String(panel.get_node("%UsageLabel").text).contains("50") and String(panel.get_node("%CooldownNoteLabel").text).contains("共享") and String(panel.get_node("%CooldownNoteLabel").text).contains("healing"), "右侧显示用途说明与共享治疗冷却组说明")
	_check(String(panel.get_node("%WarehouseStockLabel").text).contains("0") and String(panel.get_node("%WarehouseHintLabel").text).contains("存入基地仓库") and String(panel.get_node("%WarehouseHintLabel").text).contains("不进入背包"), "右侧显示仓库库存与制作入仓库提示")
	_check(not panel.get_node("%CraftButton").disabled, "材料足够且数量为 1 时制作按钮可用")

	var leather_row := _mc_mat_row(panel, LEATHER)
	_check(panel.get_node("%MaterialsBox").get_child_count() == 3 and leather_row != null, "大型血针材料表显示布料/铁/皮革三行")
	if leather_row != null:
		_check(leather_row.get_node("UnitQty").text == "2" and leather_row.get_node("OwnedQty").text == "3" and leather_row.get_node("TotalQty").text == "2" and leather_row.get_node("MissingQty").text == "0", "单份/拥有/本次需求/缺少列数值正确")

	# 加减立即刷新总需求与缺少量（不等待帧即断言同步预览）。
	_click(panel.get_node("%PlusButton"))
	var leather_after_plus := _mc_mat_row(panel, LEATHER)
	_check(int(panel.get("_quantity")) == 2 and leather_after_plus.get_node("TotalQty").text == "4" and leather_after_plus.get_node("MissingQty").text == "1" and panel.get_node("%CraftButton").disabled, "点击加号同帧刷新总需求为 4、缺少 1 并禁用提交")
	_check(String(panel.get_node("%FeedbackLabel").text).contains("缺少"), "材料不足反馈文本明确包含缺少说明")
	_click(panel.get_node("%MinusButton"))
	_check(int(panel.get("_quantity")) == 1 and _mc_mat_row(panel, LEATHER).get_node("TotalQty").text == "2" and not panel.get_node("%CraftButton").disabled, "点击减号同帧恢复总需求与可提交状态")

	# 材料不足配方查看、Max 禁用与强制 pressed 不提交。
	_click(special_row)
	await process_frame
	_check(String(panel.get_node("%DetailNameLabel").text).contains("特制") and panel.get_node("%CraftButton").disabled and panel.get_node("%MaxButton").disabled, "特制血针材料不足时禁用制作与最大按钮且仍可查看详情")
	_check(String(panel.get_node("%FeedbackLabel").text).contains("精钢"), "特制血针缺少提示包含具体材料名精钢")
	var stock_special_before := _ui_snapshot().get_warehouse_quantity(special_id)
	panel.get_node("%CraftButton").pressed.emit()
	_check(_ui_snapshot().get_warehouse_quantity(special_id) == stock_special_before, "材料不足时即使直接触发 pressed 信号也不产生物品")

	# 最大按钮：小型血针布 10 铁 3 -> 最大 3。
	_click(small_row)
	await process_frame
	_click(panel.get_node("%MaxButton"))
	_check(int(panel.get("_quantity")) == 3 and _mc_mat_row(panel, CLOTH).get_node("TotalQty").text == "6" and _mc_mat_row(panel, IRON).get_node("TotalQty").text == "3" and not panel.get_node("%CraftButton").disabled, "最大按钮选择 max_craftable=3 并显示总需求布 6 铁 3")
	_check(String(panel.get_node("%ProduceLabel").text).contains("3"), "本次计划产出显示 3 支")

	# 真实键盘输入多位数不按回车：先输入 1 再输入 2 形成 12（超材料禁用），改输 2 后点击制作。
	await _mc_set_line_text(panel, [KEY_1, KEY_2])
	_check(panel.get_node("%QuantitySpin").get_line_edit().text == "12" and int(panel.get("_quantity")) == 12 and panel.get_node("%CraftButton").disabled, "连续键入 1、2 未回车即按 12 计算并因材料不足禁用")
	_check(_mc_mat_row(panel, IRON).get_node("TotalQty").text == "12", "键入 12 后铁总需求立即显示 12")
	var edit: LineEdit = panel.get_node("%QuantitySpin").get_line_edit()
	_click(edit)
	edit.grab_focus()
	edit.edit()
	edit.select_all()
	await process_frame
	await _mc_set_line_text(panel, [KEY_2])
	_check(edit.text == "2" and int(panel.get("_quantity")) == 2 and not panel.get_node("%CraftButton").disabled, "重新键入 2 后总需求为 2 支且按钮恢复可用")
	_click(panel.get_node("%CraftButton"))
	await process_frame
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == 2, "鼠标点击制作按钮按未回车输入的 2 支入库")
	_check(int(_mc_mat_map().get(CLOTH, -1)) == 6 and int(_mc_mat_map().get(IRON, -1)) == 1, "制作 2 支小型血针精确扣布 4 铁 2（余布 6 铁 1）")
	_check(String(panel.get_node("%FeedbackLabel").text).contains("制作成功") and String(panel.get_node("%FeedbackLabel").text).contains("已存入基地仓库") and String(panel.get_node("%FeedbackLabel").text).contains("×2"), "制作成功反馈说明成品已存入仓库")
	_check(panel.get("_selected_id") == SMALL and int(panel.get("_quantity")) == 2 and panel.get_node("%CraftButton").disabled, "制作成功后保留当前配方选择且不暗减原数量")
	_check(String(small_row.get_node("Margin/Content/Stats/StockLabel").text) == "仓库 2" and String(small_row.get_node("Margin/Content/Stats/MaxLabel").text) == "最多 1", "制作成功后左侧库存与最大可制数立即刷新")
	_check(String(ui.get_node("%MaterialBalances").text).contains("布料 6") and String(ui.get_node("%MaterialBalances").text).contains("铁 1"), "Base 右上角材料余额栏同步刷新")
	await _ui_close_via_esc()
	_check(_controls_restored(), "批量成功后 Esc 恢复玩家控制")

	# 非法文本数量 0、abc 拒绝且不暗减；LineEdit 编辑中 Esc 可关闭。
	await _move_player_to(med_area)
	_press_real_key(KEY_F)
	await process_frame
	small_row = _mc_row(panel, SMALL)
	_click(small_row)
	await process_frame
	await _mc_set_line_text(panel, [KEY_0])
	_check(panel.get_node("%CraftButton").disabled and String(panel.get_node("%FeedbackLabel").text).contains("至少为 1"), "键入 0 时提交按钮禁用并提示数量下限")
	var stock_before_zero := _ui_snapshot().get_warehouse_quantity(SMALL)
	panel.get_node("%CraftButton").pressed.emit()
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == stock_before_zero, "数量为 0 时强制 pressed 也不提交")
	var edit2: LineEdit = panel.get_node("%QuantitySpin").get_line_edit()
	edit2.grab_focus()
	edit2.edit()
	_press_real_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _controls_restored(), "LineEdit 聚焦编辑中按 Esc 关闭医疗台并恢复控制")
	_check(root.gui_get_focus_owner() == null, "关闭后无隐藏控件残留 GUI 焦点")

	# 过期 revision 与写盘失败经真实按钮点击展示真实原因，恢复后可原地成功。
	_check(_mc_seed({CLOTH: 20, IRON: 10}, {}, {}, [&"", &"", &"", &""], {}, 8), "准备制作失败反馈材料样本")
	await _move_player_to(med_area)
	_press_real_key(KEY_F)
	await process_frame
	small_row = _mc_row(panel, SMALL)
	_click(small_row)
	await process_frame
	_check(_mc_seed({CLOTH: 25, IRON: 12}, {}, {}, [&"", &"", &"", &""], {}, 8), "外部提交使面板快照 revision 过期")
	var stock_before_stale := _ui_snapshot().get_warehouse_quantity(SMALL)
	_click(panel.get_node("%CraftButton"))
	await process_frame
	_check(String(panel.get_node("%FeedbackLabel").text).contains("过期") or String(panel.get_node("%FeedbackLabel").text).contains("已更新"), "过期 revision 点击制作展示真实版本过期原因")
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == stock_before_stale and int(panel.get("_snapshot").revision) == int(_ui_mgr._revision), "过期拒绝不扣库存且面板已同步新 revision")
	_ui_block_write()
	_click(panel.get_node("%CraftButton"))
	await process_frame
	_check(String(panel.get_node("%FeedbackLabel").text).contains("保存失败"), "写盘失败点击制作展示真实保存失败原因")
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == stock_before_stale and int(_mc_mat_map().get(CLOTH, -1)) == 25, "写盘失败后成品与材料均保持不变")
	_ui_unblock_write()
	_click(panel.get_node("%CraftButton"))
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(SMALL) == stock_before_stale + 1 and String(panel.get_node("%FeedbackLabel").text).contains("制作成功"), "解除故障后同面板重试制作成功")
	await _ui_close_via_esc()
	_med_phase_done.append("interactions")

func _med_ui_invalid_snapshot_and_safety(ui: CanvasLayer, panel: Control, med_area: Area3D) -> void:
	await _move_player_to(med_area)
	_press_real_key(KEY_F)
	await process_frame
	var before_state := _mc_seed_fingerprint()
	_check(_ui_base.get("_modal") == _base_script.Modal.MEDICAL_STATION and panel.visible, "无效快照测试前医疗台已打开")

	panel.open_panel(null)
	_check(panel.get_node("%CraftButton").disabled and panel.get_node("%MinusButton").disabled and panel.get_node("%PlusButton").disabled and panel.get_node("%MaxButton").disabled and not panel.get_node("%QuantitySpin").editable, "null 快照时全部制作与数量控件禁用")
	_check(panel.get_node("%EmptyListLabel").visible and String(panel.get_node("%FeedbackLabel").text).contains("不可用"), "null 快照显示明确数据不可用提示")
	panel.get_node("%CraftButton").pressed.emit()
	_check(_mc_seed_fingerprint() == before_state, "null 快照触发提交意图不改变任何数据")
	await _ui_close_via_esc()
	_check(_controls_restored(), "null 快照下 Esc 正常关闭恢复控制")

	_press_real_key(KEY_F)
	await process_frame
	panel.open_panel(ConsumableContracts.BaseCraftSnapshot.new())
	_check(panel.get_node("%CraftButton").disabled and panel.get_node("%EmptyListLabel").visible, "空 recipes 快照禁用制作并显示不可用")
	await _ui_close_via_esc()

	_press_real_key(KEY_F)
	await process_frame
	var snap_noop = _ui_mgr.get_base_craft_snapshot()
	snap_noop.can_operate = false
	panel.open_panel(snap_noop)
	_check(panel.get_node("%CraftButton").disabled and panel.get_node("%MaxButton").disabled and not panel.get_node("%QuantitySpin").editable, "can_operate=false 快照禁用全部提交操作")
	await _ui_close_via_esc()

	# Entry Manager 为 null 时 F 打开医疗台显示不可用、禁用操作且 Esc 可关；无中途 return。
	var entry := root.get_node("PlayerLoadoutSystem")
	var current_mgr = entry._manager
	entry._manager = null
	await _move_player_to(med_area)
	_press_real_key(KEY_F)
	await process_frame
	_check(_ui_base.get("_modal") == _base_script.Modal.MEDICAL_STATION and panel.visible and panel.get_node("%CraftButton").disabled and String(panel.get_node("%FeedbackLabel").text).contains("不可用"), "Manager 缺失时医疗台打开为不可用禁用态")
	await _ui_close_via_esc()
	entry._manager = current_mgr
	_check(entry._manager == current_mgr and _controls_restored(), "恢复 Entry Manager 引用并确认玩家控制正常")

	# UI 静态边界：不访问内容目录/档案/存档/计算组件，不硬编码血针名、材料名或配方 ID。
	var src := FileAccess.get_file_as_string("res://BaseSystem/UI/Scripts/MedicalStationPanel.gd")
	var forbidden := ["ContentCatalog", "PlayerProfile", "SaveManager", "Calculator", "player_loadout_manager", "core:consumable/", "PlayerLoadoutSystem.", "小型血针", "布料", "精钢", "铁 ×"]
	var clean_src := true
	for token in forbidden:
		if src.contains(String(token)):
			clean_src = false
	_check(clean_src, "医疗台 UI 脚本不含业务内部依赖或硬编码配方/名称")
	_med_phase_done.append("invalid")

func _mc_seed_fingerprint() -> Dictionary:
	return {
		"mat": _mc_mat_map(),
		"wh": _wh_map_of(_ui_mgr.get_consumable_snapshot()),
		"bp": _uneq_map_ui(_ui_mgr.get_consumable_snapshot()),
		"slots": _ui_mgr.get_consumable_snapshot().slots.duplicate(),
		"soul": _ui_mgr.get_warehouse_snapshot().soul,
	}

func _wh_map_of(snap) -> Dictionary:
	var out := {}
	if snap != null:
		for item in snap.warehouse_items:
			out[item.content_id] = item.quantity
	return out

func _uneq_map_ui(snap) -> Dictionary:
	var out := {}
	if snap != null:
		for item in snap.backpack_unequipped_items:
			out[item.content_id] = item.quantity
	return out

func _med_ui_withdraw_and_equip(panel: Control, med_area: Area3D, expected_mouse_mode: int) -> void:
	# 先通过医疗台真实制作 2 支中型血针，再用现有仓库取 1 按钮取出、Tab 背包装备到槽 1。
	_check(_mc_seed({CLOTH: 10, IRON: 5, LEATHER: 4, STEEL: 4}, {SMALL: 1}, {}, [&"", &"", &"", &""], {BOWL: 2}, 11), "准备验收 20 制作入仓前置")
	await _move_player_to(med_area)
	_press_real_key(KEY_F)
	await process_frame
	var medium_id := &"core:consumable/medium_syringe"
	var medium_row := _mc_row(panel, medium_id)
	_click(medium_row)
	await process_frame
	_click(panel.get_node("%MaxButton"))
	_click(panel.get_node("%CraftButton"))
	await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(medium_id) == 2 and int(_mc_mat_map().get(CLOTH, -1)) == 2 and int(_mc_mat_map().get(IRON, -1)) == 1, "医疗台批量制作 2 支中型血针直接入仓库且扣布 8 铁 4")
	_click(panel.get_node("%CloseButton"))
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and _controls_restored(), "医疗台关闭按钮关闭后恢复探索控制")

	# 现有仓库消耗品页点击“取 1”两次取出全部新制中型血针。
	var wpanel: Control = _base.get("base_ui").get_node("%WarehousePanel")
	await _ui_open_warehouse(_base.get_node("Facility/Warehouse/InteractionArea"))
	_click(wpanel.get_node("%ConsumableCategoryButton"))
	await process_frame
	await process_frame
	for i in 2:
		var mrow := _find_consumable_row(wpanel.get_node("%ItemsBox"), medium_id)
		_check(mrow != null, "仓库消耗品页列出刚制作的中型血针")
		if mrow != null:
			_click(mrow.get_node("Margin/RowLine/Controls/QuickButton"))
		await process_frame
		await process_frame
	_check(_ui_snapshot().get_warehouse_quantity(medium_id) == 0 and _ui_snapshot().get_backpack_unequipped_quantity(medium_id) == 2, "经现有仓库 UI 将新制血针全部取出到背包未装备池")
	await _ui_close_via_esc()
	_check(_controls_restored(), "关闭仓库后恢复探索控制")

	# 现有 Tab 背包装备到槽 1，核对四槽与库存变化。
	await _ui_open_menu()
	var menu: Control = _base.get("base_ui").get_node("%PlayerMenu")
	_check(_base.get("_modal") == _base_script.Modal.PLAYER_MENU, "Tab 打开基地背包菜单")
	await _ui_click_equip_unequipped(menu, medium_id, 0)
	_check(_ui_snapshot().slots[0] == medium_id and _ui_snapshot().get_backpack_unequipped_quantity(medium_id) == 1 and _ui_snapshot().total_carried_count == 2, "新制血针经现有 Tab 菜单装备到槽 1 且槽内/未装备不重复计数")
	await _ui_close_via_esc()
	_check(_controls_restored() and Input.mouse_mode == expected_mouse_mode, "Tab 装备完成后关闭恢复全部控制与鼠标")

	# 顺带回归：分解台打开分解模式正常，医疗制作不混入仓库战利品列表。
	await _move_player_to(_base.get_node("Facility/DismantleStation/InteractionArea"))
	_press_real_key(KEY_F)
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.DISMANTLE and wpanel.visible and not wpanel.get_node("%CategoryBar").visible, "医疗台使用后分解台原有模式不受影响")
	await _ui_close_via_esc()
	_check(_ui_mgr.get_warehouse_snapshot().total_weight_grams == _find_item_quantity(_ui_mgr.get_warehouse_snapshot(), BOWL) * int(_loot_defs[BOWL].get_weight_grams()), "仓库战利品承重仅计原战利品木碗，新制血针不计入承重")
	_med_phase_done.append("withdraw_equip")


# ---------------------------------------------------------------------------
# 第 06 批 06B：真实 Base 场景武器架 F 交互、双牌组编辑、换装、会话与空状态验收
# ---------------------------------------------------------------------------

func _rack_row_in(container: Node, weapon_uid: String) -> Button:
	for child in container.get_children():
		if child.has_meta("weapon_uid") and String(child.get_meta("weapon_uid")) == weapon_uid:
			return child as Button
	return null


func _count_weapon_rows(container: Node) -> int:
	var count := 0
	for child in container.get_children():
		if child.has_meta("weapon_uid"):
			count += 1
	return count


func _count_empty_slots(container: Node) -> int:
	var count := 0
	for child in container.get_children():
		if String(child.name).begins_with("EmptySlot_"):
			count += 1
	return count


func _right_click(control: Control) -> void:
	if control == null or not is_instance_valid(control):
		_check(false, "右键目标控件无效")
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.device = 16
		event.position = control.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = down
		root.push_input(event, true)
	await process_frame


func _echo_f_key() -> void:
	var event := InputEventKey.new()
	event.device = 16
	event.keycode = KEY_F
	event.physical_keycode = KEY_F
	event.pressed = true
	event.echo = true
	root.push_input(event, true)
	await process_frame


func _ui_seed_rack_profile(count: int, combat_sizes: Array = [], equipped_index: int = 0) -> Array[String]:
	var weapons_list: Array = []
	var uids: Array[String] = []
	var template: WeaponData = root.get_node("AllWeaponData").get_weapon(3001)
	var cards_dict: Dictionary = root.get_node("AllCardData").get_cards()
	for i in count:
		var w := WeaponInst.create_starting(template, cards_dict)
		if i < combat_sizes.size() and int(combat_sizes[i]) >= 0:
			while w.combat_deck.get_cards().size() > int(combat_sizes[i]):
				var cards := w.combat_deck.get_cards()
				w.combat_deck.transfer_to(w.reserve_deck, cards.back().unique_id)
		weapons_list.append(w)
		uids.append(w.unique_id)
	var candidate: Profile = Profile.new()
	candidate.warehouse_limit_grams = CONFIG.initial_warehouse_limit_grams
	for w in weapons_list:
		candidate.owned_weapons.append(w)
	candidate.current_weapon_uid = uids[clampi(equipped_index, 0, uids.size() - 1)] if not uids.is_empty() else ""
	candidate.expedition_was_active = false
	_check(_ui_mgr._commit(candidate), "武器架 UI 准备 %d 把隔离武器档案" % count)
	return uids


func _ui_deck_uids_of(weapon_uid: String, combat: bool) -> Array:
	var snap: WeaponInstance = _ui_mgr.get_owned_weapon_snapshot(weapon_uid)
	if snap == null:
		return []
	var deck: CardContainer = snap.combat_deck if combat else snap.reserve_deck
	var out: Array = []
	for card in deck.get_cards():
		out.append(card.unique_id)
	return out


func _test_weapon_rack_ui() -> void:
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_entry_mgr = entry._manager
	var saved_base: Node3D = _base
	var saved_ui_base: Node3D = _ui_base
	var saved_ui_mgr = _ui_mgr
	var saved_ui_storage = _ui_storage
	var saved_ui_slot := _ui_slot
	var saved_ui_path := _ui_path

	_ui_storage = Storage.new()
	root.add_child(_ui_storage)
	_ui_slot = "rack_ui_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_ui_path = Storage.SAVE_DIR + _ui_slot + ".json"
	_ui_mgr = Manager.new(
		_ui_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		_loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, _consumable_defs, _mc_base_recipes()
	)
	_ui_mgr._slot_id = _ui_slot
	_check(_ui_mgr.open_profile(CONFIG), "武器架 UI 隔离档创建成功")
	entry._manager = _ui_mgr
	_base_script = load("res://BaseSystem/Scripts/Base.gd")
	var packed := load("res://BaseSystem/Base.tscn") as PackedScene
	_ui_base = packed.instantiate()
	_base = _ui_base
	root.add_child(_ui_base)
	current_scene = _ui_base
	await process_frame
	await process_frame

	var ui: CanvasLayer = _ui_base.get("base_ui")
	var panel: Control = ui.get_node("%WeaponRackPanel")
	var editor_area: Area3D = _ui_base.get_node("Facility/testcardeditor/InteractionArea")
	var warehouse_area: Area3D = _ui_base.get_node("Facility/Warehouse/InteractionArea")

	_check(ui.validate_configuration() and panel.validate_configuration(), "武器架面板与 BaseUI 配置校验通过")
	_check(ui.get_node_or_null("%DeckEditor") == null and panel.get_node("%DeckEditor") != null, "BaseUI 不再保留第二个独立牌组编辑器实例")
	_check(_base_script.Modal.DECK_EDITOR == 2 and _base_script.Modal.MEDICAL_STATION == 6, "Modal 既有枚举整数值保持不变")

	var uids := _ui_seed_rack_profile(3, [20, 18, 20], 0)
	var w0_uid := uids[0]
	var w1_uid := uids[1]
	var w2_uid := uids[2]
	await _move_player_to(editor_area)
	_check(_base.get("_selected_area") == editor_area and ui.get_node("Prompt").visible, "真实玩家靠近武器架区域并选中唯一目标")
	var prompt_text: String = ui.get_node("Prompt/Action").text
	_check(prompt_text.contains("[F]") and prompt_text.contains("使用武器架") and not prompt_text.contains("编辑牌组"), "武器架屏幕 F 提示为「使用武器架」")

	var open_file_before := FileAccess.get_file_as_string(_ui_path)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.DECK_EDITOR and panel.visible and not ui.get_node("Prompt").visible, "按 F 打开武器架面板并隐藏提示")
	var visual = _ui_base.get("player_visual")
	_check(visual.current_mode == "modal" and not visual.player.is_active and not visual.head.is_active and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "打开武器架锁定移动与视角并释放鼠标")
	var hands_layer: CanvasLayer = _ui_base.find_child("FirstPersonHands", true, false) as CanvasLayer
	_check(hands_layer != null and not hands_layer.visible, "武器架模态隐藏二维左手持灯")
	_check(not bool((_ui_base.get("runtime_tuner") as Node).get("_open_allowed")), "武器架模态禁止打开开发修改器")

	# 嵌入编辑器外观无重复遮罩/外框/关闭按钮；右侧默认显示当前装备武器牌组。
	var deck_editor: Control = panel.get_node("%DeckEditor")
	_check(deck_editor.visible and not deck_editor.get_node("Dimmer").visible and not deck_editor.get_node("%CloseButton").visible and not deck_editor.get_node("%Status").visible, "嵌入编辑器隐藏自身遮罩/关闭按钮/内置状态行")
	_check(deck_editor.get_node("Window").get("theme_override_styles/panel") is StyleBoxEmpty, "嵌入编辑器外层 Window 使用空样式无独立外框")
	_check(String(deck_editor.get_node("%WeaponName").text).ends_with("01"), "右侧武器名使用稳定编号标签")
	_check(String(deck_editor.get_node("%CombatCount").text) == "实战牌组 20/20" and deck_editor.get_node("%CombatGrid").get_child_count() == 20 and deck_editor.get_node("%ReserveRow").get_child_count() == 10, "右侧默认展示当前装备武器双牌组数量与卡片")

	_check(String(panel.get_node("%CapacityLabel").text) == "架位 2/4" and String(panel.get_node("%OwnedSummaryLabel").text).contains("3 / 5"), "架位 2/4 与持有 3/5 展示正确")
	_check(panel.get_node("%EquippedList").get_child_count() == 1 and _count_weapon_rows(panel.get_node("%RackList")) == 2 and _count_empty_slots(panel.get_node("%RackList")) == 2, "当前装备独立区域与架上 2 武器加 2 空位正确")
	var eq_row := _rack_row_in(panel.get_node("%EquippedList"), w0_uid)
	_check(eq_row != null and eq_row.get_node("Margin/Content/StateLabel").text == "已装备" and eq_row.button_pressed and String(panel.get_node("%EquipButton").text) == "已装备" and (panel.get_node("%EquipButton") as Button).disabled, "当前装备显示已装备标识且装备按钮禁用")

	# 仅打开、切换查看、关闭不写盘；长按 F 不重复打开。
	await _echo_f_key()
	_press_real_key(KEY_F)
	await process_frame
	_check(int(_base.get("_modal")) == _base_script.Modal.DECK_EDITOR and panel.visible, "模态中长按/重复按 F 不重复打开")

	var row_w1 := _rack_row_in(panel.get_node("%RackList"), w1_uid)
	_click(row_w1)
	await process_frame
	_check(panel.get_selected_weapon_uid() == w1_uid and String(_ui_mgr._module.current.current_weapon_uid) == w0_uid, "单击架上武器仅切换查看对象而不自动装备")
	var fresh_eq_row := _rack_row_in(panel.get_node("%EquippedList"), w0_uid)
	var fresh_row_w1 := _rack_row_in(panel.get_node("%RackList"), w1_uid)
	_check(fresh_eq_row != null and fresh_row_w1 != null and not fresh_eq_row.button_pressed and fresh_row_w1.button_pressed, "当前选中高亮随点击转移")
	_check(String(deck_editor.get_node("%CombatCount").text) == "实战牌组 18/20" and deck_editor.get_node("%CombatGrid").get_child_count() == 18 and deck_editor.get_node("%ReserveRow").get_child_count() == 12, "未装备武器双牌组 18/12 正确显示")
	_check(not (panel.get_node("%EquipButton") as Button).disabled and String(panel.get_node("%EquipButton").text) == "装备所选武器", "选中未装备武器时装备按钮可用")

	# 编辑未装备武器双牌组：真实右键移牌立即保存且不影响当前装备。
	var file_before_transfer := FileAccess.get_file_as_string(_ui_path)
	var first_card_view: Control = deck_editor.get_node("%CombatGrid").get_child(0)
	var card_to_move: String = String(first_card_view.get("card_uid"))
	await _right_click(first_card_view)
	var w1_after := _ui_mgr.get_owned_weapon_snapshot(w1_uid)
	_check(w1_after.combat_deck.get_cards().size() == 17 and w1_after.reserve_deck.get_cards().size() == 13 and w1_after.reserve_deck.get_cards().back().unique_id == card_to_move, "未装备武器右键移牌成功、末尾追加且卡牌 UID 不变")
	_check(_ui_mgr.get_owned_weapon_snapshot(w0_uid).combat_deck.get_cards().size() == 20 and _ui_mgr._module.current.current_weapon_uid == w0_uid, "编辑未装备武器不影响当前装备武器")
	_check(FileAccess.get_file_as_string(_ui_path) != file_before_transfer and deck_editor.get_node("%CombatGrid").get_child_count() == 17, "右键移牌成功立即写盘并刷新右侧卡片")

	# 满架 20 张拒绝并显示明确原因（在当前装备 w0 上从备用右键移实战）。
	_click(_rack_row_in(panel.get_node("%EquippedList"), w0_uid))
	await process_frame
	var file_before_full_fail := FileAccess.get_file_as_string(_ui_path)
	var reserve_first: Control = deck_editor.get_node("%ReserveRow").get_child(0)
	await _right_click(reserve_first)
	_check(String(panel.get_node("%StatusLabel").text).contains("已满") and _ui_mgr.get_owned_weapon_snapshot(w0_uid).combat_deck.get_cards().size() == 20 and FileAccess.get_file_as_string(_ui_path) == file_before_full_fail, "实战满 20 右键移动被拒绝并在面板显示明确反馈且数据/文件不变")

	# 旧卡牌右键回调与旧拖拽载荷在切换武器后失效，跨武器卡 UID 请求被拒。
	_click(_rack_row_in(panel.get_node("%RackList"), w1_uid))
	await process_frame
	await process_frame
	var old_card_view: Control = deck_editor.get_node("%CombatGrid").get_child(0)
	var stale_session: int = int(old_card_view.get("session_id"))
	var stale_card_uid: String = String(old_card_view.get("card_uid"))
	var old_right_callback := Callable(deck_editor, "_on_transfer_requested").bind(stale_session)
	var old_payload := {"kind": "weapon_deck_card", "session_id": stale_session, "source_id": "combat_deck", "card_uid": stale_card_uid}
	_click(_rack_row_in(panel.get_node("%RackList"), w2_uid))
	await process_frame
	_check(panel.get_editor_session_id() != stale_session, "切换查看武器生成新的编辑器 session_id")
	var rev_before_stale := int(_ui_mgr._revision)
	deck_editor._on_card_dropped(old_payload, "reserve_deck")
	old_right_callback.call("combat_deck", stale_card_uid)
	# 同会话伪造其他武器的卡牌 UID：编辑器与业务层双重拦截。
	deck_editor._on_transfer_requested("combat_deck", stale_card_uid, deck_editor.session_id)
	_check(int(_ui_mgr._revision) == rev_before_stale and _ui_mgr.get_owned_weapon_snapshot(w0_uid).reserve_deck.find_card(stale_card_uid) == null and _ui_mgr.get_owned_weapon_snapshot(w2_uid).reserve_deck.find_card(stale_card_uid) == null, "旧拖拽、旧右键回调与跨武器卡 UID 均未触发转移")
	# 面板层伪造非当前选中武器的移牌请求同样被拒绝。
	panel._on_deck_transfer_requested("combat_deck", stale_card_uid)
	panel.transfer_requested.emit(w0_uid, "combat_deck", stale_card_uid)
	_check(int(_ui_mgr._revision) == rev_before_stale and _ui_mgr.get_owned_weapon_snapshot(w0_uid).reserve_deck.find_card(stale_card_uid) == null, "跨武器 Base 移牌意图被拒绝且数据不变")

	# Tab、其他设施与修改器在武器架模态中互斥。
	_press_real_key(KEY_TAB)
	await process_frame
	_press_real_key(KEY_QUOTELEFT)
	await process_frame
	_ui_base._open_facility(warehouse_area)
	_check(_base.get("_modal") == _base_script.Modal.DECK_EDITOR and panel.visible and not (ui.get_node("%PlayerMenu") as Control).visible and not bool((_ui_base.get("runtime_tuner") as Node).call("is_panel_open")), "武器架模态与 Tab/修改器/其他设施互斥")

	# 点击装备所选武器：正式换装立即保存、标识/选中/右侧牌组刷新、编号不变。
	_click(_rack_row_in(panel.get_node("%RackList"), w1_uid))
	await process_frame
	_check(panel.get_selected_weapon_uid() == w1_uid, "重新选中 w1 查看其双牌组")
	_click(panel.get_node("%EquipButton"))
	await process_frame
	_check(String(_ui_mgr._module.current.current_weapon_uid) == w1_uid and _ui_mgr.get_weapon_snapshot().unique_id == w1_uid, "点击装备按钮后正式当前装备变为 w1")
	var saved_env: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_ui_path))
	_check(String(saved_env.modules_data.player_profile.current_weapon_uid) == w1_uid, "换装结果立即持久化到隔离存档 JSON")
	_check(panel.get_selected_weapon_uid() == w1_uid and panel.get_node("%EquipButton").text == "已装备" and (panel.get_node("%EquipButton") as Button).disabled, "换装后选中保持刚装备武器且装备按钮显示已装备禁用")
	var new_eq_row := _rack_row_in(panel.get_node("%EquippedList"), w1_uid)
	_check(new_eq_row != null and new_eq_row.button_pressed and _rack_row_in(panel.get_node("%RackList"), w0_uid) != null, "当前装备区与架上列表随换装正确换位")
	var old_label_check := _rack_row_in(panel.get_node("%RackList"), w0_uid)
	_check(old_label_check != null and String(old_label_check.get_node("Margin/Content/NameLabel").text).ends_with("01") and String(new_eq_row.get_node("Margin/Content/NameLabel").text).ends_with("02"), "换装后同型号武器显示编号不变")
	_check(deck_editor.get_weapon_instance() != null and deck_editor.get_weapon_instance().unique_id == w1_uid, "右侧牌组显示刚装备武器实例副本")

	# 仅选择/打开/关闭不保存（换装后记录基线文件字节）。
	await _ui_close_via_esc()
	_check(_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _controls_restored() and hands_layer.visible and bool((_ui_base.get("runtime_tuner") as Node).get("_open_allowed")), "Esc 关闭武器架恢复探索控制、手部与修改器许可")

	# Tab 武器页读取最新装备武器 w1 的实战牌组。
	_press_real_key(KEY_TAB)
	await process_frame
	await process_frame
	var menu: Control = ui.get_node("%PlayerMenu")
	_check(_base.get("_modal") == _base_script.Modal.PLAYER_MENU and menu.visible, "Tab 打开基地玩家菜单")
	_click(menu.get_node("%WeaponTab"))
	await process_frame
	await process_frame
	var tab_grid: Control = menu.get_node("%WeaponView").get_node("%CombatGrid")
	var tab_uids: Array = []
	for child in tab_grid.get_children():
		tab_uids.append(String(child.get("card_uid")))
	_check(tab_uids == _ui_deck_uids_of(w1_uid, true) and tab_uids.size() == 17, "Tab 只读武器页反映换装后的最新装备实战牌组")
	await _ui_close_via_esc()
	_check(_controls_restored(), "Tab 菜单关闭后恢复探索控制")

	# 关闭重开默认选中当前装备武器；打开/切换/关闭全程不写盘。
	var clean_file_before := FileAccess.get_file_as_string(_ui_path)
	await _move_player_to(editor_area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_check(panel.visible and panel.get_selected_weapon_uid() == w1_uid, "重开武器架默认选中当前装备武器")
	_click(_rack_row_in(panel.get_node("%RackList"), w2_uid))
	await process_frame
	_click(_rack_row_in(panel.get_node("%RackList"), w0_uid))
	await process_frame
	_click(panel.get_node("%CloseButton"))
	await process_frame
	_check(_base.get("_modal") == _base_script.Modal.NONE and not panel.visible and _controls_restored(), "点击关闭按钮关闭武器架并恢复控制")
	_check(FileAccess.get_file_as_string(_ui_path) == clean_file_before, "打开、切换查看与关闭武器架均不写盘")
	# 重新打开验证选中回到当前装备 w1（上一步选择了 w0）。
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_check(panel.get_selected_weapon_uid() == w1_uid and deck_editor.get_weapon_instance().unique_id == w1_uid, "再次打开选中已复位为当前装备武器而非上次浏览对象")
	await _ui_close_via_esc()

	# 满架 4/4：空位为 0，仍可直接换装成功。
	_ui_seed_rack_profile(5, [20, 20, 20, 20, 20], 0)
	await _move_player_to(editor_area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_check(String(panel.get_node("%CapacityLabel").text) == "架位 4/4" and _count_weapon_rows(panel.get_node("%RackList")) == 4 and _count_empty_slots(panel.get_node("%RackList")) == 0, "满架 5 把武器显示架位 4/4 且无空位占位")
	var full_target: Button = null
	for child in panel.get_node("%RackList").get_children():
		if child.has_meta("weapon_uid"):
			full_target = child as Button
			break
	var full_target_uid := String(full_target.get_meta("weapon_uid"))
	_click(full_target)
	await process_frame
	_click(panel.get_node("%EquipButton"))
	await process_frame
	_check(_ui_mgr.get_weapon_rack_snapshot().rack_used == 4 and _ui_mgr.get_weapon_rack_snapshot().total_owned == 5 and panel.get_selected_weapon_uid() == full_target_uid, "满架点击装备按钮直接换装成功且容量不变")
	await _ui_close_via_esc()

	# 换装写盘失败回滚并在原面板重试成功。
	var five_uids: Array[String] = []
	for w in _ui_mgr._module.current.owned_weapons:
		five_uids.append(w.unique_id)
	var equip_target_uid := ""
	for uid_value in five_uids:
		if uid_value != String(_ui_mgr._module.current.current_weapon_uid):
			equip_target_uid = uid_value
			break
	await _move_player_to(editor_area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_click(_rack_row_in(panel.get_node("%RackList"), equip_target_uid))
	await process_frame
	var current_before_fail := String(_ui_mgr._module.current.current_weapon_uid)
	var file_before_equip_fail := FileAccess.get_file_as_string(_ui_path)
	_ui_block_write()
	_click(panel.get_node("%EquipButton"))
	await process_frame
	_check(String(_ui_mgr._module.current.current_weapon_uid) == current_before_fail and String(panel.get_node("%StatusLabel").text).contains("保存失败") and FileAccess.get_file_as_string(_ui_path) == file_before_equip_fail and _rack_row_in(panel.get_node("%EquippedList"), current_before_fail) != null, "UI 换装写盘失败保留原装备与文件并显示原因")
	_ui_unblock_write()
	_click(panel.get_node("%EquipButton"))
	await process_frame
	_check(String(_ui_mgr._module.current.current_weapon_uid) == equip_target_uid and panel.get_selected_weapon_uid() == equip_target_uid, "UI 解除写盘故障后原地重试换装成功")
	await _ui_close_via_esc()

	# 移牌写盘失败回滚并在原面板重试成功。
	_ui_seed_rack_profile(2, [20, 20], 0)
	var two_uids: Array[String] = []
	for w in _ui_mgr._module.current.owned_weapons:
		two_uids.append(w.unique_id)
	await _move_player_to(editor_area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_click(_rack_row_in(panel.get_node("%RackList"), two_uids[1]))
	await process_frame
	var card_fail_uid: String = String(deck_editor.get_node("%CombatGrid").get_child(0).get("card_uid"))
	var file_before_tr_fail := FileAccess.get_file_as_string(_ui_path)
	_ui_block_write()
	await _right_click(deck_editor.get_node("%CombatGrid").get_child(0))
	_check(_ui_mgr.get_owned_weapon_snapshot(two_uids[1]).combat_deck.get_cards().size() == 20 and _ui_mgr.get_owned_weapon_snapshot(two_uids[1]).reserve_deck.find_card(card_fail_uid) == null and String(panel.get_node("%StatusLabel").text) != "" and FileAccess.get_file_as_string(_ui_path) == file_before_tr_fail, "UI 移牌写盘失败双牌组与文件完整回滚并显示原因")
	_ui_unblock_write()
	await _right_click(deck_editor.get_node("%CombatGrid").get_child(0))
	_check(_ui_mgr.get_owned_weapon_snapshot(two_uids[1]).combat_deck.get_cards().size() == 19 and _ui_mgr.get_owned_weapon_snapshot(two_uids[1]).reserve_deck.find_card(card_fail_uid) != null, "UI 移牌解除写盘故障后重试成功")
	await _ui_close_via_esc()

	# 零武器空状态：不创建默认武器、不出现错误卡牌、装备与编辑禁用、诚实提示商店未接入。
	_ui_seed_rack_profile(0, [], 0)
	_check(_ui_mgr._module.current.owned_weapons.is_empty() and String(_ui_mgr._module.current.current_weapon_uid) == "", "零武器模型提交成功")
	await _move_player_to(editor_area)
	_press_real_key(KEY_F)
	await process_frame
	await process_frame
	_check(panel.visible and String(panel.get_node("%CapacityLabel").text) == "架位 0/4" and (panel.get_node("%EquipButton") as Button).disabled, "零武器打开武器架显示 0/4 且装备按钮禁用")
	_check(not deck_editor.visible and deck_editor.get_node("%CombatGrid").get_child_count() == 0 and deck_editor.get_node("%ReserveRow").get_child_count() == 0, "零武器右侧不显示编辑器且无任何卡牌节点")
	var empty_label: Label = panel.get_node("%EmptyStateLabel")
	_check(empty_label.visible and String(empty_label.text).contains("没有持有武器") and String(empty_label.text).contains("尚未接入"), "空武器状态展示获取途径说明且不误导商店已可用")
	_check(_ui_mgr.get_weapon_snapshot() == null and _ui_mgr._module.current.owned_weapons.is_empty(), "打开空武器架不自动补发武器")
	await _ui_close_via_esc()
	_check(_controls_restored() and _ui_mgr.get_weapon_snapshot() == null, "零武器状态 Esc 关闭恢复控制且不补发武器")

	# 仓库、分解台、医疗台等其他设施回归仍可正常打开与关闭。
	for area in [warehouse_area, _ui_base.get("dismantle_area"), _ui_base.get("medical_station_area")]:
		await _move_player_to(area)
		_press_real_key(KEY_F)
		await process_frame
		_check(_base.get("_modal") != _base_script.Modal.NONE and _base.get("_modal") != _base_script.Modal.DECK_EDITOR, "其他设施 F 正常打开自身模态")
		_ui_base._close_modal()
		await process_frame
		_check(_controls_restored(), "其他设施关闭后控制正常恢复")

	# 独立窗口模式 WeaponDeckEditor 与远征 setup_editor 校验回归。
	var standalone := DeckEditorScene.instantiate() as Control
	root.add_child(standalone)
	await process_frame
	var sample_w: WeaponInstance = _ui_mgr.get_weapon_snapshot() if _ui_mgr.get_weapon_snapshot() != null else WeaponInst.create_starting(root.get_node("AllWeaponData").get_weapon(3001), root.get_node("AllCardData").get_cards())
	standalone.open_for_edit(sample_w)
	await process_frame
	_check(standalone.visible and standalone.get_node("%CloseButton").visible and standalone.get_node("%Status").visible and not standalone._embedded_mode and standalone.get_node("Window").get("theme_override_styles/panel") == null, "共享编辑器独立窗口模式保留外框、关闭按钮与状态行")
	_check(not standalone.setup_editor(sample_w, standalone.DisplayMode.EXPEDITION_EDIT, null), "共享编辑器拒绝缺失会话的远征编辑请求")
	standalone.close_editor()
	_check(not standalone.visible and standalone.get_node("%CombatGrid").get_child_count() == 0, "独立窗口关闭后清空卡片并隐藏")
	standalone.queue_free()
	await process_frame

	# 还原所有全局引用与场景并清理独占槽文件。
	if _ui_base != null and _ui_base.get("_modal") != _base_script.Modal.NONE:
		_ui_base._close_modal()
	current_scene = null
	if is_instance_valid(_ui_base):
		_ui_base.queue_free()
		_ui_base = null
	await process_frame
	entry._manager = original_entry_mgr
	_check(entry._manager == original_entry_mgr and original_entry_mgr != null, "武器架 UI 测试后恢复全局 Entry 原 Manager")
	if _ui_storage != null:
		_ui_storage.unload_current_save()
		_ui_storage.delete_save(_ui_slot)
	_ui_unblock_write()
	_ui_storage.free()
	for suffix in ["", ".tmp", ".bak"]:
		var target: String = _ui_path + String(suffix)
		if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
			DirAccess.remove_absolute(target)
		_check(not FileAccess.file_exists(target) and not DirAccess.dir_exists_absolute(target), "武器架 UI 测试槽无残留 " + suffix)
	_ui_base = saved_ui_base
	_ui_mgr = saved_ui_mgr
	_ui_storage = saved_ui_storage
	_ui_slot = saved_ui_slot
	_ui_path = saved_ui_path
	_base = saved_base
	_rack_ui_completed = true
