## 全局静态卡牌数据库入口（既有 Autoload，不新增其他数据库 Autoload）。
## 正式来源仅为 CSV：候选完整校验并注册本地化后才一次性同步发布，失败保留旧库且不回退 .tres。
extends Node


const LoaderScript = preload("res://Scripts/CardData/CardContentLoader.gd")

const DEFAULT_DATA_ROOT := "res://Data"

# 永久保持同一 Dictionary 对象身份：外部（如 PlayerLoadoutManager）持有的引用始终指向当前已发布字典。
var card_database: Dictionary = {}
# 本次加载是否成功；重载失败保留旧有效数据时此值为 false，调用方可区分「重载失败但旧库仍在」。
var initialization_succeeded: bool = false
# 最近一次加载失败的结构化错误列表（成功时清空），查询不会触发重载。
var last_errors: PackedStringArray = []

var _localization = null
var _current_root: String = DEFAULT_DATA_ROOT


# Autoload 初始化同步加载正式卡牌数据，先于 AllWeaponData 与 PlayerLoadoutSystem 完成。
func _ready() -> void:
	_load_all_cards()


# 按唯一数据来源规则执行一次加载：调试构建允许 --card-data-root 外部完整数据集覆盖，其余始终用随包数据。
func _load_all_cards() -> bool:
	var resolved := _resolve_data_root()
	if not String(resolved["error"]).is_empty():
		return _record_failure([String(resolved["error"])])
	return _load_from_root(String(resolved["root"]))


# 从指定数据根目录构建候选数据集；候选校验与翻译注册全部成功后才一次性发布到稳定 card_database。
# 失败时不修改现有 card_database 与已注册旧翻译，也不扫描任何旧 .tres。
func _load_from_root(root: String) -> bool:
	var candidate = LoaderScript.new().load_dataset(root)
	if not candidate.succeeded:
		return _record_failure(candidate.errors)

	var new_localization = candidate.localization
	var registered: Dictionary = new_localization.register_translations()
	if not bool(registered.get("ok", false)):
		new_localization.unregister_translations()
		return _record_failure([String(registered.get("error", "本地化翻译注册失败"))])

	# 提交阶段同步完成且无任何 await/信号发出，所有持有 card_database 引用的系统在块结束后看到同一份完整新库。
	var previous_localization = _localization
	card_database.clear()
	for card_id in candidate.cards.keys():
		card_database[int(card_id)] = candidate.cards[card_id]
	_localization = new_localization
	_current_root = root
	initialization_succeeded = true
	last_errors = PackedStringArray()
	if previous_localization != null:
		previous_localization.unregister_translations()

	print("[AllCardData] 卡牌数据库初始化完成，共加载 %d 张卡牌。" % card_database.size())
	return true


# 获取当前卡牌字典引用（只读使用；加载失败后不会重试或反复重载）。
func get_cards() -> Dictionary:
	return card_database


# 按资源对象去重，返回当前有效注册模板数组，不扫描目录也不触发重载。
func get_card_pool() -> Array[CardData]:
	var pool: Array[CardData] = []
	var seen: Dictionary = {}
	for entry in card_database.values():
		if not entry is CardData or not is_instance_valid(entry) or entry.id <= 0:
			continue
		if seen.has(entry):
			continue
		seen[entry] = true
		pool.append(entry)
	return pool


# 查询初始化是否成功。
func is_initialized() -> bool:
	return initialization_succeeded


# 查询当前已发布数据根目录（默认 res://Data 或调试外部覆盖目录）。
func get_data_root() -> String:
	return _current_root


# 查询最近一次加载失败的错误集合副本。
func get_last_errors() -> PackedStringArray:
	return last_errors.duplicate()


# 节点退出树时注销本组件拥有的本地化翻译，避免退出/释放后残留。
func _exit_tree() -> void:
	if _localization != null:
		_localization.unregister_translations()


# 解析唯一数据来源：默认 res://Data；仅调试构建接受 -- --card-data-root=<完整数据集目录>。
func _resolve_data_root() -> Dictionary:
	var args := OS.get_cmdline_user_args()
	var override_found := false
	var override_value := ""
	var i := 0
	while i < args.size():
		var arg := String(args[i])
		if arg.begins_with("--card-data-root="):
			override_found = true
			override_value = arg.substr("--card-data-root=".length())
		elif arg == "--card-data-root" and i + 1 < args.size():
			override_found = true
			override_value = String(args[i + 1])
			i += 1
		i += 1

	if not override_found:
		return {"root": DEFAULT_DATA_ROOT, "error": ""}
	if not OS.is_debug_build():
		push_warning("[AllCardData] 非调试构建忽略 --card-data-root 参数，始终使用随包正式卡牌数据。")
		return {"root": DEFAULT_DATA_ROOT, "error": ""}

	var external_root := override_value.strip_edges().replace("\\", "/")
	if external_root.is_empty():
		return {"root": external_root, "error": "外部卡牌数据目录参数为空（--card-data-root）。"}
	if not DirAccess.dir_exists_absolute(external_root):
		return {"root": external_root, "error": "外部卡牌数据目录不存在或不可访问：%s" % external_root}
	return {"root": external_root, "error": ""}


# 记录失败状态与结构化错误日志；绝不清空已有有效 card_database 或触碰旧翻译注册。
func _record_failure(messages: Array) -> bool:
	initialization_succeeded = false
	var formatted: Array[String] = []
	for item in messages:
		formatted.append(String(item))
	last_errors = PackedStringArray(formatted)
	for message in formatted:
		push_error("[AllCardData] 卡牌数据加载失败：%s" % message)
	push_error("[AllCardData] 本次加载未发布任何部分数据，当前可用卡牌数：%d。" % card_database.size())
	return false
