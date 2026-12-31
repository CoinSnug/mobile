import Foundation
import XCTest
@testable import Runner

final class StateTests: XCTestCase {
    func testLockFrameRetryRejectsLateAndDuplicateReplies() throws {
        var gate = LockFrameGate()
        XCTAssertNil(gate.begin())
        gate.cover()
        let lost = try XCTUnwrap(gate.begin())
        XCTAssertNil(gate.begin())
        XCTAssertTrue(gate.finish(lost, safe: false))
        XCTAssertTrue(gate.requiredFrame)
        let retry = try XCTUnwrap(gate.begin())
        XCTAssertFalse(gate.finish(lost, safe: true))
        XCTAssertTrue(gate.requiredFrame)
        XCTAssertNil(gate.begin())
        gate.cover()
        let current = try XCTUnwrap(gate.begin())
        XCTAssertFalse(gate.finish(retry, safe: true))
        XCTAssertTrue(gate.requiredFrame)
        XCTAssertTrue(gate.finish(current, safe: true))
        XCTAssertFalse(gate.requiredFrame)
        XCTAssertFalse(gate.finish(current, safe: false))
        XCTAssertNil(gate.begin())
    }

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

    func testNativeReservationsSurviveOtherWritesAndBlockDeletion() throws {
        var s = try bound()
        let hash = "0x" + txid
        let add = [owner, "ETH", "", hash]
        XCTAssertEqual(try s.invoke("replaceNativeHold", add) as? Bool, true)
        XCTAssertEqual(try s.invoke("replaceNativeHold", add) as? Bool, false)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "BNB", "", hash]) as? Bool, true)
        XCTAssertThrowsError(try s.invoke("replaceNativeHold", [other, "BNB", hash, ""]))
        XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, "XRP", "", hash]))
        XCTAssertThrowsError(try s.invoke("readNativeHolds", nil))
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", ""]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertEqual(try s.invoke("pending", owner) as? String, "")
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", hash, ""]) as? Bool, true)
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String:String], ["BNB": hash])
        XCTAssertTrue(s.hasPending)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "BNB", hash, ""]) as? Bool, true)
        XCTAssertFalse(try roundTrip(s).hasPending)
    }

    func testPendingCapsAreAtomicOwnerBoundAndPrivateWhenLocked() throws {
        var s = try bound()
        let hash = "0x" + txid
        let maximum = "115792089237316195423570985008687907853269984665640564039457584007913129639935"
        let caps = [
            "USDT": "\(hash):42001001:1980000000000000000",
            "SOL": String(repeating: "1", count: 88) + ":0",
            "BNB": "\(hash):\(maximum)",
            "XRP": txid.uppercased() + ":5000000"
        ]
        for (symbol, value) in caps {
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, symbol, "", value]) as? Bool, true)
        }
        let encoded = try PropertyListEncoder().encode(s)
        s = try PropertyListDecoder().decode(WalletState.self, from: encoded)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertThrowsError(try s.invoke("readNativeHolds", other))
        XCTAssertThrowsError(try s.invoke("readNativeHolds", nil))
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "", hash + ":0"]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", hash, ""]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", hash + ":42001001:0", ""]) as? Bool, false)
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], caps)
        for (symbol, value) in caps {
            XCTAssertThrowsError(try s.invoke("replaceNativeHold", [other, symbol, value, ""]))
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, symbol, value, ""]) as? Bool, true)
        }
        XCTAssertFalse(try roundTrip(s).hasPending)
    }

    func testRejectInvalidPendingCapsOnBothWriteAndRestore() throws {
        var s = try bound()
        let hash = "0x" + txid
        let overflow = "115792089237316195423570985008687907853269984665640564039457584007913129639936"
        let bad = [
            ("ETH", hash + ":"), ("ETH", hash + ":-1"), ("ETH", hash + ":1:2"),
            ("ETH", hash + ":0 "), ("ETH", hash + ":01"), ("ETH", hash + ":" + overflow),
            ("BNB", hash + ":٠"), ("BNB", hash + ":1e9"), ("SOL", txid + ":9223372036854775808"),
            ("XRP", txid.uppercased() + ":1.0"), ("XRP", txid.uppercased() + ":+2"),
            ("USDT", hash + ":3"), ("USDT", hash + "::4"), ("USDT", hash + ":3:"),
            ("USDT", hash + ":3:-1"), ("USDT", hash + ":9:00"), ("USDT", hash + ":3:4:5"),
            ("USDT", hash + ":0:" + overflow), ("USDT", hash + ":0:" + String(repeating: "1", count: 300))
        ]
        for (symbol, record) in bad {
            XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, symbol, "", record]))
            let damaged: [String: Any] = ["address": owner, "journal": "", "nativeHolds": [symbol: record]]
            let bytes = try JSONSerialization.data(withJSONObject: damaged)
            XCTAssertThrowsError(try JSONDecoder().decode(WalletState.self, from: bytes))
        }
        XCTAssertFalse(try roundTrip(s).hasPending)
    }

    func testLegacyTokenAndEtherShareOnePendingSlot() throws {
        let hash = "0x" + txid
        for (first, second) in [("ETH", "USDT"), ("USDT", "ETH")] {
            var s = try bound()
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, first, "", hash]) as? Bool, true)
            s = try roundTrip(s)
            XCTAssertTrue(s.hasPending)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, second, "", hash]) as? Bool, false)
            XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], [first: hash])
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "BNB", "", hash]) as? Bool, true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, first, hash, ""]) as? Bool, true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, second, "", hash]) as? Bool, true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, second, hash, ""]) as? Bool, true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "BNB", hash, ""]) as? Bool, true)
            XCTAssertFalse(try roundTrip(s).hasPending)
        }
    }

    func testConflictingEthereumReservationsAreRejected() throws {
        let hash = "0x" + txid
        var s = try bound()
        XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, "USDT", "", txid]))
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        archive["nativeHolds"] = ["ETH": hash, "USDT": hash]
        let bytes = try JSONSerialization.data(withJSONObject: archive)
        XCTAssertThrowsError(try JSONDecoder().decode(WalletState.self, from: bytes))
    }

    private func evm(_ id: Int, _ nonce: Int, token: Bool = false) -> String {
        let text = String(id, radix: 16)
        let hash = "0x" + String(repeating: "0", count: 64 - text.count) + text
        return "\(hash):500:\(token ? "700" : "-"):\(nonce):200:10:1800000000"
    }

    private func restoreHolds(_ holds: [String: String]) throws -> WalletState {
        let state: [String: Any] = ["address": owner, "journal": "", "nativeHolds": holds]
        let data = try PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0)
        return try PropertyListDecoder().decode(WalletState.self, from: data)
    }

    func testMixedEthereumQueuesShareIDsAndNoncesButNotWithBNB() throws {
        var s = try bound()
        let a = evm(1, 0), b = evm(2, 1, token: true), c = evm(3, 2)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "", a]) as? Bool, true)
        for bad in [evm(1, 1, token: true), evm(2, 0, token: true)] {
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", "", bad]) as? Bool, false)
            XCTAssertThrowsError(try restoreHolds(["ETH": a, "USDT": bad]))
        }
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", "", b]) as? Bool, true)
        for bad in [evm(1, 3), evm(2, 3), evm(4, 0), evm(4, 1)] {
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", a, a + "|" + bad]) as? Bool, false)
            XCTAssertThrowsError(try restoreHolds(["ETH": a + "|" + bad, "USDT": b]))
        }
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", a, a + "|" + c]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "BNB", "", a]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String],
                       ["ETH": a + "|" + c, "USDT": b, "BNB": a])
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", b, ""]) as? Bool, true)
        XCTAssertTrue(s.hasPending)
    }

    func testNativeQueueCASRejectsReplayChangesReorderingAndBatchOperations() throws {
        let a = evm(1, 1), b = evm(2, 2), c = evm(3, 3), d = evm(4, 4)
        let abc = [a, b, c].joined(separator: "|")
        var s = try restoreHolds(["ETH": abc])
        let changed = a.replacingOccurrences(of: ":500:", with: ":400:")
        for value in ["", a, "\(a)|\(b)|\(c)|\(d)|\(evm(5, 5))", "\(a)|\(d)|\(b)|\(c)",
                      "\(b)|\(a)", "\(changed)|\(b)", "\(changed)|\(b)|\(c)|\(d)", "\(a)|\(b)|\(d)"] {
            XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, "ETH", abc, value]))
        }
        XCTAssertThrowsError(try s.invoke("replaceNativeHold", [other, "ETH", abc, "\(a)|\(c)"]))
        let settle = [owner, "ETH", abc, "\(a)|\(c)"]
        XCTAssertEqual(try s.invoke("replaceNativeHold", settle) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("replaceNativeHold", settle) as? Bool, false)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", abc, abc + "|" + d]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "\(changed)|\(c)", c]) as? Bool, false)
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], ["ETH": "\(a)|\(c)"])
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "\(a)|\(c)", c]) as? Bool, true)
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", c, ""]) as? Bool, true)
        XCTAssertFalse(try roundTrip(s).hasPending)
    }

    func testLegacyReservationsStayIsolatedUntilCleared() throws {
        let hash = "0x" + txid
        for old in [hash, hash + ":0"] {
            var s = try restoreHolds(["ETH": old])
            let token = evm(2, 5, token: true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", old, old + "|" + evm(1, 4)]) as? Bool, false)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", "", token]) as? Bool, false)
            XCTAssertThrowsError(try restoreHolds(["ETH": old, "USDT": token]))
            XCTAssertThrowsError(try restoreHolds(["ETH": evm(1, 4) + "|" + old]))
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", old, ""]) as? Bool, true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "USDT", "", token]) as? Bool, true)
            XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "", old]) as? Bool, false)
        }
        XCTAssertThrowsError(try restoreHolds(["SOL": "\(txid):0|\(source):1:-:-:2:1:1"]))
    }

    func testMalformedNativeRowsCannotBeWrittenOrRestored() throws {
        var s = try bound()
        let h = "0x" + txid, x = txid.uppercased(), valid = evm(1, 1)
        let overflow = "115792089237316195423570985008687907853269984665640564039457584007913129639936"
        let bad = [
            ("ETH", ""), ("ETH", valid + "|"), ("ETH", "|" + valid), ("ETH", valid + "||" + evm(2, 2)),
            ("ETH", "\(h):0:-:-:1:1:1"), ("ETH", "\(h):0:-:9223372036854775808:1:1:1"),
            ("ETH", "\(h):0:-:00:1:1:1"), ("ETH", "\(h):0:-:1:1:0:1"), ("ETH", "\(h):0:-:1:0:1:1"),
            ("ETH", "\(h):0:-:1:1:1:0"), ("ETH", "\(h):0:-:1:1:1:4294967296"),
            ("ETH", "\(h):0:-:1:\(overflow):1:1"), ("ETH", "\(h):0:-:1:1:\(overflow):1"),
            ("ETH", "\(h):0:-:1:1:1:1:2"), ("ETH", "\(h):0:-:1:1:1:1\n"), ("ETH", "\(h):0:-:1:1:1:٠"),
            ("BNB", "\(h):0:1:1:1:1:1"), ("USDT", valid), ("USDT", "\(h):0:01:0:1:1:1"),
            ("USDT", "\(h):0:\(overflow):0:1:1:1"), ("USDT", "\(h):0:0:-1:1:1:1"),
            ("XRP", "\(x):0:-:0:1:1:1"), ("XRP", "\(x):0:-:4294967296:1:1:1"),
            ("XRP", "\(x):0:-:1:9223372036854775808:1:1"), ("XRP", "\(x):0:-:1:1:9223372036854775808:1"),
            ("SOL", "\(txid):0:-:0:1:1:1"), ("SOL", "\(txid):0:-:-:\(Int64.max):1:1"),
            ("SOL", "\(txid):\(Int64.max - 1):-:-:1:1:1"), ("SOL", "\(txid):0:-:-:1:\(Int64.max):1")
        ]
        for (symbol, value) in bad {
            XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, symbol, "", value]))
            XCTAssertThrowsError(try restoreHolds([symbol: value]))
        }
        XCTAssertFalse(s.hasPending)
        XCTAssertThrowsError(try restoreHolds(["XRP": "\(x):0:-:5:1:1:1|\(source.uppercased()):0:-:5:1:1:1"]))
        XCTAssertThrowsError(try restoreHolds(["SOL": "\(txid):0:-:-:1:1:1|\(txid):1:-:-:1:1:2"]))
    }

    func testQueueLimitsAndFiveAssetsAtOnce() throws {
        let maximum = "115792089237316195423570985008687907853269984665640564039457584007913129639935"
        let rows = (1...64).map { n -> String in
            let id = evm(n, n).prefix(66)
            return "\(id):\(maximum):\(maximum):\(Int.max - n + 1):\(maximum):\(maximum):4294967295"
        }
        let full = rows.joined(separator: "|")
        let all = ["ETH": evm(65, 0), "BNB": evm(65, 0), "USDT": full,
                   "XRP": "\(txid.uppercased()):0:-:4294967295:1:1:1",
                   "SOL": "\(txid):\(Int64.max - 2):-:-:1:1:1|\(source):0:-:-:1:1:1"]
        var s = try roundTrip(restoreHolds(all))
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], all)
        let over = full + "|" + evm(66, 1, token: true)
        XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, "USDT", full, over]))
        XCTAssertThrowsError(try restoreHolds(["USDT": over]))
        let short = (1...64).map { evm($0, $0) }.joined(separator: "|")
        s = try restoreHolds(["ETH": short])
        let extra = short + "|" + evm(65, 65)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", short, extra]) as? Bool, false)
        XCTAssertThrowsError(try restoreHolds(["ETH": extra]))
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], ["ETH": short])
    }

    func testSolanaOutOfOrderSettlementAdjustsOnlyEarlierCapsByOneCost() throws {
        func row(_ id: Int, _ cap: Int) -> String {
            "\(String(repeating: String(id), count: 88)):\(cap):-:-:19:2:1800000000"
        }
        func retained(_ a: Int, _ b: Int, _ c: Int, _ last: Int = 10) -> String {
            [row(1, a), row(2, b), row(3, c), row(5, last)].joined(separator: "|")
        }
        let initial = [row(1, 100), row(2, 40), row(3, 1), row(4, 30), row(5, 10)].joined(separator: "|")
        for next in [retained(79, 19, 0), retained(98, 38, 0), retained(100, 40, 1)] {
            var s = try restoreHolds(["SOL": initial])
            let settle = [owner, "SOL", initial, next]
            XCTAssertEqual(try s.invoke("replaceNativeHold", settle) as? Bool, true)
            s = try roundTrip(s)
            XCTAssertEqual(try s.invoke("replaceNativeHold", settle) as? Bool, false)
            XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], ["SOL": next])
        }
        var s = try restoreHolds(["SOL": initial])
        for bad in [retained(79, 38, 0), retained(79, 19, 1), retained(98, 38, 0, 8),
                    retained(80, 20, 0), retained(79, 19, 0).replacingOccurrences(of: ":19:2:", with: ":20:2:")] {
            XCTAssertThrowsError(try s.invoke("replaceNativeHold", [owner, "SOL", initial, bad]))
        }
        XCTAssertEqual(try s.invoke("readNativeHolds", owner) as? [String: String], ["SOL": initial])
    }

    func testEncryptedQueuesSurviveReopenCancellationAndPartialSettlement() throws {
        final class EphemeralKeys: WalletKeys {
            var items: [String: Data] = [:]
            func add(_ id: UUID, _ purpose: Purpose, _ data: Data) throws {
                items[id.uuidString + purpose.rawValue] = data
            }
            func read(_ id: UUID, _ purpose: Purpose) throws -> Data {
                try XCTUnwrap(items[id.uuidString + purpose.rawValue])
            }
            func remove(_ id: UUID, _ purpose: Purpose) throws {
                items.removeValue(forKey: id.uuidString + purpose.rawValue)
            }
        }
        let keys = EphemeralKeys()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("wallet.v1")
        var vault: WalletArchive { WalletArchive(root: root, keys: keys) }
        let id = try vault.create(Data(0..<32), valid: { true })
        _ = try vault.local(id, method: "pending", args: owner, valid: { true })
        func write(_ symbol: String, _ old: String, _ next: String, cancel: Bool = false) throws -> Bool? {
            let args = [owner, symbol, old, next]
            let result = try vault.local(id, method: "replaceNativeHold", args: args, valid: { !cancel })
            return result as? Bool
        }
        let first = evm(1, 0), token = evm(2, 1, token: true), both = first + "|" + evm(3, 2)
        XCTAssertEqual(try write("ETH", "", first), true)
        XCTAssertEqual(try write("USDT", "", token), true)
        XCTAssertEqual(try write("ETH", first, both), true)
        let stored = try Data(contentsOf: file)
        for row in [first, token] { XCTAssertNil(stored.range(of: Data(row.utf8))) }
        XCTAssertThrowsError(try write("ETH", both, first, cancel: true))
        XCTAssertEqual(try write("ETH", "", first), false)
        XCTAssertEqual(try Data(contentsOf: file), stored)
        XCTAssertEqual(try vault.status(), id)
        XCTAssertEqual(try vault.local(id, method: "readNativeHolds", args: owner, valid: { true }) as? [String: String],
                       ["ETH": both, "USDT": token])
        XCTAssertEqual(try write("ETH", both, first), true)
        XCTAssertEqual(try write("ETH", first, ""), true)
        XCTAssertThrowsError(try vault.delete(id, valid: { true })) { error in
            guard case VaultFailure.pending = error else { return XCTFail("Pending USDT must block deletion") }
        }
        XCTAssertEqual(try write("USDT", token, ""), true)
        try vault.delete(id, valid: { true })
        XCTAssertNil(try vault.status())
        XCTAssertTrue(keys.items.isEmpty)
    }

    func testCustomTokenQueueWithMixedSettlement() throws {
        let mint = "So11111111111111111111111111111111111111112"
        let to = "Vote111111111111111111111111111111111111111"
        func token(_ id: String, _ cap: Int, _ gas: Int) -> String {
            "\(id):\(cap):\(gas):-:42:5:123:T:\(mint)::WSOL:9:\(to):-:20"
        }
        let sol = String(repeating: "E", count: 86)
        let before = "\(sol):200:-:-:15:5:123|" + token(txid, 80, 175) + "|" + token(source, 38, 150)
        let after = "\(sol):175:-:-:15:5:123|" + token(txid, 38, 150)
        var state = try roundTrip(restoreHolds(["SOL": before]))
        XCTAssertThrowsError(try state.invoke("replaceNativeHold", [owner, "SOL", before, after + "1"]))
        XCTAssertEqual(try state.invoke("replaceNativeHold", [owner, "SOL", before, after]) as? Bool, true)
        state = try roundTrip(state)
        XCTAssertEqual(try state.invoke("readNativeHolds", owner) as? [String:String], ["SOL":after])
        let id = evm(32, 4).prefix(66)
        let addr = "0x1111111111111111111111111111111111111111"
        let erc = "\(id):1:2:5:12:1:20:T:\(addr)::ABC:6:\(addr):-:0"
        XCTAssertThrowsError(try restoreHolds(["ETH":erc, "USDT":evm(33,5,token:true)]))
        XCTAssertThrowsError(try restoreHolds(["ETH":erc.replacingOccurrences(of:":6:", with:":256:")]))
        XCTAssertThrowsError(try restoreHolds(["ETH":erc.replacingOccurrences(of:":T:", with:":L:")]))
    }

    func testNativeActionsArePayments() {
        for method in ["sendETH", "sendSOL", "sendBNB", "sendXRP", "sendUSDT", "transferCustom", "setTrustLimit", "cancelETH", "cancelBNB", "returnBTC"] {
            XCTAssertEqual(WalletRequest(method, token: txid)?.action.isPayment, true)
            XCTAssertNil(WalletRequest(method, token: txid, confirmation: "DELETE"))
        }
        XCTAssertNil(WalletRequest("sendToken", token: txid))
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
    private func returnRow(_ id: String, _ output: Int, dated: Bool = true) -> String {
        let suffix = dated ? ",\(time)" : ""
        return "[\"\(id)\",2,{\"\(source):\(output)\":1500},1000,100,500,false,\"\(other)\"\(suffix)]"
    }

    func testBitcoinReturnOwnerCASAndRetryPreserveBothJournals() throws {
        var unbound = WalletState()
        XCTAssertThrowsError(try unbound.invoke("readBitcoinReturns", owner))
        XCTAssertNil(unbound.address)
        var s = try bound()
        let first = "[\(returnRow(txid, 0))]"
        let compatible = "[\(returnRow(txid, 0, dated: false))]"
        let returned = String(repeating: "d", count: 64)
        let marker = returned + ":1000"
        let mark = [owner, first, txid, marker]
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [:])
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", first]) as? Bool, true)
        XCTAssertThrowsError(try s.invoke("markBitcoinReturn", [other, first, txid, marker]))
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, compatible, txid, marker]) as? Bool, false)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", mark) as? Bool, true)
        let encoded = try PropertyListEncoder().encode(s)
        let object = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: encoded, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(object["journal"] as? String, compatible)
        XCTAssertEqual(object["datedJournal"] as? String, first)
        s = try PropertyListDecoder().decode(WalletState.self, from: encoded)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", mark) as? Bool, true)
        for changed in [returned + ":999", String(repeating: "e", count: 64) + ":1000"] {
            XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, first, txid, changed]) as? Bool, false)
        }
        XCTAssertEqual(try s.invoke("pending", nil) as? String, "pending")
        XCTAssertEqual(try s.invoke("pending", NSNull()) as? String, "pending")
        XCTAssertThrowsError(try s.invoke("readBitcoinReturns", nil))
        XCTAssertThrowsError(try s.invoke("readBitcoinReturns", NSNull()))
        XCTAssertThrowsError(try s.invoke("readBitcoinReturns", other))
        XCTAssertEqual(try s.invoke("pending", owner) as? String, first)
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [txid: marker])
    }

    func testBitcoinReturnRequiresExistingDispatchedRecipientAndExactAttempt() throws {
        var s = try bound()
        let marker = String(repeating: "d", count: 64) + ":1"
        let legacy = "[\(row)]"
        let modern = "[\(returnRow(txid, 0, dated: false))]"
        let staged = attempt("prepare").replacingOccurrences(of: legacy, with: modern)
        let sent = staged.replacingOccurrences(of: "prepare-v1", with: "dispatch-v1")
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, "", txid, marker]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", legacy]) as? Bool, true)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, legacy, txid, marker]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replacePending", [owner, legacy, staged]) as? Bool, true)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, staged, txid, marker]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replacePending", [owner, staged, sent]) as? Bool, true)
        for stale in [staged, modern, legacy, sent + " ", sent.replacingOccurrences(of: "1111", with: "2222")] {
            XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, stale, txid, marker]) as? Bool, false)
        }
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, sent, source, marker]) as? Bool, false)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, sent, txid, marker]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, sent, legacy]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replacePending", [owner, sent, staged]) as? Bool, false)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("pending", owner) as? String, sent)
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [txid: marker])
    }

    func testBitcoinReturnsSurviveAppendAndAcknowledgeThenSettleIndependently() throws {
        var s = try bound()
        let second = String(repeating: "c", count: 64)
        let a = String(repeating: "d", count: 64) + ":3"
        let b = String(repeating: "e", count: 64) + ":4"
        let one = returnRow(txid, 0)
        let two = returnRow(second, 1, dated: false)
        let first = "[\(one)]", both = "[\(one),\(two)]", final = "[\(two)]"
        let accepted = both.replacingOccurrences(of: "false,\"\(other)\",", with: "true,\"\(other)\",")
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", first]) as? Bool, true)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, first, txid, a]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, first, both]) as? Bool, true)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, both, second, b]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, both, accepted]) as? Bool, true)
        XCTAssertEqual(try s.invoke("replacePending", [owner, both, ""]) as? Bool, false)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, both, second, b]) as? Bool, false)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "", "0x" + txid]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [txid: a, second: b])
        XCTAssertEqual(try s.invoke("replacePending", [owner, accepted, final]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [second: b])
        XCTAssertEqual(try s.invoke("replacePending", [owner, final, ""]) as? Bool, true)
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [:])
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        XCTAssertNil(payload["bitcoinReturns"])
        XCTAssertTrue(s.hasPending)
        XCTAssertEqual(try s.invoke("replaceNativeHold", [owner, "ETH", "0x" + txid, ""]) as? Bool, true)
        XCTAssertFalse(try roundTrip(s).hasPending)
    }

    func testBitcoinReturnRejectsCollisionsOnMarkAndSubsequentJournalWrites() throws {
        var s = try bound()
        let second = String(repeating: "c", count: 64)
        let returned = String(repeating: "d", count: 64)
        let both = "[\(returnRow(txid, 0)),\(returnRow(second, 1))]"
        XCTAssertEqual(try s.invoke("replacePending", [owner, "", both]) as? Bool, true)
        for bad in [txid, second, source] {
            XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, both, txid, bad + ":3"]) as? Bool, false)
        }
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, both, txid, returned + ":3"]) as? Bool, true)
        XCTAssertEqual(try s.invoke("markBitcoinReturn", [owner, both, second, returned + ":4"]) as? Bool, false)
        for conflict in [both.replacingOccurrences(of: second, with: returned),
                         both.replacingOccurrences(of: source, with: returned)] {
            XCTAssertEqual(try s.invoke("replacePending", [owner, both, conflict]) as? Bool, false)
        }
        s = try roundTrip(s)
        XCTAssertEqual(try s.invoke("pending", owner) as? String, both)
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [txid: returned + ":3"])
    }

    func testBitcoinReturnRejectsMalformedMarkersAndCorruptArchives() throws {
        let returned = String(repeating: "d", count: 64)
        let first = "[\(returnRow(txid, 0, dated: false))]"
        var payload: [String: Any] = ["address": owner, "journal": first]
        func decode() throws -> WalletState {
            try JSONDecoder().decode(WalletState.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        var s = try decode()
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [:])
        XCTAssertThrowsError(try s.invoke("markBitcoinReturn", [owner, first, txid]))
        XCTAssertThrowsError(try s.invoke("markBitcoinReturn", [owner, first, txid, 1] as [Any]))
        let bad = ["", returned, String(repeating: "0", count: 64) + ":1", returned.uppercased() + ":1",
                   String(returned.dropFirst()) + ":1", returned + "e:1", returned + ":1:2"] +
            ["", "-1", "+1", "01", "0", "1.0", "1e2", "1001", "1\n", "١", "1 "].map { returned + ":" + $0 }
        for marker in bad {
            XCTAssertThrowsError(try s.invoke("markBitcoinReturn", [owner, first, txid, marker]))
            payload["bitcoinReturns"] = [txid: marker]
            XCTAssertThrowsError(try decode())
        }
        for corrupt in [NSNull(), "", [txid: 4], [source: returned + ":1"], [txid: txid + ":1"],
                        [txid: source + ":1"]] as [Any] {
            payload["bitcoinReturns"] = corrupt
            XCTAssertThrowsError(try decode())
        }
        payload["bitcoinReturns"] = [txid: returned + ":1"]
        payload["journal"] = ""
        XCTAssertThrowsError(try decode())
        payload["journal"] = "[\(row)]"
        XCTAssertThrowsError(try decode())
        payload["journal"] = first
        payload.removeValue(forKey: "address")
        XCTAssertThrowsError(try decode())
        XCTAssertEqual(try s.invoke("readBitcoinReturns", owner) as? [String: String], [:])
    }

}

final class LedgerHistoryTests: XCTestCase {
    private typealias Object = [String: Any]
    private let sol = "44ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXPs"
    private let source = "HCXaTnCeufUNUwS63B67dKbvfX6cNw49H3H6EWEriTuA"
    private let xrp = "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh"
    private let other = "rMLN9VHTRv8fbo77ZLA7bEuS9ieCNeoxir"
    private let genesis = "5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d"
    private enum MockError: Error { case unexpected }

    private func signature(_ n: Int) -> String {
        String(repeating: "s", count: 86) + String(Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZ")[n])
    }

    private func solana(_ signatures: [Object], before: String? = nil, encoding: String = "json",
                        load: @escaping (String) throws -> Any) -> ChainClient {
        ChainClient(get: { _ in throw MockError.unexpected }, rpc: { network, method, params in
            XCTAssertEqual(network, "SOL")
            let config = params.last as? Object
            switch method {
            case "getGenesisHash": return self.genesis
            case "getSlot":
                XCTAssertEqual(config?["commitment"] as? String, "finalized")
                return 900
            case "getSignaturesForAddress":
                XCTAssertEqual(params.first as? String, self.sol)
                XCTAssertEqual(config?["before"] as? String, before)
                XCTAssertEqual(config?["minContextSlot"] as? Int, 900)
                XCTAssertEqual(config?["limit"] as? Int, 8)
                XCTAssertEqual(config?["commitment"] as? String, "confirmed")
                return signatures
            case "getTransaction":
                XCTAssertEqual(config?["maxSupportedTransactionVersion"] as? Int, 1)
                XCTAssertEqual(config?["encoding"] as? String, encoding)
                return try load(XCTUnwrap(params.first as? String))
            default: throw MockError.unexpected
            }
        })
    }

    private func info(_ n: Int, failed: Bool = false) -> Object {
        let err: Any = failed ? ["InstructionError": 1] as Any : NSNull()
        return ["slot": 902 - n, "signature": signature(n), "blockTime": 1780000000, "err": err]
    }

    private func transaction(_ item: Object, keys: [String], pre: [Any], post: [Any],
                             writable: [String] = [], readonly: [String] = []) -> Object {
        let meta: Object = ["err": item["err"]!, "fee": 5000, "preBalances": pre, "postBalances": post,
                            "loadedAddresses": ["writable": writable, "readonly": readonly]]
        let tx: Object = ["signatures": [item["signature"]!], "message": ["accountKeys": keys]]
        return ["slot": item["slot"]!, "blockTime": NSNull(), "meta": meta, "transaction": tx]
    }

    func testSOLSharedWindowCountsEveryTransactionAndRespectsBackoff() {
        var window = SolanaWindow()
        XCTAssertNil(window.reserve("getTransaction", count: 4, now: 0))
        XCTAssertEqual(window.reserve("getTransaction", count: 4, now: 1), 650_000_000)
        XCTAssertNil(window.reserve("getTransaction", count: 4, now: 650_000_000))
        XCTAssertEqual(window.reserve("getTransaction", count: 1, now: 800_000_000), 10_100_000_000)
        // Account discovery has its own method window.
        XCTAssertNil(window.reserve("getSignaturesForAddress", count: 1, now: 800_000_000))
        XCTAssertNil(window.reserve("getTransaction", count: 4, now: 10_100_000_000))
        window.pause(15, now: 10_200_000_000)
        for method in ["getGenesisHash", "getSignaturesForAddress", "getTransaction"] {
            XCTAssertEqual(window.reserve(method, count: 1, now: 10_300_000_000), 25_200_000_000)
        }
        XCTAssertNil(window.reserve("getTransaction", count: 1, now: 25_200_000_000))
    }

    func testSOLSignatureTimeoutRepeatsIdentityAndCursorOnRecovery() async throws {
        let anchor = signature(8)
        var first = solana([], before: anchor) { _ in throw MockError.unexpected }
        let rpc = first.rpc
        first = ChainClient(get: first.get, rpc: { network, method, args in
            let value = try await rpc(network, method, args)
            if method == "getSignaturesForAddress" { throw URLError(.timedOut) }
            return value
        })
        let fallback = solana([info(1)], before: anchor) { [self] id in
            XCTAssertEqual(id, signature(1))
            return transaction(info(1), keys: [source, sol], pre: [5100, 0], post: [0, 100])
        }
        first.solRecovery = { fallback }
        let page = try await LedgerHistory.read(first, network: "SOL", address: sol, cursor: anchor)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["100"])
    }

    func testSOLEmptyIndexCrossCheckedOnlyAtHead() async throws {
        var first = solana([]) { _ in throw MockError.unexpected }
        let second = solana([info(2)]) { [self] _ in
            transaction(info(2), keys: [sol, source], pre: [5123, 0], post: [0, 123])
        }
        first.solRecovery = { second }
        let page = try await LedgerHistory.read(first, network: "SOL", address: sol, cursor: nil)
        XCTAssertEqual(page.rows.map(\.delta), ["-5123"])
        var end = solana([], before: signature(2)) { _ in throw MockError.unexpected }
        end.solRecovery = { XCTFail("Empty continuation repeated"); return second }
        let final = try await LedgerHistory.read(end, network: "SOL", address: sol, cursor: signature(2))
        XCTAssertTrue(final.rows.isEmpty && final.complete)
    }

    func testSOLMissingDetailUsesAlternateVerifiedRPCAndOriginalSlot() async throws {
        var first = solana([info(1), info(2)]) { _ in throw MockError.unexpected }
        first.solTransactions = { _ in [] }
        let second = solana([], encoding: "jsonParsed") { [self] _ in
            // The second signature must not inherit the first one's result.
            transaction(info(1), keys: [source, sol], pre: [5001, 0], post: [0, 1])
        }
        first.solRecovery = { second }
        let page = try await LedgerHistory.read(first, network: "SOL", address: sol, cursor: nil)
        XCTAssertEqual(page.rows.map(\.delta), ["1"])
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.next, signature(1))
    }

    func testSOLNoAccountsOrSignaturesSentToIncorrectRecoveryNetwork() async throws {
        let secondary = ChainClient(get: { _ in throw MockError.unexpected }, rpc: { _, method, args in
            if method == "getGenesisHash" { return "devnet" }
            if method == "getSlot" {
                XCTAssertEqual(args as? [[String: String]], [["commitment": "finalized"]])
                return 900
            }
            XCTFail("Unexpected data sent to unverified recovery network")
            throw MockError.unexpected
        })
        var first = ChainClient(get: secondary.get, rpc: { _,_,_ in throw URLError(.timedOut) })
        first.solRecovery = { secondary }
        do {
            _ = try await LedgerHistory.read(first, network: "SOL", address: sol, cursor: nil)
            XCTFail("Unexpected response")
        } catch {}
        var missing = solana([info(1)], encoding: "jsonParsed") { _ in NSNull() }
        missing.solTransactions = { _ in [] }
        missing.solRecovery = { secondary }
        let page = try await LedgerHistory.read(missing, network: "SOL", address: sol, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertTrue(page.rows.isEmpty)
    }

    func testSOLCancellationDoesNotStartRecovery() async throws {
        var first = ChainClient(get: { _ in throw MockError.unexpected },
                                rpc: { _,_,_ in throw CancellationError() })
        first.solRecovery = { XCTFail("Cancellation must not trigger fallback"); return .live }
        do {
            _ = try await LedgerHistory.read(first, network: "SOL", address: sol, cursor: nil)
            XCTFail("Cancellation ignored")
        } catch is CancellationError {}
    }

    func testSOLPendingLookupTableCreditOutgoingAndFailedPayer() async throws {
        let a = info(1), b = info(2), c = info(3, failed: true), d = info(4)
        let payloads = [
            signature(1): transaction(a, keys: [source], pre: [5100, 0, 1], post: [0, 100, 1],
                                      writable: [sol], readonly: [String(repeating: "1", count: 32)]),
            signature(2): transaction(b, keys: [sol, source], pre: [5300, 100], post: [100, 300]),
            signature(3): transaction(c, keys: [sol, source], pre: [6000, 100], post: [1000, 100]),
            signature(4): transaction(d, keys: [source, sol], pre: [5000, 1], post: [0, 1])
        ]
        let reader = solana([a, b, c, d], before: signature(9)) { try XCTUnwrap(payloads[$0]) }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: signature(9))
        XCTAssertEqual(page.tip, 900)
        XCTAssertEqual(page.rows.map(\.height), [901, 900, 899])
        XCTAssertEqual(page.rows.map(\.delta), ["100", "-5200", "-5000"])
        XCTAssertEqual(page.rows.map(\.fee), ["0", "5000", "5000"])
        XCTAssertEqual(page.rows.map(\.peer), [source, source, nil])
        XCTAssertEqual(page.rows.map(\.failed), [false, false, true])
        XCTAssertEqual(page.rows.first?.time, 1780000000)
        XCTAssertTrue(page.complete)
        XCTAssertNil(page.next)
    }

    func testSOLPrunedAndInvalidDataPreservesOtherRows() async throws {
        let a = info(1), b = info(2), c = info(3)
        let reader = solana([a, b, c, c]) { [self] id in
            if id == signature(1) { return NSNull() }
            if id == signature(2) { return transaction(b, keys: [sol], pre: [true], post: [0]) }
            return transaction(c, keys: [sol, source], pre: [UInt64.max, 0], post: [0, UInt64.max - 5000])
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.id), [signature(3)])
        XCTAssertEqual(page.rows.first?.delta, "-18446744073709551615")
    }

    func testSOLThrottledProviderStopsAndReturnsResumeCursor() async throws {
        let first = info(1)
        let reader = solana([first, info(2), info(3)]) { [self] id in
            XCTAssertNotEqual(id, signature(3))
            guard id == signature(1) else { throw MockError.unexpected }
            return transaction(first, keys: [sol], pre: [6000], post: [1000])
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["-5000"])
        XCTAssertEqual(page.next, signature(1))
    }

    func testSOLRetryStartsBeforeFirstGapIncludingAZeroChangeSignature() async throws {
        let items = (1...8).map { info($0) }
        let reader = solana(items) { [self] id in
            if id == signature(3) { return NSNull() }
            if id == signature(2) {
                return transaction(info(2), keys: [source, sol], pre: [6000, 100], post: [1000, 100])
            }
            let current = try XCTUnwrap(items.first { $0["signature"] as? String == id })
            return transaction(current, keys: [source, sol], pre: [5200, 0], post: [0, 200])
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.count, 6)
        XCTAssertEqual(page.next, signature(2))
        XCTAssertEqual(page.older, signature(8))
        XCTAssertEqual(page.wire["older"] as? String, signature(8))
        let retry = solana([info(3), info(4)], before: signature(2)) { [self] id in
            let item = id == signature(3) ? info(3) : info(4)
            return transaction(item, keys: [source, sol], pre: [5200, 0], post: [0, 200])
        }
        let fixed = try await LedgerHistory.read(retry, network: "SOL", address: sol, cursor: page.next)
        XCTAssertTrue(fixed.complete)
        XCTAssertEqual(fixed.rows.map(\.id), [signature(3), signature(4)])
        XCTAssertNil(fixed.next)
        XCTAssertNil(fixed.wire["older"])
    }

    func testSOLNoProgressPreservesCursorAndRejectsMismatchedData() async throws {
        let original = signature(9)
        let reader = solana([info(1), info(2), info(3), info(4)], before: original) { [self] id in
            if id == signature(1) {
                return transaction(info(2), keys: [source, sol], pre: [5500, 0], post: [0, 500])
            }
            if id == signature(2) {
                return transaction(info(2), keys: [source, sol], pre: [5500, 0], post: [0, 501])
            }
            if id == signature(3) {
                return transaction(info(3), keys: [sol, sol], pre: [5500, 0], post: [0, 500])
            }
            return transaction(info(4), keys: [source, sol], pre: [5500, 0], post: [0, 500])
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: original)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.next, original)
        XCTAssertNil(page.older)
        XCTAssertEqual(page.rows.map(\.id), [signature(4)])
    }

    func testSOLBatchOrderPartialResultAndParsedVersionZeroRetry() async throws {
        let items = (1...4).map { info($0) }
        var reader = solana(items, encoding: "jsonParsed") { [self] id in
            XCTAssertEqual(id, signature(2))
            var result = transaction(info(2), keys: [source], pre: [5500, 0], post: [0, 500])
            result["version"] = 0
            let accounts = [["pubkey": source, "source": "transaction"], ["pubkey": sol, "source": "lookupTable"]]
            result["transaction"] = ["message": ["accountKeys": accounts], "signatures": [id]] as Object
            return result
        }
        reader.solTransactions = { [self] signatures in
            XCTAssertEqual(signatures, (1...4).map(signature))
            return [4, 2, 1, 3].map { n -> Object in
                if n == 2 { return ["id": n, "jsonrpc": "2.0", "result": NSNull()] }
                var tx = transaction(info(n), keys: [source, sol], pre: [5000 + n, 0], post: [0, n])
                var meta = tx["meta"] as! Object
                meta["loadedAddresses"] = NSNull()
                tx["meta"] = meta
                tx["version"] = n == 3 ? 1 as Any : "legacy" as Any
                return ["id": n, "jsonrpc": "2.0", "result": tx]
            }
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.id), (1...4).map(signature))
        XCTAssertEqual(page.rows.map(\.delta), ["1", "500", "3", "4"])
        XCTAssertNil(page.next)
    }

    func testSOLFullSignatureWindowAndBoundedBatchSizes() async throws {
        let items = (1...8).map { info($0) }
        let payloads = Dictionary(uniqueKeysWithValues: (1...8).map {
            (signature($0), transaction(info($0), keys: [source, sol], pre: [5001, 0], post: [0, 1]))
        })
        var reader = solana(items) { _ in
            XCTFail("A verified batch must not be re-read")
            throw MockError.unexpected
        }
        reader.solTransactions = { ids in
            XCTAssertEqual(ids.count, 4)
            return try ids.enumerated().reversed().map { offset, id -> Object in
                ["id": offset + 1, "jsonrpc": "2.0", "result": try XCTUnwrap(payloads[id])]
            }
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.next, signature(8))
        XCTAssertEqual(page.rows.map(\.id), (1...8).map(signature))
        XCTAssertNil(page.older)
    }

    func testSOLAllEightDetailsCanRecoverWhenBatchRPCIsUnsupported() async throws {
        let items = (1...8).map { info($0) }
        let payloads = Dictionary(uniqueKeysWithValues: (1...8).map {
            (signature($0), transaction(info($0), keys: [source, sol], pre: [5000 + $0, 0], post: [0, $0]))
        })
        var reader = solana(items) { _ in throw MockError.unexpected }
        reader.solTransactions = { _ in throw MockError.unexpected }
        let alternate = solana([], encoding: "jsonParsed") { try XCTUnwrap(payloads[$0]) }
        reader.solRecovery = { alternate }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), (1...8).map(String.init))
        XCTAssertEqual(page.next, signature(8))
        XCTAssertNil(page.older)
    }

    func testSOLMalformedBatchElementCannotEraseVerifiedSiblings() async throws {
        var reader = solana([info(1), info(2), info(3)], encoding: "jsonParsed") { [self] id in
            XCTAssertEqual(id, signature(2))
            return NSNull()
        }
        reader.solTransactions = { [self] _ in
            [3, 2, 1].map { n -> Any in
                if n == 2 { return NSNull() }
                let tx = transaction(info(n), keys: [source, sol], pre: [5001, 0], post: [0, 1])
                return ["id": n, "jsonrpc": "2.0", "result": tx] as Object
            }
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.id), [signature(1), signature(3)])
        XCTAssertEqual(page.next, signature(1))
    }

    func testSOLCancelledBatchDoesNotRequestExpandedDetails() async throws {
        var reader = solana([info(1)], encoding: "jsonParsed") { _ in
            XCTFail("Retried cancelled batch")
            return NSNull()
        }
        reader.solTransactions = { _ in throw CancellationError() }
        do {
            _ = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
            XCTFail("Cancelled batch returned a page")
        } catch is CancellationError {}
    }

    func testSOLPartialBatchNeverSkipsDuplicateIDsWhenFallbackIsThrottled() async throws {
        let items = (1...4).map { info($0) }
        var reader = solana(items, encoding: "jsonParsed") { [self] id in
            XCTAssertEqual(id, signature(2))
            throw MockError.unexpected
        }
        reader.solTransactions = { [self] _ in
            [4, 2, 1, 2].map { n -> Object in
                let tx = transaction(info(n), keys: [source, sol], pre: [5001, 0], post: [0, 1])
                return ["id": n, "jsonrpc": "2.0", "result": tx]
            }
        }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.next, signature(1))
        XCTAssertEqual(page.rows.map(\.id), [signature(1), signature(4)])
    }

    func testSOLFeePayerCanReceiveAndThirdPartyCanSponsor() async throws {
        let third = String(repeating: "3", count: 44)
        let items = (1...4).map { info($0) }
        let samples = [
            signature(1): transaction(info(1), keys: [sol, source], pre: [10000, 5000], post: [10000, 0]),
            signature(2): transaction(info(2), keys: [sol, source], pre: [10000, 10], post: [5010, 0]),
            signature(3): transaction(info(3), keys: [third, source, sol], pre: [5000, 25, 0], post: [0, 0, 25]),
            signature(4): transaction(info(4), keys: [sol, source, third], pre: [5100, 0, 0], post: [0, 50, 50])
        ]
        let reader = solana(items) { try XCTUnwrap(samples[$0]) }
        let page = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["0", "-4990", "25", "-5100"])
        XCTAssertEqual(page.rows.map(\.fee), ["5000", "5000", "0", "5000"])
        XCTAssertEqual(page.rows.map(\.peer), [source, source, source, nil])
    }

    func testSOLCancellationNeverPublishesPartialPage() async throws {
        let reader = solana([info(1), info(2)]) { [self] id in
            if id == signature(2) { throw CancellationError() }
            return transaction(info(1), keys: [source, sol], pre: [5001, 0], post: [0, 1])
        }
        do {
            _ = try await LedgerHistory.read(reader, network: "SOL", address: sol, cursor: nil)
            XCTFail("Cancelled request returned an apparently usable checkpoint")
        } catch is CancellationError {}
    }

    private func ripple(_ records: [Any], marker: [String: Int]? = nil,
                        request: [String: Int]? = nil, validated: Bool = true,
                        networkID: Any = 0) -> ChainClient {
        ChainClient(get: { _ in throw MockError.unexpected }, rpc: { network, method, params in
            XCTAssertEqual(network, "XRP")
            if method == "server_info" {
                let info: Object = ["network_id": networkID, "validated_ledger": ["age": 3, "seq": 999]]
                return ["status": "success", "info": info] as Object
            }
            XCTAssertEqual(method, "account_tx")
            let query = try XCTUnwrap(params.first as? Object)
            XCTAssertEqual(query["api_version"] as? Int, 2)
            XCTAssertEqual(query["account"] as? String, self.xrp)
            XCTAssertEqual(query["marker"] as? [String: Int], request)
            var result: Object = ["status": "success", "account": self.xrp, "validated": validated,
                                  "ledger_index_max": 1000, "transactions": records]
            result["marker"] = marker
            return result
        })
    }

    private func payment(_ n: Int, before: String?, after: String?, outgoing: Bool = false,
                         result: String = "tesSUCCESS") -> Object {
        let tx: Object = ["Account": outgoing ? xrp : other, "Destination": outgoing ? other : xrp,
                          "DestinationTag": 0, "Sequence": 22, "Fee": "10", "date": 800000000, "DeliverMax": "999999"]
        let kind = before == nil ? "CreatedNode" : (after == nil ? "DeletedNode" : "ModifiedNode")
        let fields = ["Balance": after ?? "0", "Account": xrp]
        var node: Object = ["LedgerEntryType": "AccountRoot", before == nil ? "NewFields" : "FinalFields": fields]
        if let before { node["PreviousFields"] = ["Balance": before] }
        let meta: Object = ["AffectedNodes": [[kind: node]], "TransactionResult": result]
        return ["ledger_index": 1000 - n, "validated": true, "tx_json": tx, "meta": meta,
                "hash": String(repeating: "a", count: 63) + String(n)]
    }

    func testXRPUsesRealDropsForPartialFundingOutgoingFailedAndDeleted() async throws {
        let records = [payment(1, before: "100", after: "112"),
                       payment(2, before: nil, after: "1000000"),
                       payment(3, before: "5300", after: "5000", outgoing: true),
                       payment(4, before: "5010", after: "5000", outgoing: true, result: "tecNO_DST"),
                       payment(5, before: "50000", after: nil, outgoing: true),
                       payment(6, before: "10", after: "10")]
        let marker = ["ledger": 990, "seq": 23]
        let page = try await LedgerHistory.read(ripple(records, marker: marker), network: "XRP", address: xrp, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.tip, 1000)
        XCTAssertEqual(page.rows.map(\.delta), ["12", "1000000", "-300", "-10", "-50000"])
        XCTAssertEqual(page.rows.map(\.fee), ["0", "0", "10", "10", "10"])
        XCTAssertEqual(page.rows.map(\.failed), [false, false, false, true, false])
        XCTAssertEqual(page.rows.first?.peer, other)
        XCTAssertEqual(page.rows.first?.wire["tag"] as? Int, 0)
        XCTAssertNil(page.rows.first?.wire["nonce"])
        XCTAssertEqual(page.rows[2].wire["nonce"] as? Int, 22)
        XCTAssertEqual(page.rows.first?.time, 1746684800)
        XCTAssertEqual(page.rows.first?.id, String(repeating: "A", count: 63) + "1")
        let older = try await LedgerHistory.read(ripple([], request: marker), network: "XRP", address: xrp,
                                                 cursor: try XCTUnwrap(page.next))
        XCTAssertNil(older.next)
        XCTAssertTrue(older.complete)
    }

    func testXRPUnvalidatedDuplicateInvalidOrUnrelatedCannotGenerateCredits() async throws {
        let valid = payment(1, before: "0", after: "3")
        var stale = payment(2, before: "0", after: "101")
        stale["validated"] = false
        let invalid = payment(3, before: "1", after: "1.2")
        var unrelated = payment(4, before: "0", after: "999")
        unrelated["meta"] = ["AffectedNodes": [["ModifiedNode": ["LedgerEntryType": "RippleState"]]],
                             "TransactionResult": "tesSUCCESS"] as Object
        var linked = payment(5, before: "10", after: "12")
        linked["meta"] = ["AffectedNodes": [["ModifiedNode": ["LedgerEntryType": "AccountRoot",
                                                              "PreviousTxnID": "unchanged"]]],
                          "TransactionResult": "tesSUCCESS"] as Object
        let clean = try await LedgerHistory.read(ripple([linked, unrelated]), network: "XRP", address: xrp, cursor: nil)
        XCTAssertTrue(clean.complete)
        XCTAssertTrue(clean.rows.isEmpty)
        let reader = ripple([stale, valid, invalid, unrelated, valid])
        let page = try await LedgerHistory.read(reader, network: "XRP", address: xrp, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["3"])
        do {
            _ = try await LedgerHistory.read(ripple([valid], validated: false), network: "XRP", address: xrp, cursor: nil)
            XCTFail("Unvalidated history accepted")
        } catch {}
    }

    func testXRPTicketOrMalformedOptionalMetadataDoesNotHideActivity() async throws {
        var records = [Object]()
        for (i, tag) in ([UInt32.max, true, "123", 4294967296] as [Any]).enumerated() {
            var record = payment(i + 1, before: "800", after: "400", outgoing: true)
            var tx = try XCTUnwrap(record["tx_json"] as? Object)
            tx["DestinationTag"] = tag
            tx["Sequence"] = i == 0 ? 0 : tag
            record["tx_json"] = tx
            records.append(record)
        }
        let page = try await LedgerHistory.read(ripple(records), network: "XRP", address: xrp, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.count, 4)
        XCTAssertEqual(page.rows.compactMap(\.tag), [4294967295])
        XCTAssertTrue(page.rows.allSatisfy { $0.wire["nonce"] == nil })
    }

    func testXRPClioNetworkAndValidatedLedgerCloseTime() async throws {
        var entry = payment(1, before: "8", after: "18")
        var tx = try XCTUnwrap(entry["tx_json"] as? Object)
        tx.removeValue(forKey: "date")
        entry["tx_json"] = tx
        entry["close_time_iso"] = "2025-09-17T17:50:52Z"
        let page = try await LedgerHistory.read(ripple([entry], networkID: "0"), network: "XRP",
                                                address: xrp, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["10"])
        XCTAssertEqual(page.rows.first?.time, 1_758_131_452)
        for id in ["00", "1", false, NSNull()] as [Any] {
            let invalid = ripple([entry], networkID: id)
            do {
                _ = try await LedgerHistory.read(invalid, network: "XRP", address: xrp, cursor: nil)
                XCTFail("Accepted malformed or non-mainnet ID")
            } catch {}
        }
    }

    func testXRPBadEntryCannotDiscardOtherTransfersOrPagination() async throws {
        let marker = ["ledger": 990, "seq": 2]
        var invalidDate = payment(2, before: "1", after: "51")
        var tx = try XCTUnwrap(invalidDate["tx_json"] as? Object)
        tx["date"] = UInt32.max
        invalidDate["tx_json"] = tx
        let records: [Any] = [payment(1, before: "1", after: "2"), NSNull(), invalidDate,
                              payment(3, before: "50", after: "20", outgoing: true)]
        let page = try await LedgerHistory.read(ripple(records, marker: marker), network: "XRP",
                                                address: xrp, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["1", "-30"])
        XCTAssertEqual(page.next, "990:2")
    }

    func testNetworkIdentityBeforeAddressAndInvalidCursorBeforeRPC() async throws {
        let client = ChainClient(get: { _ in throw MockError.unexpected }, rpc: { _, method, params in
            if method == "getSlot" {
                XCTAssertEqual(params as? [[String: String]], [["commitment": "finalized"]])
                return 900
            }
            if method == "getGenesisHash" {
                XCTAssertTrue(params.isEmpty)
                return "devnet"
            }
            if method == "server_info" { return ["status": "success", "info": ["network_id": 1]] as Object }
            XCTFail("Account sent to wrong chain")
            throw MockError.unexpected
        })
        for (asset, address) in [("SOL", sol), ("XRP", xrp)] {
            do {
                _ = try await LedgerHistory.read(client, network: asset, address: address, cursor: nil)
                XCTFail("Wrong network accepted")
            } catch {}
            let never = ChainClient(get: client.get, rpc: { _, _, _ in
                XCTFail("Sent malformed cursor")
                throw MockError.unexpected
            })
            do {
                _ = try await LedgerHistory.read(never, network: asset, address: address, cursor: "../invalid")
                XCTFail("Bad cursor accepted")
            } catch {}
        }
    }
}

final class EVMHistoryTests: XCTestCase {
    private typealias JSON = [String: Any]
    private enum FixtureError: Error { case missing }

    private let owner = "0x1111111111111111111111111111111111111111"
    private let other = "0x2222222222222222222222222222222222222222"
    private let contract = "0x3333333333333333333333333333333333333333"
    private let tether = "0xdac17f958d2ee523a2206206994597c13d831ec7"
    private let transfer = "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
    private let stamp = 1_700_000_000

    private func hex(_ value: Int) -> String { "0x" + String(value, radix: 16) }
    private func word(_ value: Int) -> String {
        let s = String(value, radix: 16)
        return "0x" + String(repeating: "0", count: 64 - s.count) + s
    }
    private func item(_ n: Int) -> JSON {
        ["hash": word(n), "timeStamp": String(stamp + n), "blockNumber": String(n),
         "blockHash": word(10_000 + n), "timestamp": stamp + n]
    }
    private func tx(_ n: Int, _ sender: String, _ to: String, value: String = "0x0",
                    failed: Bool = false, logs: [JSON] = []) -> JSON {
        ["hash": word(n), "transactionHash": word(n), "blockHash": word(10_000 + n),
         "blockNumber": hex(n), "blockTimestamp": hex(stamp + n), "status": failed ? "0x0" : "0x1",
         "from": sender, "to": to, "value": value, "gasUsed": "0x5208", "effectiveGasPrice": "0x2",
         "logs": logs]
    }
    private func log(_ n: Int, _ index: Int, _ from: String, _ to: String, _ amount: Int) -> JSON {
        let pad = "0x" + String(repeating: "0", count: 24)
        return ["address": tether, "transactionHash": word(n), "blockHash": word(10_000 + n),
                "blockNumber": hex(n), "logIndex": hex(index), "removed": false, "data": word(amount),
                "topics": [transfer, pad + from.dropFirst(2), pad + to.dropFirst(2)]]
    }

    private func fixture(_ txs: [JSON], indexes: [String: [JSON]], balance: Int = 0, nonce: Int = 0,
                         chain: String? = nil, pruned: Bool = false, unavailable: String? = nil) -> ChainClient {
        let records = Dictionary(uniqueKeysWithValues: txs.map { ($0["hash"] as! String, $0) })
        return ChainClient(get: { [self] url in
            let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func param(_ name: String) -> String? { params.first { $0.name == name }?.value }
            if url.host == "api.binplorer.com" {
                guard param("showZeroValues") == "true",
                      let limit = Int(param("limit") ?? ""), [12, 50].contains(limit) else { throw FixtureError.missing }
                let max = Int(param("timestamp") ?? "") ?? Int.max
                let matching = (indexes["direct"] ?? []).filter { ($0["timestamp"] as? Int ?? 0) <= max }
                return Array(matching.prefix(limit))
            }
            guard url.host == "api.routescan.io", url.path.contains("/mainnet/evm/1/"),
                  let action = param("action"), action != unavailable else { throw FixtureError.missing }
            if action == "eth_getTransactionReceipt", let record = records[param("txhash") ?? ""] {
                return ["jsonrpc": "2.0", "result": record] as JSON
            }
            guard action != "tokentx" || param("contractaddress") == tether else { throw FixtureError.missing }
            let max = Int(param("endblock") ?? "") ?? Int.max
            let result = (indexes[action] ?? []).filter { (Int($0["blockNumber"] as? String ?? "") ?? 0) <= max }
            guard let count = Int(param("offset") ?? ""), (1...256).contains(count) else { throw FixtureError.missing }
            return ["status": "1", "result": Array(result.prefix(count))] as JSON
        }, rpc: { [self] network, method, values in
            switch method {
            case "eth_chainId": return chain ?? (network == "ETH" ? "0x1" : "0x38")
            case "eth_getBlockByNumber":
                guard values.first as? String == "finalized" else { throw FixtureError.missing }
                return ["number": "0x64", "timestamp": hex(stamp + 100), "hash": word(10_100)]
            case "eth_getBalance": return hex(balance)
            case "eth_getTransactionCount": return hex(nonce)
            case "eth_getTransactionReceipt", "eth_getTransactionByHash":
                if method == "eth_getTransactionReceipt" && pruned { return NSNull() }
                guard let id = values.first as? String, let record = records[id] else { throw FixtureError.missing }
                return record
            default: throw FixtureError.missing
            }
        })
    }

    func testNativeFeeAndOnlyPinnedTokenEventsAreNettedOnce() async throws {
        var unrelated = log(100, 3, other, owner, 9_000_000)
        unrelated["address"] = contract
        let logs = [log(100, 1, owner, other, 2_500_000), log(100, 2, other, owner, 500_000), unrelated]
        var token = item(100)
        token["contractAddress"] = tether
        token["tokenDecimal"] = "6"
        var signed = tx(100, owner, tether, logs: logs)
        signed["nonce"] = "0x0"
        let client = fixture([signed], indexes: ["txlist": [item(100)], "tokentx": [token, token]])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertNil(page.next)
        XCTAssertEqual(page.rows.map(\.asset), ["ETH", "USDT"])
        XCTAssertEqual(page.rows.map(\.delta), ["-42000", "-2000000"])
        XCTAssertEqual(page.rows.map(\.fee), ["42000", "0"])
        XCTAssertEqual(page.rows.last?.peer, other)
        XCTAssertEqual(page.rows.compactMap { $0.wire["nonce"] as? Int }, [0, 0])
    }

    func testFailedCallPaysOnlyGasAndPendingIncomingWeiRemainExact() async throws {
        let client = fixture([tx(99, owner, other, value: "0x7ff", failed: true),
                              tx(101, other, owner, value: "0x10000000000000001")],
                             indexes: ["txlist": [item(101), item(99)]])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertEqual(page.tip, 100)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.height), [101, 99])
        XCTAssertEqual(page.rows.map(\.delta), ["18446744073709551617", "-42000"])
        XCTAssertEqual(page.rows.map(\.failed), [false, true])
    }

    func testOnlyWalletOriginatedTransactionsExposeValidNonces() async throws {
        var incoming = tx(99, other, owner, value: "0x1")
        incoming["nonce"] = "0x7"
        var malformed = tx(98, owner, other, value: "0x2")
        malformed["nonce"] = "0x00"
        var sent = tx(97, owner, other, value: "0x3")
        sent["nonce"] = "0x2a"
        let client = fixture([incoming, malformed, sent], indexes: ["txlist": [item(99), item(98), item(97)]])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.count, 3)
        XCTAssertEqual(page.rows.compactMap(\.nonce), [42])
    }

    func testInternalCreditUsesSuccessfulParentAndArchivedReceipt() async throws {
        var trace = item(94)
        trace.merge(["from": contract, "to": owner, "type": "call", "traceId": "0_1",
                     "isError": "0", "value": "100000000000000000000"]) { _, new in new }
        let client = fixture([tx(94, other, contract)], indexes: ["txlistinternal": [trace]], pruned: true)
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["100000000000000000000"])
        XCTAssertEqual(page.rows.first?.peer, contract)
    }

    func testMismatchedReceiptAndMissingFeedArePartial() async throws {
        var forged = tx(94, other, owner, value: "0x40")
        forged["transactionHash"] = word(93)
        let client = fixture([forged, tx(93, other, owner, value: "0x1")],
                             indexes: ["txlist": [item(94), item(93)]], unavailable: "txlistinternal")
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.id), [word(93)])
    }

    func testRemovedTokenEventIsNotAnIncomingCredit() async throws {
        var removed = log(90, 1, other, owner, 50)
        removed["removed"] = true
        let client = fixture([tx(90, other, tether, logs: [removed])], indexes: ["txlist": [item(90)]])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertTrue(page.rows.isEmpty)
    }

    func testWrongChainAndMalformedCursorFailClosed() async throws {
        for (chain, cursor) in [("0x38", nil as String?), ("0x1", "BNB.1234"), ("0x1", "ETH.24&action=x")] {
            let client = fixture([], indexes: [:], chain: chain)
            do {
                _ = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: cursor)
                XCTFail("Invalid chain or cursor")
            } catch {}
        }
    }

    func testEthereumContinuationHasNoDuplicateOrSkippedRows() async throws {
        let keys = Array((89...100).reversed())
        let client = fixture(keys.map { tx($0, other, owner, value: "0x1") }, indexes: ["txlist": keys.map(item)])
        let first = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        let second = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: first.next)
        XCTAssertTrue(first.complete && second.complete)
        XCTAssertEqual(first.rows.count, 6)
        XCTAssertEqual((first.rows + second.rows).map(\.height), keys)
        XCTAssertNil(second.next)
    }

    func testEmptyInternalStreamDoesNotInterruptTheRemainingPages() async throws {
        let keys = Array((92...100).reversed())
        let primary = fixture(keys.map { tx($0, other, owner, value: "0x1") }, indexes: ["txlist": keys.map(item)])
        for message in ["No transactions found", "NOTOK", "rate limited"] {
            let client = ChainClient(get: { url in
                if url.absoluteString.contains("action=txlistinternal") {
                    return ["status": "0", "message": message, "result": [JSON]()] as JSON
                }
                return try await primary.get(url)
            }, rpc: primary.rpc)
            let first = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            let second = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: first.next)
            XCTAssertEqual(first.complete, message == "No transactions found")
            XCTAssertEqual(second.complete, message == "No transactions found")
            XCTAssertEqual((first.rows + second.rows).map(\.height), keys)
        }
    }

    func testEthereumIndexPacingAndRetryAfterAreSharedAcrossStreams() {
        var window = EthereumIndexWindow()
        XCTAssertNil(window.reserve(now: 0))
        XCTAssertEqual(window.reserve(now: 1), 550_000_000)
        XCTAssertNil(window.reserve(now: 550_000_000))
        XCTAssertEqual(window.reserve(now: 999_999_999), 1_100_000_000)
        window.pause(10, now: 1_000_000_000)
        window.pause(1, now: 2_000_000_000)
        XCTAssertEqual(window.reserve(now: 3_000_000_000), 11_000_000_000)
        XCTAssertNil(window.reserve(now: 11_000_000_000))
    }

    func testEthereumPrimarySuccessAndCancellationNeverStartRecovery() async throws {
        var primary = fixture([tx(75, other, owner, value: "0x1")], indexes: ["txlist": [item(75)]])
        primary.ethRecovery = { XCTFail("No missing evidence to recover"); return .live }
        let page = try await EVMHistory.read(primary, network: "ETH", address: owner, cursor: nil)
        XCTAssertEqual(page.rows.map(\.height), [75])
        var cancelled = ChainClient(get: primary.get, rpc: { _,_,_ in throw CancellationError() })
        cancelled.ethRecovery = { XCTFail("Cancellation attempted a fallback"); return .live }
        do {
            _ = try await EVMHistory.read(cancelled, network: "ETH", address: owner, cursor: nil)
            XCTFail("Cancellation was ignored")
        } catch is CancellationError {}
    }

    func testPrunedTransactionAndReceiptRecoverOnlyFromVerifiedMainnet() async throws {
        let index = fixture([], indexes: ["txlist": [item(82)]])
        for chain in ["0x1", "0x38"] {
            let recovery = fixture([tx(82, other, owner, value: "0x123")], indexes: [:], chain: chain)
            var client = ChainClient(get: index.get, rpc: { network, method, args in
                if method == "eth_getTransactionByHash" { return NSNull() }
                if method == "eth_getTransactionReceipt" { throw URLError(.timedOut) }
                return try await index.rpc(network, method, args)
            })
            client.ethRecovery = { recovery }
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertEqual(page.complete, chain == "0x1")
            XCTAssertEqual(page.rows.map(\.delta), chain == "0x1" ? ["291"] : [])
        }
    }

    func testArchiveMustLinkToThePrimaryTransactionAndCannotOverrideConflicts() async throws {
        let index = fixture([tx(82, other, owner, value: "0x123")], indexes: ["txlist": [item(82)]])
        var mismatched = tx(82, other, owner, value: "0x123")
        mismatched["transactionHash"] = word(81)
        let bad = fixture([mismatched], indexes: [:])
        for primaryMissing in [true, false] {
            var client = ChainClient(get: index.get, rpc: { network, method, args in
                if method == "eth_getTransactionReceipt" {
                    if primaryMissing { return NSNull() }
                    return try await bad.rpc(network, method, args)
                }
                return try await index.rpc(network, method, args)
            })
            client.ethRecovery = { primaryMissing ? bad : index }
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertFalse(page.complete)
            XCTAssertTrue(page.rows.isEmpty)
        }
    }

    func testHeadRecoveryRequiresMatchingNetworkAndNeverRepairsAnIncorrectChain() async throws {
        let backup = fixture([tx(82, other, owner, value: "0x123")], indexes: ["txlist": [item(82)]])
        var down = ChainClient(get: backup.get, rpc: { _,_,_ in throw URLError(.timedOut) })
        down.ethRecovery = { backup }
        let page = try await EVMHistory.read(down, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.height), [82])
        var wrong = fixture([], indexes: [:], chain: "0x38")
        wrong.ethRecovery = { backup }
        do {
            _ = try await EVMHistory.read(wrong, network: "ETH", address: owner, cursor: nil)
            XCTFail("Wrong chain was silently replaced")
        } catch {}
    }

    func testDenseEthereumBlockResumesByHashAcrossIndexAndVerificationLimits() async throws {
        let ids = (1...16).map(word)
        var entries = [JSON]()
        var records = [JSON]()
        for id in ids.reversed() {
            var row = item(90)
            row["hash"] = id
            entries.append(row)
            var body = tx(90, other, owner, value: "0x1")
            body["hash"] = id
            body["transactionHash"] = id
            records.append(body)
        }
        entries.append(item(89))
        records.append(tx(89, other, owner, value: "0x2"))
        let client = fixture(records, indexes: ["txlist": entries])
        let first = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertEqual(first.next, "ETH.90." + ids[5])
        let second = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: first.next)
        XCTAssertEqual(second.next, "ETH.90." + ids[11])
        let third = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: second.next)
        XCTAssertTrue(first.complete && second.complete && third.complete)
        XCTAssertNil(third.next)
        XCTAssertEqual((first.rows + second.rows + third.rows).map(\.id), ids + [word(89)])
        for marker in ["ETH.90." + word(33), "ETH.89." + ids[0], "ETH.90.not-a-hash"] {
            do {
                _ = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: marker)
                XCTFail("Missing or invalid anchor accepted")
            } catch {}
        }
        // A saturated expanded index must leave a visible coverage gap
        // while allowing older verified hashes to remain reachable.
        var dense = Array(entries.dropLast())
        dense += Array(repeating: dense[0], count: 128 - dense.count)
        let busy = fixture(records, indexes: ["txlist": dense])
        let partial = try await EVMHistory.read(busy, network: "ETH", address: owner, cursor: nil)
        let more = try await EVMHistory.read(busy, network: "ETH", address: owner, cursor: partial.next)
        XCTAssertFalse(partial.complete || more.complete)
        XCTAssertEqual((partial.rows + more.rows).map(\.id), Array(ids.prefix(12)))
    }

    func testDuplicateTracesCountOnceAndConflictingPathsRemainUnresolved() async throws {
        var trace = item(86)
        trace.merge(["from": contract, "to": owner, "type": "call", "traceId": "24",
                     "isError": "0", "value": "7000"]) { _, new in new }
        for amount in ["7000", "7001"] {
            var duplicate = trace
            duplicate["value"] = amount
            let client = fixture([tx(86, other, contract)], indexes: ["txlistinternal": [trace, duplicate]])
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertEqual(page.complete, amount == "7000")
            XCTAssertEqual(page.rows.map(\.delta), amount == "7000" ? ["7000"] : [])
        }
    }

    func testPagedBNBReconcilesCumulativeAmountAndCountWithGasOnlyApproval() async throws {
        var records = [tx(100, owner, contract, logs: [log(100, 1, other, owner, 100)])]
        records += (94...99).map { tx($0, other, owner, value: "0x2710") }
        let items = (94...100).reversed().map(item)
        let client = fixture(records, indexes: ["direct": items], balance: 18_000, nonce: 1)
        let first = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: nil)
        let second = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: first.next)
        XCTAssertTrue(first.complete && second.complete)
        XCTAssertEqual(first.rows.first?.delta, "-42000")
        XCTAssertTrue(first.rows.allSatisfy { $0.asset == "BNB" })
        XCTAssertEqual(first.rows.count, 6)
        XCTAssertEqual(second.rows.map(\.delta), ["10000"])
        XCTAssertNil(second.next)
    }

    func testBNBUnindexedBalanceOrNonceLeavesCoveragePartial() async throws {
        for (balance, nonce) in [(1,0), (0,1), (0,0)] {
            let client = fixture([], indexes: [:], balance: balance, nonce: nonce)
            let page = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: nil)
            XCTAssertEqual(page.complete, balance == 0 && nonce == 0)
            XCTAssertTrue(page.rows.isEmpty)
        }
    }

    private func denseBNB(_ count: Int) -> ChainClient {
        // The provider order is deliberately different from the hash order
        // used by the local verification queue. An older payment follows.
        var entries = [JSON]()
        var records = [JSON]()
        for n in (1...count).reversed() {
            var entry = item(90)
            entry["hash"] = word(n)
            entries.append(entry)
            var record = n == 1 ? tx(90, owner, contract) : tx(90, other, owner, value: "0x2710")
            record["hash"] = word(n)
            record["transactionHash"] = word(n)
            records.append(record)
        }
        entries.append(item(89))
        records.append(tx(89, other, owner, value: "0x1"))
        return fixture(records, indexes: ["direct": entries], balance: (count - 1) * 10_000 - 42_000 + 1, nonce: 1)
    }

    func testBNBResumesWithinOneSecondByHashAndReconcilesEarlierPages() async throws {
        for count in [7, 12, 17] {
            let client = denseBNB(count)
            let first = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: nil)
            let prefix = "BNB.\(stamp + 90).\(owner).8000.1.1."
            XCTAssertTrue(first.complete)
            XCTAssertEqual(first.rows.map(\.id), (1...6).map(word))
            XCTAssertEqual(first.next, prefix + word(6))
            var rows = first.rows
            var cursor = first.next
            for _ in 0..<2 where cursor != nil {
                let page = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: cursor)
                XCTAssertTrue(page.complete)
                rows += page.rows
                cursor = page.next
            }
            XCTAssertNil(cursor)
            XCTAssertEqual(rows.map(\.id), (1...count).map(word) + [word(89)])
            for bad in [prefix + word(88), prefix + "bad", prefix + word(89)] {
                do {
                    _ = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: bad)
                    XCTFail("Invalid or misplaced BNB anchor accepted")
                } catch {}
            }
        }
    }

    func testSaturatedBNBSecondKeepsGapAndStillReachesOlderPayments() async throws {
        let client = denseBNB(51)
        var cursor: String?
        var ids = [String]()
        for _ in 0..<10 {
            let page = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: cursor)
            XCTAssertFalse(page.complete)
            ids += page.rows.map(\.id)
            cursor = page.next
            if cursor == nil { break }
        }
        XCTAssertNil(cursor)
        // The provider returned 51 down to 2. Never invent the unseen ID.
        XCTAssertEqual(ids, (2...51).map(word) + [word(89)])
    }

    func testZeroFeeBNBCallCountsAsAnOwnedTransactionEvenWithoutANonceField() async throws {
        for hasNonce in [false, true] {
            var call = tx(90, owner, contract)
            call["effectiveGasPrice"] = "0x0"
            if hasNonce { call["nonce"] = "0x0" }
            let client = fixture([call], indexes: ["direct": [item(90)]], nonce: 1)
            let page = try await EVMHistory.read(client, network: "BNB", address: owner, cursor: nil)
            XCTAssertTrue(page.complete)
            XCTAssertEqual(page.rows.map(\.id), [word(90)])
            XCTAssertEqual(page.rows.first?.delta, "0")
            XCTAssertEqual(page.rows.first?.fee, "0")
            XCTAssertEqual(page.rows.first?.nonce, hasNonce ? 0 : nil)
        }
    }

    func testNullableEthereumFieldsAndNumericTokenDecimalsStillVerify() async throws {
        var token = item(90)
        token["blockHash"] = NSNull()
        token["contractAddress"] = tether
        token["tokenDecimal"] = 6
        var record = tx(90, owner, tether, logs: [log(90, 1, owner, other, 42)])
        for key in ["blockTimestamp", "chainId", "effectiveGasPrice", "blobGasPrice", "blobGasUsed"] {
            record[key] = NSNull()
        }
        record["gasPrice"] = "0x3"
        let client = fixture([record], indexes: ["tokentx": [token]])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.asset), ["ETH", "USDT"])
        XCTAssertEqual(page.rows.map(\.delta), ["-63000", "-42"])
        XCTAssertEqual(page.rows.map(\.time), [stamp + 90, stamp + 90])
    }

    func testMalformedOptionalRPCFieldsCannotUseMissingFieldDefaults() async throws {
        for key in ["blockTimestamp", "chainId", "effectiveGasPrice", "blobGasPrice", "blobGasUsed"] {
            var record = tx(90, owner, other, value: "0x5")
            record["gasPrice"] = "0x3"
            record[key] = "0x00"
            let client = fixture([record], indexes: ["txlist": [item(90)]])
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertFalse(page.complete, key)
            XCTAssertTrue(page.rows.isEmpty, key)
        }
    }

    func testBadTokenLogCannotEraseAnIndependentETHCreditOrFee() async throws {
        var bad = log(90, 2, other, owner, 11)
        bad["removed"] = true
        let incoming = tx(90, other, owner, value: "0x12", logs: [log(90, 1, other, owner, 3), bad])
        var call = tx(89, owner, tether)
        call["logs"] = [NSNull()]
        let client = fixture([incoming, call], indexes: ["txlist": [item(90), item(89)]])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.asset), ["ETH", "ETH"])
        XCTAssertEqual(page.rows.map(\.delta), ["18", "-42000"])
        XCTAssertEqual(page.rows.map(\.fee), ["0", "42000"])
    }

    func testBadIndexEntryDoesNotDiscardAdjacentVerifiedHashesOrPoisonOrdering() async throws {
        let base = fixture([tx(94, other, owner, value: "0x1"), tx(93, other, owner, value: "0x2")], indexes: [:])
        var badHash = item(1)
        badHash["hash"] = "not-a-hash"
        for malformed in [NSNull(), badHash] as [Any] {
            let entries: [Any] = [item(94), malformed, item(93)]
            let client = ChainClient(get: { url in
                if url.absoluteString.contains("action=txlist&") {
                    return ["status": "1", "result": entries] as JSON
                }
                return try await base.get(url)
            }, rpc: base.rpc)
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertFalse(page.complete)
            XCTAssertEqual(page.rows.map(\.id), [word(94), word(93)])
        }
    }

    func testEthereumProxyMayFillOnlyAMissingTransactionThatMatchesTheReceipt() async throws {
        let record = tx(91, other, owner, value: "0x2a")
        let base = fixture([record], indexes: ["txlist": [item(91)]])
        for mismatch in ["none", "hash", "blockHash", "from", "to", "chainId"] {
            var recovered = record
            switch mismatch {
            case "hash", "blockHash": recovered[mismatch] = word(88)
            case "from", "to": recovered[mismatch] = contract
            case "chainId": recovered[mismatch] = "0x38"
            default: break
            }
            let client = ChainClient(get: { [self] url in
                if url.absoluteString.contains("module=proxy") {
                    XCTAssertEqual(url.host, "api.routescan.io")
                    XCTAssertEqual(url.query, "module=proxy&action=eth_getTransactionByHash&txhash=" + word(91))
                    return ["jsonrpc": "2.0", "result": recovered] as JSON
                }
                return try await base.get(url)
            }, rpc: { network, method, args in
                if method == "eth_getTransactionByHash" { return NSNull() }
                return try await base.rpc(network, method, args)
            })
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertEqual(page.complete, mismatch == "none", mismatch)
            XCTAssertEqual(page.rows.map(\.delta), mismatch == "none" ? ["42"] : [], mismatch)
        }
    }

    func testEthereumProxyCannotSupplyBothHalvesOrReplaceContradictoryPrimaryData() async throws {
        let record = tx(91, other, owner, value: "0x2a")
        let base = fixture([record], indexes: ["txlist": [item(91)]])
        for missing in [true, false] {
            let client = ChainClient(get: { url in
                if url.absoluteString.contains("module=proxy") { XCTFail("Unexpected proxy request") }
                return try await base.get(url)
            }, rpc: { [self] network, method, args in
                if method == "eth_getTransactionByHash" {
                    if missing { return NSNull() }
                    var conflicting = record
                    conflicting["blockHash"] = word(92)
                    return conflicting
                }
                if missing && method == "eth_getTransactionReceipt" { return NSNull() }
                return try await base.rpc(network, method, args)
            })
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertFalse(page.complete)
            XCTAssertTrue(page.rows.isEmpty)
        }
    }

    private func dataItem(_ n: Int) -> JSON {
        let instant = Date(timeIntervalSince1970: TimeInterval(stamp + n))
        let date = ISO8601DateFormatter().string(from: instant)
        return ["type": "evm_tx", "chainId": "1", "id": word(n), "blockNumber": n,
                "blockHash": word(10_000 + n), "from": other, "to": owner,
                "timestamp": n.isMultiple(of: 2) ? String(date.dropLast()) + ".000Z" : date,
                "value": "9999999999", "status": false]
    }

    private func dataClient(_ base: ChainClient, entries: [Any], end: Int? = nil) -> ChainClient {
        ChainClient(get: { [self] url in
            if url.path.hasSuffix("/transactions") {
                let suffix = end.map { "&blockNumberTo=\($0)" } ?? ""
                XCTAssertEqual(url.absoluteString, "https://api.routescan.io/v2/network/mainnet/evm/1/address/" +
                               owner + "/transactions?categories=evm_tx&sort=desc&limit=25" + suffix)
                return ["items": entries, "link": ["next": "https://example.invalid/do-not-follow"]] as JSON
            }
            XCTAssertEqual(url.host, "api.routescan.io")
            return try await base.get(url)
        }, rpc: base.rpc)
    }

    func testDirectETHOutageDiscoversOnlyVerifiedDataHashesAndRemainsPartial() async throws {
        let records = [tx(92, other, owner, value: "0x2"), tx(91, other, owner, value: "0x1")]
        let base = fixture(records, indexes: [:], unavailable: "txlist")
        let client = dataClient(base, entries: [dataItem(92), dataItem(91), dataItem(91), dataItem(90)])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.id), [word(92), word(91)])
        XCTAssertEqual(page.rows.map(\.delta), ["2", "1"])
        XCTAssertEqual(page.rows.map(\.failed), [false, false])
        XCTAssertNil(page.next)
    }

    func testMalformedDirectETHStreamKeepsPrimaryHashesAndRejectsMixedData() async throws {
        let records = (80...93).map { tx($0, other, owner, value: "0xa") }
        let base = fixture(records, indexes: ["txlist": [item(92), [:]]])
        var extra: [Any] = [NSNull(), dataItem(93), dataItem(92), dataItem(91), dataItem(90)]
        let defects: [(String, Any)] = [("type", "atomic_tx"), ("chainId", "56"), ("id", "bad"),
                                        ("timestamp", "2023-10-01"), ("blockNumber", true),
                                        ("to", contract), ("blockHash", word(2))]
        for (i, defect) in defects.enumerated() {
            var item = dataItem(89 - i)
            item[defect.0] = defect.1
            extra.append(item)
        }
        for n in [92, 90] {
            var conflict = dataItem(n)
            conflict["blockHash"] = word(5)
            extra.append(conflict)
        }
        let client = dataClient(base, entries: extra, end: 93)
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: "ETH.92")
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.height), [92, 91])
    }

    func testFullDirectWindowNeverTriggersExtraDirectLookupOnUnrelatedFailure() async throws {
        let keys = Array((72...83).reversed())
        for unavailable in [nil, "txlistinternal", "tokentx"] as [String?] {
            let base = fixture(keys.map { tx($0, other, owner, value: "0x1") }, indexes: ["txlist": keys.map(item)],
                               unavailable: unavailable)
            let client = ChainClient(get: { url in
                XCTAssertTrue(url.path.hasSuffix("/etherscan/api") || url.path.hasSuffix("/internal-operations") ||
                              (unavailable == "tokentx" && url.path.hasSuffix("/erc20-transfers")))
                return try await base.get(url)
            }, rpc: base.rpc)
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertEqual(page.complete, unavailable == nil)
            XCTAssertEqual(page.rows.map(\.height), Array(keys.prefix(6)))
        }
    }

    func testSilentShortOrEmptyNativeIndexRecoversVerifiedDirectHashes() async throws {
        for primary in [[], [item(93)]] as [[JSON]] {
            let records = [tx(93, other, owner, value: "0x2"), tx(92, other, owner, value: "0x3")]
            let base = fixture(records, indexes: ["txlist": primary])
            let client = dataClient(base, entries: [dataItem(93), dataItem(92)])
            let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertTrue(page.complete)
            XCTAssertEqual(page.rows.map(\.delta), ["2", "3"])
        }
    }

    func testFullSupplementalWindowCarriesItsOwnBlockBoundary() async throws {
        let base = fixture([tx(93, other, owner, value: "0x1"), tx(91, other, owner, value: "0x2")], indexes: [:])
        let entries = [dataItem(93)] + Array(repeating: dataItem(91), count: 24)
        let page = try await EVMHistory.read(dataClient(base, entries: entries), network: "ETH",
                                             address: owner, cursor: nil)
        XCTAssertEqual(page.rows.map(\.height), [93])
        XCTAssertEqual(page.next, "ETH.91")
        let second = try await EVMHistory.read(dataClient(base, entries: [dataItem(91)], end: 92), network: "ETH",
                                               address: owner, cursor: page.next)
        XCTAssertEqual(second.rows.map(\.height), [91])
        XCTAssertNil(second.next)
    }

    private func operation(_ n: Int, index: Int = 0, amount: String = "70", success: Bool = true) -> JSON {
        ["chainId": "1", "timestamp": dataItem(n)["timestamp"]!, "blockNumber": n,
         "txHash": word(n), "from": contract, "to": owner, "type": "CALL", "value": amount,
         "opIndex": index, "status": success]
    }

    private func operationsClient(_ base: ChainClient, _ entries: [JSON], before: Int? = nil) -> ChainClient {
        ChainClient(get: { [self] url in
            if url.path.hasSuffix("/internal-operations") {
                let suffix = before.map { n in
                    "&timestampTo=" + ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(stamp + n + 1)))
                } ?? ""
                XCTAssertEqual(url.absoluteString, "https://api.routescan.io/v2/network/mainnet/evm/1/address/" +
                               owner + "/internal-operations?sort=desc&limit=25" + suffix)
                return ["items": entries] as JSON
            }
            return try await base.get(url)
        }, rpc: { [self] network, method, values in
            if let before, method == "eth_getBlockByNumber", values.first as? String == hex(before) {
                return ["number": hex(before), "timestamp": hex(stamp + before), "hash": word(10_000 + before)]
            }
            return try await base.rpc(network, method, values)
        })
    }

    func testRecoveredInternalPaymentsNeedSuccessfulOperationAndParent() async throws {
        let base = fixture([tx(93, other, contract), tx(92, other, contract, failed: true),
                            tx(91, other, contract)], indexes: [:], unavailable: "txlistinternal")
        let entries = [operation(93), operation(93), operation(93, index: 1, amount: "3"),
                       operation(92), operation(91, success: false)]
        let page = try await EVMHistory.read(operationsClient(base, entries), network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.id), [word(93)])
        XCTAssertEqual(page.rows.map(\.delta), ["73"])
    }

    func testUntrustedOrConflictingInternalOperationsStayOutOfActivity() async throws {
        let base = fixture([tx(93, other, contract)], indexes: [:])
        for defect in [("status", 1), ("chainId", "56"), ("opIndex", true), ("type", "delegatecall"),
                       ("to", other), ("timestamp", "invalid")] as [(String, Any)] {
            var malformed = operation(93)
            malformed[defect.0] = defect.1
            let page = try await EVMHistory.read(operationsClient(base, [malformed]), network: "ETH", address: owner, cursor: nil)
            XCTAssertFalse(page.complete)
            XCTAssertTrue(page.rows.isEmpty)
        }
        let conflict = operationsClient(base, [operation(93), operation(93, amount: "71")])
        let page = try await EVMHistory.read(conflict, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertTrue(page.rows.isEmpty)
    }

    func testOlderInternalRecoveryDoesNotAddPrimaryTracesTwice() async throws {
        var trace = item(91)
        trace.merge(["from": contract, "to": owner, "type": "call", "traceId": "0_1",
                     "isError": "0", "value": "70"]) { _, new in new }
        let base = fixture([tx(91, other, contract), tx(90, other, contract)], indexes: ["txlistinternal": [trace]])
        let client = operationsClient(base, [operation(93), operation(91), operation(90)], before: 91)
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: "ETH.91")
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.height), [91,90])
        XCTAssertEqual(page.rows.map(\.delta), ["70","70"])
    }

    func testNativeDenseWindowCanPassTheOld128RowCeiling() async throws {
        var entries = [JSON](), records = [JSON]()
        for id in (1...129).reversed().map(word) {
            var entry = item(90), record = tx(90, other, owner, value: "0x1")
            entry["hash"] = id
            record["hash"] = id
            record["transactionHash"] = id
            entries.append(entry)
            records.append(record)
        }
        let client = fixture(records, indexes: ["txlist": entries])
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.id), (1...6).map(word))
        XCTAssertEqual(page.next, "ETH.90." + word(6))
    }

    func testOversizedETHDataResponseDoesNotReplaceAnExistingIndexRow() async throws {
        let base = fixture([tx(92, other, owner, value: "0x1"), tx(91, other, owner, value: "0x2")],
                           indexes: ["txlist": [item(92), [:]]])
        let client = dataClient(base, entries: Array(repeating: dataItem(91), count: 26))
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertEqual(page.rows.map(\.height), [92])
    }

    private actor HistoryActivity {
        private(set) var peak = 0
        private var current = 0
        private(set) var crossChecked = false
        func enter() { current += 1; peak = max(current, peak) }
        func leave() { current -= 1 }
        func checked() { crossChecked = true }
    }

    func testETHReceiptPairsAreBoundedAndAdvanceWhileOthersAreInFlight() async throws {
        let meter = HistoryActivity()
        let keys = Array((95...100).reversed())
        let base = fixture(keys.map { tx($0, other, owner, value: "0x1") }, indexes: ["txlist": keys.map(item)])
        let client = ChainClient(get: base.get, rpc: { network, method, args in
            if ["eth_getTransactionReceipt", "eth_getTransactionByHash"].contains(method) {
                await meter.enter()
                try await Task.sleep(nanoseconds: 12_000_000)
                await meter.leave()
            }
            return try await base.rpc(network, method, args)
        })
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        let peak = await meter.peak
        XCTAssertLessThanOrEqual(peak, 6)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.height), keys)
    }

    func testETHRepairStartsWhileTokenIndexIsStillWaiting() async throws {
        let meter = HistoryActivity()
        let base = fixture([tx(91, other, owner, value: "0x21")], indexes: [:], unavailable: "txlist")
        let client = ChainClient(get: { [self] url in
            if url.path.hasSuffix("/transactions") {
                await meter.checked()
                return ["items": [dataItem(91)], "link": JSON()] as JSON
            }
            if url.absoluteString.contains("action=tokentx") {
                for _ in 0..<100 {
                    if await meter.crossChecked { break }
                    try await Task.sleep(nanoseconds: 5_000_000)
                }
                let ready = await meter.crossChecked
                XCTAssertTrue(ready, "USDT stalled direct ETH discovery")
            }
            return try await base.get(url)
        }, rpc: base.rpc)
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertTrue(page.complete)
        XCTAssertEqual(page.rows.map(\.delta), ["33"])
    }

    private func tokenData(_ n: Int) -> JSON {
        ["chainId": "1", "timestamp": dataItem(n)["timestamp"]!, "blockNumber": n, "txHash": word(n),
         "from": other, "to": owner, "tokenAddress": tether, "tokenDecimals": 6,
         "amount": "99999999999999", "logIndex": 1]
    }

    private func tokenDataClient(_ base: ChainClient, entries: [JSON], more: Bool = false) -> ChainClient {
        ChainClient(get: { [self] url in
            if url.path.hasSuffix("/erc20-transfers") {
                XCTAssertEqual(url.absoluteString, "https://api.routescan.io/v2/network/mainnet/evm/1/address/" +
                               owner + "/erc20-transfers?limit=25")
                let link: JSON = more ? ["nextToken": "untrusted"] : [:]
                return ["items": entries, "link": link] as JSON
            }
            return try await base.get(url)
        }, rpc: base.rpc)
    }

    func testUSDTOutageUsesPinnedTokenReceiptAndKeepsETH() async throws {
        let records = [tx(92, other, owner, value: "0x3"), tx(90, other, tether, logs: [log(90, 1, other, owner, 42)])]
        let base = fixture(records, indexes: ["txlist": [item(92)]], unavailable: "tokentx")
        var unrelated = tokenData(91)
        unrelated["tokenAddress"] = contract
        let rows = [unrelated, tokenData(90), tokenData(90)]
        for more in [false, true] {
            let client = tokenDataClient(base, entries: rows, more: more)
            let result = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertEqual(result.complete, !more)
            XCTAssertEqual(result.rows.map(\.asset), ["ETH", "USDT"])
            XCTAssertEqual(result.rows.map(\.delta), ["3", "42"])
            XCTAssertNil(result.next)
        }
    }

    func testMissingOrUnrelatedTokenEvidenceNeverCompletesAReplacement() async throws {
        let base = fixture([tx(91, other, owner, value: "0x1"), tx(90, other, tether)],
                           indexes: ["txlist": [item(91)]], unavailable: "tokentx")
        for (key, value) in [("chainId", "56"), ("tokenDecimals", 18), ("to", contract),
                             ("txHash", word(87)), ("amount", "5")] as [(String, Any)] {
            var entry = tokenData(90)
            entry[key] = value
            let client = tokenDataClient(base, entries: [entry])
            let result = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
            XCTAssertFalse(result.complete, key)
            XCTAssertEqual(result.rows.map(\.id), [word(91)])
        }
    }

    func testIncomingLogWithNoDirectPaymentCannotCloseAnUnrelatedDirectIndexGap() async throws {
        let base = fixture([tx(91, other, tether, logs: [log(91, 1, other, owner, 7)])],
                           indexes: ["txlist": [item(91)]])
        let result = try await EVMHistory.read(base, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(result.complete)
        XCTAssertEqual(result.rows.map(\.asset), ["USDT"])
        XCTAssertEqual(result.rows.map(\.delta), ["7"])
    }

    func testMismatchedTransactionAndReceiptPositionCannotShowAnETHCredit() async throws {
        let base = fixture([tx(91, other, owner, value: "0x2")], indexes: ["txlist": [item(91)]])
        let client = ChainClient(get: base.get, rpc: { network, method, args in
            let response = try await base.rpc(network, method, args)
            guard var record = response as? JSON, method.hasPrefix("eth_getTransaction") else { return response }
            record["transactionIndex"] = method == "eth_getTransactionReceipt" ? "0x4" : "0x5"
            return record
        })
        let page = try await EVMHistory.read(client, network: "ETH", address: owner, cursor: nil)
        XCTAssertFalse(page.complete)
        XCTAssertTrue(page.rows.isEmpty)
    }
}
