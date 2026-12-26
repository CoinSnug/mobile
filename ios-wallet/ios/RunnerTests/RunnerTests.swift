import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
    let id = String(repeating: "a", count: 64)
    func testExactTransactionLinks() {
        XCTAssertEqual(WalletRequest.explorer(id)?.absoluteString, "https://mempool.space/tx/" + id)
        for bad in [id + "\n", id + "?x", "https://example.org", id.uppercased(),
                    String(id.dropFirst()), String(repeating: "0", count: 64)] {
            XCTAssertNil(WalletRequest.explorer(bad))
            XCTAssertNil(WalletRequest("openBTC", token: bad))
        }
    }

    func testOnlyFixedWebsiteWithoutArguments() {
        XCTAssertEqual(WalletRequest.externalURL("openWebsite", argument: nil)?.absoluteString,
                       "https://coinsnug.com")
        for unexpected in [id, "https://example.org", "https://coinsnug.com", ""] {
            XCTAssertNil(WalletRequest.externalURL("openWebsite", argument: unexpected))
        }
        XCTAssertNil(WalletRequest.externalURL("openWebsite", argument: NSNull()))
        XCTAssertNil(WalletRequest.externalURL("openWebsite", argument: ["tx": id]))
        XCTAssertNil(WalletRequest.externalURL("openURL", argument: nil))
        XCTAssertNil(WalletRequest.externalURL("openTransaction", argument: nil))
        XCTAssertNil(WalletRequest.externalURL("openTransaction", argument: "https://coinsnug.com"))
        XCTAssertEqual(WalletRequest.externalURL("openTransaction", argument: id),
                       WalletRequest.explorer(id))
    }

    func testApprovalShapeAndEraseInput() throws {
        let fixture = Data(0..<32)
        XCTAssertNil(WalletRequest("openBTC", token: id, input: fixture))
        XCTAssertNil(WalletRequest("sendBTC", token: id, confirmation: "DELETE"))
        XCTAssertNil(WalletRequest("deleteBTC", token: id, confirmation: "delete"))
        XCTAssertNil(WalletRequest("deleteBTC", token: id))
        XCTAssertNil(WalletRequest("saveBTC", token: id, input: Data(repeating: 0, count: 32)))
        XCTAssertNil(WalletRequest("saveBTC", token: id, input: fixture.dropLast()))
        XCTAssertNil(WalletRequest("unknown", token: id))
        XCTAssertNotNil(WalletRequest("deleteBTC", token: id, confirmation: "DELETE"))
        var save = try XCTUnwrap(WalletRequest("saveBTC", token: id, input: fixture))
        XCTAssertEqual(save.input, fixture)
        save.clear()
        XCTAssertNil(save.input)
        XCTAssertNotEqual(WalletRequest.Action.payment.reason, WalletRequest.Action.open.reason)
    }
}

final class StorePolicyTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "CoinSnug.PolicyTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func response(_ version: String, bundle: String = StorePolicy.bundle,
                          id: Int64 = 123456789) throws -> Data {
        let entry: [String: Any] = [
            "version": version, "trackId": id, "bundleId": bundle, "trackViewUrl": "https://example.org"
        ]
        return try JSONSerialization.data(withJSONObject: ["resultCount": 1, "results": [entry]])
    }

    private let empty = Data(#"{"resultCount":0,"results":[]}"#.utf8)

    func testFixedEndpointsAndNumericVersionComparison() throws {
        let prefs = try isolatedDefaults()
        let app = StorePolicy(version: "1.0.9", defaults: prefs)
        XCTAssertEqual(StorePolicy.lookupURL.absoluteString,
                       "https://itunes.apple.com/lookup?bundleId=com.coinsnug.wallet.bitcoin&country=au")
        XCTAssertEqual(app.evaluate(try response("1")), .ok)
        XCTAssertEqual(app.evaluate(try response("1.0.9")), .ok)
        XCTAssertNil(app.updateURL)
        XCTAssertEqual(app.evaluate(try response("1.0.10")), .required)
        XCTAssertEqual(app.updateURL?.absoluteString, "https://apps.apple.com/au/app/id123456789")
    }

    func testPriorRequirementSurvivesOfflineRelaunchAndOlderStoreData() throws {
        let prefs = try isolatedDefaults()
        XCTAssertEqual(StorePolicy(version: "1.1", defaults: prefs).evaluate(try response("1.2")), .required)
        let old = StorePolicy(version: "1.1", defaults: prefs)
        for bad in [nil, empty, Data(), try response("1.0"), try response("1.3", id: 404)] as [Data?] {
            XCTAssertEqual(old.evaluate(bad), .required)
        }
        XCTAssertEqual(old.updateURL?.absoluteString, "https://apps.apple.com/au/app/id123456789")
        let updated = StorePolicy(version: "1.2.0", defaults: prefs)
        XCTAssertNil(updated.updateURL)
        XCTAssertEqual(updated.evaluate(try response("1.1")), .unavailable)
        XCTAssertEqual(updated.evaluate(try response("1.2")), .ok)
    }

    func testOnlyExplicitEmptyBeforeFirstListingCanIssueReviewGrant() throws {
        let prefs = try isolatedDefaults()
        let app = StorePolicy(version: "1.0.48", defaults: prefs)
        XCTAssertEqual(app.evaluate(nil), .unavailable)
        XCTAssertEqual(app.evaluate(Data()), .unavailable)
        XCTAssertEqual(app.evaluate(empty), .unlisted)
        XCTAssertNil(app.updateURL)
        XCTAssertEqual(app.evaluate(try response("1.0.48")), .ok)
        XCTAssertEqual(app.evaluate(empty), .unavailable)
        XCTAssertEqual(app.evaluate(nil), .unavailable)
    }

    func testInvalidLookupAndInstalledVersionsNeverAuthorize() throws {
        let prefs = try isolatedDefaults()
        let app = StorePolicy(version: "1.0", defaults: prefs)
        for invalid in ["", "0", ".1", "1.", "1..0", "1.2.3.4", "-1", "1a", "1.2e3", "1\n", "＋2", "1234567890"] {
            XCTAssertEqual(app.evaluate(try response(invalid)), .unavailable)
            let bad = StorePolicy(version: invalid, defaults: prefs)
            XCTAssertEqual(bad.evaluate(try response("1.2")), .unavailable)
            XCTAssertEqual(bad.evaluate(empty), .unavailable)
        }
        XCTAssertEqual(app.evaluate(try response("1.0", bundle: "com.example.other")), .unavailable)
        XCTAssertEqual(app.evaluate(try response("1.0", id: 0)), .unavailable)
        XCTAssertEqual(app.evaluate(try response("1.0", id: -1)), .unavailable)
        XCTAssertEqual(app.evaluate(Data(#"{"resultCount":1,"results":[]}"#.utf8)), .unavailable)
        XCTAssertEqual(app.evaluate(Data(#"{"resultCount":false,"results":[]}"#.utf8)), .unavailable)
        XCTAssertEqual(app.evaluate(empty + Data(repeating: 32, count: StorePolicy.limit)), .unavailable)
        XCTAssertNil(app.updateURL)
    }

    func testOnlineGrantExpiresAndFailsClosedOnRecheck() {
        let start = DispatchTime.now()
        var grant = StoreGrant()
        XCTAssertFalse(grant.permitsPayment(now: start))
        grant.record(.ok, now: start)
        XCTAssertTrue(grant.permitsPayment(now: start + .seconds(899)))
        XCTAssertFalse(grant.permitsPayment(now: start + .seconds(900)))
        for status in [StorePolicy.Status.unavailable, .required] {
            grant.record(.ok, now: start)
            grant.record(status, now: start)
            XCTAssertFalse(grant.permitsPayment(now: start))
            XCTAssertFalse(grant.allowUnlisted(now: start))
        }
    }

    func testReviewGrantCanBeRedeemedOnceAndExpires() {
        let start = DispatchTime.now()
        var grant = StoreGrant()
        XCTAssertFalse(grant.allowUnlisted(now: start))
        grant.record(.unlisted, now: start)
        XCTAssertFalse(grant.permitsPayment(now: start))
        XCTAssertFalse(grant.allowUnlisted(now: start + .seconds(60)))
        grant.record(.unlisted, now: start)
        XCTAssertTrue(grant.allowUnlisted(now: start + .seconds(30)))
        XCTAssertFalse(grant.allowUnlisted(now: start + .seconds(31)))
        XCTAssertTrue(grant.permitsPayment(now: start + .seconds(929)))
        XCTAssertFalse(grant.permitsPayment(now: start + .seconds(930)))
        grant = StoreGrant()
        XCTAssertFalse(grant.allowUnlisted(now: start))
        XCTAssertFalse(grant.permitsPayment(now: start))
    }
}

final class WatchReaderTests: XCTestCase {
    // Public BIP 84 example, synthetic chain data and no network or vault.
    private let address = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
    private let own = "0014c0cebcd6c3d3ca8c75dc5ec62ebe55330ef910e2"
    private let other = "0014" + String(repeating: "1", count: 40)
    private let genesis = "000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f"
    private let tip = "00000000" + String(repeating: "a", count: 56)
    private let prior = "00000000" + String(repeating: "b", count: 56)
    private typealias Object = [String: Any]

    private func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value) }
    private func id(_ n: Int) -> String { String(format: "%064x", n) }

    private func record(_ n: Int, sent: Bool = false, confirmed: Bool = true,
                        amount: Int = 1000, unrelated: Bool = false) -> Object {
        let input: Object = ["txid": id(sent ? 1 : n + 1000), "vout": 0, "is_coinbase": false,
                             "prevout": ["value": sent ? 1000 : amount + 10, "scriptpubkey": sent ? own : other]]
        let change: Object = ["value": 300, "scriptpubkey": own, "scriptpubkey_address": address]
        let payment: Object = ["value": sent ? 690 : amount, "scriptpubkey": sent || unrelated ? other : own]
        let status: Object = ["confirmed": confirmed, "block_height": sent ? 900000 : 899999,
                              "block_hash": sent ? tip : prior, "block_time": 1749000000]
        return ["txid": id(n), "fee": 10, "status": status, "vin": [input], "vout": sent ? [payment, change] : [payment]]
    }

    private func summary(_ count: Int, spent: Bool = false) throws -> Data {
        try json(["address": address, "chain_stats": ["tx_count": count, "funded_txo_count": count,
                 "funded_txo_sum": spent ? 1300 : count * 1000, "spent_txo_count": spent ? 1 : 0,
                 "spent_txo_sum": spent ? 1000 : 0]])
    }

    private func fresh(_ count: Int, spent: Bool = false) throws -> WatchScan {
        var scan = try XCTUnwrap(WatchScan(address: address))
        for value in [genesis, "900000", tip] {
            XCTAssertFalse(scan.path.contains(address))
            XCTAssertNil(try scan.accept(Data(value.utf8), Data((value + "\r\n").utf8)))
        }
        XCTAssertEqual(scan.path, "address/" + address)
        let data = try summary(count, spent: spent)
        XCTAssertNil(try scan.accept(data, data))
        return scan
    }

    func testWatchAddressAndIdentityChecks() throws {
        XCTAssertTrue(WatchReader.validAddress(address))
        for invalid in [address.uppercased(), address + "/txs", String(address.dropLast()) + "q",
                        "tb" + address.dropFirst(2), "", " " + address] {
            XCTAssertFalse(WatchReader.validAddress(invalid))
        }
        var scan = try XCTUnwrap(WatchScan(address: address))
        XCTAssertThrowsError(try scan.accept(Data(genesis.utf8), Data(tip.utf8)))
        XCTAssertThrowsError(try scan.accept(Data(repeating: 0, count: 67), Data()))
        var empty = try fresh(0)
        let observed = try XCTUnwrap(empty.accept(Data(tip.utf8), Data(tip.utf8)))
        XCTAssertEqual(observed, WatchSnapshot(height: 900000, hash: tip, transactions: [], total: 0))
    }

    func testWatchSendNetsChangeAndFeeAndRechecksTip() throws {
        var scan = try fresh(2, spent: true)
        let page = try json([record(2, sent: true), record(1)])
        XCTAssertNil(try scan.accept(page, page))
        var fork = scan
        XCTAssertThrowsError(try fork.accept(Data(prior.utf8), Data(prior.utf8)))
        let observed = try XCTUnwrap(scan.accept(Data(tip.utf8), Data(tip.utf8)))
        XCTAssertEqual(observed.transactions, [
            WatchTransaction(txid: id(2), height: 900000, hash: tip, net: -700),
            WatchTransaction(txid: id(1), height: 899999, hash: prior, net: 1000)
        ])
    }

    func testWatchRejectsPartialPendingConflictingAndUnrelatedData() throws {
        let good = try json([record(1)])
        var scan = try fresh(1)
        XCTAssertThrowsError(try scan.accept(good, json([record(1, amount: 999)])))
        for invalid in [[], [record(1, confirmed: false)], [record(1, unrelated: true)], [record(1, amount: 999)],
                        [record(1), record(1)]] as [[Object]] {
            var attempt = try fresh(invalid.count == 2 ? 2 : 1)
            let page = try json(invalid)
            XCTAssertThrowsError(try attempt.accept(page, page))
        }
    }

    func testWatchBoundedPagesExposeTotalAndRecheckSummary() throws {
        let all = (1...51).map { record($0) }
        var scan = try fresh(51)
        XCTAssertEqual(scan.path, "address/" + address + "/txs/chain")
        XCTAssertNil(try scan.accept(json(Array(all.prefix(25))), json(Array(all.prefix(50)))))
        XCTAssertEqual(scan.path, "address/" + address + "/txs/chain/" + id(25))
        XCTAssertNil(try scan.accept(json(Array(all[25..<50])), json(Array(all[25...]))))
        var changed = scan
        XCTAssertThrowsError(try changed.accept(summary(52), summary(52)))
        XCTAssertNil(try scan.accept(summary(51), summary(51)))
        let observed = try XCTUnwrap(scan.accept(Data(tip.utf8), Data(tip.utf8)))
        XCTAssertEqual(observed.total, 51)
        XCTAssertEqual(observed.transactions.count, 50)
        XCTAssertEqual(Set(observed.transactions.map { $0.txid }).count, 50)
    }
}

final class WatchProgressTests: XCTestCase {
    private let settings = WatchOptions(enabled: true)
    private let base = 900000
    private let address = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"

    private func id(_ n: Int) -> String { String(format: "%064x", n) }
    private func tx(_ n: Int, _ block: Int, _ value: Int64) -> WatchTransaction {
        WatchTransaction(txid: id(n), height: base + block, hash: id(base + block), net: value)
    }
    private func snapshot(_ extra: Int, _ rows: [WatchTransaction], total: Int? = nil) -> WatchSnapshot {
        WatchSnapshot(height: base + extra, hash: id(base + extra),
                      transactions: rows, total: total ?? rows.count)
    }

    func testWatchDefaultsAndStrictTypes() {
        let choices: [String: Any] = ["enabled": false, "sent": true, "received": true,
                                       "amounts": false, "confirmations": 1]
        XCTAssertEqual(WatchOptions.parse(choices), WatchOptions())
        for (k, v) in [("enabled", 1 as Any), ("sent", "false" as Any), ("confirmations", true as Any),
                       ("confirmations", 2 as Any), ("confirmations", 1.0 as Any), ("address", address as Any)] {
            var bad = choices
            bad[k] = v
            XCTAssertNil(WatchOptions.parse(bad))
        }
        var bad = choices
        bad["sent"] = false
        bad["received"] = false
        XCTAssertNil(WatchOptions.parse(bad))
    }

    func testWatchOnlyAcceptsConfirmedPublicRows() throws {
        let good: [Any] = [id(1), base, id(base), -12345]
        let raw: [Any] = [base, id(base), 1, [good]]
        XCTAssertEqual(WatchSnapshot.foreground(raw), snapshot(0, [tx(1, 0, -12345)]))
        for invalid in [[id(1), NSNull(), NSNull(), -12345], [id(1), base + 1, id(base), 1],
                        [id(1), base, id(99), 1], [id(1), base, id(base), true],
                        [id(1), base, id(base), Int64.max]] as [[Any]] {
            XCTAssertNil(WatchSnapshot.foreground([base, id(base), 1, [invalid]] as [Any]))
        }
        XCTAssertNil(WatchSnapshot.foreground([base, id(base), 2, [good, good]] as [Any]))
    }

    func testInitialHistoryIsSilentThenOnePerConfirmedDirection() throws {
        var progress = WatchProgress()
        let old = tx(1, -3, 1)
        XCTAssertEqual(progress.observe(snapshot(0, [old]), options: settings), [])
        let first = snapshot(1, [tx(2, 1, 987654), tx(3, 1, -500), tx(4, 1, 0), old])
        let notices = try XCTUnwrap(progress.observe(first, options: settings))
        XCTAssertEqual(Set(notices.map { $0.title }), ["Bitcoin received", "Payment confirmed"])
        XCTAssertTrue(notices.allSatisfy { !$0.body.contains("BTC") && !$0.body.contains("987654") })
        XCTAssertEqual(progress.observe(first, options: settings), [])
        var restored = try JSONDecoder().decode(WatchProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertEqual(restored.observe(snapshot(2, [tx(2, 2, 987654), old]), options: settings), [])
        XCTAssertEqual(restored.observe(snapshot(-1, [old]), options: settings), [])
        XCTAssertEqual(restored.observe(first, options: settings), [])
    }

    func testReplacementBlockOnlyAlertsOnNewIDsAfterOptIn() {
        var progress = WatchProgress()
        progress.configure(from: WatchOptions(), to: settings, at: base)
        let old = tx(1, 0, 100)
        XCTAssertEqual(progress.observe(snapshot(1, [tx(2, 1, 3), old]), options: settings)?.count, 1)
        let replacement = WatchTransaction(txid: id(3), height: base + 1, hash: id(700), net: -2)
        let replaced = snapshot(2, [replacement, old])
        XCTAssertEqual(progress.observe(replaced, options: settings)?.map { $0.title }, ["Payment confirmed"])
        XCTAssertEqual(progress.observe(replaced, options: settings), [])
    }

    func testDelayCrossesThresholdOnlyOncePerTransaction() throws {
        for depth in [1, 3, 6] {
            var progress = WatchProgress()
            let options = WatchOptions(enabled: true, confirmations: depth)
            progress.configure(from: WatchOptions(), to: options, at: base)
            let rows = [tx(1, 1, 22), tx(2, 0, 55)]
            for additional in 1...7 {
                let out = try XCTUnwrap(progress.observe(snapshot(additional, rows), options: options))
                XCTAssertEqual(out.count, additional == depth ? 1 : 0)
            }
        }
    }

    func testDisabledDirectionDoesNotReplayOrConsumeEnabledSide() throws {
        var progress = WatchProgress()
        let incoming = WatchOptions(enabled: true, sent: false)
        progress.configure(from: WatchOptions(), to: incoming, at: base)
        let rows = [tx(3, 1, -100), tx(2, 1, 42)]
        XCTAssertEqual(progress.observe(snapshot(1, rows), options: incoming)?.map { $0.title }, ["Bitcoin received"])
        progress.configure(from: incoming, to: settings, at: nil)
        XCTAssertFalse(progress.ready(settings))
        let first = [tx(4, 2, 500)] + rows
        XCTAssertEqual(progress.observe(snapshot(2, first), options: settings)?.map { $0.title }, ["Bitcoin received"])
        XCTAssertTrue(progress.ready(settings))
        let second = [tx(5, 3, -100)] + first
        XCTAssertEqual(progress.observe(snapshot(3, second), options: settings)?.map { $0.title }, ["Payment confirmed"])
    }

    func testWindowGapsWaitForCatchUpAndLargeBatchesGroup() throws {
        var progress = WatchProgress()
        progress.configure(from: WatchOptions(), to: settings, at: base)
        let before = progress
        let rows = (1...51).map { tx($0, 1, 122) }
        XCTAssertNil(progress.observe(snapshot(2, Array(rows.prefix(50)), total: 51), options: settings))
        XCTAssertEqual(progress, before)
        let full = snapshot(2, rows)
        let notices = try XCTUnwrap(progress.observe(full, options: settings))
        XCTAssertEqual(notices.count, 1)
        XCTAssertTrue(notices[0].body.contains("51 transactions"))
        XCTAssertEqual(progress.observe(full, options: settings), [])
    }

    func testAmountsUseSatoshisAndOnlyAppearWhenRequested() {
        let rows = [tx(1, 1, 1), tx(2, 1, -100000000), tx(3, 1, 100100000)]
        let shown = WatchNotice.make(rows, amounts: true)
        XCTAssertEqual(shown.map { $0.body }, ["0.00000001 BTC received.", "1 BTC sent, including fees.",
                                               "1.001 BTC received."])
        XCTAssertTrue(WatchNotice.make(rows, amounts: false).allSatisfy { !$0.body.contains("BTC") })
    }

    func testPublicRecordDoesNotStoreTransactionAmountsOrSecretFields() throws {
        var state = WatchSubscription(owner: UUID(), address: address, options: settings)
        state.progress.configure(from: WatchOptions(), to: settings, at: base)
        _ = state.progress.observe(snapshot(1, [tx(1, 1, 1777123)]), options: settings)
        XCTAssertTrue(state.valid)
        let bytes = try JSONEncoder().encode(state)
        let text = String(decoding: bytes, as: UTF8.self)
        for forbidden in ["1777123", "privateKey", "secret", "balance", "words", "recipient", "journal", "session"] {
            XCTAssertFalse(text.contains(forbidden))
        }
        XCTAssertEqual(try JSONDecoder().decode(WatchSubscription.self, from: bytes), state)
    }

    #if os(iOS)
    private func assertWatchProtection(at url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let raw = attributes[.protectionKey]
        #if targetEnvironment(simulator)
        // A simulator can omit this attribute. A reported value must still match.
        if raw == nil {
            print("Simulator omitted the watch file protection attribute. Verify it on a physical iPhone.")
            return
        }
        #endif
        // Foundation can expose NSFileProtectionKey as a typed value or an NSString.
        let reported = (raw as? FileProtectionType)?.rawValue ?? (raw as? String)
        XCTAssertEqual(reported, FileProtectionType.completeUntilFirstUserAuthentication.rawValue,
                       "Missing, unreadable or incorrect watch file protection")
    }

    func testSeparateFileIsProtectedAndCanBeClearedTwice() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = WatchFile(root: root)
        try file.clear()
        XCTAssertNil(try file.load())
        let url = root.appendingPathComponent("watch.json")
        var subscription = WatchSubscription(owner: UUID(), address: address, options: settings)
        try file.write(subscription)
        XCTAssertEqual(try file.load(), subscription)
        XCTAssertTrue(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try assertWatchProtection(at: url)

        // An atomic replacement creates a new file. Check that write as well.
        subscription.options.confirmations = 3
        try file.write(subscription)
        XCTAssertEqual(try file.load(), subscription)
        XCTAssertTrue(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try assertWatchProtection(at: url)
        try file.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        try file.clear()
        XCTAssertNil(try file.load())
    }
    #endif
}
