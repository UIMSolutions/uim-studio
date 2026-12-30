module uim.studio.ports.gateways.secrets;

/// Driven port: passwords, random values and encryption.
interface Secrets {
    string hashPassword(string password);
    /// Takes about the same time for wrong and for missing hashes.
    bool isPassword(string password, string hash);
    /// 256 random bits as hexadecimal digits.
    string randomToken();
    /// Encrypt a text.
    /// Params:
    ///   context = has to be the same for `open`, so that texts cannot be exchanged
    string seal(string text, string context);
    /// Throws: UnavailableException if the text cannot be decrypted
    string open(string sealed, string context);
}
