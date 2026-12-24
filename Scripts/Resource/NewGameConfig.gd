## 定义新玩家的初始武器选择与开发测试用基地初始承重。
## 已保存的武器和 v2 仓库容量不读取此配置重置。
extends Resource
class_name NewGameConfig

@export var initial_weapon_id: int = 3001
@export var initial_warehouse_limit_grams: int = 10000
