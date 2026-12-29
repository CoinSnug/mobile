package com.coinsnug.wallet

// Standalone JVM tests. Compile together with AndroidSession.kt,
// WalletRecords.kt and UpdatePolicy.kt. No Android device or wallet needed.
private val address = "bc1qp8eaefs2twc9y5fagtc2d3jm7vtk4u76yudl2k"

private fun testStorePolicy() {
    fun local(enabled: Boolean = true, minimum: Int = 0, installer: String? = null,
              initiator: String? = null, source: UpdatePolicy.Source = UpdatePolicy.Source.UNSPECIFIED,
              owner: String? = null, system: Boolean = false) =
        UpdatePolicy.localReview(enabled, minimum, installer, initiator, source, owner, system)
    check(local())
    check(local(installer = "com.android.shell", initiator = "com.android.shell"))
    check(local(initiator = "com.android.shell"))
    check(!local(enabled = false))
    check(!local(enabled = false, installer = "com.android.shell"))
    check(!local(minimum = 1))
    check(!local(minimum = -1))
    for (name in listOf(UpdatePolicy.STORE, "com.example.store", "com.android.packageinstaller", "")) {
        check(!local(installer = name))
        check(!local(initiator = name))
        check(!local(owner = name))
    }
    // Plain adb install -r on Android 16 can record no installer,
    // com.android.shell as initiator and PACKAGE_SOURCE_OTHER.
    val other = UpdatePolicy.Source.OTHER
    val shell = "com.android.shell"
    check(local(initiator = shell, source = other))
    check(local(installer = shell, initiator = shell, source = other))
    check(!local(source = other))
    check(!local(installer = shell, source = other))
    check(!local(initiator = shell, source = UpdatePolicy.Source.EXTERNAL))
    check(!local(source = UpdatePolicy.Source.EXTERNAL))
    check(!local(enabled = false, initiator = shell, source = other))
    check(!local(minimum = 53, initiator = shell, source = other))
    check(!local(minimum = 54, initiator = shell, source = other))
    check(!local(initiator = shell, source = other, system = true))
    for (name in listOf(UpdatePolicy.STORE, "com.android.packageinstaller", "com.example.store", "")) {
        check(!local(initiator = name, source = other))
        check(!local(installer = name, initiator = shell, source = other))
        check(!local(initiator = shell, source = other, owner = name))
    }
    check(!local(system = true))

    check(UpdatePolicy.PACKAGE == "com.coinsnug.wallet.bitcoin")
    check(UpdatePolicy.URL == "https://play.google.com/store/apps/details?id=com.coinsnug.wallet.bitcoin")
    check(UpdatePolicy.STORE == "com.android.vending")
    val prefix = "coinsnug-android-direct-v1 com.coinsnug.wallet.bitcoin "
    fun direct(record: String) = UpdatePolicy.directMinimum(record.toByteArray())
    check(direct(prefix + "53\n") == 53)
    check(direct(prefix + "54\n") == 54)
    for (bad in listOf("", " ", "-1", "+53", "0", "053", "54.0", "53\n54",
            "2147483648", "2100000001", "play", "53 ", "53\r", "5".repeat(100))) {
        check(runCatching { direct(prefix + bad + "\n") }.isFailure)
    }
    for (bad in listOf(prefix + "53", "<html>53</html>\n", prefix + "53\n\n",
            prefix.replace("bitcoin", "other") + "53\n", prefix + "53\nhttps://example.org")) {
        check(runCatching { direct(bad) }.isFailure)
    }
    val name = UpdatePolicy.PACKAGE
    check(UpdatePolicy.playMinimum(5, 0, name, null) == 5)
    check(UpdatePolicy.playMinimum(5, 0, name, 7) == 7)
    check(UpdatePolicy.playMinimum(5, 7, name, null) == 7)
    check(UpdatePolicy.playMinimum(5, 7, name, 6) == 7)
    check(UpdatePolicy.playMinimum(8, 7, name, null) == 8)
    fun rejected(installed: Int = 5, previous: Int = 0, pkg: String? = name, offered: Int? = null) {
        val error = runCatching { UpdatePolicy.playMinimum(installed, previous, pkg, offered) }.exceptionOrNull()
        check(error is IllegalArgumentException)
    }
    rejected(installed = 0)
    rejected(previous = -1)
    rejected(pkg = null)
    rejected(pkg = "com.example.wallet")
    for (version in listOf(-1, 0, 4, 5)) rejected(offered = version)
}

private fun testVisit() {
    val session = AndroidSession()
    check(!session.permitsPayment(null, 0L))
    check(!session.permitsBackupReview(null))
    session.opened()
    val visit = checkNotNull(session.visit)
    val methods = listOf("checkForUpdate", "allowUnlisted", "openUpdate",
        "notificationSettings", "openNotificationSettings")
    check(!visit.allows("setNotificationSettings", emptyMap<String, Any>()))
    check(visit.address == null)
    check(!session.permitsBackupReview(visit))
    for (method in methods) check(!visit.allows(method, null))
    check(!visit.allows("pending", null))
    check(!visit.allows("pending", ""))
    check(visit.allows("pending", address))
    check(session.permitsBackupReview(visit))
    check(!session.permitsPayment(visit, 0L))
    for (method in methods) {
        check(visit.allows(method, null))
        check(!visit.allows(method, UpdatePolicy.URL))
        check(!visit.allows(method, true))
    }
    check(visit.address == address)
    check(!visit.allows("setNotificationSettings", address))
    check(!visit.allows("setNotificationSettings", null))
    for (flags in 0..63) {
        for (currency in 0..2) {
            val bits = AndroidSession.display(flags, currency)
            check(visit.allows("setPreferences", bits) && visit.allows("setPreferences", bits.toLong()))
            check(bits and 63 == flags && bits ushr 6 == currency)
        }
    }
    check(AndroidSession.display(65, 1) == 65)
    check(AndroidSession.display(0, 20) == 0)
    check(AndroidSession.display(100, 20) == 1)
    for (value in listOf(-1, 192, 255, Long.MAX_VALUE, 2.5, "USD", true, null))
        check(!visit.allows("setPreferences", value))
    check(visit.recentTip(10L) == null)
    check(runCatching { visit.setTip(839_999, 10L) }.isFailure)
    visit.setTip(950_000, 10L)
    check(visit.recentTip(9L) == null)
    check(visit.recentTip(90_009L) == 950_000)
    check(visit.recentTip(90_010L) == null)
    visit.clearTip()
    check(visit.recentTip(10L) == null)
    val grant = visit.store
    check(!grant.allowUnlisted(10L))
    check(!session.permitsPayment(visit, 10L))
    grant.record(StoreStatus.UNLISTED, 10L)
    check(!session.permitsPayment(visit, 10L))
    check(!grant.allowUnlisted(60_010L))
    check(!grant.allowUnlisted(60_009L))
    grant.record(StoreStatus.UNLISTED, 10L)
    check(grant.allowUnlisted(60_009L))
    check(!grant.allowUnlisted(60_009L))
    check(!session.permitsPayment(visit, 60_008L))
    check(session.permitsPayment(visit, 60_009L))
    check(session.permitsPayment(visit, 960_008L))
    check(!session.permitsPayment(visit, 960_009L))
    for (status in listOf(StoreStatus.UNAVAILABLE, StoreStatus.REQUIRED)) {
        grant.record(StoreStatus.OK, 1L)
        check(session.permitsPayment(visit, 900_000L))
        check(!session.permitsPayment(visit, 900_001L))
        grant.record(status, 2L)
        check(grant.needsUpdate() == (status == StoreStatus.REQUIRED))
        check(!session.permitsPayment(visit, 2L))
        check(!grant.allowUnlisted(2L))
    }
    grant.record(StoreStatus.OK, 0L)
    session.close()
    check(!session.permitsBackupReview(visit))
    check(!session.permitsPayment(visit, 1L))
    session.opened()
    val reopened = checkNotNull(session.visit)
    check(!session.permitsBackupReview(reopened))
    check(reopened.allows("pending", address))
    check(!session.permitsBackupReview(visit))
    check(session.permitsBackupReview(reopened))
    check(!session.permitsPayment(visit, 1L))
    check(!session.permitsPayment(reopened, 1L))
    reopened.store.record(StoreStatus.OK, 2L)
    check(!session.permitsPayment(visit, 3L))
    check(session.permitsPayment(reopened, 3L))
}

private fun testPendingJournal() {
    val tx = "a".repeat(64)
    val input = "b".repeat(64)
    val other = "c".repeat(64)
    val nonce = "d".repeat(32)
    val base = "\"$tx\",2,{\"$input:0\":10000},5400,400,4600,false"
    val recipient = "$base,\"$address\""
    val row = "$recipient,1231006505000"
    fun valid(value: String) = WalletRecords.journal(value)
    check(valid(""))
    check(valid("[[\"$tx\",null,{},0,0,0,false]]"))
    check(valid("[[$base]]"))
    check(valid("[[$recipient]]"))
    check(valid("[[$row]]"))
    check(valid("[[$recipient,253402300799999]]"))
    check(valid("[[${row.replace("false", "true")}]]"))
    for (phase in listOf("prepare-v1", "dispatch-v1")) {
        val prefix = "[\"$phase\",\"$nonce\",\"$tx\","
        check(valid("$prefix[[$row]]]"))
        check(!valid("$prefix[[$row,1]]]"))
        check(!valid("$prefix[[${row.replace("false", "true")}]]]"))
    }
    for (bad in listOf("1231006504999", "253402300800000", "-1", "0", "null", "true",
                       "\"1231006505000\"", "01231006505000", "1231006505000.0", "1231006505000,1")) {
        check(!valid("[[$recipient,$bad]]"))
    }
    check(!valid("[[$base,1231006505000]]"))
    check(!valid("[[$row],[$row]]"))
    check(!valid("[[$row],[${row.replace(tx, other)}]]"))
    check(!valid("[[${row.replace(tx, "0".repeat(64))}]]"))
    check(!valid("[[${row.replace("4600", "4601")}]]"))
    check(!valid("[[$row]] "))
}

fun main() {
    testStorePolicy()
    testVisit()
    testPendingJournal()
    println("Android update policy, authenticated visit and pending journal checks passed.")
}
