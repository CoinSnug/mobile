import Foundation
import XCTest
@testable import Runner

// Each test has its own temporary directory and ephemeral keys. No access to
// the app's real Keychain service, protected files, user accounts or network.
private final class TestWalletKeys: WalletKeys {
    var data: [String: Data] = [:]
    var denyAdd: Purpose?
    var denyRead: Purpose?
    var denyRemove: Purpose?
    var shortRead: Purpose?

    private func name(_ id: UUID, _ purpose: Purpose) -> String {
        id.uuidString + "." + purpose.rawValue
    }

    func add(_ id: UUID, _ purpose: Purpose, _ value: Data) throws {
        let entry = name(id, purpose)
        guard denyAdd != purpose, data[entry] == nil else { throw VaultFailure.unavailable }
        data[entry] = value
    }

    func read(_ id: UUID, _ purpose: Purpose) throws -> Data {
        guard denyRead != purpose, let value = data[name(id, purpose)] else {
            throw VaultFailure.unavailable
        }
        return shortRead == purpose ? Data(value.prefix(31)) : value
    }

    func remove(_ id: UUID, _ purpose: Purpose) throws {
        guard denyRemove != purpose else { throw VaultFailure.unavailable }
        data.removeValue(forKey: name(id, purpose))
    }
}

final class ArchiveTests: XCTestCase {
    private let keys = TestWalletKeys()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var current: URL { root.appendingPathComponent("wallet.v1") }
    private var removed: URL { root.appendingPathComponent("deleting.v1") }
    private var archive: WalletArchive { WalletArchive(root: root, keys: keys) }
    private let sample = Data((0..<32).map { UInt8($0) })
    private let owner = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
    private let activity = "[950000,false,[]]"
    private var pending: String {
        let id = String(repeating: "a", count: 64)
        let spent = String(repeating: "b", count: 64)
        return "[[\"\(id)\",2,{\"\(spent):0\":1500},1000,100,500,false]]"
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
    }

    private func bind(_ id: UUID) throws {
        let reply = try archive.local(id, method: "pending", args: owner, valid: { true })
        XCTAssertEqual(reply as? String, "")
    }

    private typealias Token = [String: String]
    private let contract = "0x" + String(repeating: "1", count: 40)
    private let mint = "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v"
    private let issuer = "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh"

    private func token(_ network: String, _ address: String, _ symbol: String, _ currency: String = "") -> Token {
        ["network": network, "address": address, "symbol": symbol, "currency": currency]
    }

    private func tokenFile(_ id: UUID) -> URL {
        root.appendingPathComponent("tokens-\(id.uuidString).v1")
    }

    private func readTokens(_ id: UUID) throws -> [Token] {
        let value = try archive.local(id, method: "readTokens", args: owner, valid: { true })
        return try XCTUnwrap(value as? [Token])
    }

    private func writeTokens(_ id: UUID, _ before: [Token], _ next: [Token],
                             valid: () -> Bool = { true }) throws -> Bool {
        let args: [String: Any] = ["owner": owner, "before": before, "tokens": next]
        let value = try archive.local(id, method: "writeTokens", args: args, valid: valid)
        return try XCTUnwrap(value as? Bool)
    }

    #if os(iOS)
    private func assertOptionalFile(at url: URL, line: UInt = #line) throws {
        try assertFileProtection(.complete, at: url, line: line)
        let flags = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(flags.isExcludedFromBackup, true, line: line)
    }
    #endif

    private func activityFile(_ id: UUID) -> URL {
        root.appendingPathComponent("activity-\(id.uuidString).v1")
    }

    private func readActivity(_ id: UUID, valid: () -> Bool = { true }) throws -> String {
        let value = try archive.local(id, method: "readActivity", args: owner, valid: valid)
        return try XCTUnwrap(value as? String)
    }

    private func writeActivity(_ id: UUID, _ data: String, valid: () -> Bool = { true }) throws -> Bool {
        let args: NSDictionary = ["owner": owner as NSString, "data": data as NSString]
        let value = try archive.local(id, method: "writeActivity", args: args, valid: valid)
        return try XCTUnwrap(value as? Bool)
    }

    func testActivityCacheIsEncryptedSeparateAndIdempotent() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let original = try Data(contentsOf: current)
        let file = activityFile(id)
        let data = #"{"version":1,"SOL":[{"id":"synthetic-signature-12345","time":12345}]}"#
        keys.denyRead = .approval
        XCTAssertEqual(try readActivity(id), "")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(try writeActivity(id, data))
        let bytes = try Data(contentsOf: file)
        XCTAssertNil(bytes.range(of: Data("synthetic-signature-12345".utf8)))
        XCTAssertNil(bytes.range(of: Data(owner.utf8)))
        XCTAssertEqual(try readActivity(id), data)
        XCTAssertTrue(try writeActivity(id, data))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        #if os(iOS)
        try assertOptionalFile(at: file)
        #endif
        XCTAssertTrue(try writeActivity(id, activity))
        XCTAssertEqual(try readActivity(id), activity)
        #if os(iOS)
        try assertOptionalFile(at: file)
        #endif
        XCTAssertEqual(try Data(contentsOf: current), original)
        XCTAssertEqual(try archive.status(), id)
        keys.denyRead = nil
        XCTAssertEqual(try archive.open(id), sample)
    }

    func testActivityRequiresBoundOwnerAndLiveSessionBeforeReadAndCommit() throws {
        let id = try archive.create(sample, valid: { true })
        XCTAssertThrowsError(try readActivity(id))
        XCTAssertThrowsError(try writeActivity(id, activity))
        try bind(id)
        XCTAssertThrowsError(try readActivity(UUID()))
        XCTAssertThrowsError(try archive.local(id, method: "readActivity", args: owner + " ", valid: { true }))
        for bad in [["owner": owner, "data": NSNull()], ["owner": owner, "data": activity, "extra": true],
                    ["owner": owner + " ", "data": activity], ["owner": owner]] as [[String: Any]] {
            XCTAssertThrowsError(try archive.local(id, method: "writeActivity", args: bad, valid: { true }))
        }
        XCTAssertTrue(try writeActivity(id, activity))
        for gate in 1...3 {
            var calls = 0
            XCTAssertThrowsError(try writeActivity(id, "[]") {
                calls += 1
                return calls != gate
            })
            XCTAssertEqual(try readActivity(id), activity)
        }
        var checks = 0
        XCTAssertThrowsError(try readActivity(id) {
            checks += 1
            return checks == 1
        })
        keys.denyRead = .display
        XCTAssertThrowsError(try readActivity(id, valid: { false })) { error in
            guard case VaultFailure.cancelled = error else { return XCTFail("Read keys before checking session") }
        }
    }

    func testActivityCacheBoundsUTF8AndRequiresJSON() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let full = "[\"" + String(repeating: "é", count: 999_998) + "\"]"
        XCTAssertEqual(full.utf8.count, 2_000_000)
        XCTAssertTrue(try writeActivity(id, full))
        for invalid in ["", "text", "true", "{", full + " "] {
            XCTAssertThrowsError(try writeActivity(id, invalid))
        }
        XCTAssertEqual(try readActivity(id), full)
    }

    func testDamagedActivityDoesNotAffectWalletTokensOrHoldsAndCanRefresh() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let file = activityFile(id)
        let list = [token("sol", mint, "USDC")]
        XCTAssertTrue(try writeTokens(id, [], list))
        _ = try archive.local(id, method: "replacePending", args: [owner, "", pending], valid: { true })
        let original = try Data(contentsOf: current)
        XCTAssertTrue(try writeActivity(id, activity))
        var damaged = try Data(contentsOf: file)
        damaged[damaged.startIndex] ^= 1
        for data in [damaged, Data(), Data(repeating: 0, count: 2_000_029), try Data(contentsOf: tokenFile(id))] {
            try data.write(to: file)
            XCTAssertThrowsError(try readActivity(id))
            XCTAssertEqual(try archive.status(), id)
            XCTAssertEqual(try archive.open(id), sample)
            XCTAssertEqual(try readTokens(id), list)
            XCTAssertTrue(try writeActivity(id, activity))
            XCTAssertEqual(try readActivity(id), activity)
        }
        XCTAssertThrowsError(try archive.delete(id, valid: { true }))
        XCTAssertEqual(try Data(contentsOf: current), original)
        XCTAssertEqual(try readActivity(id), activity)
    }

    func testActivityDeletionResumesAndCiphertextCannotFollowWalletReplacement() throws {
        let first = try archive.create(sample, valid: { true })
        try bind(first)
        XCTAssertTrue(try writeActivity(first, activity))
        let bytes = try Data(contentsOf: activityFile(first))
        try FileManager.default.moveItem(at: current, to: removed)
        XCTAssertNil(try archive.status())
        XCTAssertFalse(FileManager.default.fileExists(atPath: activityFile(first).path))
        let second = try archive.create(sample, valid: { true })
        try bind(second)
        XCTAssertEqual(try readActivity(second), "")
        XCTAssertThrowsError(try writeActivity(first, activity))
        try bytes.write(to: activityFile(second))
        XCTAssertThrowsError(try readActivity(second))
        try archive.delete(second, valid: { true })
        XCTAssertNil(try archive.status())
        XCTAssertFalse(FileManager.default.fileExists(atPath: activityFile(second).path))
    }

    func testTokenListIsEncryptedIndependentlyAndSurvivesReopen() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let original = try Data(contentsOf: current)
        let file = tokenFile(id)
        let records = [token("eth", contract, "EXAMPLE.1"), token("sol", mint, "USDC"),
                       token("bnb", contract, "EXAMPLE.1"), token("xrp", issuer, "USD", "USD")]
        keys.denyRead = .approval
        XCTAssertEqual(try readTokens(id), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        // Flutter's standard method codec supplies Foundation containers.
        let args: NSDictionary = ["owner": owner as NSString, "before": NSArray(), "tokens": records as NSArray]
        let reply = try archive.local(id, method: "writeTokens", args: args, valid: { true })
        XCTAssertEqual(reply as? Bool, true)
        #if os(iOS)
        try assertOptionalFile(at: file)
        #endif
        XCTAssertEqual(try Data(contentsOf: current), original)
        XCTAssertEqual(try archive.status(), id)
        XCTAssertEqual(try readTokens(id), records)
        let stored = try Data(contentsOf: file)
        for text in [owner, mint, issuer, contract, "EXAMPLE.1"] {
            XCTAssertNil(stored.range(of: Data(text.utf8)))
        }
        let swapped = Array(records.reversed())
        XCTAssertFalse(try writeTokens(id, swapped, []))
        XCTAssertFalse(try writeTokens(id, [], [records[0]]))
        XCTAssertEqual(try Data(contentsOf: file), stored)
        XCTAssertTrue(try writeTokens(id, records, swapped))
        XCTAssertEqual(try readTokens(id), swapped)
        #if os(iOS)
        // The atomic replacement must carry the same protections as the first write.
        try assertOptionalFile(at: file)
        #endif
        let folio: [Any] = [owner, 20261216, 6, 20261216]
        XCTAssertEqual(try archive.local(id, method: "writeFolio", args: folio, valid: { true }) as? Bool, true)
        XCTAssertEqual(try readTokens(id), swapped)
        XCTAssertTrue(try writeTokens(id, swapped, []))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try readTokens(id), [])
        keys.denyRead = nil
        XCTAssertEqual(try archive.open(id), sample)
    }

    func testTokensRequireCurrentWalletOwnerAndLiveSessionAtCommit() throws {
        let id = try archive.create(sample, valid: { true })
        let list = [token("sol", mint, "USDC")]
        XCTAssertThrowsError(try readTokens(id))
        XCTAssertThrowsError(try writeTokens(id, [], list))
        try bind(id)
        XCTAssertThrowsError(try archive.local(id, method: "readTokens", args: nil, valid: { true }))
        XCTAssertThrowsError(try archive.local(id, method: "readTokens", args: owner, valid: { false }))
        XCTAssertThrowsError(try archive.local(id, method: "readTokens", args: owner + " ", valid: { true }))
        XCTAssertThrowsError(try writeTokens(UUID(), [], list))
        for bad: [String: Any] in [
            ["owner": owner + " ", "before": [], "tokens": list],
            ["owner": owner, "tokens": list],
            ["owner": owner, "before": NSNull(), "tokens": list],
            ["owner": owner, "before": [], "tokens": list, "secret": "extra"],
            ["owner": owner, "before": [], "tokens": [["network": 1]]]
        ] {
            XCTAssertThrowsError(try archive.local(id, method: "writeTokens", args: bad, valid: { true }))
        }
        var checks = 0
        XCTAssertThrowsError(try writeTokens(id, [], list) {
            checks += 1
            return checks < 3
        })
        XCTAssertEqual(try readTokens(id), [])
        XCTAssertTrue(try writeTokens(id, [], list))
        XCTAssertThrowsError(try writeTokens(id, list, [], valid: { false }))
        XCTAssertEqual(try readTokens(id), list)
    }

    func testRejectsMalformedTokenRecordsAndPredecessors() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let good = token("eth", contract, "A")
        var extra = good
        extra["decimals"] = "18"
        var missing = good
        missing.removeValue(forKey: "currency")
        let invalid = [
            extra, missing, token("ETH", contract, "A"), token("btc", contract, "A"),
            token("eth", contract + "\n", "A"), token("bnb", "0x" + String(repeating: "0", count: 40), "A"),
            token("eth", "0xdAC17F958D2ee523a2206206994597C13D831ec7", "USDT"),
            token("bnb", contract, "A", "USD"), token("sol", mint, "A", "USD"),
            token("sol", String(repeating: "1", count: 32), "A"), token("sol", "1" + mint, "A"),
            token("sol", String(repeating: "z", count: 44), "A"), token("sol", "0" + mint.dropFirst(), "A"),
            token("xrp", issuer, "A"), token("xrp", issuer, "A", "XRP"), token("xrp", issuer, "A", "A! "),
            token("xrp", issuer, "A", "DOLLAR"), token("xrp", issuer, "A", String(repeating: "0", count: 40)),
            token("xrp", issuer, "A", "0000000000000000000000005852500000000000"),
            token("xrp", issuer.dropLast() + "a", "A", "USD")
        ] + ["", "._-", "123456789ABCD", "BTC\n", " USDT", "A/B", "é"].map { token("eth", contract, $0) }
        for item in invalid {
            XCTAssertThrowsError(try writeTokens(id, [], [item]), "\(item)")
            XCTAssertThrowsError(try writeTokens(id, [item], [good]))
        }
        XCTAssertEqual(try readTokens(id), [])
    }

    func testTokenIdentitiesRespectNetworkCurrencyCaseAndEncoding() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let address = String(repeating: "ab", count: 20)
        let usd = token("xrp", issuer, "USD", "USD")
        let longCode = "524C555344000000000000000000000000000000"
        let issued = token("xrp", issuer, "RLUSD", longCode)
        let base = [token("eth", "0x" + address, "A"), token("bnb", "0x" + address, "A"),
                    token("sol", mint, "A"), usd, token("xrp", issuer, "usd", "usd"),
                    token("xrp", issuer, "X_1", "X!?"), issued]
        XCTAssertTrue(try writeTokens(id, [], base))
        for duplicate in [token("eth", "0x" + address.uppercased(), "B"), token("sol", mint, "B"),
                          token("xrp", issuer, "B", "0000000000000000000000005553440000000000"),
                          token("xrp", issuer, "B", longCode.lowercased()), usd] {
            XCTAssertThrowsError(try writeTokens(id, base, base + [duplicate]))
        }
        XCTAssertEqual(try readTokens(id), base)
    }

    func testTokenCapacityIsBoundedAndDoesNotChangeWalletOrReservations() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        _ = try archive.local(id, method: "replacePending", args: [owner, "", pending], valid: { true })
        let wallet = try Data(contentsOf: current)
        let rows = (0..<33).map { token("eth", "0x" + String(repeating: "1", count: 38)
                                      + String(format: "%02x", $0), "ABC._-123456") }
        let full = Array(rows.prefix(32))
        XCTAssertTrue(try writeTokens(id, [], full))
        XCTAssertThrowsError(try writeTokens(id, full, rows))
        XCTAssertThrowsError(try archive.delete(id, valid: { true }))
        XCTAssertEqual(try Data(contentsOf: current), wallet)
        XCTAssertEqual(try readTokens(id), full)
    }

    func testDamagedTokenFileIsIsolatedFromWalletAccessAndDeletion() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let list = [token("xrp", issuer, "USD", "USD")]
        XCTAssertTrue(try writeTokens(id, [], list))
        let file = tokenFile(id)
        var damaged = try Data(contentsOf: file)
        damaged[damaged.startIndex] ^= 1
        for data in [damaged, Data(), Data(repeating: 0, count: 32769)] {
            try data.write(to: file)
            XCTAssertThrowsError(try readTokens(id))
            XCTAssertThrowsError(try writeTokens(id, [], list))
            XCTAssertEqual(try archive.status(), id)
            XCTAssertEqual(try archive.open(id), sample)
        }
        try archive.delete(id, valid: { true })
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertNil(try archive.status())
    }

    func testTokenCleanupResumesAfterDeletionAndCiphertextCannotFollowAnOwner() throws {
        let first = try archive.create(sample, valid: { true })
        try bind(first)
        XCTAssertTrue(try writeTokens(first, [], [token("sol", mint, "USDC")]))
        let bytes = try Data(contentsOf: tokenFile(first))
        try FileManager.default.moveItem(at: current, to: removed)
        XCTAssertNil(try archive.status())
        XCTAssertFalse(FileManager.default.fileExists(atPath: tokenFile(first).path))
        let second = try archive.create(sample, valid: { true })
        try bind(second)
        XCTAssertEqual(try readTokens(second), [])
        XCTAssertThrowsError(try readTokens(first))
        try bytes.write(to: tokenFile(second))
        XCTAssertThrowsError(try readTokens(second))
        XCTAssertEqual(try archive.open(second), sample)
        try archive.delete(second, valid: { true })
        XCTAssertTrue(keys.data.isEmpty)
    }

    func testCreatePersistAndOpenAcrossInstances() throws {
        XCTAssertNil(try archive.status())
        let id = try archive.create(sample, valid: { true })
        XCTAssertEqual(try archive.status(), id)
        XCTAssertEqual(keys.data.count, 2)
        XCTAssertNotEqual(try keys.read(id, .display), try keys.read(id, .approval))
        try bind(id)
        let values: [Any] = [owner, 6000, Int64(1_800_000_000_000), activity]
        XCTAssertEqual(try archive.local(id, method: "writeBalance", args: values, valid: { true }) as? Bool, true)
        let onDisk = try Data(contentsOf: current)
        for value in [sample, Data(owner.utf8), Data(activity.utf8)] + Array(keys.data.values) {
            XCTAssertNil(onDisk.range(of: value))
        }
        XCTAssertEqual(try archive.open(id), sample)
        let cached = try archive.local(id, method: "readBalance", args: owner, valid: { true })
        let row = try XCTUnwrap(cached as? [Any])
        XCTAssertEqual(row.first as? Int64, 6000)
        XCTAssertEqual(row.last as? String, activity)
    }

    func testFolioIsCommittedWithTheWalletAndClearedOnReplacement() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let input: [Any] = [owner, 20261216, 6, 20261216]
        let before = try Data(contentsOf: current)
        XCTAssertThrowsError(try archive.local(id, method: "writeFolio", args: input, valid: { false }))
        XCTAssertEqual(try Data(contentsOf: current), before)
        XCTAssertEqual(try archive.local(id, method: "writeFolio", args: input, valid: { true }) as? Bool, true)
        let after = try Data(contentsOf: current)
        XCTAssertNotEqual(after, before)
        for field in ["folio", "checked", "anchor", "20261216"] {
            XCTAssertNil(after.range(of: Data(field.utf8)))
        }
        XCTAssertEqual(try archive.open(id), sample)
        let result = try archive.local(id, method: "readFolio", args: owner, valid: { true })
        XCTAssertEqual(result as? [Int64], [20261216, 6, 20261216])
        XCTAssertEqual(try Data(contentsOf: current), after)
        try archive.delete(id, valid: { true })
        let replacement = try archive.create(sample, valid: { true })
        try bind(replacement)
        XCTAssertThrowsError(try archive.local(id, method: "writeFolio", args: input, valid: { true }))
        let fresh = try archive.local(replacement, method: "readFolio", args: owner, valid: { true })
        XCTAssertEqual(fresh as? [Int64], [0, 0, 0])
    }

    func testAllRecoveryLengthsSurviveSaveStateAndReopenWithFullSizeKeys() throws {
        for count in [16, 20, 24, 28, 32] {
            let bytes = Data(sample.prefix(count))
            let id = try archive.create(bytes, valid: { true })
            XCTAssertEqual(keys.data.count, 2)
            XCTAssertTrue(keys.data.values.allSatisfy { $0.count == 32 })
            try bind(id)
            let saved = try Data(contentsOf: current)
            let plist = try PropertyListSerialization.propertyList(from: saved, options: [], format: nil)
            let record = try XCTUnwrap(plist as? [String: Any])
            XCTAssertEqual(record["version"] as? Int, 1)
            XCTAssertEqual((record["secret"] as? Data)?.count, count + 28)
            let reopened = WalletArchive(root: root, keys: keys)
            keys.denyRead = .approval
            XCTAssertEqual(try reopened.status(), id)
            XCTAssertThrowsError(try reopened.open(id))
            XCTAssertThrowsError(try reopened.delete(id, valid: { true }))
            keys.denyRead = nil
            XCTAssertEqual(try reopened.open(id), bytes)
            XCTAssertThrowsError(try reopened.create(sample, valid: { true }))
            XCTAssertEqual(try Data(contentsOf: current), saved)
            try reopened.delete(id, valid: { true })
            XCTAssertTrue(keys.data.isEmpty)
            XCTAssertNil(try reopened.status())
        }
    }

    func testRecoveryRejectsUnsupportedAndUniformInputsBeforeCreatingKeys() throws {
        for count in 0...64 {
            if ![16, 20, 24, 28, 32].contains(count) {
                let bytes = Data((0..<count).map { UInt8($0) })
                XCTAssertThrowsError(try archive.create(bytes, valid: { true }))
            }
            XCTAssertThrowsError(try archive.create(Data(repeating: 7, count: count), valid: { true }))
            XCTAssertTrue(keys.data.isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: current.path))
        }
    }

    func testExistingRecordCannotBeOverwrittenOrAccessedByPreviousSession() throws {
        let first = try archive.create(sample, valid: { true })
        let before = try Data(contentsOf: current)
        let savedKeys = keys.data
        let next = Data(sample.reversed())
        XCTAssertThrowsError(try archive.create(next, valid: { true }))
        XCTAssertEqual(try Data(contentsOf: current), before)
        XCTAssertEqual(savedKeys, keys.data)
        try archive.delete(first, valid: { true })
        XCTAssertTrue(keys.data.isEmpty)
        XCTAssertNil(try archive.status())
        let second = try archive.create(next, valid: { true })
        XCTAssertNotEqual(first, second)
        XCTAssertThrowsError(try archive.open(first))
        XCTAssertThrowsError(try archive.local(first, method: "pending", args: owner, valid: { true }))
        XCTAssertThrowsError(try archive.delete(first, valid: { true }))
        XCTAssertEqual(try archive.open(second), next)
    }

    func testCorruptSecretAndJournalAreNeverTreatedAsEmpty() throws {
        let id = try archive.create(sample, valid: { true })
        let original = try Data(contentsOf: current)
        let object = try PropertyListSerialization.propertyList(from: original, options: [], format: nil)
        for field in ["secret", "state"] {
            var record = try XCTUnwrap(object as? [String: Any])
            var value = try XCTUnwrap(record[field] as? Data)
            value[value.startIndex] ^= 1
            record[field] = value
            let modified = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
            try modified.write(to: current)
            XCTAssertThrowsError(try archive.status())
            XCTAssertThrowsError(try archive.open(id))
            XCTAssertThrowsError(try archive.delete(id, valid: { true }))
            XCTAssertThrowsError(try archive.create(sample, valid: { true }))
            XCTAssertEqual(try Data(contentsOf: current), modified)
        }
        try Data(original.prefix(10)).write(to: current)
        XCTAssertThrowsError(try archive.status())
        XCTAssertEqual(keys.data.count, 2)
    }

    func testInterruptedKeyCreationCleansBothItems() throws {
        keys.denyAdd = .display
        XCTAssertThrowsError(try archive.create(sample, valid: { true }))
        XCTAssertNil(try archive.status())
        XCTAssertTrue(keys.data.isEmpty)
        keys.denyAdd = nil
        keys.shortRead = .display
        XCTAssertThrowsError(try archive.create(sample, valid: { true }))
        XCTAssertNil(try archive.status())
        XCTAssertTrue(keys.data.isEmpty)
    }

    func testKeyAccessErrorsPreserveWalletAndBlockDeletion() throws {
        let id = try archive.create(sample, valid: { true })
        let saved = try Data(contentsOf: current)
        keys.denyRead = .approval
        XCTAssertEqual(try archive.status(), id)
        XCTAssertThrowsError(try archive.open(id))
        XCTAssertThrowsError(try archive.delete(id, valid: { true }))
        keys.denyRead = .display
        XCTAssertThrowsError(try archive.status())
        XCTAssertThrowsError(try archive.open(id))
        XCTAssertThrowsError(try archive.create(sample, valid: { true }))
        XCTAssertEqual(try Data(contentsOf: current), saved)
        keys.denyRead = nil
        XCTAssertEqual(try archive.open(id), sample)
    }

    func testCancellationPreventsPublishingAndMutatingWallet() throws {
        for gate in [1, 2, 3] {
            var count = 0
            XCTAssertThrowsError(try archive.create(sample, valid: {
                count += 1
                return count != gate
            }))
            XCTAssertNil(try archive.status())
            XCTAssertTrue(keys.data.isEmpty, "Keys remaining at gate \(gate)")
        }
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let saved = try Data(contentsOf: current)
        let args = [owner, "", pending]
        XCTAssertThrowsError(try archive.local(id, method: "replacePending", args: args, valid: { false }))
        XCTAssertThrowsError(try archive.delete(id, valid: { false }))
        XCTAssertEqual(try Data(contentsOf: current), saved)
        XCTAssertEqual(try archive.open(id), sample)
    }

    func testNativeJournalIsEncryptedAndDurableOnRestart() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        let eth = "0x" + String(repeating: "12", count: 32)
        let args = [owner, "ETH", "", eth]
        XCTAssertThrowsError(try archive.local(id, method: "replaceNativeHold", args: args, valid: { false }))
        XCTAssertEqual(try archive.local(id, method: "replaceNativeHold", args: args, valid: { true }) as? Bool, true)
        let saved = try Data(contentsOf: current)
        XCTAssertNil(saved.range(of: Data(eth.utf8)))
        let reopened = WalletArchive(root: root, keys: keys)
        XCTAssertEqual(try reopened.local(id, method: "readNativeHolds", args: owner, valid: { true }) as? [String:String], ["ETH": eth])
        XCTAssertThrowsError(try reopened.delete(id, valid: { true })) { error in
            guard case VaultFailure.pending = error else { return XCTFail("Expected a native hold") }
        }
        XCTAssertEqual(try reopened.local(id, method: "replaceNativeHold", args: [owner, "ETH", eth, ""], valid: { true }) as? Bool, true)
        XCTAssertEqual(try reopened.open(id), sample)
        try reopened.delete(id, valid: { true })
        XCTAssertNil(try archive.status())
    }

    func testPendingJournalBlocksDeletionUntilExactSnapshotIsCleared() throws {
        let id = try archive.create(sample, valid: { true })
        try bind(id)
        func write(_ old: String, _ next: String) throws -> Bool? {
            try archive.local(id, method: "replacePending", args: [owner, old, next], valid: { true }) as? Bool
        }
        XCTAssertEqual(try write("", pending), true)
        let saved = try Data(contentsOf: current)
        XCTAssertNil(saved.range(of: Data(pending.utf8)))
        XCTAssertEqual(try archive.local(id, method: "pending", args: nil, valid: { true }) as? String, "pending")
        XCTAssertEqual(try write("", ""), false)
        XCTAssertThrowsError(try archive.delete(id, valid: { true })) { error in
            guard case VaultFailure.pending = error else { return XCTFail("Expected a pending payment") }
        }
        XCTAssertEqual(try Data(contentsOf: current), saved)
        XCTAssertEqual(try write(pending, ""), true)
        try archive.delete(id, valid: { true })
        XCTAssertNil(try archive.status())
    }

    func testRestartCompletesInterruptedDeletionIdempotently() throws {
        let id = try archive.create(sample, valid: { true })
        keys.denyRemove = .display
        XCTAssertThrowsError(try archive.delete(id, valid: { true }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: current.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: removed.path))
        XCTAssertEqual(keys.data.count, 1)
        XCTAssertThrowsError(try archive.status())
        XCTAssertThrowsError(try archive.create(sample, valid: { true }))
        keys.denyRemove = nil
        XCTAssertNil(try archive.status())
        XCTAssertNil(try archive.status())
        XCTAssertTrue(keys.data.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: removed.path))
    }

    func testAmbiguousDeletionMarkerNeverErasesCurrentKeys() throws {
        let id = try archive.create(sample, valid: { true })
        try FileManager.default.copyItem(at: current, to: removed)
        XCTAssertThrowsError(try archive.status())
        XCTAssertThrowsError(try archive.create(sample, valid: { true }))
        XCTAssertEqual(keys.data.count, 2)
        try FileManager.default.removeItem(at: removed)
        XCTAssertEqual(try archive.open(id), sample)
    }
}
