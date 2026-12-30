## 管理实体所属的所有 Attribute，作为中间层封装属性查询、注册与跨场清理。
## 属性实例由本节点持有，向外部统一转发 attribute_updated 节点信号。
class_name AttributeSet
extends Node

signal attribute_updated(attribute_name: String, old_value: float, new_value: float)

var _attributes: Dictionary = {}


# 实例化一个 Attribute 并以命名绑定回调连接信号（便于跨场精确断开）。
func register_attribute(attribute_name: String, initial_value: float) -> void:
	if _attributes.has(attribute_name):
		var old_attr: Attribute = _attributes[attribute_name]
		if old_attr != null:
			old_attr.value_changed.disconnect(_on_attribute_value_changed.bind(attribute_name))
	var new_attr := Attribute.new()
	new_attr.initialize(initial_value)
	new_attr.value_changed.connect(_on_attribute_value_changed.bind(attribute_name))
	_attributes[attribute_name] = new_attr


# 清空全部已注册属性并断开旧 Attribute 信号连接、清理其 Buff/公式，幂等安全。
# 不发射 attribute_updated，不解除本节点上的监听者（如 HUD 绑定）。
func clear_attributes() -> void:
	for attr_value: Variant in _attributes.values():
		var attr: Attribute = attr_value
		if attr != null:
			var connections := attr.value_changed.get_connections()
			for conn: Dictionary in connections:
				var cb: Callable = conn["callable"]
				if attr.value_changed.is_connected(cb):
					attr.value_changed.disconnect(cb)
			attr.buffs.clear()
			attr.custom_formula = Callable()
	_attributes.clear()


# 读取指定名称的 Attribute，不存在返回 null。
func get_attribute(attribute_name: String) -> Attribute:
	return _attributes.get(attribute_name)


# 读取指定名称属性的当前值，不存在返回 0.0。
func get_value(attribute_name: String) -> float:
	var attr = get_attribute(attribute_name)
	if attr:
		return attr.get_value()
	return 0.0


# 返回属性初始化时的基础值，供只读表现显示缺省最大值。
func get_initial_value(attribute_name: String) -> float:
	var attr = get_attribute(attribute_name)
	if attr:
		return attr.base_value
	return 0.0


# 绑定自定义公式及依赖属性变化联动（保留原接口）。
func bind_custom_formula_to_attribute(target_attribute_name: String, formula_callable: Callable, dependencies: Array = []) -> void:
	var target_attr = get_attribute(target_attribute_name)
	if not target_attr:
		return
	target_attr.set_custom_formula(formula_callable)
	for dep_name in dependencies:
		var dep_attr = get_attribute(dep_name)
		if dep_attr:
			dep_attr.value_changed.connect(
				func(_old, _new):
					target_attr._trigger_update()
			)


# 命名信号回调：把旧 Attribute 变化转换为 AttributeSet 统一通知。
func _on_attribute_value_changed(old_value: float, new_value: float, attribute_name: String) -> void:
	attribute_updated.emit(attribute_name, old_value, new_value)
