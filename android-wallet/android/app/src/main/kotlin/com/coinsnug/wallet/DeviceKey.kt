package com.coinsnug.wallet

import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.security.spec.X509EncodedKeySpec
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

// Deletion has its own channel format. A bare unlock token, a legacy
// request or a creation payload cannot start a deletion prompt.
internal fun confirmedDeleteToken(arguments: Any?): String? {
    val values = arguments as? List<*> ?: return null
    if (values.size != 2 || values[1] != "DELETE") return null
    return values[0] as? String
}

// Only the platform thread owns the pending response.
// Keystore and filesystem work run serially, away from Flutter's UI thread.
internal class DeviceKey(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val storageReady: AtomicBoolean,
    private val confirmation: DeviceConfirmation,
    private val session: AndroidSession
) {
    private val channel = MethodChannel(messenger, "com.coinsnug.bitcoin/vault")
    private val handler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var resumed = false
    private var closed = false
    private val usedTokens = LinkedHashSet<String>()
    private var pending: Request? = null

    private class Request(val action: String, val challenge: String?, val reply: MethodChannel.Result,
                          private var input: ByteArray? = null,
                          val paymentVisit: AndroidSession.Visit? = null) {
        @Synchronized fun takeInput(): ByteArray? = input.also { input = null }
        val deadline = SystemClock.elapsedRealtime() + 60_000L
        val signal = CancellationSignal()
        @Volatile var revoked = false
        var operator: Signature? = null
        var decrypt: DeviceDecrypt.Attempt? = null
        var vault: DeviceDecrypt.VaultAttempt? = null
        val vaultOperation get() = PaperWallet.operation(action) || SavedWallet.operation(action) || action == "saveVault1123" || action == "openVault1123" ||
            action == "rehearse1124" || action == "recheck1124"
        var confirmedAt: Long? = null
        var checking = false
    }

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method !in setOf("cancel1120",PaperWallet.STATUS,PaperWallet.CREATE,PaperWallet.OPEN,PaperWallet.DELETE,PaperWallet.SEND)) {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            val arg = call.arguments
            when (call.method) {
                "cancel1120" -> {
                    pending?.takeIf { it.challenge == arg }?.let { finish(it, "cancelled") }
                    reply.success(null)
                }
                PaperWallet.STATUS, PaperWallet.DELETE, PaperWallet.SEND, PaperWallet.SIGN, PaperWallet.OPEN, PaperWallet.CREATE -> {
                    val paymentVisit = if (call.method == PaperWallet.SEND) session.visit else null
                    val saving = call.method == PaperWallet.CREATE
                    val list = if (saving) arg as? List<*> else null
                    val bytes = list?.getOrNull(1) as? ByteArray
                    val token = when {
                        saving -> list?.getOrNull(0) as? String
                        call.method == PaperWallet.DELETE -> confirmedDeleteToken(arg)
                        else -> arg as? String
                    }
                    try {
                        val valid = if (call.method == PaperWallet.STATUS) arg == null
                            else AndroidSession.validID(token) &&
                                (!saving || (list?.size == 2 && bytes?.size == 32 &&
                                    bytes.any { it != bytes[0] }))
                        when {
                            !valid -> reply.success("failed")
                            Build.VERSION.SDK_INT < 30 -> reply.success("unsupported")
                            pending != null || confirmation.busy -> reply.success("busy")
                            !active() || !activity.hasWindowFocus() -> reply.success("interrupted")
                            call.method == PaperWallet.SEND && !paymentAllowed(paymentVisit) -> reply.success("blocked")
                            call.method != PaperWallet.SEND && session.visit != null -> reply.success("busy")
                            token != null && !usedTokens.add(token) -> reply.success("blocked")
                            else -> {
                                if (usedTokens.size > 128) usedTokens.remove(usedTokens.first())
                                begin(Request(call.method, token, reply, bytes?.copyOf(), paymentVisit), false)
                            }
                        }
                    } finally { bytes?.fill(0) }
                }
                SavedWallet.STATUS, SavedWallet.CREATE, SavedWallet.OPEN, SavedWallet.SIGN,
                "status1120", "create1120", "prove1120",
                "recordStatus1121", "saveRecord1121", "openRecord1121",
                "decryptStatus1122", "createDecrypt1122", "decrypt1122",
                "vaultStatus1123", "saveVault1123", "openVault1123",
                "rehearse1124", "recheck1124" -> {
                    val valid = if (SavedWallet.operation(call.method) || call.method == "decrypt1122" || call.method == "prove1120" ||
                        call.method == "saveRecord1121" || call.method == "openRecord1121" ||
                        call.method == "saveVault1123" || call.method == "openVault1123" ||
                        call.method == "rehearse1124" || call.method == "recheck1124")
                        arg is String && arg.length == 64 && arg.all { it in '0'..'9' || it in 'a'..'f' }
                    else arg == null
                    when {
                        !valid -> reply.success("failed")
                        Build.VERSION.SDK_INT < 30 -> reply.success("unsupported")
                        pending != null || confirmation.busy -> reply.success("busy")
                        !active() || !activity.hasWindowFocus() -> reply.success("interrupted")
                        else -> begin(Request(call.method, arg as? String, reply), call.method == "create1120")
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private fun active() = !closed && resumed && storageReady.get() &&
        !activity.isFinishing && !activity.isDestroyed

    fun resume() { resumed = true }
    fun pause() {
        resumed = false
        interrupt()
    }
    fun interrupt() { pending?.let { finish(it, "interrupted") } }

    fun focusChanged(focused: Boolean) {
        val request = pending ?: return
        if (focused) settle(request)
        else if ((request.operator == null && request.decrypt == null && request.vault == null) || request.checking) interrupt()
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        pause()
        worker.shutdown()
    }

    private val timeout = Runnable { interrupt() }

    private fun finish(request: Request, status: String, seed: ByteArray? = null) {
        if (pending !== request) return
        pending = null
        request.revoked = true
        request.takeInput()?.fill(0)
        request.operator = null
        request.decrypt = null
        request.vault = null
        confirmation.keyBusy = false
        handler.removeCallbacks(timeout)
        if (request.confirmedAt == null) {
            try { request.signal.cancel() } catch (_: RuntimeException) { /* already revoked */ }
        }
        if (request.action == PaperWallet.SEND && seed != null && !paymentAllowed(request.paymentVisit)) {
            request.reply.success("blocked")
            return
        }
        if (request.action != PaperWallet.DELETE && seed != null && ((status == SavedWallet.READY && SavedWallet.operation(request.action)) ||
            (status == PaperWallet.READY && PaperWallet.operation(request.action)))) {
            if (request.action == PaperWallet.CREATE || request.action == PaperWallet.OPEN) {
                session.opened()
            }
            request.reply.success(listOf(request.action, request.challenge, seed))
        } else {
            // Keep the Flutter screen-lock advice consistent across platforms.
            request.reply.success(if (status == "setup") "passcode" else status)
        }
    }

    private fun paymentAllowed(visit: AndroidSession.Visit?) =
        !PlayUpdates.updateRequired && session.permitsPayment(visit, SystemClock.elapsedRealtime())

    private fun valid(request: Request) = !request.revoked && storageReady.get() &&
        SystemClock.elapsedRealtime() < request.deadline &&
        (request.action != PaperWallet.SEND || paymentAllowed(request.paymentVisit))

    private fun problem(request: Request): String? {
        if (!valid(request) || !active() || !activity.hasWindowFocus()) return "interrupted"
        return try {
            val lock = activity.getSystemService(KeyguardManager::class.java)
                ?: return "unavailable"
            when {
                !lock.isDeviceSecure -> "setup"
                lock.isDeviceLocked -> "interrupted"
                else -> null
            }
        } catch (_: RuntimeException) { "unavailable" }
    }

    // Re-test activity state and ownership after every worker round trip.
    private fun dispatch(request: Request, task: () -> String, cleanup: () -> Unit = {}, done: (String) -> Unit) {
        worker.execute {
            val result = try {
                if (valid(request)) task() else "interrupted"
            } catch (_: KeyPermanentlyInvalidatedException) {
                "lost"
            } catch (_: LostKey) {
                "lost"
            } catch (_: Exception) {
                "unavailable"
            } catch (_: LinkageError) {
                "unavailable"
            }
            if (!handler.post {
                try { if (pending === request) {
                    val failure = problem(request)
                    if (failure != null) finish(request, failure) else done(result)
                } } finally { cleanup() }
            }) cleanup()
        }
    }

    @TargetApi(30)
    private fun begin(request: Request, create: Boolean) {
        pending = request
        confirmation.keyBusy = true
        problem(request)?.let { return finish(request, it) }
        if (!handler.postDelayed(timeout, 60_000L)) return finish(request, "interrupted")
        if (request.vaultOperation || request.action == "vaultStatus1123" || request.action == SavedWallet.STATUS || request.action == PaperWallet.STATUS) {
            var attempt: DeviceDecrypt.VaultAttempt? = null
            dispatch(request, {
                val input = request.takeInput()
                try {
                    DeviceDecrypt.beginVault(activity, request.action, request.challenge, input, { valid(request) }) {
                        attempt = it
                    }
                } finally { input?.fill(0) }
            }) { status ->
                if (!request.vaultOperation || status != "ready") {
                    finish(request, status)
                } else {
                    request.vault = attempt ?: return@dispatch finish(request, "failed")
                    prompt(request, null)
                }
            }
            return
        }
        if (request.action == "decrypt1122" || request.action == "decryptStatus1122" ||
            request.action == "createDecrypt1122") {
            var attempt: DeviceDecrypt.Attempt? = null
            dispatch(request, {
                DeviceDecrypt.begin(activity, request.action, request.challenge, { valid(request) }) {
                    attempt = it
                }
            }) { status ->
                if (request.action != "decrypt1122" || status != "ready") {
                    finish(request, status)
                } else {
                    request.decrypt = attempt ?: return@dispatch finish(request, "failed")
                    prompt(request, null)
                }
            }
            return
        }
        var prepared: Signature? = null
        dispatch(request, {
            val key = KeyStoreProbe.open(activity, create) { valid(request) }
            if (key == null) "empty"
            else if (request.action == "recordStatus1121") ProtectedRecord.status(activity)
            else {
                if (request.challenge != null && valid(request)) {
                    prepared = Signature.getInstance("SHA256withECDSA").apply { initSign(key.first) }
                }
                "ready"
            }
        }) { status ->
            if (request.challenge == null || status != "ready") {
                finish(request, if (request.challenge != null && status == "empty") "lost" else status)
            } else {
                val signer = prepared ?: return@dispatch finish(request, "interrupted")
                request.operator = signer
                prompt(request, signer)
            }
        }
    }

    @TargetApi(30)
    private fun prompt(request: Request, signer: Signature?) {
        try {
            val modes = BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
            val manager = activity.getSystemService(BiometricManager::class.java)
            when (manager?.canAuthenticate(modes)) {
                BiometricManager.BIOMETRIC_SUCCESS -> Unit
                BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> return finish(request, "setup")
                else -> return finish(request, "unavailable")
            }
            val title = when (request.action) {
                PaperWallet.CREATE -> "Protect your Bitcoin wallet"
                PaperWallet.DELETE -> "Delete wallet from this phone"
                PaperWallet.SEND -> "Send Bitcoin"
                PaperWallet.SIGN -> "Sign the reviewed regtest payment"
                PaperWallet.OPEN -> "Unlock your Bitcoin wallet"
                SavedWallet.CREATE -> "Create a CoinSnug regtest wallet"
                SavedWallet.OPEN -> "Unlock your CoinSnug regtest wallet"
                SavedWallet.SIGN -> "Sign this regtest payment"
                "decrypt1122" -> "Decrypt a CoinSnug test sample"
                "saveVault1123" -> "Save encrypted CoinSnug sample"
                "openVault1123" -> "Open encrypted CoinSnug sample"
                "rehearse1124" -> "Start CoinSnug recovery practice"
                "recheck1124" -> "Recheck the original CoinSnug sample"
                "saveRecord1121" -> "Save CoinSnug sample"
                "openRecord1121" -> "Open CoinSnug sample"
                else -> "Check CoinSnug device key"
            }
            val prompt = BiometricPrompt.Builder(activity)
                .setTitle(title)
                .setSubtitle(when(request.action) {
                    PaperWallet.DELETE -> "This cannot be undone. You need your 24 words to restore this wallet."
                    PaperWallet.SEND -> "Confirm the payment you just reviewed."
                    PaperWallet.CREATE -> "Protect this wallet with your screen lock or biometrics."
                    else -> "Confirm your identity to continue."
                })
                .setAllowedAuthenticators(modes)
                .setConfirmationRequired(true)
                .build()
            val cipher = if (request.vaultOperation) request.vault?.cipher else request.decrypt?.cipher
            val crypto = when {
                cipher != null && (request.action == "decrypt1122" || request.vaultOperation) ->
                    BiometricPrompt.CryptoObject(cipher)
                signer != null && !request.vaultOperation && request.action != "decrypt1122" -> BiometricPrompt.CryptoObject(signer)
                else -> return finish(request, "failed")
            }
            prompt.authenticate(crypto, request.signal, activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (pending !== request || request.confirmedAt != null) return
                        if (cipher != null) {
                            if (result.cryptoObject?.cipher !== cipher) return finish(request, "failed")
                        } else if (signer == null || result.cryptoObject?.signature !== signer) {
                            return finish(request, "failed")
                        }
                        when (result.authenticationType) {
                            BiometricPrompt.AUTHENTICATION_RESULT_TYPE_DEVICE_CREDENTIAL,
                            BiometricPrompt.AUTHENTICATION_RESULT_TYPE_BIOMETRIC -> Unit
                            else -> return finish(request, "failed")
                        }
                        request.confirmedAt = SystemClock.elapsedRealtime()
                        if (!handler.postDelayed(timeout, 3_000L)) return finish(request, "interrupted")
                        settle(request)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        finish(request, when (errorCode) {
                            BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                            BiometricPrompt.BIOMETRIC_ERROR_CANCELED -> "cancelled"
                            BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL,
                            BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS -> "setup"
                            else -> "unavailable"
                        })
                    }
                })
        } catch (_: RuntimeException) { finish(request, "unavailable") }
    }

    private fun settle(request: Request) {
        if (pending !== request || request.checking) return
        val start = request.confirmedAt ?: return
        if (!active() || !valid(request) || SystemClock.elapsedRealtime() - start >= 3_000L)
            return finish(request, "interrupted")
        if (!activity.hasWindowFocus()) return
        problem(request)?.let { return finish(request, it) }
        request.checking = true
        val attempt = request.decrypt
        val vault = request.vault
        val signer = request.operator
        val challenge = request.challenge ?: return finish(request, "failed")
        handler.removeCallbacks(timeout)
        val remaining = request.deadline - SystemClock.elapsedRealtime()
        if (remaining <= 0 || !handler.postDelayed(timeout, remaining)) return finish(request, "interrupted")
        var seed: ByteArray? = null
        dispatch(request, {
            when {
                vault != null && request.vaultOperation ->
                    DeviceDecrypt.finishVault(activity, vault, request.action, challenge, { seed = it }) { valid(request) }
                attempt != null && request.action == "decrypt1122" ->
                    DeviceDecrypt.finish(activity, attempt, challenge) { valid(request) }
                signer != null && !request.vaultOperation && request.action != "decrypt1122" ->
                    KeyStoreProbe.prove(activity, signer, challenge, request.action) { valid(request) }
                else -> "failed"
            }
        }, { seed?.fill(0) }) { status -> finish(request, status, seed) }
    }
}

internal class LostKey : Exception()

@TargetApi(30)
private object KeyStoreProbe {
    private const val ALIAS = "com.coinsnug.wallet.bitcoin.key1120.v1"
    private const val STORE = "AndroidKeyStore"
    private const val DOMAIN = "coinsnug/preview/device-key/v1"
    private const val AUTH = KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL

    @Synchronized
    fun open(context: Context, create: Boolean, valid: () -> Boolean): Pair<PrivateKey, PublicKey>? {
        check(context.packageName == "com.coinsnug.wallet.bitcoin")
        val dir = context.noBackupFilesDir
        val stat = Os.lstat(dir.absolutePath)
        check(OsConstants.S_ISDIR(stat.st_mode) && stat.st_uid == Process.myUid())
        val path = File(dir, "key1120.v1").absolutePath
        val store = KeyStore.getInstance(STORE).apply { load(null) }
        val original = readPin(path)
        val present = store.containsAlias(ALIAS)
        if ((original != null) != present) throw LostKey()
        if (!present) {
            // Losing both the demonstration key and its fingerprint must
            // never turn an existing protected record into a fresh setup.
            if (ProtectedRecord.status(context) != "absent") throw LostKey()
            if (!create) return null
            val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setUserAuthenticationRequired(true)
                .setUserAuthenticationParameters(0, AUTH)
                .build()
            val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, STORE)
            generator.initialize(spec)
            if (!valid() || store.containsAlias(ALIAS) || readPin(path) != null) throw LostKey()
            // A creation already committed by Android must be pinned even
            // when the screen closes. It never authorises a proof by itself.
            val pair = generator.generateKeyPair()
            writePin(path, fingerprint(pair.public))
        }
        val privateKey = store.getKey(ALIAS, null) as? PrivateKey ?: throw LostKey()
        val publicKey = store.getCertificate(ALIAS)?.publicKey ?: throw LostKey()
        val pin = readPin(path) ?: throw LostKey()
        if (!MessageDigest.isEqual(pin, fingerprint(publicKey))) throw LostKey()
        val info = KeyFactory.getInstance("EC", STORE).getKeySpec(privateKey, KeyInfo::class.java)
        if (info.keystoreAlias != ALIAS || info.keySize != 256 ||
            info.origin != KeyProperties.ORIGIN_GENERATED || !info.isUserAuthenticationRequired ||
            info.userAuthenticationValidityDurationSeconds > 0 || info.userAuthenticationType != AUTH ||
            info.purposes and KeyProperties.PURPOSE_SIGN == 0) throw LostKey()
        val verifier = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(publicKey.encoded))
        return privateKey to verifier
    }

    // A fixed-format message with a device-generated nonce prevents caller-
    // chosen raw signing. Both checks and the signature stay inside native code.
    @Synchronized
    fun prove(context: Context, signer: Signature, challenge: String, action: String,
              valid: () -> Boolean): String {
        val purpose = when (action) {
            "prove1120" -> ""
            "saveRecord1121", "openRecord1121" -> "\u0000" + action
            else -> return "failed"
        }
        val publicKey = open(context, false, valid)?.second ?: throw LostKey()
        val nonce = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val message = (DOMAIN + "\u0000" + challenge + purpose).toByteArray(Charsets.US_ASCII) + nonce
        val altered = message.clone()
        val i = DOMAIN.length + 1
        altered[i] = (if (challenge[0] == '0') '1' else '0').code.toByte()
        if (!valid()) return "interrupted"
        signer.update(message)
        if (!valid()) return "interrupted"
        val proof = signer.sign()
        fun matches(input: ByteArray) = Signature.getInstance("SHA256withECDSA").run {
            initVerify(publicKey)
            update(input)
            verify(proof)
        }
        if (!matches(message) || matches(altered)) return "failed"
        val latest = open(context, false, valid)?.second ?: throw LostKey()
        if (!MessageDigest.isEqual(publicKey.encoded, latest.encoded)) throw LostKey()
        if (!valid()) return "interrupted"
        if (action == "prove1120") return "proved:" + challenge
        // Key operations share this monitor. A separate method call, even
        // one carrying an earlier proof reply, can never start record I/O.
        return ProtectedRecord.exercise(context, action, challenge, fingerprint(publicKey), valid) {
            val current = open(context, false, valid)?.second ?: throw LostKey()
            if (!MessageDigest.isEqual(publicKey.encoded, current.encoded)) throw LostKey()
        }
    }

    private fun fingerprint(key: PublicKey) = MessageDigest.getInstance("SHA-256").digest(key.encoded)
}

// The two isolated keys share only the fixed-size fingerprint I/O helpers.
private fun validate(stat: StructStat, size: Long) {
    if (!OsConstants.S_ISREG(stat.st_mode) || stat.st_nlink != 1L ||
        stat.st_uid != Process.myUid() || stat.st_size != size) throw LostKey()
}

internal fun readPin(path: String): ByteArray? {
    try {
        validate(Os.lstat(path), 32)
    } catch (e: ErrnoException) {
        if (e.errno == OsConstants.ENOENT) return null
        throw e
    }
    val fd = Os.open(path, OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or
        OsConstants.O_CLOEXEC or OsConstants.O_NONBLOCK, 0)
    try {
        val buffer = ByteArray(32)
        validate(Os.fstat(fd), 32)
        var offset = 0
        while (offset < buffer.size) {
            val n = Os.read(fd, buffer, offset, buffer.size - offset)
            check(n > 0)
            offset += n
        }
        validate(Os.fstat(fd), 32)
        return buffer
    } finally { Os.close(fd) }
}

internal fun writePin(path: String, pin: ByteArray) {
    val mode = OsConstants.O_WRONLY or OsConstants.O_CREAT or OsConstants.O_EXCL or
        OsConstants.O_NOFOLLOW or OsConstants.O_CLOEXEC
    val fd = Os.open(path, mode, 0x180) // 0600
    try {
        validate(Os.fstat(fd), 0)
        var offset = 0
        while (offset < pin.size) {
            val n = Os.write(fd, pin, offset, pin.size - offset)
            check(n > 0)
            offset += n
        }
        Os.fsync(fd)
        validate(Os.fstat(fd), 32)
    } finally { Os.close(fd) }
}
