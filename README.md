# KenshiTaskGroups (Task Groups) — 0.2.0 (test)

Kenshi mod on [KenshiLua](https://github.com/Genpretz/KenshiLua) **0.3.13**. Lets you put the jobs of your squad members into numbered groups and bring a whole group to the top of a character's job list with one click.

Мод для Kenshi на KenshiLua 0.3.13: групи завдань для NPC гравця. Тексти в грі — російською.

## What it does

- Every row of a player character's job list gets a small button next to the **X**. Click it and pick a group **0–3** (default 0 = no group).
- A panel that looks like the vanilla floor switch sits above the time-speed panel. Its arrows switch the **active group 1–3** of the **selected** characters; it shows `Jobs N` (in Russian `Задачи N`), or `mixed` (`разные`) when the selected characters have different active groups. The caption follows the game language; unknown languages fall back to English.
- Job order (higher = higher priority in Kenshi): **group 0 → active group → other groups by number**. The order inside a group is kept. A new job counts as group 0 and takes its place on the next switch or group change.
- Group assignments and the active group are stored **inside the game save** (the character's `ai` data, key `TaskGroups`). The job order itself is saved by the game.
- No periodic checks: the mod only reacts to game events and clicks.
- Panel position, size and arrow layout are taken from the live in-game floor panel, so it works with the vanilla UI and with UI mods such as *Dark UI - 2 Rows*.

Kenshi has no per-job on/off switch (only the character's whole **Jobs** toggle), so other groups are moved down, not disabled.

## Install

1. Install RE_Kenshi and KenshiLua 0.3.13 (Steam Workshop 3817000612).
2. Copy the `KenshiTaskGroups` folder into `Kenshi/mods/`.
3. Enable **KenshiTaskGroups** in the launcher.

Removing the mod: tested on a copy of a save — a save with groups loads, saves and reloads without the mod.

## Files

- `KenshiTaskGroups/KenshiTaskGroups.mod` — empty FCS mod file (no records).
- `KenshiTaskGroups/scripts/init/TaskGroups.lua` — the whole mod (single file, no `require`).
- `tests/mock_ui.lua` — UI, sorting and save/load checks with fake game objects.
- `tests/fuzz_sort.lua` — 3000 random job lists (with duplicate jobs) for the sorting code.
- `tools/run_tests.py` — runs both tests under LuaJIT (`pip install lupa`).
- `tools/package.py` — builds `dist/KenshiTaskGroups_<version>.zip`.

## Console (KenshiLua)

- `TaskGroups.verbose = true` — detailed log (`[TaskGroups][DEBUG]`).
- `TaskGroups.dump()` — print all groups in memory.
- `TaskGroups.saveStats()` — save/load counters.

Log lines are written to `KenshiLua.log` with the prefix `[TaskGroups]`.

## Status

0.2.0 (test): group 0 always first; panel caption «Задачи» and translated by game language.

0.1.0 — first release. Tested in game: vanilla UI and Dark UI - 2 Rows, save/load, loading a save without groups, removing the mod.
