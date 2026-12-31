## 验证 R01 本地化语言表校验、Godot 原生 TranslationServer 回退、动态描述与已显示卡牌语言刷新。
## 使用隔离中英文及第三种语言（ja）测试夹具，不修改正式英文翻译，结束后恢复原 locale 与全部翻译状态。
extends SceneTree

const CsvReader = preload("res://Scripts/Content/CsvTableReader.gd")
const LoaderScript = preload("res://Scripts/CardData/CardContentLoader.gd")
const LocalizationScript = preload("res://Scripts/Content/ContentLocalization.gd")
const TextFormatter = preload("res://Scripts/CardData/CardTextFormatter.gd")
const AllCardDataScript = preload("res://Scripts/CardData/AllCardData.gd")

const LOC_HEADER := "key,zh_CN,en,ja"
const CARD_HEADER := "id,key,editor_name_zh,category,tags,action_cost,damage,time_cost,priority"
const COMBAT_CSV_PATH := "res://Data/Localization/combat.csv"
const EFFECT_HEADER := "card_id,order,effect_type,operation,value"

const ALPHA_NAME_ZH := "测试甲刀"
const ALPHA_NAME_EN := "Heavy Northern Slash"
const ALPHA_NAME_JA := "アルファ刀"
const ALPHA_DESC_ZH := "造成{damage}点伤害，费用{cost}，耗时{time}，固定+{bonus_damage}，倍率+{percent}%（{damage}重复）"
const ALPHA_DESC_EN := "Deal {damage} ({damage} twice), cost {cost}, time {time}. The next attack gains {bonus_damage} damage and a {percent}% bonus."
const ALPHA_DESC_ZH_FMT := "造成12点伤害，费用3，耗时20，固定+7，倍率+25%（12重复）"
const ALPHA_DESC_EN_FMT := "Deal 12 (12 twice), cost 3, time 20. The next attack gains 7 damage and a 25% bonus."
const BETA_DESC_ZH_FMT := "下一次攻击伤害增加50%"
const GAMMA_DESC_JA_FMT := "ブースト 15"

var _checks := 0
var _failures := 0
var _root_dir := ""
var _case_counter := 0
var _guarded: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[CardLocalizationTest] FAILED: " + label)


# 主流程：夹具加载 -> 各语言与回退 -> 已显示卡牌刷新与身份不变 -> 动态战斗显示 -> 校验/生命周期 -> 恢复与清理。
func _run() -> void:
	var runtime_dir := ProjectSettings.globalize_path("res://.ai/runtime").replace("\\", "/").to_lower()
	var user_dir := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if not user_dir.begins_with(runtime_dir + "/"):
		push_error("[CardLocalizationTest] 必须通过 tools/godot_cli.ps1 隔离环境运行。")
		quit(1)
		return

	_root_dir = "user://card_r01_loc_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(_root_dir)
	for guard_path in ["user://saves/player_profile.json", "user://saves/player_profile.json.bak", "user://saves/player_cards.json"]:
		_guarded.append({"path": guard_path, "existed": FileAccess.file_exists(guard_path), "hash": _sha256(guard_path)})

	var original_locale := TranslationServer.get_locale()
	var base_translation_count := TranslationServer.get_translations().size()

	# 哨兵翻译模拟其他模块已注册的资源，验证本批组件绝不清理或覆盖它。
	var sentinel := Translation.new()
	sentinel.locale = "de"
	sentinel.resource_name = "sentinel_other_module_translation"
	sentinel.add_message("sentinel.mod.key", "SENTINEL_DE_TEXT")
	TranslationServer.add_translation(sentinel)
	_check(TranslationServer.get_translations().has(sentinel), "哨兵模块翻译已注册")

	var fixture_dir := _root_dir.path_join("fixture_valid")
	_write_fixture(fixture_dir, _fixture_loc_csv())

	var prod_before: Dictionary = root.get_node("AllCardData").get_cards()
	var db = AllCardDataScript.new()
	_check(db._load_from_root(fixture_dir) == true and db.initialization_succeeded, "隔离 AllCardData 加载多语言夹具成功")
	_check(TranslationServer.get_translations().size() == base_translation_count + 4, "夹具 3 个语言（zh_CN/en/ja）加哨兵相对初始基线共净增 4 个 Translation（不重复注册生产库）")
	_test_locale_resolution(db)
	await _test_displayed_card_refresh_and_identity(db)
	await _test_runtime_card_dynamic_description(db)
	_test_validation_errors_and_no_residue(base_translation_count + 1)
	_test_idempotent_registration_and_sentinel(base_translation_count + 1, sentinel)
	await _test_combat_localization_and_layout()

	# 释放 db（离树节点手动调用 _exit_tree 清理其拥有的夹具翻译）。
	db._exit_tree()
	db.free()
	TranslationServer.set_locale("de")
	_check(tr("sentinel.mod.key") == "SENTINEL_DE_TEXT" and TranslationServer.get_translations().has(sentinel), "db 注销夹具翻译后哨兵模块翻译仍完整可用")
	TranslationServer.remove_translation(sentinel)
	TranslationServer.set_locale(original_locale)

	_check(not TranslationServer.get_translations().has(sentinel) and TranslationServer.get_translations().size() == base_translation_count, "全部测试结束后翻译资源数量回到测试前基线且无残留")
	_check(TranslationServer.get_locale() == original_locale, "已恢复测试前原有 locale（%s）" % original_locale)
	_check(root.get_node("AllCardData").get_cards().size() == 7 and root.get_node("AllCardData").get_cards()[1001] == prod_before[1001] and (root.get_node("AllCardData").get_cards()[1001] as CardData).name == "重劈", "全局生产 AllCardData 未被测试修改且生产中文键仍可用")

	_check(_remove_tree(_root_dir) and not DirAccess.dir_exists_absolute(_root_dir), "本地化隔离临时目录已清理")
	for entry in _guarded:
		var path := String(entry["path"])
		var unchanged := (not FileAccess.file_exists(path)) if not bool(entry["existed"]) else (_sha256(path) == String(entry["hash"]))
		_check(unchanged, "受保护存档文件未变：" + path)

	print("CARD_LOCALIZATION_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


# 11.2–11.4 各语言列、英文单键缺失回退、第三语言缺失回退、不支持语言回退中文、en_US 区域匹配。
func _test_locale_resolution(db) -> void:
	var cards: Dictionary = db.get_cards()
	var node := Node.new()
	root.add_child(node)
	var cases := [
		["zh_CN", {"name": ALPHA_NAME_ZH, "desc": ALPHA_DESC_ZH_FMT, "bname": "测试乙技", "bdesc": BETA_DESC_ZH_FMT, "gname": "测试丙技", "gdesc": "固定提升15点伤害"}],
		["zh", {"name": ALPHA_NAME_ZH, "desc": ALPHA_DESC_ZH_FMT, "bname": "测试乙技", "bdesc": BETA_DESC_ZH_FMT, "gname": "测试丙技", "gdesc": "固定提升15点伤害"}],
		["en", {"name": ALPHA_NAME_EN, "desc": ALPHA_DESC_EN_FMT, "bname": "测试乙技", "bdesc": BETA_DESC_ZH_FMT, "gname": "Gamma Boost", "gdesc": "Boost by 15"}],
		["en_US", {"name": ALPHA_NAME_EN, "desc": ALPHA_DESC_EN_FMT, "bname": "测试乙技", "bdesc": BETA_DESC_ZH_FMT, "gname": "Gamma Boost", "gdesc": "Boost by 15"}],
		["ja", {"name": ALPHA_NAME_JA, "desc": ALPHA_DESC_ZH_FMT, "bname": "ベータ", "bdesc": BETA_DESC_ZH_FMT, "gname": "测试丙技", "gdesc": GAMMA_DESC_JA_FMT}],
		["fr", {"name": ALPHA_NAME_ZH, "desc": ALPHA_DESC_ZH_FMT, "bname": "测试乙技", "bdesc": BETA_DESC_ZH_FMT, "gname": "测试丙技", "gdesc": "固定提升15点伤害"}],
		["ko_KR", {"name": ALPHA_NAME_ZH, "desc": ALPHA_DESC_ZH_FMT, "bname": "测试乙技", "bdesc": BETA_DESC_ZH_FMT, "gname": "测试丙技", "gdesc": "固定提升15点伤害"}],
	]
	for item in cases:
		var loc := String(item[0])
		var expected: Dictionary = item[1]
		TranslationServer.set_locale(loc)
		var a: CardData = cards[9101]
		var b: CardData = cards[9102]
		var c: CardData = cards[9103]
		_check(TextFormatter.get_card_name(a) == String(expected["name"]) and TextFormatter.get_card_description(a) == String(expected["desc"]), "locale=%s alpha 名称/描述符合预期（实际 %s / %s）" % [loc, TextFormatter.get_card_name(a), TextFormatter.get_card_description(a)])
		_check(TextFormatter.get_card_name(b) == String(expected["bname"]) and TextFormatter.get_card_description(b) == String(expected["bdesc"]), "locale=%s beta 回退/百分比描述符合预期（实际 %s / %s）" % [loc, TextFormatter.get_card_name(b), TextFormatter.get_card_description(b)])
		_check(TextFormatter.get_card_name(c) == String(expected["gname"]) and TextFormatter.get_card_description(c) == String(expected["gdesc"]), "locale=%s gamma 回退/ja 扩展描述符合预期" % loc)
		var tr_name := node.tr(StringName(a.name_key))
		var tr_desc_template := node.tr(StringName(a.description_key))
		var tr_desc_filled := TextFormatter.format_template(tr_desc_template, TextFormatter.build_static_params(a))
		_check(tr_name == String(expected["name"]) and tr_desc_filled == String(expected["desc"]), "locale=%s 原生 Node.tr(key) 返回正确本地化句子且代入参数后一致" % loc)
		_check(TextFormatter.get_card_name(a) != a.name_key and not TextFormatter.get_card_description(a).contains("{"), "locale=%s 不向玩家显示原始 key 或残留未替换参数" % loc)

	# locale/test="en" 默认启动语言下的原生中文回退已直接由 cases 覆盖 en；检查 content_key 与 ID 独立于语言。
	_check(cards[9101].content_key == "alpha_blade" and cards[9102].content_key == "beta_skill", "content_key 与显示名称/当前语言无关")
	node.queue_free()


# 11.5 已显示卡牌（静态 CardLogic、WeaponDeckCard 适配层）在 set_locale 后自动刷新，ID/UID/效果/费用不变。
func _test_displayed_card_refresh_and_identity(db) -> void:
	var cards: Dictionary = db.get_cards()
	var alpha: CardData = cards[9101]
	var ci := CardInstance.new(9101, alpha)
	var original_uid := ci.unique_id
	var original_template_ref: CardData = ci.card_data
	var original_fx_size := alpha.effects.size()

	var card_scene := load("res://ExpeditionSystem/BattleSystem/CardSystem/Card.tscn") as PackedScene
	var card_ui := card_scene.instantiate() as Control
	card_ui.set("presentation_only", true)
	root.add_child(card_ui)

	TranslationServer.set_locale("zh_CN")
	card_ui.call("display_card_data", alpha)
	var name_label: Label = card_ui.get("name_label")
	var desc_label: Label = card_ui.get("description")
	var cost_label: Label = card_ui.get("cost_digits").get_node("Digit")
	_check(name_label.text == ALPHA_NAME_ZH and desc_label.text == ALPHA_DESC_ZH_FMT and cost_label.text == "3", "静态卡面简体中文初次展示正确（含费用 3）")

	TranslationServer.set_locale("en")
	_check(name_label.text == ALPHA_NAME_EN and desc_label.text == ALPHA_DESC_EN_FMT and cost_label.text == "3", "已显示静态卡面在 set_locale('en') 后自动刷新英文且不残留参数")
	await process_frame
	await process_frame
	_check(name_label.get_line_count() <= 2 and name_label.get_visible_line_count() == name_label.get_line_count(), "长英文牌名两行内完整显示")
	_check(desc_label.get_visible_line_count() == desc_label.get_line_count() and desc_label.get_global_rect().end.y <= card_ui.get_global_rect().end.y + 0.5, "长英文描述无截断且不超过卡底")
	_check(name_label.get_global_rect().end.y <= desc_label.get_global_rect().position.y, "长英文牌名与描述不重叠")
	_check(name_label.get_theme_font_size("font_size") < 50 and desc_label.get_theme_font_size("font_size") < 30, "长文按实际空间缩小")

	TranslationServer.set_locale("fr")
	_check(name_label.text == ALPHA_NAME_ZH and desc_label.text == ALPHA_DESC_ZH_FMT, "已显示静态卡面切换到不支持语言自动回退简体中文")

	# WeaponDeckCard 适配层：tooltip 与拖拽预览名称同步更新。
	var wdc_scene := load("res://BaseSystem/UI/WeaponDeckCard.tscn") as PackedScene
	var wdc := wdc_scene.instantiate() as Control
	root.add_child(wdc)
	TranslationServer.set_locale("zh_CN")
	wdc.call("display_card", ci, "combat_deck", 7)
	_check(String(wdc.get("_display_name")) == ALPHA_NAME_ZH and String(wdc.get("tooltip_text")) == ALPHA_DESC_ZH_FMT, "WeaponDeckCard 中文名称与 tooltip 正确")
	TranslationServer.set_locale("en")
	_check(String(wdc.get("_display_name")) == ALPHA_NAME_EN and String(wdc.get("tooltip_text")) == ALPHA_DESC_EN_FMT, "WeaponDeckCard 在语言切换后拖拽预览名称与 tooltip 自动更新")
	_check(ci.get("unique_id") == original_uid and String(ci.get("unique_id")) == original_uid and String(ci.get_card_name()) == ALPHA_NAME_EN, "CardInstance.get_card_name 随语言变化而 unique_id 不变")

	# 多语言循环切换后核对模板 ID、实例 UID、效果与费用完全未变。
	for loc in ["ja", "en", "zh_CN", "fr", "en", "zh_CN"]:
		TranslationServer.set_locale(loc)
		var cost_now: int = (ci.get("card_data") as CardData).action_cost
		if ci.get("card_id") != 9101 or String(ci.get("unique_id")) != original_uid or ci.get("card_data") != original_template_ref or alpha.effects.size() != original_fx_size or cost_now != 3 or int(alpha.action_cost) != 3 or alpha.category != CardData.CardType.ATTACK:
			_check(false, "语言切换改变了卡牌身份或数值（loc=%s）" % loc)
	_check(true, "多语言循环切换不改变卡牌模板 ID、实例 UID、共享模板引用、效果数量与费用")
	_check(is_instance_valid(original_template_ref) and original_template_ref == alpha, "切换语言不会重新创建 CardData 模板对象")
	card_ui.call("display_card_data", cards[9102])
	_check(name_label.get_theme_font_size("font_size") == 50 and desc_label.get_theme_font_size("font_size") == 30, "复用卡面显示短文时恢复场景字号")

	card_ui.queue_free()
	wdc.queue_free()
	await process_frame


# 12.3 战斗 RuntimeCard 展示使用实际有效费用/耗时/伤害，与行动计算同源且不重复结算/消耗 Buff。
func _test_runtime_card_dynamic_description(db) -> void:
	var cards: Dictionary = db.get_cards()
	var alpha: CardData = cards[9101]
	var rc := RuntimeCard.new(9101, alpha, "runtime_uid_alpha_1")
	_check(rc.get_resource_cost() == 3 and rc.get_time_cost() == 20 and rc.get_damage() == 12, "RuntimeCard 基础有效费用/耗时/伤害正确")

	rc.add_buff(CardBuff.new("test_cost_down", "resource_cost", CardBuff.ModifierType.ADD, -1.0, -1, -1))
	rc.add_buff(CardBuff.new("test_time_down", "time_cost", CardBuff.ModifierType.ADD, -5.0, -1, -1))
	rc.add_buff(CardBuff.new("test_dmg_up", "damage", CardBuff.ModifierType.ADD, 3.0, -1, -1))
	_check(rc.get_resource_cost() == 2 and rc.get_time_cost() == 15 and rc.get_damage() == 15 and rc.get_resource_type() == "action_points", "RuntimeCard 本地 CardBuff 修改 AP 费用/耗时/伤害生效且资源键统一为 action_points")
	_check(TextFormatter.build_static_params(alpha).get("cost") == 3 and TextFormatter.build_runtime_params(rc).get("cost") == 2, "{cost} 参数静态取 action_cost=3、战斗取实际修正费用=2")

	var rc_floor := RuntimeCard.new(9101, alpha)
	rc_floor.add_buff(CardBuff.new("test_cost_big_down", "resource_cost", CardBuff.ModifierType.ADD, -10.0, -1, -1))
	_check(rc_floor.get_resource_cost() == 0 and TextFormatter.build_runtime_params(rc_floor).get("cost") == 0, "费用 Buff 负向溢出时实际费用与 {cost} 均夹紧为非负 0")

	TranslationServer.set_locale("zh_CN")
	var zh_info := TextFormatter.format_runtime_card(rc)
	_check(String(zh_info["description"]).contains("造成15点伤害") and String(zh_info["description"]).contains("费用2") and String(zh_info["description"]).contains("耗时15"), "RuntimeCard 动态描述展示本地 Buff 后实际费用/耗时/伤害（%s）" % zh_info["description"])

	TranslationServer.set_locale("en")
	var en_info := TextFormatter.format_runtime_card(rc)
	_check(String(en_info["description"]) == "Deal 15 (15 twice), cost 2, time 15. The next attack gains 7 damage and a 25% bonus.", "RuntimeCard 英文动态描述展示实际值且固定/倍率增伤参数不变（%s）" % en_info["description"])

	# 行动生成与展示使用同一 get_damage 计算依据（注意卡牌本地 damage Buff 与 BattleManager 全局下一击 Buff 分层）。
	var act := rc.create_action("player", "enemy", 0)
	var hp_change := 0.0
	for impact in act.attribute_impacts:
		if impact.attribute_name == "hp":
			hp_change += impact.value
	_check(hp_change == -15.0 and rc.active_buffs.size() == 3, "行动生成伤害与展示一致，且预览/创建展示字典不消耗 Buff")

	# 真实战斗路径 CardLogic.setup(RuntimeCard) 在语言切换与数值刷新时正确更新。
	var card_scene := load("res://ExpeditionSystem/BattleSystem/CardSystem/Card.tscn") as PackedScene
	var card_ui := card_scene.instantiate() as Control
	root.add_child(card_ui)
	card_ui.call("setup", rc)
	await process_frame
	await process_frame
	TranslationServer.set_locale("zh_CN")
	_check((card_ui.get("name_label") as Label).text == ALPHA_NAME_ZH and (card_ui.get("description") as Label).text.contains("造成15点伤害"), "战斗手牌 CardLogic 中文动态描述正确")
	TranslationServer.set_locale("en")
	_check((card_ui.get("name_label") as Label).text == ALPHA_NAME_EN and (card_ui.get("description") as Label).text == "Deal 15 (15 twice), cost 2, time 15. The next attack gains 7 damage and a 25% bonus.", "战斗手牌 CardLogic 语言切换后刷新英文且数值与行动一致")
	_check((rc.get_signal_connection_list("stats_updated") as Array).size() == 1, "多次语言切换与刷新后 stats_updated 信号连接无重复（仍为 1）")
	card_ui.queue_free()
	await process_frame


# 12.4 与 17.2 负向用例：中文缺失、重复键、参数缺失/未知/不一致等；验证 TranslationServer 零残留。
func _test_validation_errors_and_no_residue(expected_count_with_sentinel: int) -> void:
	var base_cards := _fixture_cards_csv()
	var base_eff := _fixture_effects_csv()
	var base_loc := _fixture_loc_csv()

	# 语言表本身校验错误。
	_expect_loc_rejected("zh_CN 缺失（空字符串）", base_loc.replace(_csv_row(["card.alpha_blade.name", ALPHA_NAME_ZH, ALPHA_NAME_EN, ALPHA_NAME_JA]), _csv_row(["card.alpha_blade.name", "", ALPHA_NAME_EN, ALPHA_NAME_JA])), "简体中文")
	_expect_loc_rejected("zh_CN 缺失（纯空白）", base_loc.replace(_csv_row(["card.alpha_blade.name", ALPHA_NAME_ZH, ALPHA_NAME_EN, ALPHA_NAME_JA]), _csv_row(["card.alpha_blade.name", "  ", ALPHA_NAME_EN, ALPHA_NAME_JA])), "简体中文")
	_expect_loc_rejected("翻译键重复", base_loc + "\n" + _csv_row(["card.alpha_blade.name", "重复", "Dup", ""]), "重复翻译键")
	_expect_loc_rejected("未闭合占位符", base_loc.replace(_csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, ""]), _csv_row(["card.alpha_blade.description", "造成{damage", "", ""])), "未闭合")
	_expect_loc_rejected("空占位符", base_loc.replace(_csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, ""]), _csv_row(["card.alpha_blade.description", "造成{}点伤害", "", ""])), "不能为空")
	_expect_loc_rejected("未知占位符", base_loc.replace(_csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, ""]), _csv_row(["card.alpha_blade.description", "造成{unknown_param}点伤害", "", ""])), "未知占位符")
	_expect_loc_rejected("英文参数集合缺 damage", base_loc.replace(_csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, ""]), _csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, "Deal damage, cost {cost}, time {time}, +{bonus_damage}, {percent}% mult", ""])), "不一致")
	_expect_loc_rejected("ja 非空但参数集合与 zh_CN 不同", base_loc.replace(_csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, ""]), _csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, "ダメージ {damage}"])), "不一致")
	_expect_loc_rejected("name 行含非法占位符字符", base_loc.replace(_csv_row(["card.alpha_blade.name", ALPHA_NAME_ZH, ALPHA_NAME_EN, ALPHA_NAME_JA]), _csv_row(["card.alpha_blade.name", "名称{Bad}", "", ""])), "非法占位符")

	_expect_full_rejected("卡牌缺对应效果却用 bonus_damage", base_cards, base_eff, base_loc.replace(_csv_row(["card.beta_skill.description", "下一次攻击伤害增加{percent}%", "", ""]), _csv_row(["card.beta_skill.description", "下一次攻击提升{bonus_damage}点", "", ""])), "数值来源")
	_expect_full_rejected("name 使用无来源 {chance} 扩展参数", base_cards, base_eff, base_loc.replace(_csv_row(["card.alpha_blade.name", ALPHA_NAME_ZH, ALPHA_NAME_EN, ALPHA_NAME_JA]), _csv_row(["card.alpha_blade.name", "概率{chance}", "", ""])), "数值来源")
	_expect_full_rejected("语言表缺 gamma 名称键", base_cards, base_eff, base_loc.replace("card.gamma_boost.name", "card.other.name"), "缺失卡牌名称翻译键")

	_check(root.get_node("AllCardData").get_cards().size() == 7 and TranslationServer.get_translations().size() == expected_count_with_sentinel + 3, "所有本地化负向用例均无翻译残留（计数恒定，含哨兵与 db 夹具）")
	var count_a := TranslationServer.get_translations().size()
	_expect_loc_rejected("连续再测一次重复键不残留", base_loc + "\n" + _csv_row(["card.gamma_boost.name", "重", "", ""]), "重复翻译键")
	_check(TranslationServer.get_translations().size() == count_a, "连续失败加载前后 TranslationServer 注册数量不变")


# 独立 ContentLocalization 注册幂等、只注销自身资源，以及失败后已注册翻译仍可用。
func _test_idempotent_registration_and_sentinel(expected_sentinel_total_before_loc: int, sentinel: Translation) -> void:
	_check(TranslationServer.get_translations().size() == expected_sentinel_total_before_loc + 3, "进入独立注册测试前基线计数符合预期（哨兵 + db 三语言）")
	var direct_csv := _root_dir.path_join("standalone_cards.csv")
	_write_file(direct_csv, _fixture_loc_csv())
	var loc = LocalizationScript.new()
	var errs: Array[String] = loc.load_from_csv(direct_csv)
	_check(errs.is_empty(), "ContentLocalization 独立读取夹具语言表成功")
	var before_register := TranslationServer.get_translations().size()
	var r1: Dictionary = loc.register_translations()
	var after_first := TranslationServer.get_translations().size()
	var r2: Dictionary = loc.register_translations()
	var after_second := TranslationServer.get_translations().size()
	_check(bool(r1["ok"]) and bool(r2["ok"]) and after_first == before_register + 3 and after_second == after_first, "同一 ContentLocalization 重复 register_translations 幂等，仅注册一次 3 个语言资源")

	TranslationServer.set_locale("en")
	_check(TranslationServer.translate(StringName("card.alpha_blade.name")) == ALPHA_NAME_EN, "独立注册后原生 TranslationServer 查询英文生效")

	# 候选重新读取失败不会触碰已注册的 _registered Translation（候选与已注册资源分离）。
	var bad_csv := _root_dir.path_join("bad_cards_loc.csv")
	_write_file(bad_csv, "key,zh_CN,en\nkey.k,只有中文,English\nkey.k,重复键,Other\n")
	var bad_errs: Array[String] = loc.load_from_csv(bad_csv)
	_check(not bad_errs.is_empty() and TranslationServer.get_translations().size() == after_second, "候选重新校验失败不改变已注册翻译数量")

	loc.unregister_translations()
	loc.unregister_translations()
	_check(TranslationServer.get_translations().size() == before_register and TranslationServer.get_translations().has(sentinel), "重复注销安全，仅移除本实例 3 个翻译且保留哨兵翻译")

	# db 失败重载（非法候选）后旧翻译键继续可用。
	TranslationServer.set_locale("en")


func _expect_loc_rejected(label: String, loc_csv: String, expect_sub: String) -> void:
	var dir := _root_dir.path_join("neg_%d" % (_case_counter + 1))
	_case_counter += 1
	_write_dataset(dir, _fixture_cards_csv(), _fixture_effects_csv(), loc_csv)
	_assert_rejected(dir, label, expect_sub)


func _expect_full_rejected(label: String, cards_csv: String, eff_csv: String, loc_csv: String, expect_sub: String) -> void:
	var dir := _root_dir.path_join("neg_%d" % (_case_counter + 1))
	_case_counter += 1
	_write_dataset(dir, cards_csv, eff_csv, loc_csv)
	_assert_rejected(dir, label, expect_sub)


func _assert_rejected(dir: String, label: String, expect_sub: String) -> void:
	var before_count := TranslationServer.get_translations().size()
	var res := LoaderScript.new().load_dataset(dir)
	var matched := false
	for message in res.errors:
		if message.contains(expect_sub):
			matched = true
	_check(not res.succeeded and res.cards.is_empty() and res.localization == null and matched and TranslationServer.get_translations().size() == before_count, label + ("（缺少期望错误关键词 %s）" % expect_sub if not matched else ""))


# 夹具内容：三张卡覆盖多效果组合（ADD+MULTIPLY）、纯 MULTIPLY 与单 ADD。
func _fixture_cards_csv() -> String:
	return CARD_HEADER + "\n" + \
		_csv_row(["9101", "alpha_blade", "测试甲", "ATTACK", "武器攻击|快速", "3", "12", "20", "1"]) + "\n" + \
		_csv_row(["9102", "beta_skill", "测试乙", "DEFENSE", "格挡", "2", "0", "5", "0"]) + "\n" + \
		_csv_row(["9103", "gamma_boost", "测试丙", "UTILITY", "增伤", "2", "10", "15", "2"]) + "\n"


func _fixture_effects_csv() -> String:
	return EFFECT_HEADER + "\n" + \
		_csv_row(["9101", "2", "next_attack_damage", "MULTIPLY", "1.25"]) + "\n" + \
		_csv_row(["9101", "1", "next_attack_damage", "ADD", "7"]) + "\n" + \
		_csv_row(["9102", "1", "next_attack_damage", "MULTIPLY", "1.5"]) + "\n" + \
		_csv_row(["9103", "1", "next_attack_damage", "ADD", "15"]) + "\n"


func _fixture_loc_csv() -> String:
	return LOC_HEADER + "\n" + \
		_csv_row(["card.alpha_blade.name", ALPHA_NAME_ZH, ALPHA_NAME_EN, ALPHA_NAME_JA]) + "\n" + \
		_csv_row(["card.alpha_blade.description", ALPHA_DESC_ZH, ALPHA_DESC_EN, ""]) + "\n" + \
		_csv_row(["card.beta_skill.name", "测试乙技", "", "ベータ"]) + "\n" + \
		_csv_row(["card.beta_skill.description", "下一次攻击伤害增加{percent}%", "", ""]) + "\n" + \
		_csv_row(["card.gamma_boost.name", "测试丙技", "Gamma Boost", ""]) + "\n" + \
		_csv_row(["card.gamma_boost.description", "固定提升{bonus_damage}点伤害", "Boost by {bonus_damage}", "ブースト {bonus_damage}"]) + "\n"


func _write_fixture(dir: String, loc_csv: String) -> void:
	_write_dataset(dir, _fixture_cards_csv(), _fixture_effects_csv(), loc_csv)


func _write_dataset(dir: String, cards_csv: String, eff_csv: String, loc_csv: String) -> void:
	_write_file(dir.path_join("Cards/cards.csv"), cards_csv)
	_write_file(dir.path_join("Cards/card_effects.csv"), eff_csv)
	_write_file(dir.path_join("Localization/cards.csv"), loc_csv)


func _csv_row(fields: Array) -> String:
	var encoded: Array[String] = []
	for value in fields:
		var s := str(value)
		if s.contains(",") or s.contains("\"") or s.contains("\n") or s.contains("\r"):
			s = "\"" + s.replace("\"", "\"\"") + "\""
		encoded.append(s)
	return ",".join(encoded)


func _write_file(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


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


# 13. combat.csv 正式表校验、英文空字段中文回退、AP 翻译参数、独立注册不污染卡牌表及隔离英文夹具语言切换与 HUD 布局。
func _test_combat_localization_and_layout() -> void:
	_check(FileAccess.file_exists(COMBAT_CSV_PATH) and FileAccess.get_file_as_string(COMBAT_CSV_PATH + ".import").contains('importer="keep"'), "combat.csv 存在且保持 importer=keep")
	var filter_text := FileAccess.get_file_as_string("res://export_presets.cfg")
	_check(filter_text.contains("Data/Localization/*.csv"), "export_presets.cfg 覆盖 Data/Localization/*.csv（含 combat.csv）")

	var loc = LocalizationScript.new()
	var errs: Array[String] = loc.load_from_csv(COMBAT_CSV_PATH)
	_check(errs.is_empty(), "正式 combat.csv 经 ContentLocalization 校验通过：" + str(errs))
	var base_trans := TranslationServer.get_translations().size()
	var reg: Dictionary = loc.register_translations()
	_check(bool(reg.get("ok", false)), "combat.csv 注册成功")

	var orig_locale := TranslationServer.get_locale()
	var expected_zh := {
		"combat.ap.name": "行动力",
		"combat.ap.short": "AP",
		"combat.ap.insufficient": "行动力不足",
		"combat.action.draw": "补牌",
		"combat.action.discard": "弃牌",
		"combat.action.wait": "等待",
	}
	for locale in ["zh_CN", "en", "fr", "ja"]:
		TranslationServer.set_locale(locale)
		var all_match := true
		for key: String in expected_zh:
			if String(TranslationServer.translate(StringName(key))) != String(expected_zh[key]):
				all_match = false
		_check(all_match, "locale=%s 时 combat.csv 英文空字段正确回退简体中文且不显示原始 key" % locale)

	# 具名参数模板完整替换，不拼接不同语言片段。
	_check(TextFormatter.format_template(loc.translate("combat.ap.cost"), {"cost": 2}) == "消耗 2 点行动力", "combat.ap.cost 具名占位符 {cost} 正确填充")
	_check(TextFormatter.format_template(loc.translate("combat.ap.recovery"), {"amount": 1}) == "预计恢复 1 点行动力", "combat.ap.recovery 具名占位符 {amount} 正确填充")
	_check(TextFormatter.format_template(loc.translate("combat.ap.remaining"), {"current": 2, "maximum": 5}) == "预计剩余 2/5", "combat.ap.remaining 具名占位符 {current}/{maximum} 正确填充")

	# 卡牌语言表未被 combat 键污染，卡牌本地化键仍正常。
	_check(TranslationServer.translate(StringName("card.quick_slash.name")) == "快砍" and not loc.has_key("card.quick_slash.name"), "combat 语言表不包含卡牌键，卡牌键翻译未被覆盖")

	# 无战斗场景直接实例化 HUD 也能以中文回退正确渲染 AP 区。
	TranslationServer.set_locale("zh_CN")
	var hud_scene := load("res://ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn") as PackedScene
	var hud := hud_scene.instantiate() as Control
	root.add_child(hud)
	await process_frame
	var snap := _make_hud_ap_snapshot(3, 5, 30.0, 40, 1, {"active": true, "cost": 2, "current_ap": 3, "max_ap": 5, "paid": 2, "restored": 1, "remaining": 2, "can_afford": true})
	hud.call("display_state", snap)
	_check(String(hud.get("action_point_preview_label").text).contains("3 -> 2") and String(hud.get("action_point_value_label").text) == "3 / 5" and String(hud.get("resource_values_label").text).contains("费用 2") and String(hud.get("resource_values_label").text).contains("2/5"), "HUD 使用 combat.csv 中文键渲染 AP 悬停预览与数值")

	# 隔离英文夹具验证非空英文优先、切回中文与 HUD 布局不重叠。
	loc.unregister_translations()
	loc = LocalizationScript.new()
	var en_csv := _root_dir.path_join("combat_en_fixture.csv")
	_write_file(en_csv, FileAccess.get_file_as_string(COMBAT_CSV_PATH).replace("combat.ap.name,行动力,", "combat.ap.name,行动力,Action Points").replace("combat.ap.preview_insufficient,行动力不足 · 需 {cost},", "combat.ap.preview_insufficient,行动力不足 · 需 {cost},Low AP: need {cost}"))
	var en_errs: Array[String] = loc.load_from_csv(en_csv)
	_check(en_errs.is_empty() and bool(loc.register_translations().get("ok", false)), "隔离 combat 英文夹具加载并注册成功")

	TranslationServer.set_locale("en")
	snap["ap_preview"] = {"active": true, "cost": 4, "current_ap": 1, "max_ap": 5, "paid": 0, "restored": 0, "remaining": 1, "can_afford": false}
	snap["action_points"] = {"current": 1, "max": 5, "progress": 10.0, "interval": 40, "amount": 1}
	hud.call("display_state", snap)
	_check(String(hud.get("action_point_title_label").text) == "Action Points" and String(hud.get("action_point_preview_label").text) == "Low AP: need 4", "locale=en 时非空英文优先生效且 HUD 文本同步刷新")

	# 布局边界：AP 标题/数值/预览/恢复条互不重叠，也不与右侧行动按钮重叠，且位于手牌区下方。
	var title_lbl: Label = hud.get("action_point_title_label")
	var value_lbl: Label = hud.get("action_point_value_label")
	var preview_lbl: Label = hud.get("action_point_preview_label")
	var bar: ProgressBar = hud.get("recovery_bar")
	var draw_btn: Button = hud.get("draw_button")
	var rects_ok := true
	if title_lbl.get_global_rect().end.x > value_lbl.get_global_rect().position.x + 1.0:
		rects_ok = false
	if value_lbl.get_global_rect().end.x > preview_lbl.get_global_rect().position.x + 1.0:
		rects_ok = false
	if preview_lbl.get_global_rect().end.x > draw_btn.get_global_rect().position.x + 1.0:
		rects_ok = false
	if bar.visible and bar.get_global_rect().end.y > hud.get_global_rect().end.y + 1.0:
		rects_ok = false
	_check(rects_ok, "HUD 英文文本下 AP 标题/数值/预览互不重叠且不遮挡行动按钮、恢复条在窗口内")

	TranslationServer.set_locale("zh_CN")
	hud.call("display_state", snap)
	_check(String(hud.get("action_point_preview_label").text).contains("行动力不足"), "切回 zh_CN 后 HUD 立即恢复简体中文不足提示")

	hud.queue_free()
	await process_frame
	loc.unregister_translations()
	TranslationServer.set_locale(orig_locale)
	_check(TranslationServer.get_translations().size() == base_trans and String(TranslationServer.translate(StringName("card.quick_slash.name"))) == "快砍", "注销 combat 测试翻译后 Translation 数量回到基线且生产卡牌语言表完整")


func _make_hud_ap_snapshot(cur: int, mx: int, progress: float, interval: int, amount: int, preview: Dictionary) -> Dictionary:
	return {
		"player": {"hp": 85.0, "max_hp": 100.0, "entity_id": "player"},
		"enemies": [],
		"piles": {"hand": 5, "limit": 5, "draw": 10, "discard": 0},
		"action_points": {"current": cur, "max": mx, "progress": progress, "interval": interval, "amount": amount, "infinite": false, "session_active": true},
		"ap_preview": preview,
		"current_time": 0,
		"future_actions": [],
		"preview_action_ids": [],
		"scheduled_actions": [],
		"input_allowed": true,
		"is_advancing": false,
		"has_pending_action": false,
		"battle_ended": false,
		"quick_slots": [],
		"consumable_window_open": false,
	}
