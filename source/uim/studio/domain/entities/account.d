module uim.studio.domain.entities.account;

import std.algorithm : all, canFind;
import std.ascii : isControl;
import std.exception : enforce;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.identity;
import uim.studio.domain.types.workspace : validName;

@safe:

/// An organization. Its users, projects and catalogs are invisible to others.
struct Tenant {
    string id;
    string name;
    bool isDisabled;

    void validate() const { check(id, name); }
}

struct User {
    string id;             /// Name for the login, unique in the tenant
    string name;
    string passwordHash;
    Role role;
    bool isDisabled;

    void validate() const {
        check(id, name);
        enforce!ValidationException(passwordHash.length, "Das Passwort fehlt.");
    }
}

struct Group {
    string id;
    string name;
    string[] members;      /// Ids of users

    void validate() const {
        check(id, name);
        enforce!ValidationException(members.all!(id => validName(id)), "Ein Mitglied ist ungültig.");
    }
}

/// Access data for another service. The secret is encrypted.
struct Credential {
    string id;             /// Name of the service
    string login;          /// Name of the user there
    string secret;

    void validate() const {
        enforce!ValidationException(validName(id) && secret.length, "Die Anmeldedaten sind unvollständig.");
    }
}

/// Rules for new passwords.
void validatePassword(string password) {
    enforce!ValidationException(password.length >= 10 && password.length <= 200,
        "Das Passwort braucht 10 bis 200 Zeichen.");
}

package void check(string id, string name) {
    enforce!ValidationException(validName(id),
        "Die Kennung braucht 1 bis 32 Kleinbuchstaben, Ziffern oder Bindestriche und beginnt mit einem Buchstaben.");
    enforce!ValidationException(name.length && name.length <= 60 && name.all!(c => !isControl(c)),
        "Der Name braucht 1 bis 60 Zeichen.");
}
