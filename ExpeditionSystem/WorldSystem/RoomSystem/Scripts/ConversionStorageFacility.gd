## 为初始房的转化储物箱提供独立的检测范围。
## 交互由 World 派发，库存随远征数据保存于内存。
extends Node3D

@onready var _area: Area3D = $InteractionArea


# 指定真实玩家必须与箱体独立的交互区域重叠。
func is_player_in_range(player: CharacterBody3D) -> bool:
	return (
		is_inside_tree() and not is_queued_for_deletion() and is_instance_valid(player)
		and is_instance_valid(_area) and _area.overlaps_body(player)
	)
