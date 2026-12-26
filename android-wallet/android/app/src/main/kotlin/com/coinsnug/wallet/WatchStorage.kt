package com.coinsnug.wallet

import android.content.Context
import android.util.AtomicFile
import java.io.DataInputStream
import java.io.File

// All operations are serialized by WatchNotifications. AtomicFile keeps the
// last committed record if the app exits while a checkpoint is being written.
internal class WatchStorage(context: Context) {
    private val base = File(context.noBackupFilesDir, "confirmation-alerts.v1")
    private val file = AtomicFile(base)

    fun load(): WatchSubscription? {
        if (!base.exists() && !File(base.path + ".bak").exists()) return null
        return file.openRead().use { input ->
            val length = input.channel.size()
            check(length in 1L..WatchSubscription.LIMIT.toLong())
            val bytes = ByteArray(length.toInt())
            DataInputStream(input).readFully(bytes)
            check(input.read() == -1)
            WatchSubscription.decode(bytes)
        }
    }

    fun save(state: WatchSubscription) {
        val bytes = state.encode()
        val stream = file.startWrite()
        try {
            stream.write(bytes)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
        check(load() == state)
    }

    fun erase() {
        file.delete()
        for (suffix in listOf("", ".new", ".bak")) {
            val path = File(base.path + suffix)
            check(!path.exists() || path.delete())
        }
    }
}
