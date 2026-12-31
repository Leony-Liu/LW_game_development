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
var _earned_expedition_soul := 0
var _extraction_requirement := 0
var _workbench_session: CardWorkbenchSession
var _loot_cargo: LootCargo
var _max_hp: float = 0.0
var _current_hp: float = 0.0
var _backpack_consumables: Dictionary[StringName, int] = {}
var _quick_slots: Array[StringName] = [&"", &"", &"", &""]
var _consumable_defs: Dictionary = {}
var _consumable_calc: ConsumableCalc
var _consumable_revision: int = 0
var _medical_recipes: Dictionary = {}
var _medical_order: Array[StringName] = []
var _medical_trade_active: bool = false


# 创建武器副本、空战利品容器与独立消耗品副本，全部成功后才发布本次数据。
func initialize_from_weapon(
	source: WeaponInstance, initial_soul: int, pool_source: Callable,
	initial_max_hp: float, initial_current_hp: float, loot_definitions: Dictionary,
	carried_limit_grams: int, storage_limit_grams: int,
	consumable_definitions: Dictionary = {}, initial_backpack_consumables: Variant = null,
	initial_quick_slots: Variant = null, medical_recipes: Variant = null,
	extraction_requirement: int = 10
) -> bool:
	clear()
	if extraction_requirement <= 0:
		push_error("[ExpeditionPlayerData] 撤离门槛必须为正整数。")
		return false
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
	var next_recipes := {}
	var next_order: Array[StringName] = []
	if medical_recipes != null:
		if not (medical_recipes is Dictionary):
			push_error("[ExpeditionPlayerData] 初始化失败：远征制作配方容器类型无效。")
			return false
		for raw_key: Variant in medical_recipes:
			if not (raw_key is String or raw_key is StringName):
				push_error("[ExpeditionPlayerData] 初始化失败：远征配方 ID 类型无效。")
				return false
			var recipe_id := StringName(raw_key)
			var raw_cost: Variant = medical_recipes[raw_key]
			if (
				recipe_id == &"" or next_recipes.has(recipe_id)
				or not consumable_definitions.has(recipe_id)
				or not (raw_cost is int) or int(raw_cost) < 1 or int(raw_cost) > Profile.MAX_COUNT
			):
				push_error("[ExpeditionPlayerData] 初始化失败：远征配方引用或魂单价无效 %s。" % String(recipe_id))
				return false
			next_recipes[recipe_id] = int(raw_cost)
			next_order.append(recipe_id)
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
	_extraction_requirement = extraction_requirement
	_workbench_session = session
	_loot_cargo = cargo
	_max_hp = initial_max_hp
	_current_hp = initial_current_hp
	_backpack_consumables = next_backpack.duplicate()
	_quick_slots = next_slots.duplicate()
	_consumable_defs = consumable_definitions.duplicate()
	_consumable_calc = calc
	_consumable_revision = 0
	_medical_recipes = next_recipes.duplicate()
	_medical_order = next_order.duplicate()
	_medical_trade_active = false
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


# 仅供遭遇胜利结算，先同步累计量，确保钱包通知时两项数据一致。
func grant_encounter_soul(amount: int) -> bool:
	if _wallet == null or not _wallet.can_add_soul(amount) or amount > 9223372036854775807 - _earned_expedition_soul:
		return false
	_earned_expedition_soul += amount
	if not _wallet.add_soul(amount):
		_earned_expedition_soul -= amount
		return false
	return true


# 累计获魂独立于钱包支出、退款和调试改值。
func get_earned_soul() -> int:
	return _earned_expedition_soul


# 远征结束后使旧数据的撤离资格失效。
func is_extraction_unlocked() -> bool:
	return _extraction_requirement > 0 and _earned_expedition_soul >= _extraction_requirement


# 同步提供累计值、门槛、资格和可用余额的独立展示副本。
func build_extraction_progress() -> Dictionary:
	return {
		"earned": _earned_expedition_soul, "required": _extraction_requirement,
		"unlocked": is_extraction_unlocked(), "balance": _wallet.get_soul_balance() if _wallet != null else 0,
	}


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


# 只读预览医疗付费制作：按注入正式配方、当前钱包与随身容器计算最大可制数与总费用，不修改任何状态。
func preview_medical_craft(request: Variant) -> ExpeditionConsumableContracts.MedicalCraftPreview:
	var preview := ExpeditionConsumableContracts.MedicalCraftPreview.new()
	preview.revision = _consumable_revision
	if _consumable_calc == null or _wallet == null:
		preview.error = "远征消耗品数据不可用。"
		return preview
	if request == null or not (request is ExpeditionConsumableContracts.MedicalCraftRequest):
		preview.error = "制作请求无效。"
		return preview
	var parsed := _parse_medical_recipe(request.content_id)
	preview.content_id = parsed["id"]
	if not bool(parsed["ok"]):
		preview.error = String(parsed["error"])
		return preview
	var unit_cost: int = parsed["unit_cost"]
	var definition: ConsumableDefinition = parsed["def"]
	preview.unit_soul_cost = unit_cost
	preview.display_name = definition.get_display_name()
	preview.total_soul_cost = 0
	if not _consumable_calc.validate_carried_containers(_backpack_consumables, _quick_slots):
		preview.error = "随身消耗品容器数据异常。"
		return preview
	var carried := _carried_count_now()
	var remaining := maxi(0, Profile.CONSUMABLE_CAPACITY - carried)
	var soul := _wallet.get_soul_balance()
	if soul < 0:
		preview.error = "魂余额数据异常。"
		return preview
	var soul_max := _max_soul_craftable(soul, unit_cost)
	preview.max_craftable = maxi(0, mini(remaining, mini(soul_max, Profile.MAX_COUNT)))
	if request.quantity is int:
		preview.quantity = int(request.quantity)
	if not (request.expected_revision is int) or int(request.expected_revision) != _consumable_revision:
		preview.error = "当前数据已变化，请重新选择（请求过期）。"
		return preview
	if not (request.quantity is int):
		preview.error = "制作数量必须是整数（制作数量无效）。"
		return preview
	var qty := int(request.quantity)
	if qty < 1:
		preview.error = "制作数量无效：数量必须至少为 1。"
		return preview
	if qty > Profile.MAX_COUNT:
		preview.error = "制作数量无效：超出安全上限。"
		return preview
	var total_cost := _checked_soul_total(unit_cost, qty)
	if total_cost < 0:
		preview.total_soul_cost = -1
		preview.error = "制作总费用超出数值安全上限。"
		return preview
	preview.total_soul_cost = total_cost
	if remaining <= 0:
		preview.error = "随身消耗品已满。"
		return preview
	if qty > remaining:
		preview.error = "随身消耗品容量不足（剩余 %d 支，请求 %d 支）。" % [remaining, qty]
		return preview
	if total_cost > soul:
		preview.error = "魂不足（需要 %d 魂，当前 %d 魂）。" % [total_cost, soul]
		return preview
	preview.can_craft = true
	preview.error = ""
	return preview


# 提交医疗付费制作：先全量验证候选背包再一次性替换背包并扣魂，失败保持原状态不变。
func craft_medical_consumable(request: Variant) -> String:
	if _medical_trade_active:
		return "当前正在处理另一笔医疗交易。"
	if _consumable_calc == null or _wallet == null:
		return "远征消耗品数据不可用。"
	_medical_trade_active = true
	var reason := _craft_medical_inner(request)
	_medical_trade_active = false
	return reason


# 内部付费制作实现：候选背包验证在扣魂前完成，钱包通知触发时背包与版本已是最终状态。
func _craft_medical_inner(request: Variant) -> String:
	var preview := preview_medical_craft(request)
	if not preview.can_craft:
		return preview.error
	if preview.total_soul_cost <= 0 or preview.total_soul_cost > _wallet.get_soul_balance():
		return "魂不足或总费用无效，交易未生效。"
	var candidate: Dictionary[StringName, int] = _backpack_consumables.duplicate()
	var slots_copy: Array[StringName] = _quick_slots.duplicate()
	var add_err := _consumable_calc.apply_add_carried(candidate, slots_copy, preview.content_id, preview.quantity)
	if add_err != "":
		return add_err
	if not _consumable_calc.validate_carried_containers(candidate, _quick_slots):
		return "提交前随身消耗品复核失败。"
	var prev_backpack := _backpack_consumables
	var prev_revision := _consumable_revision
	_backpack_consumables = candidate
	_consumable_revision += 1
	# 此处到扣款之间无任何信号或 await，钱包必定有足够余额；保底回滚分支同样不触发外部信号。
	if not _wallet.try_spend_soul(preview.total_soul_cost):
		_backpack_consumables = prev_backpack
		_consumable_revision = prev_revision
		return "魂余额在提交时复核失败，交易未生效。"
	return ""


# 仅供协调器两阶段领取在房间标记提交异常时回滚刚提交的未装备池与版本；不触碰钱包或四槽。
func _rollback_medical_receive(backpack_before: Dictionary, revision_before: int) -> void:
	var restored: Dictionary[StringName, int] = {}
	for raw_key: Variant in backpack_before:
		if (raw_key is String or raw_key is StringName) and backpack_before[raw_key] is int:
			restored[StringName(raw_key)] = int(backpack_before[raw_key])
	_backpack_consumables = restored
	_consumable_revision = revision_before


# 只读预检免费领取条件（补给合法性、数据版本与随身剩余容量），供协调器两阶段一次性提交使用。
func validate_medical_supply_receive(content_id: Variant, expected_revision: Variant) -> String:
	if _consumable_calc == null:
		return "远征消耗品数据不可用。"
	if content_id == null or not (content_id is String or content_id is StringName):
		return "免费补给道具 ID 无效。"
	var id := StringName(content_id)
	if id == &"" or not _consumable_defs.has(id) or _consumable_defs[id] == null:
		return "免费补给道具引用未知或配置异常。"
	var definition: ConsumableDefinition = _consumable_defs[id]
	if definition.get_heal_amount() <= 0 or definition.get_cooldown_duration() < 1:
		return "免费补给道具效果或冷却配置异常。"
	if not (expected_revision is int) or int(expected_revision) != _consumable_revision:
		return "当前数据已变化，请重新选择（请求过期）。"
	if not _consumable_calc.validate_carried_containers(_backpack_consumables, _quick_slots):
		return "随身消耗品容器数据异常。"
	var test_bag: Dictionary[StringName, int] = _backpack_consumables.duplicate()
	var slots_copy: Array[StringName] = _quick_slots.duplicate()
	return _consumable_calc.apply_add_carried(test_bag, slots_copy, id, 1)


# 在协调器已验证的免费领取流程中把 1 件补给放入未装备背包；不扣魂、不治疗、不自动装备、不发信号。
func receive_medical_supply(content_id: Variant, expected_revision: Variant) -> String:
	if _medical_trade_active:
		return "当前正在处理另一笔医疗交易。"
	if _consumable_calc == null:
		return "远征消耗品数据不可用。"
	_medical_trade_active = true
	var reason := _receive_medical_inner(content_id, expected_revision)
	_medical_trade_active = false
	return reason


# 内部免费入包实现：候选副本验证通过后一次替换未装备池并递增 revision，失败零写入。
func _receive_medical_inner(content_id: Variant, expected_revision: Variant) -> String:
	var pre_err := validate_medical_supply_receive(content_id, expected_revision)
	if pre_err != "":
		return pre_err
	var id := StringName(content_id)
	var candidate: Dictionary[StringName, int] = _backpack_consumables.duplicate()
	var slots_copy: Array[StringName] = _quick_slots.duplicate()
	var add_err := _consumable_calc.apply_add_carried(candidate, slots_copy, id, 1)
	if add_err != "":
		return add_err
	_backpack_consumables = candidate
	_consumable_revision += 1
	return ""


# 构建玩家侧医疗面板独立展示快照；免费补给字段由协调器按权威房间状态填入。
func build_medical_snapshot(can_operate: bool = false, operation_status: String = "", context_id: int = 0) -> ExpeditionConsumableContracts.MedicalFacilitySnapshot:
	var recipe_views: Array[ExpeditionConsumableContracts.MedicalRecipeView] = []
	var snapshot := ExpeditionConsumableContracts.MedicalFacilitySnapshot.new(recipe_views)
	snapshot.current_hp = _current_hp
	snapshot.max_hp = _max_hp
	snapshot.soul_balance = maxi(0, _wallet.get_soul_balance()) if _wallet != null else 0
	snapshot.capacity = Profile.CONSUMABLE_CAPACITY
	snapshot.revision = _consumable_revision
	snapshot.context_id = context_id
	var containers_ok := _consumable_calc != null and _consumable_calc.validate_carried_containers(_backpack_consumables, _quick_slots)
	snapshot.carried_count = _carried_count_now() if containers_ok else Profile.CONSUMABLE_CAPACITY
	snapshot.can_operate = can_operate and containers_ok and _wallet != null
	snapshot.operation_status = operation_status
	var remaining := maxi(0, Profile.CONSUMABLE_CAPACITY - snapshot.carried_count)
	for id in _medical_order:
		var parsed := _parse_medical_recipe(id)
		if bool(parsed["ok"]):
			var definition: ConsumableDefinition = parsed["def"]
			var cost: int = parsed["unit_cost"]
			var max_qty := maxi(0, mini(remaining, mini(_max_soul_craftable(snapshot.soul_balance, cost), Profile.MAX_COUNT))) if snapshot.can_operate else 0
			recipe_views.append(ExpeditionConsumableContracts.MedicalRecipeView.new(
				id, definition.get_display_name(), definition.get_icon(), definition.get_heal_amount(),
				definition.get_cooldown_duration(), definition.get_cooldown_group(), cost, max_qty, true, ""
			))
		else:
			var known_def := _consumable_defs.get(id) as ConsumableDefinition
			recipe_views.append(ExpeditionConsumableContracts.MedicalRecipeView.new(
				id, known_def.get_display_name() if known_def != null else String(id),
				known_def.get_icon() if known_def != null else null,
				known_def.get_heal_amount() if known_def != null else 0,
				known_def.get_cooldown_duration() if known_def != null else 0,
				known_def.get_cooldown_group() if known_def != null else &"",
				0, 0, false, String(parsed["error"])
			))
	snapshot.recipes = recipe_views
	return snapshot


# 解析注入的远征配方与正式消耗品定义，校验 ID、单价和效果冷却完整性。
func _parse_medical_recipe(content_id: Variant) -> Dictionary:
	if content_id == null or not (content_id is String or content_id is StringName):
		return {"ok": false, "id": &"", "def": null, "unit_cost": 0, "error": "消耗品 ID 无效。"}
	var id := StringName(content_id)
	if id == &"" or not _consumable_defs.has(id) or _consumable_defs[id] == null:
		return {"ok": false, "id": id, "def": null, "unit_cost": 0, "error": "未知消耗品 ID。"}
	var definition := _consumable_defs[id] as ConsumableDefinition
	if not _medical_recipes.has(id):
		return {"ok": false, "id": id, "def": definition, "unit_cost": 0, "error": "该消耗品没有远征制作配方，不能在此制作。"}
	if definition.get_heal_amount() <= 0 or definition.get_cooldown_duration() < 1 or definition.get_cooldown_group() == &"":
		return {"ok": false, "id": id, "def": definition, "unit_cost": 0, "error": "消耗品定义不完整，不能用于远征制作。"}
	var raw_cost: Variant = _medical_recipes[id]
	if not (raw_cost is int) or int(raw_cost) < 1 or int(raw_cost) > Profile.MAX_COUNT:
		return {"ok": false, "id": id, "def": definition, "unit_cost": 0, "error": "配方单价异常，无法制作。"}
	return {"ok": true, "id": id, "def": definition, "unit_cost": int(raw_cost), "error": ""}


# 当前未装备池与四槽合计件数（调用方需先通过容器校验或仅用于派生计数）。
func _carried_count_now() -> int:
	var total := 0
	for value: Variant in _backpack_consumables.values():
		if value is int and int(value) > 0:
			total += int(value)
	for slot_id in _quick_slots:
		if slot_id != &"":
			total += 1
	return total


# 魂可负担件数（向下取整，带整数除法告警豁免）。
@warning_ignore("integer_division")
func _max_soul_craftable(soul: int, unit_cost: int) -> int:
	if soul < 0 or unit_cost < 1:
		return 0
	return soul / unit_cost


# 正整数费用乘法防 int64 溢出；溢出返回 -1。
@warning_ignore("integer_division")
func _checked_soul_total(unit_cost: int, qty: int) -> int:
	if unit_cost < 1 or qty < 1 or unit_cost > 9223372036854775807 / qty:
		return -1
	return unit_cost * qty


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


# 清空生命值、消耗品副本、医疗配方副本与交易锁并释放本模型持有的远征数据。
func clear() -> void:
	_current_hp = 0.0
	_max_hp = 0.0
	_backpack_consumables.clear()
	_quick_slots = [&"", &"", &"", &""]
	_consumable_defs.clear()
	_consumable_calc = null
	_consumable_revision = 0
	_medical_recipes.clear()
	_medical_order.clear()
	_medical_trade_active = false
	_loot_cargo = null
	var session := _workbench_session
	_workbench_session = null
	if session != null:
		session.clear()
	_weapon_instance = null
	var wallet := _wallet
	_wallet = null
	_earned_expedition_soul = 0
	_extraction_requirement = 0
	if wallet != null:
		wallet.clear()
