## 使用独立的本地测试槽和存档服务，验证玩家档的完整生命周期。
## 只允许隔离 CLI 环境，所有故障样本与临时文件都在测试结束时清理。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const ConsumableCalc = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")
const ConsumableDef = preload("res://Scripts/Content/ConsumableDefinition.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const WeaponDataRes = preload("res://Scripts/Resource/Weapon/R_weapondata.gd")
const RackContracts = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const Settlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")
const SHIELD := &"core:loot/iron_bound_shield"
const HAMMER := &"core:loot/discarded_hammer"
const BOWL := &"core:loot/wooden_bowl"
const SMALL := &"core:consumable/small_syringe"
const MEDIUM := &"core:consumable/medium_syringe"
const LARGE := &"core:consumable/large_syringe"
const SPECIAL := &"core:consumable/special_syringe"
const WOOD := &"core:material/wood"
const IRON := &"core:material/iron"
const STEEL := &"core:material/steel"
const LEATHER := &"core:material/leather"
const CLOTH := &"core:material/cloth"

var _checks := 0
var _failures := 0
var _storage: Storage
var _player: Manager
var _slot: String
var _path: String
var _base_recipes: Dictionary = {}
var _consumable_defs: Dictionary = {}
var _material_defs: Dictionary = {}
var _loot_defs: Dictionary = {}
var _extra_craft_cleanups: Array[Callable] = []
var _extra_craft_paths: Array[String] = []

# 等待目录与静态模板初始化。
func _initialize() -> void:
	_run.call_deferred()

# 记录断言及失败项，故障用例的预期错误不作为成功证据。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[PlayerLoadoutTest] " + label)

# 限制为项目 CLI 的隔离目录，并拒绝占用已有文件。
func _run() -> void:
	var runtime := ProjectSettings.globalize_path("res://.ai/runtime/").replace("\\", "/").to_lower()
	var user := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user.begins_with(runtime.trim_suffix("/") + "/"):
		push_error("[PlayerLoadoutTest] 必须通过隔离 CLI 运行。")
		quit(1)
		return
	_slot = "loadout_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_path = Storage.SAVE_DIR + _slot + ".json"
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix) or DirAccess.dir_exists_absolute(_path + suffix):
			quit(1)
			return
	_storage = Storage.new()
	root.add_child(_storage)
	var catalog = root.get_node("ContentCatalog")
	var loot_defs := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)
		_loot_defs[id] = loot_defs[id]
	var material_defs := {}
	for id in catalog.get_material_ids():
		material_defs[id] = catalog.get_material(id)
		_material_defs[id] = material_defs[id]
	var consumable_defs := {}
	for id in catalog.get_consumable_ids():
		consumable_defs[id] = catalog.get_consumable(id)
		_consumable_defs[id] = consumable_defs[id]
	for id in catalog.get_base_recipe_ids():
		_base_recipes[id] = catalog.get_base_recipe(id)
	_player = Manager.new(_storage, root.get_node("AllCardData").get_cards(),
		root.get_node("AllWeaponData").get_weapons(), loot_defs, material_defs,
		CONFIG.initial_warehouse_limit_grams, consumable_defs, _base_recipes)
	_player._slot_id = _slot
	if _test_creation():
		_test_transfer()
		_test_settlement()
		_test_invalid()
		_test_consumables()
		_test_consumable_expedition_settlement()
		_test_base_craft()
		_test_weapon_rack()
		_test_empty()
		_storage.unload_current_save()
		if DirAccess.dir_exists_absolute(_path + ".tmp"):
			DirAccess.remove_absolute(_path + ".tmp")
		_storage.delete_save(_slot)
		_check(not FileAccess.file_exists(_path) and not FileAccess.file_exists(_path + ".bak"), "显式清理测试槽不残留恢复副本")
	_storage.free()
	for extra_cleanup in _extra_craft_cleanups:
		extra_cleanup.call()
	_extra_craft_cleanups.clear()
	for extra_path in _extra_craft_paths:
		for suffix in ["", ".tmp", ".bak"]:
			var target: String = extra_path + String(suffix)
			if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
				_check(false, "附加医疗制作测试槽残留：" + target)
		_check(not FileAccess.file_exists(extra_path), "附加医疗制作测试槽文件已删除 " + extra_path)
	_extra_craft_paths.clear()
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix) or DirAccess.dir_exists_absolute(_path + suffix):
			_check(DirAccess.remove_absolute(_path + suffix) == OK, "清理 " + suffix)
	_check(_extra_craft_cleanups.is_empty(), "医疗制作附加测试存档均已清理回调并移除")
	print("PLAYER_LOADOUT_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

# 停止并重开槽位，强制通过 JSON 还原模型。
func _reload() -> bool:
	_storage.unload_current_save()
	return _player.open_profile(CONFIG)

# 用目录占据临时文件路径，模拟无法创建文件。
func _block_write() -> void:
	_check(DirAccess.make_dir_absolute(_path + ".tmp") == OK, "模拟写入失败")

# 恢复临时文件可写状态。
func _unblock_write() -> void:
	_check(DirAccess.remove_absolute(_path + ".tmp") == OK, "恢复写入")

# 模拟故障文件，写入前已确认槽位为本次测试独占。
func _write(text: String) -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	_check(file != null, "写入测试样本")
	if file != null:
		file.store_string(text)
		file.close()

# 校验首次失败不锁槽、初始化和跨载入身份。
func _test_creation() -> bool:
	_block_write()
	_check(not _player.open_profile(CONFIG), "拒绝未能落盘的新档")
	_check(_storage.current_slot_id.is_empty() and not FileAccess.file_exists(_path), "失败后释放槽位")
	_unblock_write()
	_check(_player.open_profile(CONFIG), "重试创建新档")
	var first := _player.get_weapon_snapshot()
	_check(first != null and first.weapon_id == CONFIG.initial_weapon_id, "初始武器")
	if first == null:
		return false
	_check(_reload(), "重新加载")
	var restored := _player.get_weapon_snapshot()
	if restored == null:
		_check(false, "恢复武器")
		return false
	_check(first.to_dictionary() == restored.to_dictionary(), "武器、卡牌身份和顺序")
	var request := _player.prepare_expedition()
	_check(request != null and request.carried_limit_grams == 2000 and request.storage_limit_grams == 5000, "双承重")
	var warehouse := _player.get_warehouse_snapshot()
	_check(warehouse != null and warehouse.items.is_empty() and warehouse.limit_grams == CONFIG.initial_warehouse_limit_grams, "新档空仓库与初始承重")
	_check(_player._module.get_schema_version(&"PROFILE") == 3 and _player.get_expedition_block_reason().is_empty(), "PROFILE v3 与初始可出征")
	if first.combat_deck.get_cards().size() < 3 or first.reserve_deck.get_cards().is_empty() or request == null:
		_check(false, "当前原型测试需要至少三张战斗牌和一张备用牌")
		return false
	var uid: String = first.combat_deck.get_cards()[0].unique_id
	request.source_weapon.combat_deck.remove_card(uid)
	_check(_player.get_weapon_snapshot().combat_deck.find_card(uid) != null, "出征副本隔离")
	return true

# 校验过期请求、容量和写入失败不改变原模型。
func _test_transfer() -> void:
	var weapon := _player.get_weapon_snapshot()
	var uid: String = weapon.combat_deck.get_cards()[0].unique_id
	var request := Manager.TransferRequest.new(weapon.unique_id, "combat_deck", uid, int(_player._revision))
	var full := Manager.TransferRequest.new(weapon.unique_id, "reserve_deck", weapon.reserve_deck.get_cards()[0].unique_id, int(_player._revision))
	if weapon.combat_deck.get_cards().size() == weapon.COMBAT_LIMIT:
		_check(_player.transfer_card(full).weapon == null, "牌组上限")
	var stale := Manager.TransferRequest.new("stale", "combat_deck", uid, int(_player._revision))
	_check(_player.transfer_card(stale).weapon == null, "武器身份")
	var previous := FileAccess.get_file_as_string(_path)
	_block_write()
	_check(_player.transfer_card(request).weapon == null, "写入失败拒绝移动")
	_check(_player.get_weapon_snapshot().to_dictionary() == weapon.to_dictionary(), "内存未改变")
	_check(previous == FileAccess.get_file_as_string(_path), "文件未改变")
	_unblock_write()
	_storage.save_started.connect(_check_reentry, CONNECT_ONE_SHOT)
	var moved := _player.transfer_card(request)
	_check(moved.weapon != null and moved.weapon.reserve_deck.find_card(uid) != null, "转移成功")
	_check(_player.transfer_card(request).weapon == null, "过期来源")
	_check(_reload() and _player.get_weapon_snapshot().reserve_deck.find_card(uid) != null, "重载保留转移")

# 信号期间的保存和读档不得与当前事务交错。
func _check_reentry() -> void:
	_check(not _storage.save_game() and not _storage.load_slot(_slot), "拒绝读写重入")
	_storage.unload_current_save()
	_check(_storage.current_slot_id == _slot, "拒绝重入卸载")

# 只在远征活动期间提交一次，箱内完整物品入库并保留材料与旧黄金。
func _test_settlement() -> void:
	var result := Settlement.new(1, "", {SHIELD: 2, HAMMER: 1})
	_check(not _player.commit_extraction(result), "未出征不得结算")
	_check(_player.save_with_expedition_marker(true) and _reload() and _player.was_expedition_active(), "中断标记")
	var seeded: Profile = _player._module.current.clone()
	seeded.warehouse_loot[SHIELD] = 1
	seeded.materials[&"core:material/wood"] = 3
	seeded.prototype_gold = 7
	_check(_player._commit(seeded) and _player.get_warehouse_snapshot().total_weight_grams == 1200, "准备已有仓库与旧余额")
	var invalid_cases := [
		Settlement.new(1, "撤离失败"),
		Settlement.new(1, "", {&"core:loot/not_exist": 1}),
		Settlement.new(1, "", {SHIELD: 0}),
		Settlement.new(1, "", {SHIELD: -1}),
		Settlement.new(1, "", {SHIELD: 1.5}),
		Settlement.new(1, "", {SHIELD: "2"}),
		Settlement.new(1, "", {SHIELD: Profile.MAX_COUNT}),
		Settlement.new(0, "", {HAMMER: 1}),
	]
	for bad in invalid_cases:
		_check(not _player.commit_extraction(bad), "拒绝非法结算 " + str(bad.loot_quantities))
	_check(
		_player.was_expedition_active() and _player.get_warehouse_snapshot().total_weight_grams == 1200,
		"非法结算不改变仓库与标记"
	)
	_block_write()
	_check(not _player.commit_extraction(result), "拒绝保存失败的结算")
	_check(
		_player.was_expedition_active() and _player.get_warehouse_snapshot().total_weight_grams == 1200,
		"保存失败无部分入账"
	)
	_unblock_write()
	_check(_player.commit_extraction(result), "重试结算")
	_check(not _player.commit_extraction(result), "拒绝重复入账")
	var after := _player.get_warehouse_snapshot()
	_check(
		after.total_weight_grams == 4350 and _item_quantity(after, SHIELD) == 3
		and _item_quantity(after, HAMMER) == 1,
		"只并入箱内 3 件共 3150 g"
	)
	_check(_player.get_material_balances() == {"wood": 3, "iron": 0, "steel": 0, "gold": 7}, "材料与旧黄金不变")
	_check(_reload() and not _player.was_expedition_active(), "结束标记重载")
	_check(_player.get_warehouse_snapshot().total_weight_grams == 4350, "入库结果重载")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path)).modules_data.player_profile
	_check(
		raw.schema_version == 3 and raw.has("warehouse_loot") and raw.warehouse_limit_grams == 10000
		and raw.has("warehouse_consumables") and raw.has("backpack_consumables") and raw.has("quick_slots"),
		"v3 存档字段"
	)
	_check(
		raw.warehouse_loot.get(String(SHIELD)) == 3 and raw.warehouse_loot.get(String(HAMMER)) == 1
		and raw.materials.has("core:material/wood") and raw.materials.size() == 1
		and raw.prototype_gold == 7,
		"战利品入库且旧黄金独立保留"
	)

	# 合法超重仍完整入库并清除标记；新出征与再次置标记受超重限制。
	var overweight: Profile = _player._module.current.clone()
	overweight.warehouse_loot.clear()
	overweight.warehouse_loot[SHIELD] = 8
	overweight.warehouse_loot[BOWL] = 2
	_check(_player._commit(overweight), "准备超重结算样本")
	_check(_player.save_with_expedition_marker(true), "超重样本进入活动标记")
	var heavy := Settlement.new(2, "", {SHIELD: 2, HAMMER: 1})
	_check(_player.commit_extraction(heavy), "允许合法超重入库")
	var heavy_snapshot := _player.get_warehouse_snapshot()
	_check(
		heavy_snapshot.total_weight_grams == 13050 and heavy_snapshot.overweight_grams == 3050
		and _item_quantity(heavy_snapshot, SHIELD) == 10 and _item_quantity(heavy_snapshot, HAMMER) == 1,
		"超重入库件数与重量完整"
	)
	_check(_player.get_expedition_block_reason().contains("3050") and _player.prepare_expedition() == null, "超重阻止新出征")
	_check(not _player.save_with_expedition_marker(true), "超重阻止再次置活动标记")
	_check(_reload() and _player.get_warehouse_snapshot().total_weight_grams == 13050, "超重入库重载")
	_check(not _player.was_expedition_active(), "超重入库后标记已清除")
	var restored: Profile = _player._module.current.clone()
	restored.warehouse_loot.clear()
	restored.warehouse_loot[SHIELD] = 1
	_check(_player._commit(restored), "恢复正常仓库样本供后续用例")

# 同时检查坏档原文保护、模板缺失和保留原内存。
func _test_invalid() -> void:
	var original := FileAccess.get_file_as_string(_path)
	var old := _player.get_weapon_snapshot().unique_id
	for field in ["json", "version", "old", "material", "uid", "template", "duplicate"]:
		var data: Dictionary = JSON.parse_string(original)
		var profile: Dictionary = data.modules_data.player_profile
		var cards: Array = profile.owned_weapons[0].combat_deck.cards
		match field:
			"version": profile.schema_version = 99
			"old": data = {"metadata": {}, "modules_data": {"player_cards": {"schema_version": 5}}}
			"material": profile.materials["unavailable:material/ore"] = 1
			"uid": cards[0].erase("unique_id")
			"template": cards[0].card_id = 99999999
			"duplicate": cards[1].unique_id = cards[0].unique_id
		var bad := "{" if field == "json" else JSON.stringify(data)
		_write(bad)
		_check(not _storage.load_slot(_slot), "拒绝 " + field)
		_check(_player.get_weapon_snapshot().unique_id == old and FileAccess.get_file_as_string(_path) == bad, "不覆盖 " + field)
	_check(not _player.save_with_expedition_marker(true), "拒绝覆盖外部改动")
	_write(original)
	_check(_reload(), "恢复有效档")
	_check(_player.save_with_expedition_marker(true), "生成恢复副本")
	_check(DirAccess.remove_absolute(_path) == OK and _reload(), "主档缺失时恢复")
	_check(not _player.was_expedition_active(), "恢复上一份已提交状态")
	_check(_player.save_with_expedition_marker(false), "恢复后重新提交")

# 空装备是有效基地状态，不能自动补发初始武器。
func _test_empty() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))
	data.modules_data.player_profile.owned_weapons = []
	data.modules_data.player_profile.current_weapon_uid = ""
	_write(JSON.stringify(data))
	_check(_reload() and _player.get_weapon_snapshot() == null, "无武器重载")
	_check(_player.prepare_expedition() == null, "空装备不能出征")
	var rack := _player.get_weapon_rack_snapshot()
	_check(
		rack != null and rack.equipped_weapon == null and rack.rack_weapons.is_empty()
		and rack.rack_used == 0 and rack.total_owned == 0 and rack.rack_capacity == 4
		and rack.can_accept_weapon and not rack.can_equip,
		"零武器武器架快照为空且不伪造装备、允许未来接收第一把"
	)
	_check(_player.get_expedition_block_reason().contains("没有可用武器"), "零武器给出无可用武器阻止原因")
	var prep := _player.get_expedition_preparation_snapshot()
	_check(prep != null and not prep.can_depart and prep.block_reason == _player.get_expedition_block_reason(), "零武器出征摘要禁止出征且原因一致")
	_check(_reload() and _player.get_weapon_snapshot() == null, "零武器再次读档仍不补发武器")


# 第 06 批武器架底层：容量、同型号多实例、换装事务、任意武器双牌组移牌、保存恢复与 Entry 边界。
func _test_weapon_rack() -> void:
	_test_rack_initial_and_multi()
	_test_rack_equip_transactions()
	_test_rack_transfer_any_weapon()
	_test_rack_cross_model_and_save_compat()
	_test_rack_entry_boundary()
	# 归还单武器干净基线供后续空武器测试。
	_commit_single_default_profile()


func _weapon_template(id_value: int = 3001) -> WeaponData:
	return root.get_node("AllWeaponData").get_weapon(id_value) as WeaponData


func _new_formal_weapon() -> Weapon:
	return Weapon.create_starting(_weapon_template(3001), root.get_node("AllCardData").get_cards())


func _make_rack_candidate(weapons_list: Array, current_uid: String) -> Profile:
	var candidate: Profile = Profile.new()
	candidate.warehouse_limit_grams = CONFIG.initial_warehouse_limit_grams
	for w in weapons_list:
		candidate.owned_weapons.append(w)
	candidate.current_weapon_uid = current_uid
	return candidate


func _seed_rack_weapons(count: int) -> Array[String]:
	var list: Array = []
	var uids: Array[String] = []
	for i in count:
		var w := _new_formal_weapon()
		list.append(w)
		uids.append(w.unique_id)
	_check(_player._commit(_make_rack_candidate(list, uids[0] if not uids.is_empty() else "")), "写入 %d 把武器的隔离候选档" % count)
	return uids


func _uid_list(weapons_list: Array) -> Array:
	var out: Array = []
	for w in weapons_list:
		out.append(w.unique_id if w != null else "")
	return out


func _deck_uids(deck: CardContainer) -> Array:
	var out: Array = []
	for card in deck.get_cards():
		out.append(card.unique_id)
	return out


func _all_cards_signature(profile: Profile) -> Dictionary:
	var out := {}
	for w in profile.owned_weapons:
		out[w.unique_id] = {
			"weapon_id": w.weapon_id,
			"combat": _deck_uids(w.combat_deck),
			"reserve": _deck_uids(w.reserve_deck),
			"raw": w.to_dictionary(),
		}
	return out


func _check_rack_reject_unchanged(before_dict: Dictionary, before_rev: int, label: String) -> void:
	_check(_all_cards_signature(_player._module.current) == before_dict and int(_player._revision) == before_rev, label + "：正式模型与 revision 不变")


func _test_rack_initial_and_multi() -> void:
	# A. 初始单武器状态：装备不占架位、上限 4、最大持有 5、初始牌组不重建。
	_commit_single_default_profile()
	var initial_model: Profile = _player._module.current
	var initial_sig := _all_cards_signature(initial_model)
	var file_initial := FileAccess.get_file_as_string(_path)
	var snap := _player.get_weapon_rack_snapshot()
	_check(
		snap != null and snap.rack_capacity == 4 and snap.max_owned == 5 and snap.rack_used == 0
		and snap.total_owned == 1 and snap.rack_weapons.is_empty() and snap.equipped_weapon != null
		and snap.equipped_weapon.is_equipped and snap.equipped_weapon.weapon_uid == initial_model.current_weapon_uid,
		"06A-A 初始装备不占架位且容量上限 4/总上限 5"
	)
	_check(snap.can_equip and snap.can_accept_weapon and _player.get_weapon_rack_capacity() == 4 and _player.can_accept_weapon(), "06A-A 初始允许换装与接收")
	_check(_all_cards_signature(_player._module.current) == initial_sig and FileAccess.get_file_as_string(_path) == file_initial, "06A-A 快照查询不重建牌组也不写盘")
	var profile_probe := Profile.new()
	_check(profile_probe.get_weapon_by_uid("x") == null and profile_probe.get_weapon_rack_used() == 0 and profile_probe.get_weapon_rack_capacity() == 4 and profile_probe.can_accept_weapon(), "06A-A 零武器 Profile 容量方法")

	# B. 同型号多实例并存：UID/卡牌 UID 唯一、显示编号稳定、快照副本独立。
	var uids := _seed_rack_weapons(3)
	var multi := _player.get_weapon_rack_snapshot()
	_check(multi != null and multi.total_owned == 3 and multi.rack_used == 2 and multi.current_weapon_uid == uids[0] and multi.equipped_weapon.weapon_uid == uids[0] and multi.rack_weapons.size() == 2, "06A-B 3 把同型号武器装备 1 架位占 2")
	var seen_w := {}
	var seen_c := {}
	var all_unique := true
	for w in _player._module.current.owned_weapons:
		if seen_w.has(w.unique_id):
			all_unique = false
		seen_w[w.unique_id] = true
		for c in w.combat_deck.get_cards() + w.reserve_deck.get_cards():
			if seen_c.has(c.unique_id):
				all_unique = false
			seen_c[c.unique_id] = true
	_check(all_unique and multi.rack_weapons[0].weapon_id == 3001 and multi.rack_weapons[0].display_label.ends_with("02") and multi.equipped_weapon.display_label.ends_with("01"), "06A-B 同型号实例及全部卡牌 UID 唯一且编号按持有顺序稳定")
	var fetched := _player.get_owned_weapon_snapshot(uids[1])
	_check(fetched != null and fetched.unique_id == uids[1] and fetched.to_dictionary() == _player._module.current.get_weapon_by_uid(uids[1]).to_dictionary(), "06A-B 按 UID 获取未装备武器独立快照")
	var model_sig_before_mutation := _all_cards_signature(_player._module.current)
	if fetched != null and fetched.combat_deck.get_cards().size() > 0:
		fetched.combat_deck.transfer_to(fetched.reserve_deck, fetched.combat_deck.get_cards()[0].unique_id)
		fetched.unique_id = "mutated_outside"
	_check(_all_cards_signature(_player._module.current) == model_sig_before_mutation, "06A-B 修改查询快照不污染真实武器与牌组")
	_check(_player.get_owned_weapon_snapshot("not_owned") == null and _player.get_owned_weapon_snapshot("") == null, "06A-B 非法或非持有 UID 查询返回 null")


func _check_equip_rejected(req: Variant, label: String) -> void:
	var model_ref: Profile = _player._module.current
	var rev_before := int(_player._revision)
	var file_before := FileAccess.get_file_as_string(_path)
	var current_before: String = _player._module.current.current_weapon_uid
	var result := _player.equip_weapon(req)
	_check(
		not result.success and result.error != "" and result.snapshot != null
		and result.snapshot.current_weapon_uid == current_before,
		label + "：拒绝并返回原因与最新快照"
	)
	_check(
		_player._module.current == model_ref and _module_uid() == current_before
		and int(_player._revision) == rev_before and FileAccess.get_file_as_string(_path) == file_before
		and _player._module.staged == null,
		label + "：内存、装备、revision 与磁盘文件不变"
	)


func _module_uid() -> String:
	return String(_player._module.current.current_weapon_uid)


func _test_rack_equip_transactions() -> void:
	var uids := _seed_rack_weapons(5)
	var full_snap := _player.get_weapon_rack_snapshot()
	_check(full_snap != null and full_snap.rack_used == 4 and full_snap.rack_capacity == 4 and full_snap.total_owned == 5 and not full_snap.can_accept_weapon and not _player.can_accept_weapon(), "06A-C 满架 4/4 时禁止新增接收")
	var order_before := _uid_list(_player._module.current.owned_weapons)
	var sig_before := _all_cards_signature(_player._module.current)
	var file_before := FileAccess.get_file_as_string(_path)
	# 选择与查询不改变装备也不写盘。
	_player.get_owned_weapon_snapshot(uids[2])
	_player.get_weapon_rack_snapshot()
	_check(_module_uid() == uids[0] and FileAccess.get_file_as_string(_path) == file_before, "06A-C 查看其他武器不自动装备且不保存")

	# 满架直接换装成功，不改武器数量、实例 UID、牌组内容与持有顺序。
	var rev_before := int(_player._revision)
	var equip_res := _player.equip_weapon(RackContracts.WeaponEquipRequest.new(uids[2], uids[0], rev_before))
	_check(
		equip_res.success and equip_res.error == "" and equip_res.snapshot != null
		and equip_res.snapshot.current_weapon_uid == uids[2] and equip_res.snapshot.equipped_weapon != null
		and equip_res.snapshot.equipped_weapon.weapon_uid == uids[2]
		and equip_res.snapshot.rack_used == 4 and equip_res.snapshot.rack_weapons.size() == 4
		and equip_res.snapshot.total_owned == 5 and equip_res.snapshot.revision == rev_before + 1,
		"06A-C 满架换装成功且架位统计正确、revision 递增"
	)
	_check(equip_res.snapshot != null and equip_res.snapshot.find_weapon_info(uids[0]) != null and equip_res.snapshot.equipped_weapon.display_index == 3 and equip_res.snapshot.find_weapon_info(uids[0]).display_index == 1, "06A-C 换装后同型号显示编号不变")
	_check(_uid_list(_player._module.current.owned_weapons) == order_before and _all_cards_signature(_player._module.current) == sig_before, "06A-C 换装不改武器实例顺序、牌组与卡牌 UID")
	_check(FileAccess.get_file_as_string(_path) != file_before, "06A-C 换装成功立即写盘")
	_check(_reload() and _module_uid() == uids[2] and _all_cards_signature(_player._module.current) == sig_before, "06A-C 换装重读档保留装备与全部实例")

	_check_equip_rejected(null, "06A-C 空请求")
	_check_equip_rejected(RackContracts.WeaponEquipRequest.new("missing_uid", uids[2], int(_player._revision)), "06A-C 非法目标 UID")
	_check_equip_rejected(RackContracts.WeaponEquipRequest.new("", uids[2], int(_player._revision)), "06A-C 空目标 UID")
	_check_equip_rejected(RackContracts.WeaponEquipRequest.new(uids[2], uids[2], int(_player._revision)), "06A-C 重复装备当前武器")
	_check_equip_rejected(RackContracts.WeaponEquipRequest.new(uids[3], "wrong_expected_uid", int(_player._revision)), "06A-C 原装备 UID 不匹配")
	_check_equip_rejected(RackContracts.WeaponEquipRequest.new(uids[3], uids[2], int(_player._revision) - 1), "06A-C 旧 revision 请求")

	# 活动远征期间拒绝换装。
	_check(_player.save_with_expedition_marker(true), "06A-C 准备活动远征标记")
	var active_snap := _player.get_weapon_rack_snapshot()
	_check(active_snap != null and not active_snap.can_equip and active_snap.block_reason.contains("远征"), "06A-C 活动远征快照 can_equip=false 且说明原因")
	_check_equip_rejected(RackContracts.WeaponEquipRequest.new(uids[3], uids[2], int(_player._revision)), "06A-C 活动远征禁止换装")
	_check(_player.save_with_expedition_marker(false), "06A-C 清除活动远征标记")

	# 保存失败原装备与文件保留，解除故障后原请求可原地重试。
	var retry_req := RackContracts.WeaponEquipRequest.new(uids[3], uids[2], int(_player._revision))
	var model_ref: Profile = _player._module.current
	var fail_rev := int(_player._revision)
	var fail_file := FileAccess.get_file_as_string(_path)
	_block_write()
	var failed := _player.equip_weapon(retry_req)
	_check(not failed.success and failed.error.contains("保存失败") and failed.snapshot != null and failed.snapshot.current_weapon_uid == uids[2], "06A-C 写盘失败返回保存失败原因")
	_check(_player._module.current == model_ref and _module_uid() == uids[2] and _player._module.staged == null and int(_player._revision) == fail_rev and FileAccess.get_file_as_string(_path) == fail_file, "06A-C 写盘失败原模型对象/装备/revision/磁盘不变")
	_unblock_write()
	var retried := _player.equip_weapon(retry_req)
	_check(retried.success and _module_uid() == uids[3], "06A-C 解除写盘故障后原请求重试成功")

	# save_started 重入拒绝：staged 事务期间内层换装被拒绝且不改变内层观察快照。
	var ctx := {"calls": 0, "inner_success": true, "inner_can_equip": true}
	_storage.save_started.connect(_on_rack_equip_reentry_probe.bind(ctx), CONNECT_ONE_SHOT)
	var outer := _player.equip_weapon(RackContracts.WeaponEquipRequest.new(uids[4], uids[3], int(_player._revision)))
	_check(outer.success and int(ctx["calls"]) == 1 and not bool(ctx["inner_success"]) and not bool(ctx["inner_can_equip"]) and _module_uid() == uids[4], "06A-C 保存事务期间重入换装被拒且外层一次成功")


func _on_rack_equip_reentry_probe(ctx: Dictionary) -> void:
	ctx["calls"] = int(ctx["calls"]) + 1
	var target_uid: String = _player._module.current.owned_weapons[0].unique_id
	var inner := _player.equip_weapon(RackContracts.WeaponEquipRequest.new(target_uid, _module_uid(), int(_player._revision)))
	ctx["inner_success"] = inner.success
	var snap := _player.get_weapon_rack_snapshot()
	ctx["inner_can_equip"] = snap != null and snap.can_equip


func _check_transfer_rejected(request: Variant, label: String) -> void:
	var file_before := FileAccess.get_file_as_string(_path)
	var sig_before := _all_cards_signature(_player._module.current)
	var rev_before := int(_player._revision)
	var result := _player.transfer_card(request)
	_check(not result.success and result.weapon == null and result.error != "" and result.revision == rev_before, label + "：返回失败原因且无武器副本")
	_check(
		_all_cards_signature(_player._module.current) == sig_before
		and int(_player._revision) == rev_before and FileAccess.get_file_as_string(_path) == file_before,
		label + "：牌组、revision 与磁盘文件不变"
	)


func _test_rack_transfer_any_weapon() -> void:
	var uids := _seed_rack_weapons(3)
	var eq_uid := uids[0]
	var unequipped_uid := uids[1]
	var other_uid := uids[2]

	# 当前装备武器正常移牌。
	var c_eq: String = _player._module.current.get_weapon_by_uid(eq_uid).combat_deck.get_cards()[0].unique_id
	var r_eq := _player.transfer_card(Manager.TransferRequest.new(eq_uid, "combat_deck", c_eq, int(_player._revision)))
	_check(r_eq.success and r_eq.weapon != null and r_eq.weapon.unique_id == eq_uid and r_eq.weapon.reserve_deck.find_card(c_eq) != null and r_eq.weapon.combat_deck.get_cards().size() == 19 and r_eq.revision == int(_player._revision), "06A-D 当前装备武器正常移牌并返回该武器副本与新版本")

	# 未装备武器：实战满 20 拒绝备用转入；实战->备用、备用->实战均成功且不改装备。
	_check(_player.get_owned_weapon_snapshot(unequipped_uid).combat_deck.get_cards().size() == 20, "06A-D 未装备武器初始实战 20 张")
	var r_reserve_uid: String = _player.get_owned_weapon_snapshot(unequipped_uid).reserve_deck.get_cards()[0].unique_id
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "reserve_deck", r_reserve_uid, int(_player._revision)), "06A-D 未装备武器实战满 20 容量拒绝")

	var eq_before: Dictionary = _player.get_weapon_snapshot().to_dictionary()
	var other_before: Dictionary = _player.get_owned_weapon_snapshot(other_uid).to_dictionary()
	var c_move: String = _player.get_owned_weapon_snapshot(unequipped_uid).combat_deck.get_cards()[0].unique_id
	var m1 := _player.transfer_card(Manager.TransferRequest.new(unequipped_uid, "combat_deck", c_move, int(_player._revision)))
	_check(
		m1.success and m1.weapon != null and m1.weapon.unique_id == unequipped_uid
		and m1.weapon.combat_deck.get_cards().size() == 19 and m1.weapon.reserve_deck.get_cards().size() == 11
		and m1.weapon.reserve_deck.get_cards().back().unique_id == c_move
		and m1.revision == int(_player._revision),
		"06A-D 未装备武器实战移备用成功、末尾追加、UID 不变、返回被编辑武器"
	)
	var moved_card_clone: CardInstance = m1.weapon.reserve_deck.find_card(c_move) if m1.weapon != null else null
	_check(moved_card_clone != null and moved_card_clone.container_ref != null and moved_card_clone.container_ref.get_ref() == m1.weapon.reserve_deck, "06A-D 返回副本中卡牌容器归属一致")

	# 备用移回实战，追加到实战末尾。
	var m2 := _player.transfer_card(Manager.TransferRequest.new(unequipped_uid, "reserve_deck", c_move, int(_player._revision)))
	_check(m2.success and m2.weapon != null and m2.weapon.unique_id == unequipped_uid and m2.weapon.combat_deck.get_cards().size() == 20 and m2.weapon.combat_deck.get_cards().back().unique_id == c_move and m2.weapon.reserve_deck.get_cards().size() == 10, "06A-D 备用移回实战成功且追加到末尾")

	# 把 c_move 移到备用后，再把原备用另一张 r_move 移入实战，制造与初始不同的可核对顺序。
	_check(_player.transfer_card(Manager.TransferRequest.new(unequipped_uid, "combat_deck", c_move, int(_player._revision))).success, "06A-D 再次移出实战卡到备用")
	var r_move: String = _player.get_owned_weapon_snapshot(unequipped_uid).reserve_deck.get_cards()[0].unique_id
	_check(r_move != c_move and _player.transfer_card(Manager.TransferRequest.new(unequipped_uid, "reserve_deck", r_move, int(_player._revision))).success, "06A-D 备用另一张卡移入实战")

	_check(_module_uid() == eq_uid and _player.get_weapon_snapshot().to_dictionary() == eq_before, "06A-D 编辑未装备武器不改变当前装备及其牌组")
	_check(_player.get_owned_weapon_snapshot(other_uid).to_dictionary() == other_before, "06A-D 编辑未装备武器不影响其他武器牌组")
	var expected_w1: Dictionary = _player._module.current.get_weapon_by_uid(unequipped_uid).to_dictionary()
	_check(_reload(), "06A-D 移牌后卸载重读档")
	_check(_player.get_owned_weapon_snapshot(unequipped_uid).to_dictionary() == expected_w1 and _module_uid() == eq_uid, "06A-D 重读后未装备武器双牌组顺序、卡牌 UID 与装备状态一致")

	# 同型号跨实例转牌、错来源牌组、伪造来源/卡牌/武器/版本均拒绝。
	var card_in_eq: String = _player.get_weapon_snapshot().combat_deck.get_cards()[0].unique_id
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "combat_deck", card_in_eq, int(_player._revision)), "06A-D 同型号武器跨实例转牌（用其他武器装备卡）")
	var unequipped_card_uid: String = _player.get_owned_weapon_snapshot(unequipped_uid).combat_deck.get_cards()[0].unique_id
	_check_transfer_rejected(Manager.TransferRequest.new(eq_uid, "combat_deck", unequipped_card_uid, int(_player._revision)), "06A-D 同型号武器跨实例转牌（用装备武器身份套他牌）")
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "reserve_deck", unequipped_card_uid, int(_player._revision)), "06A-D 卡牌不在指定来源牌组拒绝")
	for fake_source in ["bag", "weapon_rack", "", "COMBAT_DECK", "reserve"]:
		_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, fake_source, unequipped_card_uid, int(_player._revision)), "06A-D 伪造来源牌组 " + fake_source)
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "combat_deck", "forged_card_uid", int(_player._revision)), "06A-D 伪造卡牌 UID")
	_check_transfer_rejected(Manager.TransferRequest.new("forged_weapon_uid", "combat_deck", unequipped_card_uid, int(_player._revision)), "06A-D 非持有武器 UID")
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "combat_deck", unequipped_card_uid, int(_player._revision) - 1), "06A-D 过期 revision 拒绝")
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "combat_deck", unequipped_card_uid), "06A-D 未提供 revision（默认 -1）拒绝")

	# 活动远征期间禁止基地移牌。
	_check(_player.save_with_expedition_marker(true), "06A-D 开启活动标记")
	_check_transfer_rejected(Manager.TransferRequest.new(unequipped_uid, "combat_deck", unequipped_card_uid, int(_player._revision)), "06A-D 活动远征期间拒绝基地移牌")
	_check(_player.save_with_expedition_marker(false), "06A-D 关闭活动标记")

	# 写盘失败原牌组保持完整，解除故障后原地重试成功。
	var w1_model_before: Dictionary = _player._module.current.get_weapon_by_uid(unequipped_uid).to_dictionary()
	var model_ref: Profile = _player._module.current
	var fail_rev := int(_player._revision)
	var fail_file := FileAccess.get_file_as_string(_path)
	_block_write()
	var failed := _player.transfer_card(Manager.TransferRequest.new(unequipped_uid, "combat_deck", unequipped_card_uid, fail_rev))
	_check(not failed.success and failed.weapon == null and failed.error != "", "06A-D 写盘失败移牌返回失败")
	_check(_player._module.current == model_ref and _player._module.current.get_weapon_by_uid(unequipped_uid).to_dictionary() == w1_model_before and _player._module.staged == null and int(_player._revision) == fail_rev and FileAccess.get_file_as_string(_path) == fail_file, "06A-D 写盘失败内存对象/双牌组/revision/磁盘完整回滚")
	_unblock_write()
	var retry_ok := _player.transfer_card(Manager.TransferRequest.new(unequipped_uid, "combat_deck", unequipped_card_uid, fail_rev))
	_check(retry_ok.success and retry_ok.weapon != null and retry_ok.weapon.unique_id == unequipped_uid and retry_ok.revision == fail_rev + 1, "06A-D 写盘恢复后原请求重试成功且返回被编辑武器")

	# 允许把某把未装备武器的实战牌组调为 0 张，并保存成功。
	var empty_w := _player.get_owned_weapon_snapshot(other_uid)
	for card in empty_w.combat_deck.get_cards():
		var tr := _player.transfer_card(Manager.TransferRequest.new(other_uid, "combat_deck", card.unique_id, int(_player._revision)))
		_check(tr.success and tr.weapon != null and tr.weapon.unique_id == other_uid, "06A-D 调空实战牌组单步成功 " + card.unique_id)
	var emptied := _player.get_owned_weapon_snapshot(other_uid)
	_check(emptied.combat_deck.get_cards().is_empty() and emptied.reserve_deck.get_cards().size() == 30 and _module_uid() == eq_uid, "06A-D 武器架内允许将实战牌组调空且不自动补牌")


func _test_rack_cross_model_and_save_compat() -> void:
	# 不同型号武器跨实例转牌拒绝（在独立测试模板与独立 Manager 内验证，不污染正式武器目录）。
	var other_tpl := WeaponDataRes.new()
	other_tpl.id = 3002
	other_tpl.name = "测试异型武器"
	other_tpl.starting_combat_deck_card_ids = Array([1001, 1002, 1003, 1004, 1005], TYPE_INT, "", null)
	other_tpl.starting_reserve_deck_card_ids = Array([2001, 2002], TYPE_INT, "", null)
	var cards_dict: Dictionary = root.get_node("AllCardData").get_cards()
	_check(cards_dict.has(1001) and cards_dict.has(2001), "06A-E 测试用正式卡牌模板存在")
	var weapons_dict: Dictionary = root.get_node("AllWeaponData").get_weapons()
	weapons_dict[3002] = other_tpl
	var st := Storage.new()
	root.add_child(st)
	var mgr: Manager = Manager.new(st, cards_dict, weapons_dict, _loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, _consumable_defs, _base_recipes)
	var extra_slot := "loadout_rack_cross_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	mgr._slot_id = extra_slot
	var extra_path: String = Storage.SAVE_DIR + extra_slot + ".json"
	_extra_craft_paths.append(extra_path)
	_extra_craft_cleanups.append(func() -> void:
		if is_instance_valid(st):
			st.unload_current_save()
			st.delete_save(extra_slot)
		for suffix in ["", ".tmp", ".bak"]:
			var target: String = extra_path + String(suffix)
			if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
				DirAccess.remove_absolute(target)
		if is_instance_valid(st):
			st.free()
	)
	var cross_opened: bool = mgr.open_profile(CONFIG)
	_check(cross_opened, "06A-E 异型号附加 Manager 建档")
	if cross_opened:
		var base_w: Weapon = mgr._module.current.get_current_weapon()
		var other_w := Weapon.create_starting(other_tpl, cards_dict)
		var same_w := _new_formal_weapon()
		var cand: Profile = mgr._module.current.clone()
		cand.owned_weapons.append(other_w)
		cand.owned_weapons.append(same_w)
		_check(mgr._commit(cand), "06A-E 提交长/异型/同型三把测试武器")
		var cross_a := mgr.transfer_card(Manager.TransferRequest.new(base_w.unique_id, "combat_deck", other_w.combat_deck.get_cards()[0].unique_id, int(mgr._revision)))
		var cross_b := mgr.transfer_card(Manager.TransferRequest.new(other_w.unique_id, "combat_deck", base_w.combat_deck.get_cards()[0].unique_id, int(mgr._revision)))
		var cross_same := mgr.transfer_card(Manager.TransferRequest.new(base_w.unique_id, "combat_deck", same_w.combat_deck.get_cards()[0].unique_id, int(mgr._revision)))
		_check(cross_a.weapon == null and cross_b.weapon == null and cross_same.weapon == null, "06A-E 不同型号与同型号跨实例转牌全部拒绝")
		st.unload_current_save()
		_check(mgr.open_profile(CONFIG) and mgr.get_weapon_rack_snapshot().total_owned == 3, "06A-E 多型号武器独立实例读档完整")

	# 历史超容量存档（6 把 > 初始 5）正常读取、保留全部武器、允许直接换装但拒绝新增接收。
	var six_uids := _seed_rack_weapons(6)
	_check(_reload() and _player.get_weapon_rack_snapshot().total_owned == 6, "06A-E 超容量旧档 6 把武器正常读档不拒绝")
	var over_snap := _player.get_weapon_rack_snapshot()
	_check(over_snap != null and over_snap.rack_used == 5 and over_snap.rack_capacity == 4 and not over_snap.can_accept_weapon and over_snap.can_equip and not _player.can_accept_weapon(), "06A-E 超容量旧档限制新增但允许换装")
	var over_equip := _player.equip_weapon(RackContracts.WeaponEquipRequest.new(six_uids[4], six_uids[0], int(_player._revision)))
	_check(over_equip.success and over_equip.snapshot != null and over_equip.snapshot.total_owned == 6 and over_equip.snapshot.rack_used == 5, "06A-E 超容量状态下换装不删不截断武器")
	_check(_reload() and _player.get_weapon_rack_snapshot().total_owned == 6 and _uid_list(_player._module.current.owned_weapons) == six_uids, "06A-E 超容量 6 把重读档全部保留")

	# 存档 schema 仍为 v3、format_version 1，无新增武器架字段；v2 多武器旧档迁移保留实例与牌组。
	var env: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))
	_check(int(env.get("format_version", 0)) == 1 and int(env.modules_data.player_profile.get("schema_version", 0)) == 3, "06A-E format_version=1 与 player_profile schema=3 不变")
	var expected_keys: Array = ["backpack_consumables", "carried_limit_grams", "current_weapon_uid", "expedition_was_active", "materials", "owned_weapons", "prototype_gold", "quick_slots", "schema_version", "soul", "storage_limit_grams", "warehouse_consumables", "warehouse_limit_grams", "warehouse_loot"]
	var actual_keys: Array = env.modules_data.player_profile.keys()
	actual_keys.sort()
	expected_keys.sort()
	_check(actual_keys == expected_keys, "06A-E 存档 JSON 键集合未新增武器架字段")

	var v2_env: Dictionary = env.duplicate(true)
	var v2_mod: Dictionary = v2_env.modules_data.player_profile
	v2_mod["schema_version"] = 2
	v2_mod.erase("warehouse_consumables")
	v2_mod.erase("backpack_consumables")
	v2_mod.erase("quick_slots")
	_storage.unload_current_save()
	_write(JSON.stringify(v2_env))
	var v2_text := FileAccess.get_file_as_string(_path)
	_check(_player.open_profile(CONFIG) and _all_cards_signature(_player._module.current) == _all_cards_signature_from_env(v2_env), "06A-E v2 多武器旧档迁移保留全部武器与牌组")
	_check(_module_uid() == six_uids[4] and FileAccess.get_file_as_string(_path) == v2_text, "06A-E v2 迁移后当前装备不变且不立即写盘")
	_check(_reload() and _player.get_weapon_rack_snapshot().total_owned == 6, "06A-E v2 迁移后下次正常保存与读档稳定")

	# 旧活动远征存档存在空实战牌组：恢复兼容、不补卡、不清标记、不销毁存档。
	var recovery_w := _new_formal_weapon()
	for card in recovery_w.combat_deck.get_cards():
		recovery_w.combat_deck.transfer_to(recovery_w.reserve_deck, card.unique_id)
	var recovery_profile := _make_rack_candidate([recovery_w], recovery_w.unique_id)
	recovery_profile.expedition_was_active = true
	_check(_player._commit(recovery_profile), "06A-E 提交活动标记 + 0 张实战牌旧状态")
	var recovery_file := FileAccess.get_file_as_string(_path)
	_check(_reload() and _player.was_expedition_active(), "06A-E 重读活动存档保留活动标记")
	var recovery_deck: Weapon = _player.get_weapon_snapshot()
	_check(recovery_deck != null and recovery_deck.combat_deck.get_cards().is_empty() and recovery_deck.reserve_deck.get_cards().size() == 30, "06A-E 活动存档空实战牌组不被自动补牌")
	var recovery_req := _player.prepare_expedition()
	_check(recovery_req != null and recovery_req.source_weapon.combat_deck.get_cards().is_empty(), "06A-E 新出征限制不拦截活动远征恢复 prepare")
	_check(_player.save_with_expedition_marker(true) and FileAccess.file_exists(_path), "06A-E 活动恢复路径可重复保存 active 且不销毁存档")
	_check(_player.save_with_expedition_marker(false), "06A-E 清理恢复活动标记")


func _all_cards_signature_from_env(env: Dictionary) -> Dictionary:
	var out := {}
	for raw in env.modules_data.player_profile.owned_weapons:
		var combat_ids: Array = []
		var reserve_ids: Array = []
		for c in raw.combat_deck.cards:
			combat_ids.append(String(c.unique_id))
		for c in raw.reserve_deck.cards:
			reserve_ids.append(String(c.unique_id))
		out[String(raw.unique_id)] = {
			"weapon_id": int(raw.weapon_id),
			"combat": combat_ids,
			"reserve": reserve_ids,
		}
	# 与 _all_cards_signature 比较公共子集。
	var model_sig := _all_cards_signature(_player._module.current)
	if model_sig.size() != out.size():
		return {}
	for key in out:
		if not model_sig.has(key) or model_sig[key]["weapon_id"] != out[key]["weapon_id"] or model_sig[key]["combat"] != out[key]["combat"] or model_sig[key]["reserve"] != out[key]["reserve"]:
			return {}
	return model_sig


func _test_rack_entry_boundary() -> void:
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_manager = entry._manager
	entry._manager = _player
	var uids := _seed_rack_weapons(2)
	var rack_snap: RackContracts.WeaponRackSnapshot = entry.get_weapon_rack_snapshot()
	_check(rack_snap != null and rack_snap.total_owned == 2 and rack_snap.rack_capacity == 4 and entry.get_weapon_rack_capacity() == 4 and entry.can_accept_weapon(), "06A-Entry 武器架快照与容量查询委托")
	_check(entry.get_owned_weapon_snapshot(uids[1]) != null and entry.get_owned_weapon_snapshot(uids[1]).unique_id == uids[1] and entry.get_owned_weapon_snapshot("nope") == null, "06A-Entry 按 UID 查询持有武器副本委托")
	var eq_result: RackContracts.WeaponEquipResult = entry.equip_weapon(RackContracts.WeaponEquipRequest.new(uids[1], uids[0], int(_player._revision)))
	_check(eq_result.success and eq_result.snapshot != null and eq_result.snapshot.current_weapon_uid == uids[1] and entry.get_weapon_snapshot().unique_id == uids[1], "06A-Entry equip_weapon 换装后 get_weapon_snapshot 同步读取新装备")
	var card_uid: String = entry.get_owned_weapon_snapshot(uids[1]).combat_deck.get_cards()[0].unique_id
	var tr: Manager.TransferResult = entry.transfer_card(Manager.TransferRequest.new(uids[1], "combat_deck", card_uid, int(_player._revision)))
	_check(tr.success and tr.weapon != null and tr.weapon.unique_id == uids[1] and _module_uid() == uids[1], "06A-Entry transfer_card 编辑当前装备返回同一武器副本")
	var prep: RackContracts.ExpeditionPreparationSnapshot = entry.get_expedition_preparation_snapshot()
	_check(
		prep != null and prep.current_weapon_uid == uids[1]
		and prep.weapon_name == "testweapon" and tr.weapon != null and prep.combat_count == tr.weapon.combat_deck.get_cards().size()
		and prep.combat_capacity == 20 and prep.reserve_count == tr.weapon.reserve_deck.get_cards().size()
		and prep.consumable_capacity == 8 and prep.carried_limit_grams == 2000 and prep.storage_limit_grams == 5000
		and prep.can_depart and prep.block_reason == "" and prep.revision == int(_player._revision),
		"06A-Entry 出征准备摘要数值与同一正式状态一致"
	)
	_check(not entry.equip_weapon(null).success, "06A-Entry 拒绝 null 换装请求")

	entry._manager = null
	_check(
		entry.get_weapon_rack_snapshot() == null and entry.get_owned_weapon_snapshot(uids[0]) == null
		and not entry.equip_weapon(RackContracts.WeaponEquipRequest.new(uids[0], uids[1], 1)).success
		and entry.get_expedition_preparation_snapshot() == null and entry.get_weapon_rack_capacity() == 0
		and not entry.can_accept_weapon(),
		"06A-Entry 无 Manager 时武器架与出征摘要接口安全失败"
	)
	entry._manager = original_manager
	_check(entry._manager == original_manager, "06A-Entry 测试后恢复原 Manager 引用")

	# 出征资格边界：武器异常、1 张实战牌放行、超重仍阻止。
	var model_ref: Profile = _player._module.current
	var broken_uid: Profile = model_ref.clone()
	broken_uid.current_weapon_uid = "dangling_weapon_uid"
	_player._module.current = broken_uid
	_check(_player.get_expedition_block_reason().contains("数据异常") and _player.prepare_expedition() == null and not _player.get_expedition_preparation_snapshot().can_depart, "06A-出征资格 装备 UID 悬空报武器数据异常")
	var broken_struct: Profile = model_ref.clone()
	broken_struct.get_current_weapon().combat_deck.capacity = 25
	_player._module.current = broken_struct
	_check(_player.get_expedition_block_reason().contains("数据异常") and _player.prepare_expedition() == null, "06A-出征资格 武器牌组结构异常阻止出征")
	var heavy_mem: Profile = model_ref.clone()
	heavy_mem.warehouse_loot[SHIELD] = 9
	_player._module.current = heavy_mem
	_check(_player.get_expedition_block_reason().contains("超重") and not _player.get_expedition_preparation_snapshot().can_depart and _player.prepare_expedition() == null, "06A-出征资格 仓库超重仍阻止且摘要原因一致")
	_player._module.current = model_ref
	_check(_player.get_expedition_block_reason() == "" and _player.prepare_expedition() != null, "06A-出征资格 还原正式模型引用后可出征")

	var one_card_w := _new_formal_weapon()
	while one_card_w.combat_deck.get_cards().size() > 1:
		one_card_w.combat_deck.transfer_to(one_card_w.reserve_deck, one_card_w.combat_deck.get_cards()[0].unique_id)
	_check(_player._commit(_make_rack_candidate([one_card_w], one_card_w.unique_id)), "06A-出征资格 提交 1 张实战牌档案")
	_check(_player.get_expedition_block_reason() == "" and _player.prepare_expedition() != null and _player.prepare_expedition().source_weapon.combat_deck.get_cards().size() == 1, "06A-出征资格 实战牌组 1 张允许新出征")


func _commit_single_default_profile() -> bool:
	var w := _new_formal_weapon()
	return _player._commit(_make_rack_candidate([w], w.unique_id if w != null else ""))


# 读取仓库快照里指定完整 ID 的件数，缺失返回零。
func _item_quantity(snapshot: Contracts.WarehouseSnapshot, id: StringName) -> int:
	for item in snapshot.items:
		if item.content_id == id:
			return item.quantity
	return 0

func _req_t(quantities: Dictionary, revision: int) -> ConsumableContracts.ConsumableTransferRequest:
	return ConsumableContracts.ConsumableTransferRequest.new(quantities, revision)

func _req_e(id_value: Variant, slot: Variant, revision: int) -> ConsumableContracts.ConsumableEquipRequest:
	return ConsumableContracts.ConsumableEquipRequest.new(id_value, slot, revision)

func _req_u(slot: Variant, revision: int) -> ConsumableContracts.ConsumableUnequipRequest:
	return ConsumableContracts.ConsumableUnequipRequest.new(slot, revision)

func _req_s(first: Variant, second: Variant, revision: int) -> ConsumableContracts.ConsumableSwapRequest:
	return ConsumableContracts.ConsumableSwapRequest.new(first, second, revision)

# 提取消耗品快照的可比较纯数据指纹（不含 revision）。
func _c_state() -> Dictionary:
	var s = _player.get_consumable_snapshot()
	if s == null:
		return {}
	var wh := {}
	for item in s.warehouse_items:
		wh[item.content_id] = item.quantity
	var bp := {}
	for item in s.backpack_unequipped_items:
		bp[item.content_id] = item.quantity
	var slots: Array = []
	for slot_id in s.slots:
		slots.append(String(slot_id))
	return {"wh": wh, "bp": bp, "slots": slots, "total": s.total_carried_count, "cap": s.capacity}

func _c_rev() -> int:
	var s = _player.get_consumable_snapshot()
	return s.revision if s != null else -1

# 替换隔离档消耗品三个容器用于构造测试前置状态。
func _seed_consumables(wh: Dictionary, unequipped: Dictionary, slots: Array) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_consumables.clear()
	for key in wh:
		candidate.warehouse_consumables[StringName(key)] = int(wh[key])
	candidate.backpack_consumables.clear()
	for key in unequipped:
		candidate.backpack_consumables[StringName(key)] = int(unequipped[key])
	candidate.quick_slots = [&"", &"", &"", &""]
	for i in mini(slots.size(), 4):
		candidate.quick_slots[i] = StringName(slots[i])
	candidate.expedition_was_active = false
	return _player._commit(candidate) and _player.get_consumable_snapshot() != null

func _test_consumables() -> void:
	_test_consumable_gift_once()
	_test_consumable_transfer_and_capacity()
	_test_consumable_slots_rules()
	_test_consumable_persistence_roundtrip()
	_test_consumable_failures_and_rollback()
	_test_consumable_entry_delegation()

# 验收 1、2：新档两支赠品、反复读档/中断/死亡返回/备份恢复均不重复赠送。
func _test_consumable_gift_once() -> void:
	_check(_c_state()["wh"].get(SMALL, 0) == 2 and _c_state()["bp"].is_empty() and _c_state()["total"] == 0, "前序多次重载与 .bak 恢复后赠品仍为 2 且不重复")
	var gift_storage := Storage.new()
	root.add_child(gift_storage)
	var gift_slot := _slot + "_gift"
	var gift_path: String = Storage.SAVE_DIR + gift_slot + ".json"
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(gift_path + suffix):
			_check(false, "赠品测试槽预先被占用")
			gift_storage.free()
			return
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
	var gift_mgr: Manager = Manager.new(
		gift_storage, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(),
		loot_defs, material_defs, CONFIG.initial_warehouse_limit_grams, consumable_defs
	)
	gift_mgr._slot_id = gift_slot
	var small_key := String(SMALL)
	var bad_gifts: Array = [
		{"core:consumable/nope": 1},
		{small_key: 0},
		{small_key: -2},
		{small_key: 1.5},
		{123: 1},
		{small_key: Profile.MAX_COUNT + 1},
		{small_key: "2"},
	]
	for bad in bad_gifts:
		var cfg := NewGameConfig.new()
		cfg.initial_weapon_id = CONFIG.initial_weapon_id
		cfg.initial_warehouse_limit_grams = CONFIG.initial_warehouse_limit_grams
		cfg.initial_warehouse_consumables = bad
		_check(not gift_mgr.open_profile(cfg) and gift_storage.current_slot_id.is_empty(), "非法赠品配置不建槽 %s" % str(bad))
		_check(
			not FileAccess.file_exists(gift_path) and not FileAccess.file_exists(gift_path + ".bak") and not FileAccess.file_exists(gift_path + ".tmp"),
			"非法赠品配置不产生文件"
		)
	_check(gift_mgr.open_profile(CONFIG), "新档成功创建并发放赠品")
	var gs = gift_mgr.get_consumable_snapshot()
	_check(
		gs != null and gs.get_warehouse_quantity(SMALL) == 2 and gs.warehouse_items.size() == 1
		and gs.warehouse_items[0].display_name == "小型血针" and gs.total_carried_count == 0 and gs.capacity == 8
		and gs.backpack_unequipped_items.is_empty() and gs.slots == [&"", &"", &"", &""],
		"新档仓库精确两支小型血针且背包与槽位为空"
	)
	var gws = gift_mgr.get_warehouse_snapshot()
	_check(gws != null and gws.items.is_empty() and gws.total_weight_grams == 0, "赠品不占战利品列表与承重")
	_check(gift_mgr.withdraw_consumables(ConsumableContracts.ConsumableTransferRequest.new({SMALL: 1}, gs.revision)).success, "赠品取出一支到背包")
	for i in 3:
		gift_storage.unload_current_save()
		_check(
			gift_mgr.open_profile(CONFIG) and gift_mgr.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 1
			and gift_mgr.get_consumable_snapshot().get_backpack_total(SMALL) == 1,
			"第 %d 次重载赠品数量不重置不累加" % (i + 1)
		)
	_check(gift_mgr.open_profile(CONFIG) and gift_mgr.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 1, "已打开状态下重复 open_profile 不重发")
	_check(gift_mgr.save_with_expedition_marker(true), "写入远征活动标记")
	gift_storage.unload_current_save()
	_check(gift_mgr.open_profile(CONFIG) and gift_mgr.was_expedition_active(), "中断恢复重开档案")
	_check(gift_mgr.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 1 and gift_mgr.get_consumable_snapshot().get_backpack_total(SMALL) == 1, "中断恢复不重复赠送")
	_check(gift_mgr.save_with_expedition_marker(false), "死亡或调试返回清标记")
	gift_storage.unload_current_save()
	_check(gift_mgr.open_profile(CONFIG) and gift_mgr.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 1, "返回后重载不重复赠送")
	gift_storage.unload_current_save()
	_check(DirAccess.remove_absolute(gift_path) == OK and gift_mgr.open_profile(CONFIG), "主档缺失从 .bak 恢复")
	_check(gift_mgr.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 1 and gift_mgr.get_consumable_snapshot().get_backpack_total(SMALL) == 1, "备份恢复不重新发放赠品")
	gift_storage.unload_current_save()
	gift_storage.delete_save(gift_slot)
	gift_storage.free()
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(gift_path + suffix):
			_check(DirAccess.remove_absolute(gift_path + suffix) == OK, "清理赠品测试槽 " + suffix)
		_check(not FileAccess.file_exists(gift_path + suffix), "赠品测试槽无残留 " + suffix)

# 验收 4、5、9、14：单批/多批转移、8 件边界、槽位计入容量且不重复计数、不占战利品承重。
func _test_consumable_transfer_and_capacity() -> void:
	_check(_seed_consumables({SMALL: 20, MEDIUM: 10}, {}, ["", "", "", ""]), "准备消耗品仓库样本")
	var loot_weight: int = _player.get_warehouse_snapshot().total_weight_grams
	var mat_before := _player.get_material_balances()
	_check(_player.withdraw_consumables(_req_t({SMALL: 3}, _c_rev())).success, "取出单种 3 支")
	_check(_player.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 17 and _player.get_consumable_snapshot().get_backpack_unequipped_quantity(SMALL) == 3, "单种取出仓库与背包数值")
	_check(_player.withdraw_consumables(_req_t({SMALL: 2, MEDIUM: 1}, _c_rev())).success, "混合批量取出成功")
	_check(_player.deposit_consumables(_req_t({SMALL: 4, MEDIUM: 1}, _c_rev())).success, "混合批量存回成功")
	_check(
		_player.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 19
		and _player.get_consumable_snapshot().get_warehouse_quantity(MEDIUM) == 10
		and _player.get_consumable_snapshot().get_backpack_unequipped_quantity(SMALL) == 1
		and _player.get_consumable_snapshot().get_backpack_unequipped_quantity(MEDIUM) == 0
		and not _player._module.current.backpack_consumables.has(MEDIUM)
		and _c_state()["total"] == 1,
		"批量存回后数量与零键清理正确"
	)
	var state_before := _c_state()
	var file_before := FileAccess.get_file_as_string(_path)
	var rev_before := _c_rev()
	_check(not _player.withdraw_consumables(_req_t({SMALL: 2, LARGE: 5}, rev_before)).success, "批量中一种库存不足整批拒绝")
	_check(not _player.deposit_consumables(_req_t({SMALL: 1, MEDIUM: 1}, rev_before)).success, "存回批量中一种未装备不足整批拒绝")
	_check(not _player.withdraw_consumables(_req_t({SMALL: 1, &"core:consumable/missing": 1}, rev_before)).success, "批量含未知 ID 整批拒绝")
	_check(_c_state() == state_before and _c_rev() == rev_before and FileAccess.get_file_as_string(_path) == file_before, "失败批量零部分转移且文件不变")

	_check(_seed_consumables({SMALL: 20, MEDIUM: 20}, {}, ["", "", "", ""]), "重置容量边界样本")
	_check(_player.withdraw_consumables(_req_t({SMALL: 5, MEDIUM: 3}, _c_rev())).success, "恰好携带 8 件成功")
	_check(_c_state()["total"] == 8 and _player.get_consumable_snapshot().capacity == 8, "8 件快照计数与容量上限")
	for extra in [{SMALL: 1}, {SMALL: 1, MEDIUM: 1}]:
		_check(not _player.withdraw_consumables(_req_t(extra, _c_rev())).success, "第 9 件取出被拒绝")
	_check(_c_state()["total"] == 8, "第 9 件拒绝后仍为 8 件")
	for i in 4:
		_check(_player.equip_consumable(_req_e(SMALL, i, _c_rev())).success, "装满四槽小型针 %d" % i)
	var full_slots = _player.get_consumable_snapshot()
	_check(
		full_slots.get_equipped_count(SMALL) == 4 and full_slots.get_backpack_unequipped_quantity(SMALL) == 1
		and full_slots.get_backpack_total(SMALL) == 5 and full_slots.get_backpack_total(MEDIUM) == 3
		and full_slots.total_carried_count == 8,
		"快捷槽计入背包 8 件容量且总量不重复相加"
	)
	_check(not _player.withdraw_consumables(_req_t({SMALL: 1}, _c_rev())).success, "四槽占容量后满 8 再取仍拒绝")

	_check(_seed_consumables({SMALL: 20}, {}, ["", "", "", ""]), "重置纯装备计数样本")
	_check(_player.withdraw_consumables(_req_t({SMALL: 4}, _c_rev())).success, "先取 4 支到背包")
	for i in 4:
		_check(_player.equip_consumable(_req_e(SMALL, i, _c_rev())).success, "装备第 %d 槽" % i)
	_check(_c_state()["total"] == 4 and _player.get_consumable_snapshot().get_backpack_total(SMALL) == 4, "未装备 0 加四槽 1 件总计为 4 而非 8")
	_check(_player.withdraw_consumables(_req_t({SMALL: 4}, _c_rev())).success and _c_state()["total"] == 8, "四槽装备后仍可再取 4 件到 8")
	_check(not _player.withdraw_consumables(_req_t({SMALL: 1}, _c_rev())).success, "满 8 后第 9 件仍拒绝")
	_check(_player.get_warehouse_snapshot().total_weight_grams == loot_weight and _player.get_material_balances() == mat_before, "消耗品存取与装备不改变战利品承重和材料")

# 验收 6、7、8：四槽同种、数量不足拒装、装备/卸下/替换/交换守恒。
func _test_consumable_slots_rules() -> void:
	_check(_seed_consumables({SMALL: 5}, {}, ["", "", "", ""]), "准备单支装备样本")
	_check(_player.withdraw_consumables(_req_t({SMALL: 1}, _c_rev())).success, "只取一支小型针")
	_check(_player.equip_consumable(_req_e(SMALL, 0, _c_rev())).success, "一支装备到槽 0")
	var one_equipped := _c_state()
	_check(not _player.equip_consumable(_req_e(SMALL, 1, _c_rev())).success and _c_state() == one_equipped, "未装备为 0 时不能用已装备那件重复装备槽 1")
	_check(_player.withdraw_consumables(_req_t({SMALL: 3}, _c_rev())).success, "补取 3 支同种针")
	for i in [1, 2, 3]:
		_check(_player.equip_consumable(_req_e(SMALL, i, _c_rev())).success, "同种针装备槽 %d" % i)
	var four_same = _player.get_consumable_snapshot()
	_check(four_same.slots == [SMALL, SMALL, SMALL, SMALL] and four_same.get_equipped_count(SMALL) == 4 and four_same.total_carried_count == 4, "相同道具可装四个槽位")
	_check(not _player.equip_consumable(_req_e(SMALL, 2, _c_rev())).success, "四支全在槽内时不能再重复装备")

	_check(_seed_consumables({SMALL: 10, MEDIUM: 10}, {SMALL: 2, MEDIUM: 2, LARGE: 1}, [SMALL, MEDIUM, "", ""]), "准备守恒序列前置状态")
	var wh_before: Dictionary = _c_state()["wh"]
	var totals_before := {SMALL: 3, MEDIUM: 3, LARGE: 1}
	var loot_weight: int = _player.get_warehouse_snapshot().total_weight_grams
	_check(_player.equip_consumable(_req_e(LARGE, 2, _c_rev())).success, "空槽装备 LARGE")
	_check_conserved(wh_before, totals_before, 7, loot_weight, "空槽装备后总量守恒")
	_check(_player.get_consumable_snapshot().slots[2] == LARGE, "空槽装备位置正确")
	_check(_player.equip_consumable(_req_e(MEDIUM, 0, _c_rev())).success, "占用槽用 MEDIUM 替换 SMALL")
	_check_conserved(wh_before, totals_before, 7, loot_weight, "异种替换后总量守恒")
	_check(_player.get_consumable_snapshot().slots[0] == MEDIUM and _player.get_consumable_snapshot().get_backpack_unequipped_quantity(SMALL) == 3, "替换后原槽物品退回未装备池")
	_check(_player.equip_consumable(_req_e(SMALL, 1, _c_rev())).success, "槽 1 替换为 SMALL")
	_check_conserved(wh_before, totals_before, 7, loot_weight, "再次替换后总量守恒")
	_check(_player.unequip_consumable(_req_u(0, _c_rev())).success, "卸下槽 0")
	_check_conserved(wh_before, totals_before, 7, loot_weight, "卸下后总量守恒")
	_check(_player.get_consumable_snapshot().slots[0] == &"" and _player.get_consumable_snapshot().get_backpack_unequipped_quantity(MEDIUM) == 3, "卸下后槽位置空且不自动补位")
	_check(_player.swap_quick_slots(_req_s(1, 3, _c_rev())).success, "非空槽与空槽换位")
	_check_conserved(wh_before, totals_before, 7, loot_weight, "槽位交换后总量守恒")
	_check(_player.get_consumable_snapshot().slots == [&"", &"", LARGE, SMALL], "交换后槽位内容精确一致")

	# 验收 10：存回只动未装备池且不破坏快捷槽，已装备需先卸下。
	_check(_seed_consumables({SMALL: 5, MEDIUM: 5}, {SMALL: 2, MEDIUM: 1}, [SMALL, SMALL, "", ""]), "准备存回与槽位保护样本")
	var slots_before: Array[StringName] = _player.get_consumable_snapshot().slots.duplicate()
	_check(not _player.deposit_consumables(_req_t({SMALL: 3}, _c_rev())).success, "背包含已装备总数够但未装备不够时拒绝存回")
	_check(_player.get_consumable_snapshot().slots == slots_before, "拒绝存回后槽位不变")
	_check(_player.deposit_consumables(_req_t({SMALL: 2, MEDIUM: 1}, _c_rev())).success, "存回全部未装备数量成功")
	_check(
		_player.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 7
		and _player.get_consumable_snapshot().get_warehouse_quantity(MEDIUM) == 6
		and _player.get_consumable_snapshot().slots == slots_before
		and _player.get_consumable_snapshot().get_equipped_count(SMALL) == 2,
		"存回后仓库增加且原有快捷槽逐槽不变"
	)
	_check(_player.unequip_consumable(_req_u(0, _c_rev())).success, "先卸下槽 0")
	_check(_player.get_consumable_snapshot().slots == [&"", SMALL, &"", &""], "卸下后只清空对应槽无悬空引用")
	_check(_player.deposit_consumables(_req_t({SMALL: 1}, _c_rev())).success and _player.get_consumable_snapshot().slots == [&"", SMALL, &"", &""], "卸下后存回成功且其余槽位仍完整")

# 验证仓库消耗品、每个 ID 背包总量、总携带数与战利品承重均未改变。
func _check_conserved(wh_before: Dictionary, totals_before: Dictionary, total_before: int, loot_weight: int, label: String) -> void:
	var s = _player.get_consumable_snapshot()
	_check(
		s != null and _c_state()["wh"] == wh_before and s.total_carried_count == total_before
		and s.get_backpack_total(SMALL) == totals_before[SMALL]
		and s.get_backpack_total(MEDIUM) == totals_before[MEDIUM]
		and s.get_backpack_total(LARGE) == totals_before[LARGE]
		and _player.get_warehouse_snapshot().total_weight_grams == loot_weight,
		label
	)

# 验收 11：组合操作后重载，消耗品三容器、槽位与原有资产完全一致。
func _test_consumable_persistence_roundtrip() -> void:
	_check(_seed_consumables({SMALL: 12, MEDIUM: 8, LARGE: 4}, {}, ["", "", "", ""]), "准备重载组合样本")
	var loot_weight: int = _player.get_warehouse_snapshot().total_weight_grams
	var weapon_before: Dictionary = _player.get_weapon_snapshot().to_dictionary()
	_check(_player.withdraw_consumables(_req_t({SMALL: 5, MEDIUM: 3}, _c_rev())).success, "重载样本取出 8 件")
	_check(_player.equip_consumable(_req_e(SMALL, 0, _c_rev())).success, "重载样本装槽 0")
	_check(_player.equip_consumable(_req_e(SMALL, 1, _c_rev())).success, "重载样本装槽 1")
	_check(_player.equip_consumable(_req_e(MEDIUM, 2, _c_rev())).success, "重载样本装槽 2")
	_check(_player.swap_quick_slots(_req_s(1, 2, _c_rev())).success, "重载样本交换槽 1 和 2")
	_check(_player.unequip_consumable(_req_u(0, _c_rev())).success, "重载样本卸下槽 0")
	_check(_player.deposit_consumables(_req_t({SMALL: 1, MEDIUM: 1}, _c_rev())).success, "重载样本批量存回")
	var expected := _c_state()
	_check(expected["total"] > 0 and expected["slots"].has(String(MEDIUM)), "重载前置状态非平凡")
	_check(_reload(), "消耗品组合状态重载")
	_check(_c_state() == expected, "重载后数量与四槽配置完全一致")
	_check(_player.get_warehouse_snapshot().total_weight_grams == loot_weight and _player.get_weapon_snapshot().to_dictionary() == weapon_before, "重载后原仓库与武器资产不变")

# 验收 12、13：非法参数、异常门禁、重入拒绝与五类写盘失败回滚。
func _test_consumable_failures_and_rollback() -> void:
	_check(_seed_consumables({SMALL: 5, MEDIUM: 3}, {SMALL: 1, MEDIUM: 2}, [SMALL, "", "", ""]), "准备非法请求基线")
	var base_state := _c_state()
	var base_rev := _c_rev()
	var base_file := FileAccess.get_file_as_string(_path)
	var bad_maps: Array = [
		{}, {SMALL: 0}, {SMALL: -1}, {SMALL: 1.5}, {SMALL: 2.0}, {SMALL: "2"}, {SMALL: true},
		{SMALL: Profile.MAX_COUNT}, {SMALL: Profile.MAX_COUNT, MEDIUM: Profile.MAX_COUNT},
		{"core:consumable/unknown": 1}, {SHIELD: 1}, {&"core:material/cloth": 1}, {123: 1},
		{SMALL: 1, &"core:material/iron": 1}, {SMALL: 99},
	]
	for m in bad_maps:
		_check(not _player.withdraw_consumables(_req_t(m, base_rev)).success, "拒绝非法取出参数 %s" % str(m))
		_check(not _player.deposit_consumables(_req_t(m, base_rev)).success, "拒绝非法存回参数 %s" % str(m))
	_check(not _player.withdraw_consumables(null).success and not _player.deposit_consumables(null).success, "拒绝空转移请求")
	_check(
		not _player.equip_consumable(null).success and not _player.unequip_consumable(null).success and not _player.swap_quick_slots(null).success,
		"拒绝空槽位请求"
	)
	for stale_rev in [base_rev - 1, base_rev + 1]:
		_check(
			not _player.withdraw_consumables(_req_t({SMALL: 1}, stale_rev)).success
			and not _player.equip_consumable(_req_e(SMALL, 1, stale_rev)).success
			and not _player.unequip_consumable(_req_u(0, stale_rev)).success
			and not _player.swap_quick_slots(_req_s(0, 1, stale_rev)).success,
			"拒绝过期 revision %d" % stale_rev
		)
	for bad_id in [null, 123, "", "core:consumable/nope", String(SHIELD), "core:material/cloth"]:
		_check(not _player.equip_consumable(_req_e(bad_id, 1, base_rev)).success, "装备拒绝非法 ID %s" % str(bad_id))
	for bad_slot in [-1, 4, 99, 1.5, "0", true, null]:
		_check(not _player.equip_consumable(_req_e(SMALL, bad_slot, base_rev)).success, "装备拒绝非法槽位 %s" % str(bad_slot))
		_check(not _player.unequip_consumable(_req_u(bad_slot, base_rev)).success, "卸下拒绝非法槽位 %s" % str(bad_slot))
		_check(not _player.swap_quick_slots(_req_s(0, bad_slot, base_rev)).success, "交换拒绝非法目标槽 %s" % str(bad_slot))
	_check(not _player.swap_quick_slots(_req_s(2, 2, base_rev)).success, "拒绝交换同一槽位")
	_check(not _player.unequip_consumable(_req_u(1, base_rev)).success, "拒绝卸下空槽")
	_check(_c_state() == base_state and _c_rev() == base_rev and FileAccess.get_file_as_string(_path) == base_file, "所有非法请求均未改动状态与文件")

	_check(_player.save_with_expedition_marker(true), "开启活动标记测试门禁")
	var active_state := _c_state()
	var active_rev := _c_rev()
	_check(
		not _player.withdraw_consumables(_req_t({SMALL: 1}, active_rev)).success
		and not _player.deposit_consumables(_req_t({SMALL: 1}, active_rev)).success
		and not _player.equip_consumable(_req_e(SMALL, 1, active_rev)).success
		and not _player.unequip_consumable(_req_u(0, active_rev)).success
		and not _player.swap_quick_slots(_req_s(0, 1, active_rev)).success,
		"远征活动标记下五种变更全部拒绝"
	)
	_check(_c_state() == active_state and _player.was_expedition_active(), "门禁拒绝后标记与消耗品不变")
	_check(_player.save_with_expedition_marker(false), "关闭活动标记恢复基地状态")

	var ctx := {"attempts": 0, "rejected": 0}
	_storage.save_started.connect(_on_consumable_reentry.bind(ctx), CONNECT_ONE_SHOT)
	_check(_player.withdraw_consumables(_req_t({SMALL: 1}, _c_rev())).success, "外层合法取出提交成功")
	_check(ctx["attempts"] == 5 and ctx["rejected"] == 5, "保存事务期间五种消耗品重入全部拒绝")

	base_state = _c_state()
	base_rev = _c_rev()
	base_file = FileAccess.get_file_as_string(_path)
	_block_write()
	var failed_results: Array = [
		_player.withdraw_consumables(_req_t({SMALL: 1}, base_rev)),
		_player.deposit_consumables(_req_t({MEDIUM: 1}, base_rev)),
		_player.equip_consumable(_req_e(SMALL, 1, base_rev)),
		_player.unequip_consumable(_req_u(0, base_rev)),
		_player.swap_quick_slots(_req_s(0, 1, base_rev)),
	]
	for r in failed_results:
		_check(not r.success and r.error != "" and r.snapshot != null, "写盘失败返回明确失败结果与当前快照")
	_check(_player._module.staged == null, "全部写盘失败后解除 staged 锁")
	_check(_c_state() == base_state and _c_rev() == base_rev, "全部写盘失败后内存库存与槽位恢复原状")
	_check(FileAccess.get_file_as_string(_path) == base_file, "全部写盘失败后磁盘文件字节不变")
	_unblock_write()
	_check(_player.withdraw_consumables(_req_t({SMALL: 1}, _c_rev())).success, "解除写盘故障后原地重试成功")

# 05B-1：出征消耗品副本交接、撤离原子写回、死亡损失、调试标记保留与纯运行时模型边界。
func _test_consumable_expedition_settlement() -> void:
	var catalog := root.get_node("ContentCatalog")
	var consumable_defs := {}
	for id in catalog.get_consumable_ids():
		consumable_defs[id] = catalog.get_consumable(id)
	var loot_defs := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)

	# 1) 交接副本不含仓库物品，修改请求不影响长期档。
	_seed_consumables({SMALL: 5, SPECIAL: 3}, {SMALL: 2, MEDIUM: 1}, [SMALL, LARGE, "", ""])
	_check(_seed_warehouse_only({}), "清空战利品仓库样本")
	var req := _player.prepare_expedition()
	_check(req != null and req.backpack_consumables is Dictionary and req.quick_slots is Array, "prepare_expedition 返回消耗品字段")
	if req != null:
		_check(
			req.backpack_consumables.size() == 2 and int(req.backpack_consumables.get(SMALL, 0)) == 2
			and int(req.backpack_consumables.get(MEDIUM, 0)) == 1 and not req.backpack_consumables.has(SPECIAL)
			and req.quick_slots == [SMALL, LARGE, &"", &""],
			"出征请求只含背包未装备池与四槽，不含仓库 SPECIAL 赠品外的库存"
		)
		req.backpack_consumables[SMALL] = 99
		req.backpack_consumables[SPECIAL] = 1
		req.quick_slots[0] = SPECIAL
		_check(
			_c_state()["bp"] == {SMALL: 2, MEDIUM: 1} and _c_state()["slots"] == [String(SMALL), String(LARGE), "", ""]
			and _c_state()["wh"] == {SMALL: 5, SPECIAL: 3},
			"外部修改出征请求消耗品字段不影响长期档三容器"
		)
	_seed_consumables({SMALL: 5}, {SMALL: 4}, [SMALL, MEDIUM, SMALL, MEDIUM])
	var full_req := _player.prepare_expedition()
	_check(full_req != null and full_req.quick_slots.size() == 4, "满载 8 件与四槽全配配置可交接")

	# 2) 撤离单次原子提交：箱内战利品入库 + 最终消耗品/槽位替换 + active=false。
	_seed_expedition_loadout({SMALL: 4, SPECIAL: 2}, {SMALL: 2, MEDIUM: 1}, [SMALL, MEDIUM, "", ""], {BOWL: 1})
	_check(_player.save_with_expedition_marker(true), "消耗品撤离前写入 active=true")
	var weapons_before: Dictionary = _player.get_weapon_snapshot().to_dictionary()
	var loot_weight_before: int = _player.get_warehouse_snapshot().total_weight_grams
	var mat_before := _player.get_material_balances()
	var rev_before: int = _player._revision
	var ex := Settlement.new(101, "", {SHIELD: 1, BOWL: 2}, {MEDIUM: 1}, [SMALL, &"", MEDIUM, &""])
	_check(_player.commit_extraction(ex), "合法消耗品+箱内战利品撤离提交成功")
	_check(_player._revision == rev_before + 1, "撤离战利品、消耗品与清标记只提交一次事务")
	var after_ex = _player.get_consumable_snapshot()
	_check(
		after_ex != null and after_ex.get_backpack_unequipped_quantity(MEDIUM) == 1
		and after_ex.get_backpack_unequipped_quantity(SMALL) == 0
		and after_ex.slots == [SMALL, &"", MEDIUM, &""] and after_ex.total_carried_count == 3
		and after_ex.get_warehouse_quantity(SMALL) == 4 and after_ex.get_warehouse_quantity(SPECIAL) == 2,
		"撤离后仅长期携带库存被替换为剩余值，仓库消耗品不变"
	)
	var expected_loot_g: int = int(catalog.get_loot(SHIELD).get_weight_grams()) + 2 * int(catalog.get_loot(BOWL).get_weight_grams())
	var ws_after_ex = _player.get_warehouse_snapshot()
	_check(
		_item_quantity(ws_after_ex, SHIELD) == 1 and _item_quantity(ws_after_ex, BOWL) == 3
		and ws_after_ex.total_weight_grams == loot_weight_before + expected_loot_g,
		"撤离只并入箱内战利品，消耗品不计入战利品克重"
	)
	_check(not _player.was_expedition_active() and _player.get_material_balances() == mat_before and _player.get_weapon_snapshot().to_dictionary() == weapons_before, "撤离不改材料/武器且清 active")
	ex.backpack_consumables[MEDIUM] = 77
	ex.quick_slots[0] = SPECIAL
	_check(_player.get_consumable_snapshot().get_backpack_unequipped_quantity(MEDIUM) == 1 and _player.get_consumable_snapshot().slots[0] == SMALL, "结算包后续修改不影响已提交档案")
	_check(not _player.commit_extraction(ex) and not _player.commit_expedition_loss(), "撤离后重复撤离或死亡提交均被拒")
	_check(_reload() and _player.get_consumable_snapshot().slots == [SMALL, &"", MEDIUM, &""] and _player.get_consumable_snapshot().get_backpack_unequipped_quantity(MEDIUM) == 1, "撤离结果重载一致")

	# 3) 非法消耗品结算整体拒绝（箱内战利品也不得部分入库）。
	_seed_expedition_loadout({SMALL: 3}, {SMALL: 1}, [MEDIUM, &"", &"", &""], {})
	_check(_player.save_with_expedition_marker(true), "坏结算样本进入活动标记")
	var bad_payloads: Array = [
		[{SMALL: 8}, [SMALL, &"", &"", &""]],
		[{SMALL: 5}, [SMALL, SMALL, MEDIUM, LARGE]],
		[{SMALL: 0}, [&"", &"", &"", &""]],
		[{SMALL: -1}, [&"", &"", &"", &""]],
		[{SMALL: 1.5}, [&"", &"", &"", &""]],
		[{SMALL: "2"}, [&"", &"", &"", &""]],
		[{SHIELD: 1}, [&"", &"", &"", &""]],
		[{"core:consumable/nope": 1}, [&"", &"", &"", &""]],
		[{123: 1}, [&"", &"", &"", &""]],
		[{true: 1}, [&"", &"", &"", &""]],
		["not_dict", [&"", &"", &"", &""]],
		[[], [&"", &"", &"", &""]],
		[{SMALL: 1}, [&"", &"", &""]],
		[{SMALL: 1}, [&"", &"", &"", &"", &""]],
		[{SMALL: 1}, ["core:consumable/nope", &"", &"", &""]],
		[{SMALL: 1}, [1.5, &"", &"", &""]],
		[{SMALL: 1}, [true, &"", &"", &""]],
		[{SMALL: 1}, "not_array"],
	]
	var bad_file_before := FileAccess.get_file_as_string(_path)
	for payload in bad_payloads:
		var bad := Settlement.new(102, "", {SHIELD: 2}, payload[0], payload[1])
		_check(not _player.commit_extraction(bad), "拒绝非法消耗品结算 payload=%s" % str(payload))
	_check(
		_player.was_expedition_active() and _player.get_warehouse_snapshot().items.is_empty()
		and _c_state()["bp"] == {SMALL: 1} and _player.get_consumable_snapshot().slots[0] == MEDIUM
		and FileAccess.get_file_as_string(_path) == bad_file_before,
		"全部非法消耗品结算均未部分并入战利品或改动标记与文件"
	)

	# 4) 写盘失败回滚、重入拒绝与原地重试；commit_expedition_loss 清空规则。
	var valid_retry := Settlement.new(103, "", {SHIELD: 1}, {SMALL: 1, MEDIUM: 1}, [SMALL, &"", &"", &""])
	_block_write()
	_check(not _player.commit_extraction(valid_retry) and not _player.commit_expedition_loss(), "写盘失败时撤离与死亡提交均失败")
	_check(_player._module.staged == null and _player.was_expedition_active() and FileAccess.get_file_as_string(_path) == bad_file_before and _c_state()["bp"] == {SMALL: 1}, "写盘失败后 staged 解除且内存/磁盘/标记未变")
	_unblock_write()
	var reentry_ctx := {"loss": true, "ex": true}
	_storage.save_started.connect(func() -> void:
		reentry_ctx["loss"] = _player.commit_expedition_loss()
		reentry_ctx["ex"] = _player.commit_extraction(valid_retry)
	, CONNECT_ONE_SHOT)
	_check(_player.commit_extraction(valid_retry), "解除写盘故障后撤离原地重试成功")
	_check(reentry_ctx["loss"] == false and reentry_ctx["ex"] == false, "save_started 期间重入死亡/撤离提交均被 staged 拒绝")

	# 5) 死亡损失提交：清携带与四槽，保留仓库消耗品、战利品、武器与材料。
	_seed_expedition_loadout({SMALL: 6, SPECIAL: 2}, {SMALL: 3, MEDIUM: 2}, [SMALL, LARGE, &"", &""], {SHIELD: 2})
	_check(_player.save_with_expedition_marker(true), "死亡提交前 active=true")
	var wh_c_before: Dictionary = _c_state()["wh"]
	var ws_death_before: Dictionary = _warehouse_fingerprint()
	var file_before_loss := FileAccess.get_file_as_string(_path)
	_block_write()
	_check(not _player.commit_expedition_loss(), "写盘失败时死亡损失不提交")
	_check(FileAccess.get_file_as_string(_path) == file_before_loss and _c_state()["total"] == 7 and _player.was_expedition_active(), "死亡写盘失败零部分扣除")
	_unblock_write()
	_check(_player.commit_expedition_loss(), "死亡损失提交成功")
	var loss_snap = _player.get_consumable_snapshot()
	_check(
		loss_snap.backpack_unequipped_items.is_empty() and loss_snap.slots == [&"", &"", &"", &""]
		and loss_snap.total_carried_count == 0 and loss_snap.warehouse_items.size() == 2
		and _c_state()["wh"] == wh_c_before and _warehouse_fingerprint() == ws_death_before,
		"死亡后清空未装备与四槽，仓库消耗品与仓库战利品完全不变"
	)
	_check(not _player.was_expedition_active() and _player.get_weapon_snapshot() != null and _player.get_material_balances() == mat_before, "死亡提交保留武器材料并清 active")
	_check(not _player.commit_expedition_loss() and _reload() and _player.get_consumable_snapshot().total_carried_count == 0, "死亡重复提交被拒且重载保持清空")

	# 6) 调试标记路径（save_with_expedition_marker(false)）保留出征携带快照。
	_seed_consumables({SMALL: 4}, {SMALL: 2}, [MEDIUM, SMALL, &"", &""])
	_check(_player.save_with_expedition_marker(true) and _player.save_with_expedition_marker(false), "调试标记开/关提交成功")
	_check(_c_state()["bp"] == {SMALL: 2} and _player.get_consumable_snapshot().slots == [MEDIUM, SMALL, &"", &""] and not _player.was_expedition_active(), "调试清标记保留背包未装备与四槽")

	# 7) Entry 委托与空 Manager 安全拒绝。
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_entry_manager = entry._manager
	_seed_consumables({SMALL: 4}, {SMALL: 2}, [MEDIUM, &"", &"", &""])
	_check(_player.save_with_expedition_marker(true), "Entry 死亡测试前 active=true")
	entry._manager = _player
	_check(entry.commit_expedition_loss() and _player.get_consumable_snapshot().total_carried_count == 0, "PlayerLoadoutSystem Entry 委托死亡损失成功")
	_check(_player.save_with_expedition_marker(true), "重新置 active 测试空 Manager")
	entry._manager = null
	_check(not entry.commit_expedition_loss() and not entry.commit_extraction(valid_retry), "Entry 无 Manager 时新结算接口安全拒绝")
	entry._manager = original_entry_manager
	_check(_player.save_with_expedition_marker(false), "恢复 Entry Manager 并复位 active")
	_test_expedition_runtime_model_pure(consumable_defs, loot_defs)


# 仅替换战利品仓库用于独立期望计算。
func _seed_warehouse_only(loot_map: Dictionary) -> bool:
	var candidate: Profile = _player._module.current.clone()
	if candidate == null:
		return false
	candidate.warehouse_loot.clear()
	for key in loot_map:
		candidate.warehouse_loot[StringName(key)] = int(loot_map[key])
	candidate.expedition_was_active = false
	return _player._commit(candidate)


func _seed_expedition_loadout(wh_c: Dictionary, bag_c: Dictionary, slots: Array, loot_map: Dictionary) -> void:
	_seed_warehouse_only(loot_map)
	_seed_consumables(wh_c, bag_c, slots)


func _warehouse_fingerprint() -> Dictionary:
	var ws = _player.get_warehouse_snapshot()
	var loot := {}
	for item in ws.items:
		loot[item.content_id] = item.quantity
	return {"loot": loot, "weight": ws.total_weight_grams, "limit": ws.limit_grams}


# 直接验证 ExpeditionPlayerData 运行时用药、调槽、revision 与初始化原子性。
func _test_expedition_runtime_model_pure(consumable_defs: Dictionary, loot_defs: Dictionary) -> void:
	var epd_script: GDScript = load("res://Scripts/RefCounted/ExpeditionPlayerData.gd")
	var req_script: GDScript = load("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")
	var cc: GDScript = load("res://PlayerLoadoutSystem/consumable_contracts.gd")
	var pool_cb := Callable(root.get_node("AllCardData"), "get_card_pool")
	var weapon := _player.get_weapon_snapshot()
	var bag := {SMALL: 3, MEDIUM: 2}
	var slots: Array = [SMALL, LARGE, &"", &""]

	var epd: RefCounted = epd_script.new()
	_check(epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 50.0, loot_defs, 2000, 5000, consumable_defs, bag, slots), "纯模型携带 7 件消耗品初始化成功")
	bag[SMALL] = 99
	slots[0] = &""
	_check(epd.get_backpack_consumables_snapshot()[SMALL] == 3 and epd.get_quick_slots_snapshot()[0] == SMALL, "纯模型内部容器与初始化入参无共享")

	# 满血拒绝（先构造满血实例再改回非满血比较）。
	var full_epd: RefCounted = epd_script.new()
	_check(full_epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 100.0, loot_defs, 2000, 5000, consumable_defs, {SMALL: 1}, [SMALL, &"", &"", &""]), "纯模型满血样本初始化成功")
	var full_rev: int = full_epd.get_consumable_revision()
	_check(full_epd.use_exploration_consumable(req_script.ExpeditionConsumableUseRequest.for_unequipped(SMALL, full_rev)).length() > 0, "满血拒绝未装备用药")
	_check(full_epd.use_exploration_consumable(req_script.ExpeditionConsumableUseRequest.for_slot(0, full_rev)).length() > 0, "满血拒绝槽内用药")
	_check(full_epd.get_current_hp() == 100.0 and full_epd.get_backpack_consumables_snapshot()[SMALL] == 1 and full_epd.get_quick_slots_snapshot()[0] == SMALL, "满血拒绝后数量与槽位不变")

	# 未装备用药只减未装备堆叠；槽内用药清槽不回未装备池且不自动补位。
	var r1 = req_script.ExpeditionConsumableUseRequest.for_unequipped(SMALL, epd.get_consumable_revision())
	_check(epd.use_exploration_consumable(r1) == "" and is_equal_approx(epd.get_current_hp(), 65.0), "未装备小型血针恢复 15 HP 至 65")
	_check(epd.get_backpack_consumables_snapshot()[SMALL] == 2 and epd.get_quick_slots_snapshot() == [SMALL, LARGE, &"", &""], "未装备用药不触碰四槽")
	_check(epd.use_exploration_consumable(r1) != "" and is_equal_approx(epd.get_current_hp(), 65.0) and epd.get_backpack_consumables_snapshot()[SMALL] == 2, "同一旧 revision 重复用药被拒绝")
	_check(epd.use_exploration_consumable(req_script.ExpeditionConsumableUseRequest.for_slot(1, epd.get_consumable_revision())) == "", "槽 1 大型血针使用成功")
	_check(is_equal_approx(epd.get_current_hp(), 100.0) and epd.get_quick_slots_snapshot()[1] == &"" and int(epd.get_backpack_consumables_snapshot().get(LARGE, 0)) == 0, "溢出恢复截断到 100 且清槽不退回未装备池")

	# 槽位参数严格类型与交换/装备/卸下守恒。
	for bad_slot in [true, 1.5, "0", -1, 4, null]:
		_check(epd.use_exploration_consumable(req_script.ExpeditionConsumableUseRequest.for_slot(bad_slot, epd.get_consumable_revision())) != "", "拒绝非法用药槽位 %s" % str(bad_slot))
	var before_swap_slots: Array[StringName] = epd.get_quick_slots_snapshot()
	_check(epd.swap_exploration_consumables(cc.ConsumableSwapRequest.new(0, 2, epd.get_consumable_revision())) == "", "模型交换槽 0 与空槽 2")
	_check(epd.get_quick_slots_snapshot()[2] == SMALL and epd.get_quick_slots_snapshot()[0] == &"" and before_swap_slots[0] == SMALL, "模型槽交换结果正确")
	var before_unequip_total: int = epd.build_consumable_snapshot().total_carried_count
	_check(epd.unequip_exploration_consumable(cc.ConsumableUnequipRequest.new(2, epd.get_consumable_revision())) == "", "模型卸下槽 2")
	_check(epd.get_quick_slots_snapshot()[2] == &"" and epd.get_backpack_consumables_snapshot()[SMALL] == 3 and epd.build_consumable_snapshot().total_carried_count == before_unequip_total, "卸下后总量守恒且不退未装备重复计数")
	_check(epd.equip_exploration_consumable(cc.ConsumableEquipRequest.new(SMALL, 3, epd.get_consumable_revision())) == "", "模型从背包未装备装备到空槽 3")
	_check(epd.get_quick_slots_snapshot()[3] == SMALL and epd.get_backpack_consumables_snapshot()[SMALL] == 2, "模型装备后总量仍守恒")

	# 非法初始消耗品整批拒绝且不发布部分模型。
	var bad_epd: RefCounted = epd_script.new()
	_check(not bad_epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 80.0, loot_defs, 2000, 5000, consumable_defs, {SMALL: 8}, [SMALL, &"", &"", &""]), "超 8 件初始化拒绝")
	_check(not bad_epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 80.0, loot_defs, 2000, 5000, consumable_defs, {SMALL: 1.5}, [&"", &"", &"", &""]), "浮点件数初始化拒绝")
	_check(not bad_epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 80.0, loot_defs, 2000, 5000, consumable_defs, {}, ["", ""]), "非四槽初始化拒绝")
	_check(not bad_epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 80.0, loot_defs, 2000, 5000, {123: "bad"}, {}, null), "非法消耗品定义键初始化拒绝且不抛类型错误")
	_check(bad_epd.get_current_hp() == 0.0 and bad_epd.get_backpack_consumables_snapshot().is_empty() and bad_epd.build_consumable_snapshot() == null, "初始化失败后模型保持清空")
	epd.clear()
	epd.clear()
	_check(epd.get_current_hp() == 0.0 and epd.get_backpack_consumables_snapshot().is_empty() and epd.use_exploration_consumable(null) != "", "clear 幂等且清理后用药安全拒绝")

	# 05B-2 战斗槽消费原语与冷却组展示字段：不触碰远征 HP/背包、不自动补位、严格 revision。
	var b_epd: RefCounted = epd_script.new()
	_check(b_epd.initialize_from_weapon(weapon, 0, pool_cb, 100.0, 100.0, loot_defs, 2000, 5000, consumable_defs, {SMALL: 2, MEDIUM: 1}, [SMALL, SMALL, MEDIUM, &""]), "战斗槽消费模型初始化成功")
	var b_snap = b_epd.build_consumable_snapshot()
	_check(
		b_snap.get_slot_view(0).cooldown_group == &"healing" and b_snap.get_slot_view(2).cooldown_group == &"healing"
		and b_snap.backpack_unequipped_items.size() == 2 and b_snap.backpack_unequipped_items[0].cooldown_group == &"healing" and b_snap.backpack_unequipped_items[1].cooldown_group == &"healing",
		"ConsumableItemView 槽视图与未装备视图均携带 cooldown_group"
	)
	var b_rev: int = b_epd.get_consumable_revision()
	for bad_slot in [-1, 4, 1.5, "0", null, true]:
		_check(b_epd.consume_battle_quick_slot(bad_slot, SMALL, b_rev) != "", "战斗清槽拒绝非法槽位 %s" % str(bad_slot))
	_check(b_epd.consume_battle_quick_slot(0, MEDIUM, b_rev) != "", "战斗清槽拒绝 expected_content_id 与槽内不符")
	_check(b_epd.consume_battle_quick_slot(0, SMALL, b_rev + 1) != "" and b_epd.consume_battle_quick_slot(0, SMALL, float(b_rev)) != "", "战斗清槽拒绝错误 revision 类型或过期 revision")
	_check(b_epd.consume_battle_quick_slot(3, SMALL, b_rev) != "" and b_epd.consume_battle_quick_slot(0, &"core:consumable/nope", b_rev) != "", "战斗清槽拒绝空槽与未知 ID")
	_check(b_epd.get_quick_slots_snapshot() == [SMALL, SMALL, MEDIUM, &""] and b_epd.get_consumable_revision() == b_rev and is_equal_approx(b_epd.get_current_hp(), 100.0), "全部失败调用后槽位、revision 与远征 HP 未变")
	_check(b_epd.consume_battle_quick_slot(0, SMALL, b_rev) == "", "战斗槽 0 消费原语只扣槽成功（不校验探索 HP 门闩）")
	_check(b_epd.get_quick_slots_snapshot() == [&"", SMALL, MEDIUM, &""] and int(b_epd.get_backpack_consumables_snapshot().get(SMALL, 0)) == 2 and is_equal_approx(b_epd.get_current_hp(), 100.0), "战斗清槽后背包未装备 SMALL 仍为 2、不自动补位且远征 HP 不变")
	_check(b_epd.consume_battle_quick_slot(0, SMALL, b_rev) != "" and b_epd.get_quick_slots_snapshot()[0] == &"" and b_epd.get_consumable_revision() == b_rev + 1, "同一旧 revision 重复战斗清槽被拒绝且不重复扣槽")
	_check(b_epd.consume_battle_quick_slot(1, SMALL, b_epd.get_consumable_revision()) == "" and b_epd.get_quick_slots_snapshot()[1] == &"" and b_epd.get_consumable_revision() == b_rev + 2, "槽 1 第二支同 ID 血针独立消费成功")
	b_epd.clear()
	_check(b_epd.consume_battle_quick_slot(2, MEDIUM, 0) != "", "clear 后战斗槽消费安全拒绝")


# save_started 回调内尝试五种消耗品写操作，结果写入绑定字典。
func _on_consumable_reentry(ctx: Dictionary) -> void:
	var rev := _c_rev()
	var results: Array = [
		_player.withdraw_consumables(_req_t({SMALL: 1}, rev)),
		_player.deposit_consumables(_req_t({SMALL: 1}, rev)),
		_player.equip_consumable(_req_e(SMALL, 1, rev)),
		_player.unequip_consumable(_req_u(0, rev)),
		_player.swap_quick_slots(_req_s(0, 1, rev)),
	]
	for r in results:
		ctx["attempts"] += 1
		if not r.success:
			ctx["rejected"] += 1

# 验收 4 公开边界：通过 Autoload Entry 完成存取与槽位操作，并验证未就绪安全拒绝。
func _test_consumable_entry_delegation() -> void:
	_check(_seed_consumables({SMALL: 6, MEDIUM: 4}, {}, ["", "", "", ""]), "准备 Entry 委托样本")
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_manager = entry._manager
	entry._manager = _player
	var es = entry.get_consumable_snapshot()
	_check(es != null and es.get_warehouse_quantity(SMALL) == 6, "Entry 返回独立消耗品快照")
	_check(entry.withdraw_consumables(_req_t({SMALL: 4, MEDIUM: 2}, es.revision)).success, "Entry 批量取出成功")
	_check(entry.equip_consumable(_req_e(SMALL, 0, _c_rev())).success and entry.equip_consumable(_req_e(MEDIUM, 1, _c_rev())).success, "Entry 装备两槽成功")
	_check(entry.swap_quick_slots(_req_s(0, 1, _c_rev())).success, "Entry 交换槽位成功")
	_check(entry.unequip_consumable(_req_u(1, _c_rev())).success, "Entry 卸下成功")
	var after_entry = entry.get_consumable_snapshot()
	_check(
		after_entry != null and after_entry.slots == [MEDIUM, &"", &"", &""] and after_entry.total_carried_count == 6
		and after_entry.get_equipped_count(MEDIUM) == 1 and after_entry.get_backpack_unequipped_quantity(SMALL) == 4,
		"Entry 组合操作后槽位与计数正确"
	)
	_check(entry.deposit_consumables(_req_t({SMALL: 2}, _c_rev())).success, "Entry 存回未装备消耗品成功")
	entry._manager = null
	_check(entry.get_consumable_snapshot() == null, "Entry 无 Manager 时快照返回 null")
	var unavailable: Array = [
		entry.withdraw_consumables(_req_t({SMALL: 1}, 0)),
		entry.deposit_consumables(_req_t({SMALL: 1}, 0)),
		entry.equip_consumable(_req_e(SMALL, 0, 0)),
		entry.unequip_consumable(_req_u(0, 0)),
		entry.swap_quick_slots(_req_s(0, 1, 0)),
	]
	for r in unavailable:
		_check(not r.success and r.error != "", "Entry 无 Manager 时变更安全拒绝")
	entry._manager = original_manager
	_check(entry._manager == original_manager, "Entry Manager 引用已完整恢复")

# 05C 医疗台基地制作：覆盖四档制作、数量、材料、溢出、门禁、回滚与读档（验收 02–19 及 Entry 边界）。
func _test_base_craft() -> void:
	_test_craft_snapshot_and_success()
	_test_craft_rejections_and_overflow()
	_test_craft_recipe_validation()
	_test_craft_revision_repeat_active()
	_test_craft_save_failure_and_reload()

func _craft_req(id_value: Variant, amount: Variant, rev: int = -1) -> ConsumableContracts.BaseCraftRequest:
	var use_rev: int = rev if rev >= 0 else int(_player._revision)
	return ConsumableContracts.BaseCraftRequest.new(id_value, amount, use_rev)

func _mat_balances() -> Dictionary:
	var out := {}
	var ws := _player.get_warehouse_snapshot()
	if ws != null:
		for m in ws.materials:
			out[m.content_id] = m.balance
	return out

func _wh_consumable_map(snap) -> Dictionary:
	var out := {}
	if snap != null:
		for item in snap.warehouse_items:
			out[item.content_id] = item.quantity
	return out

func _craft_state() -> Dictionary:
	var s := _player.get_consumable_snapshot()
	var ws := _player.get_warehouse_snapshot()
	var slots_out: Array[String] = []
	if s != null:
		for slot_id in s.slots:
			slots_out.append(String(slot_id))
	var loot_map := {}
	for item in (ws.items if ws != null else []):
		loot_map[item.content_id] = item.quantity
	return {
		"mat": _mat_balances(),
		"wh_c": _wh_consumable_map(s),
		"bp_c": _uneq_map_of(s),
		"slots": slots_out,
		"total": s.total_carried_count if s != null else -1,
		"soul": ws.soul if ws != null else -1,
		"weight": ws.total_weight_grams if ws != null else -1,
		"limit": ws.limit_grams if ws != null else -1,
		"loot": loot_map,
		"gold": int(_player._module.current.prototype_gold),
	}

func _uneq_map_of(s) -> Dictionary:
	var out := {}
	if s != null:
		for item in s.backpack_unequipped_items:
			out[item.content_id] = item.quantity
	return out

func _seed_craft_profile(materials_map: Dictionary, wh_c: Dictionary = {}, bp_c: Dictionary = {}, slots: Array = [&"", &"", &"", &""], loot_map: Dictionary = {}, soul_value: int = -1, gold_value: int = -1) -> bool:
	var candidate: Profile = _player._module.current.clone()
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
	if soul_value >= 0:
		candidate.soul = soul_value
	if gold_value >= 0:
		candidate.prototype_gold = gold_value
	candidate.expedition_was_active = false
	return _player._commit(candidate)

func _assert_craft_rejected(id_value: Variant, amount: Variant, label: String) -> void:
	var before := _craft_state()
	var rev_before := int(_player._revision)
	var file_before := FileAccess.get_file_as_string(_path)
	var req := _craft_req(id_value, amount, rev_before)
	var prev := _player.preview_base_craft(req)
	_check(not prev.valid and prev.error != "" and prev.revision == rev_before, label + "：预览拒绝并给原因")
	var res := _player.craft_base_consumables(req)
	_check(
		not res.success and res.crafted_quantity == 0 and res.error != "" and res.snapshot != null
		and res.snapshot.revision == rev_before,
		label + "：提交整批拒绝、产出为 0 且快照版本不变"
	)
	_check(
		_craft_state() == before and int(_player._revision) == rev_before and FileAccess.get_file_as_string(_path) == file_before,
		label + "：拒绝后内存、revision 与磁盘文件完全不变"
	)

func _recipe_for(id: StringName) -> Dictionary:
	return root.get_node("ContentCatalog").get_base_recipe(id)

func _test_craft_snapshot_and_success() -> void:
	_check(_seed_craft_profile({CLOTH: 100, IRON: 50, STEEL: 30, LEATHER: 40, WOOD: 77}, {SMALL: 2}, {}, [&"", &"", &"", &""], {SHIELD: 1}, 9, 41), "准备四档制作材料与仓库样本")
	var snap := _player.get_base_craft_snapshot()
	_check(snap != null and snap.can_operate and snap.max_quantity_limit == Profile.MAX_COUNT and snap.recipes.size() == 4, "制作快照可用且含四档配方")
	var expected_ids: Array[StringName] = [SMALL, MEDIUM, LARGE, SPECIAL]
	var order_ok := snap != null
	if snap != null:
		for i in 4:
			var item = snap.recipes[i]
			var cat_name: String = root.get_node("ContentCatalog").get_consumable(expected_ids[i]).get_display_name()
			order_ok = order_ok and item.content_id == expected_ids[i] and item.display_name == cat_name
	_check(order_ok, "快照配方按小中大特顺序且名称来自 ConsumableDefinition")
	_check(snap != null and snap.materials.size() == 5 and snap.materials[0].content_id == WOOD and snap.materials[4].content_id == CLOTH, "快照材料汇总含五种材料并按 sort_order 排序")
	if snap == null:
		return

	# 快照独立副本：外部篡改不影响下次快照或模型。
	snap.recipes[0].warehouse_quantity = 999
	snap.recipes.clear()
	snap.materials.clear()
	var fresh := _player.get_base_craft_snapshot()
	_check(fresh != null and fresh.recipes.size() == 4 and fresh.get_recipe(SMALL).warehouse_quantity == 2, "制作快照为独立副本")

	# 预览不写盘且数量/配方计算正确。
	var file_before_preview := FileAccess.get_file_as_string(_path)
	var prev_large := _player.preview_base_craft(_craft_req(LARGE, 2))
	_check(prev_large.valid and prev_large.quantity == 2 and prev_large.max_craftable == min(mini(100 / 6, 50 / 3), mini(40 / 2, Profile.MAX_COUNT - 0)) and prev_large.error == "", "大型血针预览有效且计算最大可制数正确")
	var mat_prev_ok := true
	for line in prev_large.materials:
		if line.total_quantity != line.unit_quantity * 2 or line.missing_quantity != 0:
			mat_prev_ok = false
	_check(mat_prev_ok, "预览各材料总需求与缺少量精确")
	_check(FileAccess.get_file_as_string(_path) == file_before_preview and _player.get_base_craft_snapshot().get_recipe(LARGE).warehouse_quantity == 0, "预览不写盘也不改库存")

	# 验收 02、03：四档分别制作且单份恰好产出一支入仓库。
	for id in expected_ids:
		var before_wh := _wh_consumable_map(_player.get_consumable_snapshot())
		var before_mat := _mat_balances()
		var before_rev := int(_player._revision)
		var recipe: Dictionary = _recipe_for(id)
		var res := _player.craft_base_consumables(_craft_req(id, 1))
		var cost_ok := true
		for mat_key in recipe:
			var owned_after: int = int(_mat_balances().get(mat_key, 0))
			if owned_after != int(before_mat.get(mat_key, 0)) - int(recipe[mat_key]):
				cost_ok = false
		var other_wh_ok := true
		for cid in expected_ids:
			if cid != id and int(res.snapshot.get_recipe(cid).warehouse_quantity) != int(before_wh.get(cid, 0)):
				other_wh_ok = false
		_check(
			res.success and res.crafted_quantity == 1 and res.error == "" and res.content_id == id
			and res.snapshot != null and res.snapshot.revision > before_rev,
			"四档单份制作成功并递增 revision " + String(id)
		)
		_check(
			res.snapshot.get_recipe(id).warehouse_quantity == int(before_wh.get(id, 0)) + 1 and other_wh_ok and cost_ok,
			"单份制作只给对应血针 +1 并精确扣单份材料 " + String(id)
		)

	# 验收 04、05：任务算例布 10 铁 3 -> 最大 3；批量扣除精确。
	_check(_seed_craft_profile({CLOTH: 10, IRON: 3}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备布 10 铁 3 算例")
	var ex_snap := _player.get_base_craft_snapshot()
	_check(ex_snap.get_recipe(SMALL).max_craftable == 3 and ex_snap.get_recipe(SMALL).warehouse_quantity == 0, "布 10 铁 3 时小型血针最大可制数为 3")
	var ex_prev := _player.preview_base_craft(_craft_req(SMALL, 3))
	_check(ex_prev.valid and ex_prev.max_craftable == 3 and ex_prev.materials.size() == 2, "最大数量 3 预览有效")
	var ex_batch := _player.craft_base_consumables(_craft_req(SMALL, 3))
	var ex_mat := _mat_balances()
	_check(ex_batch.success and ex_batch.crafted_quantity == 3 and ex_batch.snapshot.get_recipe(SMALL).warehouse_quantity == 3 and ex_mat.get(CLOTH, -1) == 4 and ex_mat.get(IRON, -1) == 0, "制作 3 支小型血针扣布 6 铁 3 并产 3 支")

	_check(_seed_craft_profile({CLOTH: 25, IRON: 20, LEATHER: 9}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备三材料向下取整样本")
	var large_max := _player.get_base_craft_snapshot().get_recipe(LARGE).max_craftable
	_check(large_max == 4, "大型血针皮革 9/2=4 限制最大可制数为 4（向下取整）")

	# 成品堆叠上限：MAX_COUNT-2 时最多制 2，达上限后拒绝且可合法重载。
	_check(_seed_craft_profile({CLOTH: 100, IRON: 100}, {SMALL: Profile.MAX_COUNT - 2}, {}, [&"", &"", &"", &""], {}, 5), "准备成品堆叠接近上限样本")
	_check(_player.get_base_craft_snapshot().get_recipe(SMALL).max_craftable == 2, "成品堆叠剩余空间 2 限制最大可制数为 2")
	var cap_prev_over := _player.preview_base_craft(_craft_req(SMALL, 3))
	_check(not cap_prev_over.valid and cap_prev_over.max_craftable == 2, "超成品堆叠剩余空间预览拒绝")
	var cap_ok := _player.craft_base_consumables(_craft_req(SMALL, 2))
	_check(cap_ok.success and cap_ok.snapshot.get_recipe(SMALL).warehouse_quantity == Profile.MAX_COUNT and cap_ok.snapshot.get_recipe(SMALL).max_craftable == 0, "恰好制作到成品堆叠上限 MAX_COUNT")
	_check(_reload(), "堆叠达 MAX_COUNT 后重读档合法")
	_check(_player.get_base_craft_snapshot().get_recipe(SMALL).max_craftable == 0 and not _player.craft_base_consumables(_craft_req(SMALL, 1)).success, "成品达上限后拒绝继续制作")

	# 验收 06：四档各自材料刚好足够时均可制作。
	for id in expected_ids:
		var exact_map := {}
		for mk in _recipe_for(id):
			exact_map[mk] = int(_recipe_for(id)[mk])
		_check(_seed_craft_profile(exact_map, {}, {}, [&"", &"", &"", &""], {}, 5), "准备刚好足够材料 " + String(id))
		var just_ok := _player.craft_base_consumables(_craft_req(id, 1))
		var remain_ok := true
		for mk in exact_map:
			if int(_mat_balances().get(mk, -1)) != 0:
				remain_ok = false
		_check(just_ok.success and just_ok.crafted_quantity == 1 and remain_ok, "材料刚好足够可整批制作且余料归零 " + String(id))

	# String 形式的合法消耗品 ID 也可识别并规范化。
	_check(_seed_craft_profile({CLOTH: 10, IRON: 10}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备 String ID 样本")
	var str_id_res := _player.craft_base_consumables(_craft_req(String(SMALL), 2))
	_check(str_id_res.success and str_id_res.snapshot.get_recipe(SMALL).warehouse_quantity == 2, "String 形式合法消耗品 ID 可正常制作")

	# 验收 12、13、14：背包满 8/8 仍可入仓制作，背包/四槽/魂/战利品/克重/黄金全不变。
	_check(_seed_craft_profile({CLOTH: 20, IRON: 10, LEATHER: 10}, {}, {MEDIUM: 4}, [SMALL, SMALL, LARGE, SPECIAL], {SHIELD: 2, BOWL: 1}, 33, 57), "准备满背包与战利品魂对照样本")
	var before_inv := _craft_state()
	var craft_full := _player.craft_base_consumables(_craft_req(LARGE, 2))
	var after_inv := _craft_state()
	_check(craft_full.success and after_inv["wh_c"].get(LARGE, 0) == 2, "背包 8/8 已满仍允许制作并直接入仓库")
	_check(
		after_inv["bp_c"] == before_inv["bp_c"] and after_inv["slots"] == before_inv["slots"] and after_inv["total"] == 8
		and after_inv["soul"] == 33 and after_inv["gold"] == 57 and after_inv["loot"] == before_inv["loot"]
		and after_inv["weight"] == before_inv["weight"] and after_inv["limit"] == before_inv["limit"],
		"制作不改背包、四槽、魂、战利品库存与克重、承重上限或 prototype_gold"
	)

	# 配方价格被外部伪造请求忽略：Request 只有 ID/数量/revision 字段。
	_check(_craft_req(SMALL, 1).get_property_list().filter(func(p): return p.name in ["cost", "price", "materials", "yields"]).is_empty(), "制作请求契约不含价格或产量字段")

func _test_craft_rejections_and_overflow() -> void:
	# 验收 07：四档分别缺少任意一种材料时整批拒绝，并明确给出缺少材料与数量。
	for id in [SMALL, MEDIUM, LARGE, SPECIAL]:
		var recipe: Dictionary = _recipe_for(id)
		for missing_mat in recipe:
			var partial_map := {}
			for mk in recipe:
				partial_map[mk] = int(recipe[mk])
			partial_map[missing_mat] = maxi(0, int(recipe[missing_mat]) - 1)
			_check(_seed_craft_profile(partial_map, {id: 2}, {}, [&"", &"", &"", &""], {}, 5), "准备单材料不足样本")
			_assert_craft_rejected(id, 1, "缺材料 %s 的 %s" % [String(missing_mat), String(id)])
			var prev := _player.preview_base_craft(_craft_req(id, 1))
			_check(prev.error.contains("缺少") and prev.max_craftable == 0, "缺料错误明确提示缺少与最大可制为 0 " + String(id))

	# 批量只够一部分时整批拒绝，禁止暗减数量部分成交。
	_check(_seed_craft_profile({CLOTH: 11, IRON: 10}, {SMALL: 1}, {}, [&"", &"", &"", &""], {}, 5), "准备批量部分材料不足样本")
	_assert_craft_rejected(SMALL, 6, "小型血针布 11 不够 6 支需 12 布")

	# 验收 08：材料为零（空字典或显式 0 键）拒绝。
	for id in [SMALL, MEDIUM, LARGE, SPECIAL]:
		_check(_seed_craft_profile({}, {id: 1}, {}, [&"", &"", &"", &""], {}, 5), "准备全零材料字典")
		_assert_craft_rejected(id, 1, "空材料字典拒绝 " + String(id))
		var zero_map := {}
		for mk in _recipe_for(id):
			zero_map[mk] = 0
		_check(_seed_craft_profile(zero_map, {}, {}, [&"", &"", &"", &""], {}, 5), "准备显式零余额材料样本")
		_assert_craft_rejected(id, 1, "显式零余额材料拒绝 " + String(id))

	# 验收 09：数量类型与范围非法拒绝。
	_check(_seed_craft_profile({CLOTH: 5000, IRON: 5000}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备非法数量测试材料")
	for bad_q in [0, -1, -100, 1.5, 2.0, "2", "2.0", "", "  ", true, false, null, [1], {"n": 1}]:
		_assert_craft_rejected(SMALL, bad_q, "拒绝非法制作数量 %s" % str(bad_q))

	# 验收 10（ID 部分）：非法消耗品 ID 与类型拒绝。
	for bad_id in [&"", "", &"core:consumable/nope", &"core:loot/wooden_bowl", &"core:material/cloth", 123, 1.5, true, null, [SMALL], {"id": SMALL}]:
		_assert_craft_rejected(bad_id, 1, "拒绝非法消耗品 ID %s" % str(bad_id))

	# 验收 11：超大数量、乘法与累计溢出拒绝，且预览数值不反绕成负需求。
	_check(_seed_craft_profile({CLOTH: Profile.MAX_COUNT, IRON: Profile.MAX_COUNT}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备材料上限样本用于溢出测试")
	var over_prev := _player.preview_base_craft(_craft_req(SMALL, Profile.MAX_COUNT))
	var found_cloth = null
	for line in over_prev.materials:
		if line.material_id == CLOTH:
			found_cloth = line
	_check(not over_prev.valid and found_cloth != null and found_cloth.total_quantity == -1 and found_cloth.missing_quantity == -1, "乘法溢出预览 total/missing 标记为 -1 不反绕")
	_check(over_prev.max_craftable == int(Profile.MAX_COUNT / 2) and over_prev.warehouse_quantity == 0, "溢出失败预览仍保留正确最大可制数")
	_assert_craft_rejected(SMALL, Profile.MAX_COUNT, "MAX_COUNT 数量因乘法溢出整批拒绝")
	_assert_craft_rejected(SMALL, Profile.MAX_COUNT + 1, "超过 MAX_COUNT 的整数数量拒绝")
	_assert_craft_rejected(SMALL, float(Profile.MAX_COUNT), "浮点形式大数量拒绝")
	var floor_max: int = Profile.MAX_COUNT / 2
	var floor_prev := _player.preview_base_craft(_craft_req(SMALL, floor_max))
	var over_one_prev := _player.preview_base_craft(_craft_req(SMALL, floor_max + 1))
	_check(floor_prev.valid and floor_prev.max_craftable == floor_max and not over_one_prev.valid, "布 MAX_COUNT 下 small 边界 max_craftable 恰好可做、+1 溢出拒绝")

func _test_craft_recipe_validation() -> void:
	var base_prof: Profile = _player._module.current.clone()
	_check(base_prof != null, "克隆纯计算测试档案")
	if base_prof == null:
		return
	base_prof.materials = {CLOTH: 100, IRON: 100, LEATHER: 100, STEEL: 100}
	base_prof.warehouse_limit_grams = 10000

	# 纯计算层坏配方样本：空表、非字典、未知材料、非法类型键、0/负/浮点/字符串配方量。
	var bad_recipe_variants: Array = [
		{},
		"not_a_dict",
		{&"core:material/not_exist": 1},
		{123: 1},
		{CLOTH: 0, IRON: 1},
		{CLOTH: -2, IRON: 1},
		{CLOTH: 1.5, IRON: 1},
		{CLOTH: "2", IRON: 1},
		{CLOTH: 2, IRON: Profile.MAX_COUNT + 1},
	]
	for bad_recipe in bad_recipe_variants:
		var custom_recipes := _base_recipes.duplicate(true)
		custom_recipes[SMALL] = bad_recipe
		var calc := ConsumableCalc.new(_consumable_defs, _material_defs, custom_recipes)
		var prof_copy: Profile = base_prof.clone()
		var before_mats: Dictionary = prof_copy.materials.duplicate()
		var prev := calc.preview_base_craft(prof_copy, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0))
		var err := calc.apply_base_craft(prof_copy, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0))
		_check(not prev.valid and prev.error != "" and err != "" and prof_copy.materials == before_mats, "坏配方样本被纯计算层拒绝且不改档案 " + str(bad_recipe))

	# 消耗品定义检查：heal_amount=0、cooldown_duration=0 或空冷却组均拒绝医疗制作。
	var bad_defs: Array = [
		ConsumableDef.create(SMALL, "零恢复针", null, 0, &"healing", 20),
		ConsumableDef.create(SMALL, "零冷却针", null, 15, &"healing", 0),
		ConsumableDef.create(SMALL, "空冷却组针", null, 15, &"", 20),
	]
	for bad_def in bad_defs:
		var defs := _consumable_defs.duplicate()
		defs[SMALL] = bad_def
		var calc2 := ConsumableCalc.new(defs, _material_defs, _base_recipes)
		_check(not calc2.preview_base_craft(base_prof, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0)).valid and calc2.apply_base_craft(base_prof, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0)) != "", "无效消耗品定义拒绝医疗制作 " + String(bad_def.get_display_name()))

	# 缺失配方、未注入材料定义、1 参旧构造均安全拒绝制作且不崩溃。
	var no_small_recipe := _base_recipes.duplicate(true)
	no_small_recipe.erase(SMALL)
	var calc_missing := ConsumableCalc.new(_consumable_defs, _material_defs, no_small_recipe)
	_check(not calc_missing.preview_base_craft(base_prof, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0)).valid and calc_missing.build_base_craft_snapshot(base_prof, 0).recipes.size() == 3, "缺少某档配方时仅该档不可制且快照其余保留")
	var calc_no_mats := ConsumableCalc.new(_consumable_defs, {}, _base_recipes)
	_check(not calc_no_mats.preview_base_craft(base_prof, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0)).valid, "未注入材料定义时配方材料校验拒绝")
	var calc_one_arg := ConsumableCalc.new(_consumable_defs)
	_check(calc_one_arg.build_snapshot(base_prof, 1) != null and not calc_one_arg.preview_base_craft(base_prof, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0)).valid and calc_one_arg.apply_base_craft(base_prof, ConsumableContracts.BaseCraftRequest.new(SMALL, 1, 0)) != "", "旧 1 参构造保留原能力且制作安全拒绝")

	# Manager 级坏配方只影响对应血针；7 参未注入配方 Manager 制作安全拒绝。
	var custom_bad := _base_recipes.duplicate(true)
	custom_bad[SMALL] = {}
	var mgr_bad := _make_extra_craft_manager(custom_bad, true)
	var bad_opened: bool = mgr_bad != null and mgr_bad.open_profile(CONFIG)
	_check(bad_opened, "坏配方附加 Manager 可独立建档")
	if bad_opened and mgr_bad != null:
		var extra_candidate: Profile = mgr_bad._module.current.clone()
		extra_candidate.materials = {CLOTH: 20, IRON: 10}
		extra_candidate.warehouse_consumables = {}
		_check(mgr_bad._commit(extra_candidate), "坏配方附加档写入材料样本")
		var bad_res = mgr_bad.craft_base_consumables(ConsumableContracts.BaseCraftRequest.new(SMALL, 1, mgr_bad._revision))
		var good_res = mgr_bad.craft_base_consumables(ConsumableContracts.BaseCraftRequest.new(MEDIUM, 1, mgr_bad._revision))
		_check(not bad_res.success and bad_res.crafted_quantity == 0 and good_res.success and good_res.snapshot.get_recipe(MEDIUM).warehouse_quantity == 1, "单档坏配方不影响其他档正常制作")
	_check(_extra_craft_snap_clean(), "附加 Manager 测试后当前内存状态受控")

	var mgr_noinj := _make_extra_craft_manager({}, false)
	var noinj_opened: bool = mgr_noinj != null and mgr_noinj.open_profile(CONFIG)
	_check(noinj_opened, "7 参未注入配方 Manager 可正常建档")
	if noinj_opened and mgr_noinj != null:
		var noinj_res = mgr_noinj.craft_base_consumables(ConsumableContracts.BaseCraftRequest.new(SMALL, 1, int(mgr_noinj._revision)))
		var noinj_snap = mgr_noinj.get_base_craft_snapshot()
		_check(noinj_snap != null and noinj_snap.recipes.is_empty() and not noinj_res.success and noinj_res.crafted_quantity == 0, "未注入配方时快照空且提交安全拒绝")

func _extra_craft_snap_clean() -> bool:
	return _player.get_base_craft_snapshot() != null

func _make_extra_craft_manager(recipes_arg: Dictionary, pass_recipes: bool) -> Manager:
	var st := Storage.new()
	root.add_child(st)
	var mgr: Manager
	if pass_recipes:
		mgr = Manager.new(st, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(), _loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, _consumable_defs, recipes_arg)
	else:
		mgr = Manager.new(st, root.get_node("AllCardData").get_cards(), root.get_node("AllWeaponData").get_weapons(), _loot_defs, _material_defs, CONFIG.initial_warehouse_limit_grams, _consumable_defs)
	var slot := "loadout_craft_extra_%d_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec(), _extra_craft_paths.size()]
	mgr._slot_id = slot
	var path: String = Storage.SAVE_DIR + slot + ".json"
	_extra_craft_paths.append(path)
	_extra_craft_cleanups.append(func() -> void:
		if is_instance_valid(st):
			st.unload_current_save()
			st.delete_save(slot)
		for suffix in ["", ".tmp", ".bak"]:
			var target: String = path + suffix
			if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
				DirAccess.remove_absolute(target)
		if is_instance_valid(st):
			st.free()
	)
	return mgr

func _on_craft_reentry_probe(ctx: Dictionary) -> void:
	ctx["staged_seen"] = _player._module.staged != null
	var rev := int(_player._revision)
	var inner := _player.craft_base_consumables(ConsumableContracts.BaseCraftRequest.new(SMALL, 1, rev))
	ctx["inner_success"] = inner.success
	ctx["inner_error"] = inner.error
	ctx["snapshot_seen"] = _player.get_base_craft_snapshot()
	ctx["calls"] = int(ctx.get("calls", 0)) + 1

func _test_craft_revision_repeat_active() -> void:
	# 验收 15：过期 revision 拒绝并携带最新快照；外部变更后旧 revision 亦拒绝。
	_check(_seed_craft_profile({CLOTH: 30, IRON: 20}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备 revision 测试样本")
	var r1 := _player.craft_base_consumables(_craft_req(SMALL, 2))
	_check(r1.success and r1.snapshot.revision > 0, "初次制作成功建立新 revision")
	var stale_rev: int = r1.snapshot.revision - 1
	var stale_res := _player.craft_base_consumables(_craft_req(SMALL, 1, stale_rev))
	_check(not stale_res.success and stale_res.crafted_quantity == 0 and stale_res.snapshot.revision == int(_player._revision) and stale_res.snapshot.get_recipe(SMALL).warehouse_quantity == 2, "过期 revision 提交拒绝且返回最新未变快照")
	_check(stale_res.error.contains("过期") or stale_res.error.contains("已更新"), "过期 revision 错误原因明确")
	_check(_seed_craft_profile({CLOTH: 30, IRON: 20}, {SMALL: 2}, {}, [&"", &"", &"", &""], {}, 5), "外部 _commit 改变状态与 revision")
	var stale_prev := _player.preview_base_craft(_craft_req(SMALL, 1, stale_rev))
	_check(not stale_prev.valid and (stale_prev.error.contains("过期") or stale_prev.error.contains("已更新")), "外部变更后旧 revision 预览拒绝")

	# 验收 16：同请求快速重放第二次被版本拒绝；save_started 同步重入被拒且无重复收益。
	var replay_req := _craft_req(SMALL, 2, int(_player._revision))
	var first_rep := _player.craft_base_consumables(replay_req)
	var stock_after_first: int = first_rep.snapshot.get_recipe(SMALL).warehouse_quantity if first_rep.success else -1
	var mat_after_first := _mat_balances()
	var second_rep := _player.craft_base_consumables(replay_req)
	_check(first_rep.success and not second_rep.success and second_rep.crafted_quantity == 0, "同一请求对象快速重放第二次被 revision 拒绝")
	_check(second_rep.snapshot.get_recipe(SMALL).warehouse_quantity == stock_after_first and _mat_balances() == mat_after_first, "重复提交后库存与材料只发生一次变化")

	var ctx := {"staged_seen": false, "inner_success": true, "inner_error": "", "snapshot_seen": null, "calls": 0}
	var rev_before_outer := int(_player._revision)
	var stock_before_outer: int = _player.get_base_craft_snapshot().get_recipe(SMALL).warehouse_quantity
	_storage.save_started.connect(_on_craft_reentry_probe.bind(ctx), CONNECT_ONE_SHOT)
	var outer := _player.craft_base_consumables(_craft_req(SMALL, 1, rev_before_outer))
	_check(outer.success and outer.crafted_quantity == 1 and int(ctx["calls"]) == 1 and bool(ctx["staged_seen"]) and not bool(ctx["inner_success"]), "外层制作成功，save_started 重入制作被拒绝")
	var seen_snap = ctx["snapshot_seen"]
	_check(seen_snap != null and seen_snap.get_recipe(SMALL).warehouse_quantity == stock_before_outer and seen_snap.revision == rev_before_outer and not seen_snap.can_operate, "保存进行中外部只读到旧库存且不开放操作")
	_check(outer.snapshot.get_recipe(SMALL).warehouse_quantity == stock_before_outer + 1, "外层提交后成品仅增加一次")

	# 验收 17：远征活动标记期间全部四档拒绝预览与制作，清除后恢复。
	_check(_seed_craft_profile({CLOTH: 100, IRON: 100, LEATHER: 100, STEEL: 100}, {}, {}, [&"", &"", &"", &""], {}, 5), "准备远征门禁材料样本")
	_check(_player.save_with_expedition_marker(true), "设置远征活动标记")
	var active_snap := _player.get_base_craft_snapshot()
	_check(active_snap != null and not active_snap.can_operate, "远征活动中制作快照 can_operate=false")
	for id in [SMALL, MEDIUM, LARGE, SPECIAL]:
		var prev_a := _player.preview_base_craft(_craft_req(id, 1))
		var res_a := _player.craft_base_consumables(_craft_req(id, 1))
		_check(not prev_a.valid and prev_a.error.contains("远征") and not res_a.success and res_a.crafted_quantity == 0 and res_a.error.contains("远征"), "远征活动中拒绝制作 " + String(id))
	_check(_player.save_with_expedition_marker(false) and _player.craft_base_consumables(_craft_req(SMALL, 1)).success, "清除远征标记后恢复制作")

	# Entry 边界委托与空 Manager/null 请求安全。
	var entry := root.get_node("PlayerLoadoutSystem")
	var original_manager = entry._manager
	entry._manager = _player
	var es: ConsumableContracts.BaseCraftSnapshot = entry.get_base_craft_snapshot()
	_check(es != null and es.recipes.size() == 4, "Entry 返回基地制作快照")
	_check(entry.preview_base_craft(_craft_req(SMALL, 1)).valid, "Entry 预览委托成功")
	var entry_craft: ConsumableContracts.BaseCraftResult = entry.craft_base_consumables(_craft_req(SMALL, 1))
	_check(entry_craft.success and entry_craft.crafted_quantity == 1, "Entry 制作委托成功")
	_check(entry.craft_base_consumables(null).success == false and not entry.preview_base_craft(null).valid, "Entry 拒绝 null 请求")
	entry._manager = null
	_check(entry.get_base_craft_snapshot() == null and not entry.preview_base_craft(_craft_req(SMALL, 1)).valid and not entry.craft_base_consumables(_craft_req(SMALL, 1)).success, "Entry 无 Manager 时三个医疗接口均安全失败")
	entry._manager = original_manager
	_check(entry._manager == original_manager, "医疗 Entry 测试后恢复原 Manager")

func _test_craft_save_failure_and_reload() -> void:
	# 验收 18：写盘失败后材料、成品、魂、战利品、内存引用、revision 与磁盘完整回滚。
	_check(_seed_craft_profile({CLOTH: 30, IRON: 20, LEATHER: 15, STEEL: 10}, {SMALL: 2}, {}, [&"", &"", &"", &""], {BOWL: 2}, 12, 64), "准备写盘回滚样本")
	var seed_large := _player.craft_base_consumables(_craft_req(LARGE, 2))
	_check(seed_large.success and seed_large.snapshot.get_recipe(LARGE).warehouse_quantity == 2, "预先制作 2 支大型血针作为存量")
	var before_state := _craft_state()
	var before_rev := int(_player._revision)
	var before_file := FileAccess.get_file_as_string(_path)
	var current_ref: Profile = _player._module.current

	var ctx := {"snapshot_seen": null, "calls": 0}
	_storage.save_started.connect(_on_craft_reentry_probe.bind(ctx), CONNECT_ONE_SHOT)
	_block_write()
	var fail_req := _craft_req(LARGE, 3, before_rev)
	var failed := _player.craft_base_consumables(fail_req)
	_check(not failed.success and failed.crafted_quantity == 0 and failed.error != "" and failed.error.contains("保存失败"), "写盘失败返回明确保存失败原因与 0 产出")
	_check(failed.snapshot != null and failed.snapshot.revision == before_rev and failed.snapshot.get_recipe(LARGE).warehouse_quantity == 2, "失败结果快照与保存前库存一致")
	_check(_player._module.staged == null and _player._module.current == current_ref and int(_player._revision) == before_rev, "写盘失败后解除 staged 且原模型对象与 revision 不变")
	_check(_craft_state() == before_state and FileAccess.get_file_as_string(_path) == before_file, "写盘失败后内存全部字段与磁盘文件字节不变")
	_unblock_write()
	var retried := _player.craft_base_consumables(fail_req)
	_check(retried.success and retried.crafted_quantity == 3 and retried.snapshot.get_recipe(LARGE).warehouse_quantity == 5, "解除写盘故障后用原请求原地重试成功（产出共 5）")

	# 验收 19：成功后重新读档完全一致，schema v3 / format 1 不变，赠品不重复发。
	_check(_seed_craft_profile({CLOTH: 10, IRON: 10}, {}, {}, [&"", &"", &"", &""], {}, 7), "清空仓库血针准备赠品不重发验证")
	_check(_player.craft_base_consumables(_craft_req(SMALL, 3)).success, "从零仓库血针制作 3 支小型血针")
	var expected_state := _craft_state()
	_check(_reload(), "制作后卸载并从磁盘重载")
	_check(_craft_state() == expected_state and _mat_balances().get(CLOTH, -1) == 4 and _mat_balances().get(IRON, -1) == 7, "重读后材料、成品、魂与库存与制作后完全一致")
	_check(_player.get_consumable_snapshot().get_warehouse_quantity(SMALL) == 3, "重读后仓库血针数量精确且不重新发放赠品")
	var env: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))
	var mod_data: Dictionary = env["modules_data"]["player_profile"]
	_check(int(env.get("format_version", 0)) == 1 and int(mod_data.get("schema_version", 0)) == 3 and mod_data.has("warehouse_consumables") and mod_data.has("materials"), "存档全局 format_version=1 且模块 schema_version=3 不变")
	_check(int(mod_data["warehouse_consumables"].get(String(SMALL), 0)) == 3, "磁盘 JSON 中成品写入 warehouse_consumables")
	_check(_player.open_profile(CONFIG), "再次 open_profile 幂等")
