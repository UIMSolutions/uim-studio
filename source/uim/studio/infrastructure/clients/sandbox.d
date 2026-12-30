module uim.studio.infrastructure.clients.sandbox;

import core.time : seconds;
import std.algorithm : canFind;
import std.array : join, split;
import std.file : SpanMode, dirEntries, exists, isDir, mkdirRecurse, symlink;
import std.path : absolutePath, buildNormalizedPath, buildPath, expandTilde, isAbsolute;
import std.process : environment;
import std.string : startsWith;
import vibe.core.core : runTask;
import vibe.core.path : NativePath;
import vibe.core.process;
import vibe.core.stream : IOMode;
import uim.studio.infrastructure.clients.text;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.access;
import uim.studio.domain.types.toolchain : CommandResult;
import uim.studio.infrastructure.configuration.settings;

/// Directories of one project. Commands can only change these.
struct JobDirectory {
    string source;   /// Files of the project and the build result
    string home;     /// Caches that are kept between builds
}

/// Available ways to isolate commands. Flatpak apps cannot use Bubblewrap themselves,
/// but its portal starts commands in a new sandbox without the permissions of the app.
private enum Isolation { none, bubblewrap, flatpak }

/// Starts external commands without access to the network, the files of the user and other processes.
final class Sandbox {
    enum maxOutput = 256 * 1024;
    private enum sandboxedSource = "/work";
    private enum sandboxedHome = "/home/studio";
    private Isolation isolation;
    private Access access;
    private string[] mounts;
    private string[] searchPath;

    /// Params:
    ///   mounts = further directories with compilers
    ///   access = resources for programs that ask for them
    this(SandboxKind kind, string[] mounts, Access access = Access.init) {
        isolation = kind == SandboxKind.off ? Isolation.none
            : exists("/.flatpak-info") ? Isolation.flatpak : Isolation.bubblewrap;
        this.mounts = isolation == Isolation.flatpak ? mounts ~ "/app" : mounts;
        this.access = access;
        auto directories = environment.get("PATH", "/usr/bin").split(":") ~ "/usr/bin";
        // Compilers that are installed as extensions of the Flatpak SDK
        if (isolation == Isolation.flatpak && exists("/usr/lib/sdk"))
            foreach (entry; dirEntries("/usr/lib/sdk", SpanMode.shallow)) directories ~= entry.name ~ "/bin";
        foreach (directory; directories)
            if (directory.isAbsolute && (isolation == Isolation.none || isMounted(directory))
                && !searchPath.canFind(directory)) searchPath ~= directory;
    }

    private bool isMounted(string path) const {
        foreach (mount; "/usr" ~ mounts) if (path == mount || path.startsWith(mount ~ "/")) return true;
        return false;
    }

    /// Path of a program that commands can use, or null.
    string find(string executable) const {
        if (executable.isAbsolute)
            return (isolation == Isolation.none || isMounted(executable)) && exists(executable) ? executable : null;
        foreach (directory; searchPath) {
            const path = buildPath(directory, executable);
            if (exists(path) && !isDir(path)) return path;
        }
        return null;
    }

    /// Why commands cannot be started, or null.
    string problem() const {
        if (isolation == Isolation.none) return null;
        const starter = isolation == Isolation.flatpak ? "/usr/bin/flatpak-spawn" : "/usr/bin/bwrap";
        foreach (tool; [starter, "/usr/bin/prlimit"])
            if (!exists(tool)) return tool ~ " fehlt. Ohne Isolierung startet das Studio keine Programme.";
        return null;
    }

    Protection protection() const {
        static immutable names = [Isolation.none: "keine", Isolation.bubblewrap: "Bubblewrap",
            Isolation.flatpak: "Flatpak-Portal"];
        return Protection(names[isolation], isolation != Isolation.none,
            Access(access.network, access.readable.dup, access.writable.dup));
    }

    /// Path of the project as commands see it.
    string sourcePath(JobDirectory job) const {
        return isolation == Isolation.bubblewrap ? sandboxedSource : job.source.absolutePath.buildNormalizedPath;
    }

    /// Start a command. The caller has to close the pipes and wait for the end.
    /// Params:
    ///   usesAccess = whether the command gets the configured resources
    ProcessPipes start(JobDirectory job, const string[] command, bool usesAccess = false) {
        if (const text = problem) throw new UnavailableException(text);
        const source = job.source.absolutePath.buildNormalizedPath;
        return pipeProcess(wrap(source, job.home.absolutePath.buildNormalizedPath, command,
            usesAccess ? access : Access.init),
            Redirect.stdin | Redirect.stdout | Redirect.stderrToStdout, null, Config.none, NativePath(source));
    }

    private string[] wrap(string source, string home, const string[] command, const Access access) const {
        final switch (isolation) {
            case Isolation.none: return command.dup;
            case Isolation.bubblewrap: return wrapWithBubblewrap(source, home, command, access);
            case Isolation.flatpak: return wrapWithPortal(source, home, command, access);
        }
    }

    private static immutable limits = ["/usr/bin/prlimit", "--core=0", "--fsize=536870912", "--as=8589934592", "--"];

    private string[] wrapWithPortal(string source, string home, const string[] command, const Access access) const {
        // The portal cannot show a directory at another path, so dub finds the packages through a link
        const packages = expandTilde("~/.dub/packages");
        const link = buildPath(home, ".dub/packages");
        if (exists(packages) && !exists(link)) {
            mkdirRecurse(buildPath(home, ".dub"));
            symlink(packages, link);
        }
        // The command ends together with this process because of --watch-bus
        string[] result = ["/usr/bin/flatpak-spawn", "--sandbox", "--watch-bus", "--clear-env",
            "--env=PATH=" ~ searchPath.join(":"), "--env=HOME=" ~ home, "--env=LANG=C.UTF-8",
            "--directory=" ~ source, "--sandbox-expose-path=" ~ source, "--sandbox-expose-path=" ~ home,
            "--sandbox-expose-path-ro-try=" ~ packages];
        if (!access.network) result ~= "--no-network";
        foreach (path; access.readable) result ~= "--sandbox-expose-path-ro-try=" ~ path;
        foreach (path; access.writable) result ~= "--sandbox-expose-path-try=" ~ path;
        return result ~ limits ~ command;
    }

    private string[] wrapWithBubblewrap(string source, string home, const string[] command, const Access access) const {
        string[] result = limits ~ ["/usr/bin/bwrap", "--unshare-all", "--die-with-parent", "--new-session",
            "--clearenv", "--setenv", "PATH", searchPath.join(":"), "--setenv", "HOME", sandboxedHome,
            "--setenv", "LANG", "C.UTF-8", "--ro-bind", "/usr", "/usr"];
        foreach (link; ["bin", "sbin", "lib", "lib32", "lib64"])
            if (exists("/" ~ link)) result ~= ["--symlink", "usr/" ~ link, "/" ~ link];
        // Only what compilers and the dynamic linker read
        foreach (file; ["/etc/ld.so.cache", "/etc/ld.so.conf", "/etc/ld.so.conf.d", "/etc/alternatives",
            "/etc/dmd.conf", "/etc/ldc2.conf"]) result ~= ["--ro-bind-try", file, file];
        foreach (mount; mounts) result ~= ["--ro-bind", mount, mount];
        if (access.network) {
            result ~= "--share-net";
            foreach (path; ["/etc/resolv.conf", "/etc/hosts", "/etc/nsswitch.conf", "/etc/ssl", "/etc/pki",
                "/etc/ca-certificates"]) result ~= ["--ro-bind-try", path, path];
        }
        const packages = expandTilde("~/.dub/packages");
        result ~= ["--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
            "--bind", home, sandboxedHome,
            "--ro-bind-try", packages, sandboxedHome ~ "/.dub/packages",
            "--bind", source, sandboxedSource, "--chdir", sandboxedSource];
        foreach (path; access.readable) result ~= ["--ro-bind-try", path, path];
        foreach (path; access.writable) result ~= ["--bind-try", path, path];
        return result ~ "--" ~ command;
    }

    /// Run a command until it ends, takes too long or prints too much.
    CommandResult run(JobDirectory job, const string[] command, string input, uint timeout,
        bool usesAccess = false) {
        auto pipes = start(job, command, usesAccess);
        CommandResult result;
        ubyte[] output;
        auto reader = runTask(() nothrow {
            try {
                ubyte[4096] buffer;
                while (!pipes.stdout.empty) {
                    const count = pipes.stdout.read(buffer[], IOMode.once);
                    if (output.length + count > maxOutput) {
                        result.isTruncated = true;
                        pipes.process.forceKill();
                        break;
                    }
                    output ~= buffer[0 .. count];
                }
            } catch (Exception) {
                // The process has closed its output
            }
        });
        try {
            if (input.length) pipes.stdin.write(input);
        } catch (Exception) {
            // The process does not read its input
        }
        pipes.stdin.close();
        const code = pipes.process.wait(timeout.seconds);
        if (code.isNull) {
            result.isTimeout = true;
            pipes.process.forceKill();
            result.exitCode = pipes.process.wait();
        } else {
            result.exitCode = code.get;
        }
        reader.joinUninterruptible();
        pipes.stdout.close();
        result.output = toText(output);
        return result;
    }
}
