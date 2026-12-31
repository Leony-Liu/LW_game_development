## 验证 R01 卡牌 CSV 语法解析、七张原型迁移一致性、实例/存档兼容与事务发布。
## 只在隔离 user:// 测试目录与独占存档槽内写入测试数据，结束后清理自身全部产物。
extends SceneTree

const CsvReader = preload("res://Scripts/Content/CsvTableReader.gd")
const EffectFactory = preload("res://Scripts/CardData/CardEffectFactory.gd")
const LoaderScript = preload("res://Scripts/CardData/CardContentLoader.gd")
const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")
const AllCardDataScript = preload("res://Scripts/CardData/AllCardData.gd")
const Storage = preload("res://Scripts/SaveManager.gd")
const LoadoutManager = preload("res://PlayerLoadoutSystem/player_loadout_manager.gd")

const PROD_CARDS_PATH := "res://Data/Cards/cards.csv"
const PROD_EFFECTS_PATH := "res://Data/Cards/card_effects.csv"
const PROD_LOC_PATH := "res://Data/Localization/cards.csv"
const LEGACY_TRES := {
	1001: "res://Scripts/CardData/Cards/Heavyblow.tres",
	1002: "res://Scripts/CardData/Cards/Inspringsk.tres",
	1003: "res://Scripts/CardData/Cards/Lethalsk.tres",
	1004: "res://Scripts/CardData/Cards/Quickslash.tres",
	1005: "res://Scripts/CardData/Cards/Slash.tres",
	2001: "res://Scripts/CardData/Cards/S_Chargeup.tres",
	2002: "res://Scripts/CardData/Cards/S_Staggerstep.tres",
}

const CARD_HEADER := "id,key,editor_name_zh,category,tags,action_cost,damage,time_cost,priority"
const LEGACY_CARD_HEADER := "id,key,editor_name_zh,card_type,stamina_cost,mana_cost,damage,time_cost,priority"
const EFFECT_HEADER := "card_id,order,effect_type,operation,value"
const LOC_HEADER := "key,zh_CN,en"

var _checks := 0
var _failures := 0
var _root_dir := ""
var _case_counter := 0
var _guarded: Array[Dictionary] = []
var _last_dir := ""


func _initialize() -> void:
	_run.call_deferred()


# 单项检查失败不中断后续独立用例，最终以失败数决定退出码。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[CardContentTest] FAILED: " + label)


# 统一测试入口：确认 CLI 隔离环境、记录受保护文件快照、执行五组测试并清理临时目录。
func _run() -> void:
	var runtime_dir := ProjectSettings.globalize_path("res://.ai/runtime").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user_dir.begins_with(runtime_dir + "/"):
		push_error("[CardContentTest] 必须通过 tools/godot_cli.ps1 隔离环境运行。")
		quit(1)
		return

	_root_dir = "user://card_r01_content_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(_root_dir)
	for guard_path in [
		"user://saves/player_profile.json",
		"user://saves/player_profile.json.bak",
		"user://saves/player_cards.json",
		"user://debug/render_tuning.cfg",
		"user://debug/combat_ui_tuning.cfg",
		"user://combat_tuning.cfg",
	]:
		_guarded.append({"path": guard_path, "existed": FileAccess.file_exists(guard_path), "hash": _sha256(guard_path)})

	_test_csv_syntax()
	await _test_formal_migration()
	await _test_instances_and_saves()
	_test_errors_and_transactions()
	_test_csv_edits_and_config()

	_check(_remove_tree(_root_dir) and not DirAccess.dir_exists_absolute(_root_dir), "隔离临时测试目录已完整清理")
	for entry in _guarded:
		var path := String(entry["path"])
		var unchanged := (not FileAccess.file_exists(path)) if not bool(entry["existed"]) else (_sha256(path) == String(entry["hash"]))
		_check(unchanged, "受保护默认存档/预设未被修改或创建：" + path)

	print("CARD_CONTENT_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


# A. 基础 CSV：编码、BOM、CRLF/LF、引号/逗号/转义/多行、空行规则、表头、数值与溢出错误。
func _test_csv_syntax() -> void:
	var base_text := "id,text\n1,\"hello, world\"\n2,\"say \"\"hi\"\"\"\n3,\"line1\nline2\"\n\n4,中文值\n"
	var r1 := CsvReader.parse_text(base_text, "mem_utf8")
	_check(r1.succeeded and r1.rows.size() == 4 and r1.headers == PackedStringArray(["id", "text"]), "UTF-8/LF/空行策略/逗号/转义引号解析")
	_check(r1.succeeded and String(r1.rows[1].values[1]) == "say \"hi\"", "引号内双引号转义为单个双引号")
	_check(r1.succeeded and String(r1.rows[2].values[1]) == "line1\nline2" and r1.rows[2].line == 4 and r1.rows[2].end_line == 5 and r1.rows[3].line == 7, "引号内换行保留且后续记录行号按物理行精确保留")

	var crlf_bom := PackedByteArray([239, 187, 191]) + ("id,text\r\n10,\"甲，乙\"\r\n11,\"第一行\r\n第二行\"\r\n").to_utf8_buffer()
	var r2 := CsvReader.parse_bytes(crlf_bom, "mem_bom_crlf")
	_check(r2.succeeded and r2.headers[0] == "id" and r2.rows.size() == 2 and r2.rows[1].line == 3 and String(r2.rows[1].values[1]) == "第一行\n第二行", "UTF-8 BOM + CRLF 及引号内 CRLF 正确解析")

	_check(not CsvReader.parse_text("").succeeded, "空文件被拒绝")
	_check(not CsvReader.parse_text("id,id\n1,2\n").succeeded, "重复表头被拒绝")
	_check(not CsvReader.parse_text("id,\n1,x\n").succeeded, "空表头列名被拒绝")
	_check(not CsvReader.parse_text("id,text\n1,\"未闭合\n2,后续\n").succeeded, "未闭合引号报语法错误")
	_check(not CsvReader.parse_text("id,text\n1,a\"b\n").succeeded, "未加引号字段含双引号报语法错误")
	_check(not CsvReader.parse_text("id,text\n1,\"abc\"x\n").succeeded, "闭合引号后非法字符报语法错误")
	_check(not CsvReader.parse_text("id,text\n1\n").succeeded, "数据行列数少于表头被拒绝")
	_check(not CsvReader.parse_text("id,text\n1,a,\n").succeeded, "数据行尾逗号多出一列被拒绝")
	_check(not CsvReader.parse_text("id,text\n   \n").succeeded, "仅含空白的非空行不当作空行静默跳过")
	_check(CsvReader.parse_text("id,text\n1,a\n\n2,b\n").rows.size() == 2, "连续空行与末尾换行不产生幽灵记录")

	# 错误定位在跨行引号字段之后仍指向真实物理行。
	var dir := _next_case_dir("multiline_line")
	var multi_row := _csv_row(["9001", "alpha_strike", "备注第一行\n备注第二行", "ATTACK", "武器攻击", "1", "10", "10", "1"])
	var second_row := _csv_row(["9002", "beta_slash", "测试乙", "ATTACK", "", "1", "10", "10", "1"])
	var bad_third := _csv_row(["9003", "bad_time", "错误耗时", "ATTACK", "", "1", "10", "bad", "1"])
	var cards_ml := CARD_HEADER + "\n" + multi_row + "\n" + second_row + "\n" + bad_third + "\n"
	_write_dataset(dir, cards_ml, EFFECT_HEADER + "\n", _fixture_loc())
	var ml_result := LoaderScript.new().load_dataset(dir)
	_check(not ml_result.succeeded and ml_result.cards.is_empty(), "跨行备注文件中非法数值拒绝整批")
	var found_line_5 := false
	for message in ml_result.errors:
		if message.contains("第 5 行") and message.contains("time_cost") and message.contains(".csv"):
			found_line_5 = true
	_check(found_line_5, "跨行引号后的错误行号定位到实际物理第 5 行且包含文件/字段")

	# 写盘 BOM + CRLF 的完整数据集验证 loader 直接读取原始 CSV。
	var dir_bom := _next_case_dir("bom_full")
	_write_bytes(dir_bom.path_join("Cards/cards.csv"), PackedByteArray([239, 187, 191]) + (CARD_HEADER + "\r\n" + _csv_row(["9001", "alpha_strike", "测试甲", "ATTACK", "武器攻击", "1", "10", "10", "1"]) + "\r\n").to_utf8_buffer())
	_write_file(dir_bom.path_join("Cards/card_effects.csv"), EFFECT_HEADER + "\n")
	_write_file(dir_bom.path_join("Localization/cards.csv"), _fixture_loc_single())
	var bom_loaded := LoaderScript.new().load_dataset(dir_bom)
	_check(bom_loaded.succeeded and bom_loaded.cards.size() == 1 and bom_loaded.cards.has(9001), "完整数据集支持带 BOM/CRLF 的 cards.csv 与无效果行 card_effects.csv")

	# 基础字段约束错误。
	_expect_bad_cards(_one_card("0", "k_zero"), "卡牌 ID 0 非正整数被拒绝", "id")
	_expect_bad_cards(_one_card("-5", "k_neg"), "卡牌 ID 负数被拒绝", "id")
	_expect_bad_cards(_one_card("abc", "k_txt"), "卡牌 ID 非数字文本被拒绝", "id")
	_expect_bad_cards(_one_card("1.5", "k_dec"), "卡牌 ID 小数被拒绝", "id")
	_expect_bad_cards(_one_card("9223372036854775808", "k_over"), "卡牌 ID int64 溢出被拒绝", "id")
	_expect_bad_cards(_one_card("2147483648", "k_i32"), "卡牌 ID int32 溢出被拒绝", "id")
	_expect_bad_cards(CARD_HEADER + "\n" + _csv_row(["9001", "alpha_strike", "甲", "ATTACK", "", "1", "10", "10", "1"]) + "\n" + _csv_row(["9001", "other_key", "重复", "UTILITY", "", "1", "10", "10", "1"]) + "\n", "重复卡牌 ID 被拒绝", "重复卡牌 ID")
	_expect_bad_cards(_fixture_cards() + _csv_row(["9003", "alpha_strike", "重复键", "DEFENSE", "", "1", "10", "10", "1"]) + "\n", "重复 content_key 被拒绝", "重复内容 key")
	_expect_bad_cards(_one_card("9003", "BadKey"), "content_key 非 snake_case 被拒绝", "key")

	# 新主分类、旧分类拒绝、新旧表头拒绝与冲突检查。
	_expect_bad_cards(CARD_HEADER + "\n" + _csv_row(["9003", "bad_type", "坏类", "Mystery", "", "1", "10", "10", "1"]) + "\n", "未知 category 被拒绝", "category")
	_expect_bad_cards(_custom_row({"category": "Skill"}), "旧分类名 Skill 不作为新主分类接受", "category")
	_expect_bad_cards(_custom_row({"category": "Power"}), "旧分类名 Power 不作为新主分类接受", "category")
	_expect_bad_cards(_custom_row({"category": "card_type"}), "旧字段名不作为分类值接受", "category")
	_expect_bad_cards(LEGACY_CARD_HEADER + "\n" + _csv_row(["9001", "alpha_strike", "旧表", "Attack", "1", "0", "10", "10", "1"]) + "\n", "旧双资源表头明确拒绝并提示升级", "升级")
	_expect_bad_cards(CARD_HEADER + ",stamina_cost\n9001,a,测,ATTACK,,1,10,10,1,0\n", "新旧字段混用冲突拒绝", "新旧字段冲突")
	_expect_bad_cards(CARD_HEADER + ",card_type\n9001,a,测,ATTACK,,1,10,10,1,Attack\n", "额外旧 card_type 列拒绝", "card_type")

	# action_cost 严格非负整数，0 合法。
	_expect_bad_cards(_custom_row({"action_cost": "-1"}), "负 AP 费用 -1 被拒绝", "action_cost")
	_expect_bad_cards(_custom_row({"action_cost": "abc"}), "非法 AP 费用文本被拒绝", "action_cost")
	_expect_bad_cards(_custom_row({"action_cost": "1.5"}), "小数 AP 费用被拒绝", "action_cost")
	_expect_bad_cards(_custom_row({"action_cost": ""}), "空 AP 费用被拒绝（不静默按 0）", "action_cost")
	_expect_bad_cards(_custom_row({"action_cost": "2147483648"}), "AP 费用溢出被拒绝", "action_cost")
	_expect_bad_cards(_custom_row({"action_cost": " 1"}), "AP 费用含首尾空白被拒绝", "action_cost")

	# 标签正反例：中文、英文、混合、空标签、外围空白、重复、未知、空片段。
	_expect_bad_cards(_custom_row({"tags": "未知标签xyz"}), "未知标签被拒绝", "tags")
	_expect_bad_cards(_custom_row({"tags": "武器攻击|WEAPON_ATTACK"}), "归一化后重复标签被拒绝", "重复")
	_expect_bad_cards(_custom_row({"tags": "快速|fast"}), "中英文归一后重复标签被拒绝", "重复")
	_expect_bad_cards(_custom_row({"tags": "武器攻击||快速"}), "标签含中间空片段被拒绝", "tags")
	_expect_bad_cards(_custom_row({"tags": "|快速"}), "标签含开头空片段被拒绝", "tags")
	_expect_bad_cards(_custom_row({"tags": "快速|"}), "标签含结尾空片段被拒绝", "tags")

	_expect_bad_cards(_custom_row({"damage": "nan"}), "非法伤害 NaN 文本被拒绝", "damage")
	_expect_bad_cards(_custom_row({"damage": "99999999999999999999999"}), "伤害整数溢出被拒绝", "damage")
	_expect_bad_cards(_custom_row({"time_cost": "0"}), "time_cost=0 违反原型正耗时约束被拒绝", "time_cost")
	_expect_bad_cards(_custom_row({"time_cost": "-3"}), "负数 time_cost 被拒绝", "time_cost")
	_expect_bad_cards(_custom_row({"priority": "-1"}), "负 priority 被拒绝", "priority")
	_expect_bad_cards(_custom_row({"time_cost": "1e2"}), "科学计数耗时字符串被拒绝", "time_cost")
	_expect_bad_cards(_custom_row({"id": " 9001"}), "数字首尾空白被拒绝", "id")
	_expect_bad_cards(CARD_HEADER + "\n", "cards.csv 只有表头且没有卡牌数据被拒绝", "只有表头")
	_expect_bad_cards(CARD_HEADER + "\n9001,only_seven,缺列,ATTACK,武器,1,10\n", "字段列数不符的行被拒绝", "columns")

	var missing_col_cards := "id,key,category\n9001,a,ATTACK\n"
	_expect_bad_cards(missing_col_cards, "缺失必需字段 action_cost 等被拒绝", "缺失必需列")
	_expect_bad_cards(CARD_HEADER + ",foo_unknown\n9001,a,测,ATTACK,,1,10,10,1,x\n", "未知表头列被拒绝", "foo_unknown")
	_expect_bad_cards(CARD_HEADER + ",ap_cost\n9001,a,测,ATTACK,,1,10,10,1,x\n", "未列入预留名单的自造扩展列不被静默接受", "ap_cost")
	var pos_reserved_dir := _next_case_dir("reserved_ok")
	_write_dataset(pos_reserved_dir, CARD_HEADER + ",damage_multiplier,enabled\n9001,alpha_strike,测,防御,,1,10,10,1,9.9,true\n", EFFECT_HEADER + "\n", _fixture_loc_single())
	var pos_res := LoaderScript.new().load_dataset(pos_reserved_dir)
	_check(pos_res.succeeded and (pos_res.cards[9001] as CardData).category == CardData.CardType.DEFENSE, "后续批次预留扩展列允许表头存在且不提前改变新分类")


func _one_card(id_text: String, key_text: String) -> String:
	return CARD_HEADER + "\n" + _csv_row([id_text, key_text, "备注", "ATTACK", "", "1", "10", "10", "1"]) + "\n"


func _custom_row(overrides: Dictionary) -> String:
	var values := {
		"id": "9001", "key": "alpha_strike", "editor_name_zh": "测试甲", "category": "ATTACK",
		"tags": "武器攻击", "action_cost": "1", "damage": "10", "time_cost": "10", "priority": "1",
	}
	for k in overrides.keys():
		values[k] = str(overrides[k])
	return CARD_HEADER + "\n" + _csv_row([
		values["id"], values["key"], values["editor_name_zh"], values["category"],
		values["tags"], values["action_cost"], values["damage"], values["time_cost"], values["priority"],
	]) + "\n"


func _expect_bad_cards(cards_text: String, label: String, expect_sub: String) -> void:
	var dir := _next_case_dir("bad_card")
	_write_dataset(dir, cards_text, EFFECT_HEADER + "\n", _fixture_loc())
	var res := LoaderScript.new().load_dataset(dir)
	var matched := expect_sub.is_empty()
	for e in res.errors:
		if e.contains(expect_sub):
			matched = true
	_check(not res.succeeded and res.cards.is_empty() and res.localization == null and matched, label + ("（错误含关键词 " + expect_sub + "）" if not expect_sub.is_empty() else ""))
	_last_dir = dir


# B. 正式迁移一致性：显式读取 7 个旧 .tres 逐字段与效果对照，比较替换后的实际文字。
func _test_formal_migration() -> void:
	var acd = root.get_node("AllCardData")
	_check(acd.initialization_succeeded and acd.get_data_root() == "res://Data", "生产 AllCardData 初始化成功且使用 res://Data")
	var cards: Dictionary = acd.get_cards()
	_check(cards.size() == 7, "生产数据库恰有 7 张 CSV 卡牌")
	_check(acd.get_card_pool().size() == 7, "get_card_pool 返回 7 个有效模板")

	var candidate := LoaderScript.new().load_dataset("res://Data")
	_check(candidate.succeeded and candidate.cards.size() == 7 and candidate.localization != null, "CardContentLoader 独立候选加载 res://Data 成功")
	for id_value in candidate.cards.keys():
		var built: CardData = candidate.cards[id_value]
		_check(built.resource_path.is_empty() and cards[id_value].resource_path.is_empty(), "ID %d 为内存构建 Resource，resource_path 为空（非 .tres 扫描）" % int(id_value))
		_check(_card_fields_equal(built, cards[int(id_value)]), "独立候选与 Autoload 发布卡牌字段一致 ID %d" % int(id_value))

	var keys_seen := {}
	var expected_tags := {
		1001: [&"WEAPON_ATTACK", &"HEAVY"] as Array[StringName],
		1002: [&"WEAPON_ATTACK"] as Array[StringName],
		1003: [&"WEAPON_ATTACK", &"DAMAGE_BOOST", &"NEXT_ATTACK"] as Array[StringName],
		1004: [&"WEAPON_ATTACK", &"FAST"] as Array[StringName],
		1005: [&"WEAPON_ATTACK"] as Array[StringName],
		2001: [&"DAMAGE_BOOST", &"NEXT_ATTACK"] as Array[StringName],
		2002: [&"DAMAGE_BOOST", &"NEXT_ATTACK"] as Array[StringName],
	}
	for id_value in LEGACY_TRES.keys():
		var legacy := ResourceLoader.load(String(LEGACY_TRES[int(id_value)])) as CardData
		_check(legacy != null and not legacy.resource_path.is_empty(), "显式读取旧对照资源成功 %s" % String(LEGACY_TRES[int(id_value)]))
		if legacy == null or not cards.has(int(id_value)):
			_check(false, "缺少卡牌模板 ID %d" % int(id_value))
			continue
		var cur: CardData = cards[int(id_value)]
		# 显式语义映射：不直接强转旧枚举整数（旧 Skill=1 不得变成新 DEFENSE=1）。
		var expected_cat := CardData.legacy_category_from_old_type(legacy.card_type)
		var expected_cost := CardData.legacy_cost_from_old_fields(legacy.card_type, legacy.stamina_cost, legacy.mana_cost)
		_check(cur.id == legacy.id and cur.category == expected_cat and cur.action_cost == expected_cost
			and cur.damage == legacy.damage and cur.time_cost == legacy.time_cost and cur.priority == legacy.priority,
			"迁移字段语义一致 id=%d（category=%d 由旧 type=%d 映射、AP=%d、damage/time/priority 不变）" % [int(id_value), cur.category, legacy.card_type, cur.action_cost])
		_check(cur.tags == expected_tags[int(id_value)], "迁移标签集合符合批准配置 id=%d（实际 %s）" % [int(id_value), str(cur.tags)])
		_check(cur.name == legacy.name, "中文兼容名称一致 id=%d（%s）" % [int(id_value), legacy.name])
		_check(TextFormatter.get_card_name(cur) == legacy.name, "展示名称与旧资源一致 id=%d" % int(id_value))
		_check(TextFormatter.get_card_description(cur) == legacy.description, "动态描述代入参数后与旧资源原文一致 id=%d（实际：%s）" % [int(id_value), TextFormatter.get_card_description(cur)])
		_check(cur.effects.size() == legacy.effects.size(), "效果数量一致 id=%d（%d）" % [int(id_value), legacy.effects.size()])
		for i in mini(cur.effects.size(), legacy.effects.size()):
			var eff: CardEffect = cur.effects[i]
			var legacy_eff: CardEffect = legacy.effects[i]
			_check(eff != null and legacy_eff != null and eff.get_script() == legacy_eff.get_script(), "效果类型脚本一致 id=%d index=%d" % [int(id_value), i])
			if eff is E_NextAttackDamage and legacy_eff is E_NextAttackDamage:
				_check(eff.operation == legacy_eff.operation and is_equal_approx(eff.amount, legacy_eff.amount), "效果 operation 与 amount 一致 id=%d index=%d（op=%d amount=%s）" % [int(id_value), i, eff.operation, str(eff.amount)])
		_check(cur.content_key.length() > 0 and not keys_seen.has(cur.content_key), "content_key 非空且不重复 id=%d key=%s" % [int(id_value), cur.content_key])
		keys_seen[cur.content_key] = true
		_check(cur.name_key == "card.%s.name" % cur.content_key and cur.description_key == "card.%s.description" % cur.content_key, "翻译键统一从 content_key 推导 id=%d" % int(id_value))

	_check((cards[2001] as CardData).category == CardData.CardType.UTILITY and (cards[2002] as CardData).category == CardData.CardType.UTILITY
		and CardData.legacy_category_from_old_type(1) == CardData.CardType.UTILITY, "旧 Skill=1 显式映射为 UTILITY，绝不强转为新 DEFENSE=1")
	_check(cards[2001].priority == 0 and cards[2001].action_cost == 1 and cards[2002].priority == 0 and cards[2002].damage == 0 and cards[2002].action_cost == 2, "S_Chargeup/S_Staggerstep 默认字段与法力费用迁移为 AP（priority=0、damage=0、AP=1/2）")
	var fx_1003: CardEffect = cards[1003].effects[0]
	var fx_2001: CardEffect = cards[2001].effects[0]
	var fx_2002: CardEffect = cards[2002].effects[0]
	_check(fx_1003 is E_NextAttackDamage and fx_1003.operation == CardBuff.ModifierType.ADD and fx_1003.amount == 15.0, "1003 致命斩击下一次攻击固定 +15")
	_check(fx_2001 is E_NextAttackDamage and fx_2001.operation == CardBuff.ModifierType.ADD and fx_2001.amount == 25.0, "2001 蓄力下一次攻击固定 +25")
	_check(fx_2002 is E_NextAttackDamage and fx_2002.operation == CardBuff.ModifierType.MULTIPLY and is_equal_approx(fx_2002.amount, 1.5), "2002 崩势步下一次攻击倍率 1.5（1.5 倍含义不变）")
	_check((cards[1002] as CardData).effects.is_empty(), "1002 迅跃斩保持原效果数组为空（文案 10% 历史差异保留，不擅自补效果）")
	_check(keys_seen.size() == 7, "七张过渡卡牌全部映射完成")

	# 分类中英文输入、标签中英文/多标签/空标签/外围空白与标签集合隔离。
	_check(CardData.normalize_category("攻击") == CardData.CardType.ATTACK and CardData.normalize_category("attack") == CardData.CardType.ATTACK
		and CardData.normalize_category(" 防御 ") == CardData.CardType.DEFENSE and CardData.normalize_category("DEFENSE") == CardData.CardType.DEFENSE
		and CardData.normalize_category("功能") == CardData.CardType.UTILITY and CardData.normalize_category("Utility") == CardData.CardType.UTILITY, "主分类中英文大小写输入归一正确")

	var tag_cases := [
		["", true, []],
		["   ", true, []],
		["武器攻击|重型", true, [&"WEAPON_ATTACK", &"HEAVY"]],
		["weapon_attack|FAST", true, [&"WEAPON_ATTACK", &"FAST"]],
		["武器攻击 | 快速", true, [&"WEAPON_ATTACK", &"FAST"]],
		["格挡|闪避|反击|减费|减时|抽牌|弃牌|姿态|多段|增伤|下一击", true, [&"BLOCK", &"DODGE", &"COUNTER", &"COST_REDUCTION", &"TIME_REDUCTION", &"DRAW", &"DISCARD", &"STANCE", &"MULTI_HIT", &"DAMAGE_BOOST", &"NEXT_ATTACK"]],
		["快速||格挡", false, []],
		["bogus_tag", false, []],
		["格挡|BLOCK", false, []],
	]
	var tag_case_ok := true
	for tc in tag_cases:
		var pr := CardData.parse_tags_csv(String(tc[0]))
		if bool(pr.ok) != bool(tc[1]):
			tag_case_ok = false
		if bool(pr.ok):
			var got: Array = pr.tags
			var exp_arr: Array = tc[2]
			if got.size() != exp_arr.size():
				tag_case_ok = false
			else:
				for j in got.size():
					if StringName(got[j]) != StringName(exp_arr[j]):
						tag_case_ok = false
	_check(tag_case_ok, "标签中英文归一、多标签、空标签、外围空白及重复/未知/空片段规则全部符合预期")

	# has_tag 与模板间、模板与 RuntimeCard 间标签数组隔离（只用隔离夹具对象，不碰正式模板）。
	var tag_dir := _next_case_dir("tag_isolation")
	_write_dataset(tag_dir, CARD_HEADER + "\n" + _csv_row(["9001", "alpha_strike", "甲", "ATTACK", "武器攻击|重型", "1", "10", "10", "1"]) + "\n" + _csv_row(["9002", "beta_blade", "乙", "UTILITY", "", "0", "0", "5", "0"]) + "\n", EFFECT_HEADER + "\n", _loc_with_alpha("测试甲", "Alpha", "造成{damage}点伤害", ""))
	var tag_ds := LoaderScript.new().load_dataset(tag_dir)
	_check(tag_ds.succeeded, "标签隔离夹具加载成功")
	if tag_ds.succeeded:
		var t1: CardData = tag_ds.cards[9001]
		var t2: CardData = tag_ds.cards[9002]
		t1.tags.append(&"FAST")
		_check(t2.tags.is_empty() and t1.has_tag(&"HEAVY") and t1.has_tag(&"重型") and t1.has_tag(&"FAST") and not t2.has_tag(&"FAST"), "不同模板 tags 数组实例互不影响，has_tag 内部 StringName 比对")
		var rc_iso := RuntimeCard.new(9001, t1)
		(rc_iso.card_data["tags"] as Array).append(&"BLOCK")
		_check(t1.tags.size() == 3 and not t1.has_tag(&"BLOCK") and rc_iso.has_tag(&"BLOCK") and not rc_iso.card_data.has("stamina_cost") and not rc_iso.card_data.has("mana_cost") and not rc_iso.card_data.has("card_type"), "RuntimeCard 深拷贝 tags 且不携带旧费用/分类字段")


func _card_fields_equal(a: CardData, b: CardData) -> bool:
	return a.id == b.id and a.category == b.category and a.action_cost == b.action_cost and a.tags == b.tags and a.damage == b.damage and a.time_cost == b.time_cost and a.priority == b.priority


# C. Resource 共享身份、实例隔离、create_starting、clone 及存档 schema v3 兼容往返。
func _test_instances_and_saves() -> void:
	var acd = root.get_node("AllCardData")
	var cards: Dictionary = acd.get_cards()
	var awd = root.get_node("AllWeaponData")
	_check(awd.initialization_succeeded, "AllWeaponData 在 CSV 卡牌之后初始化成功")
	var wt: WeaponData = awd.get_weapon(3001)
	_check(wt != null and wt.starting_combat_deck_card_ids.size() == 20 and wt.starting_reserve_deck_card_ids.size() == 10, "testweapon 模板保持 20 实战 + 10 备用引用")

	var weapon := WeaponInstance.create_starting(wt, cards)
	_check(weapon != null and weapon.combat_deck.get_cards().size() == 20 and weapon.reserve_deck.get_cards().size() == 10, "WeaponInstance.create_starting 生成 20+10 实例")
	var uids := {}
	var unique_uid_count := 0
	var all_templates_shared := true
	for container in [weapon.combat_deck, weapon.reserve_deck]:
		for card in container.get_cards():
			if not uids.has(card.unique_id):
				uids[card.unique_id] = true
				unique_uid_count += 1
			if card.card_data != cards[card.card_id]:
				all_templates_shared = false
	_check(unique_uid_count == 30, "重复模板 ID 引用创建 30 个独立 CardInstance UID")
	_check(all_templates_shared, "所有 CardInstance 共享 CSV CardData 静态模板引用")

	var first_card: CardInstance = weapon.combat_deck.get_cards()[0]
	var second_card: CardInstance = weapon.combat_deck.get_cards()[1]
	first_card.modifiers.append({"k": "v", "nested": [1, 2]})
	_check(second_card.modifiers.is_empty() and first_card.modifiers != second_card.modifiers, "不同卡牌实例 modifiers 相互隔离")
	var cloned := first_card.clone()
	_check(cloned != null and cloned.unique_id == first_card.unique_id and cloned.card_data == first_card.card_data and cloned.modifiers == first_card.modifiers, "CardInstance.clone 保留身份/模板并复制值")
	cloned.modifiers.append("extra")
	_check(first_card.modifiers.size() == 1, "clone 后修改器嵌套数组独立不共享")
	first_card.modifiers.clear()

	# 战斗转换：RuntimeCard 伤害与行动生成一致，且临时 Buff 不被展示消耗。
	var rc := RuntimeCard.new(1001, cards[1001], first_card.unique_id)
	var base_dmg := rc.get_damage()
	rc.add_buff(CardBuff.new("test_card_dmg", "damage", CardBuff.ModifierType.ADD, 5.0, -1, -1))
	var boosted_dmg := rc.get_damage()
	var act := rc.create_action("player", "enemy", 0)
	var hp_impact := 0.0
	for impact in act.attribute_impacts:
		if impact.attribute_name == "hp":
			hp_impact += impact.value
	_check(base_dmg == 70 and boosted_dmg == 75 and hp_impact == -75.0, "RuntimeCard.get_damage 与 create_action 实际伤害一致（含本地 damage Buff）")
	var before_buffs := rc.active_buffs.size()
	var fmt_rt := TextFormatter.format_runtime_card(rc)
	_check(rc.active_buffs.size() == before_buffs and str(fmt_rt["description"]).contains("75"), "动态描述读取 RuntimeCard 有效伤害且不消耗 Buff（%s）" % fmt_rt["description"])
	var rt_restored := RuntimeCard.from_dictionary(rc.to_dictionary())
	_check(rt_restored != null and rt_restored.card_id == 1001 and rt_restored.source_instance_uid == first_card.unique_id and (rt_restored.card_data["effects"] as Array).size() == (rc.card_data["effects"] as Array).size(), "RuntimeCard to_dictionary/from_dictionary 内存往返保留 ID/UID/effects 数组")

	# 旧 .tres 模板构建的持久武器字典可由 CSV 数据库恢复，模板 ID 与实例 UID 不变。
	var legacy_cards := {}
	for id_value in LEGACY_TRES.keys():
		legacy_cards[int(id_value)] = ResourceLoader.load(String(LEGACY_TRES[int(id_value)]))
	var old_weapon := WeaponInstance.create_starting(wt, legacy_cards)
	var old_weapon_dict := old_weapon.to_dictionary()
	var restored_from_csv := WeaponInstance.from_dictionary(old_weapon_dict, cards, {3001: wt})
	_check(restored_from_csv != null and restored_from_csv.to_dictionary() == old_weapon_dict and restored_from_csv.combat_deck.get_cards()[0].card_data == cards[1001], "旧资源创建的武器实例按模板 ID 恢复并关联 CSV CardData")

	# 完整 PlayerLoadout 隔离槽存档往返。
	var catalog = root.get_node("ContentCatalog")
	var loot_defs := {}
	for id in catalog.get_loot_ids():
		loot_defs[id] = catalog.get_loot(id)
	var mat_defs := {}
	for id in catalog.get_material_ids():
		mat_defs[id] = catalog.get_material(id)
	var cons_defs := {}
	for id in catalog.get_consumable_ids():
		cons_defs[id] = catalog.get_consumable(id)
	var recipes := {}
	for id in catalog.get_base_recipe_ids():
		recipes[id] = catalog.get_base_recipe(id)
	var config: NewGameConfig = root.get_node("GameManager").get("new_game_config") as NewGameConfig
	if config == null:
		config = load("res://Scripts/NewGame.tres") as NewGameConfig
	_check(config != null, "读取 NewGameConfig 成功")

	var slot := "r01_card_save_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var slot_path := Storage.SAVE_DIR + slot + ".json"
	var original_locale := TranslationServer.get_locale()
	var st := Storage.new()
	root.add_child(st)
	var mgr: RefCounted = LoadoutManager.new(st, cards, {3001: wt}, loot_defs, mat_defs, config.initial_warehouse_limit_grams, cons_defs, recipes)
	mgr.set("_slot_id", slot)
	var opened := mgr.call("open_profile", config) as bool
	_check(opened and mgr.get("_module").get_schema_version(&"PROFILE") == 3, "隔离槽新档创建成功且 player_profile schema v3")
	var snap_before: Dictionary = mgr.call("get_weapon_snapshot").to_dictionary()

	var text := FileAccess.get_file_as_string(slot_path)
	_check(not text.is_empty() and text.find("<Resource#") == -1 and text.find("content_key") == -1 and text.find("name_key") == -1, "存档 JSON 不含 Resource 对象字符串或翻译键字段")
	var parsed: Variant = JSON.parse_string(text)
	_check(parsed is Dictionary and int(parsed.get("format_version", 0)) == 1 and int(parsed.get("modules_data", {}).get("player_profile", {}).get("schema_version", 0)) == 3, "外层 format_version=1 与模块 schema_version=3 保持")
	if parsed is Dictionary:
		var pdata: Dictionary = parsed.get("modules_data", {}).get("player_profile", {})
		var expected_keys := ["backpack_consumables", "carried_limit_grams", "current_weapon_uid", "expedition_was_active", "materials", "owned_weapons", "prototype_gold", "quick_slots", "soul", "storage_limit_grams", "warehouse_consumables", "warehouse_limit_grams", "warehouse_loot", "schema_version"]
		expected_keys.sort()
		var actual_keys := pdata.keys()
		var actual_names: Array[String] = []
		for k in actual_keys:
			actual_names.append(String(k))
		actual_names.sort()
		_check(actual_names == expected_keys, "player_profile 存档 JSON 键集合与 R02 前完全一致（无新增 AP/分类字段）")

	TranslationServer.set_locale("en")
	st.unload_current_save()
	st.queue_free()
	await process_frame

	var st2 := Storage.new()
	root.add_child(st2)
	var mgr2: RefCounted = LoadoutManager.new(st2, cards, {3001: wt}, loot_defs, mat_defs, config.initial_warehouse_limit_grams, cons_defs, recipes)
	mgr2.set("_slot_id", slot)
	TranslationServer.set_locale("fr")
	var reopened := mgr2.call("open_profile", config) as bool
	var loaded_weapon: WeaponInstance = mgr2.call("get_weapon_snapshot")
	_check(reopened and loaded_weapon != null and loaded_weapon.to_dictionary() == snap_before, "切换语言后重读隔离存档：武器/卡牌 UID、模板 ID、顺序与 modifiers 完全一致")
	var loaded_shared_ok := true
	if loaded_weapon != null:
		for container in [loaded_weapon.combat_deck, loaded_weapon.reserve_deck]:
			for c in container.get_cards():
				if c.card_data != cards[c.card_id]:
					loaded_shared_ok = false
	_check(loaded_shared_ok, "读档恢复的每张卡牌均按 ID 关联到当前 CSV CardData")
	TranslationServer.set_locale(original_locale)
	st2.unload_current_save()
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(slot_path + suffix):
			DirAccess.remove_absolute(slot_path + suffix)
	_check(not FileAccess.file_exists(slot_path) and not FileAccess.file_exists(slot_path + ".bak"), "隔离存档测试槽文件已清理")
	st2.queue_free()
	await process_frame

	var pls_mgr = root.get_node("PlayerLoadoutSystem").get("_manager")
	_check(pls_mgr != null and is_same(pls_mgr.get("_cards"), acd.get_cards()), "PlayerLoadoutManager._cards 与 AllCardData.card_database 为同一字典引用")


# D. 全部规定错误类别拒绝整批；AllCardData 候选事务发布、旧库保留、无 .tres 回退、无重复翻译注册。
func _test_errors_and_transactions() -> void:
	var prod_cards_before: Dictionary = root.get_node("AllCardData").get_cards()
	var prod_first_before: CardData = prod_cards_before[1001]
	var base_cards := _fixture_cards()
	var base_eff := _fixture_effects()
	var base_loc := _fixture_loc()

	_expect_bad_full("缺基础表", "", base_eff, base_loc, false, true, true, "cards.csv")
	_expect_bad_full("缺效果表", base_cards, "", base_loc, true, false, true, "card_effects.csv")
	_expect_bad_full("缺语言表", base_cards, base_eff, "", true, true, false, "cards.csv")
	_expect_bad_full("基础表 0 字节空文件", "", base_eff, base_loc, true, true, true, "文件为空")
	_expect_bad_full("效果表 0 字节空文件", base_cards, "", base_loc, true, true, true, "文件为空")
	_expect_bad_full("语言表 0 字节空文件", base_cards, base_eff, "", true, true, true, "文件为空")
	_expect_bad_full("语言表只有表头", base_cards, base_eff, LOC_HEADER + "\n", true, true, true, "缺少必要翻译行")

	_expect_bad_full("孤立效果 card_id", base_cards, base_eff + _csv_row(["9999", "1", "next_attack_damage", "ADD", "10"]) + "\n", base_loc, true, true, true, "孤立效果")
	_expect_bad_full("重复效果 order", base_cards, base_eff + _csv_row(["9001", "2", "next_attack_damage", "ADD", "5"]) + "\n" + _csv_row(["9001", "2", "next_attack_damage", "MULTIPLY", "1.2"]) + "\n", base_loc, true, true, true, "order 重复")
	_expect_bad_full("非法 order 负数", base_cards, base_eff + _csv_row(["9001", "-1", "next_attack_damage", "ADD", "5"]) + "\n", base_loc, true, true, true, "order")
	_expect_bad_full("未知效果类型", base_cards, base_eff + _csv_row(["9001", "2", "evil_script", "ADD", "5"]) + "\n", base_loc, true, true, true, "未知或不允许的效果类型")
	_expect_bad_full("脚本路径注入效果类型", base_cards, base_eff + _csv_row(["9001", "2", "res://Scripts/CardData/CardEffect/E_NextAttackDamage.gd", "ADD", "5"]) + "\n", base_loc, true, true, true, "未知或不允许的效果类型")
	_expect_bad_full("非白名单既有脚本 E_cost 不启用", base_cards, base_eff + _csv_row(["9001", "2", "E_cost", "ADD", "5"]) + "\n", base_loc, true, true, true, "未知或不允许的效果类型")
	_expect_bad_full("ADD 数值为 0", base_cards, base_eff + _csv_row(["9001", "2", "next_attack_damage", "ADD", "0"]) + "\n", base_loc, true, true, true, "必须大于 0")
	_expect_bad_full("ADD 数值为负", base_cards, base_eff + _csv_row(["9001", "3", "next_attack_damage", "ADD", "-5"]) + "\n", base_loc, true, true, true, "必须大于 0")
	_expect_bad_full("MULTIPLY 数值为 1.0", base_cards, base_eff + _csv_row(["9001", "4", "next_attack_damage", "MULTIPLY", "1.0"]) + "\n", base_loc, true, true, true, "必须大于 1.0")
	_expect_bad_full("MULTIPLY 数值小于 1", base_cards, base_eff + _csv_row(["9001", "5", "next_attack_damage", "MULTIPLY", "0.5"]) + "\n", base_loc, true, true, true, "value")
	_expect_bad_full("效果值非数值文本", base_cards, base_eff + _csv_row(["9001", "6", "next_attack_damage", "ADD", "abc"]) + "\n", base_loc, true, true, true, "value")
	_expect_bad_full("效果值 Infinity", base_cards, base_eff + _csv_row(["9001", "7", "next_attack_damage", "MULTIPLY", "inf"]) + "\n", base_loc, true, true, true, "Infinity")
	_expect_bad_full("效果值 NaN 大小写混合", base_cards, base_eff + _csv_row(["9001", "8", "next_attack_damage", "ADD", "NaN"]) + "\n", base_loc, true, true, true, "NaN")
	_expect_bad_full("效果值指数溢出 1e999", base_cards, base_eff + _csv_row(["9001", "9", "next_attack_damage", "ADD", "1e999"]) + "\n", base_loc, true, true, true, "指数")
	_expect_bad_full("SET 操作不属于白名单", base_cards, base_eff + _csv_row(["9001", "10", "next_attack_damage", "SET", "10"]) + "\n", base_loc, true, true, true, "operation")
	_expect_bad_full("未知中文操作", base_cards, base_eff + _csv_row(["9001", "11", "next_attack_damage", "减伤", "10"]) + "\n", base_loc, true, true, true, "operation")

	_expect_bad_full("缺失名称翻译键", base_cards, base_eff, LOC_HEADER + "\n" + _csv_row(["card.missing_name", "测试甲", "Alpha"]) + "\n" + _csv_row(["card.alpha_strike.description", "正文", ""]) + "\n", true, true, true, "缺失卡牌名称翻译键")
	_expect_bad_full("缺失描述翻译键", base_cards, base_eff, LOC_HEADER + "\n" + _csv_row(["card.alpha_strike.name", "测试甲", "Alpha"]) + "\n" + _csv_row(["card.missing_desc", "正文", ""]) + "\n", true, true, true, "缺失卡牌描述翻译键")
	_expect_bad_full("缺失简体中文 zh_CN", base_cards, base_eff, _loc_with_alpha("", "Alpha", "造成{damage}点伤害，增伤{bonus_damage}", ""), true, true, true, "简体中文")
	_expect_bad_full("简体中文全空白", base_cards, base_eff, _loc_with_alpha("   ", "Alpha", "造成{damage}点伤害，增伤{bonus_damage}", ""), true, true, true, "简体中文")
	_expect_bad_full("重复翻译键", base_cards, base_eff, base_loc + _csv_row(["card.alpha_strike.name", "重复键", "Other"]) + "\n", true, true, true, "重复翻译键")

	_expect_bad_full("未闭合占位符", base_cards, base_eff, _loc_with_alpha("测试甲", "", "造成{damage点伤害", ""), true, true, true, "未闭合")
	_expect_bad_full("多余右花括号", base_cards, base_eff, _loc_with_alpha("测试甲", "", "造成{damage}}点伤害", ""), true, true, true, "右花括号")
	_expect_bad_full("空占位符 {}", base_cards, base_eff, _loc_with_alpha("测试甲", "", "造成{}点伤害", ""), true, true, true, "不能为空")
	_expect_bad_full("未知占位符 {foo_bar}", base_cards, base_eff, _loc_with_alpha("测试甲", "", "造成{foo_bar}点伤害", ""), true, true, true, "未知占位符")
	_expect_bad_full("无效果卡牌写 bonus_damage 缺数值来源", base_cards, base_eff, base_loc.replace("造成{damage}伤害或耗时{time}", "增伤{bonus_damage}"), true, true, true, "数值来源")
	_expect_bad_full("后续参数 duration 无真实来源不填值", base_cards, base_eff, _loc_with_alpha("测试甲", "", "持续{duration}造成{damage}点伤害", ""), true, true, true, "数值来源")
	_expect_bad_full("中英文参数不一致（英文漏 bonus_damage）", base_cards, base_eff, _loc_with_alpha("测试甲", "Alpha", "造成{damage}点伤害，增伤{bonus_damage}", "Deal {damage} damage"), true, true, true, "不一致")
	_expect_bad_full("中英文参数不一致（英文多 time）", base_cards, base_eff, _loc_with_alpha("测试甲", "Alpha", "造成{damage}点伤害，增伤{bonus_damage}", "Deal {damage} (+{bonus_damage}) in {time}"), true, true, true, "不一致")
	_expect_bad_full("英文占位符自身语法非法", base_cards, base_eff, _loc_with_alpha("测试甲", "", "造成{damage}点伤害，增伤{bonus_damage}", "Deal {damage} + {broken"), true, true, true, "占位符")
	_expect_bad_full("非法语言扩展列标识", base_cards, base_eff, "key,zh_CN,en,123bad\n" + _csv_row(["card.alpha_strike.name", "测试甲", "Alpha", ""]) + "\n" + _csv_row(["card.alpha_strike.description", "造成{damage}点伤害，增伤{bonus_damage}", "Deal {damage}", ""]) + "\n", true, true, true, "非法语言列标识")

	# 正向：中文枚举映射、参数多次出现/语序调整、英文空字段回退、order 排序、行序重排不影响 ID。
	var pos_dir := _next_case_dir("positive_enums")
	var pos_cards := CARD_HEADER + "\n" + _csv_row(["9002", "beta_blade", "乙刀", "功能", "减费|姿态", "2", "0", "5", "0"]) + "\n" + _csv_row(["9001", "alpha_strike", "甲刀", "Attack", "武器攻击|快速", "0", "10", "10", "1"]) + "\n"
	var pos_eff := EFFECT_HEADER + "\n" + _csv_row(["9001", "2", "next_attack_damage", "MULTIPLY", "1.5"]) + "\n" + _csv_row(["9001", "1", "下一次攻击增伤", "固定增伤", "8"]) + "\n"
	var pos_loc := LOC_HEADER + "\n" + _csv_row(["card.alpha_strike.name", "甲刀", "Alpha Blade"]) + "\n" + _csv_row(["card.alpha_strike.description", "造成{damage}伤，固定+{bonus_damage}，倍率{percent}%，再提{damage}", "Deal {damage} ({damage}) +{bonus_damage} {percent}%"]) + "\n" + _csv_row(["card.beta_blade.name", "乙刀", ""]) + "\n" + _csv_row(["card.beta_blade.description", "固定耗时{time}", ""]) + "\n"
	_write_dataset(pos_dir, pos_cards, pos_eff, pos_loc)
	var pos_res := LoaderScript.new().load_dataset(pos_dir)
	_check(pos_res.succeeded and pos_res.cards.size() == 2, "中文效果枚举输入与多行乱序效果正向加载成功")
	if pos_res.succeeded:
		var c9001: CardData = pos_res.cards[9001]
		var e0 := c9001.effects[0] as E_NextAttackDamage
		var e1 := c9001.effects[1] as E_NextAttackDamage
		_check(c9001.effects.size() == 2 and e0 != null and e1 != null and e0.operation == CardBuff.ModifierType.ADD and e0.amount == 8.0 and e1.operation == CardBuff.ModifierType.MULTIPLY and is_equal_approx(e1.amount, 1.5), "效果严格按 order 排序创建而非 CSV 行顺序")
		_check(c9001.name_key == "card.alpha_strike.name" and c9001.name == "甲刀" and pos_res.cards[9002].name_key == "card.beta_blade.name", "cards.csv 行序重排不改变 ID 与 key/翻译键绑定")
		_check(c9001.category == CardData.CardType.ATTACK and c9001.action_cost == 0 and c9001.tags == ([&"WEAPON_ATTACK", &"FAST"] as Array[StringName])
			and (pos_res.cards[9002] as CardData).category == CardData.CardType.UTILITY and (pos_res.cards[9002] as CardData).action_cost == 2 and (pos_res.cards[9002] as CardData).tags == ([&"COST_REDUCTION", &"STANCE"] as Array[StringName]), "中文/英文主分类与中文标签映射、0 AP 费用合法")

	# 倍率 1.2 的 percent 显示无浮点尾差（显示 20% 而非 19.9999%）。
	var synth := CardData.new()
	synth.damage = 0
	var m_eff := E_NextAttackDamage.new()
	m_eff.operation = CardBuff.ModifierType.MULTIPLY
	m_eff.amount = 1.2
	synth.effects = [m_eff] as Array[CardEffect]
	var synth_desc := TextFormatter.format_template("{percent}% / {multiplier}", TextFormatter.build_static_params(synth))
	_check(synth_desc == "20% / 1.2", "倍率 1.2 展示百分数准确为 20%% 且倍率原值为 1.2（实际：%s）" % synth_desc)

	# 外部/候选目录缺部分文件时不与 res://Data 拼接。
	var incomplete_dir := _next_case_dir("incomplete_root")
	DirAccess.make_dir_recursive_absolute(incomplete_dir.path_join("Cards"))
	_write_file(incomplete_dir.path_join("Cards/cards.csv"), base_cards)
	var incomplete_res := LoaderScript.new().load_dataset(incomplete_dir)
	_check(not incomplete_res.succeeded and incomplete_res.cards.is_empty(), "外部/候选目录缺 card_effects.csv 与 Localization 时不与包内文件拼接")

	# AllCardData 实例级事务测试（离树实例，显式 _exit_tree 清理翻译）。
	var baseline_translations := TranslationServer.get_translations().size()

	var fresh_fail = AllCardDataScript.new()
	_check(fresh_fail._load_from_root(incomplete_dir) == false and fresh_fail.initialization_succeeded == false and fresh_fail.get_cards().is_empty(), "初始加载失败明确失败且不回退旧七张 .tres")
	for i in 5:
		fresh_fail.get_cards()
	_check(fresh_fail.get_cards().is_empty() and fresh_fail.get_card_pool().is_empty(), "失败后重复 get_cards/get_card_pool 不无限重试、不刷出卡牌")
	_check(TranslationServer.get_translations().size() == baseline_translations, "失败候选未注册任何残留翻译")
	fresh_fail._exit_tree()
	fresh_fail.free()

	var tx_dir := _next_case_dir("tx_valid")
	_write_dataset(tx_dir, FileAccess.get_file_as_string(PROD_CARDS_PATH), FileAccess.get_file_as_string(PROD_EFFECTS_PATH), FileAccess.get_file_as_string(PROD_LOC_PATH))
	var db = AllCardDataScript.new()
	_check(db._load_from_root(tx_dir) == true and db.initialization_succeeded and db.get_cards().size() == 7, "AllCardData 实例从合法候选成功发布 7 张卡牌")
	var held_dict: Dictionary = db.get_cards()
	var held_old_1001: CardData = held_dict[1001]
	var after_first_count := TranslationServer.get_translations().size()
	_check(after_first_count == baseline_translations + 2, "首次成功注册恰新增 zh_CN 与 en 两个 Translation 资源（实际新增 %d）" % (after_first_count - baseline_translations))

	var orig_prod_cards := FileAccess.get_file_as_string(PROD_CARDS_PATH)
	var bad_tx_cards := orig_prod_cards.replace("1001,heavy_slash,重劈,ATTACK,武器攻击|重型,2,70,60,3", "1001,heavy_slash,重劈,ATTACK,武器攻击|重型,2,70,99999999999999999999,3")
	_write_file(tx_dir.path_join("Cards/cards.csv"), bad_tx_cards)
	_check(db._load_from_root(tx_dir) == false and db.initialization_succeeded == false, "非法候选重载返回 false")
	_check(is_same(db.get_cards(), held_dict) and held_dict.size() == 7 and held_dict[1001] == held_old_1001, "失败重载保留旧有效 card_database 与旧模板对象，未清空或替换")
	_check(TranslationServer.get_translations().size() == after_first_count, "失败重载不改动任何已注册翻译、无部分新翻译残留")

	var fixed_tx_cards := orig_prod_cards.replace("1001,heavy_slash,重劈,ATTACK,武器攻击|重型,2,70,60,3", "1001,heavy_slash,重劈,ATTACK,武器攻击|重型,2,111,60,3")
	_write_file(tx_dir.path_join("Cards/cards.csv"), fixed_tx_cards)
	_check(db._load_from_root(tx_dir) == true and db.initialization_succeeded, "隔离修正错误数据后重新加载成功")
	_check(is_same(db.get_cards(), held_dict) and held_dict[1001].damage == 111 and held_old_1001.damage == 70, "重载后外部字典引用同步看到完整新库且旧模板对象未被改写（保护旧 WeaponInstance/RuntimeCard）")
	_check(TranslationServer.get_translations().size() == after_first_count, "成功重载后翻译资源数量不累积、不重复注册")
	_check(held_dict[1001].name == "重劈" and held_dict[1001].resource_path.is_empty(), "重载后模板仍为 CSV 内存资源")
	db._exit_tree()
	db.free()
	_check(TranslationServer.get_translations().size() == baseline_translations, "释放测试 AllCardData 后其全部翻译资源被精确注销，基线恢复")

	var wd := WeaponData.new()
	wd.id = 3999
	var combat_ids: Array[int] = [1001, 999999]
	wd.starting_combat_deck_card_ids = combat_ids
	var awd_check = root.get_node("AllWeaponData").get_script().new()
	var prod_cards: Dictionary = root.get_node("AllCardData").get_cards()
	_check(awd_check._validate_starting_deck(root.get_node("AllWeaponData").get_weapon(3001), prod_cards, "testweapon") == true, "AllWeaponData 对合法 testweapon 30 引用校验通过")
	_check(awd_check._validate_starting_deck(wd, prod_cards, "synthetic_missing") == false, "AllWeaponData 拒绝引用不存在 CardData 的武器模板")
	awd_check.free()
	_check(root.get_node("AllCardData").get_cards()[1001] == prod_first_before, "所有错误与事务测试未影响全局生产 AllCardData 模板")


# E. CSV 修改后新加载立即生效；正式 CSV 文件本身不被测试改写；export include_filter 与 keep 配置核对。
func _test_csv_edits_and_config() -> void:
	var mod_dir := _next_case_dir("csv_edit")
	var cards_text := FileAccess.get_file_as_string(PROD_CARDS_PATH)
	var effects_text := FileAccess.get_file_as_string(PROD_EFFECTS_PATH)
	var loc_text := FileAccess.get_file_as_string(PROD_LOC_PATH)

	cards_text = cards_text.replace("1001,heavy_slash,重劈,ATTACK,武器攻击|重型,2,70,60,3", "1001,heavy_slash,重劈,ATTACK,武器攻击|重型,2,88,60,3")
	cards_text = cards_text.replace("1005,slash,劈砍,ATTACK,武器攻击,1,30,30,3", "1005,slash,劈砍,ATTACK,武器攻击,1,30,45,3")
	effects_text = effects_text.replace("2001,1,next_attack_damage,ADD,25", "2001,1,next_attack_damage,ADD,40")
	loc_text = loc_text.replace("card.quick_slash.name,快砍,", "card.quick_slash.name,测试快砍名,")
	_write_dataset(mod_dir, cards_text, effects_text, loc_text)

	var prod_hash_before := _sha256(PROD_CARDS_PATH)
	var prod_eff_hash_before := _sha256(PROD_EFFECTS_PATH)
	var prod_loc_hash_before := _sha256(PROD_LOC_PATH)
	var modified := LoaderScript.new().load_dataset(mod_dir)
	_check(modified.succeeded and modified.cards.size() == 7, "修改后隔离 CSV 数据集完整加载成功")
	if modified.succeeded:
		var c1001: CardData = modified.cards[1001]
		var c2001: CardData = modified.cards[2001]
		var c1004: CardData = modified.cards[1004]
		var c1005: CardData = modified.cards[1005]
		_check(c1001.damage == 88 and TextFormatter.get_card_description(c1001) == "造成88伤害" and RuntimeCard.new(1001, c1001).get_damage() == 88, "修改 damage 70->88 后数值、动态描述与 RuntimeCard 同步生效")
		_check((c2001.effects[0] as E_NextAttackDamage).amount == 40.0 and TextFormatter.get_card_description(c2001) == "下一次攻击提升40点伤害", "修改效果固定增伤 25->40 后效果参数与动态描述同步生效")
		_check(c1004.name == "测试快砍名" and String(modified.localization.get_zh_cn(c1004.name_key)) == "测试快砍名", "修改语言表中文名称后候选模板与候选语言表同步生效")
		_check(c1005.time_cost == 45 and RuntimeCard.new(1005, c1005).get_time_cost() == 45, "修改 time_cost 30->45 后耗时与 RuntimeCard 同步生效")

	var trans_count_before_db := TranslationServer.get_translations().size()
	var db = AllCardDataScript.new()
	_check(db._load_from_root(mod_dir) == true, "隔离 AllCardData 加载修改后 CSV 成功")
	_check((db.get_cards()[1004] as CardData).name == "测试快砍名", "隔离实例发布的卡牌名称使用修改后中文名")
	_check((root.get_node("AllCardData").get_cards()[1004] as CardData).name == "快砍", "隔离实例不修改全局生产 AllCardData.card_database")
	db._exit_tree()
	db.free()
	_check(TranslationServer.translate(StringName("card.quick_slash.name")) == "快砍" and TranslationServer.get_translations().size() == trans_count_before_db, "注销隔离翻译后生产语言键与翻译数量恢复")

	_check(_sha256(PROD_CARDS_PATH) == prod_hash_before and _sha256(PROD_EFFECTS_PATH) == prod_eff_hash_before and _sha256(PROD_LOC_PATH) == prod_loc_hash_before, "正式三张 CSV 哈希在测试前后完全不变")
	var prod_loader_check := LoaderScript.new().load_dataset("res://Data")
	_check(prod_loader_check.succeeded and (prod_loader_check.cards[1001] as CardData).damage == 70 and (prod_loader_check.cards[2001].effects[0] as E_NextAttackDamage).amount == 25.0 and (prod_loader_check.cards[1004] as CardData).name == "快砍" and (prod_loader_check.cards[1005] as CardData).time_cost == 30, "正式生产 CSV 数值与名称未被测试修改")

	var presets_text := FileAccess.get_file_as_string("res://export_presets.cfg")
	_check(presets_text.contains("Content/Core/*.csv") and presets_text.contains("Data/Cards/*.csv") and presets_text.contains("Data/Localization/*.csv"), "export_presets.cfg include_filter 同时保留 Content/Core 并包含两张卡牌表与语言表")
	for csv_path in [PROD_CARDS_PATH, PROD_EFFECTS_PATH, PROD_LOC_PATH]:
		var imp_path: String = str(csv_path) + ".import"
		_check(FileAccess.file_exists(imp_path) and FileAccess.get_file_as_string(imp_path).contains('importer="keep"'), "CSV 保持 importer=keep，不导入为自动翻译资源：" + str(csv_path))


# 基础测试卡：9001 带 ADD 效果，9002 无附加效果。
func _fixture_cards() -> String:
	return CARD_HEADER + "\n" + _csv_row(["9001", "alpha_strike", "测试甲", "ATTACK", "武器攻击", "1", "10", "10", "1"]) + "\n" + _csv_row(["9002", "beta_blade", "测试乙", "UTILITY", "", "1", "0", "5", "0"]) + "\n"


func _fixture_effects() -> String:
	return EFFECT_HEADER + "\n" + _csv_row(["9001", "1", "next_attack_damage", "ADD", "5"]) + "\n"


func _fixture_loc() -> String:
	return LOC_HEADER + "\n" + _csv_row(["card.alpha_strike.name", "测试甲", "Alpha"]) + "\n" + _csv_row(["card.alpha_strike.description", "造成{damage}点伤害，增伤{bonus_damage}", "Deal {damage} (+{bonus_damage})"]) + "\n" + _csv_row(["card.beta_blade.name", "测试乙", ""]) + "\n" + _csv_row(["card.beta_blade.description", "造成{damage}伤害或耗时{time}", ""]) + "\n"


func _fixture_loc_single() -> String:
	return LOC_HEADER + "\n" + _csv_row(["card.alpha_strike.name", "测试甲", "Alpha"]) + "\n" + _csv_row(["card.alpha_strike.description", "造成{damage}点伤害", ""]) + "\n"


# 构造 9001 指定 name/desc + 9002 无占位符固定文本的完整四行语言表，供精准占位符用例。
func _loc_with_alpha(name_zh: String, name_en: String, desc_zh: String, desc_en: String) -> String:
	return LOC_HEADER + "\n" + _csv_row(["card.alpha_strike.name", name_zh, name_en]) + "\n" + _csv_row(["card.alpha_strike.description", desc_zh, desc_en]) + "\n" + _csv_row(["card.beta_blade.name", "测试乙", ""]) + "\n" + _csv_row(["card.beta_blade.description", "简单文本", ""]) + "\n"


func _expect_bad_full(label: String, cards_text: String, effects_text: String, loc_text: String, write_cards: bool, write_effects: bool, write_loc: bool, expect_sub: String) -> void:
	var dir := _next_case_dir("bad_full")
	_write_dataset(dir, cards_text, effects_text, loc_text, write_cards, write_effects, write_loc)
	var res := LoaderScript.new().load_dataset(dir)
	var matched := false
	for message in res.errors:
		if message.contains(expect_sub):
			matched = true
	_check(not res.succeeded and res.cards.is_empty() and res.localization == null and matched, label + "（需包含关键词 " + expect_sub + "）")


func _next_case_dir(tag: String) -> String:
	_case_counter += 1
	return _root_dir.path_join("%s_%d" % [tag, _case_counter])


# 标准 RFC-4180 行编码：含逗号、双引号或换行的字段加双引号并将内部双引号翻倍。
func _csv_row(fields: Array) -> String:
	var encoded: Array[String] = []
	for value in fields:
		var s := str(value)
		if s.contains(",") or s.contains("\"") or s.contains("\n") or s.contains("\r"):
			s = "\"" + s.replace("\"", "\"\"") + "\""
		encoded.append(s)
	return ",".join(encoded)


func _write_dataset(dir: String, cards_text: String, effects_text: String, loc_text: String, write_cards: bool = true, write_effects: bool = true, write_loc: bool = true) -> void:
	DirAccess.make_dir_recursive_absolute(dir.path_join("Cards"))
	DirAccess.make_dir_recursive_absolute(dir.path_join("Localization"))
	if write_cards:
		_write_file(dir.path_join("Cards/cards.csv"), cards_text)
	if write_effects:
		_write_file(dir.path_join("Cards/card_effects.csv"), effects_text)
	if write_loc:
		_write_file(dir.path_join("Localization/cards.csv"), loc_text)


func _write_file(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _write_bytes(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.close()


func _sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


# 仅允许删除本测试创建的 _root_dir 内部路径，防止任何越界删除。
func _remove_tree(path: String) -> bool:
	if _root_dir.is_empty() or not path.begins_with(_root_dir):
		return false
	var dir := DirAccess.open(path)
	if dir == null:
		return not DirAccess.dir_exists_absolute(path)
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var child := path.path_join(entry)
			if dir.current_is_dir():
				if not _remove_tree(child):
					return false
			else:
				if DirAccess.remove_absolute(child) != OK:
					return false
		entry = dir.get_next()
	dir.list_dir_end()
	return DirAccess.remove_absolute(path) == OK
