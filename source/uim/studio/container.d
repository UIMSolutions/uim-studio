module uim.studio.container;

import std.path : buildPath;
import uim.studio.application.usecases.analyzeproject;
import uim.studio.application.usecases.buildproject;
import uim.studio.application.usecases.managefolders;
import uim.studio.application.usecases.managelanguages;
import uim.studio.application.usecases.managesnapshots;
import uim.studio.application.usecases.managesnippets;
import uim.studio.application.usecases.managetemplates;
import uim.studio.application.usecases.measureproject;
import uim.studio.infrastructure.clients.dparsesourceparser;
import uim.studio.infrastructure.clients.gdbdebugger;
import uim.studio.infrastructure.clients.processtoolchain;
import uim.studio.infrastructure.clients.sandbox;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.persistence.repositories.diskfolders;
import uim.studio.persistence.repositories.fileitems;
import uim.studio.persistence.repositories.filesnapshots;
import uim.studio.persistence.repositories.memory;
import uim.studio.ports.repositories.items;
import uim.studio.ports.repositories.snapshots;

/// Connects the use cases with their adapters.
final class Container {
    Settings settings;
    Workspaces workspaces;
    ManageFolders folders;
    ManageLanguages languages;
    ManageSnippets snippets;
    ManageTemplates templates;
    BuildProject builder;
    AnalyzeProject analyzer;
    MeasureProject measurer;
    Sandbox sandbox;

    this(Settings settings) {
        this.settings = settings;
        const isMemory = settings.storage == StorageKind.memory;
        workspaces = new Workspaces(isMemory ? cast(SnapshotStore) new MemorySnapshots
            : new FileSnapshots(buildPath(settings.storagePath, "snapshots")));
        folders = new ManageFolders(new DiskFolders, settings.folders);
        languages = new ManageLanguages(isMemory ? cast(LanguageStore) new MemoryLanguages
            : new FileLanguages(buildPath(settings.storagePath, "languages")));
        snippets = new ManageSnippets(isMemory ? cast(SnippetStore) new MemorySnippets
            : new FileSnippets(buildPath(settings.storagePath, "snippets")), languages);
        templates = new ManageTemplates(isMemory ? cast(TemplateStore) new MemoryTemplates
            : new FileTemplates(buildPath(settings.storagePath, "templates")));
        sandbox = new Sandbox(settings.sandbox, settings.mountedDirectories, settings.access);
        // Compilers need real files, also if nothing else is stored
        auto toolchain = new ProcessToolchain(sandbox, buildPath(settings.storagePath, "builds"),
            settings.buildTimeout, settings.runTimeout);
        builder = new BuildProject(settings.compilers, toolchain, new GdbDebugger(sandbox, toolchain), languages);
        analyzer = new AnalyzeProject(new DparseSourceParser);
        measurer = new MeasureProject(builder, toolchain, analyzer);
    }
}
