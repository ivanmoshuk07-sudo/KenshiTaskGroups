// Runs inside a checkout of MeitouClient: copied into tests/Meitou.Tests, which then references the built KenshiTaskGroups.dll.
using System.Numerics;
using Meitou.Data;
using Meitou.Data.Gameplay.Ai;
using Meitou.Simulation;
using Meitou.Simulation.Bodies;
using Meitou.Simulation.Items;
using Meitou.Simulation.Movement;
using Meitou.Simulation.Player;
using Meitou.Simulation.Production;
using Meitou.Simulation.Saving;
using TaskGroups;
using static Meitou.Tests.Bodies.BodyFixtures;
using SimWorld = Meitou.Simulation.World;

namespace Meitou.Tests.Simulation;

public class TaskGroupsTests
{
    [Fact]
    public void RandomListsSortStableWithTheirMoves()
    {
        var random = new Random(7);
        for (int run = 0; run < 3000; run++)
        {
            int n = random.Next(0, 12);
            var groups = Groups.Empty with { Active = random.Next(1, 4) };
            var keys = Enumerable.Range(0, n).Select(i => "k" + i).ToList();
            foreach (string key in keys) groups = groups.With(key, random.Next(0, 4));
            int[] order = groups.Order(keys);
            var list = keys.ToList();
            var moves = Groups.Moves(order);
            foreach (var (from, to) in moves)
            {
                string job = list[from];
                list.RemoveAt(from);
                list.Insert(to, job);
            }

            int[] ranks = [0, 0, 0, 0];
            ranks[groups.Active] = 1;
            for (int g = 1; g <= 3; g++) if (g != groups.Active) ranks[g] = 1 + g;
            var want = keys.Select((k, i) => (k, i)).OrderBy(x => ranks[groups.Of(x.k)]).ThenBy(x => x.i).Select(x => x.k);
            Assert.Equal(want, list);
            Assert.True(moves.Count <= Math.Max(0, n - 1));
            Assert.Equal(groups.Encode(), Groups.Decode(groups.Encode())!.Encode());
        }
    }

    [Fact]
    public void CommandsSortAlsoWhilePausedAndTheGroupsComeBackFromTheSaveField()
    {
        var file = new Meitou.Data.Fcs.FcsFile();
        var db = new GameDatabase();
        db.Apply(file, "none.mod");
        var walk = new OpenGroundWalkability(SyntheticTown.Ground);
        var production = new ProductionSystem(db, BaseGame, BodyOptions.Default, new ItemFactory(db, BaseGame), null);
        var system = new GroupSystem();
        using var world = new SimWorld(new WorldSettings { Seed = 5, PublishSnapshots = false }, walk,
            [new PlayerSystem(), new MovementSystem(new PathService(walk, true)), production, system]);
        world.TellReady(false);
        var cold = new CharacterCold { Name = "W", IsPlayer = true };
        var id = world.Characters.Spawn(new CharacterHot { MaxSpeed = 40, WalkSpeed = 15 }, cold, 0);
        world.RunTick();
        cold.Jobs.AddRange([new(TaskType.OperateMachinery, "a"), new(TaskType.OperateMachinery, "b"), PermaJob.Untargeted(TaskType.JobMedic), new(TaskType.OperateStorage, "c")]);
        string Now() => string.Join(",", cold.Jobs.Select(j => j.Site ?? "medic"));
        string Key(string site) => GroupSystem.KeyOf(cold.Jobs.First(j => j.Site == site));

        world.Commands.Enqueue(new SetJobGroup(id, Key("a"), 2) { Tick = world.Tick });
        world.ApplyPausedInterfaceCommands();
        Assert.Equal("b,medic,c,a", Now());

        world.Commands.Enqueue(new SetJobGroup(id, Key("b"), 1) { Tick = world.Tick });
        world.RunTick();
        Assert.Equal("medic,c,b,a", Now());

        world.Commands.Enqueue(new SwitchGroup([id], 2) { Tick = world.Tick });
        world.ApplyPausedInterfaceCommands();
        Assert.Equal("medic,c,a,b", Now());
        Assert.Equal(2, GroupSystem.Of(id).Active);

        string text = GroupSystem.Of(id).Encode();
        Assert.Equal(text, world.SaveFields.String(id, CharacterSaveRecord.Orders, "TaskGroupsMeitou"));
        new GroupSystem().Ready(world, true);
        Assert.Equal(text, GroupSystem.Of(id).Encode());
    }

    [Fact]
    public void TheDockTakesThePatches()
    {
        var harmony = new HarmonyLib.Harmony("KenshiTaskGroups.test");
        Assert.True(Interface.Patch(harmony));
        Assert.Equal(4, harmony.GetPatchedMethods().Count());
        harmony.UnpatchAll(harmony.Id);
    }
}
