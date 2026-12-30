module uim.studio.ports.gateways.sourceparser;

import uim.studio.domain.types.source;

@safe:

/// Driven port: understands D source code.
interface ISourceParser {
    /// Never fails for invalid code, syntax errors are part of the result.
    SourceUnit parse(SourceFile file);
}
