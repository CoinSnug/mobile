import Foundation
import XCTest
@testable import Runner

final class StateTests: XCTestCase {
    private let owner = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
    private let other = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
    private let txid = String(repeating: "a", count: 64)
    private let source = String(repeating: "b", count: 64)
    private let time: Int64 = 1_800_000_000_000
    private let history = "[950000,false,[]]"

    private var row: String {
        "[\"\(txid)\",2,{\"\(source):0\":1500},1000,100,500,false]"
    }

    private func attempt(_ phase: String, _ digit: String = "1") -> String {
        let nonce = String(repeating: digit, count: 32)
        return "[\"\(phase)-v1\",\"\(nonce)\",\"\(txid)\",[\(row)]]"
    }

    private func roundTrip(_ state: WalletState) throws -> WalletState {
        let bytes = try JSONEncoder().encode(state)
        return try JSONDecoder().decode(WalletState.self, from: bytes)
    }

    private func bound() throws -> WalletState {
        var state = WalletState()
        XCTAssertEqual(try state.invoke("pending", owner) as? String, "")
        XCTAssertEqual(state.address, owner)
        return state
    }

    func testLockedProbeDoesNotBindOrExposeHistory() throws {
        var s = try roundTrip(WalletState())
        XCTAssertFalse(s.hasPending)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "")
        XCTAssertNil(s.address)
        XCTAssertThrowsError(try s.invoke("readBalance", owner))
        XCTAssertThrowsError(try s.invoke("replacePending", [owner, "", ""]))
        XCTAssertThrowsError(try s.invoke("pending", owner.uppercased()))
        XCTAssertThrowsError(try s.invoke("pending", owner + "\n"))
        XCTAssertNil(s.address)

        s = try bound()
        let staged = attempt("prepare")
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", staged]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertTrue(s.hasPending)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertEqual(try s.invoke("pending", NSNull()) as? String, "pending")
        XCTAssertEqual(try s.invoke("pending", owner) as? String, staged)
        XCTAssertNil(try s.invoke("pendingRate", txid))
        XCTAssertThrowsError(try s.invoke("pending", other))
        XCTAssertThrowsError(try s.invoke("replacePending", [other, staged, ""]))
        XCTAssertEqual(try s.invoke("pending", owner) as? String, staged)
    }

    func testCompareAndReplaceProtectsDispatchAndFreshAttempts() throws {
        var s = try bound()
        let staged = attempt("prepare")
        let sent = attempt("dispatch")
        let fresh = attempt("prepare", "2")
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", staged]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, staged, sent]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("replacePending", [owner, staged, ""]) as? Bool, false)
        XCTAssertEqual(try s.invoke("pending", owner) as? String, sent)
        XCTAssertEqual(try s.invoke("replacePending", [owner, sent, ""]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", fresh]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, staged, sent]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replacePending", [owner, sent, ""]) as? Bool, false)
        XCTAssertEqual(try s.invoke("pending", owner) as? String, fresh)
        XCTAssertEqual(try s.invoke("replacePending", [owner, fresh, ""]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertFalse(s.hasPending)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "")
    }

    func testTwoIndependentPaymentsAndDisplayUpdatesRemainSeparate() throws {
        var s = try bound()
        let one = row.replacingOccurrences(of: "false", with: "true")
        let two = row.replacingOccurrences(of: txid, with: String(repeating: "c", count: 64))
            .replacingOccurrences(of: ":0", with: ":1")
        let both = "[\(one),\(two)]"
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", both]) as? Bool, true)
        XCTAssertNil(try s.invoke("readBalance", owner))
        let maximum: Int64 = 2_100_000_000_000_000
        let values: [Any] = [owner, NSNumber(value: maximum), NSNumber(value: time), history]
        XCTAssertEqual(try s.invoke("writeBalance", values) as? Bool, true)
        s = try roundTrip(s)
        let result = try XCTUnwrap(try s.invoke("readBalance", owner) as? [Any])
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[0] as? Int64, maximum)
        XCTAssertEqual(result[1] as? Int64, time)
        XCTAssertEqual(result[2] as? String, history)
        XCTAssertThrowsError(try s.invoke("readBalance", other))
        XCTAssertThrowsError(try s.invoke("writeBalance", [other, 0, time, history] as [Any]))
        XCTAssertEqual(try s.invoke("pending", owner) as? String, both)
        XCTAssertEqual(try s.invoke("replacePending", [owner, both, "[\(two)]"]) as? Bool, true)
        XCTAssertTrue(s.hasPending)
    }

    func testRetryAddressStaysInsideTheBoundJournal() throws {
        var s = try bound()
        let old = "[\(row)]"
        func record(_ value: String) -> String {
            old.replacingOccurrences(of: "false]", with: "false,\(value)]")
        }
        let saved = record("\"\(other)\"")
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", old]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, old, saved]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertEqual(try s.invoke("pending", owner) as? String, saved)
        XCTAssertThrowsError(try s.invoke("pending", other))
        for bad in ["false", "null", "4", "\"\"", "\"tb1qbad\"", "\"\(other.uppercased())\"", "\"\(other)\",0"] {
            XCTAssertThrowsError(try s.invoke("replacePending", [owner, saved, record(bad)]))
        }
        XCTAssertEqual(try s.invoke("pending", owner) as? String, saved)
        XCTAssertEqual(try s.invoke("replacePending", [owner, saved, ""]) as? Bool, true)
        XCTAssertFalse(s.hasPending)
    }

    func testFirstAttemptTimePreservedInEncryptedStatePayload() throws {
        var s = try bound()
        let old = "[\(row)]"
        let id = String(repeating: "c", count: 64)
        let nonce = String(repeating: "1", count: 32)
        let second = row.replacingOccurrences(of: txid, with: id)
            .replacingOccurrences(of: ":0", with: ":1")
            .replacingOccurrences(of: "false]", with: "false,\"\(other)\",\(time)]")
        let staged = "[\"prepare-v1\",\"\(nonce)\",\"\(id)\",[\(row),\(second)]]"
        let dispatched = staged.replacingOccurrences(of: "prepare-v1", with: "dispatch-v1")
        let settled = second.replacingOccurrences(of: "false", with: "true")
        let accepted = "[\(row),\(settled)]"
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", old]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, old, staged]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("pending", owner) as? String, staged)
        XCTAssertEqual(try s.invoke("replacePending", [owner, staged, dispatched]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("replacePending", [owner, staged, old]) as? Bool, false)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertEqual(try s.invoke("pending", owner) as? String, dispatched)
        XCTAssertEqual(try s.invoke("replacePending", [owner, dispatched, accepted]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("pending", owner) as? String, accepted)

        // The previous build reads the same holds, even if it rewrites the
        // state and discards the new, optional time information.
        let compatible = accepted.replacingOccurrences(of: ",\(time)]", with: "]")
        let bytes = try PropertyListEncoder().encode(s)
        var payload = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: bytes, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(payload["journal"] as? String, compatible)
        XCTAssertEqual(payload["datedJournal"] as? String, accepted)
        XCTAssertEqual(try s.invoke("replacePending", [owner, compatible, ""]) as? Bool, false)
        func decode(_ value: [String: Any]) throws -> WalletState {
            let encoded = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
            return try PropertyListDecoder().decode(WalletState.self, from: encoded)
        }
        var corrupt = payload
        corrupt["journal"] = old
        XCTAssertThrowsError(try decode(corrupt))
        corrupt["journal"] = ""
        XCTAssertThrowsError(try decode(corrupt))
        payload.removeValue(forKey: "datedJournal")
        var earlier = try decode(payload)
        XCTAssertEqual(try earlier.invoke("pending", owner) as? String, compatible)
        XCTAssertTrue(earlier.hasPending)
        XCTAssertEqual(try s.invoke("replacePending", [owner, accepted, ""]) as? Bool, true)
        XCTAssertFalse(try roundTrip(s).hasPending)
    }

    func testMalformedAttemptTimeCannotReplaceOrClearAPriorHold() throws {
        var s = try bound()
        let archived = "[\(row)]"
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", archived]) as? Bool, true)
        func record(_ value: String) -> String {
            archived.replacingOccurrences(of: "false]", with: "false,\"\(other)\",\(value)]")
        }
        for bad in ["true", "null", "\"\(time)\"", "\(time).0", "0", "-1",
                    "1231006504999", "253402300800000", "\(time),\(time)"] {
            XCTAssertThrowsError(try s.invoke("replacePending", [owner, archived, record(bad)]))
        }
        XCTAssertEqual(try s.invoke("pending", owner) as? String, archived)
        XCTAssertTrue(s.hasPending)
    }

    func testInvalidCacheValuesAreNeverCoerced() throws {
        var s = try bound()
        for amount in [true, -1, 0.5, 1.0, 2_100_000_000_000_001, "1", NSNull()] as [Any] {
            XCTAssertThrowsError(try s.invoke("writeBalance", [owner, amount, time, history] as [Any]))
        }
        XCTAssertThrowsError(try s.invoke("writeBalance", [owner, 1, 0, history] as [Any]))
        XCTAssertThrowsError(try s.invoke("writeBalance", [owner, 1, time, ""] as [Any]))
        let oversized = String(repeating: "é", count: 1_000_001)
        XCTAssertThrowsError(try s.invoke("writeBalance", [owner, 0, time, oversized] as [Any]))
        XCTAssertNil(try s.invoke("readBalance", owner))
        XCTAssertEqual(try s.invoke("writeBalance", [owner, 0, time, history] as [Any]) as? Bool, true)
    }

    func testInvalidJournalsCannotReplaceValidOne() throws {
        var s = try bound()
        let active = "[\(row)]"
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", active]) as? Bool, true)
        let overlap = row.replacingOccurrences(of: txid, with: String(repeating: "c", count: 64))
        let invalid = [
            "[]", txid, "[0]", "[\(row),\(row)]", "[\(row),\(overlap)]",
            active.replacingOccurrences(of: "1500", with: "1501"),
            active.replacingOccurrences(of: "false", with: "0"),
            active.replacingOccurrences(of: ":0", with: ":112000"),
            active.replacingOccurrences(of: "1000", with: "-1"),
            active.replacingOccurrences(of: "500,", with: "9223372036854775807,"),
            attempt("unknown"), attempt("prepare", "x"),
            attempt("dispatch").replacingOccurrences(of: "false", with: "true"),
            "[\(String(repeating: "a", count: 524_288))]"
        ]
        for value in invalid {
            XCTAssertThrowsError(try s.invoke("replacePending", [owner, active, value]))
        }
        XCTAssertEqual(try s.invoke("pending", owner) as? String, active)
        XCTAssertThrowsError(try s.invoke("replacePending", [owner, active]))
        XCTAssertThrowsError(try s.invoke("other", nil))
    }

    func testFolioRequiresBoundOwnerAndSurvivesIndependentUpdates() throws {
        var s = WalletState()
        let input: [Any] = [owner, 20240229, 6, 20240229]
        XCTAssertThrowsError(try s.invoke("readFolio", owner))
        XCTAssertThrowsError(try s.invoke("writeFolio", input))
        XCTAssertNil(s.address)
        s = try bound()
        XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [0, 0, 0])
        XCTAssertEqual(try s.invoke("writeFolio", input) as? Bool, true)
        let active = attempt("dispatch")
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", active]) as? Bool, true)
        let values: [Any] = [owner, 700, time, history]
        XCTAssertEqual(try s.invoke("writeBalance", values) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertThrowsError(try s.invoke("readFolio", other))
        XCTAssertThrowsError(try s.invoke("readFolio", nil))
        XCTAssertThrowsError(try s.invoke("writeFolio", [other, 0, 0, 0] as [Any]))
        XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [20240229, 6, 20240229])
        XCTAssertEqual(try s.invoke("writeFolio", [owner, 20240229, 0, 0] as [Any]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [20240229, 0, 0])
        XCTAssertEqual(try s.invoke("pending", owner) as? String, active)
        let cached = try s.invoke("readBalance", owner) as? [Any]
        XCTAssertEqual(cached?.last as? String, history)
    }

    func testFolioValidatesCalendarDatesAndReminderIntervals() throws {
        var s = try bound()
        for months in [3, 6, 12] {
            let input: [Any] = [owner, 0, months, 20000229]
            XCTAssertEqual(try s.invoke("writeFolio", input) as? Bool, true)
        }
        let limits: [Any] = [owner, 20000101, 12, 99991231]
        XCTAssertEqual(try s.invoke("writeFolio", limits) as? Bool, true)
        for invalid in [-1, 19991231, 100000101, 20260229, 21000229, 20260431, 20260001,
                        20261301, 20260300, 20240332, false, 0.0, "20240101", NSNull()] as [Any] {
            XCTAssertThrowsError(try s.invoke("writeFolio", [owner, invalid, 0, 0] as [Any]))
            XCTAssertThrowsError(try s.invoke("writeFolio", [owner, 0, 3, invalid] as [Any]))
        }
        for invalid in [1, 9, 3.0, true, "6", NSNull()] as [Any] {
            XCTAssertThrowsError(try s.invoke("writeFolio", [owner, 0, invalid, 20260903] as [Any]))
        }
        XCTAssertThrowsError(try s.invoke("writeFolio", [owner, 0, 6, 0] as [Any]))
        XCTAssertThrowsError(try s.invoke("writeFolio", [owner, 0, 0, 20260228] as [Any]))
        XCTAssertThrowsError(try s.invoke("writeFolio", [owner, 0, 6] as [Any]))
        XCTAssertThrowsError(try s.invoke("writeFolio", limits + [0]))
        XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [20000101, 12, 99991231])
    }

    func testMissingOrDamagedFolioDoesNotInvalidateWalletOrBypassJournal() throws {
        let active = attempt("dispatch")
        let balance: [String: Any] = ["sats": 700, "milliseconds": time, "history": history]
        let legacy: [String: Any] = ["journal": active, "address": owner, "balance": balance]
        func decode(_ obj: [String: Any]) throws -> WalletState {
            let bytes = try PropertyListSerialization.data(fromPropertyList: obj, format: .binary, options: 0)
            return try PropertyListDecoder().decode(WalletState.self, from: bytes)
        }
        var s = try decode(legacy)
        XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [0, 0, 0])
        let malformed: [Any] = ["wrong", ["checked": 20240229], ["checked": 20260229, "months": 0, "anchor": 0],
                                ["checked": 0, "months": 7, "anchor": 20260101]]
        for invalid in malformed {
            var record = legacy
            record["folio"] = invalid
            s = try decode(record)
            XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [0, 0, 0])
            XCTAssertEqual(try s.invoke("pending", owner) as? String, active)
            let cached = try s.invoke("readBalance", owner) as? [Any]
            XCTAssertEqual(cached?.last as? String, history)
            record["journal"] = "corrupt"
            XCTAssertThrowsError(try decode(record))
        }
        s = try decode(["journal": "", "folio": ["checked": 20261210, "months": 0, "anchor": 0]])
        XCTAssertEqual(try s.invoke("pending", owner) as? String, "")
        XCTAssertEqual(try s.invoke("readFolio", owner) as? [Int64], [0, 0, 0])
    }

    func testPreferenceBitsPreserveLegacyValuesAndRequireIntegers() {
        for n in 0...63 {
            XCTAssertEqual(WalletState.displayOptions(NSNumber(value: n)), n)
        }
        for bad in [-1, 64, Int64.max, true, false, 1.0, "2", NSNull()] as [Any] {
            XCTAssertNil(WalletState.displayOptions(bad))
        }
        XCTAssertNil(WalletState.displayOptions(nil))
    }

    func testCurrencyPreferencePreservesAllLegacyFlags() throws {
        XCTAssertEqual(WalletState.preferenceBits(display: nil, currency: nil), 0)
        XCTAssertEqual(WalletState.preferenceBits(display: "bad", currency: "CAD"), 1)
        XCTAssertEqual(WalletState.preferenceBits(display: 5, currency: true), 5)
        for flags in 0...63 {
            XCTAssertEqual(WalletState.preferenceBits(display: flags, currency: nil), flags)
            for (code, iso) in ["USD", "AUD", "EUR"].enumerated() {
                let packed = WalletState.preferenceBits(display: flags, currency: iso)
                XCTAssertEqual(packed, flags | (code << 6))
                let stored = try XCTUnwrap(WalletState.splitPreferences(NSNumber(value: packed)))
                XCTAssertEqual(stored.display, flags)
                XCTAssertEqual(stored.currency, iso)
            }
        }
        for bad in [-1, 192, 255, Int64.max, true, false, 64.0, "128", NSNull()] as [Any] {
            XCTAssertNil(WalletState.splitPreferences(bad))
        }
        XCTAssertNil(WalletState.splitPreferences(nil))
    }

    func testCorruptStoredJournalNeverBecomesEmpty() throws {
        for record in ["{}", "{\"journal\":\"[]\"}", "{\"journal\":\"not a payment\"}"] {
            XCTAssertThrowsError(try JSONDecoder().decode(WalletState.self, from: Data(record.utf8)))
        }
        var s = try bound()
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", attempt("dispatch")]) as? Bool, true)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        object.removeValue(forKey: "address")
        let unbound = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(WalletState.self, from: unbound))
    }
}
