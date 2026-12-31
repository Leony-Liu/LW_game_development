## 玩家长期数据的唯一业务入口，接收应用与基地意图。
## 只组装依赖并转交请求，不向外部暴露管理器与存档对象。
extends Node

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Settlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")
const ConsumableContracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const RackContracts = preload("res://PlayerLoadoutSystem/weapon_rack_contracts.gd")
const TransferRequest = Manager.TransferRequest
const TransferResult = Manager.TransferResult
const WeaponRackSnapshot = RackContracts.WeaponRackSnapshot
const WeaponEquipRequest = RackContracts.WeaponEquipRequest
const WeaponEquipResult = RackContracts.WeaponEquipResult
const ExpeditionPreparationSnapshot = RackContracts.ExpeditionPreparationSnapshot
const WarehouseSnapshot = Contracts.WarehouseSnapshot
const DismantleRequest = Contracts.DismantleRequest
const DismantlePreview = Contracts.DismantlePreview
const DismantleResult = Contracts.DismantleResult
const ConsumableSnapshot = ConsumableContracts.ConsumableSnapshot
const ConsumableTransferRequest = ConsumableContracts.ConsumableTransferRequest
const ConsumableEquipRequest = ConsumableContracts.ConsumableEquipRequest
const ConsumableUnequipRequest = ConsumableContracts.ConsumableUnequipRequest
const ConsumableSwapRequest = ConsumableContracts.ConsumableSwapRequest
const ConsumableActionResult = ConsumableContracts.ConsumableActionResult
const BaseCraftSnapshot = ConsumableContracts.BaseCraftSnapshot
const BaseCraftRequest = ConsumableContracts.BaseCraftRequest
const BaseCraftPreview = ConsumableContracts.BaseCraftPreview
const BaseCraftResult = ConsumableContracts.BaseCraftResult
var _manager: Manager

# 静态目录未就绪时不注册玩家档，防止产生不完整的新档。
func _ready() -> void:
	if not ContentCatalog.is_initialized() or not AllCardData.initialization_succeeded or not AllWeaponData.initialization_succeeded:
		push_error("[PlayerLoadoutSystem] 内容目录、卡牌库或武器库未就绪。")
		return
	var config := GameManager.new_game_config as NewGameConfig
	if config == null or config.initial_warehouse_limit_grams < 1:
		push_error("[PlayerLoadoutSystem] 缺少有效的新档仓库容量配置。")
		return
	var loot_defs := {}
	for id in ContentCatalog.get_loot_ids():
		loot_defs[id] = ContentCatalog.get_loot(id)
	var material_defs := {}
	for id in ContentCatalog.get_material_ids():
		material_defs[id] = ContentCatalog.get_material(id)
	var consumable_defs := {}
	for id in ContentCatalog.get_consumable_ids():
		consumable_defs[id] = ContentCatalog.get_consumable(id)
	var base_recipes := {}
	for id in ContentCatalog.get_base_recipe_ids():
		base_recipes[id] = ContentCatalog.get_base_recipe(id)
	_manager = Manager.new(
		SaveManager, AllCardData.get_cards(), AllWeaponData.get_weapons(),
		loot_defs, material_defs, config.initial_warehouse_limit_grams, consumable_defs, base_recipes
	)

# 新档使用指定配置，已有玩家只读取原状态。
func open_profile(config: NewGameConfig) -> bool:
	return _manager != null and _manager.open_profile(config)

# 提供独立的当前装备武器与双牌组快照。
func get_weapon_snapshot() -> Weapon:
	return _manager.get_weapon_snapshot() if _manager != null else null

# 提供武器架独立展示快照，不暴露长期模型内部对象。
func get_weapon_rack_snapshot() -> WeaponRackSnapshot:
	return _manager.get_weapon_rack_snapshot() if _manager != null else null

# 提供指定持有武器（含未装备）的独立深拷贝快照。
func get_owned_weapon_snapshot(weapon_uid: String) -> Weapon:
	return _manager.get_owned_weapon_snapshot(weapon_uid) if _manager != null else null

# 提交正式换装请求，成功落盘后返回含最新武器架快照的结果。
func equip_weapon(request: WeaponEquipRequest) -> WeaponEquipResult:
	if _manager == null:
		return WeaponEquipResult.new(false, "玩家数据不可用。", null)
	return _manager.equip_weapon(request)

# 提供出征确认界面使用的同一份出征准备摘要。
func get_expedition_preparation_snapshot() -> ExpeditionPreparationSnapshot:
	return _manager.get_expedition_preparation_snapshot() if _manager != null else null

# 查询武器架初始/当前架位容量上限。
func get_weapon_rack_capacity() -> int:
	return _manager.get_weapon_rack_capacity() if _manager != null else 0

# 查询当前容量是否还能接收新武器（不含商店领取逻辑）。
func can_accept_weapon() -> bool:
	return _manager.can_accept_weapon() if _manager != null else false

# 返回基地旧面板所需的兼容材料字典。
func get_material_balances() -> Dictionary:
	return _manager.get_material_balances() if _manager != null else {}

# 返回基地仓库与材料的独立快照。
func get_warehouse_snapshot() -> WarehouseSnapshot:
	return _manager.get_warehouse_snapshot() if _manager != null else null

# 预览所选战利品分解收益，不写盘。
func preview_dismantle(request: DismantleRequest) -> DismantlePreview:
	if _manager == null:
		return DismantlePreview.new(false, {}, {}, 0, 0, "玩家数据不可用。")
	return _manager.preview_dismantle(request)

# 一次确认整批分解并落盘。
func dismantle_loot(request: DismantleRequest) -> DismantleResult:
	if _manager == null:
		return DismantleResult.new(false, "玩家数据不可用。", null)
	return _manager.dismantle_loot(request)

# 查询仓库等新出征阻止原因，允许时返回空字符串。
func get_expedition_block_reason() -> String:
	return _manager.get_expedition_block_reason() if _manager != null else "玩家数据不可用，无法开始远征。"

# 仅成功提交后才返回新牌组。
func transfer_card(request: TransferRequest) -> TransferResult:
	if _manager == null:
		return TransferResult.new("玩家数据不可用。")
	return _manager.transfer_card(request)

# 返回本次远征初始化所需的独立武器、承重与出征消耗品副本。
func prepare_expedition() -> ExpeditionInitializationRequest:
	return _manager.prepare_expedition() if _manager != null else null

# 查询当前中断恢复标记。
func was_expedition_active() -> bool:
	return _manager != null and _manager.was_expedition_active()

# 保存应用切场标记并返回提交结果。
func save_with_expedition_marker(active: bool) -> bool:
	return _manager != null and _manager.save_with_expedition_marker(active)

# 接收应用层已核对操作身份的撤离结算结果并原子写回。
func commit_extraction(result: Settlement) -> bool:
	return _manager != null and _manager.commit_extraction(result)

# 提交死亡或正式放弃的消耗品损失并清除活动标记。
func commit_expedition_loss() -> bool:
	return _manager != null and _manager.commit_expedition_loss()

# 返回消耗品仓库、背包未装备池与快捷槽的独立快照。
func get_consumable_snapshot() -> ConsumableSnapshot:
	return _manager.get_consumable_snapshot() if _manager != null else null

# 从基地仓库批量取出消耗品到背包未装备池。
func withdraw_consumables(request: ConsumableTransferRequest) -> ConsumableActionResult:
	if _manager == null:
		return ConsumableActionResult.new(false, "玩家数据不可用。", null)
	return _manager.withdraw_consumables(request)

# 从背包未装备池批量存回基地仓库，不改动快捷槽。
func deposit_consumables(request: ConsumableTransferRequest) -> ConsumableActionResult:
	if _manager == null:
		return ConsumableActionResult.new(false, "玩家数据不可用。", null)
	return _manager.deposit_consumables(request)

# 将背包未装备池一件消耗品装备到指定槽，槽非空则原子替换。
func equip_consumable(request: ConsumableEquipRequest) -> ConsumableActionResult:
	if _manager == null:
		return ConsumableActionResult.new(false, "玩家数据不可用。", null)
	return _manager.equip_consumable(request)

# 卸下指定非空快捷槽到背包未装备池。
func unequip_consumable(request: ConsumableUnequipRequest) -> ConsumableActionResult:
	if _manager == null:
		return ConsumableActionResult.new(false, "玩家数据不可用。", null)
	return _manager.unequip_consumable(request)

# 交换两个不同快捷槽的内容。
func swap_quick_slots(request: ConsumableSwapRequest) -> ConsumableActionResult:
	if _manager == null:
		return ConsumableActionResult.new(false, "玩家数据不可用。", null)
	return _manager.swap_quick_slots(request)

# 返回基地医疗台四档配方、材料余额与最大可制数量的独立快照。
func get_base_craft_snapshot() -> BaseCraftSnapshot:
	return _manager.get_base_craft_snapshot() if _manager != null else null

# 按正式配方只读预览指定血针与数量的整批制作结果，不写盘。
func preview_base_craft(request: BaseCraftRequest) -> BaseCraftPreview:
	if _manager == null or request == null:
		return BaseCraftPreview.new(false, "玩家数据不可用或制作请求无效。")
	return _manager.preview_base_craft(request)

# 提交指定血针 ID 与数量的基地整批制作请求，成品直接入仓库并落盘。
func craft_base_consumables(request: BaseCraftRequest) -> BaseCraftResult:
	if _manager == null or request == null:
		return BaseCraftResult.new(false, "玩家数据不可用或制作请求无效。", &"", 0, get_base_craft_snapshot())
	return _manager.craft_base_consumables(request)
