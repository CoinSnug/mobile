import Foundation
#if canImport(CryptoKit)
import CryptoKit
#elseif os(Linux)
import Crypto  // Only for the portable test harness.
#endif

enum VaultFailure: Error { case corrupt, cancelled, unavailable, pending, exists, invalid }
enum Purpose: String { case approval, display }
protocol WalletKeys {
    func add(_ id: UUID, _ purpose: Purpose, _ data: Data) throws
    func read(_ id: UUID, _ purpose: Purpose) throws -> Data
    func remove(_ id: UUID, _ purpose: Purpose) throws
}

// All methods run on the same serial queue, including deletion and compare-and-swap.
// A random Keychain item alone cannot recover a wallet after uninstall. The
// encrypted wallet lives in the app container, excluded from device backups.
struct WalletArchive {
    let root: URL
    let keys: WalletKeys
    private let fm = FileManager.default
    private var current: URL { root.appendingPathComponent("wallet.v1") }
    private var removed: URL { root.appendingPathComponent("deleting.v1") }

    private struct Record: Codable {
        let version: Int
        let id: UUID
        let secret: Data
        let state: Data
    }

    private func label(_ id: UUID) -> Data {
        Data("com.coinsnug.wallet.bitcoin/v1/\(id.uuidString)".utf8)
    }

    private func encoded<T: Encodable>(_ object: T) throws -> Data {
        let writer = PropertyListEncoder()
        writer.outputFormat = .binary
        return try writer.encode(object)
    }

    private func envelope(_ url: URL) throws -> Record {
        let attrs = try fm.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, (1...8_000_000).contains(size.intValue)
        else { throw VaultFailure.corrupt }
        let r = try PropertyListDecoder().decode(Record.self, from: Data(contentsOf: url))
        // v1 seals unpadded entropy with a 12-byte nonce and 16-byte tag.
        // Existing 24-word records still have a 60-byte combined box.
        guard r.version == 1, WalletEntropy.byteCounts.contains(r.secret.count - 28),
              r.state.count > 28 else { throw VaultFailure.corrupt }
        return r
    }

    private func key(_ id: UUID, _ purpose: Purpose) throws -> SymmetricKey {
        var data = try keys.read(id, purpose)
        defer { data.resetBytes(in: 0..<data.count) }
        guard data.count == 32 else { throw VaultFailure.corrupt }
        return SymmetricKey(data: data)
    }

    private func makeKey(_ id: UUID, _ purpose: Purpose) throws -> SymmetricKey {
        var data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        defer { data.resetBytes(in: 0..<data.count) }
        try keys.add(id, purpose, data)
        let stored = try key(id, purpose)
        guard stored == SymmetricKey(data: data) else { throw VaultFailure.corrupt }
        return stored
    }

    private func state(_ r: Record, _ key: SymmetricKey) throws -> WalletState {
        var data = try AES.GCM.open(AES.GCM.SealedBox(combined: r.state),
                                    using: key, authenticating: label(r.id) + r.secret)
        defer { data.resetBytes(in: 0..<data.count) }
        return try PropertyListDecoder().decode(WalletState.self, from: data)
    }

    private func load(_ id: UUID) throws -> (Record, WalletState, SymmetricKey) {
        let r = try envelope(current)
        guard r.id == id else { throw VaultFailure.invalid }
        let k = try key(id, .display)
        return (r, try state(r, k), k)
    }

    private func clearKeys(_ id: UUID) throws {
        try keys.remove(id, .approval)
        try keys.remove(id, .display)
    }

    func status() throws -> UUID? {
        var folder = root
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        guard try fm.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory
        else { throw VaultFailure.corrupt }
        #if os(iOS)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        try fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: folder.path)
        #endif
        let names = try fm.contentsOfDirectory(atPath: folder.path)
        let present = names.contains(current.lastPathComponent)
        // Finish only a committed deletion, never a partially prepared one.
        if names.contains(removed.lastPathComponent) {
            guard !present else { throw VaultFailure.corrupt }
            let record = try envelope(removed)
            try finishDeletion(record.id)
            return nil
        }
        guard present else {
            guard names.isEmpty else { throw VaultFailure.corrupt }
            return nil
        }
        let r = try envelope(current)
        _ = try state(r, key(r.id, .display))
        return r.id
    }

    private func saveState(_ state: WalletState, _ id: UUID, _ secret: Data,
                           _ key: SymmetricKey, valid: () -> Bool, willWrite: () -> Void = {}) throws {
        var clear = try encoded(state)
        defer { clear.resetBytes(in: 0..<clear.count) }
        guard let sealed = try AES.GCM.seal(clear, using: key,
                                             authenticating: label(id) + secret).combined else {
            throw VaultFailure.corrupt
        }
        let data = try encoded(Record(version: 1, id: id, secret: secret, state: sealed))
        guard data.count <= 8_000_000, valid() else { throw VaultFailure.cancelled }
        willWrite()
        #if os(iOS)
        try data.write(to: current, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: current, options: .atomic)
        #endif
        let handle = try FileHandle(forWritingTo: current)
        defer { try? handle.close() }
        try handle.synchronize()
        guard try Data(contentsOf: current) == data else { throw VaultFailure.corrupt }
    }

    func create(_ secret: Data, valid: () -> Bool) throws -> UUID {
        guard WalletEntropy.valid(secret), valid() else { throw VaultFailure.invalid }
        guard try status() == nil else { throw VaultFailure.exists }
        let id = UUID()
        var mayHavePublished = false
        do {
            let approval = try makeKey(id, .approval)
            let display = try makeKey(id, .display)
            guard let box = try AES.GCM.seal(secret, using: approval, authenticating: label(id)).combined,
                  try AES.GCM.open(AES.GCM.SealedBox(combined: box), using: approval,
                                   authenticating: label(id)) == secret, valid() else {
                throw VaultFailure.cancelled
            }
            // Errors after an atomic write may be ambiguous. Preserve both keys.
            try saveState(WalletState(), id, box, display, valid: valid) { mayHavePublished = true }
            guard try status() == id else { throw VaultFailure.corrupt }
            return id
        } catch {
            if !mayHavePublished { try? clearKeys(id) }
            throw error
        }
    }

    func open(_ id: UUID) throws -> Data {
        let (r, _, _) = try load(id)
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: r.secret),
                                    using: key(id, .approval), authenticating: label(id))
        guard WalletEntropy.valid(data) else { throw VaultFailure.corrupt }
        return data
    }

    func delete(_ id: UUID, valid: () -> Bool) throws {
        var check = try open(id)
        defer { check.resetBytes(in: 0..<check.count) }
        let (_, s, _) = try load(id)
        guard !s.hasPending else { throw VaultFailure.pending }
        guard valid() else { throw VaultFailure.cancelled }
        try fm.moveItem(at: current, to: removed)
        try finishDeletion(id)
    }

    private func finishDeletion(_ id: UUID) throws {
        // Resume optional file cleanup under the same deletion marker.
        // Never deserialize a cache or token list to delete the wallet.
        try removeOptionalFile(tokenFile(id))
        try removeOptionalFile(activityFile(id))
        try clearKeys(id)
        try fm.removeItem(at: removed)
    }

    func local(_ id: UUID, method: String, args: Any?, valid: () -> Bool) throws -> Any? {
        let activity = method == "readActivity" || method == "writeActivity"
        if activity && !valid() { throw VaultFailure.cancelled }
        let (r, snapshot, display) = try load(id)
        if activity {
            return try activityRequest(method, args, owner: snapshot.address, record: r, key: display, valid: valid)
        }
        if method == "readTokens" || method == "writeTokens" {
            return try tokenRequest(method, args, owner: snapshot.address, record: r, key: display, valid: valid)
        }
        var next = snapshot
        let result = try next.invoke(method, args)
        let writes = method == "markBitcoinReturn" || method == "writeBalance" || method == "replacePending" || method == "replaceNativeHold" || method == "writeFolio"
        if next.address != snapshot.address || (writes && result as? Bool == true) {
            try saveState(next, id, r.secret, display, valid: valid)
        }
        return result
    }
}

// Activity is a replaceable display cache. A missing or damaged cache has
// no bearing on the wallet record, balances, payment holds or token list.
private extension WalletArchive {
    static let maxActivityBytes = 2_000_000

    func activityFile(_ id: UUID) -> URL {
        root.appendingPathComponent("activity-\(id.uuidString).v1")
    }

    func cachedActivity(_ file: URL, key: SymmetricKey, context: Data) throws -> String {
        let attrs: [FileAttributeKey: Any]
        do { attrs = try fm.attributesOfItem(atPath: file.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return ""
        }
        // Combined AES-GCM includes a 12-byte nonce and 16-byte tag.
        guard attrs[.type] as? FileAttributeType == .typeRegular else { throw VaultFailure.invalid }
        guard let size = attrs[.size] as? NSNumber, (29...Self.maxActivityBytes + 28).contains(size.intValue)
        else { throw VaultFailure.corrupt }
        let bytes = try Data(contentsOf: file)
        guard bytes.count == size.intValue, let box = try? AES.GCM.SealedBox(combined: bytes),
              var clear = try? AES.GCM.open(box, using: key, authenticating: context) else { throw VaultFailure.corrupt }
        defer { clear.resetBytes(in: 0..<clear.count) }
        guard let text = String(data: clear, encoding: .utf8) else { throw VaultFailure.corrupt }
        return text
    }

    private func activityRequest(_ method: String, _ args: Any?, owner: String?, record: Record,
                                 key: SymmetricKey, valid: () -> Bool) throws -> Any {
        let write = method == "writeActivity"
        let input = write ? args as? [String: Any] : nil
        guard let owner, let requested = (write ? input?["owner"] : args) as? String,
              owner.utf8.elementsEqual(requested.utf8) else { throw VaultFailure.invalid }
        let file = activityFile(record.id)
        let context = Data("com.coinsnug.wallet.activity/v1/\(record.id.uuidString)/\(owner)".utf8) + record.secret
        let saved: String
        do { saved = try cachedActivity(file, key: key, context: context) }
        catch VaultFailure.corrupt where write {
            // A refreshed snapshot can replace a damaged cache without
            // ever displaying the unreadable contents or changing the vault.
            saved = ""
        }
        guard valid() else { throw VaultFailure.cancelled }
        if !write { return saved }
        guard let input, input.count == 2, let text = input["data"] as? String,
              (1...Self.maxActivityBytes).contains(text.utf8.count) else { throw VaultFailure.invalid }
        if text.utf8.elementsEqual(saved.utf8) { return true }
        var clear = Data(text.utf8)
        defer { clear.resetBytes(in: 0..<clear.count) }
        // Dart checks individual records and network identities. Require a
        // JSON container here and preserve its exact bytes across versions.
        guard (try? JSONSerialization.jsonObject(with: clear)) != nil,
              let encrypted = try AES.GCM.seal(clear, using: key, authenticating: context).combined
        else { throw VaultFailure.invalid }
        guard valid() else { throw VaultFailure.cancelled }
        try saveOptionalFile(encrypted, at: file)
        guard valid() else { throw VaultFailure.cancelled }
        return true
    }
}

// A display-only list. It cannot authorize a transfer and is never required
// by status(), open() or the payment path. The archive serializes both
// compare-and-swap and deletion with all other wallet operations.
private extension WalletArchive {
    typealias TokenList = [[String: String]]
    static let maxTokenBytes = 32 * 1024

    func tokenFile(_ id: UUID) -> URL {
        root.appendingPathComponent("tokens-\(id.uuidString).v1")
    }

    func tokens(_ file: URL, key: SymmetricKey, context: Data) throws -> TokenList {
        let attrs: [FileAttributeKey: Any]
        do { attrs = try fm.attributesOfItem(atPath: file.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, (29...Self.maxTokenBytes).contains(size.intValue)
        else { throw VaultFailure.corrupt }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
        var clear = try AES.GCM.open(box, using: key, authenticating: context)
        defer { clear.resetBytes(in: 0..<clear.count) }
        return try TokenFields.checked(PropertyListDecoder().decode(TokenList.self, from: clear))
    }

    private func tokenRequest(_ method: String, _ args: Any?, owner: String?, record: Record,
                              key: SymmetricKey, valid: () -> Bool) throws -> Any {
        guard valid() else { throw VaultFailure.cancelled }
        let write = method == "writeTokens"
        let input = write ? args as? [String: Any] : nil
        guard let owner, let requested = (write ? input?["owner"] : args) as? String,
              owner.utf8.elementsEqual(requested.utf8) else { throw VaultFailure.invalid }
        let file = tokenFile(record.id)
        // Bind the encrypted list to this exact wallet, owner and purpose,
        // using only the existing display key. No approval key is requested.
        let context = Data("com.coinsnug.wallet.tokens/v1/\(record.id.uuidString)/\(owner)".utf8) + record.secret
        let saved = try tokens(file, key: key, context: context)
        guard valid() else { throw VaultFailure.cancelled }
        if !write { return saved }
        guard let input, input.count == 3 else { throw VaultFailure.invalid }
        let before = try TokenFields.checked(input["before"])
        let next = try TokenFields.checked(input["tokens"])
        guard saved == before else { return false }
        if saved == next { return true }
        if next.isEmpty {
            guard valid() else { throw VaultFailure.cancelled }
            try removeOptionalFile(file)
            return true
        }
        var clear = try encoded(next)
        defer { clear.resetBytes(in: 0..<clear.count) }
        guard let encrypted = try AES.GCM.seal(clear, using: key, authenticating: context).combined,
              encrypted.count <= Self.maxTokenBytes else { throw VaultFailure.invalid }
        guard valid() else { throw VaultFailure.cancelled }
        try saveOptionalFile(encrypted, at: file)
        return true
    }
}

private extension WalletArchive {
    func removeOptionalFile(_ file: URL) throws {
        do { try fm.removeItem(at: file) }
        catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {}
    }

    func saveOptionalFile(_ encrypted: Data, at file: URL) throws {
        #if os(iOS)
        try encrypted.write(to: file, options: [.atomic, .completeFileProtection])
        var savedFile = file
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try savedFile.setResourceValues(flags)
        #else
        try encrypted.write(to: file, options: .atomic)
        #endif
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.synchronize()
        guard try Data(contentsOf: file) == encrypted else { throw VaultFailure.corrupt }
    }
}

// Validate the local channel and restored data identically. Names are
// display hints only. Token identity always includes the network.
enum TokenFields {
    private static let sol = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8)
    private static let xrp = Array("rpshnaf39wBUDNEGHJKLM4PQRST7VWXYZ2bcdeCg65jkm8oFqi1tuvAxyz".utf8)

    private static func alphanumeric(_ c: UInt8) -> Bool {
        (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c)
    }

    private static func hex(_ text: Substring) -> Bool {
        text.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
    }

    // A character-count check alone would accept a wrong-length mint or
    // issuer. Decode into a fixed buffer and reject noncanonical padding.
    private static func base58(_ text: String, alphabet: [UInt8], count: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        for c in text.utf8 {
            guard var carry = alphabet.firstIndex(of: c) else { throw VaultFailure.invalid }
            for i in bytes.indices.reversed() {
                carry += 58 * Int(bytes[i])
                bytes[i] = UInt8(carry & 255)
                carry >>= 8
            }
            guard carry == 0 else { throw VaultFailure.invalid }
        }
        guard text.utf8.prefix(while: { $0 == alphabet[0] }).count == bytes.prefix(while: { $0 == 0 }).count
        else { throw VaultFailure.invalid }
        return bytes
    }

    private static func currencyID(_ code: String) throws -> String {
        // XRP Ledger's three-character codes are case-sensitive. The same
        // bytes written as 40 hex digits must not produce a second entry.
        if code.utf8.count == 3, code != "XRP",
           code.utf8.allSatisfy({ alphanumeric($0) || "?!@#$%^&*<>(){}[]|".utf8.contains($0) }) {
            return "000000000000000000000000" + code.utf8.map { String(format: "%02X", $0) }.joined() + "0000000000"
        }
        guard code.utf8.count == 40, hex(code[...]), code.utf8.contains(where: { $0 != 48 }),
              code != "0000000000000000000000005852500000000000" else { throw VaultFailure.invalid }
        return code.uppercased()
    }

    static func checked(_ raw: Any?) throws -> [[String: String]] {
        guard let list = raw as? [Any], list.count <= 32, let rows = list as? [[String: String]]
        else { throw VaultFailure.invalid }
        var seen = Set<String>()
        for row in rows {
            guard row.count == 4, let network = row["network"], network.utf8.count == 3,
                  let address = row["address"], address.utf8.count <= 44,
                  let currency = row["currency"], currency.utf8.count <= 40,
                  let symbol = row["symbol"], (1...12).contains(symbol.utf8.count),
                  symbol.utf8.contains(where: alphanumeric),
                  symbol.utf8.allSatisfy({ alphanumeric($0) || "._-".utf8.contains($0) })
            else { throw VaultFailure.invalid }
            let identity: String
            switch network {
            case "eth", "bnb":
                let body = address.dropFirst(2)
                guard currency.isEmpty, address.hasPrefix("0x"), body.utf8.count == 40,
                      hex(body), body.utf8.dropLast(4).contains(where: { $0 != 48 }),
                      network != "eth" || address.lowercased() != "0xdac17f958d2ee523a2206206994597c13d831ec7"
                else { throw VaultFailure.invalid }
                identity = address.lowercased()
            case "sol":
                guard currency.isEmpty, (32...44).contains(address.utf8.count),
                      try base58(address, alphabet: sol, count: 32).contains(where: { $0 != 0 })
                else { throw VaultFailure.invalid }
                identity = address
            case "xrp":
                guard address.hasPrefix("r"), (25...35).contains(address.utf8.count) else { throw VaultFailure.invalid }
                let bytes = try base58(address, alphabet: xrp, count: 25)
                let inner = SHA256.hash(data: Data(bytes.prefix(21)))
                let digest = SHA256.hash(data: Data(inner))
                guard bytes[0] == 0, digest.prefix(4).elementsEqual(bytes.suffix(4)),
                      bytes[1..<20].contains(where: { $0 != 0 }) || bytes[20] > 1,
                      address != "rrrrrrrrrrrrrrrrrNAMEtxvNvQ", address != "rrrrrrrrrrrrrrrrrrrn5RM1rHd"
                else { throw VaultFailure.invalid }
                identity = try address + ":" + currencyID(currency)
            default: throw VaultFailure.invalid
            }
            guard seen.insert(network + ":" + identity).inserted else { throw VaultFailure.invalid }
        }
        return rows
    }
}
