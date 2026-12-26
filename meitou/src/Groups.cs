using System.Collections.Immutable;
using System.Globalization;
using System.Text;

namespace TaskGroups;

/// <summary>One character's groups: the active group (1..3) and the group (1..3) of each job key; a job without an entry is group 0.</summary>
public sealed record Groups(int Active, ImmutableDictionary<string, int> Jobs)
{
    public static readonly Groups Empty = new(1, ImmutableDictionary<string, int>.Empty.WithComparers(StringComparer.Ordinal));

    public bool IsEmpty => Active == 1 && Jobs.IsEmpty;

    public int Of(string key) => Jobs.GetValueOrDefault(key);

    public Groups With(string key, int group) => this with { Jobs = group == 0 ? Jobs.Remove(key) : Jobs.SetItem(key, group) };

    /// <summary>Order: group 0, the active group, the other groups by number.</summary>
    public int Rank(int group) => group == 0 ? 0 : group == Active ? 1 : 1 + group;

    /// <summary>The wanted order of <paramref name="keys"/> as indices into it: stable, so the order inside a group is kept.</summary>
    public int[] Order(IReadOnlyList<string> keys) => [.. Enumerable.Range(0, keys.Count).OrderBy(i => Rank(Of(keys[i])))];

    /// <summary>
    /// The moves (from, to: take out, put in) that bring <paramref name="order"/> about. Jobs outside the longest run already in order are moved,
    /// each once; the rest stay where they are.
    /// </summary>
    public static List<(int From, int To)> Moves(int[] order)
    {
        int n = order.Length;
        var place = new int[n];
        for (int k = 0; k < n; k++) place[order[k]] = k;

        var length = new int[n];
        var before = new int[n];
        int end = -1;
        for (int i = 0; i < n; i++)
        {
            (length[i], before[i]) = (1, -1);
            for (int j = 0; j < i; j++)
                if (place[j] < place[i] && length[j] + 1 > length[i]) (length[i], before[i]) = (length[j] + 1, j);
            if (end < 0 || length[i] > length[end]) end = i;
        }

        var stays = new bool[n];
        for (int i = end; i >= 0; i = before[i]) stays[i] = true;

        var now = Enumerable.Range(0, n).ToList();
        var moves = new List<(int, int)>();
        for (int k = 0; k < n; k++)
        {
            if (stays[order[k]]) continue;

            int from = now.IndexOf(order[k]);
            int previous = k == 0 ? -1 : now.IndexOf(order[k - 1]);
            int to = from < previous ? previous : previous + 1;
            if (from == to) continue;

            moves.Add((from, to));
            now.RemoveAt(from);
            now.Insert(to, order[k]);
        }

        return moves;
    }

    /// <summary>The save text: <c>m1;a=&lt;active&gt;;&lt;job key&gt;=&lt;group&gt;;...</c></summary>
    public string Encode()
    {
        var text = new StringBuilder("m1;a=").Append(Active.ToString(CultureInfo.InvariantCulture));
        foreach (var (key, group) in Jobs.OrderBy(j => j.Key, StringComparer.Ordinal)) text.Append(';').Append(key).Append('=').Append(group);
        return text.ToString();
    }

    /// <summary>Reads <see cref="Encode"/>'s text; null for another version.</summary>
    public static Groups? Decode(string text)
    {
        var parts = text.Split(';');
        if (parts[0] != "m1") return null;

        var groups = Empty;
        foreach (string part in parts.Skip(1))
        {
            int cut = part.LastIndexOf('=');
            if (cut <= 0 || !int.TryParse(part.AsSpan(cut + 1), NumberStyles.None, CultureInfo.InvariantCulture, out int value) || value is < 1 or > 3)
                continue;

            string key = part[..cut];
            groups = key == "a" ? groups with { Active = value } : groups.With(key, value);
        }

        return groups;
    }
}
