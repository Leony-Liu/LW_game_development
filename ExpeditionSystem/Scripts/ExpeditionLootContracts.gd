## 定义远征正式战利品的展示、拾取预览与摆放数据包。
## 只携带独立快照数据，不借出远征容器、长期仓库或可写定义集合。
extends RefCounted


class ExpeditionLootYieldView:
	extends RefCounted
	var material_id: StringName
	var display_name: String
	var quantity: int

	# 单一材料的名称与单件产量，供拾取提示和界面直接展示。
	func _init(id: StringName = &"", label: String = "", amount: int = 0) -> void:
		material_id = id
		display_name = label
		quantity = amount


class ExpeditionLootView:
	extends RefCounted
	var content_id: StringName
	var display_name: String
	var icon: Texture2D
	var quantity: int
	var weight_grams: int
	var instance_id: int
	var yields: Array[ExpeditionLootYieldView] = []

	# 复制单件产出列表；实例 ID 为零表示按种类汇总的展示项。
	func _init(
		id: StringName = &"",
		label: String = "",
		item_icon: Texture2D = null,
		count: int = 0,
		unit_weight_grams: int = 0,
		instance: int = 0,
		unit_yields: Array = []
	) -> void:
		content_id = id
		display_name = label
		icon = item_icon
		quantity = count
		weight_grams = unit_weight_grams
		instance_id = instance
		for entry in unit_yields:
			if entry is ExpeditionLootYieldView:
				yields.append(ExpeditionLootYieldView.new(entry.material_id, entry.display_name, entry.quantity))

	# 返回单件全部产出的统一文本，避免各界面自行拼装或重算。
	func get_yield_summary() -> String:
		var parts := PackedStringArray()
		for entry in yields:
			parts.append("%s ×%d" % [entry.display_name, entry.quantity])
		return "、".join(parts)

	# 返回该展示项的总重量，整数克计算。
	func get_total_weight_grams() -> int:
		return weight_grams * quantity


class ExpeditionLootPickupPreview:
	extends RefCounted
	var loot: ExpeditionLootView
	var carried_weight_grams: int
	var carried_limit_grams: int

	# 绑定单件预览与当前随身承重，所有数值来自协调器快照。
	func _init(
		loot_view: ExpeditionLootView = null,
		current_weight_grams: int = 0,
		limit_grams: int = 0
	) -> void:
		loot = loot_view
		carried_weight_grams = current_weight_grams
		carried_limit_grams = limit_grams


class ExpeditionLootContainerView:
	extends RefCounted
	var items: Array[ExpeditionLootView] = []
	var weight_grams: int
	var limit_grams: int

	# 接收展示项数组的独立副本，不暴露容器内部集合。
	func _init(
		item_views: Array = [],
		current_weight_grams: int = 0,
		limit_grams_value: int = 0
	) -> void:
		for entry in item_views:
			if entry is ExpeditionLootView:
				items.append(entry)
		weight_grams = current_weight_grams
		limit_grams = limit_grams_value


enum ChestAction { STORE, TAKE, TAKE_ALL, CLAIM }


# 普通物资箱的展示扩展，版本只适用于本次刷新后的可见行。
class ChestView extends ExpeditionLootContainerView:
	var version: int
	var supply_name: String


class ExpeditionLootPlacementRequest:
	extends RefCounted
	var loot: ExpeditionLootView
	var local_position: Vector3

	# 描述在初始房何处摆放哪一种正式战利品。
	func _init(loot_view: ExpeditionLootView = null, position: Vector3 = Vector3.ZERO) -> void:
		loot = loot_view
		local_position = position
