## 统一内容定义 ID 的构造与解析。
## 短引用只在调用者提供的命名空间和类型内解析。
class_name ContentID
extends RefCounted

# 仅接受小写 ASCII 标识符，拒绝隐式改名。
static func is_valid_segment(segment: String) -> bool:
	if segment.is_empty():
		return false
	for index in segment.length():
		var c := segment.unicode_at(index)
		if c >= 97 and c <= 122:
			continue
		if index == 0 or (c != 95 and (c < 48 or c > 57)):
			return false
	return true

# 按命名空间、类型和局部名称生成稳定 ID。
static func build_id(pack: String, kind: String, local_id: String) -> StringName:
	if not is_valid_segment(pack) or not is_valid_segment(kind) or not is_valid_segment(local_id):
		return &""
	return StringName(pack + ":" + kind + "/" + local_id)

# 多余的分隔符会使对应段无效。
static func is_valid_full_id(value: String) -> bool:
	var parts := value.split(":", true, 1)
	if parts.size() != 2:
		return false
	var path := parts[1].split("/", true, 1)
	return path.size() == 2 and build_id(parts[0], path[0], path[1]) != &""

# 无效 ID 不返回局部匹配。
static func get_namespace(value: String) -> StringName:
	return StringName(value.get_slice(":", 0)) if is_valid_full_id(value) else &""

# 提取完整 ID 的类型段。
static func get_type_id(value: String) -> StringName:
	return StringName(value.get_slice(":", 1).get_slice("/", 0)) if is_valid_full_id(value) else &""

# 保留显式跨包引用，是否存在由加载器校验。
static func resolve_reference(value: String, pack: String, kind: String) -> StringName:
	if not value.contains(":"):
		return build_id(pack, kind, value)
	if kind.is_empty() or get_type_id(value) != StringName(kind):
		return &""
	return StringName(value)
