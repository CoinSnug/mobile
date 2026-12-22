package com.coinsnug.wallet

import android.annotation.TargetApi
import android.content.Context
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.system.ErrnoException
import java.io.File
import java.security.GeneralSecurityException
import java.security.MessageDigest
import java.security.ProviderException
import java.security.SecureRandom
import javax.crypto.AEADBadTagException
import javax.crypto.BadPaddingException
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

// The only plaintext source is local randomness. Only the fixed ciphertext
// and the public key reference live across a prompt. No sample or data key
// can be supplied by a caller or returned over the channel.
@TargetApi(30)
internal object VaultRecord : SampleStorage("vault1123.v1", 352) {
    private const val CIPHER = "AES/GCM/NoPadding"
    private val domain = "coinsnug/preview/vault-record/v1".toByteArray(Charsets.US_ASCII)
    private val magic = byteArrayOf(0x43, 0x53, 0x56, 1)
    private const val IV_OFFSET = 36
    private const val WRAPPED_OFFSET = 48
    private const val BODY = 304
    private const val BYTES = 32
    private const val TAG_BITS = 128

    class Envelope(val action: String, val frame: ByteArray) {
        val encrypted = frame.copyOfRange(WRAPPED_OFFSET, BODY)
    }

    // A surviving directory, even if unreadable, must prevent re-enrolment.
    fun hasRecord(context: Context) = stat(location(directory(context))) != null

    fun report(block: () -> String): String = try {
        block()
    } catch (_: Damage) { "damaged" }
      catch (_: Revoked) { "interrupted" }
      catch (_: AlreadyExists) { "exists" }
      catch (_: ErrnoException) { "vault:R01" }
      catch (_: KeyPermanentlyInvalidatedException) { "lost" }
      catch (_: BadPaddingException) { "damaged" }
      catch (_: GeneralSecurityException) { "vault:R02" }
      catch (_: ProviderException) { "vault:R02" }

    private fun snapshot(dir: File, pin: ByteArray): ByteArray? {
        val root = location(dir)
        val before = stat(root) ?: return null
        val frame = read(member(root), size)
        checkData(sameFile(before, stat(root) ?: throw Damage()))
        checkData(frame.copyOf(magic.size).contentEquals(magic))
        if (!MessageDigest.isEqual(frame.copyOfRange(magic.size, IV_OFFSET), pin)) throw LostKey()
        return frame
    }

    private fun seal(pin: ByteArray, wrap: (ByteArray) -> ByteArray): ByteArray {
        val rng = SecureRandom()
        val iv = ByteArray(12).also { rng.nextBytes(it) }
        val prefix = domain + 0.toByte() + pin
        val plain = ByteArray(prefix.size + BYTES)
        val sample = ByteArray(BYTES)
        try {
            rng.nextBytes(plain)
            prefix.copyInto(plain)
            val wrapped = wrap(plain)
            check(wrapped.size == BODY - WRAPPED_OFFSET)
            val header = magic + pin + iv + wrapped
            val cipher = Cipher.getInstance(CIPHER)
            cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(plain, prefix.size, BYTES, "AES"),
                GCMParameterSpec(TAG_BITS, iv))
            cipher.updateAAD(header)
            rng.nextBytes(sample)
            return (header + cipher.doFinal(sample)).also { check(it.size == size) }
        } finally {
            sample.fill(0)
            plain.fill(0)
        }
    }

    fun prepare(context: Context, action: String, pin: ByteArray, valid: () -> Boolean,
                wrap: (ByteArray) -> ByteArray, prepared: (Envelope) -> String): String {
        proceed(valid)
        val stored = snapshot(directory(context), pin)
        proceed(valid)
        val frame = when (action) {
            "vaultStatus1123" -> return if (stored == null) "absent" else "stored"
            "saveVault1123" -> if (stored == null) seal(pin, wrap) else return "exists"
            "openVault1123", "rehearse1124", "recheck1124" -> stored ?: return "missing"
            else -> return "failed"
        }
        proceed(valid)
        return prepared(Envelope(action, frame))
    }

    private fun verify(frame: ByteArray, key: SecretKeySpec): String {
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, frame, IV_OFFSET, 12))
        cipher.updateAAD(frame, 0, BODY)
        val sample = cipher.doFinal(frame, BODY, size - BODY)
        return try {
            checkData(sample.size == BYTES)
            hex(MessageDigest.getInstance("SHA-256").digest(sample).copyOf(4))
        } finally { sample.fill(0) }
    }

    // The caller has already checked a per-use unwrap and rejected a silent
    // repeat. Revalidate the exact record and key before publishing anything.
    fun complete(context: Context, envelope: Envelope, pin: ByteArray, plain: ByteArray,
                 challenge: String, valid: () -> Boolean, checkBinding: () -> Unit): String {
        proceed(valid)
        val save = when (envelope.action) {
            "saveVault1123" -> true
            "openVault1123", "rehearse1124", "recheck1124" -> false
            else -> return "failed"
        }
        val prefix = domain + 0.toByte() + pin
        checkData(plain.size == prefix.size + BYTES &&
            MessageDigest.isEqual(prefix, plain.copyOf(prefix.size)))
        val key = SecretKeySpec(plain, prefix.size, BYTES, "AES")
        plain.fill(0)
        val dir = directory(context)
        val frame = envelope.frame
        checkData(MessageDigest.isEqual(envelope.encrypted, frame.copyOfRange(WRAPPED_OFFSET, BODY)))
        fun committed(): ByteArray {
            val after = snapshot(dir, pin) ?: throw Damage()
            checkData(MessageDigest.isEqual(frame, after))
            return after
        }
        if (!save) committed()
        val id = verify(frame, key)
        val corrupt = frame.clone()
        corrupt[corrupt.lastIndex] = (corrupt.last().toInt() xor 1).toByte()
        try {
            verify(corrupt, key)
            return "failed"
        } catch (_: AEADBadTagException) {
            // Only a tag mismatch counts as rejection of the changed copy.
        }
        proceed(valid)
        // Neither rehearsal command stages or publishes any bytes on disk.
        // Check the original on both sides of a separate RAM-only exercise.
        val rehearsal = envelope.action == "rehearse1124"
        if (rehearsal || envelope.action == "recheck1124") {
            checkBinding()
            committed()
            proceed(valid)
            if (rehearsal && !RecoveryDrill.run(valid)) {
                proceed(valid)
                return "failed"
            }
            proceed(valid)
            checkData(verify(committed(), key) == id)
            checkBinding()
            val digest = hex(MessageDigest.getInstance("SHA-256").digest(committed()))
            proceed(valid)
            return (if (rehearsal) "rehearsed:" else "rechecked:") + challenge + ":" + digest + ":" + id
        }
        if (save) {
            publish(dir, location(dir), frame, valid, checkBinding)
        }
        proceed(valid)
        val scratch = File(dir, ".vault1123-check-" + randomName()).absolutePath
        staged(scratch, frame.copyOf(size / 2)) {
            proceed(valid)
            checkData(verify(committed(), key) == id)
        }
        checkBinding()
        committed()
        proceed(valid)
        return (if (save) "vaulted:" else "unsealed:") + challenge + ":" + id
    }
}
