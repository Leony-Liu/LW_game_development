# CODEMAP

## 0. Purpose and usage

This is the repository navigation map for developers and agents. Use it before a broad repository search: locate the likely implementation files here, then inspect those real files. Real workspace files override this document. This file does not define gameplay rules, architecture rules, milestone status, or production scope.

早期核对日期为 2026-10-28，以下按任务局部维护。当前导航包括武器双牌组、玩家存档、主菜单、Base 设施 F/确认/编辑、远征 L 和开门战斗；P 临时入口已移除。未重做全仓审计；早期 52 脚本/22 场景/12 资源仅是历史基线，不是当前总量。逻辑证据与历史记录见 `Docs/ARCHITECTURE.md` 第 12 节。`[LIVE]` 表示保存接线，`[SOURCE]` 表示源码证据，均不代表视觉验收。

```text
task
-> Docs/CODEMAP.md
-> relevant Docs/ARCHITECTURE.md or Docs/GAME_DESIGN.md section when needed and present
-> real files
-> targeted search only if necessary
```

## 1. Project entry points

| Entry | Class / attachment | Primary role | Inspect when |
| --- | --- | --- | --- |
| `project.godot` | Godot project configuration | Main scene, Autoloads, input map, plugins, project settings | Any entry-point, global-service, configuration, or input task |
| `MainMenuSystem/MainMenu.tscn` | Root `MainMenu`; `MainMenu.gd`, `Control` | Configured main scene (`uid://cu8ebs30en5qs`); Start/Quit buttons | Start calls GameManager; Base normally, fresh Expedition on interrupted-session marker |
| `BaseSystem/Base.tscn` | Root `Base`; `Node3D`, `BaseSystem/Scripts/Base.gd` | Field, 5 facilities (testentrance, testcardeditor, Warehouse, DismantleStation, MedicalStation each with InteractionArea), PlayerVisual, BaseUI | Nearest Area3D target + F opens confirmation/editor/warehouse/dismantle/medical station; ESC restores control; only entrance confirm calls GameManager.start_expedition() |
| `Scripts/GameManager.gd` | Autoload `GameManager`; `Node` | Application flow and save-before-transition coordination | `start_game()`, `start_expedition()`, debug `return_to_base()` (marker only), separate `_on_expedition_death_confirmed()` / `_on_death_return_retry_requested()` |
| `Scripts/SaveManager.gd` | Autoload `SaveManager`; `Node` | Save slots, module registry, checked JSON I/O | Atomic file commit; bool operation results; legacy BattleSaveModule remains inactive |
| `PlayerLoadoutSystem/player_loadout_system.gd` | Autoload `PlayerLoadoutSystem`; after static databases | Player persistence, warehouse, consumable and base craft Entry | open_profile, weapon/warehouse/consumable snapshots, dismantle preview/commit, consumable withdraw/deposit/equip/unequip/swap, `get_base_craft_snapshot()` / `preview_base_craft()` / `craft_base_consumables()` (05C), `prepare_expedition()`, `commit_extraction()`, `commit_expedition_loss()`, marker and block reason |
| `PlayerLoadoutSystem/warehouse_contracts.gd` / `warehouse_calculator.gd` | RefCounted contracts and Manager-owned calculator Component | WarehouseSnapshot / MaterialView / Dismantle Request-Preview-Result; checked math, weight, preview, apply, and candidate warehouse `merge_loot()` |
| `PlayerLoadoutSystem/consumable_contracts.gd` / `consumable_calculator.gd` | RefCounted consumable contracts and pure calculator Components | ConsumableSnapshot / ConsumableItemView / transfer, slot & action result packets; container-level `*_containers` equip/unequip/swap, `normalize_carried_containers`, `apply_consume_unequipped`/`apply_consume_slot`, `build_carried_snapshot`; three mutually exclusive containers, 8-item cap and 4 slots. 05C adds `BaseCraft*` snapshot/recipe/material/request/preview/result packets and `build_base_craft_snapshot` / `preview_base_craft` / `apply_base_craft` (optional `material_definitions`/`base_recipes` constructor args; legacy 1-arg calls unaffected) |
| `Scripts/Content/ContentCatalog.gd` | Autoload `ContentCatalog` | Official read-only CSV definitions | Material, loot and consumable queries, base/expedition recipe queries, initialization state |
| `Scripts/CardData/AllCardData.gd` | Autoload `AllCardData`; `Node` | Loads `CardData` resources by ID | Card lookup, card database, persistent card construction |
| `Scripts/WeaponData/AllWeaponData.gd` | Autoload `AllWeaponData`; `Node`, after `AllCardData` | Validates and indexes static `WeaponData` | Two starting arrays; testweapon 3001; missing optional card references warn and skip during creation |
| `Scripts/EnemyData/AllEnemyData.gd` | Autoload `AllEnemyData`; `Node` | Loads `EnemyData` resources by ID | Enemy lookup, map enemy assignment, battle entity setup |
| `ExpeditionSystem/ExpeditionSystem.tscn` | Top-level root; `ExpeditionSystem/Scripts/expedition_system.gd` Entry | Expedition assembly and application-facing boundary | Expedition, World/Battle composition, or saved node-reference wiring |
| `ExpeditionSystem/Scripts/expedition_system.gd` | Root Entry; `ExpeditionSystem` | Typed initialization, exploration consumable operations, terminal queries, extraction/death return settlement & retry, failure abort, and outward signals | `GameManager` and Expedition UI boundary; see `Docs/SYSTEM_REGISTRY.md` |
| `ExpeditionSystem/Scripts/ExpeditionInitializationRequest.gd`, `ExpeditionInitializationResult.gd`, `ExpeditionExtractionRequestedEvent.gd`, `ExpeditionExtractionRejectionRequest.gd`, `ExpeditionExtractionSettlement.gd` | Typed public contracts | Initialization (incl. `backpack_consumables` / `quick_slots`), extraction event, and extraction candidate result (`loot_quantities` + final `backpack_consumables` / `quick_slots`) payloads | Application-level Expedition calls/events |
| `ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd` | Expedition consumable contracts (`ExpeditionConsumableUseRequest`, `ExpeditionConsumableSnapshot`, `ExpeditionConsumableResult`, `BattleConsumableUseRequest`, `BattleConsumableUseResult`) | Exploration use/slot requests & HP snapshot; battle quick-slot use request (`for_slot`) and result packet (`success`/`error`/`message`/`healed_amount`/`cooldown_end_time`/`current_time`) | Exploration use UI, `BattleManager` (battle use contract), `ExpeditionManager`, `ExpeditionSystem` Entry |
| `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd` | Runtime data contracts (`ExpeditionLootView`, pickup preview, container view, placement request) | Formal loot display, F preview, placement and UI snapshots | Loot pickup, cargo display, PlayerMenu, ConversionStoragePanel |
| `ExpeditionSystem/Scripts/ExpeditionManager.gd` | Attached to `ExpeditionManager`; `Node` | Expedition-level World/Battle/loot/consumable coordination, exploration gate, terminal state lifecycle and development layout | Explore/Battle handoff, exploration consumable gate & UI intent handlers, cargo display, F pickup, extraction/death settlement coordination, map loot placement |
| `ExpeditionSystem/BattleSystem/BattleSystem.tscn` | Root script `BattleManager.gd` | Resident battle subsystem assembly | Battle scene wiring and subsystem ownership |
| `tools/godot_cli.ps1` | PowerShell wrapper | Canonical Godot 4.7.2 CLI entry point | Automated parse, load, editor, or targeted scene validation |

Configured Autoloads in `project.godot`:

```text
GameManager      -> Scripts/GameManager.gd
SaveManager      -> Scripts/SaveManager.gd
ContentCatalog   -> Scripts/Content/ContentCatalog.gd
AllCardData      -> Scripts/CardData/AllCardData.gd
AllWeaponData    -> Scripts/WeaponData/AllWeaponData.gd (after AllCardData)
AllEnemyData     -> Scripts/EnemyData/AllEnemyData.gd
PlayerLoadoutSystem -> PlayerLoadoutSystem/player_loadout_system.gd (after static databases)
godot_mcp_runtime -> development infrastructure, not gameplay ownership
```

### 官方材料与战利品

- 编辑 [materials.csv](../Content/Core/materials.csv)、[loot.csv](../Content/Core/loot.csv)、[loot_yields.csv](../Content/Core/loot_yields.csv)、[consumables.csv](../Content/Core/consumables.csv)、[base_recipes.csv](../Content/Core/base_recipes.csv)、[expedition_recipes.csv](../Content/Core/expedition_recipes.csv)。UTF-8，表头按名称匹配。局部 ID 使用小写英文开头，后接小写英文、数字或下划线。单件重量、每项分解产量、恢复量 `heal_amount`、基地材料数量与远征魂费用 `soul_cost` 必须是正整数。图标可空，非空时相对 `Content/Core/`。
- `Scripts/Content/ContentID.gd` 解析 `namespace:type/local_id`。例如 `core:loot/wooden_bowl`、`core:consumable/small_syringe`（类型段 `consumable`）。本批只加载 core，跨包语法不代表已启用第三方包。
- `Scripts/Content/ContentLoader.gd` 先校验六张表及跨表引用，再构建同目录下 `MaterialDefinition.gd`、`LootDefinition.gd`、`ConsumableDefinition.gd` 的内存实例和独立配方副本。任一表失败时 `LoadResult` 的 5 个数据字典全空，启动时 `ContentCatalog` 只发布完整目录。修改 CSV 后重启游戏。保留 CSV 的 Keep 导入设置及 `export_presets.cfg` 的原始文件包含规则（`Content/Core/*.csv` 已覆盖 6 表）。
- 消耗品静态参数由 `ConsumableDefinition` 只读 getter 提供（`get_heal_amount()`、`get_cooldown_group()`、`get_cooldown_duration()` 等），不含重量、背包容量、快捷栏槽位或运行时冷却状态；`cooldown_duration` 是整数战斗逻辑时间（非现实秒，>=1），同组可配置不同时长，当前四档血针均为组 `&"healing"`。查询入口 `ContentCatalog.get_consumable()`（未知返回 `null`）。
- 配方只含成本不含效果：每份产出固定 1 件。基地配方 `get_base_recipe(id)` 返回材料完整 `StringName` ID 到数量的独立副本（每个消耗品必填至少一项，未知/无配方返回空表），列表用 `get_base_recipe_ids()`。远征制作按 `expedition_recipes.csv` 是否有行决定：`has_expedition_recipe()`、`get_expedition_recipe_ids()`、`get_expedition_soul_cost()`（不可远征制作或未知 ID 返回 `-1`；特制血针不可远征制作）。
- 正式战利品由 `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd` 在展示、放置与 UI 间传递独立视图。`ExpeditionManager` 从 Entry 注入的 `ContentCatalog` 定义生成视图、校验 ID 与重量；`ExpeditionLootCargo` 使用完整 `StringName` 与整数实例 ID，不读取旧原型目录。
- 初始房开发验证摆放由 `ExpeditionManager.enable_test_loot_layout` 控制，仅在调试构建且开关启用时按木材、铁、精钢、皮革、布料、混合产出分组，每种 20 种正式战利品各一件。每张新地图至多摆一次；发布构建不生成测试物品。
- 旧远征入口 `Scripts/ExpeditionItemData/ExpeditionItemCatalog.gd`、`ExpeditionItemData` 与 `Tests/Fixtures/ExpeditionItems/` 仅保留旧原型/测试夹具，不再由 Expedition 加载或生成。不要将正式配置复制到旧目录。

### Current input routes

| Input | Source and route |
| --- | --- |
| F / `interact` in Base | `project.godot` → `BaseSystem/Scripts/Base.gd`; proximity to one of 5 facilities (incl. MedicalStation), nearest target only; entrance confirm checks get_expedition_block_reason() before GameManager.start_expedition(); Esc closes player menu/warehouse/dismantle/medical station in _input (medical station closes on Esc even while SpinBox LineEdit has focus); Tab in medical modal is consumed for mutual exclusion, in-panel keyboard traversal uses arrow keys + Enter |
| Tab / `toggle_weapon_deck_viewer` | Physical Tab → Base `_input()` (`open_base_menu`) or ExpeditionManager `_input()` (`open_expedition_menu`, default `战利品` subcategory, switch `战利品`/`消耗品` inside left Inventory column); Tab / Esc / close button closes |
| 1–4 number keys / `combat_quick_slot_1`～`4` | `project.godot`（`physical_keycode` 49–52，主键盘数字键）→ `BattleManager._unhandled_input()`（仅 `is_battle_active` 且非 echo；过滤长按 echo）→ 统一 `request_battle_consumable_use(...for_slot(i))` 并 `set_input_as_handled()`；Base 与 EXPLORE 中仍不绑定、不使用也不改库存（05B-1 探索用药仍走 Tab `使用血针` 按钮；基地/探索内 1～4 测试断言保持通过） |
| M / `toggle_expedition_map` | Physical M → ExpeditionManager `_input()`; toggles ExpeditionMap only in idle EXPLORE; no Esc shortcut; mutually exclusive with the deck viewer |
| P / `start_expedition` | Legacy InputMap declaration remains, but no active gameplay input handler was found; it does not create a return/extraction bypass. Use the Base entrance facility |
| F / `interact` at initial-room extraction facility | WorldManager's shared nearest-target dispatch → ExtractionFacility → BattleRoom → RoomSet → WorldManager → ExpeditionManager.request_extraction() → GameManager; via ExpeditionSystem. See settlement and retry below |
| F / `interact` at loot pickup | `WorldManager._unhandled_key_input()` rechecks the shared target before pickup; `ExpeditionManager._refresh_loot_preview()` supplies the formal preview + current carried weight; F emits the pickup intent and only successful `try_add_loot()` claims/removes the item |
| F / `interact` at conversion storage | WorldManager's nearest-target dispatch → `ConversionStorageFacility` → `conversion_storage_requested` → `ExpeditionManager._on_conversion_storage_requested()` opens `ConversionStoragePanel`; single-instance drag or deposit-all only submits intent to cargo |
| L / `return_to_base` | Development only: `OS.is_debug_build()` guards input/eligibility and `GameManager.return_to_base()`; saves `active=false` via `save_with_expedition_marker(false)` keeping departure `backpack_consumables`/`quick_slots` (no death loss, no in-run consumable write-back, no loot settlement); distinct from death path; release cannot use it |
| F / `combat_draw_to_full`, Space / `combat_advance_time` | `project.godot` → `BattleManager._unhandled_input()`; battle input gates remain owned by BattleManager; 战斗四槽按钮 `focus_mode = 0` 不抢 Space/焦点 |
| WASD / mouse / Shift / Esc | Shared `PlayerController.gd` and `HeadController.gd` in `PlayerVisual.tscn`; Base has no separate movement implementation |
| F door / workbench / storage interaction | `WorldManager._unhandled_key_input()` reuses `interact`; nearest valid door/facility/storage/loot, path tie-break, one consumed press. Managed Door/ExtractionFacility disable local F listeners; standalone legacy paths remain. Workbench itself has no F listener |

## 2. Task routing / Fast lookup

**U02 屏幕提示**　`UI/InteractionPrompt.tscn` 与 `UI/InteractionPrompt.gd` 由 `BaseUI/Prompt` 和 `UISystem/InteractionPrompt` 分别实例化。基地 `Base._update_interaction_target()` → `BaseUI.show_prompt()`。远征 `WorldManager.update_interaction_targets()` → `ExpeditionManager._refresh_interaction_prompt()` → `show_action()` / `show_loot()` / `hide_prompt()`。战斗 F 仍走 `combat_draw_to_full`。测试见 `Tests/Expedition/ExpeditionLootTest.gd`。

Task 5C interaction: `WorldManager.update_interaction_targets()` / `get_active_interaction_target()` / `_unhandled_key_input()` query original DoorSet/RoomSet instances; `update_extraction_interaction()` remains a compatibility wrapper. Workbench signal route: CardWorkbenchFacility → BattleRoom.workbench_requested → RoomSet.workbench_requested → WorldManager.workbench_requested → ExpeditionManager._on_workbench_requested → open_workbench(). The selected workbench shows `[F] 使用卡牌工作台` via the shared screen prompt. `DoorSet.configure_interaction_player()` / `Door.configure_interaction_dispatch()` and ExtractionFacility.set_external_interaction_dispatch() remove duplicate input dispatch inside the Expedition. No new global manager or registry.

Task 5B placement (M01 updated): `WorldGenerator.generate()` / `_plan_random_enemies()` assigns per-cell enemies while protecting initial, workbench and reserved single-cell slots. `WorldManager.init_map()` validates data via `WorldGenerator.validate_map_data()` before assembly and requires `RoomSet.generate_workbench_facilities(1, workbench_rng)` to place exactly 1 workbench (local RNG seeded from `map_seed ^ 0x5bd1e995`). `RoomSet.get_eligible_workbench_rooms()` and `BattleRoom.can_host_workbench()` only allow single-cell `NORMAL` rooms with `get_configured_enemy_count() == 0` and registered scene identity; optional RNG and nonreplacement multi-count selection, completed-batch guard. `BattleRoom.tscn/WorkbenchFacilityMount` (anchor cell floor-top marker) + `BattleRoom.place_workbench_facility()` / `get_workbench_facility()` own the original facility scene. Placement does not handle input or prompts.

Task 5A workbench facility: `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/CardWorkbenchFacility.tscn` and `RoomSystem/Scripts/CardWorkbenchFacility.gd`. Independent Node3D, nonblocking primitive table, player-layer Area sphere radius 1.5 (layer 0/mask 1). Endpoint: configure_interaction(player, enabled), is_player_in_range(player), request_interaction() → interaction_requested. Disabled by default; no F listener, room placement, UI creation or save.

Task 4B workbench UI: `ExpeditionSystem/UISystem/CardWorkbench.tscn` + `UISystem/Scripts/CardWorkbench.gd`, persistent at `ExpeditionSystem/UISystem/CardWorkbench`, exported to ExpeditionManager. Open/close via `ExpeditionManager.open_workbench()` / `close_workbench()` (existing World exploration modal). Fixed 3 original `Card.tscn` instances use `CardLogic.display_card_data(CardData)` without instances/UIDs. Workbench child DeckEditor instances the existing WeaponDeckEditor scene for delete-confirm/adjust flows; Tab's original viewer remains independent. Facility input is handled by WorldManager.

Task 4A shared editor: `BaseSystem/UI/Scripts/WeaponDeckEditor.gd::setup_editor(weapon, mode, workbench_session)` binds the exact expedition weapon and its matching existing session. Modes: EDIT (legacy Base intent route), EXPEDITION_EDIT (existing CardContainer.transfer_to), EXPEDITION_DELETE_SELECT (typed card_selected_for_deletion only), COMBAT_VIEW (legacy open_combat_view). `get_weapon_instance()` / `refresh_weapon()` expose current context/refresh; `DeckType` maps to session deck IDs via `deck_id_for_type()`. `WeaponDeckCard.gd` adds left-click selection while disabling transfers in selection mode. One scene, no persistence or confirmation UI; lifecycle is validated against the session and callbacks disconnected on close.

Task 3B workbench business: `Scripts/RefCounted/CardWorkbenchSession.gd` → initialize(weapon, wallet, generator), begin_draw(), choose_card(index), delete_card(exact_instance, "combat_deck"/"reserve_deck"), get_pending_offer()/has_pending_offer(), get_weapon_instance(), clear(). Owned by ExpeditionPlayerData.get_workbench_session(); ExpeditionManager.get_workbench_session() exposes the same session. Player-data initialization now requires an injected pool Callable (manager supplies AllCardData.get_card_pool); Wallet.can_add_soul() is read-only refund preflight. Pending offers survive UI closure; 3 Soul draw, 1 Soul deletion refund, no saves. Future WeaponDeckEditor reuse must use expedition weapon and owner, bypassing Base persistence; no UI/facility added.

Task 3A card offers: `Scripts/CardData/AllCardData.gd::get_card_pool()` returns valid positive-ID CardData references, deduplicated by object identity. `Scripts/RefCounted/CardOfferGenerator.gd` takes the pool Callable and optional seeded RNG; `generate_offer()` returns exactly 3 independent uniform draws with replacement, or an empty typed array on failure. Example: `CardOfferGenerator.new(Callable(AllCardData, "get_card_pool"))`. No extra provider, instances, UIDs, payments or workbench UI.

Task 2 enemy Soul rewards: `Scripts/Resource/Enemy/R_EnemyData.gd` exports `soul_reward=2` (existing 1001/1002 inherit default). `ExpeditionSystem/Scripts/ExpeditionManager.gd` captures the active encounter reward, receives existing `BattleManager.battle_ended(bool)`, and calls `settle_active_encounter_reward()` → `add_soul()` → ExpeditionWallet. Encounter-local claim guard prevents duplicate/reentrant credit; zero is settled silently, invalid/defeated/aborted encounters give nothing. No reward UI, physical loot or persistence.

| Task / concern | Read first | Then inspect | Notes |
| --- | --- | --- | --- |
| Main scene / Autoloads / input map | `project.godot` | Referenced scene or Autoload script | Main scene is UID-backed; verify both config and scene |
| Main menu / application or Base <-> Expedition flow | `Scripts/GameManager.gd` | `MainMenuSystem/MainMenu.gd`, `PlayerLoadoutSystem/player_loadout_system.gd`, `BaseSystem/Base.tscn`, `BaseSystem/Scripts/Base.gd` | Normal Start enters Base; interrupted Start directly creates Expedition; entrance F confirmation uses start_expedition(); direct Editor expedition receives same handoff |
| Base facilities / warehouse / weapon deck editor | `BaseSystem/Scripts/Base.gd`, `BaseSystem/UI/BaseUI.tscn`, `BaseSystem/UI/WarehousePanel.tscn` | `BaseSystem/UI/WeaponDeckEditor.tscn`, `BaseSystem/UI/Scripts/WeaponDeckEditor.gd`, `BaseSystem/UI/Scripts/WeaponDeckCard.gd`, `BaseSystem/UI/Scripts/WeaponDeckRegion.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn`, `Scripts/RefCounted/CardContainer.gd` | Base submits transfer requests; separated upper combat grid and lower horizontal reserve row; adapter reuses CardLogic.display_instance with presentation_only; UID preserved, successful transfers commit immediately |
| Base consumable warehouse / backpack / 4-slot UI | `BaseSystem/Scripts/Base.gd`, `BaseSystem/UI/Scripts/BaseUI.gd`, `BaseSystem/UI/WarehousePanel.tscn`, `BaseSystem/UI/PlayerMenu.tscn` | `BaseSystem/UI/Scripts/WarehousePanel.gd`, `BaseSystem/UI/Scripts/PlayerMenu.gd`, `BaseSystem/UI/QuickSlotView.tscn`, `BaseSystem/UI/Scripts/QuickSlotView.gd`, `PlayerLoadoutSystem/consumable_contracts.gd`, `Tests/PlayerLoadout/WarehouseTest.gd` | WarehousePanel `VIEW` has `战利品`/`消耗品` category tabs (default `战利品`, `DISMANTLE` unchanged): warehouse stacks vs backpack unequipped stacks, SpinBox batch + `取 1`/`存 1`, capacity text, slot overview. PlayerMenu `open_base_menu()` shows unequipped rows (`BackpackItemRow` scene), `X/8 件` brush bar, fixed `QuickSlotView` slots (`%Slot1`–`%Slot4`), click equip/unequip/swap-pick and drag/drop (hides `%CategoryBar`/`%UseConsumableButton`); legacy `open_menu` still hides all consumable controls |
| Base medical station / syringe crafting | `BaseSystem/Scripts/Base.gd`, `BaseSystem/Base.tscn`, `BaseSystem/UI/MedicalStationPanel.tscn`, `BaseSystem/UI/Scripts/MedicalStationPanel.gd` | `BaseSystem/UI/Scripts/BaseUI.gd`, `BaseSystem/UI/BaseUI.tscn`, `PlayerLoadoutSystem/player_loadout_system.gd`, `PlayerLoadoutSystem/consumable_contracts.gd`, `PlayerLoadoutSystem/consumable_calculator.gd`, `Tests/PlayerLoadout/PlayerLoadoutTest.gd`, `Tests/PlayerLoadout/WarehouseTest.gd`, `Tests/Expedition/ExpeditionLootTest.gd` | `Facility/MedicalStation` at `(0, 0, 9.2)` with nonblocking `Visual` and `InteractionArea` (sphere r=2.5); prompt `[F]  使用医疗台`; `Modal.MEDICAL_STATION` (appended enum value 6) mutually exclusive with warehouse/dismantle/deck editor/expedition confirm/Tab menu; flow Panel → BaseUI → Base → `PlayerLoadoutSystem` Entry (`get_base_craft_snapshot`, `preview_base_craft`, `craft_base_consumables`); recipes injected from `ContentCatalog.get_base_recipe_ids()` at Entry `_ready()` via Manager into `ConsumableCalculator`; each unit yields 1, products go to `warehouse_consumables` only, schema v3 unchanged |
| Expedition consumable carry / exploration use / settlement | `ExpeditionSystem/Scripts/ExpeditionManager.gd`, `Scripts/RefCounted/ExpeditionPlayerData.gd`, `ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd` | `PlayerLoadoutSystem/consumable_calculator.gd`, `ExpeditionSystem/Scripts/expedition_system.gd`, `BaseSystem/UI/Scripts/PlayerMenu.gd` (`open_expedition_menu`), `Scripts/GameManager.gd`, `Tests/Expedition/ExpeditionLootTest.gd` | Runtime copies live in `ExpeditionPlayerData` (`_backpack_consumables`, `_quick_slots`, `_consumable_revision`) alongside HP; use heals `minf(max_hp, hp+heal)` with full-HP reject and clears slot (or decrements unequipped stack) without cooldown or saves; Manager `_can_operate_exploration_consumables()` gates state; `PlayerMenu` emits intents to same-scene `ExpeditionManager` (never `PlayerLoadoutSystem`); extraction writes remaining backpack/slots atomically with box loot; death `commit_expedition_loss()` clears them; debug L keeps departure snapshot |
| Battle consumables / 4-slot quickbar / logic cooldown | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd`, `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | `Scripts/RefCounted/ExpeditionPlayerData.gd` (`consume_battle_quick_slot`), `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` (`preview_player_heal`/`apply_player_heal`), `ExpeditionSystem/Scripts/ExpeditionConsumableContracts.gd` (`BattleConsumableUseRequest`/`BattleConsumableUseResult`), `PlayerLoadoutSystem/consumable_contracts.gd` (`ConsumableItemView.cooldown_group`), `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | 四槽按钮（`BattleQuickBar/Slot1..4`）与键盘 `combat_quick_slot_1..4` 都进 `BattleManager.request_battle_consumable_use`；窗口 `is_battle_consumable_window_open()` 复用 `_can_accept_player_control()`；父 Manager 注入 `ExpeditionPlayerData` 桥 `Callable` 而不被下层反调；清槽只动 `_quick_slots`，治疗直接加战斗实体 `hp`（胜利由 `hp.computed_value` → `BattleEndedEvent` → `commit_battle_health` 写回）；冷却组/时长来自 `ConsumableItemView`，结束时刻 `timeline.current_time + duration` 存于 `BattleManager` 本场字典，结束/失败/重开/离树清空。`QuickSlotView` 仅用于背包选择，不在战斗复用 |
| Read-only Combat Deck in Base / Expedition | `BaseSystem/UI/Scripts/WeaponDeckEditor.gd`, `BaseSystem/Scripts/Base.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | `BaseSystem/UI/BaseUI.tscn`, `ExpeditionSystem/ExpeditionSystem.tscn/UISystem/DeckEditor`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `Scripts/GameManager.gd` | One shared scene; open_for_edit / open_combat_view / close_editor; World begin/end_exploration_modal coordinates PlayerVisual; GameManager.is_scene_transition_pending reads the existing transition gate |
| Expedition lifecycle / World <-> Battle coordination | `ExpeditionSystem/Scripts/ExpeditionManager.gd` | `Scripts/RefCounted/ExpeditionPlayerData.gd`, `ExpeditionSystem/ExpeditionSystem.tscn`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | GameManager supplies persistent weapon source; ExpeditionPlayerData owns independent clone; each encounter uses latest expedition combat snapshot; victory continues exploration, death/return notify GameManager |
| Independent expedition weapon / deep copy | `Scripts/RefCounted/ExpeditionPlayerData.gd` | `Scripts/RefCounted/WeaponInstance.gd`, `Scripts/RefCounted/CardContainer.gd`, `Scripts/RefCounted/CardInstance.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | initialize_from_weapon / clone / clear; separate weapon, containers and cards; preserve UID/order/capacity/modifiers and static template references; no save or settlement |
| Persistent player / battle input | `PlayerLoadoutSystem/player_loadout_system.gd` | `Scripts/RefCounted/WeaponInstance.gd`, `Scripts/RefCounted/CardContainer.gd`, `PlayerLoadoutSystem/player_profile_save_module.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd` | WeaponInstance owns ordered combat/reserve containers; only combat goes to Battle; ExpeditionManager Inspector supplies current combat attributes |
| Initial weapon, warehouse limit and starter consumables / authored starting references | `Scripts/NewGame.tres`, `Scripts/Resource/NewGameConfig.gd` | `Scripts/GameManager.gd`, `PlayerLoadoutSystem/player_loadout_manager.gd`, `Scripts/WeaponData/Weapons/testweapon.tres` | initial_weapon_id 3001, initial_warehouse_limit_grams 10000 and initial_warehouse_consumables {core:consumable/small_syringe: 2} (dev test); used only when creating a new profile (limit also for v1 fill), never reset saved capacity or re-grant gift on load/migration |
| Map generation | `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd` | `Scripts/MapBlueprint.gd`, `ExpeditionSystem/WorldSystem/Scripts/RoomShapeCatalog.gd`, `ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd`, `ExpeditionSystem/Scripts/WorldMapContracts.gd`, `Scripts/EnemyData/AllEnemyData.gd` | `generate(bp, seed_value=0)` (random M01 double-budget or legacy count) and `generate_from_layout(bp, placements, seed_value=0)` return `{ok, error, seed, rooms: Dictionary[int, RoomData], doors: Dictionary, ...}`; `doors` values are `DoorLinkData`; failures return `ok=false` with empty `rooms`/`doors` and `push_error`; `validate_map_data(mapdata, blueprint=null, check_budgets=true) -> String` checks overlaps, budgets, connectivity, edge consistency and door legality |
| Discovery map / physical room occupancy | `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd` | `ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd`, `RoomSet.gd`, `ExpeditionSystem/Scripts/ExpeditionManager.gd`, `ExpeditionSystem/UISystem/ExpeditionMap.tscn`, `ExpeditionSystem/UISystem/Scripts/ExpeditionMap.gd` | No `RoomEntryArea`: `_update_player_occupancy()` maps real player position via `DungeonGrid.world_to_cell()` and `_room_id_by_cell` (derived cache rebuilt on `init_map`) to `player_room_id`/`player_cell`; `_discovered_room_ids` is the sole discovery truth (marked only on room change into an occupied room). `ExpeditionMap` draws each discovered room's merged outer boundary loops, gold diamond at `initial_cell` and green dot at actual `player_cell`; `RoomEntryArea` removed |
| World state / current room / encounter pre-flow | `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd` | `ExpeditionSystem/ExpeditionSystem.tscn`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`, `EnemyInstanceData.gd`, `ExpeditionSystem/Scripts/WorldMapContracts.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/DoorSet.gd` | `WorldManager.mapdata` is `{ok, error, seed, rooms, doors}`; `WorldManager._physics_process()` updates occupancy, retrigger blocks, proximity encounter and overhead warnings. `report_encounter(room_data, enemy_instance_id)` re-checks idle EXPLORE, same logical room, ALIVE instance, XZ distance ≤ `encounter_trigger_radius` (7.5 m) or same-room continuous segment distance + chest LOS, and `_encounter_retrigger_blocked`; emits `encounter_requested(EncounterRequest)`. No door-open encounter trigger; opening doors neither triggers combat nor reveals neighbor rooms |
| Room data / encounter state | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd` | `RoomData` holds unique `room_id`, `anchor_cell`, `_occupied_cells`/`_cell_set`, four-direction `EdgeType` (`SOLID_WALL=0`, `DOOR_WALL=1`, `INTERNAL_OPEN=2`), `room_type` and `EnemyInstanceData` list (≤1 per cell); `has_enemies` is a computed getter; `enemy_id`/`connected_doors`/`entry_direction` removed. `EnemyInstanceData` (`instance_id`, `room_id`, `cell`, `enemy_id` template ID, `State {ALIVE, ENGAGED, DEAD}`) mutates only via `RoomData.try_engage_enemy` / `release_enemy_engagement` / `mark_enemy_defeated`; `DEAD` records stay for identity audit within the run but `is_alive()`/views filter them out |
| Room assembly | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/RoomSet.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn`, `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/RoomCellStructure.tscn` | One `BattleRoom` (`Room_<room_id>`) per logical room at `Grid.cell_to_world_origin(anchor_cell)`; one `RoomCellStructure` per occupied cell holding floor/ceiling/rubble and wall mounts. `INTERNAL_OPEN` edges mount nothing on either side (no wall, DoorWall, Door or collision); `DOOR_WALL` mounts `DoorWall`; `SOLID_WALL` mounts `Wall`. `RoomSet` indexes by `RoomData` and relays facility signals; `DoorSet` builds `Door` instances from `DoorLinkData` |
| Door interaction (no encounter trigger) | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Door.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/DoorSet.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Door.tscn` | F interaction uses WorldManager shared nearest-target dispatch to open `Door` (`open` animation); doors auto-close beyond `auto_close_distance` (2.0 m). `DoorSet.door_opened_relay` is still declared for compatibility, but `WorldManager` no longer connects it for encounters; door opening only opens geometry, never triggers battle or discovery |
| Exploration movement / camera | `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerVisualManager.gd` | `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerController.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/HeadController.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/CameraBobMount.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/DebugFreeCamera.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` | Use the `PlayerVisual/` implementation, not the obsolete standalone debug scene |
| 远征开发修改器 | `ExpeditionSystem/ExpeditionSystem.tscn/RuntimeTuner` → `addons/runtime_tuner/RuntimeTuner.tscn`、`RuntimeTuner.gd` | 同目录 `TuningRow.tscn`、`TuningRow.gd`、`TuningPreset.gd`、`RenderTuning.gd`、`CombatUITuning.gd`；战斗布局契约 `ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd`；`Arts/Shader/Toon/StylizedToon.gdshader` | 调试构建。玩家页由 `ExpeditionSystem/Scripts/ExpeditionManager.gd` 接收意图，探索生命见 `Scripts/RefCounted/ExpeditionPlayerData.gd`，魂见同目录 `ExpeditionWallet.gd`。战斗开关经 `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` 下发到 `EntityManager`。遇敌调整经 `ExpeditionManager` 转交 `WorldManager` 的 `set_debug_encounter_radii()`。战斗 UI 调整（`Category.COMBAT_UI`，6 页 51 项）由 `RuntimeTuner._combat_ui`（`CombatUITuning.gd`）校验候选，经 `combat_layout_change_requested` 信号 → `ExpeditionManager._on_combat_layout_change_requested` → `BattleManager.apply_debug_layout()` → `CombatHUD.apply_layout()` 与 `CardManager.apply_hand_layout()` → `PlayerHandDeck.apply_hand_layout()`；手牌实际指标由 `PlayerHandDeck.hand_layout_metrics_changed` 信号经 CardManager/BattleManager/ExpeditionManager 逐级转发回 `RuntimeTuner.display_hand_layout_metrics`。独立预设 `user://debug/combat_ui_tuning.cfg`（版本 1，由 `CombatUITuning` 用 `ConfigFile` 读写），不接触视觉预设 `render_tuning.cfg`。浮窗 `ComicPostEffect.gd` 与灯光/提灯调试逻辑不变 |
| 远征二维左手试装 | `ExpeditionSystem/WorldSystem/PlayerVisual/FirstPersonHands.tscn`、同目录 `Scripts/FirstPersonHands.gd` | `Arts/FirstPerson/`、`Arts/Shader/Toon/FirstPersonHand.gdshader` | PlayerVisualManager 通过 use_hand_overlay 启用，LanternController 提供闪烁状态，tuner_hands 接入浮窗 |
| First-person lantern presentation | `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/Lantern.tscn` | `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/LanternController.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/oil_lantern_001_production.tscn`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerVisualManager.gd` | PlayerVisual forwards head pitch and movement; gravity and motion pivots move only the model and its local fill. The world light is at `PlayerCamera/Lantern/LanternLight`, while `set_lit(enabled)` controls lighting |
| Combat feedback / action completion | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | `ExpeditionSystem/Scripts/ExpeditionManager.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.gd`, `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd`、`ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerAttackFeedback.gd` | `_dispatch_action` 派发攻击。`Timeline.has_enemy_action_in_current_advance()` 区分命中放行与完整后摇。用 `_try_finish_action_presentation`、`_wait_transition` 查后续排期和实时动作间隔。右手双帧与特效在 `Arts/FirstPerson/`，攻击镜头在 `PlayerVisual.tscn` 的 `AttackMotionPivot` |
| Battle lifecycle | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | `ExpeditionSystem/BattleSystem/BattleSystem.tscn`, `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | `start_battle()` is the public start entry; `battle_ended` is the result signal; `BattleSystem.tscn` `UI` CanvasLayer defaults to `visible = false` and `BattleManager._ready()` applies hidden UI and locked input (`set_presentation_ready` is presentation gate only, returns false while `not _dependencies_ready`; `_ready()` dependency failure calls `_apply_initialization_failure_state()`) |
| Prototype combat HUD | `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn` | `ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/BattleSystem/BattleSystem.tscn`, `ExpeditionSystem/BattleSystem/Scripts/CombatUILayout.gd` | Edit hierarchy/style in HUD scene; `BattleManager._refresh_hud()` supplies values to `CombatHUD.display_state()`; HUD has no gameplay-system references. V05-A 布局包装：`EnemyStatus/EnemyHealthGroup`（血条专用包装，`IntentPlaceholders` 仍为 `EnemyStatus` 直接子节点）与 `ActionButtons/{DrawLayout,DiscardLayout,AdvanceLayout}` 普通 Control 包装按钮；`CombatHUD._capture_layout_baseline()` 记录一次锚点/offsets/scale/min_size/separation 基准，`get_layout_defaults()` / `can_apply_layout()` / `apply_layout()` 只接收 `CombatUILayout` 布局快照；调试入口 `BattleManager.get_debug_layout_defaults()` / `can_apply_debug_layout()` / `apply_debug_layout()` / `get_debug_hand_layout_metrics()` 均需 `OS.is_debug_build()` 且不改变战斗逻辑 |
| Timeline / logical time | `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/Scripts/CombatAction.gd` | Owns `current_time`, `action_line`, and advancement state |
| Enemy AI | `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`, `Scripts/Resource/Enemy/R_EnemyData.gd`, `Scripts/Resource/Enemy/R_EnemyAction.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | Converts `EnemyAction` resources to `CombatAction` |
| Entity initialization / action execution | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd`, `ExpeditionSystem/BattleSystem/Scripts/EntityData.gd`, `ExpeditionSystem/Scripts/CombatAction.gd` | Mediates entities, resources, AI, and action resolution |
| Attributes / damage / entity buffs | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeSet.gd`, `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/Attribute.gd`, `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeBuff.gd` | Damage/shield handling begins in `apply_attribute_impact()` |
| Unified battle action payload | `ExpeditionSystem/Scripts/CombatAction.gd` | Producers: `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd`; consumer: `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` | Crosses cards/AI, Timeline, and entity resolution |
| Player card-play flow | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Logic.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`, `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | UI requests; managers authorize and mutate state |
| Card pile state | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`, `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn` | Owns draw, hand, and discard piles |
| Battle-time card state | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd`, `ExpeditionSystem/Scripts/CombatAction.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | Mutable per-battle representation |
| Persistent card instance | `Scripts/RefCounted/CardInstance.gd` | `Scripts/Resource/Card/R_carddata.gd`, `Scripts/CardData/AllCardData.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | Carries `card_id`, `modifiers`, and `unique_id` outside active battle |
| Static card data | `Scripts/Resource/Card/R_carddata.gd` | `Scripts/CardData/AllCardData.gd`, `Scripts/CardData/Cards/` | `CardData` resource type and templates |
| Static weapon definitions / database | `Scripts/Resource/Weapon/R_weapondata.gd` | `Scripts/WeaponData/AllWeaponData.gd`, `Scripts/WeaponData/Weapons/` | id/name/description plus starting_combat_deck_card_ids / starting_reserve_deck_card_ids; testweapon 3001; initial selection in Scripts/NewGame.tres |
| Card buffs | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`, `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` | Runtime modifiers on individual cards or pending with `BattleManager` for the next attack |
| Enemy data | `Scripts/Resource/Enemy/R_EnemyData.gd` | `Scripts/Resource/Enemy/R_EnemyAction.gd`, `Scripts/EnemyData/AllEnemyData.gd`, `Scripts/EnemyData/EnemyDatas/` | Static enemy attributes and action pools |
| Formal loot pickup and storage | `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd`, `Scripts/RefCounted/ExpeditionLootCargo.gd` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd`, `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`, `ExpeditionSystem/UISystem/Scripts/ConversionStoragePanel.gd`, `BaseSystem/UI/Scripts/PlayerMenu.gd` | Full `StringName` IDs and integer instance IDs; `try_add_loot()`, `try_deposit()`, `try_deposit_instance()`, `try_deposit_all()`, `_deposit_instances()`, `_make_snapshot()`; F preview from `_refresh_loot_preview()`, container snapshots from `_cargo_display()` |
| Extraction settlement and retry | `Scripts/GameManager.gd`, `ExpeditionSystem/Scripts/expedition_system.gd` | `ExpeditionSystem/Scripts/ExpeditionExtractionSettlement.gd`, `PlayerLoadoutSystem/player_loadout_system.gd`, `PlayerLoadoutSystem/player_loadout_manager.gd`, `PlayerLoadoutSystem/warehouse_calculator.gd` | `build_extraction_settlement()` copies storage `loot_quantities` plus final runtime `backpack_consumables` / `quick_slots`; one `commit_extraction()` commit merges box loot into warehouse, replaces carried consumables & slots, clears active; preserves warehouse consumables/materials/prototype_gold, allows loot overweight; retry return never saves again |
| Death return / debug return separation | `Scripts/GameManager.gd` (`_on_expedition_death_confirmed`, `return_to_base`), `ExpeditionSystem/Scripts/ExpeditionManager.gd` (`can_commit_death_return`, `confirm_death_return_committed`, `_death_return_committed`) | `ExpeditionSystem/Scripts/expedition_system.gd`, `ExpeditionSystem/UISystem/Scripts/ExpeditionResultUI.gd` (`show_return_retry`, `show_death_return_status`) | `death_confirmed` → `commit_expedition_loss()` → `confirm_death_return_committed` → Base; pre-commit save failure keeps DEAD panel & active and retries via RestartButton; post-commit scene failure shows retry via shared `ExtractionRetryPanel` and `death_return_retry_requested` (only transitions, no save); debug L only clears marker |
| Save infrastructure | `Scripts/SaveManager.gd` | `Scripts/RefCounted/SaveModule.gd`, `PlayerLoadoutSystem/player_profile_save_module.gd` | Global format_version 1; PROFILE module schema v3 adds warehouse_consumables, backpack_consumables (unequipped only) and quick_slots on top of v2 fields; v1/v2 migrate on load only without gift, write-back verifies current schema; no room/battle checkpoint |
| Persistent player data | `PlayerLoadoutSystem/player_loadout_system.gd` | `PlayerLoadoutSystem/warehouse_contracts.gd`, `PlayerLoadoutSystem/consumable_contracts.gd`, `PlayerLoadoutSystem/warehouse_calculator.gd`, `PlayerLoadoutSystem/consumable_calculator.gd`, `PlayerLoadoutSystem/player_profile_save_module.gd` | open_profile(), get_warehouse_snapshot(), preview_dismantle(), dismantle_loot(), commit_extraction(), commit_expedition_loss(), merge_loot(), get_expedition_block_reason(), get_consumable_snapshot(), withdraw_consumables(), deposit_consumables(), equip_consumable(), unequip_consumable(), swap_quick_slots(), get_base_craft_snapshot(), preview_base_craft(), craft_base_consumables(), get_weapon_snapshot(), transfer_card(), prepare_expedition() |
| Card UI visuals / interaction | `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn` | `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Logic.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Interaction.gd`, `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Animation.gd` | Scene owns UI composition; `RuntimeCard` owns battle card state |
| Automated Godot validation | `tools/godot_cli.ps1` | Target `.gd` / `.tscn` plus `project.godot` | Use the smallest targeted CLI check that proves the task |

### 2.1 内容任务的最小起点

先读本行的创建与消费文件，再按具体影响追入第 3 节；不默认修改整条系统链。就绪等级、所有权与限制统一见 ARCHITECTURE 第 7、10–12 节。

| 任务 | 先看 / 最小文件组 | 需要扩大范围时才追入 | 定位注意事项 |
| --- | --- | --- | --- |
| 新增/修改基础伤害卡 | `Scripts/Resource/Card/R_carddata.gd`、`Scripts/CardData/Cards/`、`ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | `Scripts/CardData/AllCardData.gd`；WeaponData 的两个 starting 数组 | 当前 7 模板；testweapon 3001 引用 5 Attack、2 Skill；已有存档不因新增模板补牌 |
| 新卡牌效果 / Buff | `Scripts/Resource/Card/R_cardeffect.gd`、`Scripts/CardData/CardEffect/E_NextAttackDamage.gd`、`ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd` | `ExpeditionSystem/Scripts/CombatAction.gd`、`ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`、`ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd`；单卡 Buff 再看 CardManager | `create_action()` 调用 `CardEffect.append_to_action()`；`next_attack_buffs` 由 BattleManager 在行动结算时授予、消费及清理；牌面和出牌共用运行时费用与资源类型，Attack 支付 stamina（绿色），Skill / Power 支付 mana（蓝色） |
| 新增/修改敌人及行动 | `Scripts/EnemyData/EnemyDatas/`、`Scripts/Resource/Enemy/R_EnemyData.gd`、`Scripts/Resource/Enemy/R_EnemyAction.gd` | `Scripts/EnemyData/AllEnemyData.gd`、`ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd`、`ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd` | 行动为敌人 .tres 子资源；attack / 自身 shield 可消费，skill 为空；time_cost > 0、cooldown >= 0，人工检查权重/唯一 action_id |
| 修改地图参数 / 房间 / 遭遇 | `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres`（标准 M01 参数）、`ExpeditionSystem/WorldSystem/Scripts/debug_small_mapblueprint.tres`（8 房旧参数调试小图）、`Scripts/MapBlueprint.gd` | `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd`、`RoomShapeCatalog.gd`、`DungeonGrid.gd`；房间外观从 `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn`、`RoomCellStructure.tscn` 与 `Prefab/`；距离遇敌/预警从 `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`、`RoomData.gd` 与 `EnemyInstanceData.gd` | M01 多格房型（尺寸 1..4，共 28 个去重朝向）+ 独立 `room_id` 与按格 `EnemyInstanceData`；只有 INITIAL/NORMAL 类型枚举，设施房不是新枚举而是单格 NORMAL/INITIAL 保障；`room_type_weights` 当前仅允许 `NORMAL`；`boss_count > 0` 需 level 2 模板（现无此模板，`validate_config`/生成明确失败）；保留 `use_legacy_room_count` 兼容旧单格小图配置 |
| 修改伤害结算 / 排期 / 时间 | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd`、`ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd` | `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`、`ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`、`ExpeditionSystem/Scripts/CombatAction.gd` | apply_attribute_impact / execute_action / receive_card / notify_action_finished；先核对 GAME_DESIGN 时机，不用 Tween 改逻辑时间 |
| 添加/替换战斗反馈 | `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.tscn` 与 `EnemyVisual.gd`；玩家反馈为 `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd` 与 `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` | 新事件才追 `ExpeditionSystem/Scripts/ExpeditionManager.gd`、WorldManager、BattleManager | 保留 bool 启动结果、完成/取消 Callable 与 execution_id/effect_id；保持 EnemyRoot、碰撞与属性不受表现控制 |
| 修改 HUD / 卡牌表现 | `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn`、`ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd`；单卡从 `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn` | 新快照字段再看 BattleManager._refresh_hud；手牌布局看 `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`；交互/动画看 `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/` | HUD 只收值；卡牌保留 Visuals、导出控件与离场完成通知；行动预览用 action_instance_id |
| 修改玩家输入 / 远征状态 | `PlayerLoadoutSystem/player_loadout_system.gd`、`Scripts/RefCounted/ExpeditionPlayerData.gd`、`ExpeditionSystem/Scripts/ExpeditionManager.gd` | `ExpeditionSystem/ExpeditionSystem.tscn` 的玩家战斗属性配置；WorldManager / BattleManager 只在边界变化时检查 | GameManager 传来源武器供远征独立复制；每场 EntityData 仍由现有场景配置创建，不持久化 HP/Fuel |
| 玩家容器存档 / 中断恢复 | `PlayerLoadoutSystem/player_loadout_system.gd`、`PlayerLoadoutSystem/player_profile_save_module.gd`、`Scripts/GameManager.gd` | `Scripts/SaveManager.gd`、`Scripts/RefCounted/SaveModule.gd`、`Scripts/RefCounted/CardContainer.gd` | 进入远征前保存并置 active；死亡确认保存并清 active；恢复为全新远征，未接通房间/Battle checkpoint |

## 3. System maps

### Application

Primary:
- `project.godot`
- `MainMenuSystem/MainMenu.tscn`
- `MainMenuSystem/MainMenu.gd`
- `BaseSystem/Base.tscn`
- `Scripts/GameManager.gd`
- `BaseSystem/Scripts/Base.gd` (nearest facility F input, modal ownership and transfer intent and snapshot display)
- `BaseSystem/UI/BaseUI.tscn` / `BaseSystem/UI/Scripts/BaseUI.gd` (prompt, confirmation and editor composition)
- `BaseSystem/UI/WeaponDeckEditor.tscn` / `BaseSystem/UI/Scripts/WeaponDeckEditor.gd` (four-column combat grid and overlapping foreground reserve row; native single-axis scrolling)
- `BaseSystem/UI/WeaponDeckCard.tscn` / `BaseSystem/UI/Scripts/WeaponDeckCard.gd` (Card.tscn composition, uniform scaling, drag and right-click adapter; card presentation remains in CardLogic)
- `BaseSystem/UI/Scripts/WeaponDeckRegion.gd` (native scroll and background drop target)
- `Scripts/NewGame.tres` / `Scripts/Resource/NewGameConfig.gd` (initial weapon 3001)

Related:
- `Scripts/SaveManager.gd`

Key entry points:
- `run/main_scene`
- Autoload declarations

### Expedition

Primary:
- `ExpeditionSystem/Scripts/ExpeditionManager.gd`
- `ExpeditionSystem/ExpeditionSystem.tscn`

Related:
- `PlayerLoadoutSystem/player_loadout_system.gd`
- `ExpeditionSystem/Scripts/ExpeditionLootContracts.gd`
- `Scripts/RefCounted/ExpeditionLootCargo.gd`
- `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/LootPickup.gd`
- `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`

Key entry points:
- `GameManager.start_game()` / `start_expedition()` (save `active=true`, roll back marker on transition failure) and debug `return_to_base()` (clear marker only via `_return_debug_to_base()`); `_on_expedition_death_confirmed()` runs dedicated loss commit + post-save return retry (`_return_after_death` / `_on_death_return_retry_requested` never saves)
- `PlayerLoadoutSystem.get_weapon_snapshot()` / `prepare_expedition()` return independent copies (weapon, limits, `backpack_consumables` unequipped dict, `quick_slots`); `commit_extraction()` and `commit_expedition_loss()` are the only expedition write-back commits on `PlayerLoadoutSystem`
- `ExpeditionManager.initialize_player_data()` receives Entry-injected `ContentCatalog` loot/material/consumable definitions and request carried copies; `get_expedition_weapon()` / `get_player_deck()` / `get_player_reserve_deck()` / `clear_player_data()`; compatible `get_player_combat_container()` returns expedition container only
- `ExpeditionPlayerData.initialize_from_weapon()` receives normalized loot and consumable definitions and initial carried/slot data; owns `_current_hp`/`_max_hp` plus runtime `_backpack_consumables`/`_quick_slots`/`_consumable_revision`; `build_consumable_snapshot()`, `get_backpack_consumables_snapshot()`, `get_quick_slots_snapshot()`, `use_exploration_consumable()`, `equip_exploration_consumable()`, `unequip_exploration_consumable()`, `swap_exploration_consumables()` return error strings and mutate atomically with no saves; `_create_player_data()` feeds `get_current_hp()` into next battle `EntityData`
- `ExpeditionSystem` Entry exploration consumable boundary: `get_expedition_consumable_snapshot()` (`ExpeditionConsumableSnapshot` with HP and `can_operate`), `use_exploration_consumable()`, `equip_exploration_consumable()`, `unequip_exploration_consumable()`, `swap_exploration_consumables()` (`ExpeditionConsumableResult` always carries latest snapshot); Manager gate `_can_operate_exploration_consumables()` rejects non-EXPLORE/pending/battle/result/terminal/transition/non-backpack-modal states
- `ExpeditionLootCargo.initialize()` / `try_add_loot()` / `try_deposit()` / `try_deposit_instance()` / `try_deposit_all()` / `get_carried_snapshot()` / `get_storage_snapshot()`: full ID validation, integer-gram capacity, independent snapshot maps; consumables never enter `ExpeditionLootCargo`
- `WorldManager.place_loot_pickup(room, placement_request)` / `place_initial_room_loot(requests)` / `get_active_loot_pickup()` / `is_pickup_context_valid()` / `is_conversion_storage_in_range()`: dev layout placement rolls back the batch on failure; get_active_loot_pickup() returns only the winning F target when it is loot
- `ExpeditionManager.enable_test_loot_layout` + `_build_test_loot_layout()`: debug-only initial-room layout grouped by wood/iron/steel/leather/cloth/mixed; once per new map; release builds spawn nothing
- `ExpeditionManager.can_return_to_base()` / `return_to_base_requested`: debug-build-only L; requires current Expedition, initialized deck, active exploration and no terminal/battle/result conflict; GameManager checks debug build and application transition again and never calls loss/extraction commits on this path
- `ExpeditionManager` death return lifecycle: `can_commit_death_return()` / `get_death_return_operation_id()` / `confirm_death_return_committed(operation_id)` / `is_death_return_pending(operation_id)` / `show_death_return_failure(reason)` / `show_death_return_retry(operation_id)` and `death_return_retry_requested(operation_id)` (Manager state `_death_return_committed` set on confirm, reset on new defeat/clear); shared `ExtractionRetryPanel` button routed by `_on_extraction_return_retry_pressed()` to extraction vs death retry signal
- `ExpeditionManager.request_extraction()` / `extraction_requested(operation_id)` / `reject_extraction()` / `build_extraction_settlement()` / `confirm_extraction_committed()`: locks a single terminal operation, builds box loot + final carried consumables candidate, rejects stale callbacks; see GameManager._on_extraction_requested() for atomic commit and _on_extraction_return_retry_requested() for post-save scene retry
- `BattleManager.is_starting_battle()`: read-only startup gate for Expedition return validation
- `ExpeditionManager._on_world_encounter_requested(request: MapContracts.EncounterRequest)` / `_can_accept_encounter_now()` (menu/map/workbench/storage modal, scene-transition and battle latch gates); rejected via `_reject_encounter(request, ...)` which always resolves/releases matching pending
- `ExpeditionManager._on_encounter_preparation_failed(request: MapContracts.EncounterRequest)` (connected to `world_manager.encounter_preparation_failed`: calls `battle_manager.abort_pending_battle()` while battle active and not presentation-ready, then `_clear_encounter_state()`)
- `ExpeditionManager._on_world_state_changed()`

### World

Primary:
- `ExpeditionSystem/WorldSystem/Scripts/WorldManager.gd`
- `ExpeditionSystem/WorldSystem/Scripts/WorldGenerator.gd`

Data / resources:
- `Scripts/MapBlueprint.gd`
- `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres` (standard M01), `debug_small_mapblueprint.tres` (legacy 8-room debug blueprint, `use_legacy_room_count=true`)
- `ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd` (`CELL_SIZE=15.2`, `world_to_cell`/`cell_to_world_xz`/`cell_to_world_origin`/`cell_to_room_local_origin`, direction helpers, `door_world_position`/`door_orientation`)
- `ExpeditionSystem/WorldSystem/Scripts/RoomShapeCatalog.gd` (1/2/3/4-cell base shapes MONO/DOMINO/I3/L3/I/O/T/L/J/S/Z, deduplicated rotations+reflections -> exact 1/2/6/19 orientations per size; `is_supported_shape()`)
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd`
- `ExpeditionSystem/Scripts/WorldMapContracts.gd` (`DoorLinkData`, `EncounterRequest`, `RoomPlacementSpec`, `MapRoomSnapshot`, `ExpeditionMapSnapshot`; pure RefCounted data packets, no node/autoload ownership)

Key entry points:
- `WorldManager.init_map(blueprint: MapBlueprint = null, placement_override: Array = [], seed_value: int = 0) -> bool` (validates generated map before scene assembly; on failure cleans rooms/doors and calls `suspend_after_world_initialization_failure` while keeping `INIT`)
- `WorldManager.report_encounter(room_data: RoomData, enemy_instance_id: int) -> bool` / `encounter_requested(request: MapContracts.EncounterRequest)`; `report_encounter()` returns true only when pending registered and signal emitted
- `WorldManager.resolve_encounter_request(request: EncounterRequest, should_prepare_battle: bool) -> bool` (must match exact `_pending_encounter_request` object; reject releases pending and adds retrigger block, accept marks instance `ENGAGED` and enters preparation)
- `WorldManager.is_encounter_pending(request)` / `is_encounter_request_valid(request)` / `get_pending_encounter_request()` / `get_active_battle_instance_id()`
- Signals: `encounter_requested(request)`, `encounter_preparation_failed(request)`, `logical_room_entered(room_id: int, cell: Vector2i)` (only on cross-logical-room change), `world_state_changed`, `expedition_map_updated(snapshot)`
- Occupancy/discovery getters: `get_room_by_id(room_id)`, `get_room_at_cell(cell)`, `get_room_id_at_cell(cell)`, `get_player_room()`, `get_player_room_id()`, `get_player_cell()`, `get_logical_rooms()`, `get_explored_room_ids()`, `get_expedition_map_snapshot()`, `get_initial_room()`; `player_room_coords` / `initial_room_coords` / `current_room_coords` remain read-only compatibility getters (no longer door-predicted encounter targets)
- `WorldManager.enter_explore_mode()` / `enter_preparing_battle_mode(target_room, enemy_instance_id)` / `enter_battle_mode(...)` / `has_valid_encounter_approach(request)` / `finish_battle()` (marks only bound `_battle_enemy_instance_id` defeated and removes only its view via `remove_enemy_instance_view`, then returns to `enter_explore_mode()`)
- `WorldGenerator.generate(blueprint, seed_value=0)` / `generate_from_layout(blueprint, placements, seed_value=0)` / `validate_map_data(mapdata, blueprint=null, check_budgets=true)`
- `BattleManager.abort_pending_battle() -> bool` (only when `is_battle_active and not _presentation_input_ready`: reuses `_secure_failed_startup_state()` + `EntityManager.clear_active_encounter()`, emits no `battle_ended`, no HP/soul settlement); `EntityManager.clear_active_encounter()` preserves `_debug_flags`; `EntityManager.initialize()` calls `AttributeSet.clear_attributes()` before registering attributes so prior-battle buffs/connections never leak

### Rooms / Doors

Primary:
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/RoomSet.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/BattleRoom.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/DoorSet.gd`
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Door.gd`

Scenes:
- `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn`
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/RoomCellStructure.tscn` (layout-only Node3D template per occupied cell: North/East/South/West wall mounts, FloorRoot, CeilingRoot, `room_rubble.glb` Rubble; no script)
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Door.tscn`
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/ExtractionFacility.tscn` (editable nonblocking primitive placeholder, SphereShape3D radius and no world-space text; only instantiated for INITIAL)
- `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/ExtractionFacility.gd` (receives player/enabled state, emits F intent from real Area overlap; no scene or save ownership)
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/`

Key entry points / signals:
- `RoomSet.build_rooms(mapdata)` (indexes `_room_instances_by_data` by `RoomData` identity, one `BattleRoom` per logical room) / `clear_rooms()` / `clear_all_warnings()`
- `BattleRoom.set_room_data()` / `build_room()` / `room_data_changed`
- `RoomSet.get_room_instance()` / `get_encounter_approach_target(room_data, enemy_instance_id)` (returns that instance's `EnemyInstance_<id>/ApproachAnchor`)
- `BattleRoom.get_encounter_approach_target(instance_id)` / `get_enemy_visual(instance_id)` / `remove_enemy_instance_view(instance_id)` (idempotent per-instance removal; `clear_enemies()` removed) / `apply_warning_levels(levels)` / `hide_all_enemy_warnings()`
- `BattleRoom.can_host_workbench()` / `place_workbench_facility(player)`; `RoomSet.get_eligible_workbench_rooms()` / `generate_workbench_facilities(target_count=1, rng=null)`
- `BattleRoom.get_extraction_facility()` / `RoomSet.get_extraction_facility()` / `extraction_requested(room_data, facility)` (existing RoomData identity index; rebuild removes old instances)
- `WorldManager.is_extraction_context_valid()` / `update_extraction_interaction()` (current initial room, owned facility and real player proximity; does not settle rewards)
- `DoorSet.build_doors(mapdata)` (builds one `Door` per `DoorLinkData` in `mapdata.doors`, at `link.world_position` and `link.orientation`) / `door_opened_relay` (compatibility signal only, not used for encounters)
- `Door.open_door()` / `door_opened` (geometry/interaction only, never triggers encounter or discovery)

### Player Visual / Exploration

Primary:
- `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerVisualManager.gd`

Related:
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerController.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/HeadController.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/CameraBobMount.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/DebugFreeCamera.gd`
- `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd`

Key entry points / signals:
- `PlayerVisualManager.change_mode()`
- `PlayerVisualManager.start_encounter_approach()` / `encounter_approach_finished`
- `PlayerController.start_cinematic_approach()` / `cinematic_approach_finished`
- `PlayerController.set_active()` / `movement_state_changed`
- `HeadController.smooth_face_world_position()` / `set_active()`
- `DebugFreeCamera.set_active()`

### Battle

Primary:
- `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd`
- `ExpeditionSystem/BattleSystem/BattleSystem.tscn`

Related:
- `project.godot` `[input]` (`combat_draw_to_full`, `combat_advance_time`)
- `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`

Key entry points / signals:
- `BattleManager.start_battle(Array[CardInstance], EntityData, int) -> bool`（`not _dependencies_ready` 时短路拒绝并 `push_error`，不触碰 HUD）
- `BattleManager.set_presentation_ready(is_ready: bool) -> bool`（`not _dependencies_ready` 时直接返回 false；否则保留 `_validate_dependencies()` 与 `is_battle_active` 门闩）
- `BattleManager._ready()`：`_validate_dependencies()` 通过则按原顺序执行 `_connect_hud_updates()` → `_setup_connections()` → `_dependencies_ready = true` → `_apply_battle_presentation()` → `_apply_effective_input_lock()` → `_refresh_hud()`；失败则调用 `_apply_initialization_failure_state()` 后返回
- `BattleManager._apply_initialization_failure_state() -> void`（私有）：置 `_dependencies_ready=false`、`is_battle_active=false`、`_is_starting_battle=false`、`battle_result=BattleResult.NONE`、`_presentation_input_ready=false`、`_internal_input_locked=true`、`_effective_input_locked=true`，停用 `_unhandled_input`；`is_instance_valid(battle_ui)` 时隐藏 CanvasLayer；仅在最终锁由 false→true 时发一次 `input_lock_changed(true)`；仅在 `card_manager` 与 `card_manager.player_hand_deck` 均有效时经 `card_manager.set_input_locked(true)` 同步手牌锁。不调用 `_apply_battle_presentation`/`_apply_effective_input_lock`/HUD 预览或提示框方法，不用 NodePath 兜底，幂等且不重复广播
- `BattleSystem.tscn` `UI`（CanvasLayer）`visible = false`：`BattleManager._apply_battle_presentation()` 负责运行时按 `is_battle_active and _presentation_input_ready` 控制显示；`ExpeditionSystem.tscn` 只覆盖子节点 `CombatHUD.visible`，不覆盖 `UI`
- `BattleManager.is_battle_input_locked()` / `_can_accept_player_control()`（后者首项检查 `_dependencies_ready`，false 时短路不访问 `timeline`）
- `BattleManager.request_draw_to_full()` / `request_advance_time()`
- `BattleManager.request_battle_consumable_use(request) -> BattleConsumableUseResult` / `is_battle_consumable_window_open()` / `get_battle_cooldown_remaining(group)`（05B-2 战斗消耗品唯一业务入口、选牌窗口与剩余逻辑冷却只读查询）
- `BattleManager.set_battle_consumable_bridge(snapshot_query, slot_consume)` / `clear_battle_consumable_bridge()`（由父 Manager `ExpeditionManager` 绑定/解绑，生命周期内聚）
- `BattleManager.notify_visual_completed(execution_id, effect_id)`
- `battle_started`
- `battle_ended(event: BattleEndedEvent)`（`BattleEndedEvent` 位于 `ExpeditionSystem/BattleSystem/Scripts/BattleEndedEvent.gd`，含 `is_player_victory` 与 `player_current_hp`）
- `input_lock_changed(is_locked)`
- `visual_effect_requested(visual_type, data)`
- `enemy_attack_started(source_id, execution_id, effect_id)` / `health_damage_applied(..., execution_id, effect_id)`
- `action_presentation_cancelled(execution_id)`

### Timeline / Enemy AI

Primary:
- `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/Timeline.gd`
- `ExpeditionSystem/BattleSystem/CombatSystem/Scripts/EnemyAI.gd`

Data:
- `ExpeditionSystem/Scripts/CombatAction.gd`
- `Scripts/Resource/Enemy/R_EnemyAction.gd`

Key entry points / signals:
- `Timeline.add_action()`
- `Timeline.receive_card()`
- `Timeline.advance_timeline_to()`
- `Timeline.notify_action_finished(action)`
- `Timeline.reset_for_battle()`
- `Timeline.cancel_advancement()`
- `Timeline.has_pending_action()`
- `Timeline.get_scheduled_enemy_action_snapshots()`
- `action_triggered`
- `time_advanced`
- `timeline_advancement_finished`
- `EnemyAI.setup_ai()`
- `EnemyAI.plan_initial_actions()`
- `EnemyAI.plan_next_action()` / `action_planned`

### Entity / Attributes

Primary:
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/EntityManager.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/CombatEntity.gd`

Related:
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeSet.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/Attribute.gd`
- `ExpeditionSystem/BattleSystem/EntitySystem/Scripts/AttributeBuff.gd`
- `ExpeditionSystem/BattleSystem/Scripts/EntityData.gd`

Key entry points / signals:
- `EntityManager.initialize()`
- `EntityManager.plan_next_enemy_action()`
- `EntityManager.can_initialize()`
- `EntityManager.validate_configuration()`
- `EntityManager.get_enemy_entities()`
- `EntityManager.can_player_afford()`
- `EntityManager.consume_player_resource()`
- `EntityManager.advance_player_resource_regeneration()`
- `EntityManager.preview_player_heal(heal_amount) -> float`（只读上限截断预览，满血/死亡/非有限返回 0）/ `EntityManager.apply_player_heal(heal_amount) -> float`（`hp.add_base` 应用并返回真实恢复量，不改护盾/资源、不发伤害信号）
- `EntityManager.execute_action()`
- `enemy_action_generated`
- `entity_died`
- `CombatEntity.initialize_from_data()`
- `CombatEntity.apply_attribute_impact()`
- `CombatEntity.apply_entity_buff()`
- `AttributeSet.register_attribute()`
- `AttributeSet.get_attribute()`

### Cards

Primary:
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardManager.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/RuntimeCard.gd`
- `Scripts/RefCounted/CardInstance.gd`

UI:
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/PlayerHandDeck.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Logic.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Interaction.gd`
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/card/Card_Animation.gd`

Data / resources:
- `ExpeditionSystem/BattleSystem/CardSystem/Scripts/CardBuff.gd`
- `Scripts/Resource/Card/R_carddata.gd`
- `Scripts/CardData/AllCardData.gd`
- `Scripts/CardData/Cards/`

Key entry points / signals:
- `CardManager.initialize()`
- `CardManager.can_initialize()`
- `CardManager.validate_configuration()` / `set_input_locked()`
- `CardManager.draw_cards()`
- `CardManager.execute_player_draw_action() -> int`
- `CardManager.confirm_play_card() -> bool` (whether the card exit visual started)
- `PlayerHandDeck.card_play_exit_finished` / `CardManager.card_play_presentation_completed`
- `CardManager.discard_card()`
- `CardManager.advance_hand_buffs_time()`
- `RuntimeCard.create_action()`
- `RuntimeCard.add_buff()`
- `PlayerHandDeck.add_card_to_hand()`
- `CardLogic.card_played_request`
- `PlayerHandDeck.card_play_requested`
- `CardManager.card_play_requested`
- `CardInstance.new(id, template, instance_uid = "")` / `from_dictionary(data, template)` preserve UID; new profile validation rejects missing templates; WeaponInstance creates initial cards, PlayerProfileSaveModule restores them
- `BattleManager._convert_deck_to_runtime()` passes `CardInstance.unique_id` to `RuntimeCard.source_instance_uid`; both dictionary APIs preserve identity

### Static Data / Resources

| Type / database | Definition | Instances / loader |
| --- | --- | --- |
| `MapBlueprint` | `Scripts/MapBlueprint.gd` (exports `use_legacy_room_count`, `base_room_count`/`count_variance`, `min_room_count`/`max_room_count` 25..35, `min_total_cells`/`max_total_cells` 40..55 (negative disables extra cell clamp), `single/double/triple/quad_cell_ratio` 0.60/0.25/0.10/0.05, `extra_connection_chance` 0.25, `corridor_bias` 0.1, `enemy_spawn_chance` 0.7 per eligible cell, `elite_chance` 0.25, `encounter_trigger_radius` 7.5, `encounter_warning_radius` 9.0, `room_type_weights` NORMAL-only; `validate_config() -> String`) | `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres` (standard M01), `ExpeditionSystem/WorldSystem/Scripts/debug_small_mapblueprint.tres` (legacy debug small map) |
| `RoomData` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd` | Created by `WorldGenerator.gd` at runtime (`room_id` identity, `anchor_cell`, occupied cells, edge types, enemy instance list; `room_position` = anchor cell world XZ center) |
| `EnemyInstanceData` | `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd` | RefCounted per-cell enemy runtime record; sequential unique `instance_id`, `room_id`, `cell`, template `enemy_id`, `State {ALIVE, ENGAGED, DEAD}` (`is_alive()`, `is_available_for_encounter()`) |
| M01 world contracts / tools | `ExpeditionSystem/Scripts/WorldMapContracts.gd`, `ExpeditionSystem/WorldSystem/Scripts/DungeonGrid.gd`, `ExpeditionSystem/WorldSystem/Scripts/RoomShapeCatalog.gd` | `DoorLinkData`, `EncounterRequest` (`request_id`, `room_id`, `enemy_instance_id`, `enemy_id`, `cell`), `RoomPlacementSpec` (`room_type`, `cells`, `anchor_cell`, `enemy_ids_by_cell` `-1` none / positive template / missing key random; fixed initial must be `(0,0)` single cell), `MapRoomSnapshot`, `ExpeditionMapSnapshot` |
| `CardData` | `Scripts/Resource/Card/R_carddata.gd` | `Scripts/CardData/Cards/`; loaded by `AllCardData.gd` |
| `WeaponData` | `Scripts/Resource/Weapon/R_weapondata.gd` | `Scripts/WeaponData/Weapons/`; indexed by `AllWeaponData.gd`; testweapon.tres ID 3001, 20 combat / 10 reserve references |
| `EnemyData` | `Scripts/Resource/Enemy/R_EnemyData.gd` | `Scripts/EnemyData/EnemyDatas/`; loaded by `AllEnemyData.gd` |
| `EnemyAction` | `Scripts/Resource/Enemy/R_EnemyAction.gd` | Subresources inside enemy data resources |
| `EntityData` | `ExpeditionSystem/BattleSystem/Scripts/EntityData.gd` | Constructed from ExpeditionManager's existing Inspector combat attributes |
| `WeaponInstance` | `Scripts/RefCounted/WeaponInstance.gd` | Weapon UID, static definition, combat/reserve containers; starting factory, clone and dictionary APIs; separate Base and expedition representations |
| `ExpeditionPlayerData` | `Scripts/RefCounted/ExpeditionPlayerData.gd` | Single-run RefCounted model; owns cloned weapon, HP (`_current_hp`/`_max_hp`), runtime consumable copies (`_backpack_consumables`, `_quick_slots`, `_consumable_revision`), wallet/session/cargo; no persistence |
| `ExpeditionWallet` | `Scripts/RefCounted/ExpeditionWallet.gd` | Single-run Soul balance, owned by ExpeditionPlayerData; initialize/get_soul_balance/add_soul/try_spend_soul/clear; balance_changed; no persistence |
| `CardContainer` | `Scripts/RefCounted/CardContainer.gd` | Ordered CardInstance collection; combat capacity 20, reserve unlimited; transfers retain existing object and UID |
| `CombatAction` | `ExpeditionSystem/Scripts/CombatAction.gd` | Constructed by `RuntimeCard.gd` and `EnemyAI.gd` |

Task 1B currency route: `ExpeditionManager.get_soul_balance()` / `add_soul(amount)` / `try_spend_soul(amount)` → `ExpeditionPlayerData.get_wallet()` → `ExpeditionWallet`; `balance_changed` → `ExpeditionManager.soul_balance_changed`. Both player-data initialization methods accept optional `initial_soul=0`; GameManager uses default zero. Cleanup disconnects before clearing/releasing. Enemy reward caller is implemented in Task 2; no workbench or extraction settlement callers.

### Save / Persistence

`PlayerLoadoutSystem/player_loadout_manager.gd` is internal and coordinates `warehouse_calculator.gd` plus `consumable_calculator.gd` and staged `player_profile.gd` candidates through `player_profile_save_module.gd`. Only the Entry exposes business operations. `Tests/PlayerLoadout/PlayerLoadoutTest.gd` and `WarehouseTest.gd` use PID-unique slots on separate SaveManager instances; PlayerLoadoutTest covers gift once, transfers, 8-item cap, base slots, `prepare_expedition` consumable copies, atomic `commit_extraction` consumable+loot write-back and malformed payload rejection, `commit_expedition_loss` and retry/reentry guards, pure `ExpeditionPlayerData` use/slot/HP edge cases and Entry delegation; WarehouseTest covers calculator, v1/v2->v3 migration, malformed-save rejection, and base consumable UI in real `Base.tscn` (unchanged base behavior). `Tests/Expedition/ExpeditionLootTest.gd` additionally runs real Base ↔ Expedition consumable journeys (carry, full-HP reject, Tab click/drag slot ops, exploration use & overflow, real battle phase gates & HP inheritance across 3 real battles, extraction write-back, real defeat write-failure & retry, post-commit transition retry without re-save, debug L, minimal active-marker interruption boundary and empty/8/4-slot loads). WarehouseTest also injects its Manager into the Entry while exercising real `Base.tscn` interactions. 05C 扩展了四组既有测试（无新增测试文件）：`ContentCatalogTest` 核对四档基地配方查询顺序与引用；`PlayerLoadoutTest` 覆盖四档单/批制作、最大可制数、溢出、坏配方/坏 ID/非法数量拒绝、revision/重入/远征标记门禁、写盘回滚、重读一致与 Entry 边界；`WarehouseTest` 在真实 `Base.tscn` 覆盖医疗台最近目标/F 提示、模态互斥与控制恢复、白墨选择/加减/输入/最大/成功与失败反馈、无效快照、UI 静态依赖边界以及制作后经现有仓库取出并 Tab 装备；`ExpeditionLootTest` 新增完整生产循环场景（真实拾取→转存→撤离入库→分解→医疗台制作→仓库取出→Tab 装备→重读→再出征→真实战斗槽 1 治疗/共享冷却/胜利写回/再撤离）。See [README](README.md) for CLI commands.

Primary:
- `Scripts/SaveManager.gd`
- `Scripts/RefCounted/SaveModule.gd`
- `PlayerLoadoutSystem/player_profile_save_module.gd`
- `PlayerLoadoutSystem/player_profile.gd`
- `PlayerLoadoutSystem/consumable_calculator.gd`

Related:
- `Scripts/RefCounted/CardInstance.gd`
- `PlayerLoadoutSystem/player_loadout_system.gd`
- `PlayerLoadoutSystem/consumable_contracts.gd`

Key entry points / signals:
- `SaveManager.register_module()`
- `SaveManager.create_new_save()`
- `SaveManager.load_slot()`
- `SaveManager.save_game()`
- `SaveManager.unload_current_save()`
- `SaveModule.supports_scope()` / `get_schema_version()` / `validate_save_data()` / `try_load_save_data()` / `can_save()` / `migrate_save_data()`
- `CardContainer.get_cards()` / `add_card()` / `remove_card()` / `transfer_to()` / dictionary APIs
- `PlayerLoadoutSystem.save_with_expedition_marker()` (default slot: user://saves/player_profile.json)
- `PlayerLoadoutSystem.get_warehouse_snapshot()` / `preview_dismantle()` / `dismantle_loot()` / `get_expedition_block_reason()`
- `PlayerLoadoutSystem.get_consumable_snapshot()` / `withdraw_consumables()` / `deposit_consumables()` / `equip_consumable()` / `unequip_consumable()` / `swap_quick_slots()`（消耗品契约见 `consumable_contracts.gd`；三互斥容器为仓库、背包未装备池、四槽本身，8 件容量含槽内，存回只用未装备池；`active=true` 期间五种基地变更均被拒绝）
- `PlayerLoadoutSystem.get_base_craft_snapshot()` / `preview_base_craft()` / `craft_base_consumables()`（05C 医疗台基地制作快照、只读预览与整批提交；契约 `BaseCraft*` 在 `consumable_contracts.gd`，提交只改候选 `materials` 与 `warehouse_consumables`，成品直接入仓库，schema 保持 v3）
- `PlayerLoadoutSystem.prepare_expedition()`（含未装备与四槽副本）/ `commit_extraction(result)`（箱内 loot + 最终携带消耗品与四槽一次原子 `_commit`）/ `commit_expedition_loss()`（清空背包与四槽并清 active，单次 `_commit`）/ `save_with_expedition_marker(active)`（只改标记；调试返回保留出征背包/槽）；途中探索使用不写盘，schema 保持 `player_profile` v3
- `save_started` / `save_finished`
- `load_started` / `load_finished`

### UI

World lighting belongs to the scene root. `BaseSystem/Base.tscn` → `WorldEnvironment` → `Arts/Theme/BaseEnvironment.tres`. `ExpeditionSystem/ExpeditionSystem.tscn` → `WorldEnvironment` → `Arts/Theme/ExpeditionEnvironment.tres`. Shared `Card.tscn` instances do not provide a world environment. See [visual design](VISUAL_DESIGN.md).

UI visual direction, motion studies and acceptance criteria: [UI_DESIGN.md](UI_DESIGN.md). Implementation rules: [CODE_STANDARDS.md](CODE_STANDARDS.md).

Combat HUD:
- `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn` (editable enemy/player health groups, bottom resource pips, right-side action VBox and bottom-left `BattleQuickBar/Slot1..4` four consumable slot buttons above HP panel plus `SlotTooltip/TooltipMargin/TooltipText`; 17 exported control references including `quick_slot_bar`/`slot_tooltip`/`slot_tooltip_label`; `UI` CanvasLayer hidden outside active presented battle)
- `ExpeditionSystem/BattleSystem/Scripts/CombatHUD.gd` (`display_state(snapshot)` reads `quick_slots`/`consumable_window_open`, no gameplay queries; `consumable_slot_requested(slot_index)` intent signal; `play_consumable_feedback`/`get_slot_tooltip_text`)
- `ExpeditionSystem/BattleSystem/Scripts/BattleManager.gd` (collects subsystem updates and produces display values; handles quickbar intent via `_on_hud_consumable_slot_requested`)

Combat feedback:
- `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.tscn` and `EnemyVisual.gd` (enemy model lunge and hit reaction)
- `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` and `ExpeditionSystem/WorldSystem/PlayerVisual/Scripts/PlayerDamageFeedback.gd` (camera shake pivot and damage overlay)
- `ExpeditionSystem/Scripts/ExpeditionManager.gd` (Battle event to World presentation routing)

Expedition result UI:
- `ExpeditionSystem/ExpeditionSystem.tscn/UISystem`
- `ExpeditionSystem/UISystem/Scripts/ExpeditionResultUI.gd`
- `ExpeditionSystem/Scripts/ExpeditionManager.gd` (result signal coordination)

Discovery map UI:
- `ExpeditionSystem/UISystem/ExpeditionMap.tscn`, `ExpeditionSystem/UISystem/Scripts/ExpeditionMap.gd` (full-screen custom Control drawing, root Map Colors / Map Layout exports, isolated editor preview, runtime-ready hides)
- `WorldManager.get_expedition_map_snapshot()` / `expedition_map_updated(snapshot)` → `ExpeditionManager` → `ExpeditionMap.display_map(snapshot)`; snapshot contains only `_discovered_room_ids` rooms (each `MapRoomSnapshot` carries that room's complete `cells`), `player_cell` (actual occupied cell), `initial_cell` and `has_*` flags; undiscovered rooms never reach the drawing layer. `ExpeditionMap` traces per-room outer boundary loops (`_build_outline_loops_cells`, continuous tiling `room_gap` default 0, `preferred_room_size` fit-to-bounds scaling centered on bounds) with no internal edges inside a multi-cell room, gold diamond at `initial_cell` then green dot at `player_cell`
- `WorldManager.begin_expedition_map()` / `end_expedition_map()` → `PlayerVisualManager.suspend_exploration_input()` / `resume_exploration_input()`; no temporary mode change

Expedition loot UI:
- `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/LootPickup.tscn` / `RoomSystem/Scripts/LootPickup.gd`: billboard placeholder/icon, selection and failure status only. See `ExpeditionManager._refresh_loot_preview()` for the screen snapshot
- `BaseSystem/UI/PlayerMenu.tscn` / `BaseSystem/UI/Scripts/PlayerMenu.gd`: shared backpack/weapon menu with three distinct open paths. Legacy `open_menu(cards, backpack)` hides all consumable nodes and `%CategoryBar`. Base `open_base_menu(cards, ConsumableSnapshot)` (via `BaseUI.show_player_menu`) shows unequipped consumables in `%LootList`, `X/8 件` bar and `%QuickBarPanel` (`%Slot1`–`%Slot4` + equip/unequip/swap buttons + `%ConsumableFeedback`), emits `consumable_*_requested` to BaseUI → Base → `PlayerLoadoutSystem` Entry (no `UseConsumableButton`/`CategoryBar` shown). Expedition `open_expedition_menu(combat_cards, ExpeditionLootContainerView, ExpeditionConsumableSnapshot)` (called by `ExpeditionManager._open_player_menu`) defaults to `战利品` subcategory (`%CategoryBar` inside `%Inventory` above `%ListHeader` with `LootCategoryButton`/`ConsumableCategoryButton` and `%ExpeditionHpLabel`), showing original loot rows/`%Weight`/yields without rebuilding rows on Weapon↔Backpack switch; `消耗品` subcategory reuses consumable view/`QuickSlotView`/drag-drop with `%UseConsumableButton` (`consumable_use_requested` signal), emits all consumable intents directly to same-scene `ExpeditionManager` and refreshes via `display_expedition_consumable_result(result, action_kind)` (`result.error` on failure, `result.message` on success). WeaponView stays read-only.
- Expedition result/retry panels: `ExpeditionResultUI.show_extraction_return_retry()` delegates to `show_return_retry("战利品已入库", ...)` on shared `ExtractionRetryPanel` (title/message set per reason); `show_death_return_status(message)` shows `GameOverPanel/.../StatusLabel` (hidden by default in `ExpeditionSystem.tscn`) for pre-commit save failure while keeping `RestartButton` retryable.
- `BaseSystem/UI/QuickSlotView.tscn` / `BaseSystem/UI/Scripts/QuickSlotView.gd`: fixed-size vertical slot card (`setup_slot`, `setup_unavailable`, `set_selected_state`), dark backing + solid selection card so multi-line text stays readable, empty-slot baseline. Pure presentation, no Entry/catalog calls.
- `BaseSystem/UI/BackpackItemRow.tscn` / `BaseSystem/UI/Scripts/BackpackItemRow.gd`: ButtonGroup selection, hover/focus underline and ink reversal. Shared textures at `Arts/UI/Ink/InkLine.svg` and `Arts/UI/Ink/InkStroke.svg`.
- `ExpeditionSystem/UISystem/ConversionStoragePanel.tscn` / `UISystem/Scripts/ConversionStoragePanel.gd`: per-instance carried/storage rows; drag payload and deposit-all submit intents; refresh rebuilds both lists from `ExpeditionLootContainerView`

Primary card UI area:
- `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn`
- `ExpeditionSystem/BattleSystem/CardSystem/player_hand_deck.tscn`
- `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn`

- `CardSystem.tscn/HandLayout/PlayerHandDeck` (authored hand area; actual card count fits its width/height through the existing hand script; empty `HandLayout/PanelArt`)

Weapon deck editor:
- `BaseSystem/UI/WeaponDeckEditor.tscn` (`Window/Content/DeckLayers` contains independently anchored `CombatPanel` and `ReservePanel`; native padding, grid/row separation and panel artwork slots)
- `BaseSystem/UI/Scripts/WeaponDeckEditor.gd` (`DisplayMode.EDIT` / `COMBAT_VIEW`; `open_for_edit()`, compatible `open_editor()`, `open_combat_view()`, `close_editor()`; same card factory and `preferred_card_scale`)
- `BaseSystem/UI/WeaponDeckCard.tscn`, `BaseSystem/UI/Scripts/WeaponDeckCard.gd`, `BaseSystem/UI/Scripts/WeaponDeckRegion.gd` (existing card adapter and single-axis scrolling/drop targets)
- `BaseSystem/UI/BaseUI.tscn/DeckEditor`, `ExpeditionSystem/ExpeditionSystem.tscn/UISystem/DeckEditor` (hidden parent instances of the same scene; independent WeaponDeckEditor root stays visible)

Navigation rule:
- Inspect `CardManager.gd` for pile/state ownership.
- Inspect `PlayerHandDeck.gd` and `Card_Logic.gd` for request relays and UI lifecycle.
- Inspect `Card_Interaction.gd` and `Card_Animation.gd` for input and presentation only.

### Development tooling

Primary:
- `tools/godot_cli.ps1`
- `addons/godot-mcp/`

Related:
- `.ai/README.md` (Automation artifact ownership and placement; root `AGENTS.md` remains the collaboration contract)
- `.ai/runtime/` (generated isolated automation state, logs and verification evidence; migrated from `.codex_runtime/` on 2026-10-29; not gameplay source)
- `.ai/scripts/build_godot_snapshot.py` (standalone Python source-snapshot generator; discovers the project root above its script location; default output `.ai/generated/PROJECT_DUMP.md`; not a test runner or live implementation authority)
- `.ai/generated/PROJECT_DUMP.md` (ignored generated snapshot; existing snapshot migrated unchanged, not automatically refreshed)
- `.ai/tmp/` (ignored task-scoped temporary probes and scratch files; remove disposable task-created files on completion)

Validation entry points:

- `tools/godot_cli.ps1 --version` resolves the installed 4.7.2 executable; `GODOT_472_PATH` can override discovery. The wrapper isolates automation user/temp data in `.ai/runtime/`.
- `tools/godot_cli.ps1 --headless --path . --script <absolute_probe.gd>` runs a scoped external probe. Avoid preloading typed gameplay dependencies before Autoload names are registered in a SceneTree script; defer business-script loading until initialization. Track the probe PID and confirm its final marker as well as the exit code.
- Direct gameplay entry: `tools/godot_cli.ps1 --headless --path . res://ExpeditionSystem/ExpeditionSystem.tscn --quit-after 120`; this checks bounded startup, not a complete encounter or visual quality.
- `Tests/Content/ContentCatalogTest.gd` checks IDs, CSV validation (materials, loot, consumables, base/expedition recipes and logic-time cooldown fields), publication, failure atomicity and lookup isolation. See [README](README.md) for the CLI command.
- `Tests/Expedition/ExpeditionLootTest.gd` drives real Base ↔ Expedition scenes with an isolated SaveManager/Manager: initial-room layout, preview/F pickup, cargo capacity, single/all deposit, extraction commit/retry/duplicate guards, reload, Base dismantle, overweight, re-expedition and full consumable loop. Encounter entry uses real same-room distance auto-trigger via `_enter_real_battle` (only 5 internal helper bodies adapted, no assertions removed; verified `EXPEDITION_LOOT_RESULT checks=887 failures=0`). CLI: `.\tools\godot_cli.ps1 --headless --path . --script Tests/Expedition/ExpeditionLootTest.gd --quit-after 90000`.
- `Tests/Expedition/CombatUITuningTest.gd` is the persistent V05-A combat UI layout tuning regression (`CombatUILayout`/`CombatUITuning` contracts, all 51 params on real nodes, reset single/group/all, non-accumulation, tooltips & bounds, hand adaptive/negative gap/pause/window resize, preset round-trip & corruption/save-failure protection, input safety, failure rollback, cross-battle & cross-expedition lifecycle). Uses isolated `SaveManager`/`Manager` slot, PID-unique `preset_path` and isolated CLI `user://`; asserts default profile, `render_tuning.cfg` and default `combat_ui_tuning.cfg` untouched. CLI: `.\tools\godot_cli.ps1 --headless --path . --script res://Tests/Expedition/CombatUITuningTest.gd --quit-after 60000` (`COMBAT_UI_TUNING_RESULT checks=227 failures=0`; `GODOT_MCP_RUNTIME=0` keeps port 9877 free). Negative fault-injection cases intentionally emit 1 `ConfigFile` parse error and 2 existing `CombatHUD` missing-quickbar errors on stderr, with zero `SCRIPT ERROR`.
- `Tests/Expedition/M01MapEncounterTest.gd` is the persistent M01 regression (`SceneTree`, isolated `SaveManager`/`Manager` slot + PID/time-unique `_slot_id`, default `player_profile.json` SHA-256 guard and cleanup assertions). 8 stages: shape algebra/mirror/rotation dedup (1/2/6/19), 500-seed pure generation + budget/connectedness/door/no-overlap validator checks, invalid config & validator anti-cheat & failed `init_map` recovery, three-state assembly + collision ray + real key walking, map outline & M-key/modal recovery, 7.5/9 m distance/LOS/closed-door/wall-bypass/segment-sweep/latch gates, quad-3-enemy (same template twice) & quad-4-enemy selective clear/leave/revisit/consumable cooldown/HP/soul, preparation failure recovery & attribute reset (`clear_attributes` / `abort_pending_battle`) & `_debug_flags` preservation. CLI: `$env:GODOT_MCP_RUNTIME=0; .\tools\godot_cli.ps1 --headless --path . --script Tests/Expedition/M01MapEncounterTest.gd --quit-after 120000` (`M01_MAP_ENCOUNTER_RESULT checks=77407 failures=0 stages=8`). Setting `GODOT_MCP_RUNTIME=0` keeps runtime MCP port 9877 free while user Editor runs on 9876.
- Editor plugin: `addons/godot-mcp/plugin.gd` (9876); runtime Autoload: `addons/godot-mcp/runtime_bridge.gd` (9877). Avoid launching a second Editor against the user's session; clean up only task-created processes and verify released ports.

## 4. Important data lifecycle routes

```text
Scripts/MapBlueprint.gd (validate_config)
-> WorldGenerator.generate(bp, seed)  (or generate_from_layout for fixed RoomPlacementSpec tests/debug)
   -> exact-budget composition sampling -> non-overlap frontier placement (internal edge connectivity)
   -> Kruskal spanning tree over boundary adjacency + extra_connection_chance extra edges (≤1 door per room pair)
   -> edge states iff derived (INTERNAL_OPEN inside room, DOOR_WALL on selected door boundary, SOLID_WALL elsewhere)
   -> per-cell enemy instance plan (unique instance_id, template enemy_id) -> validate_map_data()
-> WorldManager.init_map() re-validates mapdata -> RoomSet.build_rooms() (1 BattleRoom per logical room, RoomCellStructure per cell, 3-state edges)
-> DoorSet.build_doors() (DoorLinkData -> Door instances) -> RoomSet.generate_workbench_facilities(1, workbench_rng)
-> WorldManager.enter_explore_mode() -> _update_player_occupancy() -> EXPLORE
```

```text
WorldManager._physics_process() [EXPLORE idle latches satisfied]
-> _update_player_occupancy() (Grid.world_to_cell(player pos) -> player_cell/player_room_id; cross-room only -> _discovered_room_ids + logical_room_entered)
-> _try_trigger_proximity_encounter() (same logical room, ALIVE & unblocked instances; XZ dist <= 7.5 or same-room segment sweep; chest y=1.2 LOS ray excluding areas/player; pick nearest -> (cell.y, cell.x) -> instance_id; at most one)
-> WorldManager.report_encounter(room, instance_id) -> creates EncounterRequest(request_id, room_id, instance_id, template enemy_id, cell), stores _pending_encounter_request
-> encounter_requested(request) -> ExpeditionManager._on_world_encounter_requested(request)
   -> gates: is_encounter_pending, _terminal_state ACTIVE, !_result_pending, !_is_starting_battle/!_encounter_accepted, _can_accept_encounter_now(), is_encounter_request_valid + has_valid_encounter_approach
   -> _reject_encounter(request, reason) on any reject -> WorldManager.resolve_encounter_request(request, false) (clears pending + adds instance retrigger block until >7.5 m)
   -> accept: BattleManager.start_battle(deck, player_data, request.enemy_id) (binds template enemy_id; EntityManager.initialize clears old AttributeSet bindings first)
   -> WorldManager.resolve_encounter_request(request, true) -> room.try_engage_enemy(instance_id) -> _active_encounter_request = matched -> enter_preparing_battle_mode(room, instance_id)（后续 enter_battle_mode 锁定 _battle_room_id/_battle_enemy_instance_id）
   -> PlayerVisualManager.start_encounter_approach(target=ApproachAnchor, transition_id, allow_movement) (allow_movement=false turns in place when capsule sweep / room-cell check fails)
   -> completion validates transition_id + room/instance context -> enter_battle_mode -> world_state_changed(..., BATTLE) -> BattleManager.set_presentation_ready(true) -> ExpeditionManager binds 05B-2 consumable bridge (set at request accept time in Manager) and sets _encounter_accepted
Victory path: BattleManager battle_ended -> ExpeditionManager health write-back (commit_battle_health) + reward -> WorldManager.finish_battle() marks ONLY bound enemy_instance_id DEAD + remove_enemy_instance_view(only that instance) -> enter_explore_mode() -> survivors remain ALIVE and explorable; re-entering logic room later does not respawn dead instances
Preparation failure path (not presentation-ready): WorldManager._abort_preparation_to_explore_with_context rolls instance ENGAGED -> ALIVE and emits encounter_preparation_failed(request) BEFORE restoring explore -> ExpeditionManager._on_encounter_preparation_failed calls BattleManager.abort_pending_battle() + _clear_encounter_state() (or if safe restore fails, suspends input safely); after presentation-ready BattleManager forbids abort_pending_battle and uses normal death/settlement rules
Overhead warning path (independent of encounters/HUD): WorldManager._update_enemy_warnings() for ALIVE instances with player XZ distance <= warning_radius (9 m) and clear ray from player_camera to label world pos -> level t = clamp((warning_r - d)/(warning_r - trigger_r), 0, 1) -> BattleRoom.apply_warning_levels(levels) sets Label3D modulate Color(tint.r*energy, tint.g*energy, tint.b*energy, alpha) (energy 0.5->1.2, alpha 0.28->1.0, amber tint), hidden outside range/on dead/engaged/not idle explore/LOS blocked
```

```text
Scripts/Resource/Card/R_carddata.gd (CardData)
-> AllCardData
-> GameManager selects Scripts/NewGame.tres for a new WeaponInstance; PlayerLoadoutSystem coordinates PlayerProfileSaveModule restoration
-> PlayerLoadoutSystem.prepare_expedition() (weapon clone + carried limits + backpack_consumables/quick_slots copies) -> GameManager -> ExpeditionSystem.initialize_player_data(request)
-> ExpeditionPlayerData.initialize_from_weapon() -> WeaponInstance.clone() + independent consumable containers + HP from Manager Inspector
-> ExpeditionManager.get_player_deck() reads latest expedition Combat CardContainer snapshot; _create_player_data() reads current_hp (exploration heals feed next battle)
-> BattleManager.start_battle()
-> BattleManager._convert_deck_to_runtime()
-> RuntimeCard
-> Timeline.receive_card()
-> RuntimeCard.create_action()
-> CombatAction
```

```text
Scripts/EnemyData/EnemyDatas/*.tres
-> AllEnemyData
-> EntityManager.initialize()
-> EnemyAI
-> CombatAction
-> Timeline
```

```text
EntityData / EnemyData
-> EntityManager
-> CombatEntity
-> AttributeSet
-> Attribute
```

```text
SaveManager
-> registered SaveModule implementations
-> modules_data
-> user://saves/<slot>.json
```

## 5. Scene and resource navigation

### Important scenes

| Scene | Root / attached script | Inspect for |
| --- | --- | --- |
| `MainMenuSystem/MainMenu.tscn` | `MainMenu` / `MainMenu.gd`; `Control` | Start calls GameManager.start_game(): Base normally, newly generated Expedition on active recovery marker; Quit exits |
| `BaseSystem/Base.tscn` | `Base` / `BaseSystem/Scripts/Base.gd` | 5 facility Area3Ds (incl. `Facility/MedicalStation`), PlayerVisual, BaseUI; F opens confirmation/editor/warehouse/dismantle/medical modal; P does not start expedition |
| `BaseSystem/UI/BaseUI.tscn` | `CanvasLayer` / `BaseUI.gd` | Prompt, MaterialBalances, ConfirmationDialog, DeckEditor, PlayerMenu, hidden WarehousePanel and hidden `MedicalStationPanel`; forwards warehouse/dismantle, consumable and base craft intents, passes result snapshots to panels; `show_base_craft` hides `MaterialBalances` and `hide_modals` restores it |
| `BaseSystem/UI/WeaponDeckEditor.tscn` | `Control` / `WeaponDeckEditor.gd` | DeckLayers: vertical four-column CombatGrid, opaque foreground ReservePanel with horizontal ReserveRow; counts, close and status |
| `BaseSystem/UI/WarehousePanel.tscn` | `Control` / `BaseSystem/UI/Scripts/WarehousePanel.gd` | Shared VIEW / DISMANTLE panel: summary weights and five materials + soul; VIEW has `战利品`/`消耗品` tabs (`CategoryBar`), consumable mode shows warehouse stacks (`ItemsBox`), backpack unequipped (`BagItemsBox`), capacity summary, slot overview, SpinBox/batch/quick buttons and `ConsumableFeedback`; DISMANTLE hides all consumable controls |
| `BaseSystem/UI/MedicalStationPanel.tscn` | `Control` / `BaseSystem/UI/Scripts/MedicalStationPanel.gd` | Medical station panel (`%RecipeList` 4 white-ink Button rows with `SelectionInk`/`HoverInk` and `consumable_id` meta; right `DetailScroll/DetailBox` detail, material table `MaterialsBox`, `MinusButton`/`QuantitySpin`/`PlusButton`/`MaxButton`, `CraftButton`, `WarehouseHintLabel`, `FeedbackLabel`). Public methods: `validate_configuration`, `open_panel`, `display_preview`, `display_result`, `close_panel`; signals `preview_requested`/`craft_requested`/`close_requested`; pure presentation DTOs only |
| `BaseSystem/UI/WeaponDeckCard.tscn` | `Control` / `WeaponDeckCard.gd` | Instanced Card.tscn with presentation_only and display_instance(CardInstance); adapter owns only scaling and deck input |
| `ExpeditionSystem/ExpeditionSystem.tscn` | Top-level root; `ExpeditionSystem` Entry | Formal loot layout switch, World/Battle composition, Manager/UI wiring |
| `ExpeditionSystem/BattleSystem/BattleSystem.tscn` | `BattleSystem` / `BattleManager.gd` | Battle composition and exported references; `UI` CanvasLayer saves `visible = false` (toggled at runtime by `_apply_battle_presentation()`); `Timeline`, `EnemyAI`, and `EntityManager` remain inline |
| `ExpeditionSystem/BattleSystem/UI/CombatHUD.tscn` | `CombatHUD` / `CombatHUD.gd` | Independently editable HUD hierarchy, layout, styles, internal label references, `BattleQuickBar` 4 fixed slot buttons (`Slot1`～`Slot4`, `focus_mode = 0`) and `SlotTooltip` dark ink panel above quickbar |
| `ExpeditionSystem/WorldSystem/PlayerVisual/PlayerVisual.tscn` | `PlayerVisual` / `PlayerVisualManager.gd` | Exploration player, head, camera bob, damage shake pivot, player camera, damage overlay, debug camera |
| `ExpeditionSystem/WorldSystem/RoomSystem/EnemyVisual/EnemyVisual.tscn` | `EnemyVisual` / `EnemyVisual.gd` | Replaceable model-only lunge and hit reaction |
| `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/Lantern.tscn` | `Lantern` / `LanternController.gd` | Camera-relative `LanternLight` and separate `LanternGravityPivot/LanternMotionPivot/ModelRoot` |
| `ExpeditionSystem/WorldSystem/PlayerVisual/Lantern/oil_lantern_001_production.tscn` | Imported model wrapper; no script | Model from `Arts/Props/Lantern/Oil_Lantern_001.glb` |
| `ExpeditionSystem/WorldSystem/RoomSystem/BattleRoom.tscn` | `BattleRoom` / `BattleRoom.gd` | Dynamic room walls, floor, ceiling, enemy visual root |
| `ExpeditionSystem/WorldSystem/RoomSystem/Prefab/Door.tscn` | `Door` / `Door.gd` | Door body, interaction area, open/close behavior |
| `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn` | `CardSystem` / `CardManager.gd` | Card-system UI root and PlayerHandDeck binding |
| `ExpeditionSystem/BattleSystem/CardSystem/player_hand_deck.tscn` | `PlayerHandDeck` / `PlayerHandDeck.gd` | Hand container and card scene factory |
| `ExpeditionSystem/BattleSystem/CardSystem/Card.tscn` | `Card` / `Card_Logic.gd` | Card visual tree, interaction component, animation component |

### Important resource locations

| Path | Type / use |
| --- | --- |
| `Scripts/MapBlueprint.gd` | `MapBlueprint` resource definition |
| `ExpeditionSystem/WorldSystem/Scripts/test_mapblueprint.tres` | Current Expedition scene's default standard M01 map blueprint |
| `ExpeditionSystem/WorldSystem/Scripts/debug_small_mapblueprint.tres` | Small legacy-parameter debug blueprint (`use_legacy_room_count=true`) |
| `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/RoomData.gd` | Runtime logical-room data (`room_id`, `anchor_cell`, cells, edge types, enemy instances) |
| `ExpeditionSystem/WorldSystem/RoomSystem/Scripts/Resource/EnemyInstanceData.gd` | Per-instance enemy runtime record (instance identity separate from template `enemy_id`) |
| `ExpeditionSystem/Scripts/WorldMapContracts.gd` | M01 pure data contracts (`DoorLinkData`, `EncounterRequest`, `RoomPlacementSpec`, `MapRoomSnapshot`, `ExpeditionMapSnapshot`) |
| `Scripts/Resource/Card/R_carddata.gd` | `CardData` resource definition |
| `Scripts/CardData/Cards/` | Card template resources |
| `Scripts/Resource/Weapon/R_weapondata.gd` | `WeaponData` static metadata and two ordered starting card-template ID arrays |
| `Scripts/Resource/NewGameConfig.gd` / `Scripts/NewGame.tres` | Separate new-game configuration; initial_weapon_id 3001, not a saved weapon model |
| `Scripts/WeaponData/AllWeaponData.gd` | Weapon database Autoload; loading, ID/deck-reference validation and queries |
| `Scripts/WeaponData/Weapons/` | User-authored definitions; existing testweapon.tres ID 3001 |
| `Scripts/Resource/Enemy/R_EnemyData.gd` | `EnemyData` resource definition |
| `Scripts/Resource/Enemy/R_EnemyAction.gd` | `EnemyAction` resource definition |
| `Scripts/EnemyData/EnemyDatas/` | Enemy template resources |
| `Arts/Theme/GlobalTheme.tres` | Project custom theme referenced by `project.godot` |

## 6. Legacy / hazardous paths

| Path | Status | Reason / preferred route |
| --- | --- | --- |
| `ExpeditionSystem/BattleSystem/Scripts/BattleSaveModule.gd` | `[LEGACY]` | No active construction/registration chain; incompatible with Battle's optional Node slot. Remains inactive; use PlayerProfileSaveModule only for current player-container persistence. |
| `Scripts/ExpeditionItemData/ExpeditionItemCatalog.gd`, `Scripts/Resource/ExpeditionItem/R_ExpeditionItemData.gd`, `Tests/Fixtures/ExpeditionItems/` | `[LEGACY]` | Old prototype catalog/fixtures (including GoldGoblet). No longer loaded or instantiated by Expedition; formal loot uses ContentCatalog, ExpeditionLootContracts and ExpeditionLootCargo. Retain as historical test resources. |
| `CardData.play()` / `CardEffect.execute()` | `[LEGACY]` | Old direct execution hook. The active battle path reads configured effects through `RuntimeCard.create_action()` and `CardEffect.append_to_action()`, as used by `E_NextAttackDamage.gd`. |
| `ExpeditionSystem/WorldSystem/DebugFreeCamera.tscn` | `[DO NOT USE AS NEW ARCHITECTURE]` | Unreferenced by the saved current Expedition scene and points to missing `WorldSystem/Scripts/DebugFreeCamera.gd`. Use `PlayerVisual.tscn` plus `PlayerVisual/Scripts/DebugFreeCamera.gd`. |
| `ExpeditionSystem/ExpeditionSystem.tscn4534689310.tmp` | `[TEMPORARY]` | Tracked editor recovery artifact with obsolete scene wiring. Use `ExpeditionSystem.tscn`. |
| `ExpeditionSystem/BattleSystem/CardSystem/CardSystem.tscn58389123.tmp` | `[TEMPORARY]` | Tracked editor recovery artifact containing stale `res://Scene/Battle_Scene/...` paths. Use `CardSystem.tscn`. |

## 7. Common implementation chains

### Map initialization

场景子节点入树 `_ready()` 顺序为 `ExpeditionManager` → `WorldSystem`（内部进入 EXPLORE 并发出 `world_state_changed`）→ `BattleSystem/UI/CombatHUD` → `BattleManager`（节点排列顺序未改）。`BattleSystem.tscn` 的 `UI`（CanvasLayer）保存 `visible = false` 作为场景默认，`ExpeditionSystem.tscn` 只覆盖子节点 `CombatHUD.visible`；`ExpeditionManager` 通过 `_sync_battle_presentation()` 只在 `battle_manager.is_node_ready()` 后调用 `set_presentation_ready()` 并检查返回值。`set_presentation_ready()` 在 `_dependencies_ready == false`（含初始化失败）时直接返回 false，不访问损坏 HUD。`BattleManager._ready()` 正常分支保持原顺序（连接 HUD/子系统 → `_dependencies_ready = true` → 表现/输入锁应用 → `_refresh_hud()`），并依赖 `_apply_effective_input_lock()` 将默认 `_effective_input_locked = false` 切为 true 以同步手牌锁；`_validate_dependencies()` 失败分支改调 `_apply_initialization_failure_state()`，安全置锁并隐藏有效 `battle_ui`、在有有效下层引用时经 `CardManager.set_input_locked(true)` 同步手牌锁，不触发 HUD 预览/提示框/刷新调用。冻结中的 ARCHITECTURE.md 第 6 节关于早期 `set_presentation_ready(false)` 调用与 `0.1`/`0.4` 秒间隔的描述已过时，以此处源码为准。

```text
ExpeditionSystem.tscn
-> ExpeditionManager._ready() (connect signals; presentation sync skipped while BattleManager not ready)
-> WorldManager._ready()
-> WorldManager.init_map()
-> WorldGenerator.generate() (or generate_from_layout) -> validate_map_data()
-> RoomSet.build_rooms() (BattleRoom per logical room + RoomCellStructure per occupied cell)
-> DoorSet.build_doors() (from DoorLinkData)
-> RoomSet.generate_workbench_facilities(1, workbench_rng)
-> WorldManager.enter_explore_mode() -> _update_player_occupancy() -> world_state_changed(INIT, EXPLORE)
-> CombatHUD._ready() -> BattleManager._ready()
   -> _validate_dependencies() true: _connect_hud_updates -> _setup_connections -> _dependencies_ready=true -> _apply_battle_presentation -> _apply_effective_input_lock -> _refresh_hud
   -> _validate_dependencies() false: _apply_initialization_failure_state (UI hidden, lock=true, input_lock_changed once on false->true, guarded hand lock, no broken-HUD access) -> return
-> later world_state_changed: ExpeditionManager._sync_battle_presentation -> set_presentation_ready (returns false immediately while _dependencies_ready == false)
```

### Formal loot pickup, storage and extraction

```text
ContentCatalog (Entry injects read-only loot/material definitions)
-> ExpeditionManager.initialize_player_data() -> ExpeditionPlayerData -> ExpeditionLootCargo
-> initial_room_assembled -> _try_place_test_loot_layout() (debug + enable_test_loot_layout only)
-> WorldManager.place_initial_room_loot(requests) -> LootPickup instances in the real initial room
-> F: WorldManager.get_active_loot_pickup() -> ExpeditionManager._refresh_loot_preview()
-> ExpeditionManager._on_loot_pickup_requested() -> cargo.try_add_loot(full_id, qty) -> mark_claimed()
-> F conversion storage -> ConversionStoragePanel -> try_deposit_instance()/try_deposit_all()
-> F extraction -> GameManager._on_extraction_requested()
-> ExpeditionManager.build_extraction_settlement(operation_id) -> box loot_quantities + runtime backpack_consumables & quick_slots
-> PlayerLoadoutSystem.commit_extraction(result) -> merge_loot(candidate) + normalize_carried_containers replace candidate backpack/slots
-> one _commit(): warehouse loot += box loot, long-term backpack/quick_slots replaced by final remaining, active=false; warehouse_consumables & materials & prototype_gold unchanged
-> confirm_extraction_committed() -> transition Base (post-commit scene failure only retries transition)
-> Base dismantle screen -> preview_dismantle() -> dismantle_loot() -> materials + weight release
```

### 基地医疗台制作与持久化（05C）

```text
PlayerLoadoutSystem._ready() (Entry composition root only)
-> ContentCatalog.get_base_recipe_ids() / get_base_recipe(id) -> base_recipes dict
-> Manager.new(..., consumable_defs, base_recipes) -> ConsumableCalc.new(consumable_defs, material_defs, base_recipes)

Base medical station F (Base Modal.MEDICAL_STATION, player_visual modal lock)
-> BaseUI.show_base_craft(PlayerLoadoutSystem.get_base_craft_snapshot()) -> MedicalStationPanel.open_panel (quantity=1, first recipe)
-> Panel preview_requested(BaseCraftRequest(id, qty, rev)) -> BaseUI -> Base -> Entry preview_base_craft
   -> ConsumableCalculator.preview_base_craft (pure, no save): recipe/definition/qty/overflow/stock gates -> BaseCraftPreview
-> CraftButton.pressed -> Panel craft_requested -> BaseUI -> Base -> Entry craft_base_consumables
   -> Manager gate (_available, staged==null, revision match, not expedition_was_active)
   -> current.clone() -> ConsumableCalculator.apply_base_craft (re-runs preview_base_craft on candidate; unit*q materials out, q into warehouse_consumables; local dict swap; never clamps q)
   -> _consumable_calc.validate_profile(candidate) -> single _commit(candidate) -> SaveManager.save_game()
   -> success: _revision += 1, returns BaseCraftResult(success=true, crafted_quantity=q, fresh snapshot)
   -> failure: current/file/_revision unchanged, staged cleared, crafted_quantity=0, result.snapshot=latest unchanged; UI shows result.error and keeps selected recipe/quantity
Close (Esc / CloseButton): Base._close_modal -> BaseUI.hide_modals (restores MaterialBalances) -> panel.close_panel (no request) -> restore _previous_mode & mouse
Schema stays player_profile v3 / format_version 1; backpack, quick_slots, soul, warehouse_loot, weights untouched.
```

### Exploration consumables, death return and debug return

```text
Base warehouse withdraw + Base Tab equip -> PlayerLoadoutSystem v3 (warehouse/backpack/quick_slots)
-> prepare_expedition copies backpack + quick_slots (warehouse excluded) -> ExpeditionPlayerData independent copies
-> Exploration Tab open_expedition_menu -> 战利品 / 消耗品 subcategory
-> Use button -> PlayerMenu.consumable_use_requested -> ExpeditionManager gate (_can_operate_exploration_consumables)
-> ExpeditionPlayerData.use_exploration_consumable (ConsumableCalculator consume helpers + HP clamp; no save, no battle cooldown)
-> result snapshot -> PlayerMenu.display_expedition_consumable_result (same-frame HP/count/slot refresh); slot/equip/unequip/swap share container calculator rules

Debug L (OS.is_debug_build + idle EXPLORE) -> GameManager.return_to_base -> save_with_expedition_marker(false) -> Base
  (profile backpack/slots stay at departure values; no loot merge, no consumable loss)

Battle defeat -> GameOverPanel RestartButton -> death_confirmed -> GameManager._on_expedition_death_confirmed()
-> PlayerLoadoutSystem.commit_expedition_loss() (clear backpack & quick_slots, active=false, one _commit; warehouse_consumables/loot untouched)
-> ExpeditionSystem.confirm_death_return_committed(op_id) -> transition Base
  (save failure: active=true & file unchanged, GameOverPanel StatusLabel reason, RestartButton retries in place;
   post-commit transition failure: retry panel -> death_return_retry_requested -> transition only, never saves again)
```

### Battle consumable use, shared logic cooldown and write-back

```text
ExpeditionManager._on_world_encounter_requested (after start_battle == true and resolve_encounter_request accepted)
-> BattleManager.set_battle_consumable_bridge(epd.build_consumable_snapshot Callable, epd.consume_battle_quick_slot Callable)
WorldState BATTLE -> set_presentation_ready(true) -> battle_ui.visible = true (BattleQuickBar / SlotTooltip inside CombatHUD)

Keyboard 1–4 (combat_quick_slot_1..4 in _unhandled_input, echo filtered, set_input_as_handled)
OR click BattleQuickBar/SlotN Button (focus_mode=0, mouse_filter=STOP; HoverInk + SlotTooltip on hover)
-> CombatHUD.consumable_slot_requested(slot_index) -> _on_hud_consumable_slot_requested
-> BattleManager.request_battle_consumable_use(BattleConsumableUseRequest.for_slot(i))
   1. is_battle_consumable_window_open() (reuses _can_accept_player_control() + battle_ui.visible + not discard-pick mode + bridge valid)
   2. fresh ConsumableSnapshot -> slot view -> cooldown_group -> get_battle_cooldown_remaining(group) == 0
   3. EntityManager.preview_player_heal(view.heal_amount) > 0 (full HP/dead/invalid rejected before any write)
   4. _consumable_slot_consume.call(i, view.content_id, snap.revision)
      -> ExpeditionPlayerData.consume_battle_quick_slot (clears only _quick_slots[i], revision +1; no HP/backpack/save/signal; failure = zero write)
   5. EntityManager.apply_player_heal(view.heal_amount) -> hp.add_base (combat authoritative hp/computed_value; same-frame _refresh_hud)
   6. _cooldown_ready_at[group] = timeline.current_time + view.cooldown_duration; _cooldown_total_by_group[group] = duration
      (Timeline.current_time unchanged; stamina/mana/shield/hand/draw/discard/enemy schedule/next-attack buffs unchanged)

Victory/Defeat: _on_entity_died clears bridge & cooldown -> BattleEndedEvent.player_current_hp (= healed hp.computed_value on victory)
-> ExpeditionManager._on_battle_ended -> commit_battle_health -> _result_pending (combat UI hidden)
Victory confirm -> EXPLORE -> Tab open_expedition_menu can re-equip remaining backpack items into cleared slots -> next battle cooldown reset
Extraction -> build_extraction_settlement / commit_extraction uses exact remaining _backpack_consumables and _quick_slots
Cleanup: _clear_encounter_state, start_battle start, _secure_failed_startup_state, _apply_initialization_failure_state, _on_entity_died, BattleManager._exit_tree all clear bridge & cooldown
```

### Door interaction / encounter pre-flow（M01：门交互与距离遇敌已解耦）

门 F 交互（只负责开/关几何门扇，不再触发遭遇、不记录发现）：

```text
Prefab/Door.tscn + Door.gd -> DoorSet -> WorldManager 最近 F 目标分发 -> Door.request_interaction -> open_door() 动画
```

距离遇敌与一对一实例绑定主链（M01）：

```text
WorldManager._physics_process()（EXPLORE 空闲门闩 + 同房占用）
-> 收集同房 ALIVE 候选（7.5 m XZ 距离或同房连续线段距离 + y=1.2 LOS）-> 最近/等距坐标/instance_id 稳定选 1
-> WorldManager.report_encounter(room_data, instance_id) -> encounter_requested(EncounterRequest)
-> ExpeditionManager._on_world_encounter_requested()（复核门闩/模态/上下文）-> BattleManager.start_battle(..., request.enemy_id)
-> WorldManager.resolve_encounter_request(request, true) -> RoomData.try_engage_enemy -> enter_preparing_battle_mode()
-> RoomSet.get_encounter_approach_target(room, instance_id) -> PlayerVisualManager.start_encounter_approach(..., allow_movement)
-> WorldManager.enter_battle_mode() -> ExpeditionManager._on_world_state_changed() -> BattleManager.set_presentation_ready()
-> 胜利 finish_battle() 只标记并移除绑定实例；准备失败 encounter_preparation_failed -> abort_pending_battle() 并回滚实例 ALIVE
```

### Player card interaction

```text
Card.tscn / Card_Interaction.gd
-> CardLogic.card_played_request
-> PlayerHandDeck.card_play_requested
-> CardManager.card_play_requested
-> BattleManager._on_card_play_requested()
-> Timeline.receive_card()
-> RuntimeCard.create_action() -> CardEffect.append_to_action()
```

卡牌悬停预览沿 `Card_Interaction.gd` → `CardLogic.hover_changed` → `PlayerHandDeck.card_hover_changed` → `CardManager.card_hover_changed` → `BattleManager` 传递当前 `RuntimeCard`；协调器把已排期行动的实例 ID 交给 `CombatHUD` 缩放现有图标。运行时卡牌属性更新由 `CardLogic.hovered_stats_updated` 触发同一路径刷新。

### Timeline action resolution

```text
Timeline.action_triggered
-> BattleManager._on_timeline_action_triggered()
-> register any in-flight confirmed card exit for this player action
-> BattleManager._apply_next_attack_buffs()
-> EntityManager.execute_action()
-> CombatEntity
-> AttributeSet / Attribute
-> BattleManager retains action.next_attack_buffs if the battle continues
-> BattleManager dispatches action.card_buffs once to CardManager
-> ExpeditionManager -> WorldManager -> EnemyVisual / PlayerDamageFeedback
-> card exit or removal -> PlayerHandDeck -> CardManager -> BattleManager
-> combat Tween finished or canceled -> ExpeditionManager -> BattleManager.notify_visual_completed(execution_id, effect_id)
-> BattleManager waits for all receipts from this action
-> Timeline.notify_action_finished(action)

Battle 结束时：
BattleManager -> Timeline.cancel_advancement()
```

`BattleManager._refresh_hud()` 通过 `player_buffs` 提供每项待用增伤的 `buff_id`、`source_name`、`operation`、`amount` 与 `remaining_uses`。这些字段是快照值，可由 HUD 读取。卡牌配置使用 `Scripts/CardData/Cards/S_Chargeup.tres`、`S_Staggerstep.tres`、`Lethalsk.tres` 中的同一种效果子资源。

### Enemy action planning

```text
AllEnemyData / EnemyData
-> EntityManager.initialize()
-> EnemyAI.setup_ai()
-> EnemyAI.plan_initial_actions()
-> EnemyAI.action_planned
-> EntityManager.enemy_action_generated
-> BattleManager
-> Timeline.add_action()

Timeline.action_triggered (enemy action)
-> BattleManager._on_timeline_action_triggered()
-> EntityManager.execute_action()
-> action presentation receipts completed
-> EntityManager.plan_next_enemy_action()
-> EnemyAI.plan_next_action()
-> EnemyAI.action_planned
-> EntityManager.enemy_action_generated
-> BattleManager -> Timeline.add_action()
-> Timeline.notify_action_finished()
```

### Card data to battle action

```text
CardData
-> AllCardData
-> GameManager selects Scripts/NewGame.tres for a new WeaponInstance; PlayerLoadoutSystem coordinates PlayerProfileSaveModule restoration
-> PlayerLoadoutSystem.prepare_expedition() -> GameManager -> ExpeditionSystem.initialize_player_data(request)
-> ExpeditionPlayerData owns WeaponInstance.clone() with independent combat/reserve containers and cards
-> ExpeditionManager.get_player_deck() reads latest expedition combat snapshot
-> BattleManager.start_battle()
-> BattleManager._convert_deck_to_runtime()
-> RuntimeCard
-> Timeline.receive_card()
-> RuntimeCard.create_action()
-> CombatAction
```

### Save pipeline

```text
SaveManager.register_module()
-> SaveModule.get_save_data()
-> SaveManager.save_game()
-> user://saves/<slot>.json

SaveManager.load_slot()
-> SaveModule.load_save_data()
```

## 8. Maintenance rules

Update `Docs/CODEMAP.md` when any of the following materially changes:

- important files are added, deleted, renamed, or moved;
- a major `class_name` changes;
- an important scene changes its attached script;
- main scene or Autoload configuration changes;
- major public entry points or signals used for cross-system navigation change;
- a system responsibility moves to another implementation file;
- a legacy path is removed or replaced;
- a new major gameplay/system area is introduced;
- an existing task route would lead an agent to the wrong files.

Normally do not update CODEMAP for:

- private helper changes;
- local algorithm changes;
- balance changes;
- visual-only changes;
- variable renames that do not affect navigation;
- implementation details already easy to locate from the mapped primary file.

```text
CODEMAP should change when "where an agent should look" changes,
not whenever "what the code does internally" changes.
```

A coding task that changes code locations or system routing should update CODEMAP in the same task. If an agent notices CODEMAP is stale while working, they should correct the affected entry as part of that task when safe and in scope. Do not rewrite unrelated CODEMAP sections merely for formatting consistency.
