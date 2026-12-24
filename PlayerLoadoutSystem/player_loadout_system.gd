## 玩家长期数据的唯一业务入口，接收应用与基地意图。
## 只组装依赖并转交请求，不向外部暴露管理器与存档对象。
extends Node

const Manager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")
const Settlement = preload("res://ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd")
const Weapon = preload("res://Scripts/RefCounted/WeaponInstance.gd")
const TransferRequest = Manager.TransferRequest
const TransferResult = Manager.TransferResult
var _manager: Manager

# 静态目录未就绪时不注册玩家档，防止产生不完整的新档。
func _ready() -> void:
	if not ContentCatalog.is_initialized() or not AllWeaponData.initialization_succeeded:
		push_error("[PlayerLoadoutSystem] 内容目录或武器库未就绪。")
		return
	_manager = Manager.new(SaveManager, AllCardData.get_cards(), AllWeaponData.get_weapons(), ContentCatalog.get_material_ids())

# 新档使用指定配置，已有玩家只读取原状态。
func open_profile(config: NewGameConfig) -> bool:
	return _manager != null and _manager.open_profile(config)

# 提供独立的武器与双牌组快照。
func get_weapon_snapshot() -> Weapon:
	return _manager.get_weapon_snapshot() if _manager != null else null

# 返回基地旧面板所需的展示快照。
func get_material_balances() -> Dictionary:
	return _manager.get_material_balances() if _manager != null else {}

# 仅成功提交后才返回新牌组。
func transfer_card(request: TransferRequest) -> TransferResult:
	if _manager == null:
		return TransferResult.new("玩家数据不可用。")
	return _manager.transfer_card(request)

# 返回本次远征初始化所需的独立数据。
func prepare_expedition() -> ExpeditionInitializationRequest:
	return _manager.prepare_expedition() if _manager != null else null

# 查询当前中断恢复标记。
func was_expedition_active() -> bool:
	return _manager != null and _manager.was_expedition_active()

# 保存应用切场标记并返回提交结果。
func save_with_expedition_marker(active: bool) -> bool:
	return _manager != null and _manager.save_with_expedition_marker(active)

# 接收应用层已核对操作身份的原型结算结果。
func commit_extraction(result: Settlement) -> bool:
	return _manager != null and _manager.commit_extraction(result)
