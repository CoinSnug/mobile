package com.coinsnug.wallet

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.util.zip.CRC32

// Independent credential-protected, backup-excluded storage. The only wallet
// identifier is the public address supplied by the already bound visit.
internal data class WatchSubscription(
    val address: String,
    val options: WatchOptions,
    val progress: WatchProgress,
    val authorizedBuild: String
) {
    init {
        require(WatchReader.validAddress(address) && options.enabled && options.valid && progress.valid)
        require(authorizedBuild.length <= 128 && authorizedBuild.all { it.code in 33..126 })
    }

    fun encode(): ByteArray {
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use { out ->
            out.writeInt(1)
            out.writeUTF(address)
            out.writeUTF(authorizedBuild)
            out.writeBoolean(options.sent)
            out.writeBoolean(options.received)
            out.writeBoolean(options.amounts)
            out.writeInt(options.confirmations)
            out.writeInt(progress.sentStart)
            out.writeInt(progress.sentThrough)
            out.writeInt(progress.receivedStart)
            out.writeInt(progress.receivedThrough)
            out.writeInt(progress.recent.size)
            for (id in progress.recent) out.writeUTF(id)
            out.writeLong(CRC32().apply { update(bytes.toByteArray()) }.value)
        }
        return bytes.toByteArray().also { check(it.size <= LIMIT) }
    }

    companion object {
        const val LIMIT = 16_384

        fun decode(bytes: ByteArray): WatchSubscription {
            require(bytes.size in 1..LIMIT)
            DataInputStream(ByteArrayInputStream(bytes)).use { input ->
                require(input.readInt() == 1)
                val address = input.readUTF()
                val build = input.readUTF()
                val options = WatchOptions(true, input.readBoolean(), input.readBoolean(),
                    input.readBoolean(), input.readInt())
                val progress = WatchProgress(input.readInt(), input.readInt(), input.readInt(),
                    input.readInt(), List(input.readInt().also { require(it in 0..128) }) { input.readUTF() })
                val saved = WatchSubscription(address, options, progress, build)
                // Check framing, canonical flags and checksum before accepting a record.
                require(saved.encode().contentEquals(bytes))
                return saved
            }
        }
    }
}
