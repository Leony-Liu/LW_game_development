## 定义卡牌可配置的效果资源及其行动构造入口。
## 效果资源在战斗中作为只读配置使用。
extends Resource
class_name CardEffect

# 让效果资源在构造阶段追加载荷，具体效果由子类实现。
func append_to_action(_action: CombatAction) -> void:
	pass


# 单个效果内要执行的具体方法
func execute(source, target):
	pass
