## 协调长期玩家状态、仓库分解、基地血针制作、消耗品配置、牌组操作及远征交接。
## 变更只写入独立候选，保存成功后才替换当前模型并递增运行期 revision。
extends RefCounted

const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Adapter = preload("res://PlayerLoadoutSystem/player_profile_save_module.gd")
const Calculator = preload("res://PlayerLoadoutSystem/warehouse_calculator.gd")
const ConsumableCalc = preload("res://PlayerLoadoutSystem/consumable_calculator.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const Settlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")

class TransferRequest:
	extends RefCounted
	var weapon_uid: String
	var source_id: String
	var card_uid: String

	# 请求只携带身份，绝不借用界面容器。
	func _init(weapon: String, source: String, card: String) -> void:
		weapon_uid = weapon
		source_id = source
		card_uid = card

class TransferResult:
	extends RefCounted
	var weapon: Weapon
	var error: String

	# 成功返回独立视图，失败返回可展示原因。
	func _init(reason: String, snapshot: Weapon = null) -> void:
		error = reason
		weapon = snapshot

var _slot_id := "player_profile"
var _module: Adapter
var _calculator: Calculator
var _consumable_calc: ConsumableCalc
var _cards: Dictionary
var _weapons: Dictionary
var _storage: Node
var _revision := 0
var _registered := false
var _opening := false

# 生命周期与唯一入口一致，存档服务及只读定义与基地配方通过入口注入。
func _init(
	storage: Node,
	cards: Dictionary,
	weapons: Dictionary,
	loot_definitions: Dictionary,
	material_definitions: Dictionary,
	initial_warehouse_limit_grams: int,
	consumable_definitions: Dictionary = {},
	base_recipes: Dictionary = {}
) -> void:
	_storage = storage
	_cards = cards
	_weapons = weapons
	_calculator = Calculator.new(loot_definitions, material_definitions)
	_consumable_calc = ConsumableCalc.new(consumable_definitions, material_definitions, base_recipes)
	_module = Adapter.new(cards, weapons, loot_definitions, material_definitions, initial_warehouse_limit_grams, consumable_definitions)
	_registered = initial_warehouse_limit_grams >= 1 and _storage.register_module(_module)

# 仅持有指定本地槽位时允许操作。
func _available() -> bool:
	return _registered and _storage.current_slot_id == _slot_id and _module.current != null

# 只有从未创建过的槽位才发放初始武器、初始仓库与初始消耗品赠品。
func open_profile(config: NewGameConfig) -> bool:
	if not _registered or _opening or _module.staged != null:
		return false
	if _available():
		return true
	if not _storage.current_slot_id.is_empty():
		return false
	_opening = true
	var path: String = _storage.SAVE_DIR + _slot_id + ".json"
	var opened: bool
	if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"):
		opened = _storage.load_slot(_slot_id)
	else:
		opened = _create_new(config)
	_opening = false
	if opened and _module.current != null:
		_revision += 1
	return opened

# 首次创建先校验完整候选与赠品配置，再落盘；失败释放空槽位供原地重试。
func _create_new(config: NewGameConfig) -> bool:
	if config == null or config.initial_warehouse_limit_grams < 1 or not _weapons.has(config.initial_weapon_id):
		push_error("[PlayerLoadoutManager] 新档初始配置或武器模板不可用。")
		return false
	if not _consumable_calc.validate_gift(config.initial_warehouse_consumables):
		push_error("[PlayerLoadoutManager] 新档初始消耗品赠品配置无效。")
		return false
	var template: WeaponData = _weapons[config.initial_weapon_id]
	for deck in [template.starting_combat_deck_card_ids, template.starting_reserve_deck_card_ids]:
		for id in deck:
			if not _cards.has(id):
				push_error("[PlayerLoadoutManager] 初始牌组缺少卡牌模板。")
				return false
	var weapon := Weapon.create_starting(template, _cards)
	if weapon == null:
		push_error("[PlayerLoadoutManager] 初始武器实例创建失败。")
		return false
	var candidate := Profile.new()
	candidate.owned_weapons.append(weapon)
	candidate.current_weapon_uid = weapon.unique_id
	candidate.warehouse_limit_grams = config.initial_warehouse_limit_grams
	for key in config.initial_warehouse_consumables:
		candidate.warehouse_consumables[StringName(key)] = int(config.initial_warehouse_consumables[key])
	if not _consumable_calc.validate_profile(candidate):
		push_error("[PlayerLoadoutManager] 新档模型未通过校验。")
		return false
	if not _storage.create_new_save(_slot_id, "Player", false):
		return false
	if not _commit(candidate):
		_storage.unload_current_save()
		return false
	return true

# 同步保存期间查询只看到旧模型；重入写请求被拒绝，成功后递增 revision。
func _commit(candidate: Profile) -> bool:
	if candidate == null or _module.staged != null or _storage.current_slot_id != _slot_id:
		return false
	_module.staged = candidate
	var saved: bool = _storage.save_game()
	if saved:
		_module.current = candidate
		_revision += 1
	_module.staged = null
	return saved

# 返回独立武器，场景销毁或外部编辑不会改变长期数据。
func get_weapon_snapshot() -> Weapon:
	if not _available():
		return null
	var weapon := _module.current.get_current_weapon()
	return weapon.clone() if weapon != null else null

# 仅为现有基地面板转换旧显示键，正式材料使用完整 ID。
func get_material_balances() -> Dictionary:
	if not _available():
		return {}
	var data := _module.current
	return {
		"wood": data.materials.get(&"core:material/wood", 0),
		"iron": data.materials.get(&"core:material/iron", 0),
		"steel": data.materials.get(&"core:material/steel", 0),
		"gold": data.prototype_gold,
	}

# 返回独立仓库快照，供基地仓库与分解台展示。
func get_warehouse_snapshot() -> Contracts.WarehouseSnapshot:
	if not _available():
		return null
	return _calculator.build_snapshot(_module.current, _revision)

# 复核请求版本与当前库存，实时预览不修改模型或写盘。
func preview_dismantle(request: Contracts.DismantleRequest) -> Contracts.DismantlePreview:
	if not _available():
		return Contracts.DismantlePreview.new(false, {}, {}, 0, 0, "玩家数据不可用。")
	var current := _module.current
	if request == null:
		return Contracts.DismantlePreview.new(false, {}, {}, 0, 0, "分解请求无效。")
	if request.revision != _revision:
		var weight := _calculator.calculate_weight(current.warehouse_loot)
		return Contracts.DismantlePreview.new(false, {}, {}, 0, maxi(0, weight), "仓库已更新，请按最新库存重新确认。")
	if current.expedition_was_active:
		return Contracts.DismantlePreview.new(false, {}, {}, 0, 0, "远征进行中，无法分解仓库物品。")
	return _calculator.preview_dismantle(current, request)

# 整批分解在候选档扣物品、加材料，仅保存一次；失败时原状态与文件不变。
func dismantle_loot(request: Contracts.DismantleRequest) -> Contracts.DismantleResult:
	if not _available() or _module.staged != null:
		return _dismantle_failed("当前无法提交分解请求。")
	var current := _module.current
	if current.expedition_was_active:
		return _dismantle_failed("远征进行中，无法分解仓库物品。")
	if request == null or request.revision != _revision:
		return _dismantle_failed("仓库已变化或请求已过期，请重新确认。")
	var preview := _calculator.preview_dismantle(current, request)
	if not preview.valid:
		return _dismantle_failed(preview.error)
	var candidate := current.clone()
	if candidate == null or not _calculator.apply_dismantle(candidate, preview) or not candidate.validate():
		return _dismantle_failed("分解结果未通过校验，仓库未变更。")
	if not _commit(candidate):
		return _dismantle_failed("分解保存失败，原仓库与材料已保留，请重试。")
	return Contracts.DismantleResult.new(true, "", get_warehouse_snapshot())

# 查询阻止新出征的原因；允许新出征时为空字符串。
func get_expedition_block_reason() -> String:
	if not _available():
		return "玩家数据不可用，无法开始远征。"
	var weight := _calculator.calculate_weight(_module.current.warehouse_loot)
	if weight < 0:
		return "基地仓库重量数据异常，请整理仓库后重试。"
	var limit: int = _module.current.warehouse_limit_grams
	if weight > limit:
		var needed := weight - limit
		return "基地仓库超重 %d g（当前 %d g / 上限 %d g），需减轻至少 %d g。请前往基地东侧的分解台（DismantleStation）分解战利品。" % [
			needed, weight, limit, needed
		]
	return ""

# 验证当前武器与来源，在候选牌组内移动同一 UID。
func transfer_card(request: TransferRequest) -> TransferResult:
	if not _available() or _module.current.expedition_was_active or request == null:
		return TransferResult.new("当前无法调整基地牌组。")
	if request.source_id not in ["combat_deck", "reserve_deck"] or request.weapon_uid != _module.current.current_weapon_uid:
		return TransferResult.new("武器或牌组已变化，请重新打开。")
	var candidate := _module.current.clone()
	if candidate == null or candidate.get_current_weapon() == null:
		return TransferResult.new("当前没有可编辑的武器。")
	var weapon := candidate.get_current_weapon()
	var source := weapon.combat_deck if request.source_id == "combat_deck" else weapon.reserve_deck
	var target := weapon.reserve_deck if source == weapon.combat_deck else weapon.combat_deck
	if source.find_card(request.card_uid) == null:
		return TransferResult.new("卡牌已不在原牌组，请重新操作。")
	if target.capacity >= 0 and target.get_cards().size() >= target.capacity:
		return TransferResult.new("实战牌组已满（20/20），请先移出一张卡牌。")
	if not source.transfer_to(target, request.card_uid) or not _commit(candidate):
		return TransferResult.new("移动或保存失败，原牌组已保留，请重试。")
	return TransferResult.new("", get_weapon_snapshot())

# 生成包含出征武器、双承重、背包未装备池与四槽副本的初始化请求；超重只拦截新出征。
func prepare_expedition() -> ExpeditionInitializationRequest:
	var weapon := get_weapon_snapshot()
	if weapon == null:
		return null
	if not _module.current.expedition_was_active and get_expedition_block_reason() != "":
		return null
	if not _consumable_calc.validate_profile(_module.current):
		return null
	return ExpeditionInitializationRequest.new(
		weapon, _module.current.carried_limit_grams, _module.current.storage_limit_grams,
		_module.current.backpack_consumables.duplicate(), _module.current.quick_slots.duplicate()
	)

# 当前仅用于中断后创建新远征。
func was_expedition_active() -> bool:
	return _available() and _module.current.expedition_was_active

# 切场前保存标记；超重时拒绝新置 active，已 active 的恢复路径与取消回滚不受影响。
func save_with_expedition_marker(active: bool) -> bool:
	if not _available():
		return false
	if active and not _module.current.expedition_was_active and get_expedition_block_reason() != "":
		return false
	var candidate := _module.current.clone()
	if candidate == null:
		return false
	candidate.expedition_was_active = active
	return _commit(candidate)

# 只接受当前活动远征的成功结果，箱内战利品入库、最终携带消耗品替换与清除标记一次提交。
func commit_extraction(result: Settlement) -> bool:
	if (
		not was_expedition_active() or result == null or not result.succeeded
		or result.operation_id <= 0 or _module.staged != null
	):
		return false
	var candidate := _module.current.clone()
	if candidate == null:
		return false
	if not _calculator.merge_loot(candidate, result.loot_quantities):
		return false
	var carried := _consumable_calc.normalize_carried_containers(result.backpack_consumables, result.quick_slots)
	if carried.is_empty():
		return false
	var next_backpack: Dictionary[StringName, int] = carried["unequipped"]
	var next_slots: Array[StringName] = carried["slots"]
	candidate.backpack_consumables = next_backpack.duplicate()
	candidate.quick_slots = next_slots.duplicate()
	candidate.expedition_was_active = false
	if not _consumable_calc.validate_profile(candidate):
		return false
	return _commit(candidate)

# 死亡或正式放弃共用损失提交：清空背包未装备池与四槽并清除活动标记，仓库与武器不变。
func commit_expedition_loss() -> bool:
	if not _available() or _module.staged != null or not _module.current.expedition_was_active:
		return false
	var candidate := _module.current.clone()
	if candidate == null:
		return false
	candidate.backpack_consumables.clear()
	candidate.quick_slots = [&"", &"", &"", &""]
	candidate.expedition_was_active = false
	if not _consumable_calc.validate_profile(candidate):
		return false
	return _commit(candidate)

# 构造携带最新快照的失败结果，供界面恢复同步版本。
func _dismantle_failed(reason: String) -> Contracts.DismantleResult:
	return Contracts.DismantleResult.new(false, reason, get_warehouse_snapshot())

# 返回独立的消耗品快照，包含仓库、背包未装备池与快捷槽。
func get_consumable_snapshot() -> ConsumableContracts.ConsumableSnapshot:
	if not _available():
		return null
	return _consumable_calc.build_snapshot(_module.current, _revision)

# 从仓库取出指定数量到背包未装备池，受背包 8 件总容量约束。
func withdraw_consumables(request: ConsumableContracts.ConsumableTransferRequest) -> ConsumableContracts.ConsumableActionResult:
	if not _consumable_request_ready(request):
		return _consumable_failed("当前无法取出消耗品（状态未就绪、请求过期或远征进行中）。")
	var candidate := _module.current.clone()
	if candidate == null:
		return _consumable_failed("无法创建候选玩家档。")
	var reason := _consumable_calc.apply_withdraw(candidate, request.quantities)
	return _commit_consumable_candidate(candidate, reason)

# 从未装备池存回仓库指定数量，不动快捷槽。
func deposit_consumables(request: ConsumableContracts.ConsumableTransferRequest) -> ConsumableContracts.ConsumableActionResult:
	if not _consumable_request_ready(request):
		return _consumable_failed("当前无法存回消耗品（状态未就绪、请求过期或远征进行中）。")
	var candidate := _module.current.clone()
	if candidate == null:
		return _consumable_failed("无法创建候选玩家档。")
	var reason := _consumable_calc.apply_deposit(candidate, request.quantities)
	return _commit_consumable_candidate(candidate, reason)

# 装备或替换指定快捷槽的一件消耗品。
func equip_consumable(request: ConsumableContracts.ConsumableEquipRequest) -> ConsumableContracts.ConsumableActionResult:
	if not _consumable_request_ready(request):
		return _consumable_failed("当前无法装备消耗品（状态未就绪、请求过期或远征进行中）。")
	var candidate := _module.current.clone()
	if candidate == null:
		return _consumable_failed("无法创建候选玩家档。")
	var reason := _consumable_calc.apply_equip(candidate, request.content_id, request.slot_index)
	return _commit_consumable_candidate(candidate, reason)

# 卸下指定非空快捷槽。
func unequip_consumable(request: ConsumableContracts.ConsumableUnequipRequest) -> ConsumableContracts.ConsumableActionResult:
	if not _consumable_request_ready(request):
		return _consumable_failed("当前无法卸下消耗品（状态未就绪、请求过期或远征进行中）。")
	var candidate := _module.current.clone()
	if candidate == null:
		return _consumable_failed("无法创建候选玩家档。")
	var reason := _consumable_calc.apply_unequip(candidate, request.slot_index)
	return _commit_consumable_candidate(candidate, reason)

# 交换两个不同快捷槽的内容。
func swap_quick_slots(request: ConsumableContracts.ConsumableSwapRequest) -> ConsumableContracts.ConsumableActionResult:
	if not _consumable_request_ready(request):
		return _consumable_failed("当前无法交换快捷槽（状态未就绪、请求过期或远征进行中）。")
	var candidate := _module.current.clone()
	if candidate == null:
		return _consumable_failed("无法创建候选玩家档。")
	var reason := _consumable_calc.apply_swap(candidate, request.first_slot, request.second_slot)
	return _commit_consumable_candidate(candidate, reason)

# 统一检查可用性、暂存锁、请求版本与远征标记门禁。
func _consumable_request_ready(request: Variant) -> bool:
	return (
		_available()
		and _module.staged == null
		and request != null
		and int(request.revision) == _revision
		and not _module.current.expedition_was_active
	)

# 候选校验通过后一次落盘，失败不替换当前模型。
func _commit_consumable_candidate(candidate: Profile, reason: String) -> ConsumableContracts.ConsumableActionResult:
	if reason != "" or not _consumable_calc.validate_profile(candidate):
		return _consumable_failed(reason if reason != "" else "操作结果未通过消耗品校验。")
	if not _commit(candidate):
		return _consumable_failed("消耗品保存失败，原库存与快捷槽已保留，请重试。")
	return ConsumableContracts.ConsumableActionResult.new(true, "", get_consumable_snapshot())

# 构造携带当前未变快照的失败结果。
func _consumable_failed(reason: String) -> ConsumableContracts.ConsumableActionResult:
	return ConsumableContracts.ConsumableActionResult.new(false, reason, get_consumable_snapshot())

# 返回基地医疗制作快照；未打开档时返回 null。
func get_base_craft_snapshot() -> ConsumableContracts.BaseCraftSnapshot:
	if not _available():
		return null
	var snapshot := _consumable_calc.build_base_craft_snapshot(_module.current, _revision)
	snapshot.can_operate = _module.staged == null and not _module.current.expedition_was_active
	return snapshot

# 只读计算指定血针数量的制作预览；门禁失败时附最新快照版本供界面同步。
func preview_base_craft(request: ConsumableContracts.BaseCraftRequest) -> ConsumableContracts.BaseCraftPreview:
	if not _available():
		return ConsumableContracts.BaseCraftPreview.new(false, "玩家数据不可用或未打开本地档。")
	var preview := _consumable_calc.preview_base_craft(_module.current, request)
	preview.revision = _revision
	var gate_error := _base_craft_gate_error(request)
	if gate_error != "":
		preview.valid = false
		preview.error = gate_error
	return preview

# 整批制作血针：克隆候选、按正式配方重算扣料入库、校验后单次落盘。
func craft_base_consumables(request: ConsumableContracts.BaseCraftRequest) -> ConsumableContracts.BaseCraftResult:
	var gate_error := _base_craft_gate_error(request)
	if gate_error != "":
		return _base_craft_failed(gate_error)
	var candidate := _module.current.clone()
	if candidate == null:
		return _base_craft_failed("无法创建候选玩家档。")
	var reason := _consumable_calc.apply_base_craft(candidate, request)
	if reason != "":
		return _base_craft_failed(reason)
	if not _consumable_calc.validate_profile(candidate):
		return _base_craft_failed("制作结果未通过玩家档校验，库存未变更。")
	if not _commit(candidate):
		return _base_craft_failed("制作保存失败，原材料与成品库存已保留，请重试。")
	return ConsumableContracts.BaseCraftResult.new(true, "", StringName(request.consumable_id), int(request.quantity), get_base_craft_snapshot())

# 统一检查存档可用性、暂存锁、请求版本与远征标记门禁，返回空字符串表示放行。
func _base_craft_gate_error(request: ConsumableContracts.BaseCraftRequest) -> String:
	if not _available():
		return "玩家数据不可用或未打开本地档。"
	if _module.staged != null:
		return "正在保存其他变更，请稍后重试。"
	if request == null:
		return "制作请求无效。"
	if request.revision != _revision:
		return "库存已更新或请求已过期，请按最新数据重试。"
	if _module.current.expedition_was_active:
		return "远征进行中，无法使用基地医疗台制作。"
	return ""

# 构造携带最新未变快照的制作失败结果，失败产出数恒为 0。
func _base_craft_failed(reason: String) -> ConsumableContracts.BaseCraftResult:
	return ConsumableContracts.BaseCraftResult.new(false, reason, &"", 0, get_base_craft_snapshot())
