package com.coinsnug.wallet

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import android.util.JsonReader
import android.util.JsonToken
import java.io.File
import java.io.StringReader
import java.nio.ByteBuffer
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Display data has independent keys and never authorizes a payment. All
// writes are serialized with payment commits and authenticated deletion.
// The authenticated outbox is mandatory, the optional files are not.
internal object WalletStorage {
    private val tokens = DisplayFile("tokens", 32 * 1024 - 28)
    private val activity = DisplayFile("activity", 2_000_000)

    fun invoke(app: Context, method: String, args: Any?, valid: () -> Boolean): Any {
        val monitor = app.getSharedPreferences("outbox", Context.MODE_PRIVATE)
        return synchronized(monitor) {
            check(valid() && PaperWallet.exists(app))
            val result: Any = when (method) {
                "pending" -> PendingSends.read(app, args as String?)
                "readBitcoinReturns" -> PendingSends.details(app, args as String).returns
                "readNativeHolds" -> PendingSends.details(app, args as String).holds
                "replacePending", "markBitcoinReturn", "replaceNativeHold" ->
                    PendingSends.replace(app, method, args as List<*>, valid)
                "readActivity" -> cached(app, args as String)
                "writeActivity" -> writeActivity(app, args as Map<*, *>, valid)
                "readTokens" -> watched(app, args as String)
                "writeTokens" -> writeTokens(app, args as Map<*, *>, valid)
                else -> throw IllegalArgumentException()
            }
            check(valid())
            result
        }
    }

    private fun watched(app: Context, owner: String): TokenList {
        val raw = tokens.readFor(app, owner) ?: return emptyList()
        return try { TokenFields.decode(raw) } finally { raw.fill(0) }
    }

    private fun writeTokens(app: Context, args: Map<*, *>, valid: () -> Boolean): Boolean {
        require(args.size == 3)
        val owner = args["owner"] as String
        val old = watched(app, owner)
        if (old != TokenFields.checked(args["before"])) return false
        val next = TokenFields.checked(args["tokens"])
        if (next == old) return true
        check(valid())
        if (next.isEmpty()) tokens.remove(app, valid)
        else tokens.write(app, owner, TokenFields.encode(next), valid)
        return watched(app, owner) == next
    }

    private fun cached(app: Context, owner: String): String {
        val raw = activity.readFor(app, owner) ?: return ""
        return try {
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(raw)).toString()
        } finally { raw.fill(0) }
    }

    private fun writeActivity(app: Context, args: Map<*, *>, valid: () -> Boolean): Boolean {
        require(args.size == 2)
        val owner = args["owner"] as String
        val text = args["data"] as String
        require(text.length in 1..2_000_000 && WalletRecords.owner(owner))
        // Only a fresh snapshot may repair an unreadable activity file.
        // Token and payment records never follow this fallback path.
        val saved = try { cached(app, owner) } catch (_: Exception) { "" }
        check(valid())
        if (text == saved) return true
        // Dart validates every transaction and derived address. Verify the
        // envelope without building an additional in-memory graph of rows.
        JsonReader(StringReader(text)).use { reader ->
            reader.beginObject()
            val fields = HashSet<String>()
            while (reader.hasNext()) {
                val field = reader.nextName()
                require(fields.add(field))
                when (field) {
                    "version" -> require(reader.peek() == JsonToken.NUMBER && reader.nextInt() == 1)
                    "owner" -> require(reader.peek() == JsonToken.STRING && reader.nextString() == owner)
                    "accounts" -> {
                        require(reader.peek() == JsonToken.BEGIN_OBJECT)
                        reader.skipValue()
                    }
                    "rows" -> {
                        var count = 0
                        reader.beginArray()
                        while (reader.hasNext()) {
                            require(++count <= 4096 && reader.peek() == JsonToken.BEGIN_OBJECT)
                            reader.skipValue()
                        }
                        reader.endArray()
                    }
                    else -> throw IllegalArgumentException()
                }
            }
            reader.endObject()
            require(fields.size == 4 && reader.peek() == JsonToken.END_DOCUMENT)
        }
        activity.write(app, owner, text.toByteArray(Charsets.UTF_8), valid)
        return true
    }

    fun clearDeleted(context: Context) {
        check(!PaperWallet.exists(context))
        tokens.remove(context) { !PaperWallet.exists(context) }
        activity.remove(context) { !PaperWallet.exists(context) }
    }

    private class DisplayFile(val purpose: String, maxBytes: Int) :
        SampleStorage("bitcoin1165.$purpose.v1", maxBytes) {
        private val alias = "com.coinsnug.wallet.bitcoin.$purpose.v1"
        private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

        private fun key(create: Boolean): SecretKey {
            val vault = store()
            if (vault.containsAlias(alias)) return vault.getKey(alias, null) as SecretKey
            check(create)
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
                init(KeyGenParameterSpec.Builder(alias,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setKeySize(256)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setRandomizedEncryptionRequired(true).build())
                generateKey()
            }
        }

        private fun metadata(context: Context, owner: String): ByteArray {
            require(WalletRecords.owner(owner))
            return "coinsnug/$purpose/v1/$owner/".toByteArray(Charsets.US_ASCII) + PaperWallet.binding(context)
        }

        fun readFor(context: Context, owner: String): ByteArray? {
            require(WalletRecords.owner(owner))
            val path = location(directory(context))
            val info = stat(path) ?: return null
            checkData(info.st_size in 29L..(size + 28L))
            val bytes = read(path, info.st_size.toInt())
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
            cipher.updateAAD(metadata(context, owner))
            return cipher.doFinal(bytes, 12, bytes.size - 12)
        }

        fun write(context: Context, owner: String, plain: ByteArray, valid: () -> Boolean) {
            try {
                require(plain.size in 1..size)
                proceed(valid)
                val dir = directory(context)
                val path = location(dir)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.ENCRYPT_MODE, key(purpose == "activity" || stat(path) == null))
                check(cipher.iv.size == 12)
                cipher.updateAAD(metadata(context, owner))
                val bytes = cipher.iv + cipher.doFinal(plain)
                check(bytes.size == plain.size + 28)
                val tmp = File(dir, ".$purpose-new-" + randomName()).absolutePath
                staged(tmp, bytes) {
                    proceed(valid)
                    Os.rename(tmp, path)
                }
                flush(dir)
                check(read(path, bytes.size).contentEquals(bytes))
            } finally { plain.fill(0) }
        }

        fun remove(context: Context, valid: () -> Boolean) {
            val dir = directory(context)
            val path = location(dir)
            proceed(valid)
            if (stat(path) != null) Os.remove(path)
            flush(dir)
            val vault = store()
            if (vault.containsAlias(alias)) vault.deleteEntry(alias)
            check(!vault.containsAlias(alias))
        }
    }
}
