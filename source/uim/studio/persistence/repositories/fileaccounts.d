module uim.studio.persistence.repositories.fileaccounts;

import std.exception : enforce;
import std.file : exists, rmdirRecurse;
import std.path : buildPath;
import uim.studio.domain.entities.account;
import uim.studio.domain.entities.sharedproject;
import uim.studio.domain.types.workspace : validName;
import uim.studio.persistence.repositories.fileitems;
import uim.studio.ports.repositories.accounts;
import uim.studio.ports.repositories.items;

/// One directory per tenant.
final class FileAccounts : AccountStores {
    private string root;

    this(string directory) { root = directory; }

    ItemStore!Tenant tenants() { return new FileTenants(buildPath(root, "accounts")); }
    ItemStore!User users(string tenant) { return new FileUsers(buildPath(tenantPath(tenant), "users")); }
    ItemStore!Group groups(string tenant) { return new FileGroups(buildPath(tenantPath(tenant), "groups")); }
    ItemStore!SharedProject projects(string tenant) { return new FileProjects(buildPath(tenantPath(tenant), "projects")); }
    ItemStore!ProjectContent contents(string tenant) { return new FileContents(buildPath(tenantPath(tenant), "contents")); }

    void removePersonalData(string tenant, string user) {
        const path = personalPath(tenant, user);
        if (exists(path)) rmdirRecurse(path);
    }

    string tenantPath(string tenant) const {
        enforce(validName(tenant));
        return buildPath(root, "tenants", tenant);
    }

    string personalPath(string tenant, string user) const {
        enforce(validName(user));
        return buildPath(tenantPath(tenant), "personal", user);
    }
}
