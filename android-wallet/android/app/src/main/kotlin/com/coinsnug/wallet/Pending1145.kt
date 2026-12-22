package com.coinsnug.wallet

import android.content.Context
import android.os.Process
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import java.io.File

// A single outstanding fingerprint per disposable wallet and console.
// Only publish a complete file. Never replace an unresolved record.
internal object Pending1145 {
    private val slot = Regex("[0-9a-f]{64}")
    private val frame = Regex("[0-4]:[0-9a-f]{64}:[0-9a-f]{64}")
    private const val size = 131
    private val safe = OsConstants.O_CLOEXEC or OsConstants.O_NOFOLLOW

    private fun validate(s: StructStat) {
        check(OsConstants.S_ISREG(s.st_mode) && s.st_uid == Process.myUid() &&
            s.st_nlink == 1L && s.st_size == size.toLong())
    }

    private fun read(path: String): String {
        val fd = try {
            Os.open(path, safe or OsConstants.O_RDONLY or OsConstants.O_NONBLOCK, 0)
        } catch (e: ErrnoException) {
            if (e.errno == OsConstants.ENOENT) return ""
            throw e
        }
        try {
            validate(Os.fstat(fd))
            val bytes = ByteArray(size)
            var i = 0
            while (i < size) {
                val n = Os.read(fd, bytes, i, size - i)
                check(n > 0)
                i += n
            }
            return String(bytes, Charsets.US_ASCII).also { check(frame.matches(it)) }
        } finally { Os.close(fd) }
    }

    private fun sync(dir: File) {
        val fd = Os.open(dir.path, safe or OsConstants.O_RDONLY, 0)
        try { check(OsConstants.S_ISDIR(Os.fstat(fd).st_mode)); Os.fsync(fd) } finally { Os.close(fd) }
    }

    @Synchronized
    fun run(context: Context, args: Any?): String? = try {
        val fields = args as List<*>
        check(fields.size == 3)
        val key = fields[1] as String
        val value = fields[2] as String
        check(slot.matches(key))
        val dir = context.noBackupFilesDir
        val root = Os.lstat(dir.path)
        check(OsConstants.S_ISDIR(root.st_mode) && root.st_uid == Process.myUid())
        val path = File(dir, "pending1145.$key").path
        when (fields[0]) {
            "read" -> {
                check(value.isEmpty())
                read(path)
            }
            "save" -> {
                check(frame.matches(value) && read(path).isEmpty())
                val temp = File.createTempFile("pending1145-new-", ".tmp", dir)
                try {
                    val fd = Os.open(temp.path, safe or OsConstants.O_WRONLY, 0)
                    try {
                        val bytes = value.toByteArray(Charsets.US_ASCII)
                        var i = 0
                        while (i < size) {
                            val n = Os.write(fd, bytes, i, size - i)
                            check(n > 0)
                            i += n
                        }
                        validate(Os.fstat(fd))
                        Os.fsync(fd)
                    } finally { Os.close(fd) }
                    check(read(path).isEmpty())
                    Os.rename(temp.path, path)
                    sync(dir)
                    check(read(path) == value)
                    "stored"
                } finally { temp.delete() }
            }
            "clear" -> {
                check(frame.matches(value) && read(path) == value)
                Os.remove(path)
                sync(dir)
                check(read(path).isEmpty())
                "cleared"
            }
            else -> null
        }
    } catch (_: Exception) { null }
}
