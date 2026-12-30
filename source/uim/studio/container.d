module uim.studio.container;

import std.path : buildPath;
import uim.studio.application.services.sessions;
import uim.studio.application.usecases.analyzeproject;
import uim.studio.application.usecases.buildproject;
import uim.studio.application.usecases.manageaccounts;
import uim.studio.application.usecases.managefolders;
import uim.studio.application.usecases.managelanguages;
import uim.studio.application.usecases.manageprojects;
import uim.studio.application.usecases.managerepositories;
import uim.studio.application.usecases.managesnapshots;
import uim.studio.application.usecases.managesnippets;
import uim.studio.application.usecases.managetemplates;
import uim.studio.application.usecases.measureproject;
import uim.studio.domain.entities.account : Credential;
import uim.studio.domain.types.identity;
import uim.studio.infrastructure.clients.dparsesourceparser;
import uim.studio.infrastructure.clients.gdbdebugger;
import uim.studio.infrastructure.clients.githubhost;
import uim.studio.infrastructure.clients.opensslsecrets;
import uim.studio.infrastructure.clients.processtoolchain;
import uim.studio.infrastructure.clients.sandbox;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.persistence.repositories.diskfolders;
import uim.studio.persistence.repositories.fileaccounts;
import uim.studio.persistence.repositories.fileitems;
import uim.studio.persistence.repositories.filesnapshots;
import uim.studio.persistence.repositories.memory;
import uim.studio.ports.gateways.repositoryhost;
import uim.studio.ports.gateways.secrets;
import uim.studio.ports.repositories.items;
import uim.studio.ports.repositories.snapshots;

/// What all users have in common.
final class Platform {
    Settings settings;
    Sandbox sandbox;
    Secrets secrets;
    RepositoryHost repositoryHost;
    Slots slots;
    ManageAccounts accounts;     /// Null without accounts, and so are the following ones
    ManageProjects projects;
    Sessions sessions;
    private FileAccounts stores;

    this(Settings settings) {
        this.settings = settings;
        sandbox = new Sandbox(settings.sandbox, settings.mountedDirectories, settings.access);
        secrets = new OpensslSecrets(buildPath(settings.storagePath, "secret.key"));
        repositoryHost = new GithubHost(settings.githubApi, settings.githubCertificates);
        if (!settings.accounts) return;
        slots = new Slots(settings.parallel);
        stores = new FileAccounts(settings.storagePath);
        accounts = new ManageAccounts(stores, secrets);
        projects = new ManageProjects(stores, secrets);
        sessions = new Sessions(secrets);
        accounts.onRevoked = &sessions.closeAll;
    }

    /// The use cases for one user, or for the local one.
    Container containerOf(Identity identity) {
        if (identity.isLocal) return new Container(this, identity, settings.storagePath, settings.storagePath);
        return new Container(this, identity, stores.tenantPath(identity.tenant),
            stores.personalPath(identity.tenant, identity.user));
    }
}

/// Connects the use cases of one user with their adapters.
final class Container {
    Settings settings;
    Identity identity;
    Workspaces workspaces;
    ManageFolders folders;
    ManageRepositories repositories;
    ManageAccounts accounts;     /// Null without accounts
    ManageProjects projects;     /// ditto
    ManageLanguages languages;
    ManageSnippets snippets;
    ManageTemplates templates;
    BuildProject builder;
    AnalyzeProject analyzer;
    MeasureProject measurer;
    Sandbox sandbox;

    /// Params:
    ///   shared_ = directory for catalogs of the tenant
    ///   personal = directory for data that only this user sees
    private this(Platform platform, Identity identity, string shared_, string personal) {
        settings = platform.settings;
        this.identity = identity;
        accounts = platform.accounts;
        projects = platform.projects;
        sandbox = platform.sandbox;
        const isMemory = settings.storage == StorageKind.memory;
        workspaces = new Workspaces(isMemory ? cast(SnapshotStore) new MemorySnapshots
            : new FileSnapshots(buildPath(personal, "snapshots")));
        folders = new ManageFolders(new DiskFolders, settings.folders);
        repositories = new ManageRepositories(platform.repositoryHost,
            isMemory ? cast(ItemStore!Credential) new MemoryItems!Credential : new FileCredentials(buildPath(personal, "credentials")),
            platform.secrets, identity.tenant ~ "/" ~ identity.user, settings.isProtected);
        languages = new ManageLanguages(isMemory ? cast(LanguageStore) new MemoryLanguages
            : new FileLanguages(buildPath(shared_, "languages")));
        snippets = new ManageSnippets(isMemory ? cast(SnippetStore) new MemorySnippets
            : new FileSnippets(buildPath(shared_, "snippets")), languages);
        templates = new ManageTemplates(isMemory ? cast(TemplateStore) new MemoryTemplates
            : new FileTemplates(buildPath(shared_, "templates")));
        // Compilers need real files, also if nothing else is stored
        auto toolchain = new ProcessToolchain(sandbox, buildPath(personal, "builds"),
            settings.buildTimeout, settings.runTimeout);
        builder = new BuildProject(settings.compilers, toolchain, new GdbDebugger(sandbox, toolchain), languages,
            platform.slots);
        analyzer = new AnalyzeProject(new DparseSourceParser);
        measurer = new MeasureProject(builder, toolchain, analyzer);
    }
}
