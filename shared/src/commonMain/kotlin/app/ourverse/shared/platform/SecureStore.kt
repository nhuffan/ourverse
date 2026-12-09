package app.ourverse.shared.platform

/**
 * Small key-value store backed by the platform's secure storage
 * (iOS Keychain implemented in Swift, Android Keystore-wrapped AES in androidMain).
 * Synchronous on purpose so Swift can implement it as a plain protocol.
 */
interface SecureStore {
    fun get(key: String): String?
    fun put(key: String, value: String)
    fun remove(key: String)
}

/** In-memory store for tests and previews. */
class InMemorySecureStore : SecureStore {
    private val map = mutableMapOf<String, String>()
    override fun get(key: String): String? = map[key]
    override fun put(key: String, value: String) { map[key] = value }
    override fun remove(key: String) { map.remove(key) }
}
