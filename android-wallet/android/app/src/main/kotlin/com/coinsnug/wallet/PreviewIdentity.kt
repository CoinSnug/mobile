package com.coinsnug.wallet

import android.content.Context
import android.os.Process
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import java.io.File
import java.security.KeyStore
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

/** The only file contains an authenticated, fixed, public app identifier. */
internal object PreviewIdentity {
    private const val ID = "com.coinsnug.wallet.bitcoin"
    private const val STORE = "AndroidKeyStore"
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.identity.v1"

    @Synchronized
    fun verify(app: Context): Boolean {
        if (app.packageName != ID) return false
        return try {
            val dir = app.noBackupFilesDir
            val stat = Os.lstat(dir.absolutePath)
            check(OsConstants.S_ISDIR(stat.st_mode) && stat.st_uid == Process.myUid())
            val path = File(dir, "identity.v1").absolutePath
            val store = KeyStore.getInstance(STORE).apply { load(null) }
            val exists = hasMarker(path)
            // Never regenerate a missing half of the pair or overwrite a file.
            if (exists != store.containsAlias(ALIAS)) return false
            if (!exists) {
                val key = createKey()
                writeNew(path, PreviewSeal.seal(key))
            }
            // Always retrieve the key and reopen the file, even on first run.
            val savedKey = store.getKey(ALIAS, null) as? SecretKey ?: return false
            PreviewSeal.matches(savedKey, read(path))
        } catch (_: Exception) {
            false
        } catch (_: LinkageError) {
            false
        }
    }

    private fun createKey(): SecretKey {
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE)
        val spec = KeyGenParameterSpec.Builder(
            ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun validateFile(stat: StructStat, expected: Int) {
        check(OsConstants.S_ISREG(stat.st_mode) && stat.st_nlink == 1L)
        check(stat.st_uid == Process.myUid() && stat.st_size == expected.toLong())
    }

    private fun hasMarker(path: String): Boolean = try {
        validateFile(Os.lstat(path), PreviewSeal.size)
        true
    } catch (e: ErrnoException) {
        if (e.errno != OsConstants.ENOENT) throw e
        false
    }

    private fun writeNew(path: String, bytes: ByteArray) {
        val flags = OsConstants.O_WRONLY or OsConstants.O_CREAT or OsConstants.O_EXCL or
            OsConstants.O_NOFOLLOW or OsConstants.O_CLOEXEC
        val fd = Os.open(path, flags, 0x180) // 0600, private to this app
        try {
            validateFile(Os.fstat(fd), 0)
            var offset = 0
            while (offset < bytes.size) {
                val n = Os.write(fd, bytes, offset, bytes.size - offset)
                check(n > 0)
                offset += n
            }
            Os.fsync(fd)
        } finally {
            Os.close(fd)
        }
    }

    private fun read(path: String): ByteArray {
        val flags = OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or
            OsConstants.O_CLOEXEC or OsConstants.O_NONBLOCK
        val fd = Os.open(path, flags, 0)
        val bytes = ByteArray(PreviewSeal.size)
        try {
            validateFile(Os.fstat(fd), bytes.size)
            var offset = 0
            while (offset < bytes.size) {
                val n = Os.read(fd, bytes, offset, bytes.size - offset)
                check(n > 0)
                offset += n
            }
            validateFile(Os.fstat(fd), bytes.size)
        } finally {
            Os.close(fd)
        }
        return bytes
    }
}
