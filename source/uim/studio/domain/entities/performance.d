module uim.studio.domain.entities.performance;

import uim.studio.domain.entities.report : Location;
import uim.studio.domain.types.toolchain;

@safe:

/// Durations of several runs of a program, in microseconds.
struct Timing {
    size_t runs;
    double fastest = 0;
    double median = 0;
    double mean = 0;
    double deviation = 0;   /// Standard deviation of the sample

    static Timing of(const long[] samples) pure {
        import std.algorithm : map, sort, sum;
        import std.math : sqrt;

        Timing result;
        result.runs = samples.length;
        if (!samples.length) return result;
        auto sorted = samples.dup;
        sorted.sort();
        const middle = sorted.length / 2;
        result.fastest = sorted[0];
        result.median = sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0;
        result.mean = sorted.sum / cast(double) sorted.length;
        if (sorted.length > 1)
            result.deviation = sqrt(sorted.map!(item => (item - result.mean) ^^ 2).sum / (sorted.length - 1));
        return result;
    }
}

/// What the toolchain measured. Fewer samples than requested mean a failed or stopped program.
struct Measurement {
    long[] samples;      /// In microseconds
    int exitCode;        /// Of the last run
    bool isTimeout;
}

/// Speed of a project with one compiler.
struct Benchmark {
    Compiler compiler;
    CommandResult build;
    Measurement measurement;
    Timing timing;

    bool isSuccess() const pure nothrow @nogc {
        return build.isSuccess && !measurement.isTimeout && measurement.exitCode == 0;
    }
}

enum ProfileKind { time, memory }

/// Cost of one function, or of one place that allocates memory.
struct ProfileEntry {
    string name;
    Location location;       /// Without a file for code outside of the project
    ulong count;             /// Calls or allocations
    ulong amount;            /// Clock ticks of the function itself, or bytes
    double share = 0;        /// Part of the whole, from 0 to 1
    double totalShare = 0;   /// Including called functions, only for time
    string type;             /// Allocated type, only for memory
}

struct Profile {
    ProfileKind kind;
    CommandResult build;
    CommandResult program;
    bool hasRun;
    ProfileEntry[] entries;  /// Most expensive first
    ulong total;             /// Clock ticks or bytes of all entries
}

unittest {
    const timing = Timing.of([4, 2, 6, 8]);
    assert(timing.runs == 4 && timing.fastest == 2 && timing.median == 5 && timing.mean == 5);
    assert(timing.deviation > 2.58 && timing.deviation < 2.59);
    assert(Timing.of([3, 1, 2]).median == 2 && Timing.of([7]).deviation == 0 && Timing.of(null).runs == 0);
}
