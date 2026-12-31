module uim.studio.application.services.sessions;

import core.time : Duration, MonoTime, hours, minutes, seconds;
import std.exception : enforce;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.services.projectfiles : versionOf;
import uim.studio.ports.gateways.secrets;

/// Who is logged in. Sessions end with the server.
final class Sessions {
    enum idleTimeout = 12.hours;
    private enum maxEntries = 10_000;
    private enum freeAttempts = 5;
    private struct Session { string tenant; string user; MonoTime end; }
    private struct Failures { uint count; MonoTime next; }
    private MonoTime nextSweep;
    private Secrets secrets;
    private Session[string] sessions;    /// By the hash of the token
    private Failures[string] failures;
    private MonoTime delegate() now;

    this(Secrets secrets, MonoTime delegate() now = null) {
        this.secrets = secrets;
        this.now = now is null ? () => MonoTime.currTime : now;
    }

    /// Returns: the token for the cookie
    string open(string tenant, string user) {
        const time = now();
        if (sessions.length >= maxEntries) {
            foreach (key; sessions.keys) if (sessions[key].end <= time) sessions.remove(key);
            enforce!UnavailableException(sessions.length < maxEntries, "Es sind zu viele Benutzer angemeldet.");
        }
        const token = secrets.randomToken;
        sessions[versionOf(token)] = Session(tenant, user, time + idleTimeout);
        return token;
    }

    /// Find a session and extend it.
    bool find(string token, out string tenant, out string user) {
        if (token.length != 64) return false;
        const key = versionOf(token);
        auto session = key in sessions;
        if (session is null) return false;
        const time = now();
        if (session.end <= time) {
            sessions.remove(key);
            return false;
        }
        session.end = time + idleTimeout;
        tenant = session.tenant;
        user = session.user;
        return true;
    }

    void close(string token) { sessions.remove(versionOf(token)); }

    void closeAll(string tenant, string user) {
        foreach (key; sessions.keys) if (sessions[key].tenant == tenant && sessions[key].user == user) sessions.remove(key);
    }

    /// Slow down guessing of passwords. After some failures, the waiting time doubles each time.
    /// Params:
    ///   key = who tries to log in
    void checkAttempt(string key) {
        const time = now();
        if (auto entry = key in failures)
            enforce!UnauthorizedException(entry.next <= time, "Zu viele Fehlversuche. Bitte etwas warten.");
        // Counts at once, so that parallel attempts are limited too
        if (failures.length >= maxEntries && (key !in failures)) {
            if (nextSweep <= time) {
                nextSweep = time + 1.minutes;
                foreach (other; failures.keys)
                    if (failures[other].next + 1.hours <= time) failures.remove(other);
            }
            enforce!UnauthorizedException(failures.length < maxEntries, "Zu viele Fehlversuche. Bitte etwas warten.");
        }
        auto entry = &failures.require(key, Failures.init);
        entry.count++;
        if (entry.count >= freeAttempts) {
            const Duration wait = entry.count >= freeAttempts + 9 ? 5.minutes : (1 << (entry.count - freeAttempts)).seconds;
            entry.next = time + wait;
        } else {
            entry.next = time;
        }
    }

    void clearAttempts(string key) { failures.remove(key); }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.application.usecases.manageaccounts : FakeSecrets;

    auto time = MonoTime.currTime;
    auto sessions = new Sessions(new FakeSecrets, () => time);
    string tenant, user;
    const token = sessions.open("acme", "ada");
    time += 11.hours;
    assert(sessions.find(token, tenant, user) && tenant == "acme" && user == "ada");
    time += 11.hours;
    assert(sessions.find(token, tenant, user));
    time += 13.hours;
    assert(!sessions.find(token, tenant, user) && !sessions.find("", tenant, user));
    const other = sessions.open("acme", "ada");
    sessions.closeAll("acme", "ada");
    assert(!sessions.find(other, tenant, user));

    foreach (_; 0 .. 5) sessions.checkAttempt("a");
    assertThrown!UnauthorizedException(sessions.checkAttempt("a"));
    sessions.checkAttempt("b");
    time += 2.seconds;
    sessions.checkAttempt("a");
    sessions.clearAttempts("a");
    sessions.checkAttempt("a");

    import std.conv : to;
    auto full = new Sessions(new FakeSecrets, () => time);
    foreach (i; 0 .. Sessions.maxEntries) full.checkAttempt(i.to!string);
    assertThrown!UnauthorizedException(full.checkAttempt("overflow"));
    full.checkAttempt("0");
    time += 2.hours;
    full.checkAttempt("overflow");
}
