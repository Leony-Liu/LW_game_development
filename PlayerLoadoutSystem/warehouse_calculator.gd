## 计算基地战利品库存、承重与手动分解预览，并应用已复核的分解结果。
## 不访问场景树、Autoload 或文件；所有静态定义通过构造注入并视为只读。
extends RefCounted

const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Contracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")

var _loot: Dictionary = {}
var _materials: Dictionary = {}
var _material_order: Array[StringName] = []

# 保存只读定义引用与材料展示顺序。
func _init(loot_definitions: Dictionary, material_definitions: Dictionary) -> void:
	_loot = loot_definitions.duplicate()
	_materials = material_definitions.duplicate()
	for key in _materials:
		_material_order.append(StringName(key))
	_material_order.sort_custom(func(a: StringName, b: StringName) -> bool:
		var def_a = _materials[a]
		var def_b = _materials[b]
		var order_a: int = def_a.get_sort_order() if def_a != null else 0
		var order_b: int = def_b.get_sort_order() if def_b != null else 0
		return String(a) < String(b) if order_a == order_b else order_a < order_b
	)

# 校验持久库存的 ID、正整数件数及数值上限。
func validate_inventory(inventory: Dictionary) -> bool:
	var seen := {}
	for key in inventory:
		if not (key is String or key is StringName):
			return false
		var id := StringName(key)
		if id == &"" or not _loot.has(id) or seen.has(id):
			return false
		var count: Variant = inventory[key]
		if not (count is int) or count < 1 or count > Profile.MAX_COUNT:
			return false
		seen[id] = true
	return true

# 汇总完整战利品克重，发生范围溢出时返回 -1。
func calculate_weight(inventory: Dictionary) -> int:
	if not validate_inventory(inventory):
		return -1
	var total := 0
	for key in inventory:
		var id := StringName(key)
		var definition = _loot.get(id)
		if definition == null:
			return -1
		var line := _checked_multiply(definition.get_weight_grams(), int(inventory[key]))
		total = _checked_add(total, line)
		if total < 0:
			return -1
	return total

# 根据档案与运行期 revision 生成独立快照。
func build_snapshot(profile: Profile, revision: int) -> Contracts.WarehouseSnapshot:
	if profile == null:
		return null
	var weight := calculate_weight(profile.warehouse_loot)
	if weight < 0:
		return null
	var snapshot := Contracts.WarehouseSnapshot.new()
	snapshot.soul = profile.soul
	snapshot.total_weight_grams = weight
	snapshot.limit_grams = profile.warehouse_limit_grams
	snapshot.overweight_grams = maxi(0, weight - profile.warehouse_limit_grams)
	snapshot.revision = revision
	for id in _loot:
		if not profile.warehouse_loot.has(id):
			continue
		var definition = _loot[id]
		if definition == null:
			return null
		var count: int = profile.warehouse_loot[id]
		var item := Contracts.WarehouseItemView.new(
			id, definition.get_display_name(), definition.get_icon(), count,
			definition.get_weight_grams(), _checked_multiply(definition.get_weight_grams(), count),
			definition.get_yields()
		)
		snapshot.items.append(item)
	for mat_id in _material_order:
		var mat_def = _materials[mat_id]
		var label: String = mat_def.get_display_name() if mat_def != null else String(mat_id)
		snapshot.materials.append(Contracts.MaterialView.new(mat_id, label, profile.materials.get(mat_id, 0)))
	return snapshot

# 从当前档案与请求复核件数、材料收益、释放重量及溢出风险。
func preview_dismantle(profile: Profile, request: Contracts.DismantleRequest) -> Contracts.DismantlePreview:
	if profile == null:
		return _invalid_preview("玩家数据不可用。")
	var current_weight := calculate_weight(profile.warehouse_loot)
	if current_weight < 0:
		return _invalid_preview("仓库重量数据超出可计算范围。", 0)
	if request == null or request.quantities.is_empty():
		return _invalid_preview("请选择要分解的战利品。", current_weight)
	var seen := {}
	var consumed: Dictionary[StringName, int] = {}
	var gains: Dictionary[StringName, int] = {}
	var released := 0
	for key in request.quantities:
		if not (key is String or key is StringName):
			return _invalid_preview("战利品 ID 无效。", current_weight)
		var id := StringName(key)
		if id == &"" or not _loot.has(id) or seen.has(id):
			return _invalid_preview("包含未知或不重复的战利品引用。", current_weight)
		seen[id] = true
		var amount: Variant = request.quantities[key]
		if not (amount is int) or amount < 1 or amount > Profile.MAX_COUNT:
			return _invalid_preview("分解件数必须是有效正整数。", current_weight)
		var owned: int = profile.warehouse_loot.get(id, 0)
		if amount > owned:
			return _invalid_preview("所选战利品数量超过仓库库存。", current_weight)
		consumed[id] = amount
		var line_weight := _checked_multiply(_loot[id].get_weight_grams(), amount)
		released = _checked_add(released, line_weight)
		if released < 0:
			return _invalid_preview("释放重量超出数值范围。", current_weight)
		var item_yields: Dictionary = _loot[id].get_yields()
		for mat_key in item_yields:
			var mat_id := StringName(mat_key)
			if not _materials.has(mat_id):
				return _invalid_preview("战利品产出引用未知材料。", current_weight)
			var line_gain := _checked_multiply(int(item_yields[mat_key]), amount)
			var total_gain := _checked_add(gains.get(mat_id, 0), line_gain)
			var new_balance := _checked_add(profile.materials.get(mat_id, 0), total_gain)
			if line_gain < 0 or total_gain < 0 or new_balance < 0:
				return _invalid_preview("材料收益超出数值范围。", current_weight)
			gains[mat_id] = total_gain
	return Contracts.DismantlePreview.new(true, consumed, gains, released, current_weight - released)

# 将预览结果写入候选档案；任何一步校验失败都返回 false，由调用方丢弃候选。
func apply_dismantle(profile: Profile, preview: Contracts.DismantlePreview) -> bool:
	if profile == null or preview == null or not preview.valid or preview.consumed.is_empty():
		return false
	for id in preview.consumed:
		var amount: int = preview.consumed[id]
		var remaining: int = profile.warehouse_loot.get(id, 0) - amount
		if remaining < 0:
			return false
		if remaining == 0:
			profile.warehouse_loot.erase(id)
		else:
			profile.warehouse_loot[id] = remaining
	for mat_id in preview.yields:
		var gain: int = preview.yields[mat_id]
		if gain > 0:
			profile.materials[mat_id] = profile.materials.get(mat_id, 0) + gain
	return true


# 将撤离箱内战利品并入候选仓库；先全量校验，再一次性写入，允许合法超重。
func merge_loot(profile: Profile, additions: Dictionary) -> bool:
	if profile == null or not additions is Dictionary:
		return false
	var current_weight := calculate_weight(profile.warehouse_loot)
	if current_weight < 0:
		return false
	var merged: Dictionary[StringName, int] = {}
	var seen := {}
	var added_weight := 0
	for raw_id in additions:
		if not (raw_id is String or raw_id is StringName):
			return false
		var id := StringName(raw_id)
		if id == &"" or seen.has(id) or not _loot.has(id):
			return false
		seen[id] = true
		var amount: Variant = additions[raw_id]
		if not amount is int or amount < 1 or amount > Profile.MAX_COUNT:
			return false
		var owned: Variant = profile.warehouse_loot.get(id, 0)
		if not owned is int or owned < 0 or owned > Profile.MAX_COUNT:
			return false
		var total := _checked_add(owned, amount)
		if total < 0:
			return false
		var line_weight := _checked_multiply(_loot[id].get_weight_grams(), amount)
		if line_weight < 0:
			return false
		added_weight = _checked_add(added_weight, line_weight)
		if added_weight < 0:
			return false
		merged[id] = total
	if _checked_add(current_weight, added_weight) < 0:
		return false
	for id in merged:
		profile.warehouse_loot[id] = merged[id]
	return true

# 非负安全加法，超过 JSON 精确整数上限时返回 -1。
func _checked_add(a: int, b: int) -> int:
	if a < 0 or b < 0 or b > Profile.MAX_COUNT - a:
		return -1
	return a + b

# 非负安全乘法，超过 JSON 精确整数上限时返回 -1。
func _checked_multiply(a: int, b: int) -> int:
	if a < 0 or b < 0 or (a > 0 and b > Profile.MAX_COUNT / a):
		return -1
	return a * b

# 构造带当前剩余重量的失败预览。
func _invalid_preview(reason: String, remaining: int = 0) -> Contracts.DismantlePreview:
	return Contracts.DismantlePreview.new(false, {}, {}, 0, remaining, reason)
