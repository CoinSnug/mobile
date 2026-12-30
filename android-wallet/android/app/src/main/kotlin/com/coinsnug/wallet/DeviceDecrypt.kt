package com.coinsnug.wallet

import android.annotation.TargetApi
import android.content.Context
import android.os.Build
import android.os.Process
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.UserNotAuthenticatedException
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.security.InvalidAlgorithmParameterException
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.NoSuchAlgorithmException
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.UnrecoverableKeyException
import java.security.spec.MGF1ParameterSpec
import java.security.spec.X509EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.NoSuchPaddingException
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

// The Android private-key operation itself goes through BiometricPrompt.
// The 11.22 experiment is transient. The separate 11.23 vault wraps a
// random data key and uses the same prompt controls for every unwrap.
@TargetApi(30)
internal object DeviceDecrypt {
    private const val STORE = "AndroidKeyStore"
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.decrypt1122.v1"
    private const val DOMAIN = "coinsnug/preview/device-decrypt/v1"
    private const val CIPHER = "RSA/ECB/OAEPPadding"
    private const val AUTH = KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL
    private const val SIZE = 2048
    private val padding = OAEPParameterSpec(
        "SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT
    )

    private class Entry(val key: PrivateKey, val public: PublicKey, val fingerprint: ByteArray)

    class Attempt internal constructor(
        val cipher: Cipher,
        internal val fingerprint: ByteArray,
        internal val encrypted: ByteArray,
        internal val expected: ByteArray,
        internal val challenge: String
    )

    private fun digest(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)

    private fun open(context: Context, create: Boolean, valid: () -> Boolean, saved: Boolean = false, paper: Boolean = false): Entry? {
        check(!(saved && paper))
        val alias = if (paper) "com.coinsnug.wallet.bitcoin.bitcoin1165.v1" else if (saved) "com.coinsnug.wallet.bitcoin.saved1130.v1" else ALIAS
        fun exists() = if (paper) PaperWallet.exists(context) else if (saved) SavedWallet.exists(context) else VaultRecord.hasRecord(context)
        check(context.packageName == "com.coinsnug.wallet.bitcoin")
        val dir = context.noBackupFilesDir
        val info = Os.lstat(dir.absolutePath)
        check(OsConstants.S_ISDIR(info.st_mode) && info.st_uid == Process.myUid())
        val path = File(dir, if (paper) "bitcoin1165.pin" else if (saved) "saved1130.pin" else "decrypt1122.v1").absolutePath
        val store = KeyStore.getInstance(STORE).apply { load(null) }
        val before = readPin(path)
        val present = store.containsAlias(alias)
        if ((before != null) != present) throw LostKey()
        if (!present) {
            if (exists()) throw LostKey()
            if (!create) return null
            val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(SIZE)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP)
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setUserAuthenticationRequired(true)
                .setUserAuthenticationParameters(0, AUTH)
                .build()
            val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, STORE)
            generator.initialize(spec)
            if (store.containsAlias(alias) || readPin(path) != null ||
                exists()) throw LostKey()
            if (!valid()) return null
            val pair = generator.generateKeyPair()
            // Preserve the reference if the OS committed while the UI closed.
            writePin(path, digest(pair.public.encoded))
        }
        val privateKey = store.getKey(alias, null) as? PrivateKey ?: throw LostKey()
        val publicKey = store.getCertificate(alias)?.publicKey ?: throw LostKey()
        val pin = readPin(path) ?: throw LostKey()
        if (!MessageDigest.isEqual(pin, digest(publicKey.encoded)) ||
            (before != null && !MessageDigest.isEqual(before, pin))) throw LostKey()
        val policy = KeyFactory.getInstance("RSA", STORE).getKeySpec(privateKey, KeyInfo::class.java)
        if (policy.keystoreAlias != alias || policy.keySize != SIZE ||
            policy.origin != KeyProperties.ORIGIN_GENERATED ||
            policy.purposes != KeyProperties.PURPOSE_DECRYPT ||
            policy.encryptionPaddings.singleOrNull() != KeyProperties.ENCRYPTION_PADDING_RSA_OAEP ||
            !policy.digests.contains(KeyProperties.DIGEST_SHA256) ||
            !policy.isUserAuthenticationRequired || policy.userAuthenticationValidityDurationSeconds > 0 ||
            policy.userAuthenticationType != AUTH) throw LostKey()
        // Use an independent public key for encryption. The Keystore private
        // key has decryption purpose only.
        val public = KeyFactory.getInstance("RSA").generatePublic(X509EncodedKeySpec(publicKey.encoded))
        return Entry(privateKey, public, pin)
    }

    private fun decryptor(key: PrivateKey) = Cipher.getInstance(CIPHER).apply {
        init(Cipher.DECRYPT_MODE, key, padding)
    }

    // Android providers may wrap authentication-required errors in a cipher
    // exception. A generic padding error, message string or arbitrary provider
    // failure must never be counted as a successful negative control.
    private fun authenticationRequired(error: Exception): Boolean {
        var cause: Throwable? = error
        repeat(8) {
            val current = cause ?: return false
            if (current is KeyPermanentlyInvalidatedException) throw LostKey()
            if (current is UserNotAuthenticatedException) return true
            if (Build.VERSION.SDK_INT >= 33 && Api33.authError(current)) return true
            cause = current.cause
        }
        return false
    }

    @TargetApi(33)
    private object Api33 {
        fun authError(cause: Throwable) = cause is android.security.KeyStoreException &&
            cause.numericErrorCode == android.security.KeyStoreException.ERROR_USER_AUTHENTICATION_REQUIRED
    }

    private fun control(key: PrivateKey, encrypted: ByteArray, failure: String): String? {
        return try {
            decryptor(key).doFinal(encrypted).fill(0)
            failure
        } catch (error: Exception) {
            if (authenticationRequired(error)) null else "unsupported"
        }
    }

    private inline fun checked(block: () -> String): String = try {
        block()
    } catch (_: InvalidAlgorithmParameterException) { "unsupported" }
      catch (_: NoSuchAlgorithmException) { "unsupported" }
      catch (_: NoSuchPaddingException) { "unsupported" }
      catch (_: UnrecoverableKeyException) { "lost" }
      catch (_: UnsupportedOperationException) { "unsupported" }

    @Synchronized
    fun begin(context: Context, action: String, challenge: String?, valid: () -> Boolean,
              onPrepared: (Attempt) -> Unit): String = checked {
        val proof = action == "decrypt1122"
        if (!proof && action != "decryptStatus1122" && action != "createDecrypt1122")
            return@checked "failed"
        if (if (proof) challenge == null || challenge.length != 64 ||
                challenge.any { it !in '0'..'9' && it !in 'a'..'f' } else challenge != null)
            return@checked "failed"
        if (!valid()) return@checked "interrupted"
        val entry = open(context, action == "createDecrypt1122", valid)
        if (!valid()) return@checked "interrupted"
        if (entry == null) return@checked if (proof) "lost" else "empty"
        if (challenge == null) return@checked "ready"

        val encryptor = Cipher.getInstance(CIPHER).apply {
            init(Cipher.ENCRYPT_MODE, entry.public, padding)
        }
        val header = (DOMAIN + "\u0000" + challenge).toByteArray(Charsets.US_ASCII)
        val clear = ByteArray(header.size + 32)
        val expected: ByteArray
        val encrypted: ByteArray
        try {
            SecureRandom().nextBytes(clear)
            header.copyInto(clear)
            expected = digest(clear)
            encrypted = encryptor.doFinal(clear)
        } finally { clear.fill(0) }
        if (encrypted.size != SIZE / 8) return@checked "failed"
        if (!valid()) return@checked "interrupted"
        control(entry.key, encrypted, "silent")?.let { return@checked it }
        if (!valid()) return@checked "interrupted"
        val cipher = decryptor(entry.key)
        onPrepared(Attempt(cipher, entry.fingerprint, encrypted, expected, challenge))
        "ready"
    }

    @Synchronized
    fun finish(context: Context, attempt: Attempt, challenge: String, valid: () -> Boolean): String = checked {
        if (challenge != attempt.challenge || !valid()) return@checked "interrupted"
        val entry = open(context, false, valid) ?: throw LostKey()
        if (!MessageDigest.isEqual(entry.fingerprint, attempt.fingerprint)) throw LostKey()
        if (!valid()) return@checked "interrupted"
        val clear = attempt.cipher.doFinal(attempt.encrypted)
        val matches = try {
            MessageDigest.isEqual(digest(clear), attempt.expected)
        } finally { clear.fill(0) }
        if (!matches) return@checked "failed"
        if (!valid()) return@checked "interrupted"
        // Repeat with the same valid ciphertext and a brand-new operation.
        // A previously approved operation cannot authorise this one.
        control(entry.key, attempt.encrypted, "reused")?.let { return@checked it }
        if (!valid()) return@checked "interrupted"
        val latest = open(context, false, valid) ?: throw LostKey()
        if (!MessageDigest.isEqual(latest.fingerprint, attempt.fingerprint)) throw LostKey()
        if (valid()) "decrypted:" + challenge else "interrupted"
    }

    class VaultAttempt(
        val cipher: Cipher,
        val fingerprint: ByteArray,
        val envelope: VaultRecord.Envelope,
        val challenge: String
    ) {
        var used = false
    }

    // Share only the qualified RSA key and its per-operation checks. No
    // vault operation is allowed to create a key or use the signing path.
    @Synchronized
    fun beginVault(context: Context, action: String, challenge: String?, entropy: ByteArray?, valid: () -> Boolean,
                   onPrepared: (VaultAttempt) -> Unit): String = VaultRecord.report {
        checked {
            if (action == PaperWallet.CREATE) {
                if (!WalletEntropy.valid(entropy)) return@checked "failed"
            } else if (entropy != null) return@checked "failed"
            val proof = PaperWallet.operation(action) || SavedWallet.operation(action) || action == "saveVault1123" || action == "openVault1123" ||
                action == "rehearse1124" || action == "recheck1124"
            if (!proof && action != PaperWallet.STATUS && action != SavedWallet.STATUS && action != "vaultStatus1123") return@checked "failed"
            if (if (proof) challenge == null || challenge.length != 64 ||
                    challenge.any { it !in '0'..'9' && it !in 'a'..'f' } else challenge != null)
                return@checked "failed"
            if (!valid()) return@checked "interrupted"
            if (PaperWallet.owns(action)) PaperWallet.finishDeletion(context)
            val entry = open(context, action == SavedWallet.CREATE || action == PaperWallet.CREATE, valid, SavedWallet.owns(action), PaperWallet.owns(action))
                ?: return@checked if (proof) "lost" else "empty"
            fun wrap(clear: ByteArray): ByteArray {
                val encryptor = Cipher.getInstance(CIPHER)
                encryptor.init(Cipher.ENCRYPT_MODE, entry.public, padding)
                return encryptor.doFinal(clear)
            }
            val ready: (VaultRecord.Envelope) -> String = prepare@ { envelope ->
                if (challenge == null) return@prepare "failed"
                control(entry.key, envelope.encrypted, "silent")?.let { return@prepare it }
                if (!valid()) return@prepare "interrupted"
                val cipher = decryptor(entry.key)
                onPrepared(VaultAttempt(cipher, entry.fingerprint, envelope, challenge))
                "ready"
            }
            if (PaperWallet.owns(action)) PaperWallet.prepare(context, action, entry.fingerprint, entropy, valid, ::wrap, ready)
            else if (SavedWallet.owns(action)) SavedWallet.prepare(context, action, entry.fingerprint, valid, ::wrap, ready)
            else VaultRecord.prepare(context, action, entry.fingerprint, valid, ::wrap, ready)
        }
    }

    @Synchronized
    fun finishVault(context: Context, attempt: VaultAttempt, action: String, challenge: String,
                    deliver: (ByteArray) -> Unit = { it.fill(0) }, valid: () -> Boolean): String = VaultRecord.report {
        checked {
            if (attempt.used || action != attempt.envelope.action ||
                challenge != attempt.challenge || !valid()) return@checked "interrupted"
            attempt.used = true
            fun bound(): Entry {
                val entry = open(context, false, valid, SavedWallet.owns(action), PaperWallet.owns(action)) ?: throw LostKey()
                if (!MessageDigest.isEqual(entry.fingerprint, attempt.fingerprint)) throw LostKey()
                return entry
            }
            val entry = bound()
            if (!valid()) return@checked "interrupted"
            val encrypted = attempt.envelope.encrypted
            val clear = attempt.cipher.doFinal(encrypted)
            try {
                if (!valid()) return@checked "interrupted"
                control(entry.key, encrypted, "reused")?.let { return@checked it }
                if (!valid()) return@checked "interrupted"
                bound()
                if (PaperWallet.operation(action)) return@checked PaperWallet.complete(
                    context, attempt.envelope, entry.fingerprint, clear, valid, { bound() }, deliver)
                if (SavedWallet.operation(action)) return@checked SavedWallet.complete(
                    context, attempt.envelope, entry.fingerprint, clear, valid, { bound() }, deliver)
                VaultRecord.complete(context, attempt.envelope, entry.fingerprint, clear,
                    challenge, valid) { bound() }
            } finally { clear.fill(0) }
        }
    }
}
