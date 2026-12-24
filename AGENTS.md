# AGENTS.md

Shared project contract for developers and agents. Use this file directly, independent of vendor, model, chat history, private memory, plugin or IDE.

Keep this file compact, generic, and slow-changing. It defines AI workflow and repository safety, not gameplay design, current project status, detailed architecture, code navigation, or task-specific UI workflows.

Modify this file only when repository-wide AI collaboration rules change.

## Communication

- Report in Simplified Chinese unless explicitly requested otherwise.
- Preserve code identifiers, class names, methods, signals, paths, CLI commands, and exact status strings.
- Keep reports concise and factual; distinguish verified results, historical evidence, and assumptions.
- Never invent unresolved gameplay, content, save, or architecture decisions.

## Canonical Documentation

| Document | Responsibility |
|---|---|
| `/AGENTS.md` | AI collaboration workflow and repository safety |
| `Docs/README.md` | Project overview, current stage, environment, blockers, current handoff and immediate direction |
| `Docs/CODE_STANDARDS.md` | Required code architecture, implementation, and code-generation rules |
| `Docs/SYSTEM_REGISTRY.md` | Owner-approved System / Subsystem classification and implementation status |
| `Docs/GAME_DESIGN.md` | Approved gameplay rules, player experience, and design decisions |
| `Docs/DESIGN_EXPEDITION.md`, `Docs/DESIGN_COMBAT.md`, `Docs/DESIGN_CARDS.md` | Domain parameters and examples linked by the main design. Preserve their individual decision status |
| `Docs/ARCHITECTURE.md` | Actual system relationships, ownership, contracts, SceneTree, and implementation boundaries |
| `Docs/CODEMAP.md` | Navigation to real source, scene, and resource files |

These documents have separate responsibilities; do not treat them as interchangeable.

### Required reading for implementation tasks

1. Read `Docs/README.md` for current project context.
2. Read `Docs/CODE_STANDARDS.md` before creating or modifying code.
3. Read `Docs/SYSTEM_REGISTRY.md` when working on System / Subsystem boundaries.
4. Read `Docs/CODEMAP.md` to locate likely implementation files.
5. Inspect actual scripts, scenes, Resources, configuration, and affected call sites.
6. Read `Docs/ARCHITECTURE.md` when ownership, interfaces, signals, data flow, or SceneTree relationships need clarification.
7. Read `Docs/GAME_DESIGN.md` when gameplay meaning, player experience, or design decisions need clarification.
8. Use targeted repository search when navigation is insufficient.

For UI tasks, follow `CODE_STANDARDS.md` and inspect current scenes/scripts. Do not rely on unverified historical NodePaths or assume a separate UI workflow document exists. Real workspace files are the source of truth for current implementation.

## Collaboration Model

- The owner decides gameplay, grants implementation approval and accepts player experience. A natural-language request is sufficient. No translation or vendor-specific prompt is required.
- Planning and execution are roles. One person or agent may handle both. Planning identifies scope, missing decisions, risks and acceptance checks. Execution verifies the workspace, implements approved changes, validates, cleans up and reports.
- On takeover read `Docs/README.md` and check Git branch, HEAD, staged, unstaged and untracked changes. Recheck the actual files before relying on a handoff. Preserve work of unknown origin. Coordinate overlapping writes with the owner.
- For ongoing work use the single current handoff in `Docs/README.md`. Replace stale fields only when scope, decisions, evidence or next actions change. Include the exact approved scope and outstanding checks when handing off unfinished work. Never append session history or create parallel task boards. For read-only work, report in chat only.
- A plan, status label, old snapshot or another agent's statement cannot grant approval. Reuse explicit owner approval for unchanged scope. If its scope cannot be established, continue independent investigation and clarify only the affected work.

## Authority and Source of Truth

### Gameplay and player experience

Priority: (1) explicit user decisions in the current task; (2) approved decisions in `Docs/GAME_DESIGN.md`.

If implementation differs from confirmed design, report the gap; do not silently change design assumptions or invent gameplay values. Never resolve `【待设计】`, `TBD`, or equivalent pending decisions without user confirmation.

### Code standards

`Docs/CODE_STANDARDS.md` defines required architecture and implementation rules. If a request conflicts with a mandatory standard, identify the rule, explain the impact, propose the smallest reasonable alternative or exception, and obtain approval before making an architectural exception. Never silently bypass a mandatory standard.

### Architecture

Priority: (1) explicit user decisions in the current task; (2) confirmed rules in `Docs/ARCHITECTURE.md`.

Do not treat proposals, future plans, or `[TARGET]` states as implemented. The architecture document records observed or approved architecture; it does not replace code standards.

### Current implementation

Trust order: (1) real workspace files; (2) current Godot Editor state when relevant; (3) current Runtime state when relevant; (4) documentation summaries.

If documentation conflicts with verified implementation, report the mismatch. Do not change unrelated code to match outdated documentation. Update the responsible document only after implementation is verified. Existing code is not automatically an accepted pattern; inspect it before reuse.

## Stable Development Principles

- Keep design truth separate from implementation truth.
- Follow `CODE_STANDARDS.md` for detailed architecture and implementation rules.
- Prefer minimal, readable, maintainable changes; preserve behavior outside the requested task.
- Respect ownership boundaries; do not create duplicate owners.
- Do not add global systems, Autoloads, frameworks, or architectural layers without a clear requirement.
- Required dependencies and invalid data must fail clearly.
- Handle success, failure, cancellation, and cleanup for lifecycle operations.
- Gameplay systems own gameplay truth. UI reflects state and submits player intent; it does not decide gameplay outcomes.
- Gameplay must not depend on a specific animation, visual effect, or audio asset.
- Keep generic infrastructure separate from gameplay-specific logic.
- Do not implement deferred functionality or resolve pending design decisions without authorization.
- Verify only as deeply as required to prove the task. Never claim runtime behavior from static inspection alone.

## Dependency and Communication Direction

Follow `CODE_STANDARDS.md`. Repository defaults:

- Prefer **downward calls and upward notifications**: coordinators call modules they own; lower-level modules emit signals for events/state changes.
- "Higher/lower level" means architectural responsibility and state ownership, not literal SceneTree position. Parentage defines containment/lifecycle, not automatically architectural ownership.
- Give every dependency a clear direction and reason. Avoid circular dependencies and lower-level callbacks into coordinators.
- External systems communicate only through a System's public Entry script. Do not access internal Managers through NodePaths, properties, or direct references.
- Signals are notifications, not hidden request/response calls. If a result is required, use an explicit method or result contract.
- Do not mechanically replace methods with signals or vice versa.
- The owner of an event/state change defines and emits its signal. An emitter should not require a particular listener or wait for acknowledgement unless an explicit contract requires it.
- UI must not query multiple gameplay systems to reconstruct authoritative state; the responsible coordinator provides display data or a presentation interface.
- Mark dependencies required or optional. Missing required dependencies fail clearly; optional dependencies may disable only the affected feature through an explicit fallback.
- Do not add an Autoload, global event bus, or logging infrastructure to bypass dependency rules.

## Logging

For new logs in important workflows, use `[ScriptName] Description`:

```gdscript
print("[WorldManager] Map initialization started")
push_warning("[RoomSet] Invalid entries were skipped")
push_error("[BattleManager] Initialization failed: required dependency is missing")
```

- Use `print()` for meaningful milestones/state transitions, not per-frame activity.
- Log success only after the operation succeeds.
- Use `push_warning()` for recoverable anomalies with a safe fallback.
- Use `push_error()` for failures that prevent safe completion.
- Logs do not propagate outcomes; return a result or emit a documented completion/failure signal when the caller needs to act.
- Do not bulk-reformat existing logs unless required.

## GDScript Comments

When creating or substantially modifying `.gd` scripts:

- Write short comments in Simplified Chinese; keep identifiers and Godot API names unchanged.
- Add a 2–3 line script header describing purpose and responsibility.
- Add one short method comment describing purpose and key mechanism.
- Comment inside methods only for important branches, state changes, cross-system interactions, and non-obvious decisions.
- Do not write tutorials, large modification notes, or line-by-line code translations.

## Implementation Approval Gate

Match process to the change. Read-only analysis ends with findings. Explicitly requested documentation and routine environment maintenance stay within their stated scope. For a narrow bug fix use the exception below. A task that crosses categories follows the stricter applicable rule. No repeated approval is needed for individual steps of an approved proposal.

New gameplay features, new system capabilities, and significant implementation changes MUST follow the four stages below. Architecture, data-model, persistence, and public-interface changes are always significant.

1. **Analysis (read-only):** Agents may inspect scripts/scenes, search existing implementations, investigate feasibility, identify ownership and missing decisions, and compare approaches. Production implementation changes are not allowed before approval.
2. **Concrete proposal:** Before coding, the executing agent MUST describe:
   - Feature behavior, player experience, and acceptance criteria.
   - Owning System / Subsystem / Component.
   - Exact existing files to modify and new files to create, with each script's responsibility.
   - Classes, methods, signals, and important properties to add/modify.
   - Implementation mechanisms/algorithms and why they are appropriate.
   - Request/event/result flow, data ownership, mutation authority, and object lifecycle.
   - Scene, Resource, NodePath, and Autoload changes.
   - Save-data, persistence, and compatibility impact.
   - Failure, cancellation, retry, and cleanup behavior.
   - Validation/regression plan, risks, constraints, and alternatives.

   Explain why each new script cannot reasonably be handled by an existing script/component. For every new or materially changed method, state its responsibility, inputs, outputs, caller/owner, and interaction with other methods. A high-level feature description alone is insufficient.
3. **Explicit owner approval:** Implementation MUST wait for the project owner's approval of the concrete proposal. Approval covers only its stated scope and approach. Unapproved script additions/removals/replacements, new Managers/Components/Systems/Autoloads, public-interface or ownership changes, material mechanism changes, additional scene/Resource changes, persistence/schema changes, or scope expansion require renewed approval. If blocked, stop the affected work, explain the obstacle and alternatives/impacts, request approval, and resume only after approval.
4. **Implementation review:** Inspect the final diff and compare it with the approved proposal. Report every modified/created/removed/renamed file; every added/modified class, method, signal, and important property; actual mechanisms/data flow; approved or unapproved deviations; validation commands/results; and remaining risks/unverified behavior. Do not claim exact compliance without final-diff inspection.

A narrowly scoped bug fix explicitly requested by the owner may proceed directly if it stays within the requested scope. New features, material architecture changes, expanded file scope, save-format changes, or authoritative ownership changes still require approval. Do not bundle unrelated cleanup into a bug fix. Approval of one task does not authorize subsequent work.

This gate concerns implementation, not read-only investigation. Approval for historical-file cleanup is separate.

## Before Editing

- Inspect `git status`; treat existing uncommitted changes as intentional.
- Record the initial state of directories where task-generated files may be written, so pre-existing files can be distinguished.
- Inspect relevant source, scenes, Resources, configuration, and call sites.
- Identify the smallest required file set and check whether the behavior already exists.
- Preserve unrelated work; do not perform unrelated refactors, broad renames, or legacy repairs.
- Do not add unnecessary dependencies, Autoloads, or global managers.
- Before changing scripts/scenes/Resources, check affected NodePaths, signals, exported references, animation tracks, Resource references, ownership, and initialization order.
- Never manually invent Godot UIDs.

## Godot Validation

Canonical CLI entry point:

```powershell
.\tools\godot_cli.ps1 <Godot args>
```

Use the smallest validation that proves the task: (1) source inspection; (2) targeted Godot CLI validation; (3) targeted scene execution or temporary probe when required; (4) Editor MCP when editor state matters; (5) Runtime MCP when live behavior must be observed.

Prefer targeted runtime checks over broad SceneTree dumps. Put temporary probes/task-specific outputs in `.ai/tmp/<task-id>/` where possible. If a tool requires `.ai/runtime/` or another fixed location, record the exact task-created paths and clean them after validation and process shutdown.

MCP is optional. Use the smallest equivalent CLI or manual check available and report any evidence gaps. No private skill, account or plugin is required to understand the task.

Save validation must use isolated test data and must not overwrite user saves. The wrapper shares its automation profile across invocations. Confirm the actual test destination and keep concurrent writers out. If isolation cannot be demonstrated, skip writes and report the gap.

Prefer a repeatable check for each high-risk behavior. Reuse existing tests. Approved regression tests and fixtures belong in `Tests/` and should run without private state, report clear failures and clean up their own data. Extend a relevant case before adding a new file. Do not retain one-off probes as tests.

For agent-launched Godot processes: track process IDs; ensure test processes exit after success, failure, or timeout; verify related MCP ports are released; never terminate the user's Godot Editor, running game, or unrelated processes; report anything that could not be cleaned up.

## Repository and Git Safety

- Never discard, overwrite, revert, or normalize unrelated user changes.
- Do not create commits, branches, tags, merges, rebases, or pushes unless explicitly requested.
- Do not modify `.gitignore`, `.gitattributes`, repository tooling, or shared infrastructure unless required.
- Never use broad cleanup commands such as `git clean`.
- Avoid wildcard/directory-wide deletion when exact paths can be identified.

## Process Artifacts and Cleanup

Use [the workspace guide](.ai/README.md). Prefer stdout and in-memory checks. Do not generate logs, snapshots, reports, backups, screenshots or task folders by default. If essential, use exact paths under `.ai/tmp/<task-id>/` and record their initial state, including any tool-specific outputs elsewhere.

- Formal deliverables are the approved project changes, including maintained tests, tools and canonical docs. Investigations, plans, inventories, test reports, intermediate exports and helpers are disposable even when useful. Persistent reports require explicit owner authorization for retention. Give findings and evidence directly in the reply.
- After validation and shutdown, remove **all** confirmed current-task process files and the task-only directory before completion. This cleanup is pre-authorized. Use exact paths, no wildcards or broad deletion. Check for outputs outside the expected folder, including `.ai/runtime/`. Do not remove shared state, user data, import caches or active files. Report uncertain ownership or cleanup failures with exact paths and reasons. Known leftovers prevent a clean completion unless the owner explicitly approves retention of those exact paths.
- Existing materials are protected. Never delete, move, rename or archive historical files or empty historical directories without separate owner approval of each exact path. Inspect content, references, active use and historical value first. Recheck immediately before acting and renew approval if changed. Age, name, location, lack of references or general cleanup permission are insufficient. Do not include unrelated historical cleanup.

## Mandatory Task-End Cleanup Review

Compare the final diff and new files against the approved scope. Verify deliverables, validation results, process exit and port release where applicable. Check that no task-only artifacts remain, that pre-existing work is intact and that no report was retained without authorization. Distinguish retained deliverables, removed and remaining artifacts, preserved historical files and any pending cleanup in the final response.

## Documentation Maintenance

Update only the document responsible for the changed information:

- `Docs/README.md`: project stage, environment, blockers, current handoff and immediate direction, verification boundaries.
- `Docs/GAME_DESIGN.md`: user-approved gameplay decisions, scope, and design rules.
- `Docs/DESIGN_*.md`: approved domain parameters and clearly marked examples. Link to their owning rule rather than copying values across documents.
- `Docs/SYSTEM_REGISTRY.md`: approved classifications and verified implementation status. Respect any active architecture freeze.
- `Docs/ARCHITECTURE.md`: system ownership, architecture relationships, contracts, SceneTree structure, and cross-system data flow.
- `Docs/CODEMAP.md`: important file paths, entry points, and navigation guidance.

Do not maintain deprecated parallel documentation. Do not create a separate workflow document for a narrow task unless it has a durable, distinct responsibility and the owner approves it.

## Completion Report

Report in Simplified Chinese. Complete all required inspection, implementation, verification, and cleanup; concise reporting must not reduce the work performed.

Keep the report brief, normally 5–8 bullets, and include:

- Outcome and key changes.
- Every file modified, created, removed, or renamed.
- Validation performed and actual results.
- Godot test-process cleanup status.
- Current-task process-artifact cleanup status.
- Formal deliverables retained.
- Investigation, analysis, verification, and proposal findings with necessary evidence/source paths, risks, and recommendations directly in the final response when persistent report retention was not explicitly authorized. Do not generate a separate permanent completion report by default.
- Remaining issues, unverified behavior, and unresolved owner decisions.
- Deviations from the approved implementation proposal.

Avoid long audits or diagrams unless requested or needed to explain a blocker. Never claim more than was actually inspected, executed, verified, or cleaned up.
