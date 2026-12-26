using Meitou.Modding;
using Meitou.Simulation;

namespace TaskGroups;

/// <summary>Entry type (meitou.json "entry").</summary>
public sealed class TaskGroupsMod : IMod
{
    public const string Version = "0.3.0-test4";

    public void Initialize(ModContext context)
    {
        Log.Bind(context);
        Texts.Use(context.Language);
        context.RegisterCommand("set-group", new SetJobGroupCodec());
        context.RegisterCommand("switch", new SwitchGroupCodec());
        context.AddSystem("groups", _ => new GroupSystem(), SystemAnchor.End);
        bool drawn = false;
        try { drawn = Interface.Patch(context.Harmony); }
        catch (Exception e) { Log.Error("PATCH_FAIL", e.ToString()); }
        if (drawn) Interface.AddPanel(context);
        Log.Info("LOADED", $"{Version} language={context.Language} text=\"{Texts.Jobs} N\" / \"{Texts.Mixed}\" interface={drawn}");
    }
}

/// <summary>Log lines <c>TG_CODE detail</c>; an error of one code only its first three times.</summary>
static class Log
{
    static ModContext? s_context;
    static readonly System.Collections.Concurrent.ConcurrentDictionary<string, int> s_errors = new();

    public static void Bind(ModContext context) => s_context = context;

    public static void Info(string code, string detail) => s_context?.Log($"TG_{code} {detail}");

    public static void Error(string code, string detail)
    {
        if (s_errors.AddOrUpdate(code, 1, (_, n) => n + 1) <= 3) s_context?.LogError($"TG_{code} {detail}");
    }
}

/// <summary>The panel's words in the game's language ("Jobs" as the game's own JOBS button), English for one not listed.</summary>
static class Texts
{
    static readonly Dictionary<string, (string Jobs, string Mixed, string Pick, string Switch, string Title)> s_all = new(StringComparer.OrdinalIgnoreCase)
    {
        ["en"] = ("Jobs", "mixed", "Job group", "Active job group of the selected characters", "Job groups"),
        ["ru"] = ("Задачи", "разные", "Группа задачи", "Активная группа задач выбранных персонажей", "Группы задач"),
        ["uk"] = ("Роботи", "різні", "Група роботи", "Активна група робіт вибраних персонажів", "Групи робіт"),
        ["de"] = ("Auftr.", "gemischt", "Auftragsgruppe", "Aktive Auftragsgruppe der gewählten Figuren", "Auftragsgruppen"),
        ["es"] = ("Tareas", "mixtas", "Grupo de tareas", "Grupo de tareas activo de los personajes elegidos", "Grupos de tareas"),
        ["fr"] = ("Tâches", "mixtes", "Groupe de tâches", "Groupe de tâches actif des personnages choisis", "Groupes de tâches"),
        ["it"] = ("Lavori", "misti", "Gruppo di lavori", "Gruppo di lavori attivo dei personaggi scelti", "Gruppi di lavori"),
        ["pt"] = ("Tarefas", "mistas", "Grupo de tarefas", "Grupo de tarefas ativo dos personagens escolhidos", "Grupos de tarefas"),
        ["ja"] = ("仕事", "混在", "仕事グループ", "選択中のキャラクターの有効な仕事グループ", "仕事グループ"),
        ["ko"] = ("작업", "혼합", "작업 그룹", "선택한 캐릭터의 활성 작업 그룹", "작업 그룹"),
        ["zh"] = ("工作", "混合", "工作组", "所选角色的当前工作组", "工作组"),
    };

    public static string Jobs = "", Mixed = "", Pick = "", Switch = "", Title = "";

    public static void Use(string language) =>
        (Jobs, Mixed, Pick, Switch, Title) = s_all.GetValueOrDefault(language.Split('_', '-')[0], s_all["en"]);
}
