# LW_game_development

第一人称程序生成远征、逻辑时间轴战斗与“武器即牌组”构筑。当前要验证玩家能否通过整备、远征、回收、生产改变下一次出征的选择。

**产品目标**　最终面向 Steam 商业发行，试玩版是阶段性交付。计划支持 Steam 创意工坊。设计内容与存档接口时须考虑第三方内容的身份、引用、冲突、缺失与版本变化。平台接入和具体可修改范围尚未定案。

## 接手项目

1. 先读 [AGENTS.md](../AGENTS.md) 和本页。检查 `git status -sb`、`git log -1 --oneline`，核对未提交和未跟踪文件。没有仓库访问能力时声明信息边界。
2. 按任务查 [实现规范](CODE_STANDARDS.md)、[系统登记](SYSTEM_REGISTRY.md)、[代码导航](CODEMAP.md) 和 [架构](ARCHITECTURE.md)，核对实际源码与调用方。架构文档仍冻结，近期接口优先查系统登记及 Entry。
3. [主设计](GAME_DESIGN.md) 管规则与适用版本，参数和算例见 [远征与基地](DESIGN_EXPEDITION.md)、[战斗与敌人](DESIGN_COMBAT.md)、[武器与卡牌](DESIGN_CARDS.md)。保留各条的确认状态，算例不能直接用于正式配置。

## 当前交接

| 项目 | 当前值 |
| --- | --- |
| 目标 | 阶段 1 · 开发版八处设施与数据方案 |
| 状态及授权 | 第 01 批 CSV 目录和第 02 批 PlayerLoadoutSystem 及本地新档已接入。第 03 批方案已记录，待负责人批准，尚未实施 |
| 已知差距 | 新目录已独立加载。现有远征仍使用旧整数 ID、高脚杯测试物品与四材料结算，尚未切换到完整战利品入库 |
| 待验证 | 首轮重量、分解产量与制作需求的匹配度，具体掉落来源与权重待定 |
| 下一步 | 接手 Agent 先核对下方第 03 批方案与实际工作区。若负责人已在新会话明确批准且范围一致，直接实施，否则先确认待批事项 |
| 完成条件 | 负责人能按批次审批设施和数据方案，明确每批的改动范围、风险、可复跑检查与人工验收项 |

本表只保留当前工作。移交时原位替换受影响的行，进行中的任务写清已批准范围、涉及路径、已有证据及未验证项。仅在状态发生变化时更新，不累积任务历史。表格本身不能授予实施权限。

<details>
<summary><strong>第 03 批 · 基地库存与手动分解｜待审批实施方案</strong></summary>

**接手基线**　分支 `upgrade/godot-4.7-test`，记录时 HEAD 为 `034b3dd`。第 01、02 批包含未提交和未跟踪文件，接手时应使用同一工作区，或先核实已有完整改动。只检出该提交会缺少依赖。检查 `Content/Core/`、`Scripts/Content/`、`PlayerLoadoutSystem/`、`Tests/Content/` 和 `Tests/PlayerLoadout/`。第二批曾通过内容 63 项、玩家档 66 项检查，第三批需重新验证。

**已确定的规则**　见 [主设计](GAME_DESIGN.md) 第 4.3、12.1 节和 [内容配置](DESIGN_EXPEDITION.md)。完整战利品占基地承重。材料、魂不占重，武器使用独立槽位。超重保留物品，允许整理，禁止开始下一次远征，恰好满载可出征。分解台开局可用，只处理战利品，武器分解归武器架。

**一次审批的五项提议**

1. 基地初始承重暂用 **10,000 g** 测试约两次满载撤离。正式数值待设计。与远征随身 2,000 g、转化储物箱 5,000 g 独立。
2. 基地按完整内容 ID 堆叠数量，保留命名空间，局内物品实例和武器、卡牌 UID 不变。
3. 支持多种战利品各选部分数量，实时预览，一次确认整批提交。
4. 保留第二批本地档，玩家模块 v1 迁移到 v2。没有宣布阶段切换，不清档。
5. 基地新增两个独立设施，共用双模式窗口，用隔离测试档验收。普通新档库存为空。

**玩家操作**　沿用最近设施检测和 E 交互。仓库只读，显示物品名称、数量、单重、总重、单件产出、仓库用量与上限、超重值、五种正式材料和魂。分解台可加减、输入数量、选全部、清空，显示各项材料总收益、释放重量和分解后重量。ESC 放弃选择并恢复控制与鼠标。预览、取消、关闭均不保存。超重时出征提示需减轻的重量和分解台位置。

**拟改动的文件与接口**　以下均为提议。沿用 PlayerLoadoutSystem 唯一入口与内部 Manager，不增加 System、Autoload 或全局事件总线。

| 路径 | 实施内容 |
| --- | --- |
| 新增 `PlayerLoadoutSystem/warehouse_contracts.gd` | 集中定义 `WarehouseSnapshot`（列表、余额、魂、重量、上限、超重值、revision）、`WarehouseItemView`（完整 ID、名称、图标、数量、单重、总重、单件产出）、`MaterialView`（ID、名称、余额）、`DismantleRequest`（各 ID 件数、revision）、`DismantlePreview`（有效性、消耗、产出、释放及剩余重量、错误）、`DismantleResult`（成功、错误、最新快照）。UI 只持有副本 |
| 新增 `PlayerLoadoutSystem/warehouse_calculator.gd` | Manager 持有的 RefCounted 计算组件，避免协调器承担全部计算。`_init()` 接收只读定义，`validate_inventory()` 校验 ID 和件数，`calculate_weight()` 汇总克重，`build_snapshot()` 从档案和版本生成快照，`preview_dismantle()` 从档案及请求计算预览，`apply_dismantle()` 仅将复核结果应用到候选档并返回成败。`_checked_add()`、`_checked_multiply()` 在运算前检查数值范围 |
| `PlayerLoadoutSystem/player_profile.gd` | 增加 `warehouse_loot: Dictionary[StringName, int]`、`warehouse_limit_grams: int`。`clone()` 独立复制，`validate()` 要求正整数数量和上限，遵守 MAX_COUNT，允许超重。数量归零删键。名称、产量、重量、预览、超重状态不落盘 |
| `Scripts/Resource/NewGameConfig.gd`、`Scripts/NewGame.tres` | 增加导出字段 `initial_warehouse_limit_grams`，按批准值配置，仅新建与 v1 补值时使用，不重置已有 v2 容量 |
| `PlayerLoadoutSystem/player_loadout_system.gd`、`PlayerLoadoutSystem/player_loadout_manager.gd` | Entry 的 `_ready()` 从 ContentCatalog 注入定义，Manager 的 `_init()` 组装计算及存档依赖。Base 经 Entry 调用 `get_warehouse_snapshot() -> WarehouseSnapshot`、`preview_dismantle(request) -> DismantlePreview`、`dismantle_loot(request) -> DismantleResult`、`get_expedition_block_reason() -> String`（允许时为空）。`open_profile()` 建立运行期 revision，`_create_new()` 初始化空库存与容量，`_commit()` 成功后递增版本。`prepare_expedition()` 复核新出征限制，核对 GameManager 共用的中断恢复路径，避免卡档。保留 `get_material_balances()` 原型兼容接口及 `commit_extraction()` 原逻辑 |
| `Scripts/RefCounted/SaveModule.gd`、`Scripts/SaveManager.gd` | 增加 `migrate_save_data(scope, data)`，返回转换后模块数据或明确失败，默认只接受当前版本。`_parse_envelope()` 读档时委托模块迁移再校验，写后回读只接受当前版本。保持全局 format_version 1 与固定备份机制 |
| `PlayerLoadoutSystem/player_profile_save_module.gd` | `_init()` 接收定义及初始容量依赖，`get_schema_version()` 返回 PROFILE 模块 v2。`migrate_save_data()` 仅对合法 v1 副本补空库存和批准容量，保留原字段，下次正常保存才写回。`get_save_data()` 写库存与上限，`_decode()`、`validate_save_data()`、`try_load_save_data()` 校验还原。损坏、缺失引用、未知版本拒绝覆盖。沿用 `user://saves/player_profile.json`，不读旧 player_cards.json |
| `BaseSystem/Base.tscn`、`BaseSystem/Scripts/Base.gd` | 加 `Facility/Warehouse/InteractionArea`、`Facility/DismantleStation/InteractionArea`，各带 CollisionShape3D、可辨识占位外观及标识。绑定 `warehouse_area`、`dismantle_area`，Modal 增 WAREHOUSE、DISMANTLE。`_ready()` 校验并连信号，`_update_interaction_target()` 四选一，`_open_facility(area)` 分流，`_open_warehouse(mode)` 取快照，`_on_dismantle_preview_requested(request)`、`_on_dismantle_requested(request)` 转交意图并刷新，`_on_expedition_confirmed()` 提示阻止原因，`_close_modal()` 恢复控制 |
| `BaseSystem/UI/BaseUI.tscn`、`BaseSystem/UI/Scripts/BaseUI.gd` | 实例化隐藏的 `%WarehousePanel`。`validate_configuration()`、`_ready()` 校验并转发信号，`show_warehouse(snapshot, mode)`、`show_dismantle_preview(preview)`、`show_dismantle_result(result)` 展示结果，`show_material_balances()` 按正式快照显示木材、铁、精钢、皮革、布料，原型黄金隔离。`show_entry_failure()` 展示具体原因，`hide_modals()` 关闭面板 |
| 新增 `BaseSystem/UI/WarehousePanel.tscn`、`BaseSystem/UI/Scripts/WarehousePanel.gd` | 共用编辑器可维护的 VIEW、DISMANTLE 两模式布局。`_ready()` 连控件，`open_panel(snapshot, mode)`、`refresh(snapshot)` 初始化及刷新，`_select_item(id)`、`_set_quantity(id, quantity)`、`_clear_selection()` 管临时选择，`_request_dismantle()` 提交，`display_preview(preview)`、`display_result(result)` 显示反馈，`close_panel()` 清理引用。发出 `preview_requested(request)`、`dismantle_requested(request)`、`close_requested`，BaseUI 转交 Base，不直接查询业务系统 |
| 新增 `Tests/PlayerLoadout/WarehouseTest.gd`，修改 `Tests/PlayerLoadout/PlayerLoadoutTest.gd` | 独立库存回归与隔离基地实机入口，同步旧测试的构造依赖和版本断言。新增脚本 UID 由 Godot 生成 |
| `Docs/README.md`、`Docs/CODEMAP.md`、`Docs/SYSTEM_REGISTRY.md` | 验证后原位更新当前交接、导航及实际契约，替换本折叠区，勿追加批次历史。若批准测试容量，同步 `Docs/DESIGN_EXPEDITION.md` 并注明开发测试值 |

**提交与失败处理**　Base 向 Entry 传选择和 revision。Manager 拒绝远征中、重入、过期版本、空选择、未知引用、非法或超库存件数及溢出。预览与确认共用 CSV 定义，确认时重新计算，不信任 UI 提交的收益。复制玩家档，候选档扣物品、加材料，校验后仅调用一次 `_commit()`。保存成功才替换状态并刷新，失败整批保留原值、解除提交锁并允许重试。旧请求刷新后重新确认。

**验收**　按下方工具说明运行内容、玩家档回归及新增 `res://Tests/PlayerLoadout/WarehouseTest.gd`。用隔离测试环境准备空档、20 种物品混合档、超重档，禁止写真实玩家档。实测两个 E 入口、ESC、滚动、切换与控制恢复，回归牌组编辑和出征。检查下列结果。

- 按现有 CSV 分解镶铁木盾 2 件与废弃铁锤 1 件，木材 +14、铁 +12、释放 3150 g。部分保留、清空删键、取消不变、重载与预览一致。
- 超重可整理但无法新出征，降至等于或低于上限后可出征。材料与魂不计重。验证中断恢复不被误拦截。
- 覆盖重复提交、过期请求、非法数量、溢出、写入失败回滚、v1 迁移及失败、v2 往返、未知版本与缺失内容保护。报告实际命令、结果、未验项，清理本次测试产物。

**范围外**　不改 project.godot、现有 CSV、远征拾取与撤离、战斗系统及冻结架构文档。不实现扩容消耗、武器分解、生产设施、地图干预、正式版鉴定或工坊加载。若需扩大文件或机制范围，按 AGENTS.md 重新确认。

</details>

## 当前实现与目标的差距

以下为代码定位与原型基线，未代表本轮实机验收。

| 领域 | 现有路径与边界 |
| --- | --- |
| 基地 | [Base.gd](../BaseSystem/Scripts/Base.gd) 处理出征确认和当前武器双牌组编辑。支持拖放、右键转移及 Tab 查看。设施场景与可用的完整操作需分别验收 |
| 远征 | World 与 Battle 交替运行，已有发现地图、工作台、魂钱包、牌组副本与战斗生命写回。远征工作台与基地卡牌工作台分开核对 |
| 物品 | [ExpeditionLootCargo.gd](../Scripts/RefCounted/ExpeditionLootCargo.gd) 管随身与远征存放、按实例转存及承重。长期基地仓库仍待接入 |
| 结算 | [GameManager.gd](../Scripts/GameManager.gd) 协调 E 撤离，提交前失败可拒绝，保存成功后切场失败只重试返回。开发环境 L 返回不结算收益，死亡确认另走返回流程 |
| 长期数据 | [PlayerLoadoutSystem](../PlayerLoadoutSystem/player_loadout_system.gd) 统一处理档案、牌组和出征交接。基地每次成功转移卡牌即保存。新档按 NewGame.tres 创建初始武器，已存空装备可进入基地，不补发、不可出征 |
| 本地保存 | `user://saves/player_profile.json` 使用 PROFILE v1，保存武器与双牌组、当前 UID、远征标记、两项承重、材料及魂。原型高脚杯收益独立计数。魂尚未与局内钱包结算。活动标记只用于重新生成远征，不恢复房间或战斗 |
| 架构 | 玩家系统 Entry 已接通。BaseSystem 仍缺正式 Entry，仓库、商店和终局成长未接入 |

牌组提示、确认窗、双牌组布局、拖放与滚动手感仍需负责人实机验收。攻击与受击表现为占位。蓄力、崩势步、致命斩击已有下一次攻击增伤，其他 CardBuff 持续时间、次数消耗与共享状态规则仍待设计。

## 试玩版前的开发版本 · 个人测试目标

**计划状态**　优先让项目负责人从开局就能使用全部 8 处基地设施，验证整备、远征、带回战利品、分解、生产、再次出征的循环。下列内容为执行计划，现有原型仅接通部分交互。

| 开发版设施 | 首轮可操作的测试目标 |
| --- | --- |
| 远征入口 | 用当前武器与实战牌组出征，结束后能再次出发 |
| 武器架 | 存放、切换武器并调整各自的双牌组 |
| 商店 | 领取免费武器，购买道具，检验失去武器后的恢复路径 |
| 仓库 | 查看完整战利品、承重、材料余额及扩容效果 |
| 分解台 | 选择物品与件数，预览产出，分解并释放承重 |
| 锻造台 | 强化武器、升级斧头，检查下次远征的变化 |
| 基地卡牌工作台 | 升级或删除已有卡牌，核对指定实例的变化 |
| 医疗台 | 制作治疗道具，验证消耗与远征恢复效果 |

**版本边界**　开发版跳过设施修复门槛。全开放只针对设施可用状态，保留资源消耗、容量、首次远征后才开放武器丢弃与分解、最后一把武器保护等独立规则。试玩版按 [GAME_DESIGN.md 第 4 节](GAME_DESIGN.md) 恢复锻造台、基地卡牌工作台和医疗台的一次性修复流程，另测从零起步。开发版全开放的进度不得覆盖试玩版初始状态。

**本地存档**　由负责人明确宣布开发阶段切换。仅在主档和固定恢复副本都不存在时创建新档。旧 `player_cards.json` 留在原处，不加载、不迁移、不兑换。主档缺失可从 `.json.bak` 恢复前一版，损坏或版本不匹配时拒绝覆盖。普通启动、更新或读档失败不触发删档。此决定仅适用于开发期，不能据此清除发行后的玩家存档。

## 当前阶段推进顺序

1. **准备设施与数据方案。** 盘点现有出征入口和牌组编辑交互，列明各设施缺少的操作、状态归属、界面与存档影响。先给出开发版全开放的实现及测试方案，同时设计战利品与分解产出的 CSV 导入校验、全新本地存档和隔离测试方式。按仓库审批流程分批实施。
2. **优先打通基地设施。** 复用已有交互，按上表逐项接入。先让仓库、分解台与生产设施能用隔离测试数据完成一次投入和产出，再核对其他设施。只显示入口或占位窗口不算功能可测。
3. **接入真实远征收益。** 接入[首批战利品数据表](DESIGN_EXPEDITION.md)，验证拾取前预览、承重、存放、撤离保留原物品、部分分解及再次出征。检查死亡损失、仓库超重与恢复出征。按功能同步验证保存和重载，防止重复入账。
4. **项目负责人首轮实机测试。** 从各设施可用的基地开始，走完远征、回收、生产、再出征。记录哪些物品被放弃、哪些材料短缺或积压、哪些设施没有使用理由，以及升级能否改变下次决策。根据这些观察再确定配方、消耗、掉落与尚未确定的机制。
5. **按测试反馈推进战斗与地图。** 分批验证单资源、武器公共属性、卡牌效果与敌人预告，再接入开门观察、踏入开战、难度与敌人池、地图干预、任务链和奖励。具体试验参照[战斗与敌人](DESIGN_COMBAT.md)和[武器与卡牌](DESIGN_CARDS.md)。
6. **切回试玩版验收。** 验证设施修复与首次远征节奏、长期存档、房间入口及战斗开始检查点。按主设计第 70～71 节回归完整循环，最后安排表现和导出验证。

---

## 战斗与卡牌原型的对照基线

以下为远征入口的静态核对结果，供后续调参对照。体验目标、候选机制与算例见 [GAME_DESIGN](GAME_DESIGN.md) 第 25、33、38、40、41、62、68 节。讨论稿 0.1 中的快速斩击、普通斩击、重击分别对应资源名快砍、劈砍、重劈。

| 对照项 | 当前原型 |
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

Windows 调试 PCK 已验证 CSV 可读取。旧卡牌及武器在导出包中加载数量为零，另有旧场景 `DebugFreeCamera.tscn` 脚本路径失效。源工程远征启动仍报告 `CombatHUD` 血量控件引用缺失与战斗激活状态错误。这些问题在加入内容目录前的对照工程也能复现，完整试玩包仍待验收。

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
- 验证结果写在回复里。持续有效的约束才写回对应文档。不要追加运行记录、日志路径或截图清单。
