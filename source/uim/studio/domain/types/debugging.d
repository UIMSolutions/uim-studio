module uim.studio.domain.types.debugging;

import uim.studio.domain.entities.report : Location;

@safe:

enum DebugCommand { next, step, finish, continue_, pause, stop }

enum DebugStatus { paused, running, finished }

struct StackFrame {
    string name;
    Location location;     /// Without a file for code outside of the project
}

struct Variable {
    string name;
    string value;
}

/// What a debugged program looks like at the moment.
struct DebugState {
    string session;
    DebugStatus status;
    string reason;
    StackFrame[] frames;   /// Innermost first
    Variable[] variables;  /// Of the innermost frame
    string output;
}
