module uim.studio.application.usecases.measureproject;

import std.algorithm : canFind;
import std.conv : to;
import std.exception : enforce;
import std.string : lastIndexOf;
import uim.studio.application.dtos.project;
import uim.studio.application.usecases.analyzeproject;
import uim.studio.application.usecases.buildproject;
import uim.studio.domain.entities.performance;
import uim.studio.domain.entities.report : Location;
import uim.studio.domain.enumerations.symbols : SymbolKind;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.services.profiles;
import uim.studio.domain.types.toolchain;
import uim.studio.ports.gateways.toolchain;

/// Measures how fast a project is and which of its functions need time or memory.
final class MeasureProject {
    enum uint minRuns = 3;
    enum uint maxRuns = 100;
    enum uint defaultRuns = 10;
    private enum maxEntries = 200;
    private BuildProject builder;
    private Toolchain toolchain;
    private AnalyzeProject analyzer;

    this(BuildProject builder, Toolchain toolchain, AnalyzeProject analyzer) {
        this.builder = builder;
        this.toolchain = toolchain;
        this.analyzer = analyzer;
    }

    /// Run the project several times with each compiler. An additional first run fills the caches.
    Benchmark[] benchmark(Project project, const string[] compilers, BuildMode mode, ProgramInput input, uint runs) {
        enforce!ValidationException(compilers.length, "Bitte mindestens einen Compiler wählen.");
        enforce!ValidationException(runs >= minRuns && runs <= maxRuns,
            "Möglich sind " ~ minRuns.to!string ~ " bis " ~ maxRuns.to!string ~ " Läufe.");
        BuildJob[] jobs;
        foreach (index, compiler; compilers)
            if (!compilers[0 .. index].canFind(compiler)) jobs ~= builder.prepare(project, compiler, mode, input);
        builder.lockForBuild();
        scope(exit) builder.unlock();

        Benchmark[] result;
        foreach (job; jobs) {
            Benchmark item;
            item.compiler = job.compiler;
            item.build = toolchain.build(job);
            if (item.build.isSuccess) {
                item.measurement = toolchain.measure(job, input, runs + 1);
                if (item.measurement.samples.length) item.measurement.samples = item.measurement.samples[1 .. $];
                item.timing = Timing.of(item.measurement.samples);
            }
            result ~= item;
        }
        return result;
    }

    /// Run the project once and find its most expensive functions.
    /// Params:
    ///   checkpoint = called during the analysis, so that other requests are served. May be null.
    Profile profile(Project project, string compiler, ProfileKind kind, ProgramInput input,
        scope void delegate() @safe checkpoint = null) {
        auto job = builder.prepare(project, compiler,
            kind == ProfileKind.memory ? BuildMode.profileMemory : BuildMode.profile, input);
        enforce!ValidationException(job.compiler.usesDub, job.compiler.name ~ " unterstützt kein Profiling.");
        Profile result;
        result.kind = kind;
        string log;
        {
            builder.lockForBuild();
            scope(exit) builder.unlock();
            result.build = toolchain.build(job);
            if (!result.build.isSuccess) return result;
            result.program = toolchain.run(job, input);
            result.hasRun = true;
            // Programs write the profile when they end
            if (result.program.isTimeout || result.program.isTruncated) return result;
            log = toolchain.readProfile(job);
        }
        enforce!ValidationException(log !is null, "Das Programm hat kein Profil geschrieben. " ~ job.compiler.name
            ~ (kind == ProfileKind.memory ? " unterstützt möglicherweise kein Speicherprofil, DMD schon."
                : " unterstützt möglicherweise kein Laufzeitprofil, DMD und LDC schon."));
        result.entries = kind == ProfileKind.memory ? parseMemoryProfile(log, result.total)
            : parseTimeProfile(log, result.total);
        if (result.entries.length > maxEntries) result.entries = result.entries[0 .. maxEntries];
        if (kind == ProfileKind.time) {
            locate(result.entries, project, checkpoint);
        } else {
            foreach (ref entry; result.entries)
                if (entry.location.file !in project.files) entry.location = Location.init;
        }
        return result;
    }

    /// Find the declarations of the functions. Overloads lead to the first one.
    private void locate(ProfileEntry[] entries, Project project, scope void delegate() @safe checkpoint) {
        Location[string] places;
        const report = analyzer.analyze(project, checkpoint);
        foreach (ref item; report.identifiers) {
            if (item.isLocal || item.kind == SymbolKind.module_) continue;
            const name = item.moduleName ~ "." ~ item.qualifiedName;
            if (name !in places) places[name] = Location(item.file, item.line);
            if (item.qualifiedName == "main") places["main"] = Location(item.file, item.line);
        }
        foreach (ref entry; entries) {
            // Functions inside of others lead to the outer one
            for (auto name = plainName(entry.name); name.length;) {
                if (auto place = name in places) {
                    entry.location = *place;
                    break;
                }
                const dot = name.lastIndexOf('.');
                name = dot < 0 ? null : name[0 .. dot];
            }
        }
    }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.application.usecases.managelanguages;
    import uim.studio.infrastructure.clients.dparsesourceparser;
    import uim.studio.persistence.repositories.memory : MemoryLanguages;

    auto tools = new FakeTools;
    auto builder = new BuildProject(defaultCompilers, tools, tools, new ManageLanguages(new MemoryLanguages));
    auto measurer = new MeasureProject(builder, tools, new AnalyzeProject(new DparseSourceParser));
    auto project = Project("demo", ["dub.json": "{}",
        "source/app.d": "module app;\n\nint fib(int n) { return n; }\nvoid main() {}\n"]);
    ProgramInput input;

    const results = measurer.benchmark(project, ["dmd", "ldc2", "dmd"], BuildMode.release, input, 5);
    assert(results.length == 2 && results[1].timing.runs == 5 && results[1].isSuccess);
    assert(tools.calls == ["build dmd", "measure release", "build ldc2", "measure release"]);
    assertThrown!ValidationException(measurer.benchmark(project, null, BuildMode.release, input, 5));
    assertThrown!ValidationException(measurer.benchmark(project, ["dmd"], BuildMode.release, input, 101));
    assertThrown!UnavailableException(measurer.benchmark(project, ["gdc"], BuildMode.release, input, 5));

    assertThrown!ValidationException(measurer.profile(project, "dmd", ProfileKind.time, input));
    tools.profile = "_D3app3fibFiZi\t150\t600\t600\n_Dmain\t1\t800\t200\n_D3std1xFZv\t1\t0\t0\n";
    auto profile = measurer.profile(project, "dmd", ProfileKind.time, input);
    assert(profile.entries[0].location == Location("source/app.d", 3));
    assert(profile.entries[1].location == Location("source/app.d", 4) && !profile.entries[2].location.file.length);
    tools.profile = "8\t1\tint[] app.fib source/app.d:3\n4\t1\tint x.y /usr/x.d:1\n";
    profile = measurer.profile(project, "dmd", ProfileKind.memory, input);
    assert(profile.entries[0].location.line == 3 && !profile.entries[1].location.file.length);
    tools.exitCode = 1;
    assert(!measurer.profile(project, "dmd", ProfileKind.time, input).hasRun);
    assert(!measurer.benchmark(project, ["dmd"], BuildMode.release, input, 5)[0].isSuccess);
}
