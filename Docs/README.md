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
| 状态及授权 | 第 01–03 批已实施，第三批主体已提交至 `2473c1f`，两项后续修复及回归测试尚未提交。第 04 批方案已记录，待负责人批准，尚未实施 |
| 已知差距 | 新目录已独立加载，但现有远征仍使用旧整数 ID、高脚杯测试物品与原型材料结算，尚未把完整战利品撤离入仓库；普通游玩中仓库库存仍主要需测试准备。仓库扩容消耗、武器分解与生产设施未实现 |
| 待验证 | 仓库与分解台有界面操作、滚动手感和布局仍待人工验收。正式掉落来源、权重与平衡数值待定 |
| 下一步 | 接手 Agent 核对下方第 04 批方案、工作区和负责人授权。范围一致且已明确批准时执行，否则先确认待批事项 |
| 完成条件 | 正式战利品可预览、拾取、存放、成功撤离入库，手动分解后可再次出征。验证失败恢复、重载和防重复入账 |

本表只保留当前工作。移交时原位替换受影响的行，进行中的任务写清已批准范围、涉及路径、已有证据及未验证项。仅在状态发生变化时更新，不累积任务历史。表格本身不能授予实施权限。

<details>
<summary><strong>第 04 批 · 正式战利品接入远征｜待审批实施方案</strong></summary>

**接手基线**　记录时分支为 `upgrade/godot-4.7-test`。请使用同一工作区，核对并保留第三批修复涉及的 `BaseSystem/UI/Scripts/WarehousePanel.gd`、`PlayerLoadoutSystem/player_profile_save_module.gd` 和 `Tests/PlayerLoadout/WarehouseTest.gd`。只检出上述提交会缺少快速确认误分解和混合版本存档误迁移的修复。修复后隔离环境曾通过内容 63、玩家档 69、仓库 150 项，第四批完成后需复跑。

**待负责人批准的三项**

1. 取消六个黄金高脚杯的运行时生成。只在调试构建且测试开关启用时，在初始房按木材、铁、精钢、皮革、布料、混合产出分组摆放现有 20 种正式战利品，每种一件。沿用 CSV 的真实重量与产量。此布局只供开发验证，发布构建不生成测试物品。
2. 停止撤离自动兑换材料和黄金。成功撤离只将转化储物箱内的完整物品按种类、件数并入基地仓库，材料在基地手动分解后才增加。
3. 保持本地 PROFILE 的 player_profile 模块 v2，保留既有库存、材料和 prototype_gold 兼容字段，停止新增黄金。不清档、不升级格式、不删除旧测试资源。

**玩法与边界**　依据 [主设计](GAME_DESIGN.md) 第 4.3、10.1、11、12.1、14–16 节及 [远征与基地](DESIGN_EXPEDITION.md)。复用 ContentCatalog 与 `Content/Core/` 三张 CSV。物品种类用完整 `StringName`，如 `core:loot/iron_bound_shield`，不硬编码命名空间限制。单件 `instance_id: int` 只在当次远征内有效。随身、储物箱、基地仓库分别读取玩家档上限，开发初值为 2、5、10 kg。重量按整数克计算。普通掉落来源与随机权重、破箱、任务奖励、死亡武器损失、魂结算、正式鉴定和工坊加载均不在本批。正式来源未定前，发布构建仍缺实际掉落来源。

**拟改动文件与职责**　复用现有 Entry、Manager、场景与信号，不增加系统或 Autoload。以下为拟实施边界，先核对现有调用方，需扩围时按 AGENTS.md 确认。

| 文件 | 实施要点 |
| --- | --- |
| 新增 `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd` | 集中定义 `ExpeditionLootView`、拾取预览与摆放请求。传递完整 ID、名称、可选图标、件数、单件克重、全部单件材料产出、当前承重及所需位置或实例身份。为 World、远征和 UI 共用独立数据，避免各自重算收益或借出库存 |
| `ExpeditionSystem/Scripts/expedition_system.gd`、`Scripts/RefCounted/ExpeditionPlayerData.gd` | Entry 的 `initialize_player_data(request)` 校验目录就绪并注入只读定义。Manager 经 `initialize_from_weapon()` 创建武器副本、空容器和两项独立上限，依赖无效则返回失败，不发布半初始化状态 |
| `Scripts/RefCounted/ExpeditionLootCargo.gd` | `initialize()` 接收正式定义。`try_add_loot()`、`try_deposit()` 按完整 ID 和数量校验，`try_deposit_instance()`、`try_deposit_all()` 经 `_deposit_instances()` 先验承重再整批移动，保留整数实例 ID。`_make_snapshot()` 返回独立的实例映射、按完整 ID 汇总的件数、重量和容量 |
| `ExpeditionSystem/ExpeditionSystem.tscn`、`ExpeditionSystem/Scripts/ExpeditionManager.gd` | 移除旧目录绑定、`enable_test_goblets`、专用资源、坐标与生成逻辑，新增开发摆放开关。调整 `initialize_player_data()`、`_on_initial_room_assembled()`、`clear_player_data()`，兼容入树前注入及直接运行，每张新地图只摆一次。`_on_loot_pickup_requested()` 复核目标、范围和请求，入包成功才移除物品。`_cargo_display()` 为背包按种类汇总，为储物箱保留逐件身份。`build_extraction_settlement(operation_id)` 只从箱内快照生成候选结果 |
| `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd` | `place_loot_pickup()`、`place_initial_room_loot()` 接收正式摆放数据，校验房间和位置，失败撤下本批已摆节点。沿用最近有效目标与 F 键请求，随房间清理 |
| `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd`、`ExpeditionSystem/WorldSystem/RoomSystem/Prefab/LootPickup.tscn` | 更新 item_id 类型、`is_player_in_range()`、`configure_interaction()`、`show_status()`、Prompt 与 Visual。拾取前即展示名称、单重、全部材料名称及单件产量、随身承重和 F 提示。图标缺失用占位。拒绝时显示原因并保留物品，成功沿用 `mark_claimed()` 防重复 |
| `BaseSystem/UI/Scripts/PlayerMenu.gd`、`ExpeditionSystem/UISystem/Scripts/ConversionStoragePanel.gd` | `_build_inventory()`、`_show_item()` 改读动态材料列表，兼容基地空背包。`_rebuild_rows()` 显示正式物品，保留单件拖动、全部存放和转存后刷新 |
| `ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd` | `_init()` 保留 operation_id、succeeded、failure_reason，用 `loot_quantities` 独立副本替换 wood、iron、steel、gold。空箱可成功，失败结果不携带收益 |
| `Scripts/GameManager.gd`、`PlayerLoadoutSystem/player_loadout_manager.gd`、`PlayerLoadoutSystem/warehouse_calculator.gd` | `_on_extraction_requested()` 核对当前场景与操作 ID、准备基地、更新失败提示。沿用 PlayerLoadoutSystem 的公开 `commit_extraction(result) -> bool`，内部 Manager 检查活动标记并复制玩家档。新增 `merge_loot()` 只在候选库存合并箱内数量，校验完整引用、正整数、累加及重量溢出，返回成败。允许合法超重，清除活动标记并一次 `_commit()` |
| 新增 `Tests/Expedition/ExpeditionLootTest.gd`，修改 `Tests/PlayerLoadout/PlayerLoadoutTest.gd` | 独立验证跨场景拾取、转存和撤离链路。替换旧四材料结算构造与断言，覆盖重载、失败重试及重复请求。新增脚本 UID 由 Godot 生成 |
| `Docs/README.md`、`Docs/CODEMAP.md`、`Docs/SYSTEM_REGISTRY.md`、`Docs/DESIGN_EXPEDITION.md` | 验证后按职责更新交接、导航、实际契约和批准的开发摆放边界。原位替换本折叠区，不追加执行历史 |

**提交与恢复**　成功撤离丢弃随身物品。死亡、主动放弃及调试 L 返回均不得带回本次战利品。保存前任一步失败走 `reject_extraction()`，保留随身、箱内、原档及活动标记，允许重试。保存成功走 `confirm_extraction_committed()`，之后切场失败只重试返回基地，禁止再次结算。仓库超重照常入库，整理至不高于上限后才允许新出征。

**验收**　按本页工具说明隔离用户数据，复跑三组回归和新增 `Tests/Expedition/ExpeditionLootTest.gd`。实际检查初始房无高脚杯、20 种各一件且不重复生成、拾取前预览与分解台一致、F 拾取、Tab 背包、单件及全部转存、两个容器满载与超重拒绝。核对空箱、死亡、保存失败、重复撤离、切场重试、仓库超重、重启及分解后再出征。检查快速改数量不误扣、v1 混入仓库字段被拒绝且原档不变。报告实际验证与未验范围，清理测试产物。

**核对算例**　分次搬运镶铁木盾 2 件和废弃铁锤 1 件入箱，另留木碗 3 件在身上。撤离后只增加箱内 3 件、3150 g，材料与黄金不变。回基地手动分解这 3 件后应释放 3150 g，木材 +14、铁 +12。

</details>

## 当前实现与目标的差距

以下为代码定位与原型基线，未代表本轮实机验收。

| 领域 | 现有路径与边界 |
| --- | --- |
| 基地 | [Base.gd](../BaseSystem/Scripts/Base.gd) 处理四设施最近目标与 E 交互：远征入口确认、双牌组编辑、仓库只读窗口、分解台面板，以及 Tab 玩家菜单。各模态互斥并恢复控制与鼠标；视觉手感待实机验收 |
| 远征 | World 与 Battle 交替运行，已有发现地图、工作台、魂钱包、牌组副本与战斗生命写回。远征工作台与基地卡牌工作台分开核对 |
| 物品 | 基地仓库按完整内容 ID 在 `warehouse_loot` 堆叠战利品并计算克重；远征随身与存放仍由 [ExpeditionLootCargo.gd](../Scripts/RefCounted/ExpeditionLootCargo.gd) 管理，撤离入库尚未接入 |
| 结算 | [GameManager.gd](../Scripts/GameManager.gd) 协调 E 撤离，提交前失败可拒绝，保存成功后切场失败只重试返回。开发环境 L 返回不结算收益，死亡确认另走返回流程；`commit_extraction()` 保留原型材料结算逻辑 |
| 长期数据 | [PlayerLoadoutSystem](../PlayerLoadoutSystem/player_loadout_system.gd) 统一处理档案、仓库快照、分解预览/提交、牌组和出征交接。分解成功才保存并递增运行期 revision；仓库超重时拒绝新出征与 prepare，已有中断活动标记的恢复路径不拦截 |
| 本地保存 | `user://saves/player_profile.json` 全局 format_version 仍为 1，`player_profile` 模块升级为 schema v2，新增 `warehouse_loot` 与 `warehouse_limit_grams`。合法 v1 读档时在内存补空库存和 `NewGame.tres` 的 10,000 g 测试上限，下次正常保存才写回 v2，不删档、不读旧 `player_cards.json`。材料与魂不计仓库承重，原型高脚杯收益独立计数 |
| 架构 | 玩家系统 Entry 已接通。BaseSystem 仍缺正式 Entry，现有 Base 场景协调器已接入仓库与分解台，商店和终局成长未接入 |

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
- 仓库与分解回归命令为 `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/PlayerLoadout/WarehouseTest.gd`。覆盖计算溢出、批量分解、写入回滚、v1/v2 迁移保护及注入独立存档 Manager 的真实 `Base.tscn` 交互；确认无脚本异常、退出码为 0 且 `WAREHOUSE_RESULT` 显示 `failures=0`。
- 验证结果写在回复里。持续有效的约束才写回对应文档。不要追加运行记录、日志路径或截图清单。
