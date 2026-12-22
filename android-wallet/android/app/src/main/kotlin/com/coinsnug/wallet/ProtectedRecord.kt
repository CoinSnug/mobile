package com.coinsnug.wallet

import android.annotation.TargetApi
import android.content.Context
import android.os.Process
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.UnrecoverableKeyException
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec

/**
 * One create-only disposable sample, isolated from Preview identity, device
 * confirmation and public receipts. KeyStoreProbe holds its monitor throughout
 * the proof and this operation. The proof authorises this code path. The
 * separate AES key itself does not require a second authentication prompt.
 */
@TargetApi(30)
internal object ProtectedRecord : SampleStorage("record1121.v1", 4 + 32 + 12 + 32 + 16) {
    private const val STORE = "AndroidKeyStore"
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.record1121.v1"
    private const val CIPHER = "AES/GCM/NoPadding"
    private val domain = "coinsnug/preview/protected-record/v1".toByteArray(Charsets.US_ASCII)
    private val magic = byteArrayOf(0x43, 0x53, 0x52, 1)
    private const val PIN = 32
    private const val IV = 12
    private const val TAG = 16
    private const val SAMPLE = 32
    private val headerSize = magic.size + PIN

    private fun stagePath(dir: File, bytes: ByteArray) = File(dir, ".record1121-stage-" +
        hex(MessageDigest.getInstance("SHA-256").digest(bytes).copyOf(16))).absolutePath

    private class MissingKey : Exception()

    // Presence only. No decrypt, creation, repair, prompt or scratch write.
    fun status(context: Context): String = try {
        val info = stat(member(location(directory(context))))
        if (info == null) "absent" else {
            validate(info, size, allowStage = true)
            "stored"
        }
    } catch (_: Damage) { "damaged" }
      catch (_: ErrnoException) { "record:R01" }

    fun exercise(context: Context, action: String, challenge: String, fingerprint: ByteArray,
                 valid: () -> Boolean, checkBinding: () -> Unit): String {
        val save = when (action) {
            "saveRecord1121" -> true
            "openRecord1121" -> false
            else -> return "failed"
        }
        if (challenge.length != 64 || challenge.any { it !in '0'..'9' && it !in 'a'..'f' } ||
            fingerprint.size != PIN) return "failed"
        return try {
            proceed(valid)
            val dir = directory(context)
            val root = location(dir)
            var path = member(root)
            val info = stat(path)
            if (info != null) validate(info, size, allowStage = true)
            if (save && info != null) return "exists"
            if (!save && info == null) return "missing"
            val store = KeyStore.getInstance(STORE).apply { load(null) }
            if (save) {
                checkBinding()
                proceed(valid)
                // A crash before publication may leave only the AES key.
                // Reuse it for a fresh sample and IV. Never replace an alias.
                if (!store.containsAlias(ALIAS)) generate()
                val sealed = seal(key(store), fingerprint)
                publish(dir, root, sealed, valid) {
                    // Re-read the key before committing. A changed alias
                    // must never strand an unreadable create-only sample.
                    verify(key(store), fingerprint, sealed)
                    checkBinding()
                }
                path = member(root)
            }
            proceed(valid)
            val original = read(path, size, allowStage = true)
            val aes = key(store)
            val id = verify(aes, fingerprint, original)
            val corrupt = original.clone()
            corrupt[corrupt.lastIndex] = (corrupt.last().toInt() xor 1).toByte()
            try {
                verify(aes, fingerprint, corrupt)
                return "failed"
            } catch (_: AEADBadTagException) {
                // Only authentication rejection counts as a passed control.
            }

            // If process death fell between link and unlink, accept only our
            // exact authenticated staging twin. Unrelated hard links fail.
            checkBinding()
            proceed(valid)
            val committed = Os.lstat(path)
            validate(committed, size, allowStage = true)
            if (committed.st_nlink == 2L) {
                val twin = stagePath(dir, original)
                checkData(sameFile(stat(twin) ?: throw Damage(), committed))
                Os.remove(twin)
                flush(dir)
            }
            // Exercise an isolated interrupted write. While the incomplete
            // file exists, the committed file must reopen and authenticate.
            val scratch = File(dir, ".record1121-check-" + randomName()).absolutePath
            staged(scratch, original.copyOf(size / 2)) {
                proceed(valid)
                val after = read(path, size)
                checkData(MessageDigest.isEqual(after, original))
                checkData(verify(key(store), fingerprint, after) == id)
            }
            checkBinding()
            proceed(valid)
            (if (save) "saved:" else "opened:") + challenge + ":" + id
        } catch (_: Damage) { "damaged" }
          catch (_: AEADBadTagException) { "damaged" }
          catch (_: MissingKey) { "lost" }
          catch (_: UnrecoverableKeyException) { "lost" }
          catch (_: Revoked) { "interrupted" }
          catch (_: AlreadyExists) { "exists" }
          catch (_: ErrnoException) { "record:R01" }
          catch (_: java.security.GeneralSecurityException) { "record:R02" }
          catch (_: java.security.ProviderException) { "record:R02" }
    }

    private fun generate() {
        val spec = KeyGenParameterSpec.Builder(
            ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        ).setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build()
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).apply {
            init(spec)
            generateKey()
        }
    }

    private fun key(store: KeyStore): SecretKey {
        val secret = store.getKey(ALIAS, null) as? SecretKey ?: throw MissingKey()
        val info = SecretKeyFactory.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE)
            .getKeySpec(secret, KeyInfo::class.java) as KeyInfo
        if (info.keystoreAlias != ALIAS || info.keySize != 256 ||
            info.origin != KeyProperties.ORIGIN_GENERATED ||
            info.purposes != (KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT) ||
            info.blockModes.singleOrNull() != KeyProperties.BLOCK_MODE_GCM ||
            info.encryptionPaddings.singleOrNull() != KeyProperties.ENCRYPTION_PADDING_NONE)
            throw MissingKey()
        return secret
    }

    private fun seal(key: SecretKey, pin: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val iv = cipher.iv
        check(iv.size == IV)
        val header = magic + pin
        cipher.updateAAD(domain + header)
        val sample = ByteArray(SAMPLE).also { SecureRandom().nextBytes(it) }
        return try {
            (header + iv + cipher.doFinal(sample)).also { check(it.size == size) }
        } finally { sample.fill(0) }
    }

    private fun verify(key: SecretKey, pin: ByteArray, bytes: ByteArray): String {
        checkData(bytes.size == size && bytes.copyOf(magic.size).contentEquals(magic))
        if (!MessageDigest.isEqual(pin, bytes.copyOfRange(magic.size, headerSize))) throw MissingKey()
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG * 8, bytes, headerSize, IV))
        cipher.updateAAD(domain + magic + pin)
        val sample = cipher.doFinal(bytes, headerSize + IV, SAMPLE + TAG)
        return try {
            checkData(sample.size == SAMPLE)
            hex(MessageDigest.getInstance("SHA-256").digest(sample).copyOf(4))
        } finally { sample.fill(0) }
    }
}


// Only fixed native record locations share these file operations. An app
// update may encounter the 11.21 single-file layout. The vault always uses
// an atomic directory and never accepts legacy files or staging twins.
@TargetApi(30)
internal sealed class SampleStorage(private val name: String, protected val size: Int) {
    private val legacy = name == "record1121.v1"
    protected fun location(dir: File) = File(dir, name).absolutePath

    protected class Damage : Exception()
    protected class Revoked : Exception()
    protected class AlreadyExists : Exception()

    protected fun checkData(ok: Boolean) { if (!ok) throw Damage() }
    protected fun proceed(valid: () -> Boolean) { if (!valid()) throw Revoked() }

    protected fun member(root: String): String {
        val entry = stat(root) ?: return root
        if (!OsConstants.S_ISDIR(entry.st_mode)) {
            checkData(legacy)
            return root
        }
        checkData(entry.st_uid == Process.myUid())
        val child = File(root, "sample.bin").absolutePath
        validate(stat(child) ?: throw Damage(), size)
        checkData(sameFile(entry, Os.lstat(root)))
        return child
    }

    protected fun directory(context: Context): File {
        check(context.packageName == "com.coinsnug.wallet.bitcoin")
        val dir = context.noBackupFilesDir
        val entry = Os.lstat(dir.absolutePath)
        check(OsConstants.S_ISDIR(entry.st_mode) && entry.st_uid == Process.myUid())
        return dir
    }

    protected fun stat(path: String): StructStat? = try {
        Os.lstat(path)
    } catch (e: ErrnoException) {
        if (e.errno != OsConstants.ENOENT) throw e
        null
    }

    protected fun sameFile(a: StructStat, b: StructStat) =
        a.st_dev == b.st_dev && a.st_ino == b.st_ino

    protected fun validate(info: StructStat, expected: Int, allowStage: Boolean = false) {
        checkData(OsConstants.S_ISREG(info.st_mode) && info.st_uid == Process.myUid() &&
            (info.st_nlink == 1L || (legacy && allowStage && info.st_nlink == 2L)) &&
            info.st_size == expected.toLong())
    }

    private val input = OsConstants.O_RDONLY or OsConstants.O_CLOEXEC or
        OsConstants.O_NOFOLLOW or OsConstants.O_NONBLOCK

    protected fun read(path: String, expected: Int, allowStage: Boolean = false): ByteArray {
        val entry = Os.lstat(path)
        validate(entry, expected, allowStage)
        val fd = Os.open(path, input, 0)
        try {
            val info = Os.fstat(fd)
            checkData(sameFile(entry, info))
            validate(info, expected, allowStage)
            val bytes = ByteArray(expected)
            var offset = 0
            while (offset < expected) {
                val n = Os.read(fd, bytes, offset, expected - offset)
                checkData(n > 0)
                offset += n
            }
            validate(Os.fstat(fd), expected, allowStage)
            checkData(sameFile(info, Os.lstat(path)))
            return bytes
        } finally { Os.close(fd) }
    }

    protected fun flush(dir: File) {
        val fd = Os.open(dir.absolutePath, input, 0)
        try {
            val info = Os.fstat(fd)
            check(OsConstants.S_ISDIR(info.st_mode) && info.st_uid == Process.myUid())
            Os.fsync(fd)
        } finally { Os.close(fd) }
    }

    protected fun hex(bytes: ByteArray) =
        bytes.joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    protected fun randomName() = hex(ByteArray(16).also { SecureRandom().nextBytes(it) })
    protected fun staged(path: String, data: ByteArray, use: () -> Unit) {
        val flags = OsConstants.O_WRONLY or OsConstants.O_CREAT or OsConstants.O_EXCL or
            OsConstants.O_NOFOLLOW or OsConstants.O_CLOEXEC
        val fd = Os.open(path, flags, 0x180)
        try {
            validate(Os.fstat(fd), 0)
            var offset = 0
            while (offset < data.size) {
                val n = Os.write(fd, data, offset, data.size - offset)
                check(n > 0)
                offset += n
            }
            Os.fsync(fd)
            val info = Os.fstat(fd)
            validate(info, data.size)
            checkData(sameFile(info, Os.lstat(path)) &&
                MessageDigest.isEqual(data, read(path, data.size)))
            use()
        } finally {
            try {
                val leftover = stat(path)
                if (leftover != null && sameFile(Os.fstat(fd), leftover)) Os.remove(path)
            } finally { Os.close(fd) }
        }
    }

    protected fun publish(dir: File, path: String, sealed: ByteArray, valid: () -> Boolean,
                          checkBinding: () -> Unit) {
        check(path == location(dir) && sealed.size == size)
        // Android blocks hard links. Rename a populated directory so that
        // another populated directory or an old file cannot be replaced.
        val stage = File(dir, "." + name.substringBefore('.') + "-new-" + randomName()).absolutePath
        proceed(valid)
        Os.mkdir(stage, 0x1c0) // 0700
        val created = Os.lstat(stage)
        checkData(OsConstants.S_ISDIR(created.st_mode) && created.st_uid == Process.myUid())
        val child = File(stage, "sample.bin").absolutePath
        var committed = false
        try {
            staged(child, sealed) {
                flush(File(stage))
                checkBinding()
                proceed(valid)
                checkData(sameFile(created, Os.lstat(stage)))
                if (stat(path) != null) throw AlreadyExists()
                try {
                    Os.rename(stage, path)
                    committed = true
                } catch (e: ErrnoException) {
                    if (e.errno == OsConstants.EEXIST || e.errno == OsConstants.ENOTEMPTY ||
                        e.errno == OsConstants.ENOTDIR) throw AlreadyExists()
                    throw e
                }
            }
        } finally {
            if (!committed) {
                val leftover = stat(stage)
                if (leftover != null && sameFile(created, leftover)) Os.remove(stage)
            }
        }
        flush(dir)
        checkData(sameFile(created, Os.lstat(path)))
        checkData(MessageDigest.isEqual(read(member(path), size), sealed))
    }
}
