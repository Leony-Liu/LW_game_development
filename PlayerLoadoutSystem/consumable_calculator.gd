## 计算消耗品仓库、背包未装备池、快捷槽与基地批量制作的归属变更、预览与快照。
## 三个容器互斥持有物品，总量只派生不重复存储；本组件不访问场景树、Autoload 或文件。
extends RefCounted

const Profile = preload("res://PlayerLoadoutSystem/player_profile.gd")
const Contracts = preload("res://PlayerLoadoutSystem/consumable_contracts.gd")
const WarehouseContracts = preload("res://PlayerLoadoutSystem/warehouse_contracts.gd")

var _consumables: Dictionary = {}
var _order: Array[StringName] = []
var _materials: Dictionary = {}
var _material_order: Array[StringName] = []
var _base_recipes: Dictionary = {}

# 注入只读消耗品、材料定义与基地配方；后两项缺省时仅保留原消耗品容器能力。
func _init(consumable_definitions: Dictionary, material_definitions: Dictionary = {}, base_recipes: Dictionary = {}) -> void:
	_consumables = consumable_definitions.duplicate()
	for key in _consumables:
		_order.append(StringName(key))
	_materials = material_definitions.duplicate()
	for key in _materials:
		if key is String or key is StringName:
			_material_order.append(StringName(key))
	_material_order.sort_custom(func(a: StringName, b: StringName) -> bool:
		var def_a = _materials[a]
		var def_b = _materials[b]
		var order_a: int = def_a.get_sort_order() if def_a != null else 0
		var order_b: int = def_b.get_sort_order() if def_b != null else 0
		return String(a) < String(b) if order_a == order_b else order_a < order_b
	)
	_base_recipes = base_recipes.duplicate(true)

# 校验存档 JSON 消耗品堆叠字典：已知 ID、无重复键、精确正整数。
func validate_raw_map(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var seen := {}
	for key in raw:
		if not (key is String or key is StringName):
			return false
		var id := StringName(key)
		if id == &"" or seen.has(id) or not _consumables.has(id):
			return false
		if not _is_raw_positive_count(raw[key]):
			return false
		seen[id] = true
	return true

# 校验存档 JSON 快捷槽数组：固定四槽、空字符串或已知消耗品 ID。
func validate_raw_slots(raw: Variant) -> bool:
	if not raw is Array or raw.size() != Profile.QUICK_SLOT_COUNT:
		return false
	for slot in raw:
		if not (slot is String or slot is StringName):
			return false
		var id := StringName(slot)
		if id != &"" and not _consumables.has(id):
			return false
	return true

# 校验运行时模型边界与全部消耗品引用。
func validate_profile(profile: Profile) -> bool:
	if profile == null or not profile.validate():
		return false
	for id in profile.warehouse_consumables:
		if not _consumables.has(id):
			return false
	for id in profile.backpack_consumables:
		if not _consumables.has(id):
			return false
	for slot_id in profile.quick_slots:
		if slot_id != &"" and not _consumables.has(slot_id):
			return false
	return true

# 校验新档赠品配置，空字典表示无赠品。
func validate_gift(gift: Dictionary) -> bool:
	var seen := {}
	for key in gift:
		if not (key is String or key is StringName):
			return false
		var id := StringName(key)
		if id == &"" or seen.has(id) or not _consumables.has(id):
			return false
		if not _is_request_count(gift[key]):
			return false
		seen[id] = true
	return true

# 构建独立快照，视图按注入定义顺序排列。
func build_snapshot(profile: Profile, revision: int) -> Contracts.ConsumableSnapshot:
	var snapshot := Contracts.ConsumableSnapshot.new()
	if profile == null:
		return snapshot
	snapshot.warehouse_items = _build_views(profile.warehouse_consumables)
	snapshot.backpack_unequipped_items = _build_views(profile.backpack_consumables)
	snapshot.slots = profile.quick_slots.duplicate()
	snapshot.slot_views = _build_slot_views(profile)
	snapshot.total_carried_count = profile.get_backpack_total_count()
	snapshot.capacity = Profile.CONSUMABLE_CAPACITY
	snapshot.revision = revision
	return snapshot

# 从基地仓库批量取出到背包未装备池；先全量预检再一次写入候选。
func apply_withdraw(profile: Profile, quantities: Dictionary) -> String:
	if profile == null or quantities.is_empty():
		return "取出请求为空。"
	var parsed := _normalize_request_map(quantities)
	if parsed.size() != quantities.size():
		return "包含未知、重复或非法件数的消耗品。"
	var remaining_capacity := Profile.CONSUMABLE_CAPACITY - profile.get_backpack_total_count()
	var total_request := 0
	for id in parsed:
		var qty: int = parsed[id]
		if int(profile.warehouse_consumables.get(id, 0)) < qty:
			return "基地仓库中该消耗品数量不足。"
		if qty > remaining_capacity - total_request:
			return "背包消耗品容量不足（最多携带 %d 件）。" % Profile.CONSUMABLE_CAPACITY
		total_request += qty
	for id in parsed:
		var qty: int = parsed[id]
		_set_stack_count(profile.warehouse_consumables, id, int(profile.warehouse_consumables.get(id, 0)) - qty)
		_set_stack_count(profile.backpack_consumables, id, int(profile.backpack_consumables.get(id, 0)) + qty)
	return ""

# 从背包未装备池批量存回基地仓库；不动快捷槽，先预检库存与堆叠溢出。
func apply_deposit(profile: Profile, quantities: Dictionary) -> String:
	if profile == null or quantities.is_empty():
		return "存回请求为空。"
	var parsed := _normalize_request_map(quantities)
	if parsed.size() != quantities.size():
		return "包含未知、重复或非法件数的消耗品。"
	for id in parsed:
		var qty: int = parsed[id]
		if int(profile.backpack_consumables.get(id, 0)) < qty:
			return "背包未装备数量不足，已装备消耗品需先卸下。"
		if _checked_add(int(profile.warehouse_consumables.get(id, 0)), qty) < 0:
			return "基地仓库消耗品堆叠数量超出安全上限。"
	for id in parsed:
		var qty: int = parsed[id]
		_set_stack_count(profile.backpack_consumables, id, int(profile.backpack_consumables.get(id, 0)) - qty)
		_set_stack_count(profile.warehouse_consumables, id, int(profile.warehouse_consumables.get(id, 0)) + qty)
	return ""

# 将未装备池 1 件物品放入指定槽；槽非空时原槽物品退回未装备池，总持有量不变。
func apply_equip(profile: Profile, content_id: Variant, slot_index: Variant) -> String:
	if profile == null:
		return "槽位索引无效。"
	return apply_equip_containers(profile.backpack_consumables, profile.quick_slots, content_id, slot_index)

# 卸下指定非空槽到背包未装备池，不自动补充其他槽。
func apply_unequip(profile: Profile, slot_index: Variant) -> String:
	if profile == null:
		return "槽位索引无效。"
	return apply_unequip_containers(profile.backpack_consumables, profile.quick_slots, slot_index)

# 交换两个不同槽位的内容（支持与空槽换位），不改动其他数据。
func apply_swap(profile: Profile, first_slot: Variant, second_slot: Variant) -> String:
	if profile == null:
		return "槽位索引无效。"
	return apply_swap_containers(profile.quick_slots, first_slot, second_slot)

# 容器级装备规则：直接作用于传入未装备字典与四槽数组，供档案与远征运行时共用。
func apply_equip_containers(backpack: Dictionary[StringName, int], slots: Array[StringName], content_id: Variant, slot_index: Variant) -> String:
	if slots.size() != Profile.QUICK_SLOT_COUNT or not _is_valid_slot_index(slot_index):
		return "槽位索引无效。"
	if not (content_id is String or content_id is StringName):
		return "消耗品 ID 无效。"
	var id := StringName(content_id)
	if id == &"" or not _consumables.has(id):
		return "未知消耗品 ID。"
	if int(backpack.get(id, 0)) < 1:
		return "背包中可装备的未装备数量不足。"
	var index := int(slot_index)
	var previous := slots[index]
	if previous != &"":
		_set_stack_count(backpack, previous, int(backpack.get(previous, 0)) + 1)
	_set_stack_count(backpack, id, int(backpack.get(id, 0)) - 1)
	slots[index] = id
	return ""

# 容器级卸下规则：槽内物品退回未装备池，不自动补位。
func apply_unequip_containers(backpack: Dictionary[StringName, int], slots: Array[StringName], slot_index: Variant) -> String:
	if slots.size() != Profile.QUICK_SLOT_COUNT or not _is_valid_slot_index(slot_index):
		return "槽位索引无效。"
	var index := int(slot_index)
	var id := slots[index]
	if id == &"":
		return "槽位为空，无法卸下。"
	_set_stack_count(backpack, id, int(backpack.get(id, 0)) + 1)
	slots[index] = &""
	return ""

# 容器级交换规则：交换两个不同槽位内容（含空槽）。
func apply_swap_containers(slots: Array[StringName], first_slot: Variant, second_slot: Variant) -> String:
	if slots.size() != Profile.QUICK_SLOT_COUNT or not _is_valid_slot_index(first_slot) or not _is_valid_slot_index(second_slot):
		return "槽位索引无效。"
	var first := int(first_slot)
	var second := int(second_slot)
	if first == second:
		return "不能交换同一个槽位。"
	var temp := slots[first]
	slots[first] = slots[second]
	slots[second] = temp
	return ""

# 校验并规范化运行时未装备池与四槽，返回全新容器；非法时返回空字典。
func normalize_carried_containers(backpack: Variant, slots: Variant) -> Dictionary:
	if not backpack is Dictionary or not slots is Array or slots.size() != Profile.QUICK_SLOT_COUNT:
		return {}
	var normalized_backpack: Dictionary[StringName, int] = {}
	var total := 0
	for key in backpack:
		if not (key is String or key is StringName):
			return {}
		var id := StringName(key)
		if id == &"" or normalized_backpack.has(id) or not _consumables.has(id):
			return {}
		var value: Variant = backpack[key]
		if not (value is int) or value < 1 or value > Profile.MAX_COUNT:
			return {}
		if value > Profile.CONSUMABLE_CAPACITY - total:
			return {}
		total += value
		normalized_backpack[id] = value
	var normalized_slots: Array[StringName] = []
	for slot in slots:
		if not (slot is String or slot is StringName):
			return {}
		var slot_id := StringName(slot)
		if slot_id != &"":
			if not _consumables.has(slot_id) or total >= Profile.CONSUMABLE_CAPACITY:
				return {}
			total += 1
		normalized_slots.append(slot_id)
	return {"unequipped": normalized_backpack, "slots": normalized_slots}

# 只读校验未装备池与四槽是否满足引用与 8 件容量不变量。
func validate_carried_containers(backpack: Variant, slots: Variant) -> bool:
	return not normalize_carried_containers(backpack, slots).is_empty()

# 消耗未装备池 1 件物品，不动快捷槽；先预检再一次写入。
func apply_consume_unequipped(backpack: Dictionary[StringName, int], content_id: Variant) -> String:
	if not (content_id is String or content_id is StringName):
		return "消耗品 ID 无效。"
	var id := StringName(content_id)
	if id == &"" or not _consumables.has(id):
		return "未知消耗品 ID。"
	var count := int(backpack.get(id, 0))
	if count < 1:
		return "背包中该消耗品数量不足。"
	_set_stack_count(backpack, id, count - 1)
	return ""

# 消耗指定快捷槽的 1 件物品：清空该槽但不退回未装备池、不自动补位。
func apply_consume_slot(slots: Array[StringName], slot_index: Variant) -> String:
	if slots.size() != Profile.QUICK_SLOT_COUNT or not _is_valid_slot_index(slot_index):
		return "槽位索引无效。"
	var index := int(slot_index)
	var id := slots[index]
	if id == &"":
		return "槽位为空，无法使用。"
	if not _consumables.has(id):
		return "未知消耗品 ID。"
	slots[index] = &""
	return ""

# 向背包未装备池原子新增指定数量消耗品：全量预检通过后才写入，不动快捷槽。
func apply_add_carried(backpack: Dictionary, slots: Array, content_id: Variant, quantity: Variant) -> String:
	if not (content_id is String or content_id is StringName):
		return "消耗品 ID 无效。"
	var id := StringName(content_id)
	if id == &"" or not _consumables.has(id) or _consumables[id] == null:
		return "未知消耗品 ID。"
	if not (quantity is int) or int(quantity) < 1 or int(quantity) > Profile.MAX_COUNT:
		return "添加数量必须是有效正整数。"
	if not validate_carried_containers(backpack, slots):
		return "随身消耗品容器数据无效。"
	var carried := _count_carried(backpack, slots)
	var remaining := Profile.CONSUMABLE_CAPACITY - carried
	if remaining <= 0:
		return "随身消耗品已满（%d/%d）。" % [carried, Profile.CONSUMABLE_CAPACITY]
	var qty := int(quantity)
	if qty > remaining:
		return "随身消耗品容量不足（剩余 %d 件，请求添加 %d 件）。" % [remaining, qty]
	var next_count := _checked_add(int(backpack.get(id, 0)), qty)
	if next_count < 1:
		return "该消耗品堆叠数量超出安全上限。"
	backpack[id] = next_count
	return ""


# 构建只含背包未装备池与四槽的独立快照（不携带仓库物品）。
func build_carried_snapshot(backpack: Dictionary[StringName, int], slots: Array[StringName], revision: int) -> Contracts.ConsumableSnapshot:
	var snapshot := Contracts.ConsumableSnapshot.new()
	snapshot.backpack_unequipped_items = _build_views(backpack)
	snapshot.slots = slots.duplicate()
	snapshot.slot_views = _build_slot_views_from_ids(slots)
	snapshot.total_carried_count = _count_carried(backpack, slots)
	snapshot.capacity = Profile.CONSUMABLE_CAPACITY
	snapshot.revision = revision
	return snapshot

# 构建独立的基地医疗制作快照，配方按消耗品注入顺序，材料按 sort_order 排列。
func build_base_craft_snapshot(profile: Profile, revision: int) -> Contracts.BaseCraftSnapshot:
	var snapshot := Contracts.BaseCraftSnapshot.new()
	snapshot.revision = revision
	snapshot.max_quantity_limit = Profile.MAX_COUNT
	if profile == null:
		return snapshot
	snapshot.can_operate = not profile.expedition_was_active
	for mat_id in _material_order:
		var mat_def = _materials[mat_id]
		var label: String = mat_def.get_display_name() if mat_def != null else String(mat_id)
		snapshot.materials.append(WarehouseContracts.MaterialView.new(mat_id, label, maxi(0, _material_balance(profile, mat_id))))
	for id in _order:
		if not _base_recipes.has(id):
			continue
		var parsed := _parse_base_recipe(id)
		var stock := _warehouse_stock(profile, id)
		if bool(parsed["ok"]):
			var recipe_materials: Dictionary[StringName, int] = parsed["materials"]
			var unit_lines: Array[Contracts.BaseCraftMaterialView] = []
			for mat_id in recipe_materials:
				var unit: int = recipe_materials[mat_id]
				var owned := maxi(0, _material_balance(profile, mat_id))
				unit_lines.append(Contracts.BaseCraftMaterialView.new(mat_id, _material_label(mat_id), unit, unit, owned, maxi(0, unit - owned)))
			var def = parsed["def"]
			var max_qty := _max_craftable_for(profile, recipe_materials, stock)
			snapshot.recipes.append(Contracts.BaseCraftRecipeView.new(
				id, def.get_display_name(), def.get_icon(), def.get_heal_amount(), def.get_cooldown_duration(),
				def.get_cooldown_group(), stock, max_qty, true, "", unit_lines
			))
		else:
			# 配置错误的配方仍保留在列表中并标记无效原因，方便界面展示。
			var known_def = _consumables.get(id)
			var label: String = known_def.get_display_name() if known_def != null else String(id)
			snapshot.recipes.append(Contracts.BaseCraftRecipeView.new(
				id, label, known_def.get_icon() if known_def != null else null,
				known_def.get_heal_amount() if known_def != null else 0,
				known_def.get_cooldown_duration() if known_def != null else 0,
				known_def.get_cooldown_group() if known_def != null else &"",
				maxi(0, stock), 0, false, String(parsed["error"]), []
			))
	return snapshot

# 按正式配方与当前材料计算指定数量的整批制作预览，不写盘也不改档案。
func preview_base_craft(profile: Profile, request: Contracts.BaseCraftRequest) -> Contracts.BaseCraftPreview:
	if profile == null:
		return Contracts.BaseCraftPreview.new(false, "玩家数据不可用。")
	if request == null:
		return Contracts.BaseCraftPreview.new(false, "制作请求无效。")
	var parsed := _parse_base_recipe(request.consumable_id)
	var parsed_id: StringName = parsed["id"]
	if not bool(parsed["ok"]):
		return Contracts.BaseCraftPreview.new(false, String(parsed["error"]), parsed_id)
	var stock := _warehouse_stock(profile, parsed_id)
	var preview := Contracts.BaseCraftPreview.new(false, "", parsed_id, 0, 0, maxi(0, stock))
	if stock < 0:
		preview.error = "成品仓库库存数据异常。"
		return preview
	var recipe_materials: Dictionary[StringName, int] = parsed["materials"]
	preview.max_craftable = _max_craftable_for(profile, recipe_materials, stock)
	if not (request.quantity is int):
		preview.error = "制作数量必须是整数。"
		return preview
	var qty: int = request.quantity
	preview.quantity = qty
	var material_error := ""
	for mat_id in recipe_materials:
		var unit: int = recipe_materials[mat_id]
		var owned := _material_balance(profile, mat_id)
		if owned < 0 and material_error.is_empty():
			material_error = "材料库存数据异常。"
		var total := _checked_multiply(unit, qty)
		if total < 0 and material_error.is_empty():
			material_error = "材料总需求量超出数值安全上限。"
		var missing := -1 if total < 0 else maxi(0, total - maxi(0, owned))
		preview.materials.append(Contracts.BaseCraftMaterialView.new(mat_id, _material_label(mat_id), unit, total, maxi(0, owned), missing))
	if qty < 1:
		preview.error = "制作数量必须至少为 1。"
		return preview
	if qty > Profile.MAX_COUNT:
		preview.error = "制作数量超出安全上限。"
		return preview
	if material_error != "":
		preview.error = material_error
		return preview
	if _checked_add(stock, qty) < 0:
		preview.error = "成品仓库堆叠数量超出安全上限。"
		return preview
	var shortage_parts: Array[String] = []
	for line in preview.materials:
		if line.missing_quantity > 0:
			shortage_parts.append("%s 缺少 %d（需 %d / 有 %d）" % [line.display_name, line.missing_quantity, line.total_quantity, line.owned_quantity])
	if not shortage_parts.is_empty():
		preview.error = "材料不足，无法整批制作：" + "；".join(shortage_parts)
		return preview
	preview.valid = true
	preview.error = ""
	return preview

# 在候选档案上按权威重算结果整批扣料并入库；先在局部字典完成后一次替换。
func apply_base_craft(profile: Profile, request: Contracts.BaseCraftRequest) -> String:
	var preview := preview_base_craft(profile, request)
	if not preview.valid:
		return preview.error
	var next_materials: Dictionary[StringName, int] = profile.materials.duplicate()
	for line in preview.materials:
		if line.total_quantity < 1:
			return "材料数量在应用前复核失败。"
		var left := line.owned_quantity - line.total_quantity
		if left < 0:
			return "材料数量在应用前复核失败。"
		next_materials[line.material_id] = left
	var next_warehouse: Dictionary[StringName, int] = profile.warehouse_consumables.duplicate()
	var next_stock := _checked_add(preview.warehouse_quantity, preview.quantity)
	if next_stock < 1 or next_stock > Profile.MAX_COUNT:
		return "成品仓库库存超出安全上限。"
	next_warehouse[preview.content_id] = next_stock
	profile.materials = next_materials
	profile.warehouse_consumables = next_warehouse
	return ""

# 严格校验消耗品定义与基地配方完整性，返回规范化材料字典而不强转非法值。
func _parse_base_recipe(content_id: Variant) -> Dictionary:
	if not (content_id is String or content_id is StringName):
		return {"ok": false, "id": &"", "def": null, "materials": {}, "error": "消耗品 ID 无效。"}
	var id := StringName(content_id)
	if id == &"" or not _consumables.has(id) or _consumables[id] == null:
		return {"ok": false, "id": id, "def": null, "materials": {}, "error": "未知消耗品 ID。"}
	var def = _consumables[id]
	if def.get_heal_amount() <= 0 or def.get_cooldown_duration() < 1 or def.get_cooldown_group() == &"":
		return {"ok": false, "id": id, "def": def, "materials": {}, "error": "消耗品定义不完整，不能用于医疗制作。"}
	if not _base_recipes.has(id) or not (_base_recipes[id] is Dictionary):
		return {"ok": false, "id": id, "def": def, "materials": {}, "error": "该消耗品没有有效的基地制作配方。"}
	var raw_recipe: Dictionary = _base_recipes[id]
	if raw_recipe.is_empty():
		return {"ok": false, "id": id, "def": def, "materials": {}, "error": "基地配方材料为空。"}
	var typed: Dictionary[StringName, int] = {}
	for raw_key in raw_recipe:
		if not (raw_key is String or raw_key is StringName):
			return {"ok": false, "id": id, "def": def, "materials": {}, "error": "配方材料 ID 类型无效。"}
		var mat_id := StringName(raw_key)
		if mat_id == &"" or typed.has(mat_id) or not _materials.has(mat_id) or _materials[mat_id] == null:
			return {"ok": false, "id": id, "def": def, "materials": {}, "error": "配方引用未知、重复或无效的材料。"}
		var amount: Variant = raw_recipe[raw_key]
		if not (amount is int) or amount < 1 or amount > Profile.MAX_COUNT:
			return {"ok": false, "id": id, "def": def, "materials": {}, "error": "配方材料数量必须是有效正整数。"}
		typed[mat_id] = amount
	return {"ok": true, "id": id, "def": def, "materials": typed, "error": ""}

# 最大可制数取各材料持有量整除单份需求的最小值，并受成品堆叠上限约束。
@warning_ignore("integer_division")
func _max_craftable_for(profile: Profile, recipe_materials: Dictionary[StringName, int], warehouse_owned: int) -> int:
	if profile == null or warehouse_owned < 0 or warehouse_owned > Profile.MAX_COUNT or recipe_materials.is_empty():
		return 0
	var best := Profile.MAX_COUNT - warehouse_owned
	for mat_id in recipe_materials:
		var owned := _material_balance(profile, mat_id)
		var unit: int = recipe_materials[mat_id]
		if owned < 0 or unit < 1:
			return 0
		var can: int = owned / unit
		best = mini(best, can)
	return maxi(0, best)

# 读取合法的仓库成品堆叠件数；缺失按 0，异常值返回 -1。
func _warehouse_stock(profile: Profile, id: StringName) -> int:
	if profile == null:
		return -1
	var value: Variant = profile.warehouse_consumables.get(id, 0)
	if not (value is int) or value < 0 or value > Profile.MAX_COUNT:
		return -1
	return value

# 读取合法的材料余额；缺失按 0，异常值返回 -1。
func _material_balance(profile: Profile, mat_id: StringName) -> int:
	if profile == null:
		return -1
	var value: Variant = profile.materials.get(mat_id, 0)
	if not (value is int) or value < 0 or value > Profile.MAX_COUNT:
		return -1
	return value

# 从注入的材料定义读取显示名称，不硬编码材料名。
func _material_label(mat_id: StringName) -> String:
	var mat_def = _materials.get(mat_id)
	return mat_def.get_display_name() if mat_def != null else String(mat_id)

# 非负安全乘法，超过 JSON 精确整数上限时返回 -1。
@warning_ignore("integer_division")
func _checked_multiply(a: int, b: int) -> int:
	if a < 0 or b < 0 or (a > 0 and b > Profile.MAX_COUNT / a):
		return -1
	return a * b

func _build_views(source: Dictionary[StringName, int]) -> Array[Contracts.ConsumableItemView]:
	var views: Array[Contracts.ConsumableItemView] = []
	for id in _order:
		if source.get(id, 0) > 0:
			var definition = _consumables.get(id)
			if definition != null:
				views.append(Contracts.ConsumableItemView.new(
					id, definition.get_display_name(), definition.get_icon(), source[id],
					definition.get_heal_amount(), definition.get_cooldown_duration(), definition.get_cooldown_group()
				))
	return views

# 固定四槽各自生成独立展示视图（quantity 恒为 1，不计入其他列表）。
func _build_slot_views(profile: Profile) -> Array[Contracts.ConsumableItemView]:
	if profile == null:
		return _build_slot_views_from_ids([])
	return _build_slot_views_from_ids(profile.quick_slots)

func _build_slot_views_from_ids(source_slots: Array[StringName]) -> Array[Contracts.ConsumableItemView]:
	var views: Array[Contracts.ConsumableItemView] = []
	views.resize(Profile.QUICK_SLOT_COUNT)
	for i in mini(source_slots.size(), Profile.QUICK_SLOT_COUNT):
		var id := source_slots[i]
		if id == &"":
			continue
		var definition = _consumables.get(id)
		if definition != null:
			views[i] = Contracts.ConsumableItemView.new(
				id, definition.get_display_name(), definition.get_icon(), 1,
				definition.get_heal_amount(), definition.get_cooldown_duration(), definition.get_cooldown_group()
			)
		else:
			views[i] = Contracts.ConsumableItemView.new(id, String(id), null, 1)
	return views

func _count_carried(backpack: Dictionary[StringName, int], slots: Array[StringName]) -> int:
	var total := 0
	for id in backpack:
		var value: Variant = backpack[id]
		if not (value is int) or value < 0 or value > Profile.CONSUMABLE_CAPACITY - total:
			return Profile.CONSUMABLE_CAPACITY + 1
		total += value
	for slot_id in slots:
		if slot_id != &"":
			total += 1
	return total

func _normalize_request_map(quantities: Dictionary) -> Dictionary[StringName, int]:
	var result: Dictionary[StringName, int] = {}
	for key in quantities:
		if not (key is String or key is StringName):
			return {}
		var id := StringName(key)
		if id == &"" or result.has(id) or not _consumables.has(id) or not _is_request_count(quantities[key]):
			return {}
		result[id] = quantities[key]
	return result

func _set_stack_count(target: Dictionary[StringName, int], id: StringName, value: int) -> void:
	if value <= 0:
		target.erase(id)
	else:
		target[id] = value

func _is_valid_slot_index(value: Variant) -> bool:
	return value is int and value >= 0 and value < Profile.QUICK_SLOT_COUNT

func _is_raw_positive_count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 1 and value <= Profile.MAX_COUNT and int(value) == value

func _is_request_count(value: Variant) -> bool:
	return value is int and value >= 1 and value <= Profile.MAX_COUNT

func _checked_add(a: int, b: int) -> int:
	if a < 0 or b < 0 or b > Profile.MAX_COUNT - a:
		return -1
	return a + b
