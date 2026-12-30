module uim.studio.domain.services.profiles;

import core.demangle : demangle;
import std.algorithm : map, min, sort, startsWith, sum;
import std.array : join, split;
import std.conv : ConvException, to;
import std.string : lastIndexOf, lineSplitter, strip;
import uim.studio.domain.entities.performance;
import uim.studio.domain.entities.report : Location;

/// Read the calls that programs built with `-profile` write to trace.log.
/// Only the first part has exact numbers: `mangled name, calls, ticks with callees, own ticks`.
ProfileEntry[] parseTimeProfile(string log, out ulong total) {
    ProfileEntry[] result;
    ulong[] trees;
    ulong whole;
    foreach (line; log.lineSplitter) {
        if (line.startsWith("========")) break;
        if (!line.length || line[0] == '\t' || line[0] == '-') continue;
        const parts = line.split('\t');
        if (parts.length != 4) continue;
        try {
            ProfileEntry entry;
            entry.name = readableName(parts[0]);
            entry.count = parts[1].to!ulong;
            const tree = parts[2].to!ulong;
            entry.amount = parts[3].to!ulong;
            trees ~= tree;
            if (parts[0] == "_Dmain") {
                whole = tree;
                if (!entry.count) entry.count = 1; // The runtime does not always count its own call
            }
            result ~= entry;
        } catch (ConvException) continue;
    }
    total = result.map!(entry => entry.amount).sum;
    if (!whole) whole = total;
    foreach (index, ref entry; result) {
        entry.share = total ? entry.amount / cast(double) total : 0;
        entry.totalShare = whole ? min(1.0, trees[index] / cast(double) whole) : 0;
    }
    result.sort!((a, b) => a.amount > b.amount);
    return result;
}

/// Read the allocations that programs built with `-profile=gc` write to profilegc.log:
/// `bytes, allocations, type function file:line`.
ProfileEntry[] parseMemoryProfile(string log, out ulong total) {
    ProfileEntry[] result;
    foreach (line; log.lineSplitter) {
        const parts = line.split('\t');
        if (parts.length != 3) continue;
        try {
            ProfileEntry entry;
            entry.amount = parts[0].strip.to!ulong;
            entry.count = parts[1].strip.to!ulong;
            const words = outerWords(parts[2]);
            if (words.length < 3) continue;
            entry.type = words[0 .. $ - 2].join(" ");
            entry.name = words[$ - 2];
            const place = words[$ - 1];
            const colon = place.lastIndexOf(':');
            if (colon > 0) entry.location = Location(place[0 .. colon], place[colon + 1 .. $].to!size_t);
            result ~= entry;
        } catch (ConvException) continue; // The headline
    }
    total = result.map!(entry => entry.amount).sum;
    foreach (ref entry; result) entry.share = total ? entry.amount / cast(double) total : 0;
    result.sort!((a, b) => a.amount > b.amount);
    return result;
}

/// Split at spaces that are not inside of parentheses.
private string[] outerWords(string text) {
    string[] result;
    size_t start;
    long depth;
    foreach (index, char c; text) {
        if (c == '(') depth++;
        else if (c == ')') depth--;
        else if (c == ' ' && depth <= 0) {
            if (index > start) result ~= text[start .. index];
            start = index + 1;
        }
    }
    if (start < text.length) result ~= text[start .. $];
    return result;
}

private string readableName(string mangled) {
    if (mangled == "_Dmain") return "main";
    return mangled.length > 4096 ? mangled : demangle(mangled).idup;
}

/// Name with its module, but without types, attributes, parameters and template arguments:
/// `pure int app.K!(int).K.sum(int[])` becomes `app.K.sum`.
string plainName(string name) {
    char[] flat;
    long depth;
    foreach (char c; name) {
        if (c == '(') depth++;
        else if (c == ')') depth--;
        else if (depth <= 0 && c != '!') flat ~= c;
    }
    const words = flat.idup.split;
    if (!words.length) return null;
    string[] result;
    // The member of an eponymous template has the same name as the template
    foreach (part; words[$ - 1].split('.')) if (!result.length || result[$ - 1] != part) result ~= part;
    return result.join(".");
}

unittest {
    ulong total;
    auto entries = parseTimeProfile("------------------\n\t    1\t_Dmain\n_D3app3fibFiZi\t150\t600\t600\n"
        ~ "\t  149\t_D3app3fibFiZi\n------------------\n_Dmain\t0\t800\t200\n\t    1\t_D3app3fibFiZi\n"
        ~ "======== Timer frequency unknown, Times are in Megaticks ========\nx\t1\t1\t1\n", total);
    assert(total == 800 && entries.length == 2);
    assert(entries[0].name == "int app.fib(int)" && entries[0].count == 150);
    assert(entries[0].share == 0.75 && entries[0].totalShare == 0.75);
    assert(entries[1].name == "main" && entries[1].count == 1 && entries[1].share == 0.25 && entries[1].totalShare == 1);

    entries = parseMemoryProfile("bytes allocated, allocations, type, function, file:line\n"
        ~ "             32\t              1\tconst(int)[] app.f!(int, 3).f source/app.d:6\n"
        ~ "             96\t              8\tint[] app.P.add source/app.d:3\n", total);
    assert(total == 128 && entries.length == 2);
    assert(entries[0].name == "app.P.add" && entries[0].type == "int[]" && entries[0].share == 0.75);
    assert(entries[1].name == "app.f!(int, 3).f" && entries[1].type == "const(int)[]");
    assert(entries[0].location == Location("source/app.d", 3) && entries[0].count == 8);
    assert(parseTimeProfile("", total) is null && parseMemoryProfile("", total) is null);
}

unittest {
    assert(plainName("int app.K!(int).K.sum(int[])") == "app.K.sum");
    assert(plainName("pure nothrow const(char)[] app.main().__lambda6(int)") == "app.main.__lambda6");
    assert(plainName("main") == "main" && plainName("") is null);
}
