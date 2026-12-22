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
