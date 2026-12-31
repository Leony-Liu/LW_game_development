# LW_game_development

第一人称程序生成远征、逻辑时间轴战斗与“武器即牌组”构筑。当前要验证玩家能否通过整备、远征、回收、生产改变下一次出征的选择。

**产品目标**　最终面向 Steam 商业发行，试玩版是阶段性交付。计划支持 Steam 创意工坊。设计内容与存档接口时须考虑第三方内容的身份、引用、冲突、缺失与版本变化。平台接入和具体可修改范围尚未定案。

## 接手项目

1. 先读 [AGENTS.md](../AGENTS.md) 和本页。检查 `git status -sb`、`git log -1 --oneline`，核对未提交和未跟踪文件。没有仓库访问能力时声明信息边界。
2. 按任务查 [实现规范](CODE_STANDARDS.md)、[系统登记](SYSTEM_REGISTRY.md)、[代码导航](CODEMAP.md) 和 [架构](ARCHITECTURE.md)，核对实际源码与调用方。架构文档仍冻结，近期接口优先查系统登记及 Entry。
3. [主设计](GAME_DESIGN.md) 管规则与适用版本，参数和算例见 [远征与基地](DESIGN_EXPEDITION.md)、[战斗与敌人](DESIGN_COMBAT.md)、[武器与卡牌](DESIGN_CARDS.md)。保留各条的确认状态，算例不能直接用于正式配置。
4. [UI 设计与动效](UI_DESIGN.md) 维护视觉方向、交互反馈、样板试验与验收标准。按负责人反馈迭代，区分已确认规则与试验参数。
5. [视觉设计与渲染](VISUAL_DESIGN.md) 维护 Low Poly 三维场景、光照、提灯与画面验收。远征探索已试装二维左手持灯，三维灯体保留作对照。敌人与物品广告牌仍为后续方向。

需要追溯取舍或遇到旧方案时，按主题查[项目决策沿革](DECISIONS.md)。无需通读，当前规则以对应专题文档为准。

## 当前交接

| 项目 | 当前值 |
| --- | --- |
| 目标 | 开发版以机制实现为主。先让玩家能整备、远征、带回战利品、分解、生产并再次出征，验证基地投入能否改变下一次行动。模型与图片可占位，功能 UI 随机制交付。 |
| 状态及授权 | M01-A 多格地图与 M01-B 实例距离遇敌已按批准范围实施，待负责人实机验收。远征调试构建按 Esc 下方的反引号键打开「开发修改器」，用两级下拉框选择场景渲染、第一人称、玩家、探索、战斗或界面。「界面 → 文字样式」可调整字重、亮字阴影与反白字色，基地和远征共用独立文字预设。「界面 → 体力条外观」调整远征体力条。「探索 → 移动与体力」可在空闲探索时调整行走和跑步速度、探索体力格数、奔跑消耗、恢复速度、两种恢复延迟与每次起跑的门槛，点击保存后独立写入 `user://movement_tuning.cfg`。战斗 UI 调整（V05-A）已按批准范围实施并在 R02 同步为单一行动力布局：七个布局二级页共 51 项表现参数（玩家整体/血条、AP 菱形与恢复条、敌人血条与意图图标、手牌大小/间隔/预留/偏移、三个独立按钮、快捷栏、两类提示框宽度与偏移），支持滑块/数值输入、单项/分组/全部恢复默认、实际手牌指标只读显示和独立预设 `user://debug/combat_ui_tuning.cfg`（版本 1）手动存读；不自动加载预设，同次远征跨战斗保留、退出远征清空，战斗中暂停下实时预览且不修改玩法数值或结算。隔离专项 `CombatUITuningTest` 227/0、真实 Forward+ 窗口检查 39/0（含 5 种物理分辨率与截图目检），`ExpeditionLootTest` 902/0、`M01MapEncounterTest` 77407/0；正式默认布局尚未固化，待负责人在实际画面调参后另行批准固化，玩家体验待实机验收。「玩家」下的基础属性与随身资源仅限空闲探索，可设生命、回满、设置或增加随身魂。「探索 → 遇敌距离」仅限空闲探索，滑块或输入框可调整预警和战斗触发半径（0.1～50 米，步长 0.05 米，预警不得小于触发）。显示缓冲距离和直线匀速步行、冲刺时间估算。预警随调整刷新，恢复探索后判定战斗。恢复默认读取当前蓝图，退出远征清空覆盖。隔离 Forward+ 专项 43 项通过。战斗修改支持玩家无敌、敌人无敌、秒杀、无限行动力（R02 已合并原无限体力/无限法力：实付 0、不改真实余额）及一键关闭。「战斗」下拉另新增「行动力」「手牌与行动」调参页与「行动力布局」页，独立参数预设为 `user://combat_tuning.cfg`（手动存读、不自动加载）。敌人无敌与秒杀互斥，动作间隔可在 0～1 秒实时调整。双帧持剑、前置命中与后摇打断已试装，隔离 ExpeditionLootTest 902 项通过，待实机验收。战斗中可切换，关窗后跨战斗有效，退出远征清空。已产生的数值与结算结果不回滚，开关不写入预设。隔离 Forward+ 修改器检查 73 项通过，手动体验待验收。Forward+ 漫画后处理已接入，兼容旧版 24、49 项预设，保存时升级至 66 项。隔离 Forward+ 手部检查 19 项通过，负责人已接受[二维左手持灯混色版外观](VISUAL_DESIGN.md#12-第一人称手部素材已确认原则)，整体后处理画面和正式参数待验收，操作见 [视觉设计 §3.4](VISUAL_DESIGN.md#34-远征开发修改器)。第 01–04 批、05A、05B、05C 与 05D 已实施。05C 基地医疗台通过技术验收；05D 远征临时医疗设施与补给已按批准范围实施并通过隔离回归与真实 Forward+ 窗口验证（独立复跑结果见下方「05D 远征临时医疗设施与补给技术验证」），尚未获负责人实机验收。原背包与共享导航已获接受，新增基地消耗品界面待负责人实机验收，七张白色费用卡面已检查原尺寸渲染。负责人已批准 V01～V03，V01、V02 已通过技术验收，V03 已完成光源移位与初始化修复并获画面接受。U02 已按批准的统一 F 与最近目标规则接入共享提示；U02 后续已批准的三项体验优化（`PlayerHandDeck.hand_scale_ratio = 0.9`、拾取提示移除 `Details` 仅留名称与 F 操作/简短失败原因、`BattleManager` 按 `action_transition_delay` 设置连续排期行动间隔，默认 0.5 秒）已实施并完成隔离运行验证；CombatHUD 初始化时序修复、行动间隔默认配置统一（脚本与独立场景默认 0.5 秒、远征场景 0.5 秒）及战斗 HUD 初始化失败安全保护（失败隐藏战斗 UI、锁定输入、拒绝启动与表现开放、UI 层默认隐藏）也已实施并通过隔离运行与异常注入验证，均未获负责人实机体验接受。文字风格统一 V05-B1 样例已获负责人实机验收通过并定为正式视觉基准（B1 节点最终样式、阴影方向/色与 7 个 `Ink*` Variation 保留）；V05-B2 全局文字风格统一已按负责人批准范围实施：`GlobalTheme` 默认 Label 接入 Bold 白字纯黑左下硬阴影 `(-2,2)` 与 0 描边（`default_font_size` 保持 22，`project.godot` 未改，项目无 48+ 字号故未建 `InkHeavyTitle/Display`）；新增无全局状态的静态辅助 `UI/InkTextStyle.gd`（动态 Label/LabelSettings 及 Button、CheckButton、LineEdit、SpinBox、TabBar 局部覆盖适配，`remove_style_adapter` 可逆，无 Autoload、无每帧扫描，覆盖层为不拦截输入的子节点随父释放），接入主菜单、基地全部面板与确认弹窗、远征提示/转存/工作台/结算三面板、战斗抽弃牌/推进按钮与既有 B1 动态文字（`Card_Logic.gd`/`Card.tscn`/`InteractionPrompt` 无需改）、开发修改器四类页与 V05-A 51 项参数文字。保留功能色与选中反显深字；为在黑硬阴影上可读，旧暗橄榄按钮 hover/focus 色映射为亮暖金、深青保存字转白、旧暗灰禁用色转半透明 55% 白（同步阴影透明度），亮色局部状态色（如 `0.84` 灰白未选标签、交换金、青色按压色、`0.74` 禁用灰）原样保留。执行方验证：隔离无头 `InkTextStyleTest` 258/0 且 0 `SCRIPT ERROR`，真实 Forward+ 窗口探针 268/0（66 张截图已目检覆盖 15 类界面、1280×720/1920×1080/2560×1440/1280×960 物理窗口按项目原拉伸核对、亮底像素方向、LineEdit 真实剪贴板/中文/焦点切换、SpinBox 加减点击/滚轮/前后缀格式化、TabBar 滚动/悬浮/选中、卡面缩放 0.7/0.9/1.0/1.2、V05-A 51 项联动与恢复默认、真实遇敌胜利与真实鼠标点击结算确认返回探索；截图目检后已清理）；持久回归 `CombatUITuningTest` 227/0、`ExpeditionLootTest` 902/0、`WarehouseTest` 504/0、`PlayerLoadoutTest` 682/0、`ContentCatalogTest` 205/0、`M01MapEncounterTest` 77419/0；默认存档与 `render_tuning.cfg`/`combat_ui_tuning.cfg` 前后哈希/集合未变，测试进程全部退出。V05-B2 全局文字效果已由负责人实机检查并验收通过（V05-B1 亦已验收）。V05-C 基地漫画渲染接入与 V05-D 基地二维第一人称手部接入已按批准范围实施：新增场景局部组件 `Scripts/WorldVisual.gd`（`class_name WorldVisual`）持有当前场景唯一 `RenderTuning`，基地与远征共用 Toon/描边/色阶/色彩后处理及 17 项手部运动算法，正式视觉初始化与调试修改器界面解耦；基地启用独立 `BaseEnvironment` 副本、5 项基地主光参数、独立预设 `user://debug/base_render_tuning.cfg`（Version 1，69 项，`profile="base"`，与远征 v3 66 项预设完全隔离）及仅含左手/无右手剑的二维手部，基地全部设施/背包/消耗品/出征确认模态隐藏左手并互斥修改器，修改器打开时保留左手用于观察。执行方验证：持久专项 `BaseVisualIntegrationTest` 隔离无头 359/0、真实 Forward+ 窗口 360/0（含一次真实确认出征→距离遇敌→右手持剑与攻击→胜利→L 返回基地及共 3 轮场景往返、无修改器实例运行），Forward+ 多分辨率（1280×720/1600×900/1920×1080/2560×1440/1280×960 实际窗口截图）与场景/手部/修改器截图已目检；真实 Windows release 模板导出包（`OS.is_debug_build()=false`）验证无 RuntimeTuner 时基地/远征漫画后处理、Toon 与左手仍运行、忽略磁盘调试预设、反引号无效并截图目检通过；`CombatUITuningTest` 227/0、`InkTextStyleTest` 258/0、`WarehouseTest` 504/0、`PlayerLoadoutTest` 682/0、`ContentCatalogTest` 205/0、`M01MapEncounterTest` 77419/0、`ExpeditionLootTest` 复跑 902/0（单次 836/1 为文档已记录的 3407 行 `time_cost=5` 既有偶发）。**V05-C/D 尚未获负责人实机验收**，正式基地亮度/雾效/色彩与手部参数待负责人在基地修改器调参确认；V05 当时导出包静态库为空，当前 PCK 验证见 R01，正式视觉参数未固化、不改 `export_presets.cfg`。第 06 批（06A 武器架数据与换装、06B 武器架双栏界面与双牌组整合、06C 远征入口与出征配置整合）已按批准范围实施，隔离回归与真实 Forward+ 多分辨率窗口验证结果见下方「验证边界」第 06 批条目，尚未获负责人实机体验验收；第 07 批未获执行授权。**UI01 枯笔暗金 UI 渲染管线与全项目视觉统一（UI01-A/B/C）已按负责人批准提案完整实施**：新增 3 个共享 CanvasItem Shader、共享 NoiseTexture2D、14 个共享材质（13 规定 + 专用 `panel_selected.tres`）、`InkBrassVisual` / `InkBrassSkin` 表现组件、独立样板场景与 `ink_brass_render_test` 专项，并通过局部安装接入 12 个普通界面脚本与战斗 HUD、QuickSlotView、WeightBar、探索体力条、F 提示等特殊控件；未改文字体系、玩法逻辑、存档格式、`project.godot`、`GlobalTheme.tres`、`InkTextStyle.gd` 或 V05-A 51 项布局参数。负责人未提交的 `GlobalTheme.tres` 与 `Card.tscn` 字体改动原样保留。执行方实测（均经 `tools/godot_cli.ps1` 隔离环境，`GODOT_MCP_RUNTIME=0`）：无头 `ink_brass_render_test` 132/0、`WarehouseTest` 583/0、`ExpeditionLootTest` 1901/0、`BaseVisualIntegrationTest` 365/0、`CombatUITuningTest` 276/0、`CombatActionPointTest` 260/0、`ExplorationStaminaTest` 124/0（均退出码 0、0 `SCRIPT ERROR`）；`InkTextStyleTest` 无头 270/4、Forward+ 271/4 仅含与实施前基线完全一致的 4 项 B1 卡面字体断言失败（源于上述既有字体未提交改动，实施前实测基线即为 270/4）；真实 Forward+ 窗口 `ink_brass_render_test` GPU 像素 144/0、`CombatUITuningTest` 276/0、`ExplorationStaminaTest` 124/0、`BaseVisualIntegrationTest` 366/0（均退出码 0），默认主场景 Forward+ 启动 120 帧退出码 0 且 stderr 0 行。独立预览与真实 Base/远征/真实遇敌/真实胜利结算在 1280×720、1600×900、1920×1080、2560×1440、1280×960 五种物理窗口均实测尺寸正确并截图目检（含暗/亮/暖灯/纹理背景），测试进程全部退出、9877 端口释放、默认存档与预设哈希未变，临时探针/截图已清理，预览场景与专项测试已作为正式交付物保留；规则与预设入口见 `Docs/UI_DESIGN.md` §1.6 与 `Docs/CODEMAP.md` UI01 条目 |
| 已知差距 | 第 11 批目标为库存消耗品与战利品共用承重。当前只计战利品，血针尚无克重，基地消耗品界面当前只显示件数与携带容量。安全箱新规则尚未实现。当前只有成功撤离会入库，死亡返回仍丢弃箱内战利品。第 04 批死亡测试记录仅说明旧行为。R02 已将战斗体力与法力合并为单一行动力 AP（仅单场状态、探索体力保持独立），尚待负责人实机体验验收。已确定敌人必掉实体物品、物资箱存取、落地重拾及首次带回鉴定。普通物资箱已提供首轮等权战利品及独立小型血针掉落，正式分来源权重、小油瓶与完整房间/开战检查点仍后置，仓库扩容消耗、武器分解、锻造台、死亡武器损失、魂长期结算与首次带回鉴定仍未实现，当前背包仍直接展示分解产出。普通游玩中的仓库库存目前由开发验证布局与隔离测试覆盖。第 06 批后武器架仍只有新档初始 `testweapon` 一把的常规来源（正式武器模板当前也仅 `testweapon` 3001 一种，多武器测试用其独立实例验证）；商店免费领取、武器丢弃/分解、首次远征解锁与第 08 批远征牌组/武器成长写回仍未接入；武器模板无图标字段故武器架用文字列表 |
| 待验证 | 第 06 批武器架左右分栏与白墨层级、「已装备」与当前选中区分、同型号编号可读性、拖动与右键移牌及满 20 失败提示、换装后编号稳定性、满架换装、空武器说明文案、出征确认摘要与阻止原因/重试手感、关闭后第一人称控制与左手持灯恢复均待负责人实机验收（执行方已在四种物理分辨率 Forward+ 窗口检查通过）。05D 医疗设施模型辨识度、F 提示、面板排版与文字、选中框/批量制作/领取手感、免费补给四态、遮罩下左手持灯与关闭恢复均待负责人实机验收（执行方已在 1280×720、1920×1080、2560×1440、1280×960 真实 Forward+ 窗口目检通过）。远征玩家菜单及工作台的半透明遮罩与持灯保留、遇敌换手、致死收剑和预警填充已接入，待实机验收。M01 优先检查开门观察、步行与冲刺时的预警提前量、触发节奏和多格房接缝，详见下方 M01 验收。基地医疗台实机操作与完整 PCK。远征探索与战斗四槽的实机操作、选牌窗口提示、共享冷却可读性与战后补槽体验。基地仓库单件与批量存取、Tab 四槽的实际鼠标拖放与点击替代操作、全装备后详情及反馈可读性，见[基地消耗品 UI](UI_DESIGN.md)。手牌缩小 10% 后的视觉占比、多手牌数观感、悬停/点击/弃牌手感；快速连打、敌人插入与动作间隔的实机手感；修复后远征探索到战斗再恢复的实机视觉与操作手感；精简拾取提示在密集物品、亮墙/暗处/火光前的可读性与最近目标切换、满载短反馈。原有背墙门洞对比、灯体遮挡、开门移动、完整战斗视觉表现、发布构建、转存拖放与真实鼠标拖拽检查仍保留。V05-B2 全局文字效果已获负责人实机视觉验收通过（原生 Window 标题栏与 LineEdit 编辑态原生文字等既有边界规则不变）。V05-C/D 待负责人实机验收：基地漫画亮度/暗墙可读性、雾效与后处理参数、二维左手构图与灯芯火焰位置、设施窗口遮挡和关闭恢复手感，以及独立 Windows 发布包完整出征流程复验。UI01 枯笔暗金尚待负责人实机审美与手感验收：枯笔笔触侵蚀强度、三段残环宽度/断口、按钮四态与暖黄铜选中底衬明暗、深字反显适配、血条骨白锋线/受损缓冲、槽位图标侵蚀与锁定划痕、体力分段首轮配色、Tooltip/面板断角在多背景下的整体观感；UI-001 具体数值目前均为首轮试验值，导出发布包未在本轮重新导出验证（源码运行态已验证） |
| 下一步 | 先验收 M01-A+B 的画面与操作，以及 V05-C 基地漫画渲染、V05-D 基地二维左手与提灯/模态/修改器实机表现（负责人可用基地反引号修改器调整并确认基地正式亮度、雾效、色彩和手部构图参数，确认后再另行批准固化默认值）。八处设施已完成源码盘点，见下方[建议批次](#基地设施建议批次)。第 05 批当前仅做治疗道具，已确认四槽单件、战斗中不可补充、仅选牌窗口瞬时使用及按道具配置冷却时长。共享治疗冷却、携带、配方和结算暂定规则见主设计第 51 节及远征与基地参数；05D 首轮固定 1 个医疗设施、独立单格安全普通房、与工作台分房、批量/最大制作与满包保留等新增确认细节已同步第 50 节与第 50～51 节参数。05D 远征临时医疗设施与补给已按批准范围实施并通过技术验证（每图 1 处独立单格安全普通房、免费补给首次生成一次判定与满包保留、三档血针魂批量/最大制作原子入未装备池、F/模态/探索与战斗及撤离/死亡结算联动），尚未获负责人实机体验验收。E01 探索体力、底部分段条及移动修改器已接入，待负责人实机检查消耗节奏、耗尽反馈与自动再起跑。E02 已接入本局击杀获魂解锁升降梯，待负责人体验撤离节奏和三处提示。普通钱包收入不计进度，消费不回退，撤离不收费；剩余魂写回仍在第 08 批。E03 已移除石堆并接入沿墙宝箱实体，待体验密度、通行和辨识度。体力条调整页及随起跑门槛变化的分隔线待体验。E04 已接入普通箱首开掉落、双栏存取、部分取出与血针领取，待负责人体验密度、承重取舍与交互。调参见 [CODEMAP](CODEMAP.md) 的 E04。小油瓶等燃料系统。第 06 批武器架与远征入口已实施并通过技术与 Forward+ 多分辨率验证，待负责人实机验收；R02（统一行动力 AP、卡牌分类/标签、战斗 HUD 与修改器调参）已实施并通过隔离回归、Forward+ 窗口与导出验证，待负责人实机验收；下一步先规划 R03，R03 尚未获得执行授权，R02～R06 完成后再进入第 07 批，第 07 批尚未获得执行授权。生态与环境互动奖励后续设计，不将特殊材料表或 Boss 门槛作为当前前置条件。吸血流派后置。U02 及后续优化仍待实机体验，V05～V07 与单独的 U03 改版不再阻挡设施开发。ARCHITECTURE.md 除卡牌/静态卡牌库段落（R01）与直接涉及 R02 战斗资源/AP/结算/布局/调参的段落经明确授权局部更新外，其余部分仍按原冻结边界保留；其余冻结项待解冻后核对旧 RoomEntryArea、_on_door_opened、clear_enemies、RoomData.enemy_id 及灯光挂载、交互、战斗初始化与间隔描述。当前查 SYSTEM_REGISTRY.md、CODEMAP.md 和源码。 |
| 完成条件 | 牌组开关不改变世界环境，初始房可辨出踏板、储物箱与门洞，提灯本体和照明一致，普通房、基地与远征循环无新增回归；手牌缩放后交互区域与显示一致、独立行动表现不重叠且间隔清晰、拾取提示仅留必要信息且失败原因可读。实际画面、节奏手感与视觉体验须经负责人实机接受 |

本表只保留当前工作。移交时原位替换受影响的行，进行中的任务写清已批准范围、涉及路径、已有证据及未验证项。仅在状态发生变化时更新，不累积任务历史。表格本身不能授予实施权限。

## R01 卡牌 CSV 数据库与本地化基础（已实施，待负责人实机验收）

- **状态与授权边界**：R01（卡牌 CSV 数据库、内存 Resource 构建、本地化基础、动态描述）已按负责人批准范围实施；`R02`（行动力 AP、攻击/防御/功能分类等）已另行获批并实施（见下方 R02 小节）。R03～R06、第 07 批与 G01 均未获得执行授权，预留 CSV 列名与占位参数名不代表玩法已落地。
- **正式 CSV 编辑入口（唯一来源）**：`Data/Cards/cards.csv`（基础表，R02 起表头 `id,key,editor_name_zh,category,tags,action_cost,damage,time_cost,priority`）、`Data/Cards/card_effects.csv`（效果表）、`Data/Localization/cards.csv`（语言表 `key,zh_CN,en`）。三张表均为 `importer="keep"`，UTF-8（兼容 UTF-8 BOM、CRLF/LF）。在 Excel/WPS 编辑后须另存为「**CSV UTF-8（逗号分隔）**」而非默认 ANSI/GBK。完整字段、枚举映射、效果白名单与占位符说明见 [DESIGN_CARDS.md](DESIGN_CARDS.md)。
- **启动加载行为**：`AllCardData`（Autoload，位于 `ContentCatalog` 后、`AllWeaponData` 与 `PlayerLoadoutSystem` 前）在 `_ready()` 同步由 `CardContentLoader` 读取三表并完整校验，在内存构建 `CardData`/`CardEffect`（`resource_path` 为空，不写磁盘 `.tres`），随后注册本组件拥有的 `Translation` 到 `TranslationServer`，全部成功后一次性同步替换稳定 `card_database` 字典内容并置 `initialization_succeeded = true`。失败时不部分发布、不混入也不回退 `Scripts/CardData/Cards/` 旧七张 `.tres`（旧文件原位保留仅供测试对照）、`get_cards()` 不重试；隔离重载失败保留旧有效库与旧翻译。`AllWeaponData` 要求 `AllCardData.initialization_succeeded` 且武器起始引用卡牌缺失时校验失败，`PlayerLoadoutSystem` 在卡牌库或武器库未就绪时不创建 Manager。`CardData` 新增 `content_key`/`name_key`/`description_key`，`name`/`description` 由简中语言表派生作兼容字段；翻译键统一按 `card.<key>.name` / `card.<key>.description` 推导。`project.godot` 仅新增 `internationalization/locale/fallback="zh_CN"`，保留 `locale/test="en"`，英文空字段/缺键与未支持语言通过原生 `tr()` 回退简体中文；已显示卡牌经 `NOTIFICATION_TRANSLATION_CHANGED` 自动刷新。`Card_Logic.gd` 已去掉 `replace("，", "，\n")` 等中文片段硬断行，改用 Label 原有 `autowrap_mode` 与完整翻译句。
- **开发测试包外部完整数据集**：仅调试构建接受用户参数 `-- --card-data-root=<数据集目录>`（例如 `.\tools\godot_cli.ps1 --path . -- --card-data-root=D:\card_test_data` 或 `Ergatoxin.exe -- --card-data-root=D:\card_test_data`）。目录下必须完整存在 `Cards/cards.csv`、`Cards/card_effects.csv`、`Localization/cards.csv`；缺失或非法即明确失败，不与包内文件拼接。Release 构建忽略该参数并告警，始终读 `res://Data`。
- **R01 实际验证结果**（均串行经 `tools/godot_cli.ps1` 隔离环境，除注明外退出码 0、`SCRIPT ERROR=0`）：
  - 无头：`CardContentTest` 228/0、`CardLocalizationTest` 84/0、`ContentCatalogTest` 205/0、`PlayerLoadoutTest` 833/0、`WarehouseTest` 583/0、`CombatUITuningTest` 229/0、`ExplorationStaminaTest` 120/0、`BaseVisualIntegrationTest` 无头 365/0、`M01MapEncounterTest` 8 阶段 153720/0。`ExpeditionLootTest` 首轮 `1379/1`（唯一失败为下文已记录的 `真实左键点击手牌出牌` 随机牌型既有偶发，当前测试文件第 3614 行，首次结果保留），同代码独立复跑 `1901/0`、退出码 0。收尾复测（无头）为 `InkTextStyleTest` 269/0、`CardContentTest` 228/0、`CardLocalizationTest` 89/0、`BaseVisualIntegrationTest` 365/0。主题默认字号 32，卡牌使用平方塞北体，名称/费用/描述字号 50/52/30。前次执行报告披露曾误写玩家主档，已恢复主档，旧备份被覆盖。收尾验证仅使用隔离目录及独立槽。
  - 真实窗口（Forward+，非无头）：探针 `UI_WINDOW_RESULT checks=446 failures=0`、退出码 0、零 `SCRIPT ERROR` 与零 `ERROR:` 行，覆盖 1280×720 与 1920×1080 物理窗口的基地武器架、实战 20/备用 10 牌组、真实 GUI 拖拽预览、反白选中行单层黑字（深字色、阴影 alpha=0、描边 0）、基地与远征 Tab 只读牌组、远征工作台三张候选、真实战斗手牌、中文动态描述、动态伤害 Buff 刷新（与 `create_action` 同源）、`1.5→50%` 百分比、隔离英文长文案、语言切换自动刷新与切回中文，14+ 张截图目检后按临时产物规则清理。
  - 导出包：在隔离 APPDATA 下真实 Windows 模板导出 `--export-pack`、`--export-debug`、`--export-release` 均成功（exit 0），原始三张 CSV 均打入 PCK，无自动翻译资源导入。pack-only PCK、Debug 包、Release 包运行时均实测从 PCK 加载 7 张内存 `CardData`、中文及英文空字段中文回退正确；Debug 导出包接受外部完整数据目录，Release 导出包忽略外部目录参数。导出验证临时修改了导出时的 `run/main_scene` 指向临时探针场景，导出后已恢复原 `project.godot` 字节并核对哈希一致，临时探针已删除。
- **已知边界与待验收项**：收尾使用 `--export-pack` 与 `--main-pack` 验证真实 PCK 内的 .tres.remap，加载 7 张牌、1 把武器 3001（20 实战、10 备用），隔离新档经 GameManager 进入基地再出征至 EXPLORE。修复后未复验独立 Windows 可执行文件的完整流程。预览数值边界：战斗内单卡动态伤害与 `RuntimeCard.create_action` 同源（含单卡本地 damage Buff），不提前包含其他牌授予 `BattleManager._pending_next_attack_buffs` 的全局下一击增伤（结算时统一计算）。`1002 迅跃斩` 文案「伤害提升10%」与实际零增伤效果的历史差异按指令保留未改，留 R05。长文按卡面可用空间自动缩小，切回短文恢复字号。Forward+ 1280×720、1920×1080 的 CardLocalizationTest 均为 89/0；卡面正式英文文案与布局参数待负责人后续定稿验收。七张过渡卡牌中文实机观感、改 CSV 重启手感与后续 R02 规划确认待负责人体验。（注：以上 R01 验证数字为 R01 收尾历史记录，R02 当前实测结果见下方 R02 小节。）

## R02 单一行动力、卡牌分类、战斗 HUD 与修改器重构（已实施，待负责人实机验收）

- **完成范围与双资源替换范围**：已按负责人批准的 R02A～R02E 完整实施。正式战斗不再使用体力/法力双资源：`EntityData`、`EntityManager`（唯一 AP 余额与恢复进度权威）、`BattleManager`、`ExpeditionManager`（含 `ExpeditionSystem.tscn` 6 个旧 `player_*stamina*`/`player_*mana*` 初始化导出属性移除）、`RuntimeCard`（`get_resource_type()` 恒返回 `"action_points"`，`get_resource_cost()` 读 `action_cost` 并应用合法费用 Buff 且非负）、`CombatHUD`（原 `StaminaPips`/`ManaPips` 统一为 `ActionPointPips`）、`CombatUILayout`/`CombatUITuning` 与 `RuntimeTuner` 均已切换；`E_cost.gd`、`CardTextFormatter`、`Card_Logic`、`BattleSaveModule` 同步适配。`EntityManager.can_player_afford(cost: int)` / `consume_player_resource(cost) -> PaymentResult`（含 `paid_amount` 实付记录）统一支付；无限行动力开关合并为「无限行动力」（`_debug_flags["action_points"]`，实付 0 不改真实余额、不自动回满、不绕输入锁与其他条件，仅 debug 构建且不写预设/存档）。
- **卡牌主分类、标签与 CSV**：`CardData.CardType` 为 `ATTACK / DEFENSE / UTILITY`（中文「攻击/防御/功能」），分类与支付资源完全解耦；`tags: Array[StringName]` 支持 14 个批准标签中英文输入与 `|` 分隔（去外围空白、允许空标签、拒绝未知/归一化重复/空片段、模板间数组隔离），`has_tag(tag)` 查询；`action_cost` 为非负 int32 整数。正式 `Data/Cards/cards.csv` 新表头为 `id,key,editor_name_zh,category,tags,action_cost,damage,time_cost,priority`；旧 `card_type`/`stamina_cost`/`mana_cost` 表头明确拒绝并提示升级，新旧混用按冲突拒绝。旧 `Attack→ATTACK`、`Skill/Power→UTILITY` 仅作显式语义映射（旧 `.tres` 原位保留供显式对照，绝不把旧枚举整数直接强转新枚举）。七张过渡牌保留 ID、`key`、优先级、耗时、伤害、实例身份与既有增伤效果：1001 ATTACK 2 AP、1002 ATTACK 1 AP、1003 ATTACK 2 AP、1004 ATTACK 1 AP、1005 ATTACK 1 AP、2001 UTILITY 1 AP、2002 UTILITY 2 AP（完整标签表见 DESIGN_CARDS）。新增战斗语言表 `Data/Localization/combat.csv`（`key,zh_CN,en`，英文空回退简中）由 `BattleManager` 生命周期注册/注销，外部仅三表（无 `combat.csv`）数据包契约不变。
- **AP 恢复、统一结算与手牌**：`CombatTuning.gd`（`RefCounted` 内部配置对象，非 System/Manager/Autoload）集中管理 10 项参数默认值、修改器范围与跨字段校验（默认初始/最大 AP 5/5、间隔 40、恢复量 1、补牌费 1、弃牌费 0、等待费 0、等待耗时 10、初始手牌 5、手牌上限 5）。恢复只随 `Timeline.time_advanced` 推进的实际逻辑时间累计，纯函数 `EntityManager.compute_action_recovery` 同时供实际结算与悬停预览；未满保留余量、满额清空进度且不积蓄、溢出舍弃、分段与一次推进一致，不按现实帧/动画/暂停时间恢复。出牌在 `_action_settlement_active` 重入锁内先扣 AP 再提交，提交失败回滚已扣 AP；拒绝时不扣费/不动牌堆/不推时间/不耗下一击增伤/恢复卡牌 IDLE 并给短暂不足反馈。主动补牌仅在成功抽到至少 1 张时扣一次 `draw_cost`、0 耗时；主动弃牌链改为 `PlayerHandDeck.card_discard_requested → CardManager.card_discard_requested` 转发 → `BattleManager.request_discard_card` 裁决与扣一次 `discard_cost` 后由 `CardManager` 移动（正常出牌入弃牌堆、战斗结束清理、取消/空白退出均不扣费，通用 `card_discarded` 不用于扣费）；主动等待读 `wait_cost`/`wait_time`，当 `wait_cost>0` 且 AP 不足时自动执行实付 0 的免费基础等待（仍推进 `wait_time`、敌人行动与自然恢复，不绕输入锁）。`initial_hand_size` 与 `hand_limit` 独立，调低上限不删除现有手牌。
- **战斗 HUD、预览与修改器入口**：`CombatHUD` 显示白色实心菱形与低亮度空心菱形（旋转 45° Panel 几何绘制，因平方塞北体无 `◆`/`◇`/`→` 字形）、`当前 / 上限` 数值（跟随菱形右缘）与细白 `RecoveryBar`（菱形正下方居中，满额或恢复量为 0 时隐藏，不随现实时间增长），支持最大 AP 1～30 即时增删与自适应缩放；`ActionPointPips` 用普通 `Control` 手排槽位避免容器最小宽度撑破缩放。悬停显示紧凑预览（如 `3 -> 2  [-2/+1]`）及血量条下方 `费用 / 恢复 / 余量` 明细，覆盖离开/出牌/弃牌模式/参数或费用变化/战斗结束或中止等清除路径；AP 不足显示短暂红字反馈。修改器仍为双下拉导航：「战斗」→「战斗修改」（无限行动力）/「行动力」（`_build_action_point_controls`）/「手牌与行动」（`_build_hand_action_controls`）/「行动力布局」及其他既有页面；基地 `visual_only` 不开放。数据流为 `RuntimeTuner` 信号（`combat_tuning_requested`、`combat_ap_command_requested`）→ `ExpeditionManager` 门禁 → `BattleManager.apply_combat_tuning`/`set_current_action_points`/`refill_action_points`/`clear_action_points` → `EntityManager`/`CardManager` → `refresh_combat_tuning(snapshot)` 静默回显。独立参数预设 `user://combat_tuning.cfg` 手动存读/恢复默认、不自动加载；布局预设仍为 `user://debug/combat_ui_tuning.cfg`（旧 `stamina_*` 映射 `action_points_*`、忽略 `mana_*`、缺 `recovery_bar_*` 用默认、新旧同存优先有效新字段且非法新字段拒绝）。
- **新增测试入口**：`.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Expedition/CombatActionPointTest.gd`（输出 `COMBAT_AP_RESULT`，覆盖初始化/统一费用/自然恢复与 6.7 算例/补牌/弃牌/等待/手牌上限/修改器/悬停预览/重入与存档哈希守卫；`CombatTuning.gd` 与测试的 `.gd.uid` 已生成保留）。
- **R02 实际验证结果**（全部本次实跑，非沿用历史数字；串行经 `tools/godot_cli.ps1` 隔离环境，退出码均 0、`failures=0`、`SCRIPT ERROR=0`）：
  - 无头 12 项：`CombatActionPointTest` 260/0、`CardContentTest` 260/0、`CardLocalizationTest` 109/0、`ContentCatalogTest` 205/0、`CombatUITuningTest` 276/0、`ExpeditionLootTest` 1901/0、`ExplorationStaminaTest` 124/0、`InkTextStyleTest` 270/0、`PlayerLoadoutTest` 833/0、`WarehouseTest` 583/0、`BaseVisualIntegrationTest` 365/0、`M01MapEncounterTest` 8 阶段 153720/0。`ExpeditionLootTest` 左键出牌用例已改为优先选确定费用测试牌并备好 AP、保留真实 GUI 点击且收紧为精确耗时断言，本轮无偶发失败。
  - 真实 Forward+ 非无头窗口（`renderer=forward_plus`）：临时探针 `R02_WINDOW_RESULT checks=52 failures=0`、退出码 0、0 `SCRIPT ERROR`；覆盖 1280×720、1920×1080、2560×1440、1280×960 四种物理窗口，含 AP 5/3/0、max 1/10/20/30、恢复进度与比例折算、悬停攻击/功能牌、费用不足、补/弃/等待、修改器实时调当前/最大 AP 与间隔、手牌上限提高并超过 5 张正常操作、双下拉物理点击与滚轮、开关联动暂停恢复、无输入穿透、旧 stamina 预设经真实「读取布局」应用、`locale=en` 中文回退、长英文卡面自适应、真实击杀胜利面板点击确认返回 EXPLORE（探索体力不变、左手持灯火焰正常）；23 张截图已逐张目检。
  - 导出包验证：经 `tools/godot_cli.ps1` 在隔离 APPDATA 下 `--export-pack` 与 `--export-release` 均 exit 0。pack-only PCK 用 `--main-pack` 在移除工作区探针源文件后运行：主探针 30/0、外部 `--card-data-root` 三表接受 1/0，验证新 `cards.csv`、`card_effects.csv`、两份语言 CSV、7 张分类/AP 卡、武器 3001（20+10）、AP 5/5 初始化与 `combat.csv` 生效；独立 Windows Release EXE（`OS.is_debug_build()=false`）逐进程注入与包装器一致的隔离环境变量加内部 `user://` 守卫运行：主探针 34/0（含 `apply_combat_tuning`/`set_current_action_points`/无限 AP 拒绝、`combat_tuning.cfg` 不自动加载、新档→Base→EXPLORE、禁用 L 调试回基地与修改器未开），外部目录忽略 1/0。临时改 `project.godot` 的 `run/main_scene` 导出后已恢复原始字节（SHA256 `76780274…e70` 一致），`export_presets.cfg` 未改，临时探针已删除。
  - 存档与隔离守卫：真实玩家 `player_profile.json` 与 `.json.bak` SHA256 均为 `843821fe…5124`（前后一致未写），真实玩家目录无 `combat_tuning.cfg`；自动化测试均使用 PID/时间戳独占槽位与预设路径并带 `user://` 隔离守卫。
- **已知边界与未实施范围**：七张仍为过渡牌，正式 66 张待 R05 重做（未实施）；`1002 迅跃斩`「伤害提升10%」文案与实际零增伤差异保留至 R05。R03（武器锋利度/时间系数/格挡/闪避/强度/便携性结算）、R04（可组合效果与完整 Buff 重构）、R06 临时牌组/CSV 热重载、第 07 批与 G01 均未获授权未实施；标签当前不自动生成效果。战斗中途完整 Checkpoint 未接入，`BattleSaveModule` 仍未挂载，AP 不跨战斗保留也不写长期玩家档。非调试 Release 构建调参/当前 AP 修改/无限 AP 已实测关闭。正式战斗 UI 默认布局未再次固化（`action_points_x/y` 默认 0/0、`action_points_scale` 1、`action_points_gap` 10、`recovery_bar_*` 默认居中偏移与 360×6）；负责人实机体验、手感与布局固化验收由负责人本人完成，R03 尚未获得执行授权。

<details>
<summary><strong>第 04 批 · 正式战利品接入远征｜实施与验证摘要</strong></summary>

**实施结果**　按负责人批准范围完成三项提议与方案：

1. 取消六个黄金高脚杯的运行时生成。仅调试构建且 `ExpeditionManager.enable_test_loot_layout` 启用时，初始房按木材、铁、精钢、皮革、布料、混合产出分 6 列摆放 20 种正式战利品各一件；每张新地图至多一次，发布构建不生成。
2. 成功撤离不再兑换材料或黄金，只将转化储物箱内的完整物品按种类、件数并入基地仓库；材料只在基地手动分解后增加。随身物品在成功撤离时丢弃，死亡/调试返回不带回。
3. `player_profile` 模块保持 v2，保留既有库存、材料与 `prototype_gold` 兼容字段并不再新增黄金；未清档、未升级格式、未删除旧测试资源。

**第 04 批当时契约（按键与目标选择已由 U02 更新）**　完整 `StringName` 物品 ID 与远征内 `int` 实例 ID；重量按整数克；随身/储物箱/仓库分别 2/5/10 kg 开发初值。`ExpeditionLootContracts` 传递独立展示/预览/摆放数据；`ExpeditionLootCargo` 快照保留实例映射与按 ID 汇总件数；`WorldManager.get_active_loot_pickup()` 只读查询当前 F 目标，`_refresh_loot_preview()` 按目标与随身库存变化补全预览，E 目标仲裁不包含掉落点；`build_extraction_settlement()` 只携带箱内 `loot_quantities`；`PlayerLoadoutSystem.commit_extraction()` 经 `warehouse_calculator.merge_loot()` 校验后一次提交，允许合法超重。保存前失败走 `reject_extraction()` 保留全部物品与活动标记；保存后切场失败只重试返回，禁止重复结算。实现细节与导航见 `CODEMAP.md`，对外契约见 `SYSTEM_REGISTRY.md`。

**已执行验证**　隔离 CLI 环境复跑：内容目录 63/0、玩家档 89/0、仓库与分解 150/0、远征正式战利品端到端 407/0（`EXPEDITION_LOOT_RESULT checks=407 failures=0`，退出码 0）。端到端测试使用真实 `Base.tscn`/`ExpeditionSystem.tscn` 与隔离 `SaveManager`/`Manager`，覆盖 6 次真实远征：20 件布局与防重复、拾取预览与分解台产出对照、F/Tab/E 路由、2 kg 与 5 kg 满载拒绝、单件拖放与全部转存、README 3150 g 算例、写盘失败重试、保存后切场重试与旧事件、超重入库与分解解除、重载、Base 手动分解及再次出征、调试/死亡应用返回不带回。`Tests/PlayerLoadout/PlayerLoadoutTest.gd` 覆盖入库校验（未知引用、非正/非整数、计数上限与累加溢出、超重入库、旧材料与黄金保留）。

**未验/边界**　未做真机视觉与手感受检；单件拖放走面板拖放校验与信号路径而非 OS 鼠标手势；死亡只覆盖应用死亡确认返回路径，未打完整战斗败北；调试 L 直接验证 `GameManager.return_to_base()`；未验证发布构建导出包无测试掉落。Base 空背包由一次性探针确认，真实拖拽回调、摆放失败回滚与 Entry 失败注入未纳入持久回归；`merge_loot()` 的重量乘法溢出分支仅静态核对，底层溢出保护另由仓库回归覆盖。正式掉落来源、权重、平衡与后续设施不在本批。

**核对算例**　2 镶铁木盾 + 1 废弃铁锤入箱、3 木碗随身：撤离后仓库仅增 3 件 3150 g，材料与黄金不变；Base 分解后释放 3150 g，木材 +14、铁 +12。

</details>

## 当前实现与目标的差距

背包改版后，隔离远征回归 `EXPEDITION_LOOT_RESULT checks=416 failures=0`。已在真实远征初始房检查 1280×720、1920×1080 渲染。临时探针另测空状态、堆叠、满载、图标、视口鼠标事件与切页滚动恢复。未覆盖 OS 级鼠标操作，未代替负责人体验验收。上方第 04 批数字为当时的验证记录。

| 领域 | 现有路径与边界 |
| --- | --- |
| 基地 | [Base.gd](../BaseSystem/Scripts/Base.gd) 处理五设施最近目标与 F 交互：远征入口出征摘要确认与复核、武器架（原 `testcardeditor` 区域）多武器选择与换装及所选武器双牌组编辑、仓库战利品查看与消耗品存取、分解台面板、医疗台制作，以及 Tab 背包四槽管理与只读武器页。各模态互斥并恢复控制与鼠标；武器架、仓库与远征入口视觉手感待实机验收 |
| 远征 | World 与 Battle 交替运行，已有发现地图、工作台、魂钱包、牌组副本与战斗生命写回。选牌时可按 1～4 或点击四槽即时使用血针，治疗组按战斗逻辑时间共享冷却，战斗中不能补位。正式战利品已接通 Entry 定义注入、开发验证布局、拾取预览、储物箱转存和箱内撤离结算。远征工作台与基地卡牌工作台分开核对 |
| 物品 | 基地仓库按完整内容 ID 在 `warehouse_loot` 堆叠战利品并计算克重；远征随身与储物箱由 [ExpeditionLootCargo.gd](../Scripts/RefCounted/ExpeditionLootCargo.gd) 管理完整 ID、整数实例 ID 与独立承重；成功撤离只带回箱内战利品，未转存的随身战利品丢失。消耗品另由远征副本管理，探索 Tab 可使用血针及调槽 |
| 结算 | [GameManager.gd](../Scripts/GameManager.gd) 协调 F 撤离，提交前失败可拒绝，保存成功后切场失败只重试返回。开发环境 L 返回不结算收益，死亡确认清空携带消耗品与四槽。`commit_extraction()` 同时并入箱内战利品、替换最终携带消耗品与四槽、清除活动标记。中断恢复仍从出征时携带状态重建，尚无房间或开战检查点 |
| 长期数据 | [PlayerLoadoutSystem](../PlayerLoadoutSystem/player_loadout_system.gd) 统一处理档案、仓库快照、分解与基地医疗制作预览/提交、箱内战利品入库、武器架快照/换装/任意持有武器双牌组移牌和出征交接（新出征门禁含无武器、装备异常、实战 0 张与超重，活动标记恢复不受新数量门禁拦截）。基地仓库和背包四槽 UI 已通过 Entry 接入存取、装备、替换、卸下与换位，未装备量与四槽合计上限 8 件。slot_views 提供槽内物品详情，不写入存档。实机体验待验收。入库、分解与制作均在保存成功后更新库存并递增运行期 revision；仓库超重时拒绝新出征与 prepare，已有中断活动标记的恢复路径不拦截 |
| 本地保存 | `user://saves/player_profile.json` 全局 format_version 仍为 1，`player_profile` 模块为 schema v3，新增 `warehouse_consumables`、`backpack_consumables` 与 `quick_slots`。仅新档按 `NewGame.tres` 赠送两支小型血针入仓。合法 v1/v2 在内存补空消耗品和四个空槽，v1 补空战利品仓库与配置上限，v2 保留原库存和承重。下次正常保存才写回 v3，不删档、不读旧 `player_cards.json`。材料与魂不计仓库承重；`prototype_gold` 与旧测试资源保留兼容，不再新增黄金 |
| 架构 | 玩家系统与远征 Entry 已接通；`ExpeditionLootContracts` 为 World、远征和 UI 提供独立展示/预览/摆放数据。BaseSystem 仍缺正式 Entry，现有 Base 场景协调器已接入仓库与分解台，商店和终局成长未接入 |

**05C 基地医疗台技术验收。** 独立复跑隔离测试，内容 205/0、玩家档 682/0、仓库 504/0、远征 878/0，共 2269 项，退出码均为 0，无 SCRIPT ERROR。运行环境报告系统根证书读取失败，未影响本地检查。远征用例从开发摆放拾取三件物品共 1450 g，转存撤离、分解、制作大型血针、取出装备、重读隔离档并再次出征。战斗中测试将 HP 设为 40，点击槽 1 后升至 90，冷却 60，槽位清空，胜利写回后撤离。未验证发布版物资产出与自然受伤节奏。执行方报告 1280×720、1920×1080 窗口各 100/0，截图目检通过，主 Agent 未复核已清理的截图。

**05D 远征临时医疗设施与补给技术验证。** 已按批准范围实施并通过隔离验证（均经 `tools/godot_cli.ps1`，无 `SCRIPT ERROR`、退出码均为 0）：`ContentCatalogTest` 205/0、`PlayerLoadoutTest` 682/0、`WarehouseTest` 504/0、`InkTextStyleTest` 258/0、`CombatUITuningTest` 227/0、`BaseVisualIntegrationTest` 隔离无头 359/0 与真实 Forward+ 窗口 360/0；`M01MapEncounterTest` 8 阶段 85667/0（含 500 个标准种子真实 `RoomSet` 设施挂载、小图与多强度变体、精确 RNG 区间与选址映射、复现与随机流隔离、房间医疗状态五态与挂点互斥/失败清理）；`ExpeditionLootTest` 扩展后 1180/0（最终代码连续三轮 1180/0；开发中曾出现一次文档已记录的第 3407 行 `time_cost=5` 偶发 `836/1`，发生在未改动的旧 `05B-2` 段、05D 场景尚未运行时，本批未改该断言）。覆盖免费补给三态与 0～39/40～84/85～99 边界、重开/重访/刷新不重抽、满包保留与腾位再领、重复领取拒绝、魂 14/携带 5/8 算例（小 3/中 2/大 1）、三档单件与批量/最大、恰用完魂/恰填满包、扣魂入包原子与 `balance_changed` 同步回调一致性及重入锁、战斗中禁制作与共享冷却不重置、探索/战斗用药联动、成功撤离保留与重读/防重复、死亡损失与底层 `commit_expedition_loss`（当前无正式主动放弃玩家入口，调试 L 单独验证不等同主动放弃）。真实 Forward+ 窗口探针 `MED_VISUAL_RESULT` 2457/0：1280×720、1920×1080、2560×1440、1280×960 实际物理窗口 × 各补给/满包/魂不足状态的几何检查无裁切、无重叠、无越界，按物理窗口坐标投递鼠标点击配方/加减/最大/制作/领取按钮及 Esc/关闭按钮均实测通过，20 余张 3D 与 UI 截图经执行方逐张目检后按临时产物规则清理。默认 `player_profile.json` 未创建、`player_cards.json` 哈希未变，测试进程全部退出。普通物资箱血针由 E04 接入，完整检查点回滚与医疗耗油暂停仍后置；正式导出包既有 `AllCardData`/`AllWeaponData` 为 0 的独立问题未改。以上不替代负责人实机体验与视觉验收，第 06 批未获授权自动进入。

**U02 及后续三项优化技术验证。** Godot 4.7.2 隔离 CLI 回归 `EXPEDITION_LOOT_RESULT checks=464 failures=0`、`WAREHOUSE_RESULT checks=150 failures=0`、`CONTENT_TEST_RESULT checks=63 failures=0`、`PLAYER_LOADOUT_RESULT checks=89 failures=0`（后三项为前期同工作区验证记录，本次未重跑）。固定 60 FPS 隔离运行验证覆盖手牌 0.9 缩放与水平居中、多手牌数、悬停 1.1、点击出牌/弃牌与命中区域一致、其他卡面界面不受影响；真实场景拾取/满载短反馈/最近目标切换/拾取后刷新/离开消失及基地四设施、门、工作台、储物箱、撤离提示路由；战斗在玩家先行动、出牌后敌方优先、敌方连动、同刻触发、单次出牌多行动、行动中途结束/玩家死亡、飞牌未启动、重复/旧回调、行动取消、等待中释放节点与无动画行动下间隔约 0.5 秒且无重复结算或永久锁输入。临时渲染截图检查过手牌缩放与精简提示白墨排版。

**CombatHUD 初始化时序与行动间隔配置验证（已实施，待负责人体验）。** 根因为 `ExpeditionManager._ready()` 与 `WorldManager._ready()` 内进入 `EXPLORE` 发出的 `world_state_changed` 回调在 `CombatHUD._ready()`、`BattleManager._ready()` 前调用 `set_presentation_ready(false)`，提前触发依赖校验命中尚未赋值的 `@onready _enemy_hp_fill`，且原错误处理固定误报“已进入 BATTLE”。现由 `ExpeditionManager._sync_battle_presentation()` 仅在 `battle_manager.is_node_ready()` 后调用 `set_presentation_ready` 并检查返回值，未就绪非战斗状态交由 `BattleManager._ready()` 保持默认隐藏与输入锁定，BATTLE 未就绪/未激活/依赖失败分别报告真实原因并保留 `CombatHUD.validate_configuration()` 与内部校验；场景节点排列顺序未改，`action_transition_delay` 在 `BattleManager.gd` 脚本默认值、`BattleSystem.tscn`（移除 0.4 覆盖继承默认）及运行实例、`ExpeditionSystem.tscn` 显式 0.5 均为 0.5 秒。本次隔离 CLI 验证：3 次独立场景初始化顺序保持 `ExpeditionManager → WorldSystem → CombatHUD → BattleManager` 且 stderr 0 行；`ExpeditionLootTest` 为 `EXPEDITION_LOOT_RESULT checks=464 failures=0`（检查数与前期基线一致，未改测试断言），原每次远征的 2 次 `[CombatHUD] 敌人血量控件引用缺失。` 与 1 次 `ExpeditionManager: World 已进入 BATTLE，但 Battle 尚未激活。`（基线合计 12+6 次）均降为 0，stderr 仅剩故意注入的 1 次写盘失败错误与 1 条对应警告；真实 Base 三次入口出征、WASD 移动、F 拾取、真实门 F 遇敌 `EXPLORE→PREPARING_BATTLE→BATTLE`（准备阶段表现关闭且请求被拒）、补牌/弃牌/出牌/空等/输入锁/HUD/血条/意图、真实结算胜利与 HP 写回、恢复探索后再次战斗胜利、无重复信号连接与旧场景释放均通过。临时实例异常注入确认缺 HUD 引用/未就绪/未激活仍拒绝开放且报错文案准确，非战斗未就绪无错误日志，初始化延迟回调与过渡计时等待中释放节点无残留报错。固定 60 FPS 节奏验证（真实远征战斗环境 + 内存合成敌人行动池构造排期）覆盖玩家先手、敌方优先、敌方连动、单牌多行动、末次行动输入恢复与过渡/排期中战斗结束无延迟残留：历史对照三组帧序列为 `0→14→45`、`0/12/43/61/92`、`0/12/43/61/92/110/141/155/185`，独立行动间隔均为 30–31 帧，行动开始以真实 Tween 启动和 `enemy_attack_started`/`health_damage_applied` 交叉核对（对照组 `Timeline.action_triggered` 在第 0 帧而敌方实际攻击在第 43 帧）。自动化测试与临时探针通过不等于负责人已完成视觉或手感验收；以上为旧间隔方案的历史验证，现已去掉最后一次行动后的额外等待，未验发布构建、OS 级鼠标拖拽、完整视觉表现或燃油联动。

**战斗初始化失败安全保护（已实施并通过隔离运行/注入验证，待负责人体验）。** 根因为 `BattleManager._ready()` 在 `_validate_dependencies()` 失败后直接返回，跳过隐藏 UI、应用有效输入锁与手牌锁同步（`UI` CanvasLayer 默认可见且 `_effective_input_locked` 默认 `false`）。现失败分支调用新增私有 `_apply_initialization_failure_state()`：设 `_dependencies_ready=false`、未激活、`_is_starting_battle=false`、`BattleResult.NONE`、表现门闩关闭、内部锁与有效锁为 true，停用 `_unhandled_input`；仅在 `battle_ui` 有效时直接设 `battle_ui.visible=false`，仅在最终锁由未锁切到锁定时发一次 `input_lock_changed(true)`，仅在 `card_manager` 与 `player_hand_deck` 均有效时经公开 `card_manager.set_input_locked(true)` 同步手牌锁；不调用正常表现/输入锁方法或任何 HUD 预览、提示框、刷新方法，不用硬编码 NodePath 兜底，重复调用幂等。`set_presentation_ready()` 在 `not _dependencies_ready` 时直接返回 false，公开签名不变。`BattleSystem.tscn` 的 `UI` 改为 `visible=false`；`ExpeditionSystem.tscn` 仅覆盖子节点 `CombatHUD.visible` 而未覆盖 `UI`，故未改。正常 `_ready()` 流程顺序、`_effective_input_locked=false` 默认值、0.5 秒间隔与玩法规则均未改。本次串行隔离实跑：3 次独立正常 Base→远征及注入后 3 次正常初始化各 36/0 且 stderr 均为 0 行（EXPLORE、UI 隐藏、双输入锁定、WASD/F 拾取/F 门交互正常，历史两条报错 0 次）；独立 `BattleSystem` 缺 `enemy_hp_bar` 43/0、同时缺 `enemy_hp_bar`+`intent_row` 44/0；完整远征缺 `enemy_hp_bar` 47/0（实测 `battle_ui.visible`、`combat_hud.is_visible_in_tree()` 由修复前记录的 `true` 变为 `false`，`is_battle_input_locked()` 由 `false` 变为 `true`，地图/探索移动/F 拾取不受影响，INIT/EXPLORE/强制 BATTLE 世界状态同步及真实 `report_encounter` 均不能显示 UI 或启动战斗，释放后重载正常远征恢复）；五种独立单缺失（`combat_hud` 18/0、`battle_ui` 18/0 且实际 UI 节点默认隐藏生效、`card_manager` 17/0、`player_hand_deck` 17/0、`timeline` 18/0）均无 `SCRIPT ERROR`；下层引用本身缺失时不向缺失引用同步下层手牌锁（UI 层仍隐藏、BattleManager 仍锁定并拒绝操作）。正常战斗全流程回归 110/0 覆盖 `EXPLORE→PREPARING_BATTLE→BATTLE→胜利→EXPLORE→再次战斗→胜利`、血条/属性/预告、出牌/弃牌/补牌/空等、行动期锁定与恢复、HP 写回与继承、信号连接无增长；固定 60 FPS 间隔回归 45/0 确认三处 `action_transition_delay` 均为 0.5，各场景表现结束到下一行动开始为 31–32 帧（0.517–0.533 秒）且末次行动后恢复输入。`ExpeditionLootTest` 原命令结果为 `EXPEDITION_LOOT_RESULT checks=464 failures=0`（stderr 仅 1 条故意写盘失败错误与 1 条对应警告）。探针辅助边界：遭遇前由探针设置 `current_room_coords`/玩家位置，缩短胜利等待时先将敌方 HP 调至 ≤10 再由真实卡面点击击杀；间隔场景用独立 `BattleSystem` + 合成敌方 `CombatAction` + 探针 Tween 表现凭据（飞牌动画与锁链为真实组件）。额外压力注入另发现一个不属于本次范围的既有 `CombatHUD` 缺陷：`intent_tooltip` 引用本身缺失且 `_ready()` 校验失败时，`CombatHUD._ready()` 在 `set_process(false)` 前早退，`_process()` 每帧调用 `hide_intent_tooltip()` 导致 `intent_tooltip.hide()` 空引用（回溯仅含 `CombatHUD._process`，无 `BattleManager` 帧）；按批准范围未改 `CombatHUD`，后续如需修复须由负责人另行批准。以上为自动化运行证据，不代表负责人已完成实机体验验收；未验窗口渲染、OS 鼠标手势或导出包。

精简后的拾取提示位置与白墨可读性、手牌缩小观感、0.5 秒行动节奏、背包/储物箱拖放与滚动、牌组提示、确认窗和双牌组布局仍需负责人实机验收。玩家攻击使用双帧样板，敌人受击仍为占位。蓄力、崩势步、致命斩击已有下一次攻击增伤，其他 CardBuff 持续时间、次数消耗与共享状态规则仍待设计。

## 试玩版前的开发版本 · 个人测试目标

**计划状态**　优先让项目负责人从开局就能使用全部 8 处基地设施，验证整备、远征、带回战利品、分解、生产、再次出征的循环。下列内容为执行计划，现有原型仅接通部分交互。

| 开发版设施 | 首轮可操作的测试目标 |
| --- | --- |
| 远征入口 | 用当前武器与实战牌组出征，结束后能再次出发 |
| 武器架 | 存放、切换武器并调整各自的双牌组 |
| 商店 | 免费领取武器，检验失去武器后的恢复路径。付费交易后置 |
| 仓库 | 查看完整战利品、承重、材料余额及扩容效果 |
| 分解台 | 选择物品与件数，预览产出，分解并释放承重 |
| 锻造台 | 强化武器，检查下次远征的变化 |
| 基地卡牌工作台 | 升级或删除已有卡牌，核对指定实例的变化 |
| 医疗台 | 制作治疗道具，验证消耗与远征恢复效果 |

**版本边界**　开发版跳过设施修复门槛。全开放只针对设施可用状态，保留资源消耗、容量、首次远征后才开放武器丢弃与分解、最后一把武器保护等独立规则。试玩版按 [GAME_DESIGN.md 第 4 节](GAME_DESIGN.md) 恢复锻造台、基地卡牌工作台和医疗台的一次性修复流程，另测从零起步。开发版全开放的进度不得覆盖试玩版初始状态。

**本地存档**　由负责人明确宣布开发阶段切换。仅在主档和固定恢复副本都不存在时创建新档。旧 `player_cards.json` 留在原处，不加载、不迁移、不兑换。主档缺失可从 `.json.bak` 恢复前一版，损坏或版本不匹配时拒绝覆盖。普通启动、更新或读档失败不触发删档。此决定仅适用于开发期，不能据此清除发行后的玩家存档。

## 当前阶段推进顺序

**机制优先。** 先让玩家走通操作、看到结果并能继续游戏。模型、插画和图标可用可替换的占位素材。画面直接影响判断时随玩法实现，例如照明范围、可交互目标和敌人行动预告。精修另排，功能验收与视觉验收分开。以下排期不授予实施权限。

### 开发版主线

| 顺序 | 重点 | 通过什么操作验证 |
| --- | --- | --- |
| 1 | 基地设施与经济循环 | 盘点八处设施，从已有仓库和分解台接入生产，验证材料扣除、产物去向、存读档与再次出征。开发版全开放，具体批次按数据依赖决定。 |
| 2 | 远征收益与生存 | 将调试摆放换成可验证的正式来源，检查携带、转存、撤离、死亡损失、恢复和武器补充。燃油消耗与照明范围一起测，在同一门口比较满油能看清邻室和低油难以继续探索的差异。 |
| 3 | 战斗与卡牌 | 分批验证单一行动资源、武器属性与卡池、卡牌效果、增益与减益、敌方预告及难度差异，检查对构筑和收益的影响。 |
| 4 | 地图与完整流程 | 验证开门观察、同房近敌开战、地图干预、任务与奖励，再测长期存档、房间入口及开战检查点。切回试玩版规则，验证设施修复和首次远征节奏。 |
| 5 | 集中提升表现 | 结合已稳定的动作与交互替换占位资产，完善第一人称手部、敌人、设施、光影、动效、音效与 UI，按主设计第 70～71 节回归试玩版并验证导出。 |

每批先用隔离数据验证成功、拒绝、取消与必要的保存恢复。八处设施可用后进行首轮个人实测，记录放弃的物品、材料短缺或积压、缺少用途的设施及升级对下次选择的影响。尚未确定的配方、消耗和权重须另行确认。

### 基地设施建议批次

承接第 01～04 批。下表为建议顺序，批号、机制细节与开发测试值均需在各批实施前核对。开发版跳过设施修复门槛，仍保留容量、消耗和首次远征限制。每批同步接入所需界面，并验证取消、重复操作、保存失败与重载。设施规则见[主设计第 4 节](GAME_DESIGN.md)，商店参数见[远征与基地](DESIGN_EXPEDITION.md)。

| 批次 | 交付范围 | 玩家可以验证的结果 |
| --- | --- | --- |
| 05 | 医疗台与血针 | 用已入库的战利品分解出材料，制作血针，带入远征，受伤后使用并核对下一战 HP。核对四槽装备、即时治疗、战斗中禁止补位及战后补充。05C 基地制作通过技术验收；05D 远征医疗设施与补给已实施并通过技术回归（待负责人实机验收），普通箱血针由 E04 接入，完整检查点仍后置。完整检查点与结算界面另行安排。 |
| 06 | 武器架和远征入口（已实施，待负责人实机验收） | 已将双牌组编辑经独立 `WeaponRackPanel` 接入武器架，实现 1 装备位 + 4 架位、选择/装备分离、未装备双牌组编辑、同型号禁止跨实例转牌、换装与移牌即时保存回滚、出征摘要确认与无武器/0 实战牌新出征限制（活动标记恢复兼容）。零武器空状态提示商店尚未接入；商店免费领取仍在第 07 批。 |
| 07 | 商店免费武器与武器架管理 | 接入后开发版新档空手开始，每轮长、中、短各一把，固定基础牌与随机扩展牌。验证三选一、满架保留资格、读档不重抽、首次远征后丢弃与分解、最后一把保护。分解按材料投入返还，强化和升级的真实投入待第 09、10 批联测。确认零武器也能恢复出征后再启用死亡丢失。 |
| 08 | 远征与基地结算、魂经济 | 成功撤离时核对武器实例、远征牌组和剩余魂的写回，验证失败重试与中断恢复。验证基地魂不可带入、随身魂不可入箱、本局累计获魂达标后免费撤离（主设计第 15 节），以及免费初始牌删除不返魂、远征新卡按来源返魂。暂不做付费刷新和购物。安全箱按主设计第 14 节覆盖撤离、死亡和主动放弃，调试返回单测。复用死亡用例，仓库 9150 g 加箱内木盾 1200 g 后应为 10350 g，随身铁锤和木碗丢失，超重阻止再次出征。 |
| 09 | 锻造台 | 先接通武器属性与战斗结算，再验证锋利度、强度、便携性共享五次强化，重量不变。核对高阶稀有材料、永久配方与武器损失。在锻造台消耗特殊材料主动研究，长、中、短分类解锁，同类武器共享配方。 |
| 10 | 基地卡牌工作台 | 验证单卡升级无需研究且独立于武器等级，逐张核对效果、费用与耗时。基地免费删牌返还一半升级材料，联测武器分解不重复返还。远征复制另测原始等级副本。 |
| 11 | 仓库与武器架扩容、八设施联测 | 核对库存消耗品与战利品合计承重、超重整理、武器独立装备位与满架换装。仓库和武器架用基础材料永久扩容。安全箱永久扩容与背包装备改变随身承重独立验证，具体接入批次待排。走通一次带回、分解、生产、再出征及一次损失后的恢复。 |

批次允许按依赖拆分。第 1 阶段可利用已有调试战利品验证，正式掉落来源和完整生存压力留在第 2 阶段验证。

**M01 验收（A+B 已实施）。** M 地图按已发现逻辑房合并外轮廓，绿点随实际占用格移动，金色菱形标记初始格。开门可在门外观察。进入同房并满足距离、视线和探索状态要求时，一次选取最近的可战敌人。胜利只移除对应实例，离开重访保留其余敌人。参数见[远征与基地第 17、18 节](DESIGN_EXPEDITION.md)，实现见[系统登记](SYSTEM_REGISTRY.md)。内部结构素材、陷阱、车轮战与地图标记扩展后置。

- 当前工作区独立复跑隔离测试，`M01MapEncounterTest` 8 个阶段 77419/0（含 500 个种子），`ExpeditionLootTest` 902/0。Forward+ 采样已确认感叹号从下向上由黄变红，后退时红色回落。M01 执行方另报告内容 205/0、玩家档 682/0、仓库 504/0、Forward+ 窗口探针 622/0。
- 待负责人实机确认预警在暗墙前的可读性、从 9 米全黄到 7.5 米红色填满并触发的反应时间，以及多格房内部地板门槛垫与约 0.32 米浅缝、顶点碎石聚集和暗部色阶平带。执行方留存的 29 张截图在 `.ai/tmp/m01/shots/`，待验收后清理。

**第 2 阶段探索排期（计划，未实施）**　基础循环联测后，先验证环境单操作与滚轮切换多操作。在首个需要跨房间往返的机关或任务联测前安排地图功能扩展，自动记录已发现的重要设施、特殊门、任务地点与重要机关，支持手动添加和移除标记。验收时核对未发现内容保密、重访定位与新远征重置。具体生态、致死危险及奖励另行设计。

### 视觉与交互任务如何接入

| 编号 | 工作与验收重点 |
| --- | --- |
| V03 | 光源位置与重燃修复通过技术复核，负责人已接受当前画面 |
| V04 | 已将《漫漫长夜》整体参考、手部制作原则与屏幕提示方向写入[视觉设计](VISUAL_DESIGN.md)和 [UI 设计](UI_DESIGN.md)，画面待实机接受 |
| U01 | 已完成，调查依据和优化重点见 [UI 设计第 4.2 节](UI_DESIGN.md) |
| U02 | 已接入基地五设施、门、远征工作台、储物箱、撤离与拾取。探索 F 操作当前最近目标，战斗 F 仍补牌 |
| V05 | 左手持灯、右手持剑各一张透明图，验证初始房构图、提示避让与灯体表现 |
| V06 | 复用 V05 素材验证程序化起伏、转向惯性、急停、贴墙和灯光同步 |
| V07 | 用一名敌人和一件拾取物验证 Billboard 的朝向、落点、遮挡及与交互位置的一致性 |

V05、V06 放到集中提升表现阶段，按实际持有姿态补图。V07 在敌人或物品需要验证朝向、遮挡与交互位置时按需接入。新设施沿用 U02 的 F 键与最近目标规则。各项保留独立验收，不要求先做完视觉样板。

| 后续 UI 排期 | 接入节点 |
| --- | --- |
| U03 基础样式、术语、单位与操作反馈 | 拆入各项功能，优先复用现有白墨界面，最后统一精修 |
| U04 转化储物箱 | 随远征收益与存放机制，核对单件拖放和撤离损失提示 |
| U05 仓库与分解台 | 与生产设施衔接时，验证库存、批量选择和收益预览 |
| U06 确认框、操作反馈与结算 | 随每项消费、转移和结算操作交付 |
| U07 牌组编辑与卡牌工作台 | 结合卡牌系统推进 |
| U08 战斗 HUD 与地图 | 结合单资源和地图开发 |
| U09 主菜单与存档界面 | 试玩版准备阶段 |

---

## 战斗与卡牌原型的历史对照基线（旧双资源原型）

以下为早期旧双资源原型的静态核对基线，仅作设计推演对照保留（R02 起正式战斗已统一为单一行动力 AP，本节体力/法力数值不再代表当前正式战斗实现；当前 AP 规则与参数见上方 R02 小节及 DESIGN_COMBAT）。体验目标、候选机制与算例见 [GAME_DESIGN](GAME_DESIGN.md) 第 25、33、38、40、41、62、68 节。讨论稿 0.1 中的快速斩击、普通斩击、重击分别对应资源名快砍、劈砍、重劈。

| 对照项 | 旧原型（历史记录） |
| --- | --- |
| 远征生命 | 初始及上限 100。ExpeditionManager 在战斗结束时校验并通过 commit_battle_health 写回本次远征，下一场读取剩余 HP。战斗期间暂停燃料消耗是第 27 节的设计要求，未验证实现。 |
| 战斗资源 | 体力和法力初始及上限均为 5，分别每 40、80 逻辑时间恢复 1 点。Attack 支付体力，其他类型支付法力。先支付，再随时间按完整间隔恢复，受上限约束。 |
| 牌堆 | CardSystem.tscn 独立上限为 6，BattleSystem.tscn 覆盖为 5。开战洗牌抽至上限，出牌进入弃牌堆，不自动补牌。抽牌堆耗尽后按需洗回弃牌。 |
| 主动操作 | 免费弃牌，主动补至上限实际抽到牌才扣 1 体力，两者均不推进时间。主动等待推进 10。 |
| 预判与防护 | 悬停预览出牌期间涉及的已排期敌人行动。普通护盾先于 HP 抵扣伤害。限时格挡、常驻防御入口和反击属于提案。 |
| 敌人 | testenemy1、testenemy2 均为 100 HP，唯一攻击准备 30、冷却 60，默认伤害 10，priority 为 1。按单动作连续排期推算，攻击发生在 30、120、210……两者无法对照高低频威胁。 |
| 武器与卡池 | testweapon（3001）起始实战 20 张、备用 10 张。工作台目前从全注册表有效模板等概率有放回抽取，尚未按武器专属池筛选。 |

核对入口为 `ExpeditionSystem/ExpeditionSystem.tscn`、`ExpeditionSystem/Scripts/ExpeditionManager.gd`、`ExpeditionSystem/BattleSystem/` 下的 BattleSystem.tscn、BattleManager.gd、CardManager.gd、EntityManager.gd、CombatEntity.gd、EnemyAI.gd，以及 `Scripts/CardData/Cards/` 和 `Scripts/EnemyData/EnemyDatas/`。

**首轮验证方向**　固定一把武器、一名敌人、起手和资源，先记录现有卡牌的选择，再比较常驻与抽取格挡。重点观察首次攻击前玩家为什么改变进攻、防御或准备的顺序。格挡尚待方案确认，此处没有试玩结论。

## 验证边界

**第 06 批武器架与远征入口（06A+06B+06C）**　已按批准范围实施，均经 `tools/godot_cli.ps1` 在隔离环境串行验证（PID 独占测试槽与独立 `SaveManager`，未写默认存档）：隔离无头 `PlayerLoadoutTest` 833/0、`WarehouseTest` 583/0、`ExpeditionLootTest` 1901/0（一轮全量中曾在未改动的 05B-2 场景出现 `1379/1`「真实左键点击手牌出牌」，属下文已记录的随机牌型既有偶发，未改该断言；同代码独立复跑 `1901/0`）、`BaseVisualIntegrationTest` 无头 363/0 与真实 Forward+ 窗口 364/0、`InkTextStyleTest` 258/0、`ExplorationStaminaTest` 108/0、`M01MapEncounterTest` 8 阶段 153720/0、`ContentCatalogTest` 205/0；以上退出码均为 0 且无 `SCRIPT ERROR`。真实 Forward+ 窗口（非无头渲染）验证覆盖 1280×720、1920×1080、2560×1440、1280×960 物理分辨率下武器架各类状态、换装与失败提示、无武器与空牌组、出征确认正常与阻止、Tab 只读及远征工作台编辑器（含按物理坐标点击、滚动与几何边界检查 675/0，截图经执行方目检，临时产物已清理）。已验证 1 装备位 + 4 架位、满架直接换装、同型号实例独立、选择/装备分离、未装备编辑、禁止跨武器转牌、成功即保存与失败回滚重试、确认期间变更复核、无武器/空实战牌禁新出征与活动标记恢复兼容、真实战斗牌来源一致、非出征武器保留。边界：商店领取/丢弃分解、远征牌组与成长写回、资源扩容分别属第 07、08、11 批未实施；当前正式武器模板仅 `testweapon` 3001，多武器验证使用其独立实例及隔离异型号测试模板；未验证导出包（既有导出包静态库为 0 问题未触碰）；负责人实机体验验收待完成。

**E04**　隔离 CLI 的 ExpeditionLootTest 1788/0，覆盖普通箱真实 F、遮挡与错箱拒绝、左容器右箱子、跨箱、重开、超重跳过、满包保留、撤离和死亡。开发期间 M01MapEncounterTest 153720/0、ExplorationStaminaTest 108/0。Forward+ 1280×720 独立开箱流程 66/0，目检双栏。未验证导出包。

**E03 与体力条调整**　隔离 CLI 的 M01MapEncounterTest 153720/0（500 图，7461/75696 个墙段命中，10506 箱，8526/14487 个普通房无箱，门墙未占中央槽），ExplorationStaminaTest 108/0。Forward+ 1280×720 目检贴墙实体、默认分格与修改器。未验证发布包。

**E02**　正式蓝图种子 1～500 的敌人总奖励最低 34 魂，均满足当前门槛。敌人按概率生成，未新增全种子保底。Forward+ 1280×720 下触发五场距离遇敌，以测试伤害击杀，每场获得并花掉 2 魂，累计 10 时余额为 0，胜利、Tab 和升降梯提示已目检。最终隔离 ExpeditionLootTest 1378/1（既有真实左键出牌断言，本次牌型未确认），同条件复跑 1734/0，含未达标拒绝、零余额 F 撤离、写盘失败重试与新局清零。InkTextStyleTest 258/0、ExplorationStaminaTest 98/0。未验证发布包。

**E01**　`.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Expedition/ExplorationStaminaTest.gd` 与 Forward+ 窗口各 98/0。窗口另检查 1280×720、1920×1080、2560×1440、1280×960 的体力条与修改器页面。M01MapEncounterTest 85667/0、InkTextStyleTest 258/0、BaseVisualIntegrationTest 359/0。ExpeditionLootTest 首次 836/1（真实左键出牌断言与已记录的偶发位置一致，本次未确认具体牌），同条件复跑 1180/0。未改战斗测试或出牌逻辑，未验证发布包。

V05-A 战斗 UI 布局调整已通过隔离 CLI（`CombatUITuningTest` 227/0，使用 PID 独占预设路径与隔离存档槽，默认存档与 `render_tuning.cfg`/`combat_ui_tuning.cfg` 哈希不变）和真实 Forward+ 窗口（39/0，1280×720、1600×900、1920×1080、2560×1440、1280×960 物理窗口及暂停实时预览、提示框、负间距命中截图目检）。这属于自动化与执行方画面观察证据，不等于负责人已完成布局取舍或实机手感接受；发布构建隔离仅做 `OS.is_debug_build()` 代码路径核对，未导出发布包验证。另确认 `ExpeditionLootTest` 第 3407 行「真实左键点击手牌出牌」在随机洗牌选中 `time_cost=5` 卡牌时存在既有偶发失败（在未改动的 `HEAD` 原始导出副本强制选同时间成本卡牌同样复现 `836/1`），本批按范围未改该测试文件。Windows 调试 PCK 已验证 CSV 可读取。旧卡牌及武器在导出包中加载数量为零，另有旧场景 `DebugFreeCamera.tscn` 脚本路径失效。源工程远征启动的 `CombatHUD` 血量控件引用缺失与战斗激活状态误报已修复，隔离 CLI 独立初始化与远征回归未再复现；完整试玩包与发布构建仍待验收。第 04 批四组隔离 CLI 回归均为源码运行态证据，不代表 Windows 导出包、真实鼠标拖拽或视觉验收。

V05-C/D 基地视觉验证补充：专项 `BaseVisualIntegrationTest` 已通过隔离无头 359/0 与真实 Forward+ 窗口 360/0，并完成 5 种物理分辨率截图目检、一次完整真实出征遇敌战斗胜利返回及 3 轮场景往返释放核对。正式版独立性与参数来源已用真实 Windows release 模板导出包验证（`OS.is_debug_build()=false`、无 RuntimeTuner 节点、漫画后处理/Toon/二维左手实际渲染、忽略磁盘调试预设、反引号无效、正式包截图目检）。当时的验证边界（当前 PCK 结果见 R01）：正式导出包受既有 `AllCardData`/`AllWeaponData` 数量为 0 影响，无法走通新档初始武器交接，正式包内场景往返用 `change_scene_to_file` 验证视觉生命周期；未改动 `export_presets.cfg` 或导出模板源码。基地正式视觉参数与 C/D 体验仍待负责人实机验收，不得把执行方验证视为负责人已接受。

## 工具与验证

从仓库根目录运行。Windows 使用 PowerShell 和 Godot 4.7.2，默认搜索 `D:\APP\Godot`，其他安装位置通过 `GODOT_472_PATH` 指定控制台可执行文件。换模型无需更换工具。

```powershell
git status -sb
git diff --check
git diff --cached --check
.\tools\godot_cli.ps1 --version
```

需要启动检查时用 `.\tools\godot_cli.ps1 --headless --path . --quit`。它只检查启动，检查退出码与错误输出。MCP 用于需要编辑器或运行时观察的任务。没有等价验证能力时列出缺口。

- [工具及探针入口](CODEMAP.md) 与 [临时文件规则](../.ai/README.md)。CLI 共用自动化环境，不能据此推断每次都有空白存档。存档检查必须先确认独立测试位置，禁止写入玩家存档。
- 内容回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Content/ContentCatalogTest.gd`，确认退出码为 0 且 `CONTENT_TEST_RESULT` 显示 `failures=0`。
- 玩家档回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/PlayerLoadout/PlayerLoadoutTest.gd`。使用独立测试槽，故障用例会主动触发错误。确认无脚本异常、退出码为 0 且 `PLAYER_LOADOUT_RESULT` 显示 `failures=0`。
- 仓库与分解回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/PlayerLoadout/WarehouseTest.gd`。覆盖计算溢出、批量分解、写入回滚、v1/v2 迁移保护及注入独立存档 Manager 的真实 `Base.tscn` 交互；确认无脚本异常、退出码为 0 且 `WAREHOUSE_RESULT` 显示 `failures=0`。
- 全局文字表现回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Expedition/InkTextStyleTest.gd`。使用 PID 独占隔离测试槽核对 Theme/Variation/LabelSettings/动态文字与各类控件适配、幂等与可逆生命周期，以及默认存档与两套预设不变；确认无 `SCRIPT ERROR`、退出码为 0 且 `INK_TEXT_STYLE_RESULT` 显示 `failures=0`。无头环境不支持 OS 剪贴板且原生 `SpinBox` 文本依赖窗口 `NOTIFICATION_DRAW` 刷新，剪贴板与 SpinBox 窗口态格式化需在真实窗口环境另核。
- V05-C/D 基地视觉与二维手部专项回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Expedition/BaseVisualIntegrationTest.gd`（去掉 `--headless` 即真实 Forward+ 窗口验证后处理合成器生命周期与像素场景）。使用 PID 独占隔离存档槽与隔离预设路径（含默认存档、两套视觉预设和战斗 UI 预设哈希守卫），确认无 `SCRIPT ERROR`、退出码为 0 且 `BASE_VISUAL_RESULT` 显示 `failures=0`（无头负向测试会故意输出 `WorldVisual` 缺依赖、`RuntimeTuner` 缺引用和损坏预设解析错误日志）。当前实测无头 359/0、Forward+ 窗口 360/0。
- 远征正式战利品端到端回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Expedition/ExpeditionLootTest.gd`。使用真实 `Base.tscn`/`ExpeditionSystem.tscn` 与独立存档 Manager，覆盖初始房正式布局、拾取预览与 F/Tab/M 路由、旧 E 失效、重叠目标、容量拒绝、单件/全部转存、成功撤离入库、写盘失败重试、保存后切场重试与重复事件、超重入库/分解解除、重载、Base 手动分解及调试/死亡返回；确认无脚本异常、退出码为 0 且 `EXPEDITION_LOOT_RESULT` 显示 `failures=0`。直接运行，不要把 stderr 用 `2>&1`/`*>` 并入 PowerShell 管道；故意写盘失败注入产生的 stderr 在 PowerShell 合并重定向下会被当作终止错误。
- 验证结果写在回复里。持续有效的约束才写回对应文档。不要追加运行记录、日志路径或截图清单。
