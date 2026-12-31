module uim.studio.ports.repositories.folders;

import uim.studio.domain.types.folder;

/// Driven port: projects that the user keeps in directories of this computer.
interface FolderStore {
    /// Throws: ValidationException if the directory has no project
    Folder read(string directory);
    /// Change files. Either all changes are tried or none.
    /// Params:
    ///   isForced = also replace files that somebody else has changed
    /// Returns: the new versions of the files that still exist
    /// Throws: ConflictException if somebody else has changed one of the files
    string[string] write(string directory, FileChange[] changes, bool isForced);
    /// Create a directory inside of the project, together with missing parents.
    /// Throws: ValidationException if there is already something with this name
    void createDirectory(string directory, string path);
}
