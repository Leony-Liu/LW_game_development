# System Registry

本表记录项目负责人已批准的 System / Subsystem 分类及当前实现状态。代码现状以真实工作区为准；未完成的边界不表示符合 `Docs/CODE_STANDARDS.md`。

| Approved boundary | Classification | Entry | Manager / current coordinator | Status |
| --- | --- | --- | --- | --- |
| GameManager | Application Flow Coordinator | 不适用 | `Scripts/GameManager.gd` | 应用流程协调器，不是正式 System |
| PlayerLoadoutSystem | Top-Level System | `PlayerLoadoutSystem/player_loadout_system.gd`（Autoload） | `PlayerLoadoutSystem/player_loadout_manager.gd`（内部 RefCounted） | 玩家档 v2、基地仓库快照与手动分解、牌组转移、箱内战利品入库和超重出征限制已接通。文件读写由 SaveManager 负责 |
| BaseSystem | Top-Level System | 待实现 | `BaseSystem/Scripts/Base.gd`（现有实现） | Entry 与正式边界待后续任务；现有协调器已接入仓库与分解台意图转发 |
| ExpeditionSystem | Top-Level System | `ExpeditionSystem/Scripts/expedition_system.gd`，附着于 `ExpeditionSystem/ExpeditionSystem.tscn` 根节点 | `ExpeditionSystem/Scripts/ExpeditionManager.gd`，内部子节点 | 应用层 Entry 已实现；正式战利品定义注入、开发验证摆放、拾取/转存、箱内结算与操作身份保护已接通；子 Subsystem Entry 尚未接通，不视为全面符合标准 |
| WorldSystem | ExpeditionSystem 的 Subsystem | 待 R2.2 | `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`（现有实现） | 父 Manager 仍直接调用现有 WorldManager；已承接正式摆放数据、房间/坐标校验、最近 F 目标查询与随房清理 |
| BattleSystem | ExpeditionSystem 的 Subsystem | 待 R2.3 | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`（现有实现） | 父 Manager 仍直接调用现有 BattleManager |
| CardSystem | BattleSystem 的 Subsystem | 待后续任务 | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`（现有实现） | Entry 待实现 |
| EntitySystem | BattleSystem 的 Subsystem | 待后续任务 | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`（现有实现） | Entry 待实现 |
| Workbench | ExpeditionSystem 的 Component | 不需要 | `Scripts/RefCounted/CardWorkbenchSession.gd` 等现有实现 | 内部 Component，不是 Subsystem |

## ExpeditionSystem 当前对外契约

- `initialize_player_data(ExpeditionInitializationRequest) -> ExpeditionInitializationResult`：校验正式内容目录就绪并注入 `ContentCatalog` 的只读战利品/材料定义；来源武器为同步调用期间的只读共享引用；Manager 经 `ExpeditionPlayerData` 创建独立副本、空容器与两项独立承重，依赖无效不发布半初始化状态。
- `can_return_to_base() -> bool`：保留 Manager 的 debug 与探索状态校验。
- `is_extraction_pending(operation_id) -> bool`、`reject_extraction(ExpeditionExtractionRejectionRequest) -> bool`：保留操作身份及过期请求保护。
- `build_extraction_settlement(operation_id) -> ExtractionSettlement`：只从转化储物箱快照生成 `loot_quantities` 候选，不读取随身物品、不转换材料或黄金，见 `ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd`；空箱可成功，失败结果不携带收益。应用层保存成功后调用 `confirm_extraction_committed(operation_id) -> bool`。
- `is_extraction_return_pending(operation_id) -> bool`、`show_extraction_return_retry(operation_id) -> void` 与 `extraction_return_retry_requested(ExpeditionExtractionRequestedEvent)`：已提交后的返回重试只走切场路径。
- `abort_failed_initialization()`：直接 Editor 启动失败时清理玩家数据并停用探索控制。
- 向应用层转发 `death_confirmed`、`return_to_base_requested`、`extraction_requested(ExpeditionExtractionRequestedEvent)` 与 `extraction_return_retry_requested(...)`；撤离 Event 保留原 `operation_id`，并不表示结算完成。开发验证摆放仅在调试构建且 `enable_test_loot_layout` 启用时生成，每张新地图至多一次。

## PlayerLoadoutSystem 当前对外契约

- `open_profile()` 打开或首次创建本地档（PROFILE 模块 schema v2）；`get_weapon_snapshot()` 返回独立武器副本；`get_material_balances()` 保留旧面板四个显示键的兼容接口。
- `get_warehouse_snapshot() -> WarehouseSnapshot`、`preview_dismantle(DismantleRequest) -> DismantlePreview`、`dismantle_loot(DismantleRequest) -> DismantleResult`、`get_expedition_block_reason() -> String` 支撑基地仓库与分解台。契约定义位于 `PlayerLoadoutSystem/warehouse_contracts.gd`，快照和结果均为独立副本。
- 仓库按完整内容 ID 堆叠战利品数量并占用克重，材料与魂不占重。预览不写盘；确认按当前运行期 revision 和最新 CSV 定义复核，在候选档扣物品、加材料后单次 `_commit()`，成功才替换状态并递增 revision。拒绝远征中、重入、过期 revision、空选择、未知引用、非法或超库存件数与数值溢出；写入失败保留原仓库和材料并允许重试。
- `prepare_expedition()` 对超重的新出征返回 null，`get_expedition_block_reason()` 给出需减轻克数与分解台位置；`save_with_expedition_marker(true)` 同样拦截超重的新置标记。已存在活动标记的中断恢复不被仓库超重拦截。
- `commit_extraction(result) -> bool` 只接受活动远征的成功结算：内部复制玩家档，经 `warehouse_calculator.merge_loot()` 校验完整引用、正整数、累加与重量溢出后才合并箱内战利品，清除活动标记并单次 `_commit()`。合法超重照常入库；材料与 `prototype_gold` 不变，旧测试资源与 v2 字段保留。
- `transfer_card(TransferRequest) -> TransferResult` 校验武器、来源和卡牌 UID，候选档落盘后返回新快照。长期实例身份按 UID 保持。
- 存档迁移契约：`SaveModule.migrate_save_data(scope, data)` 默认只接受当前 schema 版本；`SaveManager` 读档时先迁移再校验、写后回读只接受当前版本。`PlayerProfileSaveModule` 仅对合法 v1 副本补空库存与初始承重（10,000 g 开发测试值），下次正常保存才写回 v2。

`ExpeditionManager` 对 World/Battle Manager 的直接调用仍是已知待迁移边界。`Docs/ARCHITECTURE.md` 在代码重构阶段冻结，待独立文档任务更新。
