using System.Collections.Concurrent;
using Meitou.Simulation;
using Meitou.Simulation.Network;
using Meitou.Simulation.Production;
using Meitou.Simulation.Saving;

namespace TaskGroups;

/// <summary>Puts a job of a character into a group (0: none).</summary>
public sealed record SetJobGroup(CharacterId Character, string Job, int Group) : SimCommand, IPausedCommand;

/// <summary>Makes a group the active one of the characters.</summary>
public sealed record SwitchGroup(IReadOnlyList<CharacterId> Characters, int Active) : SimCommand, IPausedCommand;

/// <summary>
/// Keeps the groups and sorts the job lists, only when a command comes (also while paused); nothing runs per tick. The groups live in the
/// character's <c>ai</c> record of the save (<see cref="CharacterSaveFields"/>).
/// </summary>
sealed class GroupSystem : IPausedCommandHandler, IWorldReady
{
    const string SaveKey = "TaskGroupsMeitou";

    /// <summary>The groups the interface shows, written in the serial steps and read on the host's thread.</summary>
    static ConcurrentDictionary<CharacterId, Groups> s_shown = new();

    public static Groups Of(CharacterId id) => s_shown.GetValueOrDefault(id) ?? Groups.Empty;

    /// <summary>What names a job in its list: its type and target. The game takes a job type (or type and target) once only.</summary>
    public static string KeyOf(PermaJob job)
    {
        string target = job.Site ?? (job.Character.IsNone ? "-" : "char:" + job.Character);
        return $"{(int)job.Type}|{target.Replace(';', ',')}";
    }

    public void Ready(World world, bool fromSave)
    {
        var loaded = new ConcurrentDictionary<CharacterId, Groups>();
        var table = world.Characters;
        for (int slot = 0; slot < table.HighWater; slot++)
        {
            if (table.Cold(slot) is not { IsPlayer: true } cold) continue;

            var id = table.IdOf(slot);
            if (world.SaveFields.String(id, CharacterSaveRecord.Orders, SaveKey) is not { } text) continue;
            if (Groups.Decode(text) is not { } groups)
            {
                Log.Error("LOAD_DECODE_FAIL", $"char={id} text={text}");
                continue;
            }

            loaded[id] = groups;
            world.SaveFields.SetString(id, CharacterSaveRecord.Orders, SaveKey, text);
            int found = cold.Jobs.Count(j => groups.Of(KeyOf(j)) != 0);
            Log.Info("LOAD_APPLY", $"char={id} active={groups.Active} groups={groups.Jobs.Count} jobs_found={found} list=[{List(cold, groups)}]");
        }

        s_shown = loaded;
        Log.Info("WORLD_READY", $"from_save={fromSave} characters_with_groups={loaded.Count}");
    }

    public void Inputs(World world, IReadOnlyList<SimCommand> commands)
    {
        for (int k = 0; k < commands.Count; k++)
        {
            switch (commands[k])
            {
                case SetJobGroup { Group: >= 0 and <= 3 } set:
                    int old = Of(set.Character).Of(set.Job);
                    if (old == set.Group) break;
                    Log.Info("GROUP_SET", $"char={set.Character} job={set.Job} {old}->{set.Group}");
                    Change(world, set.Character, Of(set.Character).With(set.Job, set.Group), "groupSet");
                    break;
                case SwitchGroup { Active: >= 1 and <= 3 } change:
                    Log.Info("PANEL_SWITCH", $"active={change.Active} chars={change.Characters.Count}");
                    foreach (var id in change.Characters) Change(world, id, Of(id) with { Active = change.Active }, "switch");
                    break;
            }
        }
    }

    static void Change(World world, CharacterId id, Groups groups, string reason)
    {
        var table = world.Characters;
        if (!table.TryResolveNext(id, out int slot) || table.Cold(slot) is not { IsPlayer: true } cold)
        {
            Log.Info("SKIP", $"char={id} reason=not-a-player-character");
            return;
        }

        s_shown[id] = groups;
        if (groups.IsEmpty) world.SaveFields.Remove(id, CharacterSaveRecord.Orders, SaveKey);
        else world.SaveFields.SetString(id, CharacterSaveRecord.Orders, SaveKey, groups.Encode());
        Sort(world, id, cold, groups, reason);
    }

    static void Sort(World world, CharacterId id, CharacterCold cold, Groups groups, string reason)
    {
        var keys = cold.Jobs.Select(KeyOf).ToArray();
        int[] order = groups.Order(keys);
        var moves = Groups.Moves(order);
        if (moves.Count == 0) return;
        if (world.SystemOf<ProductionSystem>() is not { } production)
        {
            Log.Error("SORT_NO_SYSTEM", "ProductionSystem not found");
            return;
        }

        string before = List(cold, groups);
        // The game's own move, so the running job keeps its place in the list and the character thinks again.
        foreach (var (from, to) in moves) production.MoveJobTo(world, new MoveJob(id, from, to) { Tick = world.Tick });

        bool right = cold.Jobs.Select(KeyOf).SequenceEqual(order.Select(i => keys[i]));
        string line = $"char={id} reason={reason} active={groups.Active} moves={moves.Count} before=[{before}] after=[{List(cold, groups)}]";
        if (right) Log.Info("SORT", line);
        else Log.Error("SORT_RESULT_MISMATCH", line);
    }

    static string List(CharacterCold cold, Groups groups) => string.Join(", ", cold.Jobs.Select(j => $"{j.Type}:{groups.Of(KeyOf(j))}"));
}

/// <summary>The commands on the wire (a joined player's game).</summary>
sealed class SetJobGroupCodec : ICommandCodec<SetJobGroup>
{
    public void Write(BinaryWriter writer, SetJobGroup command)
    {
        writer.Write(command.Character.Slot);
        writer.Write(command.Character.Generation);
        writer.Write(command.Job);
        writer.Write(command.Group);
    }

    public SetJobGroup Read(BinaryReader reader, long tick) =>
        new(new CharacterId(reader.ReadInt32(), reader.ReadInt32()), reader.ReadString(), reader.ReadInt32()) { Tick = tick };
}

/// <inheritdoc cref="SetJobGroupCodec"/>
sealed class SwitchGroupCodec : ICommandCodec<SwitchGroup>
{
    public void Write(BinaryWriter writer, SwitchGroup command)
    {
        writer.Write(command.Active);
        writer.Write(command.Characters.Count);
        foreach (var id in command.Characters)
        {
            writer.Write(id.Slot);
            writer.Write(id.Generation);
        }
    }

    public SwitchGroup Read(BinaryReader reader, long tick)
    {
        int active = reader.ReadInt32();
        var ids = new CharacterId[Math.Clamp(reader.ReadInt32(), 0, 4096)];
        for (int k = 0; k < ids.Length; k++) ids[k] = new CharacterId(reader.ReadInt32(), reader.ReadInt32());
        return new(ids, active) { Tick = tick };
    }
}
