package com.coinsnug.wallet

import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** No input payload. The probe can authenticate only this fixed public marker. */
internal object PreviewSeal {
    private const val GCM = "AES/GCM/NoPadding"
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128
    private val purpose = "com.coinsnug.wallet.bitcoin/identity.v1".toByteArray()
    private val marker = "android-preview-v1".toByteArray()
    val size = IV_BYTES + marker.size + TAG_BITS / 8

    fun seal(key: SecretKey): ByteArray {
        val cipher = Cipher.getInstance(GCM)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val iv = cipher.iv
        check(iv.size == IV_BYTES)
        cipher.updateAAD(purpose)
        return (iv + cipher.doFinal(marker)).also { check(it.size == size) }
    }

    fun matches(key: SecretKey, stored: ByteArray): Boolean {
        if (stored.size != size) return false
        val cipher = Cipher.getInstance(GCM)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, stored, 0, IV_BYTES))
        cipher.updateAAD(purpose)
        return cipher.doFinal(stored, IV_BYTES, stored.size - IV_BYTES).contentEquals(marker)
    }
}
