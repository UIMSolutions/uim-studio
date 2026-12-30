module uim.studio.infrastructure.clients.opensslsecrets;

import std.array : split;
import std.base64 : Base64, Base64Exception;
import std.exception : enforce;
import std.string : representation;
import uim.studio.domain.exceptions.errors;
import uim.studio.ports.gateways.secrets;

// libcrypto is already part of the program because of TLS
private extern (C) nothrow @nogc {
    struct EVP_CIPHER_CTX;
    struct EVP_CIPHER;
    int RAND_bytes(ubyte* buffer, int length);
    int CRYPTO_memcmp(const void* a, const void* b, size_t length);
    int EVP_PBE_scrypt(const char* password, size_t passwordLength, const ubyte* salt, size_t saltLength,
        ulong n, ulong r, ulong p, ulong maxMemory, ubyte* key, size_t keyLength);
    EVP_CIPHER_CTX* EVP_CIPHER_CTX_new();
    void EVP_CIPHER_CTX_free(EVP_CIPHER_CTX* context);
    int EVP_CIPHER_CTX_ctrl(EVP_CIPHER_CTX* context, int type, int argument, void* pointer);
    const(EVP_CIPHER)* EVP_aes_256_gcm();
    int EVP_CipherInit_ex(EVP_CIPHER_CTX* context, const EVP_CIPHER* cipher, void* engine, const ubyte* key,
        const ubyte* nonce, int isEncryption);
    int EVP_CipherUpdate(EVP_CIPHER_CTX* context, ubyte* output, int* length, const ubyte* input, int inputLength);
    int EVP_CipherFinal_ex(EVP_CIPHER_CTX* context, ubyte* output, int* length);
}

/// Hashes passwords with scrypt and encrypts with AES-256-GCM.
final class OpensslSecrets : Secrets {
    private enum cost = 1 << 15;
    private enum blockSize = 8;
    private enum nonceLength = 12;
    private enum tagLength = 16;
    private string keyFile;
    private ubyte[] key;

    /// Params:
    ///   keyFile = file with the key for `seal`. It is created when it is needed for the first time.
    this(string keyFile) { this.keyFile = keyFile; }

    string hashPassword(string password) {
        const salt = random(16);
        return "scrypt$" ~ Base64.encode(salt).idup ~ "$" ~ Base64.encode(derive(password, salt)).idup;
    }

    bool isPassword(string password, string hash) {
        const parts = hash.split("$");
        const isValid = parts.length == 3 && parts[0] == "scrypt";
        ubyte[] salt = new ubyte[16], expected = new ubyte[32];
        try if (isValid) {
            salt = Base64.decode(parts[1]);
            expected = Base64.decode(parts[2]);
        } catch (Base64Exception) return false;
        const actual = derive(password, salt);
        return expected.length == actual.length
            && CRYPTO_memcmp(expected.ptr, actual.ptr, actual.length) == 0 && isValid;
    }

    string randomToken() {
        import std.digest : LetterCase, toHexString;
        return random(32).toHexString!(LetterCase.lower).idup;
    }

    string seal(string text, string context) {
        const nonce = random(nonceLength);
        return Base64.encode(nonce ~ crypt(true, text.representation, nonce, context)).idup;
    }

    string open(string sealed, string context) {
        try {
            const data = Base64.decode(sealed);
            enforce(data.length >= nonceLength + tagLength);
            return cast(string) crypt(false, data[nonceLength .. $], data[0 .. nonceLength], context).idup;
        } catch (Exception) {
            throw new UnavailableException("Die gespeicherten Anmeldedaten sind nicht lesbar. Bitte neu eintragen.");
        }
    }

    private static ubyte[] random(size_t length) {
        auto result = new ubyte[length];
        enforce(RAND_bytes(result.ptr, cast(int) length) == 1, "No random numbers");
        return result;
    }

    private static ubyte[] derive(string password, const ubyte[] salt) {
        auto result = new ubyte[32];
        enforce(EVP_PBE_scrypt(password.ptr, password.length, salt.ptr, salt.length, cost, blockSize, 1,
            64 * 1024 * 1024, result.ptr, result.length) == 1, "scrypt failed");
        return result;
    }

    private ubyte[] crypt(bool isEncryption, const(ubyte)[] input, const ubyte[] nonce, string context) {
        enum setTag = 0x11, getTag = 0x10;
        auto handle = EVP_CIPHER_CTX_new();
        enforce(handle !is null);
        scope(exit) EVP_CIPHER_CTX_free(handle);
        ubyte[tagLength] tag;
        if (!isEncryption) {
            tag[] = input[$ - tagLength .. $];
            input = input[0 .. $ - tagLength];
        }
        int length;
        auto output = new ubyte[input.length + tagLength];
        enforce(EVP_CipherInit_ex(handle, EVP_aes_256_gcm(), null, loadKey.ptr, nonce.ptr, isEncryption) == 1);
        enforce(EVP_CipherUpdate(handle, null, &length, cast(const(ubyte)*) context.ptr, cast(int) context.length) == 1);
        enforce(EVP_CipherUpdate(handle, output.ptr, &length, input.ptr, cast(int) input.length) == 1);
        if (!isEncryption) enforce(EVP_CIPHER_CTX_ctrl(handle, setTag, tagLength, tag.ptr) == 1);
        int rest;
        enforce(EVP_CipherFinal_ex(handle, output.ptr + length, &rest) == 1, "Not authentic");
        if (isEncryption) enforce(EVP_CIPHER_CTX_ctrl(handle, getTag, tagLength, tag.ptr) == 1);
        return output[0 .. length + rest] ~ (isEncryption ? tag[] : null);
    }

    private const(ubyte)[] loadKey() {
        import core.sys.posix.sys.stat : S_IRUSR, S_IWUSR;
        import std.file : exists, mkdirRecurse, read, rename, setAttributes, write;
        import std.path : dirName;

        if (key.length) return key;
        if (!exists(keyFile)) {
            mkdirRecurse(keyFile.dirName);
            const temporary = keyFile ~ ".tmp";
            write(temporary, "");
            setAttributes(temporary, S_IRUSR | S_IWUSR);
            write(temporary, random(32));
            rename(temporary, keyFile);
        }
        auto data = cast(ubyte[]) read(keyFile);
        enforce!UnavailableException(data.length == 32, "Die Datei mit dem Schlüssel ist beschädigt.");
        return key = data;
    }
}

unittest {
    import std.exception : assertThrown;
    import std.file : getAttributes, mkdir, rmdirRecurse, tempDir;
    import std.path : buildPath;
    import std.uuid : randomUUID;

    const root = buildPath(tempDir(), randomUUID().toString);
    mkdir(root);
    scope(exit) rmdirRecurse(root);
    auto secrets = new OpensslSecrets(root ~ "/key");
    const hash = secrets.hashPassword("geheim-ä");
    assert(secrets.isPassword("geheim-ä", hash) && !secrets.isPassword("geheim", hash));
    foreach (bad; [null, "scrypt$$", "scrypt$%$%", "geheim"]) assert(!secrets.isPassword("geheim", bad));
    assert(hash != secrets.hashPassword("geheim-ä") && secrets.randomToken.length == 64);

    const sealed = secrets.seal("token", "acme/ada");
    assert(new OpensslSecrets(root ~ "/key").open(sealed, "acme/ada") == "token");
    assert((getAttributes(root ~ "/key") & 0x1ff) == 0x180);
    assertThrown!UnavailableException(secrets.open(sealed, "acme/bob"));
    assertThrown!UnavailableException(secrets.open("AAAA", "acme/ada"));
    assertThrown!UnavailableException(new OpensslSecrets(root ~ "/other").open(sealed, "acme/ada"));
}
