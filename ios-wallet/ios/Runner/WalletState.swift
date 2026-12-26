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
    var hasPending: Bool { !journal.isEmpty }

    init() { journal = "" }

    // A missing or damaged journal is never treated as an empty one.
    // A malformed optional display cache can be discarded independently.
    private enum CodingKeys: String, CodingKey {
        case address, balance, journal, datedJournal, folio
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        address = try values.decodeIfPresent(String.self, forKey: .address)
        journal = try values.decode(String.self, forKey: .journal)
        balance = try? values.decode(Balance.self, forKey: .balance)
        if balance?.valid != true { balance = nil }
        guard Self.validJournal(journal, allowDates: false) else { throw Invalid.record }
        if values.contains(.datedJournal) {
            let dated = try values.decode(String.self, forKey: .datedJournal)
            guard !journal.isEmpty, Self.validJournal(dated),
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
            guard Self.validJournal(parts[2]) else { throw Invalid.argument }
            let compatible = Self.withoutDates(parts[2])
            guard Self.validJournal(compatible, allowDates: false) else { throw Invalid.argument }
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

    // Keep the exact ASCII wire record. Dart's Outbox.decode is the source
    // of truth for payment rules, canonical encoding and reconciliation.
    // Validate framing, row bounds and ownership of reserved inputs here.
    private static func validJournal(_ raw: String, allowDates: Bool = true) -> Bool {
        if raw.isEmpty { return true }
        guard (3...maxJournal).contains(raw.utf8.count), raw.first == "[", raw.last == "]",
              raw.utf8.allSatisfy({ (33...126).contains($0) && $0 != 92 }),
              let parsed = try? JSONSerialization.jsonObject(with: Data(raw.utf8)),
              let envelope = parsed as? [Any] else { return false }

        let rows: [Any]
        var attempt: String?
        if let phase = envelope.first as? String {
            guard envelope.count == 4, phase == "prepare-v1" || phase == "dispatch-v1",
                  let token = envelope[1] as? String, hex(token, length: 32),
                  let id = envelope[2] as? String,
                  let entries = envelope[3] as? [Any] else { return false }
            attempt = id
            rows = entries
        } else {
            rows = envelope
        }

        guard (1...50).contains(rows.count) else { return false }
        var ids = Set<String>()
        var reserved = Set<String>()
        for (index, item) in rows.enumerated() {
            guard let fields = item as? [Any], (7...9).contains(fields.count),
                  let id = fields[0] as? String, hex(id, length: 64),
                  id.contains(where: { $0 != "0" }), ids.insert(id).inserted,
                  let rate = integer(fields[1]), (1...1000).contains(rate),
                  let inputs = fields[2] as? [String: Any], (1...64).contains(inputs.count),
                  let total = integer(fields[3]), (1...maxSats).contains(total),
                  let fee = integer(fields[4]), (1...total).contains(fee),
                  let change = integer(fields[5]), (0...maxSats - total).contains(change),
                  let accepted = fields[6] as? NSNumber,
                  CFGetTypeID(accepted) == CFBooleanGetTypeID() else { return false }
            if fields.count >= 8 {
                guard let destination = fields[7] as? String, validRecipient(destination) else { return false }
            }
            // Optional display metadata on new rows. A device clock must not
            // determine if a reservation can be released. Never expire a hold.
            if fields.count == 9 {
                guard allowDates, let started = integer(fields[8]),
                      (1_231_006_505_000...253_402_300_799_999).contains(started) else { return false }
            }
            if let target = attempt, index == rows.count - 1,
               target != id || accepted.boolValue { return false }

            var remaining = total + change
            for (point, amount) in inputs {
                guard (66...71).contains(point.utf8.count),
                      let colon = point.firstIndex(of: ":"),
                      let value = integer(amount), value > 0, value <= remaining,
                      reserved.insert(point).inserted else { return false }
                let origin = String(point[..<colon])
                let suffix = String(point[point.index(after: colon)...])
                guard hex(origin, length: 64), origin != id, origin != attempt,
                      origin.contains(where: { $0 != "0" }),
                      let vout = Int(suffix), (0..<112_000).contains(vout),
                      String(vout) == suffix else { return false }
                remaining -= value
            }
            guard remaining == 0 else { return false }
        }
        return true
    }
}
