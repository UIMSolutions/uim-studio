module uim.studio.application.usecases.manageaccounts;

import std.algorithm : canFind, filter, map, remove, sort;
import std.array : array;
import std.exception : enforce;
import uim.studio.domain.entities.account;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.identity;
import uim.studio.ports.gateways.secrets;
import uim.studio.ports.repositories.accounts;

/// Manages tenants, users and groups. Admins only reach their own tenant.
final class ManageAccounts {
    enum firstTenant = "default";
    enum firstUser = "admin";
    private AccountStores stores;
    private Secrets secrets;
    /// Called after somebody has lost the right to stay logged in.
    void delegate(string tenant, string user) onRevoked;

    this(AccountStores stores, Secrets secrets) {
        this.stores = stores;
        this.secrets = secrets;
    }

    /// Create the first account if there is no tenant yet.
    /// Returns: the password if it was generated
    string initialize(string password, bool requirePassword = false) {
        if (stores.tenants.list.length) return null;
        enforce!ValidationException(!requirePassword || password.length >= 16,
            "Set STUDIO_ADMIN_PASSWORD (at least 16 bytes) for the first public start");
        const isGenerated = !password.length;
        if (isGenerated) password = secrets.randomToken[0 .. 20];
        validatePassword(password);
        // The tenant comes last, so an interrupted start is repeated
        stores.users(firstTenant).save(User(firstUser, "Administrator", secrets.hashPassword(password), Role.operator));
        stores.tenants.save(Tenant(firstTenant, "Standard"));
        return isGenerated ? password : null;
    }

    /// Throws: UnauthorizedException, which does not tell what was wrong
    Identity authenticate(string tenant, string user, string password) {
        import uim.studio.domain.types.workspace : validName;

        User found;
        Tenant home;
        const isKnown = validName(tenant) && stores.tenants.find(tenant, home) && stores.users(tenant).find(user, found);
        const isPassword = password.length <= 200 && secrets.isPassword(password, isKnown ? found.passwordHash : null);
        enforce!UnauthorizedException(isKnown && isPassword && !home.isDisabled && !found.isDisabled,
            "Mandant, Benutzer oder Passwort ist falsch.");
        return Identity(tenant, found.id, found.name, found.role);
    }

    /// Current rights of somebody who is logged in. Returns false if the account cannot be used any more.
    bool lookup(string tenant, string user, out Identity identity) {
        User found;
        Tenant home;
        if (!stores.tenants.find(tenant, home) || home.isDisabled || !stores.users(tenant).find(user, found)
            || found.isDisabled) return false;
        identity = Identity(tenant, found.id, found.name, found.role);
        return true;
    }

    void changePassword(Identity by, string current, string password) {
        auto user = userOf(by.tenant, by.user);
        enforce!ValidationException(secrets.isPassword(current, user.passwordHash), "Das bisherige Passwort ist falsch.");
        validatePassword(password);
        user.passwordHash = secrets.hashPassword(password);
        stores.users(by.tenant).save(user);
        revoke(by.tenant, by.user);
    }

    // Tenants

    Tenant[] tenants(Identity by) {
        if (by.role != Role.operator) return stores.tenants.list.filter!(item => item.id == by.tenant).array;
        auto result = stores.tenants.list;
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    /// Create a tenant with its first admin.
    void createTenant(Identity by, Tenant tenant, string user, string password) {
        checkOperator(by);
        tenant.validate();
        validatePassword(password);
        Tenant existing;
        enforce!ConflictException(!stores.tenants.find(tenant.id, existing), "Den Mandanten " ~ tenant.id ~ " gibt es schon.");
        auto admin = User(user, user, secrets.hashPassword(password), Role.admin);
        admin.validate();
        stores.users(tenant.id).save(admin);
        stores.tenants.save(tenant);
    }

    void updateTenant(Identity by, Tenant tenant) {
        checkOperator(by);
        Tenant existing;
        enforce!NotFoundException(stores.tenants.find(tenant.id, existing), "Den Mandanten gibt es nicht.");
        enforce!ConflictException(!tenant.isDisabled || tenant.id != by.tenant, "Der eigene Mandant lässt sich nicht sperren.");
        stores.tenants.save(tenant);
        if (tenant.isDisabled) foreach (user; stores.users(tenant.id).list) revoke(tenant.id, user.id);
    }

    // Users

    User[] users(Identity by, string tenant) {
        auto result = stores.users(scoped(by, tenant)).list;
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    void createUser(Identity by, string tenant, User user, string password) {
        const home = scoped(by, tenant);
        checkRole(by, user.role);
        validatePassword(password);
        User existing;
        enforce!ConflictException(!stores.users(home).find(user.id, existing), "Den Benutzer " ~ user.id ~ " gibt es schon.");
        user.passwordHash = secrets.hashPassword(password);
        stores.users(home).save(user);
    }

    /// Params:
    ///   password = new password, or empty to keep it
    void updateUser(Identity by, string tenant, User user, string password) {
        const home = scoped(by, tenant);
        const existing = userOf(home, user.id);
        checkRole(by, existing.role);
        checkRole(by, user.role);
        if (home == by.tenant && user.id == by.user)
            enforce!ConflictException(!user.isDisabled && user.role == existing.role,
                "Das eigene Konto lässt sich nicht sperren oder herabstufen.");
        if (password.length) validatePassword(password);
        user.passwordHash = password.length ? secrets.hashPassword(password) : existing.passwordHash;
        stores.users(home).save(user);
        if (password.length || user.isDisabled) revoke(home, user.id);
    }

    /// Projects of the user go to the one who removes the account, or to an admin of the tenant.
    void removeUser(Identity by, string tenant, string id) {
        const home = scoped(by, tenant);
        checkRole(by, userOf(home, id).role);
        enforce!ConflictException(home != by.tenant || id != by.user, "Das eigene Konto lässt sich nicht löschen.");
        string heir = by.user;
        if (home != by.tenant) {
            const admins = stores.users(home).list.filter!(item => item.id != id && item.role != Role.member).array;
            enforce!ConflictException(admins.length, "Der Mandant braucht noch einen anderen Admin.");
            heir = admins[0].id;
        }
        foreach (project; stores.projects(home).list) {
            const count = project.members.length;
            project.members = project.members.filter!(item => item.isGroup || item.id != id).array;
            if (project.owner != id && project.members.length == count) continue;
            if (project.owner == id) {
                project.owner = heir;
                project.members = project.members.filter!(item => item.isGroup || item.id != heir).array;
            }
            stores.projects(home).save(project);
        }
        foreach (group; stores.groups(home).list) {
            if (!group.members.canFind(id)) continue;
            group.members = group.members.filter!(item => item != id).array;
            stores.groups(home).save(group);
        }
        // Last, because a new user with the same name must not get any of this
        stores.users(home).remove(id);
        revoke(home, id);
        stores.removePersonalData(home, id);
    }

    // Groups

    Group[] groups(Identity by, string tenant) {
        // Everybody may choose groups of the own tenant for a project
        auto result = stores.groups(!tenant.length || tenant == by.tenant ? by.tenant : scoped(by, tenant)).list;
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    void saveGroup(Identity by, string tenant, Group group, bool isNew) {
        const home = scoped(by, tenant);
        Group existing;
        const isThere = stores.groups(home).find(group.id, existing);
        enforce!ConflictException(!isNew || !isThere, "Die Gruppe " ~ group.id ~ " gibt es schon.");
        enforce!NotFoundException(isNew || isThere, "Die Gruppe gibt es nicht.");
        foreach (id; group.members) userOf(home, id);
        stores.groups(home).save(group);
    }

    void removeGroup(Identity by, string tenant, string id) {
        const home = scoped(by, tenant);
        foreach (project; stores.projects(home).list) {
            if (!project.members.canFind!(item => item.isGroup && item.id == id)) continue;
            project.members = project.members.filter!(item => !item.isGroup || item.id != id).array;
            stores.projects(home).save(project);
        }
        enforce!NotFoundException(stores.groups(home).remove(id), "Die Gruppe gibt es nicht.");
    }

    /// Active users of the own tenant, without confidential fields.
    User[] colleagues(Identity by) {
        auto result = stores.users(by.tenant).list.filter!(item => !item.isDisabled)
            .map!(item => User(item.id, item.name)).array;
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    private User userOf(string tenant, string id) {
        User result;
        enforce!NotFoundException(stores.users(tenant).find(id, result), "Den Benutzer " ~ id ~ " gibt es nicht.");
        return result;
    }

    /// The tenant that a request is about.
    private string scoped(Identity by, string tenant) {
        enforce!ForbiddenException(by.role >= Role.admin, "Dafür sind Adminrechte nötig.");
        if (!tenant.length || tenant == by.tenant) return by.tenant;
        checkOperator(by);
        Tenant existing;
        enforce!NotFoundException(stores.tenants.find(tenant, existing), "Den Mandanten gibt es nicht.");
        return tenant;
    }

    private static void checkOperator(Identity by) {
        enforce!ForbiddenException(by.role == Role.operator, "Mandanten verwaltet nur der Betreiber.");
    }

    private static void checkRole(Identity by, Role role) {
        enforce!ForbiddenException(role <= by.role, "Betreiber werden nur von Betreibern verwaltet.");
    }

    private void revoke(string tenant, string user) { if (onRevoked) onRevoked(tenant, user); }
}

version (unittest) {
    import uim.studio.domain.entities.sharedproject;
    import uim.studio.persistence.repositories.memory : MemoryItems;
    import uim.studio.ports.repositories.items;

    package(uim.studio.application) final class MemoryAccounts : AccountStores {
        ItemStore!Tenant tenantItems;
        ItemStore!User[string] userItems;
        ItemStore!Group[string] groupItems;
        ItemStore!SharedProject[string] projectItems;
        ItemStore!ProjectContent[string] contentItems;
        this() { tenantItems = new MemoryItems!Tenant; }
        ItemStore!Tenant tenants() { return tenantItems; }
        ItemStore!User users(string t) { return userItems.require(t, new MemoryItems!User); }
        ItemStore!Group groups(string t) { return groupItems.require(t, new MemoryItems!Group); }
        ItemStore!SharedProject projects(string t) { return projectItems.require(t, new MemoryItems!SharedProject); }
        ItemStore!ProjectContent contents(string t) { return contentItems.require(t, new MemoryItems!ProjectContent); }
        void removePersonalData(string, string) {}
    }

    package(uim.studio.application) final class FakeSecrets : Secrets {
        private uint count;
        string hashPassword(string password) { return "#" ~ password; }
        bool isPassword(string password, string hash) { return hash == "#" ~ password; }
        string randomToken() { import std.format : format; return format("%064x", ++count); }
        string seal(string text, string context) { return context ~ "|" ~ text; }
        string open(string sealed, string context) { return sealed[context.length + 1 .. $]; }
    }
}

unittest {
    import std.exception : assertThrown;

    auto stores = new MemoryAccounts;
    auto accounts = new ManageAccounts(stores, new FakeSecrets);
    string[] revoked;
    accounts.onRevoked = (tenant, user) { revoked ~= tenant ~ "/" ~ user; };
    assertThrown!ValidationException(accounts.initialize(null, true));
    assertThrown!ValidationException(accounts.initialize("short-password", true));
    assert(accounts.initialize(null).length == 20 && accounts.initialize(null) is null);
    const operator = Identity("default", "admin", "", Role.operator);
    enum password = "0123456789";
    accounts.createTenant(operator, Tenant("acme", "Acme"), "ada", password);
    const ada = accounts.authenticate("acme", "ada", password);
    assert(ada.role == Role.admin);
    assertThrown!UnauthorizedException(accounts.authenticate("default", "ada", password));
    assertThrown!UnauthorizedException(accounts.authenticate("../acme", "ada", password));

    // Admins stay in their tenant and cannot create operators
    accounts.createUser(ada, null, User("bob", "Bob"), password);
    const bob = accounts.authenticate("acme", "bob", password);
    assertThrown!ForbiddenException(accounts.users(ada, "default"));
    assertThrown!ForbiddenException(accounts.createTenant(ada, Tenant("x", "X"), "x", password));
    assertThrown!ForbiddenException(accounts.createUser(ada, null, User("eve", "Eve", "", Role.operator), password));
    assertThrown!ForbiddenException(accounts.users(bob, null));
    assertThrown!ForbiddenException(accounts.groups(bob, "default"));
    assertThrown!ConflictException(accounts.updateUser(ada, null, User("ada", "Ada", "", Role.member), null));
    assertThrown!ValidationException(accounts.createUser(ada, null, User("eve", "Eve"), "short"));
    assert(accounts.users(operator, "acme").length == 2);

    accounts.saveGroup(ada, null, Group("team", "Team", ["bob"]), true);
    assertThrown!NotFoundException(accounts.saveGroup(ada, null, Group("team", "Team", ["nobody"]), false));
    stores.projects("acme").save(SharedProject("p1", "p", "bob", [ProjectMember(false, "ada", ProjectRight.read),
        ProjectMember(true, "team", ProjectRight.read)]));
    accounts.removeUser(ada, null, "bob");
    SharedProject project;
    assert(stores.projects("acme").find("p1", project) && project.owner == "ada" && project.members.length == 1);
    assert(accounts.groups(ada, null)[0].members.length == 0 && revoked == ["acme/bob"]);
    accounts.removeGroup(ada, null, "team");
    assert(stores.projects("acme").find("p1", project) && !project.members.length);

    accounts.updateTenant(operator, Tenant("acme", "Acme", true));
    Identity found;
    assert(!accounts.lookup("acme", "ada", found) && accounts.lookup("default", "admin", found));
    assertThrown!UnauthorizedException(accounts.authenticate("acme", "ada", password));
}
