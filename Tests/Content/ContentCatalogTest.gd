## 无界面验证内容 ID、CSV 校验和目录查询。
## 只写入本次独有的测试目录，清理后以退出码报告结果。
extends SceneTree

const ID = preload("res://Scripts/Content/ContentID.gd")
const Loader = preload("res://Scripts/Content/ContentLoader.gd")
const MAT := "id,name_zh,icon,sort_order\nwood,木材,,1\niron,铁,,2\n"
const LOOT := "id,name_zh,weight_grams,icon\nshield,盾,100,\n"
const REL := "loot_id,material_id,quantity\nshield,wood,2\nshield,iron,1\n"
const CONS_HEADER := "id,name_zh,icon,heal_amount,cooldown_group,cooldown_duration\n"
const BREC_HEADER := "consumable_id,material_id,quantity\n"
const EREC_HEADER := "consumable_id,soul_cost\n"
const CONS := CONS_HEADER + "syringe_a,测试血针A,,10,healing,20\nsyringe_b,测试血针B,,20,healing,40\n"
const BREC := BREC_HEADER + "syringe_a,wood,1\nsyringe_b,wood,2\n"
const EREC := EREC_HEADER + "syringe_a,3\n"
const EXPECTED_SYRINGES := [
	{
		"id": &"core:consumable/small_syringe", "name": "小型血针", "heal": 15, "cooldown": 20, "cost": 2,
		"recipe": {&"core:material/cloth": 2, &"core:material/iron": 1},
	},
	{
		"id": &"core:consumable/medium_syringe", "name": "中型血针", "heal": 30, "cooldown": 40, "cost": 5,
		"recipe": {&"core:material/cloth": 4, &"core:material/iron": 2},
	},
	{
		"id": &"core:consumable/large_syringe", "name": "大型血针", "heal": 50, "cooldown": 60, "cost": 9,
		"recipe": {&"core:material/cloth": 6, &"core:material/iron": 3, &"core:material/leather": 2},
	},
	{
		"id": &"core:consumable/special_syringe", "name": "特制血针", "heal": 80, "cooldown": 90, "cost": -1,
		"recipe": {&"core:material/cloth": 8, &"core:material/steel": 2, &"core:material/leather": 3},
	},
]
var _checks := 0
var _failures := 0
var _dir: String

# 等待自动加载节点初始化完毕。
func _initialize() -> void:
	_run.call_deferred()

# 统一运行并在清理失败时也返回非零状态。
func _run() -> void:
	_test_ids()
	_test_catalog()
	_test_consumable_catalog()
	_dir = ProjectSettings.globalize_path("res://.ai/tmp/content_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if not DirAccess.dir_exists_absolute(_dir) and DirAccess.make_dir_recursive_absolute(_dir) == OK:
		_test_csv()
		_test_consumable_csv()
		for file in ["materials.csv", "loot.csv", "loot_yields.csv", "consumables.csv", "base_recipes.csv", "expedition_recipes.csv"]:
			var path := _dir.path_join(file)
			if FileAccess.file_exists(path):
				_check(DirAccess.remove_absolute(path) == OK, "cleanup " + file)
		_check(DirAccess.remove_absolute(_dir) == OK, "cleanup test directory")
	else:
		_check(false, "cannot create isolated directory")
	print("CONTENT_TEST_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

# 单项失败不跳过其他独立检查。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[ContentCatalogTest] " + label)

# 覆盖标识语法和短引用解析。
func _test_ids() -> void:
	_check(ID.build_id("core", "loot", "item_2") == &"core:loot/item_2", "build ID")
	_check(ID.get_namespace("core:loot/test") == &"core", "namespace")
	_check(ID.resolve_reference("wood", "test", "material") == &"test:material/wood", "local")
	_check(ID.resolve_reference("mod:loot/ice", "core", "loot") == &"mod:loot/ice", "explicit pack")
	_check(ID.resolve_reference("core:loot/ice", "core", "material") == &"", "wrong type")
	for segment in ["", "9wood", "_a", "中文", "Iron", "a b", "a-b", "../wood", "a:b"]:
		_check(not ID.is_valid_segment(segment), "segment " + segment)
	for value in ["core:", "core:loot", "core:loot/a/b", "a:b:c/d", ":loot/a"]:
		_check(not ID.is_valid_full_id(value), "full ID " + value)
	_check(ID.build_id("core", "consumable", "small_syringe") == &"core:consumable/small_syringe", "consumable full ID")
	_check(ID.resolve_reference("small_syringe", "core", "consumable") == &"core:consumable/small_syringe", "consumable local ref")
	_check(ID.resolve_reference("core:material/cloth", "core", "consumable") == &"", "consumable ref rejects material type")
	_check(ID.resolve_reference("core:consumable/small_syringe", "core", "material") == &"", "material ref rejects consumable type")

# 使用真实 Autoload，验证重复初始化和查询集合的独立性。
func _test_catalog() -> void:
	var catalog := root.get_node_or_null("ContentCatalog")
	if catalog == null or not catalog.is_initialized():
		_check(false, "catalog unavailable")
		return
	var ids: Array[StringName] = catalog.get_material_ids()
	_check(ids.size() >= 5, "core materials")
	var previous := -1
	for id in ids:
		var order: int = catalog.get_material(id).get_sort_order()
		_check(order >= previous, "material order")
		previous = order
	ids.clear()
	_check(catalog.has_material(&"core:material/iron"), "material IDs isolated")
	var shield := &"core:loot/iron_bound_shield"
	var items: Array[StringName] = catalog.get_loot_ids()
	_check(items.size() >= 20, "core loot")
	items.clear()
	_check(catalog.has_loot(shield), "loot IDs isolated")
	var yields: Dictionary = catalog.get_loot_yields(shield)
	_check(yields.has(&"core:material/wood") and yields.has(&"core:material/iron"), "mixed yields")
	yields.clear()
	_check(catalog.get_loot_yields(shield).size() >= 2, "yield copy")
	_check(catalog.get_loot(&"missing") == null and catalog.get_loot_yields(&"missing").is_empty(), "unknown")
	var before: Resource = catalog.get_loot(shield)
	catalog._initialize_core()
	_check(before != null and catalog.get_loot(shield) == before, "idempotent initialization")

# 使用真实目录核对四种血针、两类配方、逻辑时间冷却与查询隔离。
func _test_consumable_catalog() -> void:
	var catalog := root.get_node_or_null("ContentCatalog")
	if catalog == null or not catalog.is_initialized():
		_check(false, "consumable catalog unavailable")
		return
	var consumable_ids: Array[StringName] = catalog.get_consumable_ids()
	var base_ids: Array[StringName] = catalog.get_base_recipe_ids()
	var expedition_ids: Array[StringName] = catalog.get_expedition_recipe_ids()
	_check(consumable_ids.size() == 4 and base_ids.size() == 4 and expedition_ids.size() == 3, "consumable ID list sizes")
	for index in EXPECTED_SYRINGES.size():
		var expected: Dictionary = EXPECTED_SYRINGES[index]
		var id: StringName = expected["id"]
		var item = catalog.get_consumable(id)
		_check(catalog.has_consumable(id) and item != null, "has syringe " + String(id))
		if item == null:
			continue
		_check(item.get_content_id() == id and item.get_display_name() == expected["name"], "syringe identity/name")
		_check(item.get_icon() == null, "syringe optional icon empty")
		_check(item.get_heal_amount() == expected["heal"], "syringe heal amount")
		_check(item.get_cooldown_group() == &"healing", "syringe healing cooldown group")
		_check(item.get_cooldown_duration() == expected["cooldown"], "syringe logic cooldown")
		_check(catalog.has_base_recipe(id) and _same_recipe(catalog.get_base_recipe(id), expected["recipe"]), "base recipe values")
		_check(consumable_ids[index] == id and base_ids[index] == id, "consumable/base CSV order")
		if index < 3:
			_check(expedition_ids[index] == id, "expedition CSV order")
		var cost: int = expected["cost"]
		if cost > 0:
			_check(catalog.has_expedition_recipe(id) and catalog.get_expedition_soul_cost(id) == cost, "expedition cost")
		else:
			_check(not catalog.has_expedition_recipe(id) and catalog.get_expedition_soul_cost(id) == -1, "special not in expedition")
	var small: StringName = EXPECTED_SYRINGES[0]["id"]
	var small_def = catalog.get_consumable(small)
	var recipe_copy: Dictionary = catalog.get_base_recipe(small)
	recipe_copy[&"core:material/cloth"] = 999
	recipe_copy.clear()
	_check(_same_recipe(catalog.get_base_recipe(small), EXPECTED_SYRINGES[0]["recipe"]), "recipe copy isolated")
	consumable_ids.clear()
	base_ids.clear()
	expedition_ids.clear()
	_check(catalog.get_consumable_ids().size() == 4 and catalog.get_base_recipe_ids().size() == 4 and catalog.get_expedition_recipe_ids().size() == 3, "ID arrays isolated")
	_check(catalog.get_consumable(&"core:consumable/missing") == null and not catalog.has_consumable(&"core:consumable/missing"), "unknown consumable")
	_check(catalog.get_consumable(&"core:loot/wooden_bowl") == null and not catalog.has_loot(small) and not catalog.has_material(small), "consumable separate from loot/material")
	_check(catalog.get_base_recipe(&"core:consumable/missing").is_empty() and not catalog.has_base_recipe(&"core:consumable/missing"), "unknown base recipe")
	_check(catalog.get_expedition_soul_cost(&"core:consumable/missing") == -1 and not catalog.has_expedition_recipe(&"core:consumable/missing"), "unknown expedition recipe")
	_check(catalog.get_material_ids().size() == 5 and catalog.get_loot_ids().size() == 20, "material and loot ID sets unchanged")
	_check(small_def != null and catalog.get_consumable(small) == small_def and small_def.get_cooldown_duration() == 20, "static cooldown stateless identity")
	catalog._initialize_core()
	_check(catalog.get_consumable(small) == small_def and small_def.get_cooldown_duration() == 20 and small_def.get_cooldown_group() == &"healing", "idempotent cooldown values")

	# 05C 验收 01：四档基地配方顺序、引用完整性与副本隔离核对。
	var expected_recipe_ids: Array[StringName] = []
	for entry in EXPECTED_SYRINGES:
		expected_recipe_ids.append(entry["id"])
	_check(catalog.get_base_recipe_ids() == expected_recipe_ids, "05C base_recipe_ids 为小中大特顺序")
	var material_ids: Array[StringName] = catalog.get_material_ids()
	for expected_id in expected_recipe_ids:
		var recipe: Dictionary = catalog.get_base_recipe(expected_id)
		var refs_ok := not recipe.is_empty()
		for material_key in recipe:
			if not material_ids.has(StringName(material_key)) or not (recipe[material_key] is int) or int(recipe[material_key]) < 1:
				refs_ok = false
		_check(catalog.has_base_recipe(expected_id) and refs_ok, "05C 配方非空且引用合法材料 " + String(expected_id))

# 按键值对比较材料表，忽略字典类型标注差异。
func _same_recipe(actual: Dictionary, expected: Dictionary) -> bool:
	if actual.size() != expected.size():
		return false
	for key in expected:
		if not actual.has(key) or actual[key] != expected[key]:
			return false
	return true

# 在隔离目录内覆盖测试输入，不触碰正式表。
func _write(file: String, body: String) -> void:
	var stream := FileAccess.open(_dir.path_join(file), FileAccess.WRITE)
	if stream == null:
		_check(false, "write " + file)
		return
	stream.store_string(body)
	stream.close()

# 每次用同一组临时文件，失败时不得暴露部分定义。
func _load(
	materials: String,
	loot: String,
	relations: String,
	consumables: String = CONS,
	base_recipes: String = BREC,
	expedition_recipes: String = EREC
) -> Loader.LoadResult:
	_write("materials.csv", materials)
	_write("loot.csv", loot)
	_write("loot_yields.csv", relations)
	_write("consumables.csv", consumables)
	_write("base_recipes.csv", base_recipes)
	_write("expedition_recipes.csv", expedition_recipes)
	return Loader.new().load_pack(_dir, "test")

# 同时验证错误位置、原因和全部五类结果均未发布。
func _reject(result: Loader.LoadResult, expected: String) -> void:
	_check(
		not result.succeeded
		and result.loot.is_empty()
		and result.materials.is_empty()
		and result.consumables.is_empty()
		and result.base_recipes.is_empty()
		and result.expedition_recipes.is_empty()
		and "\n".join(result.errors).contains(expected),
		expected
	)

# 测试真实文件读取、跨表引用、边界和失败后重试。
func _test_csv() -> void:
	_reject(Loader.new().load_pack(_dir, "test"), "open failed")
	var quoted := "\uFEFFname_zh,id,icon,sort_order\r\n\"木,材\",wood,,0\r\n\r\n铁,iron,,1\r\n"
	var result := _load(quoted, LOOT, REL.replace("shield,wood", "test:loot/shield,test:material/wood"))
	_check(result.succeeded, "BOM, CRLF, reordered columns, full references")
	if result.succeeded:
		_check(result.materials[&"test:material/wood"].get_display_name() == "木,材", "quoted comma")
		var item := result.loot[&"test:loot/shield"]
		_check(item.get_weight_grams() == 100 and item.get_yields()[&"test:material/wood"] == 2, "values")
	_reject(_load(MAT.replace("name_zh", "id"), LOOT, REL), "duplicate column")
	_reject(_load(MAT.replace("icon", "extra"), LOOT, REL), "unknown column")
	_reject(_load(MAT, LOOT.replace("100,", "100"), REL), "loot.csv:2 | columns")
	_reject(_load(MAT + "wood,重复,,4\n", LOOT, REL), "materials.csv:4 | id")
	_reject(_load(MAT, LOOT.replace("盾", " "), REL), "name_zh")
	for value in ["0", "-1", "", "10g", "1.5", "1e2", "9223372036854775808"]:
		_reject(_load(MAT, LOOT.replace("100", value), REL), "loot.csv:2 | weight_grams")
	_reject(_load(MAT, LOOT, REL.replace(",2", ",0")), "quantity")
	_reject(_load(MAT, LOOT, REL.replace("wood", "foreign:material/wood")), "unknown material")
	_reject(_load(MAT, LOOT, REL.replace("shield", "bad")), "unknown loot")
	_reject(_load(MAT, LOOT, REL + "shield,test:material/wood,1\n"), "duplicate yield")
	_reject(_load(MAT, LOOT + "other,其他,1,\n", REL), "missing yield")
	for path in ["../file.png", "res://icon.svg", "/a.png", "code.gd"]:
		_reject(_load(MAT, LOOT.replace("100,", "100," + path), REL), "invalid relative image path")
	var optional := _load(MAT, LOOT.replace("100,", "100,missing.png"), REL)
	_check(optional.succeeded and optional.warnings.size() == 1, "missing optional icon")
	_check(_load(MAT, LOOT, REL).succeeded, "retry")

# 覆盖消耗品、基地配方、远征配方与冷却配置的合法与非法 CSV 输入。
func _test_consumable_csv() -> void:
	var cons_valid := CONS_HEADER + "mix_a,混合A,,12,healing,18\nmix_b,混合B,,25,healing,50\nmod_x,扩展针,,30,buff_1,33\n"
	var brec_valid := BREC_HEADER + "test:consumable/mix_a,wood,1\nmix_a,test:material/iron,3\nmix_b,iron,2\nmod_x,test:material/wood,4\n"
	var erec_valid := EREC_HEADER + "test:consumable/mix_a,4\nmix_b,7\n"
	var ok_result := _load(MAT, LOOT, REL, cons_valid, brec_valid, erec_valid)
	_check(ok_result.succeeded and ok_result.errors.is_empty(), "valid multi-group config " + "; ".join(ok_result.errors))
	if ok_result.succeeded:
		_check(ok_result.consumables.size() == 3 and ok_result.base_recipes.size() == 3 and ok_result.expedition_recipes.size() == 2, "multi-group counts")
		var mix_a = ok_result.consumables.get(&"test:consumable/mix_a")
		var mix_b = ok_result.consumables.get(&"test:consumable/mix_b")
		var mod_x = ok_result.consumables.get(&"test:consumable/mod_x")
		_check(mix_a != null and mix_b != null and mod_x != null, "multi-group lookup")
		if mix_a != null and mix_b != null and mod_x != null:
			_check(mix_a.get_display_name() == "混合A" and mix_a.get_heal_amount() == 12, "custom consumable fields")
			_check(mix_a.get_cooldown_group() == mix_b.get_cooldown_group() and mix_a.get_cooldown_duration() == 18 and mix_b.get_cooldown_duration() == 50, "same group different durations allowed")
			_check(mod_x.get_cooldown_group() == &"buff_1" and mod_x.get_cooldown_duration() == 33, "different cooldown group allowed")
		_check(_same_recipe(ok_result.base_recipes.get(&"test:consumable/mix_a", {}), {&"test:material/wood": 1, &"test:material/iron": 3}), "resolved material full IDs")
		_check(ok_result.expedition_recipes.get(&"test:consumable/mix_a", -1) == 4 and ok_result.expedition_recipes.get(&"test:consumable/mix_b", -1) == 7 and not ok_result.expedition_recipes.has(&"test:consumable/mod_x"), "expedition recipe map")
		var inner_copy: Dictionary = ok_result.base_recipes[&"test:consumable/mix_a"]
		inner_copy.clear()
		_check(_load(MAT, LOOT, REL, cons_valid, brec_valid, erec_valid).base_recipes.size() == 3, "loader fresh state per call")

	_reject(_load(MAT, LOOT, REL, CONS_HEADER.replace(",cooldown_duration", "") + "syringe_a,测试血针A,,10,healing\n"), "consumables.csv:1 | cooldown_duration")
	_reject(_load(MAT, LOOT, REL, CONS_HEADER.replace(",cooldown_group", "") + "syringe_a,测试血针A,,10,20\n"), "consumables.csv:1 | cooldown_group")
	_reject(_load(MAT, LOOT, REL, "id,name_zh,icon,heal_amount,cooldown_group,cooldown_group,cooldown_duration\nsyringe_a,测试血针A,,10,healing,healing,20\n"), "cooldown_group | missing or duplicate column")
	_reject(_load(MAT, LOOT, REL, "id,name_zh,icon,heal_amount,cooldown_group,cooldown_duration,cooldown_seconds\nsyringe_a,测试血针A,,10,healing,20,1\n"), "unknown column")
	_reject(_load(MAT, LOOT, REL, CONS + "syringe_a,重复针,,12,healing,10\n"), "consumables.csv:4 | id")
	for bad_id in ["9abc", "Bad", "a-b", "_x", "中文", "a/b"]:
		_reject(_load(MAT, LOOT, REL, CONS_HEADER + bad_id + ",坏ID,,10,healing,20\n"), "consumables.csv:2 | id")
	_reject(_load(MAT, LOOT, REL, CONS_HEADER + "noname, ,,10,healing,20\n"), "consumables.csv:2 | name_zh")
	_reject(_load(MAT, LOOT, REL, CONS.replace("syringe_a,测试血针A,,", "syringe_a,测试血针A,res://icon.svg,")), "invalid relative image path")
	var icon_optional := _load(MAT, LOOT, REL, CONS.replace("syringe_a,测试血针A,,", "syringe_a,测试血针A,missing_icon.png,"))
	_check(icon_optional.succeeded and icon_optional.warnings.size() == 1 and icon_optional.consumables[&"test:consumable/syringe_a"].get_icon() == null, "consumable missing optional icon")

	for value in ["0", "-1", "", "1.5", "1e1", "+10", "9223372036854775808"]:
		_reject(_load(MAT, LOOT, REL, CONS_HEADER + "bad_heal,坏治疗,," + value + ",healing,20\n"), "consumables.csv:2 | heal_amount")
	for value in ["0", "-1", "", "20.5", "2e1", "+20", "9223372036854775808"]:
		_reject(_load(MAT, LOOT, REL, CONS_HEADER + "bad_cd,坏冷却,,10,healing," + value + "\n"), "consumables.csv:2 | cooldown_duration")
	for value in ["", " ", "healing ", "Healing", "heal-group", "中文", "9heal", "a/b", "a:b"]:
		_reject(_load(MAT, LOOT, REL, CONS_HEADER + "bad_grp,坏组,,10," + value + ",20\n"), "consumables.csv:2 | cooldown_group")

	for value in ["0", "-1", "", "1.5"]:
		_reject(_load(MAT, LOOT, REL, CONS, BREC_HEADER + "syringe_a,wood," + value + "\nsyringe_b,wood,2\n"), "base_recipes.csv:2 | quantity")
	_reject(_load(MAT, LOOT, REL, CONS, BREC_HEADER + "syringe_a,wood\nsyringe_b,wood,2\n"), "base_recipes.csv:2 | columns")
	var unknown_mat := _load(MAT, LOOT, REL, CONS, BREC_HEADER + "syringe_a,ghost_mat,1\nsyringe_b,wood,2\n")
	_reject(unknown_mat, "base_recipes.csv:2 | material_id")
	_reject(unknown_mat, "unknown material")
	for bad_mat in ["test:loot/shield", "test:consumable/syringe_b", "core:material/iron"]:
		_reject(_load(MAT, LOOT, REL, CONS, BREC_HEADER + "syringe_a," + bad_mat + ",1\nsyringe_b,wood,2\n"), "unknown material")
	var dup_mat := _load(MAT, LOOT, REL, CONS, BREC_HEADER + "syringe_a,wood,1\nsyringe_a,test:material/wood,2\nsyringe_b,wood,2\n")
	_reject(dup_mat, "base_recipes.csv:3 | material_id")
	_reject(dup_mat, "duplicate base recipe material")
	for bad_item in ["ghost", "test:loot/shield", "test:material/wood"]:
		var bad_brec_item := _load(MAT, LOOT, REL, CONS, BREC_HEADER + bad_item + ",wood,1\nsyringe_b,wood,2\n")
		_reject(bad_brec_item, "base_recipes.csv:2 | consumable_id")
		_reject(bad_brec_item, "unknown consumable")
	var missing_brec := _load(MAT, LOOT, REL, CONS, BREC_HEADER + "syringe_a,wood,1\n")
	_reject(missing_brec, "consumables.csv:3 | id")
	_reject(missing_brec, "missing base recipe")

	for value in ["0", "-1", "", "1.5", "abc", "+2", "9223372036854775808"]:
		_reject(_load(MAT, LOOT, REL, CONS, BREC, EREC_HEADER + "syringe_a," + value + "\n"), "expedition_recipes.csv:2 | soul_cost")
	var dup_erec := _load(MAT, LOOT, REL, CONS, BREC, EREC + "test:consumable/syringe_a,5\n")
	_reject(dup_erec, "expedition_recipes.csv:3 | consumable_id")
	_reject(dup_erec, "duplicate expedition recipe")
	for bad_item in ["ghost", "test:material/wood"]:
		var bad_erec_item := _load(MAT, LOOT, REL, CONS, BREC, EREC_HEADER + bad_item + ",2\n")
		_reject(bad_erec_item, "expedition_recipes.csv:2 | consumable_id")
		_reject(bad_erec_item, "unknown consumable")
	_reject(_load(MAT, LOOT, REL, CONS, BREC, EREC_HEADER), "expedition_recipes.csv | no records")
	_check(_load(MAT, LOOT, REL).succeeded, "consumable valid retry after failures")
