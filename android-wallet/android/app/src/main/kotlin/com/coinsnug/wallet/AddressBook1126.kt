package com.coinsnug.wallet

import android.content.Context
import android.os.Process
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import java.io.File
import java.nio.ByteBuffer
import java.security.MessageDigest

/** Fixed paths only. No addresses, paths or arbitrary bytes enter from Dart. */
internal object AddressBook1126 {
    fun load(app: Context, argument: Any?): Int? =
        IssuedNotes1126.load(AndroidIssuedFile(app, IssuedScope1127.OFFLINE), argument)

    fun reserve(app: Context, argument: Any?): Int? =
        IssuedNotes1126.reserve(AndroidIssuedFile(app, IssuedScope1127.OFFLINE), argument)
}

/** This channel can advance only the isolated node's receive index. */
internal object NodeBook1127 {
    fun load(app: Context, argument: Any?): Int? =
        IssuedNotes1126.load(AndroidIssuedFile(app, IssuedScope1127.REGTEST), argument)

    fun reserve(app: Context, argument: Any?): Int? =
        IssuedNotes1126.reserve(AndroidIssuedFile(app, IssuedScope1127.REGTEST), argument)
}

// The bridge selects the scope. One immutable value binds the two filenames,
// fixed header and first index, independent of caller data and chain state.
internal enum class IssuedScope1127(
    val header: String,
    val first: Int,
    val record: String,
    val temporary: String
) {
    OFFLINE(
        "CIS1" + "9ab66a66f30ef49baa65be76efc8a4bd93f94d1cec102d63ec0f11271b571b42",
        1000, "issued1126.v1", ".issued1126.tmp"
    ),
    REGTEST(
        "CNR1" + "7f7c23044f0d9be125f60b86518724de7e024efd4d182d2eba77335b2f8142c7",
        1001, "node-issued1127.v1", ".node-issued1127.tmp"
    )
}

internal interface IssuedFile1126 {
    // The original public test file represents the offline example.
    val scope: IssuedScope1127 get() = IssuedScope1127.OFFLINE

    // Only a missing path returns null. Every other I/O failure must throw.
    fun read(staging: Boolean = false): ByteArray?
    fun stage(bytes: ByteArray)
    fun publish()
    fun syncDirectory()
}

/**
 * CIS1 holds the offline example #999 through high, inclusive. CNR1 holds
 * regtest receive #1001 through high. Neither contains balances or block tips.
 * This checksum detects accidental corruption. Deletion, valid rollback or
 * deliberate modification of the app's private storage are outside this demo.
 */
internal object IssuedNotes1126 {
    private const val EMPTY = -1
    private const val LAST = 1023
    const val SIZE = 104

    private fun IssuedScope1127.encode(high: Int): ByteArray {
        require(high in first..LAST)
        val body = ByteBuffer.allocate(SIZE - 32)
            .put(header.toByteArray(Charsets.US_ASCII))
            .putInt(high).array()
        return body + MessageDigest.getInstance("SHA-256").digest(body)
    }

    private fun IssuedScope1127.decode(bytes: ByteArray?): Int {
        if (bytes == null) return EMPTY
        check(bytes.size == SIZE)
        val high = ByteBuffer.wrap(bytes).getInt(SIZE - 36)
        check(bytes.contentEquals(encode(high)))
        return high
    }

    private inline fun checked(action: () -> Int): Int? = try {
        action()
    } catch (_: Exception) {
        null
    } catch (_: LinkageError) {
        null
    }

    // The Preview app uses a single Android process. All engines and callers
    // share this lock, including a recreated activity and an old late request.
    @Synchronized
    fun load(file: IssuedFile1126, argument: Any?): Int? = checked {
        require(argument == null)
        val high = file.scope.decode(file.read())
        // A previous publish may have lost its response before directory sync.
        if (high != EMPTY) file.syncDirectory()
        high
    }

    @Synchronized
    fun reserve(file: IssuedFile1126, argument: Any?): Int? = checked {
        val scope = file.scope
        require(argument is Int && (argument == EMPTY || argument in scope.first until LAST))
        check(scope.decode(file.read()) == argument)
        val high = if (argument == EMPTY) scope.first else argument + 1
        val bytes = scope.encode(high)
        file.stage(bytes)
        check(scope.decode(file.read(staging = true)) == high)
        check(scope.decode(file.read()) == argument)
        file.publish()
        file.syncDirectory()
        check(scope.decode(file.read()) == high)
        high
    }
}

private class AndroidIssuedFile(
    private val app: Context,
    override val scope: IssuedScope1127
) : IssuedFile1126 {
    private val directory by lazy {
        check(app.packageName == "com.coinsnug.wallet.bitcoin")
        app.noBackupFilesDir.also {
            val stat = Os.lstat(it.absolutePath)
            check(OsConstants.S_ISDIR(stat.st_mode) && stat.st_uid == Process.myUid())
        }
    }

    private fun path(staging: Boolean): String =
        File(directory, if (staging) scope.temporary else scope.record).absolutePath

    private val baseFlags = OsConstants.O_NOFOLLOW or OsConstants.O_CLOEXEC
    private val size = IssuedNotes1126.SIZE

    private fun stat(name: String): StructStat? = try {
        Os.lstat(name)
    } catch (e: ErrnoException) {
        if (e.errno != OsConstants.ENOENT) throw e
        null
    }

    private fun validate(s: StructStat, length: Long) {
        check(OsConstants.S_ISREG(s.st_mode) && s.st_uid == Process.myUid())
        check(s.st_nlink == 1L && s.st_size == length)
    }

    override fun read(staging: Boolean): ByteArray? {
        val name = path(staging)
        val prior = stat(name) ?: return null
        validate(prior, size.toLong())
        val fd = Os.open(name, baseFlags or OsConstants.O_RDONLY or OsConstants.O_NONBLOCK, 0)
        try {
            val opened = Os.fstat(fd)
            validate(opened, size.toLong())
            check(opened.st_dev == prior.st_dev && opened.st_ino == prior.st_ino)
            val bytes = ByteArray(size)
            var at = 0
            while (at < size) {
                val n = Os.read(fd, bytes, at, size - at)
                check(n > 0)
                at += n
            }
            validate(Os.fstat(fd), size.toLong())
            return bytes
        } finally {
            Os.close(fd)
        }
    }

    override fun stage(bytes: ByteArray) {
        check(bytes.size == size)
        val name = path(true)
        // An interrupted, unpublished write never counts as a reservation.
        // Reclaim only our own bounded staging file, never the live record.
        stat(name)?.let { orphan ->
            check(orphan.st_size in 0L..size.toLong())
            validate(orphan, orphan.st_size)
            Os.remove(name)
        }
        val flags = baseFlags or OsConstants.O_WRONLY or OsConstants.O_CREAT or OsConstants.O_EXCL
        val fd = Os.open(name, flags, 0x180) // 0600
        try {
            validate(Os.fstat(fd), 0L)
            var at = 0
            while (at < size) {
                val n = Os.write(fd, bytes, at, size - at)
                check(n > 0)
                at += n
            }
            validate(Os.fstat(fd), size.toLong())
            Os.fsync(fd)
        } finally {
            Os.close(fd)
        }
    }

    override fun publish() {
        Os.rename(path(true), path(false))
    }

    override fun syncDirectory() {
        val flags = baseFlags or OsConstants.O_RDONLY or OsConstants.O_NONBLOCK
        val fd = Os.open(directory.absolutePath, flags, 0)
        try {
            val s = Os.fstat(fd)
            check(OsConstants.S_ISDIR(s.st_mode) && s.st_uid == Process.myUid())
            Os.fsync(fd)
        } finally {
            Os.close(fd)
        }
    }
}
