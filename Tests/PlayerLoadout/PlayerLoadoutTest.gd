## 使用独立的本地测试槽和存档服务，验证玩家档的完整生命周期。
## 只允许隔离 CLI 环境，所有故障样本与临时文件都在测试结束时清理。
extends SceneTree

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const Settlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const CONFIG = preload("res://Scripts/NewGame.tres")

var _checks := 0
var _failures := 0
var _storage: Storage
var _player: Manager
var _slot: String
var _path: String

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
	var material_defs := {}
	for id in catalog.get_material_ids():
		material_defs[id] = catalog.get_material(id)
	_player = Manager.new(_storage, root.get_node("AllCardData").get_cards(),
		root.get_node("AllWeaponData").get_weapons(), loot_defs, material_defs,
		CONFIG.initial_warehouse_limit_grams)
	_player._slot_id = _slot
	if _test_creation():
		_test_transfer()
		_test_settlement()
		_test_invalid()
		_test_empty()
		_storage.unload_current_save()
		_storage.delete_save(_slot)
		_check(not FileAccess.file_exists(_path) and not FileAccess.file_exists(_path + ".bak"), "显式清理测试槽不残留恢复副本")
	_storage.free()
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix) or DirAccess.dir_exists_absolute(_path + suffix):
			_check(DirAccess.remove_absolute(_path + suffix) == OK, "清理 " + suffix)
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
	_check(_player._module.get_schema_version(&"PROFILE") == 2 and _player.get_expedition_block_reason().is_empty(), "PROFILE v2 与初始可出征")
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
	var request := Manager.TransferRequest.new(weapon.unique_id, "combat_deck", uid)
	var full := Manager.TransferRequest.new(weapon.unique_id, "reserve_deck", weapon.reserve_deck.get_cards()[0].unique_id)
	if weapon.combat_deck.get_cards().size() == weapon.COMBAT_LIMIT:
		_check(_player.transfer_card(full).weapon == null, "牌组上限")
	var stale := Manager.TransferRequest.new("stale", "combat_deck", uid)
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

# 只在远征活动期间提交一次，失败保留标记和余额。
func _test_settlement() -> void:
	var result := Settlement.new(1, "", 2, 3, 4, 5)
	_check(not _player.commit_extraction(result), "未出征不得结算")
	_check(_player.save_with_expedition_marker(true) and _reload() and _player.was_expedition_active(), "中断标记")
	_check(not _player.commit_extraction(Settlement.new(1, "", -1)), "拒绝负数")
	_block_write()
	_check(not _player.commit_extraction(result), "拒绝保存失败的结算")
	_check(_player.was_expedition_active() and _player.get_material_balances().wood == 0, "无部分入账")
	_unblock_write()
	_check(_player.commit_extraction(result), "重试结算")
	_check(not _player.commit_extraction(result), "拒绝重复入账")
	_check(_reload() and not _player.was_expedition_active(), "结束标记重载")
	_check(_player.get_material_balances() == {"wood": 2, "iron": 3, "steel": 4, "gold": 5}, "材料重载")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path)).modules_data.player_profile
	_check(raw.schema_version == 2 and raw.has("warehouse_loot") and raw.warehouse_limit_grams == 10000, "v2 存档字段")
	_check(raw.materials.has("core:material/iron") and raw.materials.size() == 3 and raw.prototype_gold == 5, "黄金独立")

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
