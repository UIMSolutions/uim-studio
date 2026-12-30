module uim.studio.ports.gateways.repositoryhost;

import uim.studio.domain.types.repository;

/// Driven port: a service with Git repositories. An empty token only reaches public ones.
interface RepositoryHost {
    /// Name of the user that a token belongs to.
    /// Throws: ValidationException if the token is not valid
    string loginOf(string token);
    /// Repositories of the user, recently changed ones first.
    Repository[] list(string token);
    string[] branches(string token, RepositoryReference repository);
    /// Params:
    ///   known = commit that the caller already has. If it is still the latest, there are no files in the result.
    RepositoryContent read(string token, RepositoryReference repository, string known);
    /// Create one commit on top of the current state of the branch.
    /// Throws: ConflictException if somebody else has changed one of the files
    CommitResult commit(string token, CommitRequest request);
}
