## 定义新玩家的初始武器选择、基地初始承重与新档仓库赠品消耗品。
## 已保存的武器、仓库容量与消耗品不读取此配置重置。
extends Resource
class_name NewGameConfig

@export var initial_weapon_id: int = 3001
@export var initial_warehouse_limit_grams: int = 10000
@export var initial_warehouse_consumables: Dictionary = {}
