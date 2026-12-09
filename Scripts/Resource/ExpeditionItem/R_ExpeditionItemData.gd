## 定义远征专属物品的静态数据，供物品目录校验与查询。
## 重量统一使用克，材料数量按每件物品计算。
class_name ExpeditionItemData
extends Resource

@export_category("基本信息")
@export var id: int
@export var display_name: String
@export var weight_grams: int
@export var icon: Texture2D

@export_category("单件转化产出")
@export var wood_yield: int
@export var iron_yield: int
@export var steel_yield: int
@export var gold_yield: int

@export_category("来源")
@export var drop_weight: int
@export var source: StringName
