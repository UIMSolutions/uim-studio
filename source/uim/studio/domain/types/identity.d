module uim.studio.domain.types.identity;

@safe:

/// What a user may administrate. Every role includes the previous ones.
enum Role {
    member,
    admin,      /// Users, groups and projects of the own tenant
    operator    /// All tenants and their accounts, but not the projects of other tenants
}

/// Who sends a request. Without accounts, there is one local user without a tenant.
struct Identity {
    string tenant;
    string user;
    string name;
    Role role;

    bool isLocal() const pure nothrow @nogc { return !tenant.length; }
}
