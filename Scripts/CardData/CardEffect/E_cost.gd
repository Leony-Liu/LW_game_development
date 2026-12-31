## 旧式直接费用效果脚本（未列入 CSV 白名单）：按统一行动力语义配置。
class_name E_Cost
extends CardEffect

# 消耗的统一行动力（AP）
@export var action_cost: int = 0
# 行动值
@export var time_cost: int = 0


# 兼容旧式直接调用：仅从支持统一 AP 接口的源对象扣除正费用。
func execute(source, target):
	if source == null or action_cost <= 0:
		return
	if source.has_method("consume_player_resource"):
		source.consume_player_resource(action_cost)
	elif source is CombatEntity and source.attribute_set != null:
		var ap = source.attribute_set.get_attribute("action_points")
		if ap != null:
			ap.sub_base(minf(float(action_cost), maxf(0.0, ap.get_value())))
