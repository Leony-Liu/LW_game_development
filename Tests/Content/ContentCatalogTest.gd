## 无界面验证内容 ID、CSV 校验和目录查询。
## 只写入本次独有的测试目录，清理后以退出码报告结果。
extends SceneTree

const ID = preload("res://Scripts/Content/ContentID.gd")
const Loader = preload("res://Scripts/Content/ContentLoader.gd")
const MAT := "id,name_zh,icon,sort_order\nwood,木材,,1\niron,铁,,2\n"
const LOOT := "id,name_zh,weight_grams,icon\nshield,盾,100,\n"
const REL := "loot_id,material_id,quantity\nshield,wood,2\nshield,iron,1\n"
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
	_dir = ProjectSettings.globalize_path("res://.ai/tmp/content_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if not DirAccess.dir_exists_absolute(_dir) and DirAccess.make_dir_recursive_absolute(_dir) == OK:
		_test_csv()
		for file in ["materials.csv", "loot.csv", "loot_yields.csv"]:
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

# 在隔离目录内覆盖测试输入，不触碰正式表。
func _write(file: String, body: String) -> void:
	var stream := FileAccess.open(_dir.path_join(file), FileAccess.WRITE)
	if stream == null:
		_check(false, "write " + file)
		return
	stream.store_string(body)
	stream.close()

# 每次用同一组临时文件，失败时不得暴露部分定义。
func _load(materials: String, loot: String, relations: String) -> Loader.LoadResult:
	_write("materials.csv", materials)
	_write("loot.csv", loot)
	_write("loot_yields.csv", relations)
	return Loader.new().load_pack(_dir, "test")

# 同时验证错误位置和未发布状态。
func _reject(result: Loader.LoadResult, expected: String) -> void:
	_check(not result.succeeded and result.loot.is_empty() and result.materials.is_empty()
		and "\n".join(result.errors).contains(expected), expected)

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
