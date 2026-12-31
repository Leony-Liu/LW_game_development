---
name: lw-content-authoring
description: 在 LW 编辑或校验卡牌与武器内容、CSV 效果顺序、Resource 加载、本地化键、牌组和存档引用时使用。
---

# LW 内容维护

按 AGENTS.md 和 Docs/CODE_STANDARDS.md 核对任务范围。对照 Docs/GAME_DESIGN.md、Docs/DESIGN_CARDS.md、Docs/DESIGN_COMBAT.md 的决定状态，用 Docs/CODEMAP.md 定位实际加载器及消费方。

1. 先读 Data/Cards/cards.csv、Data/Cards/card_effects.csv 和 Data/Localization/ 下对应表头。沿启动加载器检查 CSV 到内存 Resource 的转换、校验与发布。武器沿 AllWeaponData 和当前真实资源追踪，避免假设规划中的表已经存在。
2. 保持模板 ID、稳定文本键、武器实例 UID 与卡牌实例 UID 各自的含义。检查旧档、起始牌组、备用牌组和效果引用。替换 ID 或改变 schema 先确认迁移范围。
3. 按实际加载器校验类别、标签、行动力、效果顺序及合法参数。区分战斗行动力与探索体力。校对中英文占位符和回退，保留 CSV 引号、逗号与换行转义。
4. 按改动选用 Tests/Content/ 下 CardContentTest.gd、CardLocalizationTest.gd、ContentCatalogTest.gd。覆盖无效引用、重复键、模板隔离以及真实结算与显示一致性。导出路径变化时单独核验包内读取。
