import Foundation
import CoreFoundation

/// Plain value inside the encrypted, single-wallet record. Only the serial
/// store may commit it. A positive method result is provisional until then.
/// Display data cannot supply spendable outputs or authorise a transaction.
struct WalletState: Codable {
    // Local calendar days, independent of the balance cache. These dates
    // describe a reminder and have no role in wallet authentication.
    private struct Folio: Codable {
        let checked: Int64
        let months: Int64
        let anchor: Int64

        var valid: Bool {
            guard checked == 0 || Self.isDay(checked) else { return false }
            switch months {
            case 0: return anchor == 0
            case 3, 6, 12: return Self.isDay(anchor)
            default: return false
            }
        }

        private static func isDay(_ value: Int64) -> Bool {
            guard (20_000_101...99_991_231).contains(value) else { return false }
            let year = value / 10_000
            let month = value / 100 % 100
            let day = value % 100
            let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            switch month {
            case 2: return day >= 1 && day <= (leap ? 29 : 28)
            case 4, 6, 9, 11: return (1...30).contains(day)
            case 1, 3, 5, 7, 8, 10, 12: return (1...31).contains(day)
            default: return false
            }
        }
    }

    private struct Balance: Codable {
        let sats: Int64
        let milliseconds: Int64
        let history: String

        var valid: Bool {
            (0...WalletState.maxSats).contains(sats) && milliseconds > 0 &&
                (1...2_000_000).contains(history.utf8.count)
        }
    }

    private enum Invalid: Error { case argument, owner, record }
    private static let maxSats: Int64 = 2_100_000_000_000_000
    private static let maxJournal = 512 * 1024

    private(set) var address: String?
    private var balance: Balance?
    private var folio: Folio?
    // Keep all holds in the original format for earlier versions. The dated
    // copy is optional and must describe exactly the same payment(s).
    private var journal: String
    private var datedJournal: String?
    private var activeJournal: String { datedJournal ?? journal }
    // An optional, encrypted side record binds the approved return ID and
    // rate to the original payment. No second reservation or signed bytes.
    private var bitcoinReturns: [String: String]?
    // Each asset's ordered reservations and balance caps share the encrypted
    // wallet record. No signed payload or private key is stored.
    private var nativeHolds: [String: String]?
    var hasPending: Bool { !journal.isEmpty || nativeHolds?.isEmpty == false }

    private static let maxHolds = 64
    // USDT has the longest standard core, before the optional recovery fields.
    private static let standardBytes = 66 + 4 * 78 + 19 + 10 + 6
    // A custom reservation can contain two full issued-currency amounts.
    private static let maxHoldBytes = 900
    private static let maxQueueBytes = maxHolds * (maxHoldBytes + 1) - 1

    private static func decimal(_ value: Substring, upTo limit: String, positive: Bool = false) -> Bool {
        let bytes = value.utf8
        guard !bytes.isEmpty, bytes.count <= limit.utf8.count,
              bytes.first != 48 || (!positive && bytes.count == 1),
              bytes.allSatisfy({ (48...57).contains($0) }) else { return false }
        return bytes.count < limit.utf8.count || !limit.utf8.lexicographicallyPrecedes(bytes)
    }

    // Separate immutable payment data from network-specific expiry bounds
    // and the identity of a user-approved, same-nonce cancellation.
    private struct Hold {
        let core: Substring
        let fields: [Substring]
        let suffix: Substring
        var replacement: Substring?
        var gasPrice: UInt64 = 0
    }

    private static let solAlphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8

    private static func hold(_ symbol: String, _ row: Substring) -> Hold? {
        guard (1...maxHoldBytes).contains(row.utf8.count) else { return nil }
        let boundary = row.firstIndex(of: "~") ?? row.endIndex
        let core = row[..<boundary]
        guard let fields = holdFields(symbol, core) else { return nil }
        var result = Hold(core: core, fields: fields, suffix: row[boundary...])
        if boundary == row.endIndex { return result }
        guard fields.count == 7 || fields.count == 15 else { return nil }
        let meta = result.suffix.dropFirst().split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        switch symbol {
        case "SOL":
            guard meta.count == 3, meta[0] == "S",
                  decimal(meta[1], upTo: "9223372036854775807", positive: true),
                  (32...44).contains(meta[2].utf8.count),
                  meta[2].utf8.allSatisfy({ solAlphabet.contains($0) }) else { return nil }
        case "XRP":
            guard meta.count == 2, meta[0] == "X",
                  decimal(meta[1], upTo: "4294967295", positive: true) else { return nil }
        case "ETH", "USDT", "BNB":
            let ceiling = symbol == "BNB" ? "10000000000" : "300000000000"
            guard meta.count == 3, meta[0] == "R", meta[1] != fields[0],
                  validNativeID(symbol, String(meta[1])),
                  decimal(meta[2], upTo: ceiling, positive: true),
                  let price = UInt64(meta[2]) else { return nil }
            result.replacement = meta[1]
            result.gasPrice = price
        default: return nil
        }
        return result
    }

    private static func holdFields(_ symbol: String, _ row: Substring) -> [Substring]? {
        let fields = row.split(separator: ":", maxSplits: 15, omittingEmptySubsequences: false)
        guard let first = fields.first, validNativeID(symbol, String(first)) else { return nil }
        if fields.count == 1 { return fields } // Legacy ID only.
        let intMax = "9223372036854775807"
        let limit = symbol == "SOL" || symbol == "XRP" ? intMax :
            "115792089237316195423570985008687907853269984665640564039457584007913129639935"
        // Extended records append operation, token identity, scale, recipient,
        // destination tag and account funding to the usual reservation.
        if fields.count == 15 {
            let trust = fields[7] == "L"
            let tokenMax = symbol == "SOL" ? String(UInt64.max) :
                (symbol == "XRP" ? String(repeating: "9", count: 192) : limit)
            guard symbol != "USDT", (fields[7] == "T" || trust),
                  trust ? fields[1] == "-" : decimal(fields[1], upTo: tokenMax),
                  decimal(fields[2], upTo: limit),
                  decimal(fields[4], upTo: tokenMax, positive: true),
                  decimal(fields[5], upTo: limit, positive: true),
                  decimal(fields[6], upTo: "4294967295", positive: true),
                  let bytes = Data(base64Encoded: String(fields[9])),
                  bytes.base64EncodedString() == fields[9], let currency = String(data: bytes, encoding: .ascii),
                  decimal(fields[11], upTo: "255"),
                  decimal(fields[14], upTo: intMax),
                  !trust || (symbol == "XRP" && fields[8] == fields[12] && fields[13] == "-"),
                  symbol == "XRP" || fields[13] == "-",
                  symbol == "SOL" || trust || fields[14] == "0" else { return nil }
            let token = ["network": symbol.lowercased(), "address": String(fields[8]),
                         "currency": currency, "symbol": String(fields[10])]
            var recipient = token
            recipient["address"] = String(fields[12])
            if symbol == "ETH" { recipient["network"] = "bnb" } // Same address format, no asset exclusion.
            guard (try? TokenFields.checked([token])) != nil,
                  (try? TokenFields.checked([recipient])) != nil else { return nil }
            switch symbol {
            case "SOL":
                guard fields[3] == "-", let fee = Int64(fields[5]), let rent = Int64(fields[14]),
                      let gas = Int64(fields[2]), fee <= Int64.max - rent,
                      gas <= Int64.max - fee - rent else { return nil }
            case "XRP":
                guard fields[11] == "96", fields[4].count >= 16,
                      fields[4].dropFirst(16).allSatisfy({ $0 == "0" }),
                      fields[13] == "-" || decimal(fields[13], upTo: "4294967295"),
                      decimal(fields[3], upTo: "4294967295", positive: true) else { return nil }
            default: guard decimal(fields[3], upTo: intMax) else { return nil }
            }
            return fields
        }
        guard row.utf8.count <= standardBytes, decimal(fields[1], upTo: limit) else { return nil }
        if fields.count == (symbol == "USDT" ? 3 : 2) {
            return symbol != "USDT" || decimal(fields[2], upTo: limit) ? fields : nil
        }
        // id:cap:gasCap:nonce:amount:fee:time. Time is for display only.
        guard fields.count == 7,
              symbol == "USDT" ? decimal(fields[2], upTo: limit) : fields[2] == "-",
              decimal(fields[4], upTo: limit, positive: true),
              decimal(fields[5], upTo: limit, positive: true),
              decimal(fields[6], upTo: "4294967295", positive: true) else { return nil }
        switch symbol {
        case "SOL":
            guard fields[3] == "-", let cap = Int64(fields[1]), let amount = Int64(fields[4]),
                  let fee = Int64(fields[5]), amount <= Int64.max - fee,
                  cap <= Int64.max - fee - amount else { return nil }
        case "XRP": guard decimal(fields[3], upTo: "4294967295", positive: true) else { return nil }
        default: guard decimal(fields[3], upTo: intMax) else { return nil }
        }
        return fields
    }

    private struct NetworkHolds {
        private var ids = Set<Substring>()
        private var nonces = Set<Substring>()
        private var legacy = false

        mutating func insert(_ row: Hold) -> Bool {
            let fields = row.fields
            // A pre-upgrade hold has no sequence context, so it must remain
            // alone on its network until the original transaction settles.
            guard !legacy else { return false }
            legacy = fields.count != 7 && fields.count != 15
            guard (!legacy || ids.isEmpty), ids.insert(fields[0]).inserted else { return false }
            if let replacement = row.replacement, !ids.insert(replacement).inserted { return false }
            return legacy || fields[3] == "-" || nonces.insert(fields[3]).inserted
        }
    }

    private static func queue(_ raw: String) -> [Substring] {
        raw.isEmpty ? [] : raw.split(separator: "|", maxSplits: maxHolds, omittingEmptySubsequences: false)
    }

    private static func validHolds(_ saved: [String: String]) -> Bool {
        guard saved.count <= 5 else { return false }
        var networks: [String: NetworkHolds] = [:]
        for (symbol, raw) in saved {
            guard (3...4).contains(symbol.utf8.count), (1...maxQueueBytes).contains(raw.utf8.count) else { return false }
            let rows = queue(raw)
            guard rows.count <= maxHolds else { return false }
            let network = symbol == "USDT" ? "ETH" : symbol
            for row in rows {
                guard let entry = hold(symbol, row),
                      networks[network, default: NetworkHolds()].insert(entry) else { return false }
            }
        }
        return true
    }

    // Keep the original USDT core budget with room for recovery metadata.
    // The per-row parser independently enforces the 900-byte combined limit.
    private static func queueFits(_ symbol: String, _ raw: String) -> Bool {
        guard raw.utf8.count <= maxQueueBytes else { return false }
        if symbol != "USDT" { return true }
        let used = queue(raw).reduce(0) { $0 + $1.prefix(while: { $0 != "~" }).utf8.count + 1 }
        return used <= maxHolds * (standardBytes + 1)
    }

    // Append, amend or settle exactly one reservation. An EVM cancellation
    // can only be attached to a previously stored payment. It cannot change
    // inputs. Ordinary writes only permit strictly higher cancellation bids.
    private static func validHoldChange(_ symbol: String, _ old: String, _ next: String, undo: Bool) -> Bool {
        // For a definitive pre-handoff failure Dart may undo exactly one
        // marker edit. Validate it as the reverse of a legal price increase.
        // The storage CAS itself always compares against the current record.
        let before = queue(undo ? next : old), after = queue(undo ? old : next)
        guard !undo || before.count == after.count else { return false }
        if after.count == before.count + 1, let row = after.last {
            guard let appended = hold(symbol, row), appended.replacement == nil else { return false }
            return after.starts(with: before)
        }
        if after.count == before.count {
            guard symbol == "ETH" || symbol == "BNB" || symbol == "USDT" else { return false }
            var amended = false
            for i in before.indices where !before[i].utf8.elementsEqual(after[i].utf8) {
                guard !amended, let previous = hold(symbol, before[i]), let updated = hold(symbol, after[i]),
                      previous.core.utf8.elementsEqual(updated.core.utf8),
                      let id = updated.replacement, id != previous.replacement,
                      updated.gasPrice > previous.gasPrice else { return false }
                amended = true
            }
            return amended
        }
        guard before.count == after.count + 1 else { return false }
        var removed = after.count
        while removed > 0 && before[removed] == after[removed - 1] { removed -= 1 }
        if before.prefix(removed).elementsEqual(after.prefix(removed)) { return true }

        // SOL can settle out of order. Older caps predate this debit and
        // must all move by the same cost, floored at zero. The unchanged
        // path above also covers an attempt abandoned before broadcast.
        guard symbol == "SOL", let settled = hold(symbol, before[removed])?.fields,
              settled.count == 7 || settled.count == 15,
              let amount = UInt64(settled[4]), let fee = UInt64(settled[5]) else { return false }
        let custom = settled.count == 15
        let funding = custom ? UInt64(settled[14]) : amount
        guard let funding = funding else { return false }
        return [true, false].contains { success in
            let cost = fee + (success ? funding : 0)
            return (0..<removed).allSatisfy { i in
                guard let pending = hold(symbol, before[i]) else { return false }
                let original = pending.fields
                guard original.count == 7 || original.count == 15 else { return false }
                var updated = original.map(String.init)
                let index = original.count == 7 ? 1 : 2
                guard let gas = UInt64(original[index]) else { return false }
                updated[index] = String(gas - min(gas, cost))
                if success && custom && original.count == 15 && original[8] == settled[8] {
                    guard let balance = UInt64(original[1]) else { return false }
                    updated[1] = String(balance - min(balance, amount))
                }
                let expected = updated.joined(separator: ":") + String(pending.suffix)
                return expected.utf8.elementsEqual(after[i].utf8)
            }
        }
    }

    private static func validNativeID(_ symbol: String, _ id: String) -> Bool {
        switch symbol {
        case "ETH", "BNB", "USDT":
            return id.hasPrefix("0x") && hex(String(id.dropFirst(2)), length: 64)
        case "SOL":
            return (64...88).contains(id.utf8.count) && id.utf8.allSatisfy { solAlphabet.contains($0) }
        case "XRP":
            return id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
        default: return false
        }
    }

    init() { journal = "" }

    // A missing or damaged journal is never treated as an empty one.
    // A malformed optional display cache can be discarded independently.
    private enum CodingKeys: String, CodingKey {
        case address, balance, journal, datedJournal, folio, nativeHolds, bitcoinReturns
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        address = try values.decodeIfPresent(String.self, forKey: .address)
        journal = try values.decode(String.self, forKey: .journal)
        if values.contains(.nativeHolds) {
            let saved = try values.decode([String: String].self, forKey: .nativeHolds)
            guard Self.validHolds(saved) else { throw Invalid.record }
            nativeHolds = saved
        }
        balance = try? values.decode(Balance.self, forKey: .balance)
        if balance?.valid != true { balance = nil }
        guard let index = Self.checkedJournal(journal, allowDates: false) else { throw Invalid.record }
        if values.contains(.bitcoinReturns) {
            let saved = try values.decode([String: String].self, forKey: .bitcoinReturns)
            guard index.allows(saved) else { throw Invalid.record }
            bitcoinReturns = saved.isEmpty ? nil : saved
        }
        if values.contains(.datedJournal) {
            let dated = try values.decode(String.self, forKey: .datedJournal)
            guard !journal.isEmpty, Self.checkedJournal(dated) != nil,
                  Self.withoutDates(dated).utf8.elementsEqual(journal.utf8)
            else { throw Invalid.record }
            datedJournal = dated
        }
        if let bound = address {
            guard Self.validOwner(bound) else { throw Invalid.record }
            // Legacy wallets have no Folio field. Ignore damaged optional
            // metadata and never carry it across a new owner binding.
            if let saved = try? values.decode(Folio.self, forKey: .folio), saved.valid {
                folio = saved
            }
        } else if hasPending || balance != nil {
            throw Invalid.record
        }
    }

    /// 'pending' with an address is the first call after an authenticated
    /// save/open. Only that call can bind an empty state to its derived owner.
    /// A locked presence check for deletion discloses no transaction data.
    mutating func invoke(_ method: String, _ args: Any?) throws -> Any? {
        switch method {
        case "pending":
            if args == nil || args is NSNull { return hasPending ? "pending" : "" }
            guard let owner = args as? String, Self.validOwner(owner) else {
                throw Invalid.argument
            }
            if address == nil { address = owner }
            try requireOwner(owner)
            return activeJournal

        case "readBitcoinReturns":
            try requireOwner(args)
            return bitcoinReturns ?? [:]

        case "markBitcoinReturn":
            guard let parts = args as? [String], parts.count == 4 else { throw Invalid.argument }
            try requireOwner(parts[0])
            let original = parts[2], marker = parts[3]
            guard Self.hex(original, length: 64), Self.returnID(marker) != nil else {
                throw Invalid.argument
            }
            guard parts[1].utf8.count <= Self.maxJournal,
                  activeJournal.utf8.elementsEqual(parts[1].utf8) else { return false }
            var saved = bitcoinReturns ?? [:]
            if let previous = saved[original] {
                // Only the exact same return can be retried after reply loss.
                return previous.utf8.elementsEqual(marker.utf8)
            }
            saved[original] = marker
            guard let index = Self.checkedJournal(activeJournal), index.allows(saved) else { return false }
            bitcoinReturns = saved
            return true

        case "readNativeHolds":
            try requireOwner(args)
            return nativeHolds ?? [:]

        case "replaceNativeHold":
            guard let parts = args as? [String],
                  parts.count == 4 || (parts.count == 5 && parts[4] == "undo-preflight") else {
                throw Invalid.argument
            }
            try requireOwner(parts[0])
            let symbol = parts[1], old = parts[2], next = parts[3]
            guard (3...4).contains(symbol.utf8.count), Self.queueFits(symbol, old),
                  Self.queueFits(symbol, next) else {
                throw Invalid.argument
            }
            var saved = nativeHolds ?? [:]
            guard (saved[symbol] ?? "").utf8.elementsEqual(old.utf8) else { return false }
            guard Self.validHoldChange(symbol, old, next, undo: parts.count == 5) else { throw Invalid.argument }
            if next.isEmpty { saved.removeValue(forKey: symbol) }
            else { saved[symbol] = next }
            guard Self.validHolds(saved) else { return false }
            nativeHolds = saved.isEmpty ? nil : saved
            return true

        case "pendingRate":
            // There is no pre-11.76 transaction-ID-only journal on iOS.
            guard let id = args as? String, Self.hex(id, length: 64) else {
                throw Invalid.argument
            }
            return nil

        case "replacePending":
            guard let parts = args as? [String], parts.count == 3 else {
                throw Invalid.argument
            }
            try requireOwner(parts[0])
            // Do not parse and re-encode before the comparison. The phase,
            // nonce, row order, and exact input order are all significant.
            guard parts[1].utf8.count <= Self.maxJournal,
                  activeJournal.utf8.elementsEqual(parts[1].utf8) else { return false }
            guard let index = Self.checkedJournal(parts[2]) else { throw Invalid.argument }
            let compatible = Self.withoutDates(parts[2])
            guard Self.checkedJournal(compatible, allowDates: false) != nil else { throw Invalid.argument }
            // Settle each return with its own original. Acknowledgements,
            // unrelated new attempts and partial settlement keep the rest.
            if let saved = bitcoinReturns {
                let remaining = saved.filter { index.ids.contains($0.key) }
                guard index.allows(remaining) else { return false }
                bitcoinReturns = remaining.isEmpty ? nil : remaining
            }
            journal = compatible
            datedJournal = compatible == parts[2] ? nil : parts[2]
            return true

        case "readFolio":
            try requireOwner(args)
            return [folio?.checked ?? 0, folio?.months ?? 0, folio?.anchor ?? 0] as [Int64]

        case "writeFolio":
            guard let parts = args as? [Any], parts.count == 4,
                  let checked = Self.integer(parts[1]),
                  let months = Self.integer(parts[2]),
                  let anchor = Self.integer(parts[3]) else { throw Invalid.argument }
            try requireOwner(parts[0])
            let next = Folio(checked: checked, months: months, anchor: anchor)
            guard next.valid else { throw Invalid.argument }
            folio = next
            return true

        case "readBalance":
            try requireOwner(args)
            guard let cached = balance else { return nil }
            return [cached.sats, cached.milliseconds, cached.history] as [Any]

        case "writeBalance":
            guard let parts = args as? [Any], parts.count == 4,
                  let sats = Self.integer(parts[1]),
                  let time = Self.integer(parts[2]),
                  let history = parts[3] as? String else { throw Invalid.argument }
            try requireOwner(parts[0])
            let next = Balance(sats: sats, milliseconds: time, history: history)
            guard next.valid else { throw Invalid.argument }
            balance = next
            return true

        default:
            throw Invalid.argument
        }
    }

    private func requireOwner(_ value: Any?) throws {
        guard let bound = address, let owner = value as? String,
              bound.utf8.elementsEqual(owner.utf8) else { throw Invalid.owner }
    }

    // The wallet derives a checksummed mainnet P2WPKH address in Dart.
    // This boundary checks its shape and binds subsequent calls byte for byte.
    private static func validOwner(_ owner: String) -> Bool {
        let alphabet = "qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8
        return owner.utf8.count == 42 && owner.hasPrefix("bc1q") &&
            owner.utf8.dropFirst(4).allSatisfy { alphabet.contains($0) }
    }

    // New journal rows keep a canonical public destination for exact retries.
    // The Dart parser verifies the checksum, payment script and transaction ID.
    private static func validRecipient(_ text: String) -> Bool {
        let count = text.utf8.count
        if text.hasPrefix("bc1q") || text.hasPrefix("bc1p") {
            guard count == 62 || (count == 42 && text.hasPrefix("bc1q")) else { return false }
            let alphabet = "qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8
            return text.utf8.dropFirst(4).allSatisfy { alphabet.contains($0) }
        }
        guard (26...35).contains(count), text.hasPrefix("1") || text.hasPrefix("3") else { return false }
        let alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8
        return text.utf8.allSatisfy { alphabet.contains($0) }
    }

    // Bits 0–2 keep their existing meanings, bit 3 disables haptics,
    // and bits 4–5 select a fixed inactivity limit.
    static func displayOptions(_ raw: Any?) -> Int? {
        guard let raw = raw, let bits = integer(raw), (0...63).contains(bits) else { return nil }
        return Int(bits)
    }

    // Pack the currency only for transport. Keep the original option bits
    // readable by older builds and by the pre-unlock Reduce Motion check.
    private static let fiatCurrencies = ["USD", "AUD", "EUR"]

    static func preferenceBits(display: Any?, currency: Any?) -> Int {
        let flags = displayOptions(display ?? 0) ?? 1
        let code = fiatCurrencies.firstIndex(of: currency as? String ?? "") ?? 0
        return flags | (code << 6)
    }

    static func splitPreferences(_ raw: Any?) -> (display: Int, currency: String)? {
        guard let raw = raw, let n = integer(raw), (0...191).contains(n) else { return nil }
        return (Int(n) & 63, fiatCurrencies[Int(n) >> 6])
    }

    private static func integer(_ value: Any) -> Int64? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              ["c", "s", "i", "l", "q", "C", "S", "I", "L", "Q"].contains(String(cString: n.objCType))
        else { return nil }
        return Int64(n.stringValue)
    }

    private static func hex(_ value: String, length: Int) -> Bool {
        value.utf8.count == length && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    // On a validated row only the recipient may be followed by a timestamp
    // and a closing bracket. Leave order, input keys, nonce and phase intact.
    private static func withoutDates(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\",[0-9]{13,15}\\]", with: "\"]", options: .regularExpression)
    }

    private static func returnID(_ marker: String) -> String? {
        guard (66...69).contains(marker.utf8.count) else { return nil }
        let pair = marker.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2, hex(String(pair[0]), length: 64), pair[0].contains(where: { $0 != "0" }),
              decimal(pair[1], upTo: "1000", positive: true) else { return nil }
        return String(pair[0])
    }

    // Derive these indexes while validating the exact journal. No metadata
    // can make a missing, legacy or still-preparing row eligible for return.
    private struct JournalIndex {
        var ids = Set<String>()
        var eligible = Set<String>()
        var sources = Set<String>()

        func allows(_ markers: [String: String]) -> Bool {
            guard markers.count <= eligible.count else { return false }
            var seen = Set<String>()
            for (id, marker) in markers {
                guard WalletState.hex(id, length: 64), eligible.contains(id),
                      let returned = WalletState.returnID(marker),
                      !ids.contains(returned), !sources.contains(returned),
                      seen.insert(returned).inserted else { return false }
            }
            return true
        }
    }

    // Keep the exact ASCII wire record. Dart's Outbox.decode is the source
    // of truth for payment rules, canonical encoding and reconciliation.
    // Validate framing, row bounds and ownership of reserved inputs here.
    private static func checkedJournal(_ raw: String, allowDates: Bool = true) -> JournalIndex? {
        var result = JournalIndex()
        if raw.isEmpty { return result }
        guard (3...maxJournal).contains(raw.utf8.count), raw.first == "[", raw.last == "]",
              raw.utf8.allSatisfy({ (33...126).contains($0) && $0 != 92 }),
              let parsed = try? JSONSerialization.jsonObject(with: Data(raw.utf8)),
              let envelope = parsed as? [Any] else { return nil }

        let rows: [Any]
        var attempt: String?
        var preparing: String?
        if let phase = envelope.first as? String {
            guard envelope.count == 4, phase == "prepare-v1" || phase == "dispatch-v1",
                  let token = envelope[1] as? String, hex(token, length: 32),
                  let id = envelope[2] as? String,
                  let entries = envelope[3] as? [Any] else { return nil }
            attempt = id
            if phase == "prepare-v1" { preparing = id }
            rows = entries
        } else {
            rows = envelope
        }

        guard (1...50).contains(rows.count) else { return nil }
        var reserved = Set<String>()
        for (index, item) in rows.enumerated() {
            guard let fields = item as? [Any], (7...9).contains(fields.count),
                  let id = fields[0] as? String, hex(id, length: 64),
                  id.contains(where: { $0 != "0" }), result.ids.insert(id).inserted,
                  let rate = integer(fields[1]), (1...1000).contains(rate),
                  let inputs = fields[2] as? [String: Any], (1...64).contains(inputs.count),
                  let total = integer(fields[3]), (1...maxSats).contains(total),
                  let fee = integer(fields[4]), (1...total).contains(fee),
                  let change = integer(fields[5]), (0...maxSats - total).contains(change),
                  let accepted = fields[6] as? NSNumber,
                  CFGetTypeID(accepted) == CFBooleanGetTypeID() else { return nil }
            if fields.count >= 8 {
                guard let destination = fields[7] as? String, validRecipient(destination) else { return nil }
                if id != preparing { result.eligible.insert(id) }
            }
            // Optional display metadata on new rows. A device clock must not
            // determine if a reservation can be released. Never expire a hold.
            if fields.count == 9 {
                guard allowDates, let started = integer(fields[8]),
                      (1_231_006_505_000...253_402_300_799_999).contains(started) else { return nil }
            }
            if let target = attempt, index == rows.count - 1,
               target != id || accepted.boolValue { return nil }

            var remaining = total + change
            for (point, amount) in inputs {
                guard (66...71).contains(point.utf8.count),
                      let colon = point.firstIndex(of: ":"),
                      let value = integer(amount), value > 0, value <= remaining,
                      reserved.insert(point).inserted else { return nil }
                let origin = String(point[..<colon])
                let suffix = String(point[point.index(after: colon)...])
                guard hex(origin, length: 64), origin != id, origin != attempt,
                      origin.contains(where: { $0 != "0" }),
                      let vout = Int(suffix), (0..<112_000).contains(vout),
                      String(vout) == suffix else { return nil }
                result.sources.insert(origin)
                remaining -= value
            }
            guard remaining == 0 else { return nil }
        }
        return result
    }
}
