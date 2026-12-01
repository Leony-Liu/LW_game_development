## Battle 结束时发布的只读快照，只包含数值，不持有战斗实体。
## 胜利携带战后当前 HP（缺失时为 NAN）；失败携带 0.0。
class_name BattleEndedEvent
extends RefCounted

var is_player_victory: bool
var player_current_hp: float


# 记录 Battle 确定胜负时的玩家生命值。
func _init(victory: bool, current_hp: float) -> void:
	is_player_victory = victory
	player_current_hp = current_hp
