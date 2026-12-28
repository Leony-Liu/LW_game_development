## 全局只读的官方静态内容目录，不持有玩家数据。
## 启动时同步校验，成功后一次性发布整包。
extends Node

const Loader = preload("res://Scripts/Content/ContentLoader.gd")
const MaterialDef = preload("res://Scripts/Content/MaterialDefinition.gd")
const LootDef = preload("res://Scripts/Content/LootDefinition.gd")
const ConsumableDef = preload("res://Scripts/Content/ConsumableDefinition.gd")

var _initialization_succeeded := false
var _materials: Dictionary[StringName, MaterialDef] = {}
var _loot: Dictionary[StringName, LootDef] = {}
var _consumables: Dictionary[StringName, ConsumableDef] = {}
var _base_recipes: Dictionary = {}
var _expedition_recipes: Dictionary[StringName, int] = {}

# 在玩家数据服务前准备定义。
func _ready() -> void:
	_initialize_core()

# 仅允许加载官方目录，失败时保留不可用状态。
func _initialize_core() -> void:
	if _initialization_succeeded:
		return
	var result := Loader.new().load_pack("res://Content/Core", "core")
	for warning in result.warnings:
		push_warning("[ContentLoader] " + warning)
	if not result.succeeded:
		for message in result.errors:
			push_error("[ContentLoader] " + message)
		return
	_publish_catalog(result)

# 所有定义就绪后才公开成功状态。
func _publish_catalog(result: Loader.LoadResult) -> void:
	_materials = result.materials
	_loot = result.loot
	_consumables = result.consumables
	_base_recipes = result.base_recipes
	_expedition_recipes = result.expedition_recipes
	_initialization_succeeded = true
	print("[ContentCatalog] Loaded %d materials, %d loot and %d consumable definitions" % [_materials.size(), _loot.size(), _consumables.size()])

# 查询是否成功加载。
func is_initialized() -> bool:
	return _initialization_succeeded

# 判断材料定义是否存在。
func has_material(id: StringName) -> bool:
	return _materials.has(id)

# 判断战利品定义是否存在。
func has_loot(id: StringName) -> bool:
	return _loot.has(id)

# 查询只读材料，未知 ID 返回空引用。
func get_material(id: StringName) -> MaterialDef:
	return _materials.get(id)

# 查询只读战利品，未知 ID 返回空引用。
func get_loot(id: StringName) -> LootDef:
	return _loot.get(id)

# 按配置顺序排序，同序时按完整 ID 排序。
func get_material_ids() -> Array[StringName]:
	var ids := _materials.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var first := _materials[a].get_sort_order()
		var second := _materials[b].get_sort_order()
		return String(a) < String(b) if first == second else first < second
	)
	return ids

# 保留 CSV 的展示顺序，返回独立数组。
func get_loot_ids() -> Array[StringName]:
	return _loot.keys()

# 未知战利品返回空表，调用方不能修改原产出。
func get_loot_yields(id: StringName) -> Dictionary[StringName, int]:
	var item := get_loot(id)
	if item == null:
		return {}
	return item.get_yields()

# 判断消耗品定义是否存在。
func has_consumable(id: StringName) -> bool:
	return _consumables.has(id)

# 查询只读消耗品定义，未知 ID 返回空引用。
func get_consumable(id: StringName) -> ConsumableDef:
	return _consumables.get(id)

# 保留 CSV 的展示顺序，返回独立数组。
func get_consumable_ids() -> Array[StringName]:
	return _consumables.keys()

# 判断是否存在基地材料配方。
func has_base_recipe(id: StringName) -> bool:
	return _base_recipes.has(id)

# 返回制作 1 件所需材料消耗副本，未知或无配方返回空表。
func get_base_recipe(id: StringName) -> Dictionary[StringName, int]:
	var copy: Dictionary[StringName, int] = {}
	var source: Dictionary = _base_recipes.get(id, {})
	for key in source:
		copy[StringName(key)] = int(source[key])
	return copy

# 返回有基地配方的消耗品 ID，顺序与 CSV 一致且数组独立。
func get_base_recipe_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(_base_recipes.keys())
	return ids

# 判断是否可在远征医疗设施制作。
func has_expedition_recipe(id: StringName) -> bool:
	return _expedition_recipes.has(id)

# 返回远征可制作的消耗品 ID 独立数组。
func get_expedition_recipe_ids() -> Array[StringName]:
	return _expedition_recipes.keys()

# 返回远征制作 1 件的魂费用；不可远征制作或未知 ID 返回 -1。
func get_expedition_soul_cost(id: StringName) -> int:
	return _expedition_recipes.get(id, -1)
