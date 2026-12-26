using System.Numerics;
using HarmonyLib;
using Meitou.Data.Ui;
using Meitou.Game;
using Meitou.Game.Rendering.Ui;
using Meitou.Game.Ui;
using Meitou.Game.Ui.Hud;
using Meitou.Game.Ui.Kit;
using Meitou.Modding;
using Meitou.Simulation;
using Meitou.Simulation.Production;

namespace TaskGroups;

/// <summary>
/// The Meitou HUD's part: the group number in each row of the job list with its 0..3 list, and the active group's panel which
/// looks like the floor panel. The rows are drawn inside the game's command dock (Harmony on <see cref="CommandDock"/>), the panel is a dock of the
/// mod's; both on the host's thread.
/// </summary>
static class Interface
{
    /// <summary>Logical width the number takes from a row's text.</summary>
    const float Strip = 20f;

    static bool s_off;

    /// <summary>The HUD's canvas, kept from the command dock (drawn before the mods' docks) for the panel's arrows and text.</summary>
    static KitCanvas? s_canvas;

    static WorldSnapshot? s_selectedFor;
    static CharacterSnapshot[] s_selected = [];
    static float s_wide;
    static bool s_rowsDrawn, s_pickerRow;
    static (CharacterId Character, string Job, UiRect Anchor)? s_picker;
    static (bool Set, bool Blocked) s_input;

    /// <summary>Patches the dock; false (and logged) when this release's dock has other methods.</summary>
    public static bool Patch(Harmony harmony)
    {
        var patches = new (string Method, string? Before, string? After)[]
        {
            (nameof(CommandDock.DrawJobRow), nameof(RowBefore), nameof(RowAfter)),
            (nameof(CommandDock.DrawJobRowFill), nameof(Widen), null),
            (nameof(CommandDock.DrawJobButtons), nameof(Widen), null),
            (nameof(CommandDock.Draw), nameof(DockBefore), nameof(DockAfter)),
        };
        foreach (var (method, before, after) in patches)
        {
            if (AccessTools.DeclaredMethod(typeof(CommandDock), method) is not { } target)
            {
                Log.Error("PATCH_MISSING", $"CommandDock.{method} not found; no interface");
                harmony.UnpatchAll(harmony.Id);
                return false;
            }

            harmony.Patch(target, before is null ? null : new HarmonyMethod(typeof(Interface), before),
                after is null ? null : new HarmonyMethod(typeof(Interface), after));
        }

        Log.Info("PATCHED", $"methods={patches.Length}");
        return true;
    }

    static void Fail(string where, Exception e)
    {
        s_off = true;
        s_picker = null;
        Log.Error("UI_OFF", $"at={where} {e}");
    }

    #region Job rows

    /// <summary>The row's text and drag handle end earlier; <see cref="Widen"/> gives the fill and the game's buttons their width back.</summary>
    static void RowBefore(ref UiRect rowR, float s)
    {
        s_wide = s_off ? 0 : Strip * s;
        rowR = rowR with { Width = rowR.Width - s_wide };
    }

    static void Widen(ref UiRect rowR) => rowR = rowR with { Width = rowR.Width + s_wide };

    static void RowAfter(KitCanvas canvas, PlayerInterface player, CharacterSnapshot own, int i, UiRect rowR, float s)
    {
        if (s_off) return;

        try
        {
            var job = own.Jobs[i];
            string key = GroupSystem.KeyOf(job);
            s_rowsDrawn = true;

            // rowR is the narrowed row here; the number stands left of the game's haul reach, ^ and x buttons.
            bool reach = SquadAiTab.ShowsHaulReach(player.Session.CurrentSnapshot) && PermaJobs.HasHaulReach(job.Type);
            float w = 17f * s, h = 18f * s;
            var box = new UiRect(rowR.X + rowR.Width - (38f + (reach ? 52f : 0f)) * s, rowR.Y + (rowR.Height - h) * 0.5f, w, h);
            bool open = s_picker is { } p && p.Character == own.Id && p.Job == key;
            if (open)
            {
                s_pickerRow = true;
                s_picker = (own.Id, key, box);
            }

            int group = GroupSystem.Of(own.Id).Of(key);
            if (canvas.ForgedButton(KitMotion.Id(0x7A10u, i), box, Digit(group), selected: open || group != 0, fontSize: 10f, uppercase: false,
                tooltip: Texts.Pick))
            {
                s_picker = open ? null : (own.Id, key, box);
                s_pickerRow = true;
            }
        }
        catch (Exception e) { Fail("row", e); }
    }

    #endregion

    #region The 0..3 list

    static UiRect ListRect(UiRect anchor, float s) =>
        new(anchor.X - 2f * s, anchor.Y - 4f * anchor.Height - 4f * s, anchor.Width + 4f * s, 4f * anchor.Height + 4f * s);

    static float ScaleOf(HudDockPlacement placement, float baseScale) => baseScale * placement.Scale;

    /// <summary>The rows under the open list take no pointer.</summary>
    static void DockBefore(KitCanvas canvas, HudDockPlacement placement, float baseScale)
    {
        s_canvas = canvas;
        s_rowsDrawn = s_pickerRow = false;
        s_input = default;
        if (s_off || s_picker is not { } picker || !placement.Visible) return;

        var input = canvas.Input;
        if (!ListRect(picker.Anchor, ScaleOf(placement, baseScale)).Contains(input.Pointer.X, input.Pointer.Y)) return;

        s_input = (true, input.BlockedByWindow);
        input.BlockedByWindow = true;
    }

    static void DockAfter(KitCanvas canvas, PlayerInterface player, HudDockPlacement placement, float baseScale)
    {
        if (s_input.Set) canvas.Input.BlockedByWindow = s_input.Blocked;
        if (s_off || !placement.Visible) return;

        float previous = canvas.Scale;
        float s = ScaleOf(placement, baseScale);
        canvas.Scale = s;
        try
        {
            DrawList(canvas, player, s);
        }
        catch (Exception e) { Fail("dock", e); }
        finally { canvas.Scale = previous; }
    }

    /// <summary>The open 0..3 list over its row's number, 3 on top.</summary>
    static void DrawList(KitCanvas canvas, PlayerInterface player, float s)
    {
        // The rows were drawn (not replayed from the dock's cache) without this one: another character, or the job is gone.
        if (s_rowsDrawn && !s_pickerRow) s_picker = null;
        if (s_picker is not { } picker) return;

        var input = canvas.Input;
        var list = ListRect(picker.Anchor, s);
        bool outside = !list.Contains(input.Pointer.X, input.Pointer.Y) && !picker.Anchor.Contains(input.Pointer.X, input.Pointer.Y);
        if (input._leftJustPressed && outside)
        {
            s_picker = null;
            return;
        }

        input.RegisterHitArea(list);
        canvas.Plate(list);
        int now = GroupSystem.Of(picker.Character).Of(picker.Job);
        for (int group = 0; group <= 3; group++)
        {
            var box = picker.Anchor with { Y = list.Y + 2f * s + (3 - group) * picker.Anchor.Height };
            if (!canvas.ForgedButton(KitMotion.Id(0x7A20u, group), box, Digit(group), selected: group == now, fontSize: 10f, uppercase: false)) continue;

            player.Say(new SetJobGroup(picker.Character, picker.Job, group) { Tick = player.Session.CommandTick });
            s_picker = null;
        }
    }

    #endregion

    #region Panel

    /// <summary>
    /// The active group panel: a dock of its own, which the player moves, scales and hides in the HUD's edit mode. First it stands over the time
    /// buttons of the default layout, clear of the outpost card.
    /// </summary>
    public static void AddPanel(ModContext context)
    {
        context.MeitouUi.AddHudDock("panel", new MeitouDockOptions(Texts.Title, 136f, 38f, HudAnchor.BottomRight, -288f, -270f), DrawPanel);
        Log.Info("PANEL_ADDED", "dock=KenshiTaskGroups:panel anchor=BottomRight offset=-288,-270");
    }

    static void DrawPanel(MeitouHudContext context, IMeitouCanvas ui, UiRect r)
    {
        if (s_canvas is not { } canvas) return;

        float s = ui.Scale;
        if (!ReferenceEquals(s_selectedFor, context.Snapshot))
        {
            s_selected = [.. context.Snapshot.Characters.Where(c => c.Selected)];
            s_selectedFor = context.Snapshot;
        }

        var selected = s_selected;
        int common = Common(selected);
        float bw = 22f * s, bh = 24f * s, by = r.Y + (r.Height - bh) * 0.5f;
        var down = new UiRect(r.X + 5f * s, by, bw, bh);
        var up = new UiRect(r.X + r.Width - 5f * s - bw, by, bw, bh);
        var atlas = canvas.Renderer.Atlas;
        bool any = selected.Length > 0;
        if (Arrow(canvas, 0, down, any, atlas.HasAtlas, atlas.FloorDownNormal, atlas.FloorDownHover, "v", s)) Switch(context, selected, common, -1);
        if (Arrow(canvas, 1, up, any, atlas.HasAtlas, atlas.FloorUpNormal, atlas.FloorUpHover, "^", s)) Switch(context, selected, common, 1);

        string caption = common switch { < 0 => "-", 0 => Texts.Mixed, _ => $"{Texts.Jobs} {common}" };
        var middle = new UiRect(down.X + bw, r.Y, up.X - down.X - bw, r.Height);
        float size = 12.5f * s, room = middle.Width - 2f * s, wide = canvas.Renderer.MeasureText(caption, size);
        if (wide > room) size *= room / wide;   // shrunk, never cut: the number is at the end
        canvas.DrawCenteredText(caption, middle, size, canvas.Tokens.PaperLight);
    }

    static bool Arrow(KitCanvas canvas, int index, UiRect box, bool enabled, bool hasAtlas, MeitouAtlas.AtlasRegion normal, MeitouAtlas.AtlasRegion hover, string fallback, float s)
    {
        var (hovered, _, clicked, _, _) = canvas.Input.Interact(KitMotion.Id(0x7A30u, index), box, Texts.Switch);
        if (hasAtlas && normal.Valid)
            canvas.Renderer.Sprite(enabled && hovered ? hover : normal, box, new Vector4(1f, 1f, 1f, enabled ? 1f : 0.3f));
        else canvas.DrawCenteredText(fallback, box, 11f * s, enabled ? canvas.Tokens.PaperLight : canvas.Tokens.Greyed);
        return enabled && clicked;
    }

    /// <summary>The group all of them have active; 0 when they differ, -1 for no one.</summary>
    static int Common(IReadOnlyList<CharacterSnapshot> selected)
    {
        int common = -1;
        for (int k = 0; k < selected.Count; k++)
        {
            int active = GroupSystem.Of(selected[k].Id).Active;
            if (common < 0) common = active;
            else if (common != active) return 0;
        }

        return common;
    }

    static void Switch(MeitouHudContext context, IReadOnlyList<CharacterSnapshot> selected, int common, int step)
    {
        int next = common <= 0 ? step > 0 ? 1 : 3 : (common - 1 + step + 3) % 3 + 1;
        context.Enqueue(new SwitchGroup([.. selected.Select(c => c.Id)], next) { Tick = context.Snapshot.Tick });
    }

    static string Digit(int group) => group switch { 1 => "1", 2 => "2", 3 => "3", _ => "0" };

    #endregion
}
