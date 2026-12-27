package com.coinsnug.wallet

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.util.zip.CRC32

// Independent credential-protected, backup-excluded storage. Only public
// addresses from the already bound visit may be enrolled. Existing Bitcoin-
// only enrollments remain byte-compatible until an explicit expansion.
internal data class WatchSubscription(
    val address: String,
    val options: WatchOptions,
    val progress: WatchProgress,
    val authorizedBuild: String,
    val accounts: WatchAccounts? = null
) {
    init {
        require(WatchReader.validAddress(address) && options.enabled && options.valid && progress.valid)
        require(authorizedBuild.length <= 128 && authorizedBuild.all { it.code in 33..126 })
    }

    fun encode(): ByteArray {
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use { out ->
            out.writeInt(if (accounts == null) 1 else 2)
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
            if (accounts != null) for (chain in WatchAccounts.networks) {
                out.writeUTF(accounts.addresses.getValue(chain))
                val position = accounts.progress.getValue(chain)
                out.writeLong(position.sent)
                out.writeLong(position.received)
                out.writeLong(position.sentFloor)
                out.writeLong(position.receivedFloor)
                out.writeInt(position.recent.size)
                for (key in position.recent) out.writeUTF(key)
                out.writeUTF(position.cursor.orEmpty())
                out.writeLong(position.target)
            }
            out.writeLong(CRC32().apply { update(bytes.toByteArray()) }.value)
        }
        return bytes.toByteArray().also { check(it.size <= LIMIT) }
    }

    companion object {
        const val LIMIT = 16_384

        fun decode(bytes: ByteArray): WatchSubscription {
            require(bytes.size in 1..LIMIT)
            DataInputStream(ByteArrayInputStream(bytes)).use { input ->
                val version = input.readInt()
                require(version in 1..2)
                val address = input.readUTF()
                val build = input.readUTF()
                val options = WatchOptions(true, input.readBoolean(), input.readBoolean(),
                    input.readBoolean(), input.readInt())
                val progress = WatchProgress(input.readInt(), input.readInt(), input.readInt(),
                    input.readInt(), List(input.readInt().also { require(it in 0..128) }) { input.readUTF() })
                val accounts = if (version == 1) null else {
                    val addresses = mutableMapOf<String, String>()
                    val positions = mutableMapOf<String, ChainProgress>()
                    for (chain in WatchAccounts.networks) {
                        addresses[chain] = input.readUTF()
                        positions[chain] = ChainProgress(
                            input.readLong(), input.readLong(), input.readLong(), input.readLong(),
                            List(input.readInt().also { require(it in 0..8) }) { input.readUTF() },
                            input.readUTF().ifEmpty { null }, input.readLong())
                    }
                    WatchAccounts(addresses, positions)
                }
                val saved = WatchSubscription(address, options, progress, build, accounts)
                // Check framing, canonical flags and checksum before accepting a record.
                require(saved.encode().contentEquals(bytes))
                return saved
            }
        }
    }
}

// Existing users consented to disclosing their BTC address only. An online
// unlock or a preference edit is never consent to watch a new public address.
internal fun watchSettings(address: String, old: WatchSubscription?, change: WatchOptions, tip: Int?,
                           accounts: Map<String, String>?, expand: Boolean, build: String): WatchSubscription {
    require(change.enabled && change.valid && (old == null || old.address == address))
    val previous = old?.options ?: WatchOptions()
    val progress = (old?.progress ?: WatchProgress()).configure(previous, change, tip)
    val group = if (old == null || expand) {
        require(old?.accounts == null)
        WatchAccounts(requireNotNull(WatchAccounts.parse(accounts)))
    } else {
        if (old.accounts != null) require(old.accounts.addresses == accounts)
        old.accounts
    }
    return WatchSubscription(address, change, progress, build, group?.configure(previous, change))
}
