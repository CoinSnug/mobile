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
        guard r.version == 1, r.secret.count == 60, r.state.count > 28 else { throw VaultFailure.corrupt }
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
            try clearKeys(record.id)
            try fm.removeItem(at: removed)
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
        guard secret.count == 32, Set(secret).count > 1, valid() else { throw VaultFailure.invalid }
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
        guard data.count == 32, Set(data).count > 1 else { throw VaultFailure.corrupt }
        return data
    }

    func delete(_ id: UUID, valid: () -> Bool) throws {
        var check = try open(id)
        defer { check.resetBytes(in: 0..<check.count) }
        let (_, s, _) = try load(id)
        guard !s.hasPending else { throw VaultFailure.pending }
        guard valid() else { throw VaultFailure.cancelled }
        try fm.moveItem(at: current, to: removed)
        try clearKeys(id)
        try fm.removeItem(at: removed)
    }

    func local(_ id: UUID, method: String, args: Any?, valid: () -> Bool) throws -> Any? {
        let (r, snapshot, display) = try load(id)
        var next = snapshot
        let result = try next.invoke(method, args)
        let writes = method == "writeBalance" || method == "replacePending" || method == "writeFolio"
        if next.address != snapshot.address || (writes && result as? Bool == true) {
            try saveState(next, id, r.secret, display, valid: valid)
        }
        return result
    }
}
