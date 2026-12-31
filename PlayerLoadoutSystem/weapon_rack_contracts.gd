## 定义武器架展示快照、换装请求/结果与出征准备摘要契约。
## 全部由 Manager 新建独立副本返回，调用方不接触 PlayerProfile 或容器内部引用。
extends RefCounted

class WeaponInfoView:
	extends RefCounted
	var weapon_uid: String
	var weapon_id: int
	var display_name: String
	var display_label: String
	var display_index: int
	var icon: Texture2D
	var is_equipped: bool
	var combat_count: int
	var combat_capacity: int
	var reserve_count: int

	# display_label 按 owned_weapons 稳定顺序编号，换装与刷新不改变编号。
	func _init(
		uid_value: String = "",
		model_id: int = 0,
		base_name: String = "",
		label: String = "",
		model_index: int = 0,
		item_icon: Texture2D = null,
		equipped: bool = false,
		combat_size: int = 0,
		combat_max: int = 20,
		reserve_size: int = 0
	) -> void:
		weapon_uid = uid_value
		weapon_id = model_id
		display_name = base_name
		display_label = label
		display_index = model_index
		icon = item_icon
		is_equipped = equipped
		combat_count = combat_size
		combat_capacity = combat_max
		reserve_count = reserve_size

class WeaponRackSnapshot:
	extends RefCounted
	var revision: int = 0
	var current_weapon_uid: String = ""
	var equipped_weapon: WeaponInfoView = null
	var rack_weapons: Array[WeaponInfoView] = []
	var rack_used: int = 0
	var rack_capacity: int = 4
	var total_owned: int = 0
	var max_owned: int = 5
	var can_accept_weapon: bool = false
	var can_equip: bool = false
	var block_reason: String = ""

	# 在快照自有副本中按实例 UID 查找展示信息，找不到返回 null。
	func find_weapon_info(weapon_uid_value: String) -> WeaponInfoView:
		if equipped_weapon != null and equipped_weapon.weapon_uid == weapon_uid_value:
			return equipped_weapon
		for info in rack_weapons:
			if info != null and info.weapon_uid == weapon_uid_value:
				return info
		return null

class WeaponEquipRequest:
	extends RefCounted
	var target_weapon_uid: String
	var expected_current_weapon_uid: String
	var revision: int

	# 只携带身份与请求时版本，不携带武器对象或 UI 容器引用。
	func _init(target_uid: String = "", expected_current_uid: String = "", item_revision: int = -1) -> void:
		target_weapon_uid = target_uid
		expected_current_weapon_uid = expected_current_uid
		revision = item_revision

class WeaponEquipResult:
	extends RefCounted
	var success: bool
	var error: String
	var snapshot: WeaponRackSnapshot

	# 成败均尽量携带最新独立快照供界面同步版本；失败绝不代表已换装。
	func _init(is_success: bool = false, reason: String = "", result_snapshot: WeaponRackSnapshot = null) -> void:
		success = is_success
		error = reason
		snapshot = result_snapshot

class ExpeditionPreparationSnapshot:
	extends RefCounted
	var current_weapon_uid: String = ""
	var weapon_name: String = ""
	var weapon_display_label: String = ""
	var combat_count: int = 0
	var combat_capacity: int = 20
	var reserve_count: int = 0
	var consumable_count: int = 0
	var consumable_capacity: int = 8
	var carried_limit_grams: int = 0
	var storage_limit_grams: int = 0
	var can_depart: bool = false
	var block_reason: String = ""
	var revision: int = 0
