## 校验显式登记的远征物品定义，并建立只读查询索引。
## 物品定义是共享静态资源，调用方只读取，不修改。
class_name ExpeditionItemCatalog
extends Resource

const ItemDefinition = preload("res://Scripts/Resource/ExpeditionItem/R_ExpeditionItemData.gd")

@export var entries: Array[ItemDefinition] = []

var _items_by_id: Dictionary[int, ItemDefinition] = {}


# 全部条目有效后才发布索引；重建失败时禁止使用旧索引。
func build_index() -> Error:
	_items_by_id.clear()
	var pending_items: Dictionary[int, ItemDefinition] = {}
	for index in entries.size():
		var item := entries[index]
		if item == null:
			push_error("[ExpeditionItemCatalog] 条目 %d 缺少物品资源。" % index)
			return ERR_INVALID_DATA

		var invalid_field := _get_invalid_field(item)
		if not invalid_field.is_empty():
			push_error(
				"[ExpeditionItemCatalog] 条目 %d（ID %d）字段 %s 无效。"
				% [index, item.id, invalid_field]
			)
			return ERR_INVALID_DATA

		if pending_items.has(item.id):
			push_error("[ExpeditionItemCatalog] 条目 %d 的 ID %d 重复。" % [index, item.id])
			return ERR_INVALID_DATA

		pending_items[item.id] = item

	_items_by_id = pending_items
	return OK


# 返回共享物品定义；索引中没有该 ID 时返回 null。
func get_item(item_id: int) -> ItemDefinition:
	return _items_by_id.get(item_id) as ItemDefinition


# 按编辑顺序检查必填字段和取值范围，报告首个无效字段。
func _get_invalid_field(item: ItemDefinition) -> String:
	if item.id <= 0:
		return "id"
	if item.display_name.strip_edges().is_empty():
		return "display_name"
	if item.weight_grams <= 0:
		return "weight_grams"
	if item.wood_yield < 0:
		return "wood_yield"
	if item.iron_yield < 0:
		return "iron_yield"
	if item.steel_yield < 0:
		return "steel_yield"
	if item.gold_yield < 0:
		return "gold_yield"
	if item.drop_weight < 0:
		return "drop_weight"
	if String(item.source).strip_edges().is_empty():
		return "source"
	return ""
