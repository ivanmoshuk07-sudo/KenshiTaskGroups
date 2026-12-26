# KenshiTaskGroups for Meitou — 0.3.0-test4

C# port of the KenshiLua mod for the [Meitou](https://github.com/VlcekM/MeitouClient) client 0.51.x (Meitou interface style).

- The group number (0–3) in every row of the job list, with the same 0..3 list.
- The active group panel, a HUD dock of its own: move, scale or hide it in the HUD edit mode (Settings, Interface).
- Order: group 0, active group, other groups by number. Sorted only on a click, also while paused; nothing runs per tick.
- Groups are kept in the character's `ai` record of the save, key `TaskGroupsMeitou` (the Lua mod's own key `TaskGroups` is not read).

Build: `dotnet build meitou/src/KenshiTaskGroups.csproj -c Release`; the mod folder is `meitou/KenshiTaskGroups` plus `KenshiTaskGroups.dll`.

Tests: copy `meitou/tests/*.cs` into `tests/Meitou.Tests` of a MeitouClient checkout and reference the built DLL there.

Log lines start with `TG_`.
