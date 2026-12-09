## 为初始房的转化储物箱提供独立的检测范围和 E 提示。
## 交互由 World 派发，库存随远征数据保存于内存。
extends Node3D

@onready var _area: Area3D = $InteractionArea
@onready var _prompt: Label3D = $Prompt


# 复用 World 的目标提示约定，由选中状态控制显示。
func configure_interaction(_player: CharacterBody3D, enabled: bool) -> void:
	if is_instance_valid(_prompt):
		_prompt.visible = enabled


# 指定真实玩家必须与箱体独立的交互区域重叠。
func is_player_in_range(player: CharacterBody3D) -> bool:
	return (
		is_inside_tree() and not is_queued_for_deletion() and is_instance_valid(player)
		and is_instance_valid(_area) and _area.overlaps_body(player)
	)
