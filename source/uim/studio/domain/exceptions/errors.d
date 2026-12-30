module uim.studio.domain.exceptions.errors;

@safe:

/// Base of all expected failures. Messages are shown to the user.
class StudioException : Exception {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}

/// Data given by a caller violates a rule.
class ValidationException : StudioException {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}

/// A requested object does not exist.
class NotFoundException : StudioException {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}

/// Nobody is logged in, or the login has failed.
class UnauthorizedException : StudioException {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}

/// The user is known but not allowed to do this.
class ForbiddenException : StudioException {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}

/// The request contradicts the current state.
class ConflictException : StudioException {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}

/// A tool is missing or busy.
class UnavailableException : StudioException {
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(message, file, line);
    }
}
