## 持有单次远征的生命值、独立武器、钱包、工作台会话与战利品容器。
## 不访问存档或场景，也不负责战斗与结算。
class_name ExpeditionPlayerData
extends RefCounted

const ExpeditionWallet = preload("res://Scripts/RefCounted/ExpeditionWallet.gd")
const CardWorkbenchSession = preload("res://Scripts/RefCounted/CardWorkbenchSession.gd")
const CardOfferGenerator = preload("res://Scripts/RefCounted/CardOfferGenerator.gd")
const LootCargo = preload("res://Scripts/RefCounted/ExpeditionLootCargo.gd")

var _weapon_instance: WeaponInstance
var _wallet: ExpeditionWallet
var _workbench_session: CardWorkbenchSession
var _loot_cargo: LootCargo
var _max_hp: float = 0.0
var _current_hp: float = 0.0


# 创建武器副本与空战利品容器，全部成功后才发布本次数据。
func initialize_from_weapon(
	source: WeaponInstance, initial_soul: int, pool_source: Callable,
	initial_max_hp: float, initial_current_hp: float, loot_catalog: ExpeditionItemCatalog,
	carried_limit_grams: int, storage_limit_grams: int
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
	var weapon := source.clone()
	if weapon == null:
		return false
	var cargo := LootCargo.new()
	var cargo_result := cargo.initialize(loot_catalog, carried_limit_grams, storage_limit_grams)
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
	return true


# 返回本次远征的最大生命值。
func get_max_hp() -> float:
	return _max_hp


# 返回最近一次提交的生命值，供下一次战斗使用。
func get_current_hp() -> float:
	return _current_hp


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


# 提供远征拥有的武器，供远征系统检查或编辑完整双牌组。
func get_weapon_instance() -> WeaponInstance:
	return _weapon_instance


# 每次读取远征战斗容器的当前顺序副本。
func get_combat_deck() -> Array[CardInstance]:
	return _weapon_instance.combat_deck.get_cards() if _weapon_instance != null else []


# 每次读取远征备用容器的当前顺序副本。
func get_reserve_deck() -> Array[CardInstance]:
	return _weapon_instance.reserve_deck.get_cards() if _weapon_instance != null else []


# 清空生命值并释放本模型持有的远征数据。
func clear() -> void:
	_current_hp = 0.0
	_max_hp = 0.0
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
