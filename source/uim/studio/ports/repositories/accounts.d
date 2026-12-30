module uim.studio.ports.repositories.accounts;

import uim.studio.domain.entities.account;
import uim.studio.domain.entities.sharedproject;
import uim.studio.ports.repositories.items;

/// Driven port: the data of all tenants. Every tenant has its own stores, so a missing check
/// for the tenant cannot reveal data of another one.
interface AccountStores {
    ItemStore!Tenant tenants();
    ItemStore!User users(string tenant);
    ItemStore!Group groups(string tenant);
    ItemStore!SharedProject projects(string tenant);
    ItemStore!ProjectContent contents(string tenant);
    /// Delete snapshots, access data and build results of a user.
    void removePersonalData(string tenant, string user);
}
