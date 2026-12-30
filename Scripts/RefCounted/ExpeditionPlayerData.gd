## 持有单次远征的生命值、独立武器、钱包、工作台会话、战利品容器与消耗品副本。
## 不访问存档或场景，也不负责战斗与结算。
class_name ExpeditionPlayerData
extends RefCounted

const ExpeditionWallet = preload("res://Scripts/RefCounted/ExpeditionWallet.gd")
const CardWorkbenchSession = preload("res://Scripts/RefCounted/CardWorkbenchSession.gd")
const CardOfferGenerator = preload("res://Scripts/RefCounted/CardOfferGenerator.gd")
const LootCargo = preload("res://Scripts/RefCounted/ExpeditionLootCargo.gd")
const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const ConsumableCalc = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const ExpeditionConsumableContracts = preload("res://ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd")

var _weapon_instance: WeaponInstance
var _wallet: ExpeditionWallet
var _workbench_session: CardWorkbenchSession
var _loot_cargo: LootCargo
var _max_hp: float = 0.0
var _current_hp: float = 0.0
var _backpack_consumables: Dictionary[StringName, int] = {}
var _quick_slots: Array[StringName] = [&"", &"", &"", &""]
var _consumable_defs: Dictionary = {}
var _consumable_calc: ConsumableCalc
var _consumable_revision: int = 0


# 创建武器副本、空战利品容器与独立消耗品副本，全部成功后才发布本次数据。
func initialize_from_weapon(
	source: WeaponInstance, initial_soul: int, pool_source: Callable,
	initial_max_hp: float, initial_current_hp: float, loot_definitions: Dictionary,
	carried_limit_grams: int, storage_limit_grams: int,
	consumable_definitions: Dictionary = {}, initial_backpack_consumables: Variant = null,
	initial_quick_slots: Variant = null
) -> bool:
	clear()
	if not is_finite(initial_max_hp) or not is_finite(initial_current_hp) or initial_current_hp <= 0.0 or initial_current_hp > initial_max_hp:
		push_error("[ExpeditionPlayerData] 初始化失败：生命值必须满足 0 < 当前 HP <= 最大 HP，且两者均为有限数值。")
		return false
	if initial_soul < 0:
		push_error("[ExpeditionPlayerData] 初始化失败：Soul 初值不能为负数。")
		return false
	if source == null:
		push_error("[ExpeditionPlayerData] 初始化失败：缺少来源武器。")
		return false
	if source.combat_deck == null or source.reserve_deck == null or source.combat_deck.container_id != "combat_deck" or source.reserve_deck.container_id != "reserve_deck":
		push_error("[ExpeditionPlayerData] 初始化失败：缺少有效的战斗或备用容器。")
		return false
	if not _valid_consumable_definitions(consumable_definitions):
		push_error("[ExpeditionPlayerData] 初始化失败：消耗品定义无效。")
		return false
	var raw_backpack: Variant = {} if initial_backpack_consumables == null else initial_backpack_consumables
	var raw_slots: Variant = [&"", &"", &"", &""] if initial_quick_slots == null else initial_quick_slots
	var calc := ConsumableCalc.new(consumable_definitions)
	var normalized := calc.normalize_carried_containers(raw_backpack, raw_slots)
	if normalized.is_empty():
		push_error("[ExpeditionPlayerData] 初始化失败：出征消耗品容器或容量无效。")
		return false
	var next_backpack: Dictionary[StringName, int] = normalized["unequipped"]
	var next_slots: Array[StringName] = normalized["slots"]
	var weapon := source.clone()
	if weapon == null:
		return false
	var cargo := LootCargo.new()
	var cargo_result := cargo.initialize(loot_definitions, carried_limit_grams, storage_limit_grams)
	if cargo_result != LootCargo.Result.OK:
		push_error("[ExpeditionPlayerData] 初始化战利品容器失败：%s。" % LootCargo.Result.keys()[cargo_result])
		return false
	var wallet := ExpeditionWallet.new()
	if not wallet.initialize(initial_soul):
		return false
	if not pool_source.is_valid():
		push_error("[ExpeditionPlayerData] 初始化失败：缺少必需的卡池查询接口。")
		wallet.clear()
		return false
	var session := CardWorkbenchSession.new()
	if not session.initialize(weapon, wallet, CardOfferGenerator.new(pool_source)):
		wallet.clear()
		return false
	_weapon_instance = weapon
	_wallet = wallet
	_workbench_session = session
	_loot_cargo = cargo
	_max_hp = initial_max_hp
	_current_hp = initial_current_hp
	_backpack_consumables = next_backpack.duplicate()
	_quick_slots = next_slots.duplicate()
	_consumable_defs = consumable_definitions.duplicate()
	_consumable_calc = calc
	_consumable_revision = 0
	return true


# 返回本次远征的最大生命值。
func get_max_hp() -> float:
	return _max_hp


# 返回最近一次提交的生命值，供下一次战斗使用。
func get_current_hp() -> float:
	return _current_hp


# 仅允许调试中的存活玩家设置合法生命，不经由死亡或治疗结算。
func debug_set_current_hp(value: float) -> bool:
	if not OS.is_debug_build() or _current_hp <= 0.0 or not is_finite(value) or value <= 0.0 or value > _max_hp:
		return false
	_current_hp = value
	return true


# 写入结算后的生命值，死亡记录为零，溢出的恢复量限于远征上限。
func commit_battle_health(current_hp: float) -> bool:
	if _max_hp <= 0.0 or not is_finite(current_hp) or current_hp < 0.0:
		return false
	_current_hp = minf(current_hp, _max_hp)
	return true


# 同一远征始终返回原会话，UI 关闭不应清理此对象。
func get_workbench_session() -> CardWorkbenchSession:
	return _workbench_session


# 返回本次远征拥有的钱包，不自动补建未初始化数据。
func get_wallet() -> ExpeditionWallet:
	return _wallet


# 供远征内部协调战利品业务，随玩家数据生命周期释放。
func get_loot_cargo() -> LootCargo:
	return _loot_cargo


# 返回本次远征背包未装备池与四槽的独立消耗品快照（不含仓库物品）。
func build_consumable_snapshot() -> ConsumableContracts.ConsumableSnapshot:
	if _consumable_calc == null:
		return null
	return _consumable_calc.build_carried_snapshot(_backpack_consumables, _quick_slots, _consumable_revision)


# 返回最终结算用的背包未装备池副本。
func get_backpack_consumables_snapshot() -> Dictionary:
	return _backpack_consumables.duplicate()


# 返回最终结算用的四槽副本。
func get_quick_slots_snapshot() -> Array[StringName]:
	return _quick_slots.duplicate()


func get_consumable_revision() -> int:
	return _consumable_revision


# 探索阶段使用血针：满血拒绝、上限截断；未装备减堆叠，槽内清空对应槽且不自动补位。
func use_exploration_consumable(request: ExpeditionConsumableContracts.ExpeditionConsumableUseRequest) -> String:
	if _consumable_calc == null:
		return "远征消耗品数据不可用。"
	if request == null:
		return "使用请求无效。"
	if request.revision != _consumable_revision:
		return "请求过期：消耗品数量或槽位已变化，请重试。"
	var target_id: StringName = &""
	if request.from_quick_slot:
		if not (request.slot_index is int) or int(request.slot_index) < 0 or int(request.slot_index) >= Profile.QUICK_SLOT_COUNT:
			return "槽位索引无效。"
		target_id = _quick_slots[int(request.slot_index)]
		if target_id == &"":
			return "槽位为空，无法使用。"
	else:
		if not (request.content_id is String or request.content_id is StringName):
			return "消耗品 ID 无效。"
		target_id = StringName(request.content_id)
		if target_id == &"" or not _consumable_defs.has(target_id) or int(_backpack_consumables.get(target_id, 0)) < 1:
			return "背包中该消耗品数量不足或引用无效。"
	if not _consumable_defs.has(target_id):
		return "未知消耗品 ID。"
	var definition: ConsumableDefinition = _consumable_defs[target_id]
	var heal_amount := definition.get_heal_amount()
	if heal_amount <= 0:
		return "该消耗品没有治疗效果。"
	if _max_hp <= 0.0 or not is_finite(_max_hp) or not is_finite(_current_hp) or _current_hp <= 0.0:
		return "当前生命状态不可用。"
	if _current_hp >= _max_hp:
		return "当前生命值已满，无需使用血针。"
	var next_hp := minf(_max_hp, _current_hp + float(heal_amount))
	if not is_finite(next_hp) or next_hp < _current_hp:
		return "生命恢复数值无效。"
	var consume_error := (
		_consumable_calc.apply_consume_slot(_quick_slots, request.slot_index)
		if request.from_quick_slot
		else _consumable_calc.apply_consume_unequipped(_backpack_consumables, target_id)
	)
	if consume_error != "":
		return consume_error
	_current_hp = next_hp
	_consumable_revision += 1
	return ""


# 战斗内消耗指定快捷槽：只清槽并推进 revision，不改远征 HP 或未装备池、不发信号、不补位。
func consume_battle_quick_slot(slot_index: Variant, expected_content_id: Variant, expected_revision: Variant) -> String:
	if _consumable_calc == null:
		return "远征消耗品数据不可用。"
	if not (slot_index is int) or int(slot_index) < 0 or int(slot_index) >= Profile.QUICK_SLOT_COUNT:
		return "槽位索引无效。"
	if not (expected_revision is int) or int(expected_revision) != _consumable_revision:
		return "请求过期：快捷槽已变化。"
	if not (expected_content_id is String or expected_content_id is StringName):
		return "消耗品 ID 无效。"
	var expected_id := StringName(expected_content_id)
	if expected_id == &"":
		return "消耗品 ID 无效。"
	var index := int(slot_index)
	var target_id := _quick_slots[index]
	if target_id == &"":
		return "槽位为空，无法使用。"
	if target_id != expected_id or not _consumable_defs.has(target_id):
		return "槽位物品已变化或引用无效。"
	var consume_error := _consumable_calc.apply_consume_slot(_quick_slots, index)
	if consume_error != "":
		return consume_error
	_consumable_revision += 1
	return ""


# 非战斗探索下从未装备池装备或替换指定槽位，复用消耗品计算规则。
func equip_exploration_consumable(request: ConsumableContracts.ConsumableEquipRequest) -> String:
	if _consumable_calc == null or request == null:
		return "消耗品装备请求无效。"
	if request.revision != _consumable_revision:
		return "请求过期：消耗品槽位已变化，请重试。"
	var reason := _consumable_calc.apply_equip_containers(_backpack_consumables, _quick_slots, request.content_id, request.slot_index)
	if reason.is_empty():
		_consumable_revision += 1
	return reason


# 非战斗探索下卸下指定非空槽到未装备池，不自动补位。
func unequip_exploration_consumable(request: ConsumableContracts.ConsumableUnequipRequest) -> String:
	if _consumable_calc == null or request == null:
		return "消耗品卸下请求无效。"
	if request.revision != _consumable_revision:
		return "请求过期：消耗品槽位已变化，请重试。"
	var reason := _consumable_calc.apply_unequip_containers(_backpack_consumables, _quick_slots, request.slot_index)
	if reason.is_empty():
		_consumable_revision += 1
	return reason


# 非战斗探索下交换两个快捷槽内容。
func swap_exploration_consumables(request: ConsumableContracts.ConsumableSwapRequest) -> String:
	if _consumable_calc == null or request == null:
		return "消耗品交换请求无效。"
	if request.revision != _consumable_revision:
		return "请求过期：消耗品槽位已变化，请重试。"
	var reason := _consumable_calc.apply_swap_containers(_quick_slots, request.first_slot, request.second_slot)
	if reason.is_empty():
		_consumable_revision += 1
	return reason


func _valid_consumable_definitions(raw_defs: Dictionary) -> bool:
	for key in raw_defs:
		if not (key is String or key is StringName):
			return false
		var id := StringName(key)
		var definition := raw_defs[key] as ConsumableDefinition
		if id == &"" or definition == null or definition.get_content_id() != id or definition.get_heal_amount() <= 0:
			return false
	return true


# 提供远征拥有的武器，供远征系统检查或编辑完整双牌组。
func get_weapon_instance() -> WeaponInstance:
	return _weapon_instance


# 每次读取远征战斗容器的当前顺序副本。
func get_combat_deck() -> Array[CardInstance]:
	return _weapon_instance.combat_deck.get_cards() if _weapon_instance != null else []


# 每次读取远征备用容器的当前顺序副本。
func get_reserve_deck() -> Array[CardInstance]:
	return _weapon_instance.reserve_deck.get_cards() if _weapon_instance != null else []


# 清空生命值、消耗品副本并释放本模型持有的远征数据。
func clear() -> void:
	_current_hp = 0.0
	_max_hp = 0.0
	_backpack_consumables.clear()
	_quick_slots = [&"", &"", &"", &""]
	_consumable_defs.clear()
	_consumable_calc = null
	_consumable_revision = 0
	_loot_cargo = null
	var session := _workbench_session
	_workbench_session = null
	if session != null:
		session.clear()
	_weapon_instance = null
	var wallet := _wallet
	_wallet = null
	if wallet != null:
		wallet.clear()
