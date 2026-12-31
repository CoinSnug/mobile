import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A strictly session-bound public account set. ETH and USDT use the same
/// account, and the BNB Smart Chain address is derived from the same key.
enum ActivityAccounts {
    private static let networks = ["ETH", "BNB", "SOL", "XRP"]

    // Bind Activity and the sandbox to a verified mainnet P2WPKH owner.
    static func validOwner(_ address: String) -> Bool {
        guard address.utf8.count == 42, address.hasPrefix("bc1q") else { return false }
        let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8)
        let generators = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
        let symbols = address.utf8.dropFirst(3).compactMap { alphabet.firstIndex(of: $0) }
        guard symbols.count == 39 else { return false }
        var check = 1
        for symbol in [3, 3, 0, 2, 3] + symbols {
            let top = check >> 25
            check = ((check & 0x1ffffff) << 5) ^ symbol
            for i in 0..<5 where top & (1 << i) != 0 { check ^= generators[i] }
        }
        return check == 1
    }

    static func parse(_ raw: Any?) -> [String: String]? {
        guard let map = raw as? [String: String], map.count == networks.count,
              map["ETH"] == map["BNB"],
              networks.allSatisfy({ key in
                  guard let address = map[key], address.utf8.count <= 64 else { return false }
                  return ChainHistory.valid(network: key, address: address)
              }) else { return nil }
        return map
    }

    static func history(_ raw: Any?, accounts: [String: String])
        -> (network: String, address: String, cursor: String?)? {
        guard let args = raw as? [Any], args.count == 3,
              let network = args[0] as? String, networks.contains(network),
              let address = args[1] as? String, accounts[network] == address else { return nil }
        if args[2] is NSNull { return (network, address, nil) }
        guard let cursor = args[2] as? String, (1...8192).contains(cursor.utf8.count) else { return nil }
        return (network, address, cursor)
    }
}

// Foreground display only. A row is the net change to one
// asset in one transaction. All amounts cross the bridge in integer units.
struct ChainRow: Equatable, Sendable {
    let asset: String
    let id: String
    let time: Int
    let height: Int
    let delta: String
    let fee: String
    let peer: String?
    let failed: Bool
    var tag: Int? = nil
    var nonce: Int? = nil

    var wire: [String: Any] {
        var result: [String: Any] = ["asset": asset, "id": id, "time": time, "height": height,
            "delta": delta, "fee": fee, "peer": (peer as Any?) ?? NSNull(), "failed": failed]
        result["tag"] = tag
        result["nonce"] = nonce
        return result
    }
}

struct ChainPage: Equatable, Sendable {
    let tip: Int
    let rows: [ChainRow]
    let next: String?
    let complete: Bool
    // Optional, explicit navigation past an unresolved SOL page. Only
    // 'next' may be used to retry a gap.
    var older: String? = nil
    var wire: [String: Any] {
        var result: [String: Any] = ["tip": tip, "rows": rows.map(\.wire),
                                     "next": (next as Any?) ?? NSNull(), "complete": complete]
        result["older"] = older
        return result
    }
}

struct ChainClient {
    let get: (URL) async throws -> Any
    let rpc: (String, String, [Any]) async throws -> Any
    var solTransactions: (([String]) async throws -> Any)? = nil
    // Only history has a second route. Wallet and signing clients never use it.
    var solRecovery: (() -> ChainClient)? = nil
    var ethRecovery: (() -> ChainClient)? = nil
}

private enum ChainReadError: Error { case invalid, limited(Int) }

// Native and watched-token history share the keyless Routescan allowance.
// Space starts across all concurrent index, repair and archive reads.
struct EthereumIndexWindow {
    private var nextStart: UInt64 = 0

    mutating func reserve(now: UInt64) -> UInt64? {
        guard now >= nextStart else { return nextStart }
        nextStart = now + 550_000_000
        return nil
    }

    mutating func pause(_ seconds: Int, now: UInt64) {
        let delay = UInt64(min(3600, max(1, seconds))) * 1_000_000_000
        nextStart = max(nextStart, now + delay)
    }
}

actor EthereumIndexQuota {
    static let shared = EthereumIndexQuota()
    @TaskLocal static var deadline: UInt64 = .max
    private var window = EthereumIndexWindow()

    static func budget() throws -> TimeInterval {
        try Task.checkCancellation()
        let now = DispatchTime.now().uptimeNanoseconds
        guard deadline > now + 250_000_000 else { throw ChainReadError.invalid }
        return TimeInterval(deadline - now) / 1_000_000_000
    }

    func pause(_ seconds: Int) {
        window.pause(seconds, now: DispatchTime.now().uptimeNanoseconds)
    }

    func reserve() async throws {
        let stop = min(Self.deadline, DispatchTime.now().uptimeNanoseconds + 5_000_000_000)
        while true {
            try Task.checkCancellation()
            let now = DispatchTime.now().uptimeNanoseconds
            guard now + 250_000_000 < stop else { throw ChainReadError.limited(0) }
            guard let nextStart = window.reserve(now: now) else { return }
            guard nextStart < now + 3_000_000_000,
                  nextStart + 250_000_000 < stop else { throw ChainReadError.limited(0) }
            try await Task.sleep(nanoseconds: nextStart - now)
        }
    }
}

/// Foreground history requests share a public endpoint.
/// Count every method in a batch, including retries. Leave headroom for
/// other wallet reads, and never retry immediately after an HTTP 429.
struct SolanaWindow {
    // A batch consumes one slot per signature, not one slot per HTTP envelope.
    private var total = [UInt64]()
    private var transactions = [UInt64]()
    private var signatures = [UInt64]()
    private var nextBatch: UInt64 = 0
    private var blocked: UInt64 = 0

    mutating func pause(_ seconds: Int, now: UInt64) {
        blocked = max(blocked, now + UInt64(min(3600, max(0, seconds))) * 1_000_000_000)
    }

    // Returns the earliest retry time, or nil if the reservation succeeded.
    mutating func reserve(_ method: String, count: Int, now: UInt64) -> UInt64? {
        total.removeAll { $0 <= now }
        transactions.removeAll { $0 <= now }
        signatures.removeAll { $0 <= now }
        let scoped = method == "getTransaction" ? transactions :
                     method == "getSignaturesForAddress" ? signatures : []
        var wake = max(blocked, count > 1 ? nextBatch : 0)
        if total.count + count > 32 { wake = max(wake, total[total.count + count - 33]) }
        if scoped.count + count > 8 { wake = max(wake, scoped[scoped.count + count - 9]) }
        guard wake <= now else { return wake }
        let expiry = repeatElement(now + 10_100_000_000, count: count)
        total += expiry
        if method == "getTransaction" { transactions += expiry }
        if method == "getSignaturesForAddress" { signatures += expiry }
        if count > 1 { nextBatch = now + 650_000_000 }
        return nil
    }
}

private actor SolanaQuota {
    static let shared = SolanaQuota()
    @TaskLocal static var pageDeadline: UInt64 = .max
    private var window = SolanaWindow()

    func pause(_ seconds: Int) {
        window.pause(seconds, now: DispatchTime.now().uptimeNanoseconds)
    }

    func reserve(_ method: String, count: Int) async throws {
        guard (1...4).contains(count) else { throw ChainReadError.invalid }
        while true {
            try Task.checkCancellation()
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < Self.pageDeadline else { throw ChainReadError.invalid }
            guard let wake = window.reserve(method, count: count, now: now) else { return }
            // Never start a request when the cooldown would consume the page.
            guard wake + 250_000_000 < Self.pageDeadline else { throw ChainReadError.limited(0) }
            try await Task.sleep(nanoseconds: wake - now)
        }
    }
}

/// One bounded HTTPS response. The private serial delegate queue owns
/// buffers and the single continuation. Expiration cancels in-flight I/O.
private final class ChainResponse: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let limit = 4 * 1024 * 1024
    private let url: URL
    private var bytes = Data()
    private var accepted = false
    private var retryAfter: Int?
    private var reply: CheckedContinuation<Data, Error>?

    init(_ endpoint: URL) { url = endpoint }

    func fetch(_ payload: Data? = nil, solana: Bool = false, budget: TimeInterval = .infinity) async throws -> Any {
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = min(solana ? 13 : 7, budget)
        config.timeoutIntervalForResource = min(solana ? 15 : 10, budget)
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let task: URLSessionTask
        if let payload = payload {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            task = session.uploadTask(with: request, from: payload)
        } else {
            task = session.dataTask(with: request)
        }
        let data = try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                session.delegateQueue.addOperation {
                    self.reply = continuation
                    if Task.isCancelled || task.state == .canceling || task.state == .completed {
                        self.finish(nil)
                    } else { task.resume() }
                }
            }
        }, onCancel: { task.cancel() })
        try Task.checkCancellation()
        return try JSONSerialization.jsonObject(with: data)
    }

    private func finish(_ data: Data?) {
        let done = reply
        reply = nil
        if let seconds = retryAfter { done?.resume(throwing: ChainReadError.limited(seconds)) }
        else if let data = data { done?.resume(returning: data) }
        else { done?.resume(throwing: ChainReadError.invalid) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            let delay = http.value(forHTTPHeaderField: "Retry-After")
            if http.statusCode == 429 ||
                (url.host == "api.routescan.io" && http.statusCode == 503 && delay != nil) {
                retryAfter = min(3600, max(1, Int(delay ?? "") ?? 10))
            }
        }
        accepted = !accepted && (response as? HTTPURLResponse)?.statusCode == 200 &&
            response.url == url && response.expectedContentLength <= Int64(Self.limit)
        completionHandler(accepted ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard accepted && data.count <= Self.limit - bytes.count else {
            accepted = false
            dataTask.cancel()
            return
        }
        bytes.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(error == nil && accepted ? bytes : nil)
    }
}

extension ChainClient {
    private static func ethereumIndex(_ url: URL) async throws -> Any {
        for attempt in 0...1 {
            try await EthereumIndexQuota.shared.reserve()
            do {
                let result = try await ChainResponse(url).fetch(budget: EthereumIndexQuota.budget())
                if let object = result as? [String: Any], object["status"] as? String == "0",
                   [object["message"], object["result"]].contains(where: {
                       ($0 as? String)?.lowercased().contains("rate limit") == true
                   }) {
                    throw ChainReadError.limited(2)
                }
                return result
            } catch ChainReadError.limited(let seconds) {
                await EthereumIndexQuota.shared.pause(seconds)
                if seconds > 2 || attempt == 1 { throw ChainReadError.limited(seconds) }
            } catch {
                try Task.checkCancellation()
                if attempt == 1 { throw error }
            }
        }
        throw ChainReadError.invalid
    }

    private static func solanaRequest(_ url: URL, _ method: String, _ body: Data,
                                      count: Int = 1) async throws -> Any {
        guard body.count <= 32_768 else { throw ChainReadError.invalid }
        try await SolanaQuota.shared.reserve(method, count: count)
        let time = DispatchTime.now().uptimeNanoseconds
        guard SolanaQuota.pageDeadline > time + 250_000_000 else { throw ChainReadError.invalid }
        let budget = TimeInterval(SolanaQuota.pageDeadline - time) / 1_000_000_000
        do {
            let result = try await ChainResponse(url).fetch(body, solana: true, budget: budget)
            let replies = result as? [[String: Any]] ?? [result as? [String: Any] ?? [:]]
            if replies.contains(where: { reply in
                let code = (reply["error"] as? [String: Any])?["code"] as? Int
                return code == 429 || code == -32005
            }) {
                await SolanaQuota.shared.pause(10)
            }
            return result
        } catch ChainReadError.limited(let seconds) {
            await SolanaQuota.shared.pause(seconds)
            throw ChainReadError.limited(seconds)
        }
    }

    static let live = production(legacy: false)

    private static func production(legacy: Bool, ethereumArchive: Bool = false) -> ChainClient {
        let solanaHost = legacy ? "api.mainnet-beta.solana.com" : "api.mainnet.solana.com"
        var client = ChainClient(get: { url in
            guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
                  url.fragment == nil, let host = url.host, ["api.routescan.io", "api.binplorer.com"].contains(host)
            else { throw ChainReadError.invalid }
            if host == "api.routescan.io" { return try await ethereumIndex(url) }
            return try await ChainResponse(url).fetch()
        }, rpc: { network, method, params in
            let endpoint: String
            let methods: Set<String>
            if ethereumArchive && network != "ETH" { throw ChainReadError.invalid }
            switch network {
            case "ETH", "BNB":
                endpoint = network == "ETH" ? (ethereumArchive ? "eth.drpc.org" : "ethereum-rpc.publicnode.com") : "bsc-dataseed.bnbchain.org"
                if ethereumArchive && !["eth_chainId", "eth_getBlockByNumber", "eth_getTransactionByHash",
                                        "eth_getTransactionReceipt"].contains(method) { throw ChainReadError.invalid }
                methods = ["eth_chainId", "eth_blockNumber", "eth_getBlockByNumber", "eth_getTransactionByHash",
                           "eth_getTransactionReceipt", "eth_getBalance", "eth_getTransactionCount", "eth_call"]
            case "SOL":
                endpoint = solanaHost
                methods = ["getGenesisHash", "getSlot", "getSignaturesForAddress", "getTransaction"]
            case "XRP":
                endpoint = "s2.ripple.com:51234" // Full-history cluster for account_tx
                methods = ["account_tx", "account_info", "server_info", "ledger", "ledger_closed"]
            default: throw ChainReadError.invalid
            }
            guard methods.contains(method), let url = URL(string: "https://" + endpoint + "/") else {
                throw ChainReadError.invalid
            }
            var query: [String: Any] = ["method": method, "params": params]
            if network != "XRP" { query["jsonrpc"] = "2.0"; query["id"] = 1 }
            let body = try JSONSerialization.data(withJSONObject: query)
            guard body.count <= 32768 else { throw ChainReadError.invalid }
            let budget = network == "ETH" ? try EthereumIndexQuota.budget() : TimeInterval.infinity
            let response = try await network == "SOL" ? solanaRequest(url, method, body) : ChainResponse(url).fetch(body, budget: budget)
            guard let reply = response as? [String: Any],
                  network == "XRP" || (reply["id"] as? Int == 1 && reply["jsonrpc"] as? String == "2.0"),
                  reply["error"] == nil, let result = reply["result"] else { throw ChainReadError.invalid }
            return result
        }, solTransactions: { signatures in
            let calls = signatures.enumerated().map { offset, id -> [String: Any] in
                ["id": offset + 1, "jsonrpc": "2.0", "method": "getTransaction",
                 "params": [id, LedgerHistory.transactionConfig] as [Any]]
            }
            guard let url = URL(string: "https://" + solanaHost + "/"), (1...4).contains(calls.count) else {
                throw ChainReadError.invalid
            }
            // A one-payment wallet should not depend on batch RPC support.
            let single = calls.count == 1
            let body = try JSONSerialization.data(withJSONObject: single ? calls[0] as Any : calls as Any)
            let response = try await solanaRequest(url, "getTransaction", body, count: calls.count)
            if single { return [response] }
            return response
        })
        if !legacy && !ethereumArchive {
            client.solRecovery = { production(legacy: true) }
            client.ethRecovery = { production(legacy: false, ethereumArchive: true) }
        }
        return client
    }
}


enum ChainHistory {
    static func valid(network: String, address: String) -> Bool {
        let pattern: String
        switch network {
        case "ETH", "BNB": pattern = #"^0x[0-9a-fA-F]{40}\z"#
        case "SOL": pattern = #"^[1-9A-HJ-NP-Za-km-z]{32,44}\z"#
        case "XRP": pattern = #"^r[1-9A-HJ-NP-Za-km-z]{24,34}\z"#
        default: return false
        }
        return address.utf8.count <= 44 && address.range(of: pattern, options: .regularExpression) != nil
    }

    static func read(network: String, address: String, cursor: String?) async throws -> ChainPage {
        guard valid(network: network, address: address),
              cursor.map({ (1...8192).contains($0.utf8.count) }) ?? true else { throw ChainReadError.invalid }
        try Task.checkCancellation()
        if network == "SOL" || network == "XRP" {
            return try await LedgerHistory.read(.live, network: network, address: address, cursor: cursor)
        }
        return try await EVMHistory.read(.live, network: network, address: address, cursor: cursor)
    }
}


/// Read-only observations. A transfer is recorded once, using the wallet's
/// actual balance change, including any fee charged to this account.
enum LedgerHistory {
    private typealias Object = [String: Any]
    private enum Problem: Error { case invalid }
    private static let alphabet = Set("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8)

    static func read(_ client: ChainClient, network: String, address: String, cursor: String?) async throws -> ChainPage {
        switch network {
        case "SOL" where base58(address, 32...44):
            let deadline = DispatchTime.now().uptimeNanoseconds + 34_000_000_000
            return try await SolanaQuota.$pageDeadline.withValue(deadline) {
                try await solana(client, address, cursor)
            }
        case "XRP" where address.hasPrefix("r") && base58(address, 25...35):
            return try await ripple(client, address, cursor)
        default: throw Problem.invalid
        }
    }

    private static func base58(_ text: String, _ count: ClosedRange<Int>) -> Bool {
        count.contains(text.utf8.count) && text.utf8.allSatisfy { alphabet.contains($0) }
    }

    // NSNumber bridges JSON true/false to 1/0. Never coerce flags, floating
    // point values or exponential notation into base units.
    private static func number(_ value: Any?) throws -> UInt64 {
        guard let n = value as? NSNumber, !["c", "f", "d"].contains(String(cString: n.objCType)),
              let amount = UInt64(n.stringValue) else { throw Problem.invalid }
        return amount
    }

    private static func index(_ value: Any?) throws -> Int {
        guard let i = UInt32(exactly: try number(value)), i > 0 else { throw Problem.invalid }
        return Int(i)
    }

    private static func validated(_ value: Any?) -> Bool {
        guard let n = value as? NSNumber else { return false }
        return String(cString: n.objCType) == "c" && n.boolValue
    }

    fileprivate static let transactionConfig: [String: Any] = [
        "commitment": "confirmed", "encoding": "json", "maxSupportedTransactionVersion": 1
    ]
    private static let solPageSize = 8
    private static let mainnet = "5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d"

    private static func slot(_ value: Any?) throws -> Int {
        let n = try number(value)
        guard n > 0, n <= 0x1fffffffffffff else { throw Problem.invalid }
        return Int(n)
    }

    // JSON-RPC batch results may be arbitrarily reordered or incomplete.
    // The response ID identifies the request. The signed transaction's
    // first signature and slot must still match that request independently.
    private static func batchResults(_ raw: Any, _ ids: [String]) -> Object {
        guard let replies = raw as? [Any], replies.count <= ids.count else { return [:] }
        var results = Object()
        var used = Set<Int>()
        for rawReply in replies {
            guard let reply = rawReply as? Object, let n = try? index(reply["id"]), n <= ids.count else { continue }
            let id = ids[n - 1]
            guard used.insert(n).inserted, reply["jsonrpc"] as? String == "2.0",
                  reply["error"] == nil else {
                results.removeValue(forKey: id)
                continue
            }
            results[id] = reply["result"]
        }
        return results
    }

    private static func batches(_ ids: [String], _ load: @escaping ([String]) async throws -> Any) async throws -> Object {
        // At most two reads, each at most four transactions. An interrupted
        // batch cannot invalidate the successful responses from another.
        try await withThrowingTaskGroup(of: Object.self) { group in
            for start in stride(from: 0, to: ids.count, by: 4) {
                let requests = Array(ids[start..<min(start + 4, ids.count)])
                group.addTask {
                    do { return try await batchResults(load(requests), requests) }
                    catch is CancellationError { throw CancellationError() }
                    catch { return [:] }
                }
            }
            var values = Object()
            for try await part in group { values.merge(part) { existing, _ in existing } }
            return values
        }
    }

    private static func requireMainnet(_ client: ChainClient) async throws {
        guard try await client.rpc("SOL", "getGenesisHash", []) as? String == mainnet else {
            throw Problem.invalid
        }
        try Task.checkCancellation()
    }

    private static func signatures(_ client: ChainClient, address: String, cursor: String?) async throws
        -> (tip: Int, items: [Any]) {
        // Neither public call identifies a wallet. The address is sent only
        // after checking the genesis hash on this specific endpoint.
        async let tipRequest = client.rpc("SOL", "getSlot", [["commitment": "finalized"]])
        try await requireMainnet(client)
        let tip = try slot(await tipRequest)
        var options: Object = ["commitment": "confirmed", "limit": solPageSize, "minContextSlot": tip]
        if let cursor { options["before"] = cursor }
        try Task.checkCancellation()
        guard let list = try await client.rpc("SOL", "getSignaturesForAddress", [address, options]) as? [Any],
              list.count <= solPageSize else { throw Problem.invalid }
        return (tip, list)
    }

    private static func solana(_ primary: ChainClient, _ address: String, _ cursor: String?) async throws -> ChainPage {
        try Task.checkCancellation()
        if let cursor, !base58(cursor, 64...88) { throw Problem.invalid }
        var client = primary
        var tip: Int, list: [Any]
        do {
            (tip, list) = try await signatures(primary, address: address, cursor: cursor)
        } catch {
            try Task.checkCancellation()
            guard !(error is CancellationError), let recovery = primary.solRecovery else { throw error }
            // Repeat the full handshake, including slot, with the same cursor.
            // The original time and quota budget still apply on this route.
            client = recovery()
            (tip, list) = try await signatures(client, address: address, cursor: cursor)
        }
        // An RPC can return an empty address index while it catches up. Only
        // cross-check the head. Keep the original finalized tip tied to its
        // own result and never combine different cursors or providers' pages.
        if cursor == nil, list.isEmpty, let recovery = client.solRecovery {
            let other = recovery()
            do {
                let check = try await signatures(other, address: address, cursor: nil)
                if !check.items.isEmpty {
                    client = other
                    (tip, list) = check
                }
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                // The primary returned a valid empty result. An unavailable
                // cross-check must not replace it with invented movements.
            }
        }
        try Task.checkCancellation()
        var seen = Set<String>()
        var prior = Int.max
        var entries = [(String, Object)?]()
        for raw in list {
            guard let item = raw as? Object, let id = item["signature"] as? String,
                  base58(id, 64...88), id != cursor, seen.insert(id).inserted,
                  let height = try? slot(item["slot"]), height <= prior,
                  item["confirmationStatus"] as? String != "processed" else {
                entries.append(nil)
                continue
            }
            prior = height
            entries.append((id, item))
        }
        let ids = entries.compactMap { $0?.0 }
        let bulk = client.solTransactions
        var results = Object()
        if let bulk, !ids.isEmpty { results = try await batches(ids, bulk) }
        try Task.checkCancellation()
        var rows = [ChainRow]()
        var complete = true
        var boundary = cursor
        var triedRecovery = false
        var stopped = false
        var expanded = client
        for entry in entries {
            try Task.checkCancellation()
            guard let (id, item) = entry else { complete = false; continue }
            if let value = results[id] {
                do {
                    if let row = try solanaRow(value, item, id, address) { rows.append(row) }
                    if complete { boundary = id }
                    continue
                } catch {
                    // A missing v0 lookup table or transient null can often
                    // be recovered using the expanded public key list.
                }
            }
            let fallback = bulk != nil
            // Some nodes reject batch RPC entirely. Allow a single expanded
            // read per missing signature, up to the eight-item page limit.
            // Each read still consumes quota and shares the page deadline.
            if stopped {
                complete = false
                continue
            }
            var config = transactionConfig
            if fallback { config["encoding"] = "jsonParsed" }
            let value: Any
            do {
                if fallback && !triedRecovery, let recovery = client.solRecovery {
                    triedRecovery = true
                    // Recheck a missing/invalid batch result on the alternate
                    // endpoint. Keep the original signature, slot and payer
                    // validation. A failed handshake never leaks a signature.
                    let other = recovery()
                    do {
                        try await requireMainnet(other)
                        expanded = other
                    } catch {
                        try Task.checkCancellation()
                        if error is CancellationError { throw error }
                    }
                }
                try Task.checkCancellation()
                value = try await expanded.rpc("SOL", "getTransaction", [id, config])
                try Task.checkCancellation()
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                stopped = true
                complete = false
                continue
            }
            do {
                if let row = try solanaRow(value, item, id, address) { rows.append(row) }
                if complete { boundary = id }
            } catch {
                complete = false
            }
        }
        try Task.checkCancellation()
        let full = list.count == solPageSize
        // Never advance past the first unresolved signature. Even a valid
        // zero-change lookup advances this boundary. Verified older rows can
        // be displayed immediately and deduplicated on the next attempt.
        let tail = full ? entries.last.flatMap { $0?.0 } : nil
        return ChainPage(tip: tip, rows: rows, next: complete ? tail : boundary,
                         complete: complete, older: !complete && tail != boundary ? tail : nil)
    }

    private static func accountKeys(_ message: Object, _ meta: Object) throws -> [String] {
        var keys: [String]
        if let raw = message["accountKeys"] as? [String] {
            keys = raw
            // v0 indexes static keys followed by writable and read-only
            // lookups. Older transactions can omit the loaded-address field.
            if let loaded = meta["loadedAddresses"], !(loaded is NSNull) {
                guard let lookup = loaded as? Object, let writable = lookup["writable"] as? [String],
                      let readonly = lookup["readonly"] as? [String] else { throw Problem.invalid }
                keys += writable + readonly
            }
        } else if let parsed = message["accountKeys"] as? [Object] {
            // jsonParsed already includes all accounts, in balance order.
            keys = try parsed.map { entry in
                guard let pubkey = entry["pubkey"] as? String else { throw Problem.invalid }
                return pubkey
            }
        } else { throw Problem.invalid }
        guard (1...256).contains(keys.count), keys.allSatisfy({ base58($0, 32...44) }),
              Set(keys).count == keys.count else { throw Problem.invalid }
        return keys
    }

    private static func solanaRow(_ value: Any, _ item: Object, _ signature: String,
                                  _ address: String) throws -> ChainRow? {
        let height = try slot(item["slot"])
        guard let result = value as? Object, try slot(result["slot"]) == height,
              let tx = result["transaction"] as? Object, (tx["signatures"] as? [String])?.first == signature,
              let message = tx["message"] as? Object, let meta = result["meta"] as? Object,
              let err = meta["err"], let listedErr = item["err"], (err is NSNull) == (listedErr is NSNull),
              let pre = meta["preBalances"] as? [Any], let post = meta["postBalances"] as? [Any]
        else { throw Problem.invalid }
        if let version = result["version"], version as? String != "legacy" {
            guard try number(version) <= 1 else { throw Problem.invalid }
        }
        let keys = try accountKeys(message, meta)
        guard keys.count == pre.count, keys.count == post.count, let wallet = keys.firstIndex(of: address)
        else { throw Problem.invalid }
        let before = try pre.map(number)
        var after = try post.map(number)
        let fee = try number(meta["fee"])
        let old = before[wallet], new = after[wallet]
        let failed = !(err is NSNull)
        let paid = wallet == 0 ? fee : 0

        // Index zero is the actual payer, even for a third-party sponsored
        // transfer. Restore the fee only for reconciliation and peer lookup.
        // The row's delta must remain the exact observed wallet change.
        let (withoutFee, overflow) = after[0].addingReportingOverflow(fee)
        guard !overflow else { throw Problem.invalid }
        after[0] = withoutFee
        let changed = keys.indices.filter { before[$0] != after[$0] }
        var increases: UInt64 = 0, decreases: UInt64 = 0
        for i in changed {
            if after[i] > before[i] {
                let (total, overflow) = increases.addingReportingOverflow(after[i] - before[i])
                guard !overflow else { throw Problem.invalid }
                increases = total
            } else {
                let (total, overflow) = decreases.addingReportingOverflow(before[i] - after[i])
                guard !overflow else { throw Problem.invalid }
                decreases = total
            }
        }
        guard increases == decreases, !failed || changed.isEmpty else { throw Problem.invalid }
        // A receipt equal to the charged fee has a zero net balance change.
        guard new != old || paid > 0 else { return nil }
        let delta = new >= old ? String(new - old) : "-" + String(old - new)
        let timestamp = (try? index(result["blockTime"])) ?? (try? index(item["blockTime"])) ?? 0
        var peer: String?
        if !failed, changed.count == 2, changed.contains(wallet), let other = changed.first(where: { $0 != wallet }) {
            peer = keys[other]
        }
        return ChainRow(asset: "SOL", id: signature, time: timestamp, height: height, delta: delta,
                        fee: String(paid), peer: peer, failed: failed)
    }

    private static func ripple(_ client: ChainClient, _ address: String, _ cursor: String?) async throws -> ChainPage {
        try Task.checkCancellation()
        var params: Object = ["account": address, "api_version": 2, "ledger_index_min": -1,
                              "ledger_index_max": -1, "forward": false, "binary": false, "limit": 30]
        if let cursor {
            let parts = cursor.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let ledger = UInt32(parts[0]), ledger > 0, let seq = UInt32(parts[1]),
                  cursor == "\(ledger):\(seq)" else { throw Problem.invalid }
            params["marker"] = ["ledger": Int(ledger), "seq": Int(seq)]
        }
        // Mainnet is numeric 0 on xrpld and can be the string "0" on Clio.
        // Missing IDs, booleans and other numeric representations fail closed.
        guard let server = try await client.rpc("XRP", "server_info", [Object()]) as? Object,
              server["status"] as? String == "success", let info = server["info"] as? Object,
              (try? number(info["network_id"])) == 0 || info["network_id"] as? String == "0",
              let ledger = info["validated_ledger"] as? Object,
              try number(ledger["age"]) <= 30 else { throw Problem.invalid }
        let validatedTip = try index(ledger["seq"])
        try Task.checkCancellation()
        guard let page = try await client.rpc("XRP", "account_tx", [params]) as? Object,
              page["status"] as? String == "success", page["account"] as? String == address,
              validated(page["validated"]), let records = page["transactions"] as? [Any],
              records.count <= 400 else { throw Problem.invalid }
        try Task.checkCancellation()
        // The requested upper bound -1 means the latest validated ledger
        // actually searched. This can advance between the two RPC calls.
        let tip = try index(page["ledger_index_max"])
        guard abs(tip - validatedTip) <= 30 else { throw Problem.invalid }
        var next: String?
        if let marker = page["marker"] {
            guard let m = marker as? Object, let ledger = UInt32(exactly: try index(m["ledger"])),
                  let seq = UInt32(exactly: try number(m["seq"])) else { throw Problem.invalid }
            next = "\(ledger):\(seq)"
            guard next != cursor else { throw Problem.invalid }
        }
        var rows: [ChainRow] = []
        var complete = true
        var seen = Set<String>()
        for raw in records {
            do {
                guard let record = raw as? Object else { throw Problem.invalid }
                if let row = try rippleRow(record, address, tip) {
                    guard seen.insert(row.id).inserted else { throw Problem.invalid }
                    rows.append(row)
                }
            } catch {
                complete = false
            }
        }
        return ChainPage(tip: tip, rows: rows, next: next, complete: complete)
    }

    // API v2 supplies the validated ledger close time separately from
    // tx_json. Keep either representation within the Dart wire's Unix range.
    private static func rippleTime(_ record: Object, _ tx: Object) throws -> Int {
        let epoch: UInt64 = 946_684_800
        if let raw = tx["date"], !(raw is NSNull) {
            let seconds = try number(raw)
            guard seconds <= UInt64(UInt32.max) - epoch else { throw Problem.invalid }
            return Int(seconds + epoch)
        }
        guard let iso = record["close_time_iso"] as? String, iso.utf8.count <= 32 else { throw Problem.invalid }
        let parser = ISO8601DateFormatter()
        if iso.contains(".") { parser.formatOptions.insert(.withFractionalSeconds) }
        guard let date = parser.date(from: iso), let seconds = UInt32(exactly: date.timeIntervalSince1970),
              seconds >= epoch else { throw Problem.invalid }
        return Int(seconds)
    }

    private static func drops(_ value: Any?) throws -> Int64 {
        guard let text = value as? String, let amount = Int64(text),
              (0...100_000_000_000_000_000).contains(amount), String(amount) == text
        else { throw Problem.invalid }
        return amount
    }

    private static func rippleRow(_ record: Object, _ address: String, _ tip: Int) throws -> ChainRow? {
        guard validated(record["validated"]), let tx = record["tx_json"] as? Object,
              let id = record["hash"] as? String, id.utf8.count == 64,
              id.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let meta = record["meta"] as? Object, let status = meta["TransactionResult"] as? String,
              status == "tesSUCCESS" || status.hasPrefix("tec"),
              let nodes = meta["AffectedNodes"] as? [Object], let sender = tx["Account"] as? String
        else { throw Problem.invalid }
        let height = try index(record["ledger_index"])
        guard height <= tip, !id.utf8.allSatisfy({ $0 == 48 }) else { throw Problem.invalid }

        // Only AccountRoot.Balance is native XRP. This also handles partial
        // payments, routed exchanges and account funding without trusting the
        // requested Amount/DeliverMax or accidentally counting trust lines.
        var change: Int64?
        for wrapper in nodes {
            guard wrapper.count == 1, let (kind, value) = wrapper.first, let node = value as? Object,
                  let type = node["LedgerEntryType"] as? String else { throw Problem.invalid }
            guard type == "AccountRoot" else { continue }
            // A trust line update can touch an AccountRoot only to link
            // PreviousTxnID. With no changed fields there is no XRP delta.
            if kind == "ModifiedNode", node["PreviousFields"] == nil, node["FinalFields"] == nil { continue }
            guard let fields = node[kind == "CreatedNode" ? "NewFields" : "FinalFields"] as? Object,
                  let account = fields["Account"] as? String else { throw Problem.invalid }
            guard account == address else { continue }
            guard change == nil else { throw Problem.invalid }
            let previous = (node["PreviousFields"] as? Object)?["Balance"]
            switch kind {
            case "CreatedNode": change = try drops(fields["Balance"])
            case "ModifiedNode":
                change = try previous.map { try drops(fields["Balance"]) - drops($0) } ?? 0
            case "DeletedNode": change = try -drops(previous ?? fields["Balance"])
            default: throw Problem.invalid
            }
        }
        guard let change, change != 0 else { return nil }
        let destination = tx["Destination"] as? String
        let participant = sender == address ? destination : (destination == address ? sender : nil)
        let peer = participant.flatMap { $0 != address && $0.hasPrefix("r") && base58($0, 25...35) ? $0 : nil }
        var payer = tx["Delegate"] as? String ?? sender
        if let flags = tx["SponsorFlags"], try number(flags) & 1 != 0 {
            guard let sponsor = tx["Sponsor"] as? String else { throw Problem.invalid }
            payer = sponsor
        }
        var fee = payer == address ? try drops(tx["Fee"]) : 0
        if status == "tecINSUFF_FEE", change < 0 { fee = min(fee, -change) }
        // Only display metadata from this validated transaction. A zero
        // destination tag is valid. A zero Sequence denotes a ticket.
        let tag = peer == nil ? nil : (try? number(tx["DestinationTag"])).flatMap(UInt32.init(exactly:))
        let sequence = sender == address ? try? index(tx["Sequence"]) : nil
        return ChainRow(asset: "XRP", id: id.uppercased(), time: try rippleTime(record, tx), height: height,
                        delta: String(change), fee: String(fee), peer: peer,
                        failed: status != "tesSUCCESS", tag: tag.map(Int.init), nonce: sequence)
    }
}

/// A public index finds transaction IDs. Canonical chain transactions and
/// receipts determine transfers, fees, token events and confirmation state.
/// This reader never handles keys or provides inputs to the spending path.
enum EVMHistory {
    private typealias JSON = [String: Any]
    private enum Failure: Error { case invalid }
    private static let tether = "0xdac17f958d2ee523a2206206994597c13d831ec7"
    private static let transfer = "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
    private static let mainnet = "https://api.routescan.io/v2/network/mainnet/evm/1/"
    private static let routescan = mainnet + "etherscan/api?"
    private static let pageSize = 6
    private static let window = 12

    private static func object(_ input: Any?) throws -> JSON {
        guard let result = input as? JSON else { throw Failure.invalid }
        return result
    }

    // Some RPC versions encode absent optional fields as JSON null.
    // Non-null malformed fields must still fail all normal checks.
    private static func optional(_ value: Any?) -> Any? {
        value is NSNull ? nil : value
    }

    private static func number(_ input: Any?, upper: Int) throws -> Int {
        let s: String
        if let string = input as? String { s = string }
        else if let n = input as? NSNumber, String(cString: n.objCType) != "c" { s = n.stringValue }
        else { throw Failure.invalid }
        guard s.utf8.count <= 12, let n = Int(s), String(n) == s, n > 0, n <= upper else { throw Failure.invalid }
        return n
    }

    private static func hex(_ input: Any?, count: Int? = nil) throws -> String {
        guard let text = input as? String, text.utf8.count <= 66, text.hasPrefix("0x") else { throw Failure.invalid }
        let result = text.lowercased()
        let digits = result.utf8.dropFirst(2)
        guard !digits.isEmpty, digits.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              count.map({ digits.count == $0 }) ?? (digits.count == 1 || digits.first != 48) else { throw Failure.invalid }
        return result
    }

    private static func quantity(_ raw: Any?) throws -> Int {
        guard let result = Int(try hex(raw).dropFirst(2), radix: 16), result >= 0 else { throw Failure.invalid }
        return result
    }

    // No Double conversion, including for wei values beyond UInt64. Native
    // amounts and Tether units fit below 31 decimal digits. The bounded page
    // and log counts leave headroom inside Decimal's 38 exact digits.
    private static func units(_ x: Any?, abi: Bool = false) throws -> Decimal {
        let digits = try hex(x, count: abi ? 64 : nil).utf8.dropFirst(2).drop(while: { $0 == 48 })
        guard digits.count <= 25 else { throw Failure.invalid }
        var result = Decimal.zero
        for digit in digits { result = result * 16 + Decimal(Int(digit < 58 ? digit - 48 : digit - 87)) }
        return result
    }

    private static func decimal(_ x: Any?) throws -> Decimal {
        guard let s = x as? String, (1...31).contains(s.utf8.count),
              s.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { throw Failure.invalid }
        return value
    }

    private static func text(_ x: Decimal) -> String {
        NSDecimalNumber(decimal: x).stringValue
    }

    private static func recipient(_ value: Any?) throws -> String? {
        if value is NSNull { return nil }
        return try hex(value, count: 40)
    }

    private struct Trace {
        let key: String
        let from: String
        let to: String
        let amount: Decimal
    }

    private struct Candidate {
        let id: String
        let stamp: Int
        let height: Int?
        var block: String?
        var expectsToken = false
        var expectsDirect = false
        var traces = [Trace]()
        var key: Int { height ?? stamp }
    }

    private struct Feed {
        var list = [Candidate]()
        var complete = true
        var boundary: Int?
        var exhausted = false
    }

    private static func discover(_ client: ChainClient, network: String, address: String,
                                 action: String, before: Int?, size: Int = window) async throws -> Feed {
        let eth = network == "ETH"
        let url: URL
        if eth {
            let filter = action == "tokentx" ? "&contractaddress=" + tether : ""
            let api = routescan + "module=account&action=" + action + filter + "&address=" + address
            guard let endpoint = URL(string: api + "&page=1&offset=\(size)&sort=desc&startblock=0&endblock=\(before ?? 99999999)") else { throw Failure.invalid }
            url = endpoint
        } else {
            // Binplorer publishes this fixed public access value. No user
            // credential, stored token or external URL enters the request.
            let tail = before.map { "&timestamp=\($0)" } ?? ""
            guard let endpoint = URL(string: "https://api.binplorer.com/getAddressTransactions/\(address)?apiKey=freekey&limit=\(size)&showZeroValues=true" + tail) else { throw Failure.invalid }
            url = endpoint
        }
        let body = try await client.get(url)
        let entries: [Any]
        if eth {
            let response = try object(body)
            guard response["error"] == nil, let items = response["result"] as? [Any] else { throw Failure.invalid }
            let status = response["status"] as? String
            // The internal-transfer index uses this precise empty envelope,
            // while the other two streams normally return status "1".
            guard status == "1" || (status == "0" && items.isEmpty &&
                  response["message"] as? String == "No transactions found") else { throw Failure.invalid }
            entries = items
        } else {
            guard let items = body as? [Any] else { throw Failure.invalid }
            entries = items
        }
        guard entries.count <= size else { throw Failure.invalid }
        if eth, entries.count == size, (size == window || (size == 128 && action != "tokentx")),
           let height = try? number((entries.first as? JSON)?["blockNumber"], upper: 99_999_999),
           entries.allSatisfy({ (try? number(($0 as? JSON)?["blockNumber"], upper: 99_999_999)) == height }) {
            // Re-read a dense block with more room for the full trace set.
            // Only the verification queue below is allowed to materialise rows.
            if size == window {
                return try await discover(client, network: network, address: address,
                                          action: action, before: before, size: 128)
            }
            // One final bounded native-only expansion. Keep the known
            // hashes and an explicit gap if the provider caps its offset.
            if let larger = try? await discover(client, network: network, address: address,
                                                action: action, before: before, size: 256),
               larger.list.count > size { return larger }
            try Task.checkCancellation()
        }
        if !eth, entries.count == size, size == window,
           let stamp = try? number((entries.first as? JSON)?["timestamp"], upper: 4_102_444_800),
           entries.allSatisfy({ (try? number(($0 as? JSON)?["timestamp"], upper: 4_102_444_800)) == stamp }) {
            return try await discover(client, network: network, address: address,
                                      action: action, before: before, size: 50)
        }
        var feed = Feed()
        var previous = before ?? Int.max
        for raw in entries {
            do {
                // Isolate a malformed item. Other hashes on the same page
                // can still be checked independently against their receipts.
                let entry = try object(raw)
                let stamp = try number(entry[eth ? "timeStamp" : "timestamp"], upper: 4_102_444_800)
                let height = eth ? try number(entry["blockNumber"], upper: 99_999_999) : nil
                let key = height ?? stamp
                guard stamp >= 1_438_269_973, key <= previous else { throw Failure.invalid }
                let hash = try hex(entry["hash"], count: 64)
                let block = try optional(entry["blockHash"]).map { try hex($0, count: 64) }
                var item = Candidate(id: hash, stamp: stamp, height: height, block: block,
                                     expectsToken: action == "tokentx", expectsDirect: action == "txlist")
                if action == "tokentx" {
                    guard try hex(entry["contractAddress"], count: 40) == tether,
                          try number(entry["tokenDecimal"], upper: 6) == 6 else { throw Failure.invalid }
                }
                if action == "txlistinternal" {
                    guard let error = entry["isError"] as? String, error == "0" || error == "1" else { throw Failure.invalid }
                    if error == "1" { previous = key; continue }
                    let amount = try decimal(entry["value"])
                    if amount == 0 { previous = key; continue }
                    guard let kind = entry["type"] as? String,
                          ["call", "create", "create2", "suicide", "selfdestruct"].contains(kind),
                          let trace = entry["traceId"] as? String, (1...128).contains(trace.utf8.count),
                          trace.utf8.allSatisfy({ (48...57).contains($0) || $0 == 95 }) else { throw Failure.invalid }
                    let from = try hex(entry["from"], count: 40)
                    let to = try hex((kind == "create" || kind == "create2") ? entry["contractAddress"] : entry["to"], count: 40)
                    guard from == address || to == address else { throw Failure.invalid }
                    item.traces.append(Trace(key: trace, from: from, to: to, amount: amount))
                }
                previous = key
                feed.list.append(item)
            } catch {
                feed.complete = false
            }
        }
        // Block/time cursors are inclusive. A full trailing block/second
        // might contain additional records. Re-read that whole group next.
        if entries.count == size && previous != Int.max { feed.boundary = previous }
        return feed
    }

    // The Data API can still respond when the compatible API is short,
    // down or malformed. Ignore provider links. Each hash must pass the
    // same transaction and receipt checks as a primary candidate.
    private static func supplement(_ client: ChainClient, source: ChainClient, address: String,
                                   before: Int?, action: String) async throws -> Feed {
        try Task.checkCancellation()
        let operations = action == "txlistinternal"
        let tokens = action == "tokentx"
        let limit = 25
        let clock = ISO8601DateFormatter()
        var path = mainnet + "address/" + address
        if tokens {
            // This address endpoint has no contract or block filter. Only
            // an exhausted response can cover a missing USDT stream.
            path += "/erc20-transfers?limit=\(limit)"
        } else if operations {
            path += "/internal-operations?sort=desc&limit=\(limit)"
            if let before {
                // This endpoint accepts exclusive UTC timestamps only. Use
                // the exact inclusive cursor block from the checked RPC.
                let key = "0x" + String(before, radix: 16)
                let block = try object(await source.rpc("ETH", "eth_getBlockByNumber", [key, false]))
                guard try quantity(block["number"]) == before else { throw Failure.invalid }
                _ = try hex(block["hash"], count: 64)
                let stamp = try quantity(block["timestamp"])
                guard (1_438_269_973...4_102_444_800).contains(stamp) else { throw Failure.invalid }
                path += "&timestampTo=" + clock.string(from: Date(timeIntervalSince1970: TimeInterval(stamp + 1)))
            }
        } else {
            path += "/transactions?categories=evm_tx&sort=desc&limit=\(limit)"
            if let before { path += "&blockNumberTo=\(before + 1)" }
        }
        guard let url = URL(string: path) else { throw Failure.invalid }
        let body = try object(await client.get(url))
        try Task.checkCancellation()
        guard body["error"] == nil, let entries = body["items"] as? [Any], entries.count <= limit
        else { throw Failure.invalid }
        var items = [String:Candidate]()
        var conflicts = Set<String>()
        var last: Int?
        var feed = Feed()
        for entry in entries {
            var parent: String?
            do {
                let raw = try object(entry)
                guard raw["chainId"] as? String == "1",
                      raw["blockNumber"] is NSNumber, let time = raw["timestamp"] as? String,
                      time.utf8.count <= 32 else { throw Failure.invalid }
                let height = try number(raw["blockNumber"], upper: 99_999_999)
                guard height <= (before ?? Int.max) else { continue }
                if let last, height > last { feed.complete = false }
                last = height
                if tokens {
                    guard try hex(raw["tokenAddress"], count: 40) == tether else { continue }
                    if let decimals = optional(raw["tokenDecimals"]),
                       try number(decimals, upper: 6) != 6 { throw Failure.invalid }
                }
                let id = try hex(raw[operations || tokens ? "txHash" : "id"], count: 64)
                guard !conflicts.contains(id) else { continue }
                parent = id
                let block: String?
                if operations || tokens { block = nil } else { block = try hex(raw["blockHash"], count: 64) }
                // Block timestamps are whole seconds. Accept canonical UTC
                // with or without zero milliseconds, rejecting invalid dates.
                let utc = time.hasSuffix(".000Z") ? String(time.dropLast(5)) + "Z" : time
                guard let date = clock.date(from: utc), clock.string(from: date) == utc else { throw Failure.invalid }
                let stamp = Int(date.timeIntervalSince1970)
                guard (1_438_269_973...4_102_444_800).contains(stamp) else { throw Failure.invalid }
                if let prior = items[id], prior.height != height || prior.block != block || prior.stamp != stamp {
                    throw Failure.invalid
                }
                var candidate = items[id] ?? Candidate(id: id, stamp: stamp, height: height, block: block,
                                                       expectsToken: tokens, expectsDirect: action == "txlist")
                if operations {
                    // A trace is index evidence, not a receipt log. Require a
                    // successful operation and a successful parent in verify().
                    guard let status = raw["status"] as? NSNumber, String(cString: status.objCType) == "c"
                    else { throw Failure.invalid }
                    if !status.boolValue { continue }
                    let amount = try decimal(raw["value"])
                    if amount == 0 { continue }
                    let from = try hex(raw["from"], count: 40)
                    let to = try hex(raw["to"], count: 40)
                    guard from == address || to == address,
                          let kind = raw["type"] as? String,
                          ["call","create","create2","selfdestruct","suicide"].contains(kind.lowercased()),
                          let index = raw["opIndex"] as? NSNumber, String(cString: index.objCType) != "c",
                          let key = UInt32(index.stringValue), String(key) == index.stringValue
                    else { throw Failure.invalid }
                    candidate.traces.append(Trace(key: String(key), from: from, to: to, amount: amount))
                } else {
                    let from = try hex(raw["from"], count: 40)
                    let to = try recipient(raw["to"])
                    guard tokens || raw["type"] as? String == "evm_tx", from == address || to == address
                    else { throw Failure.invalid }
                }
                items[id] = candidate
            } catch {
                feed.complete = false
                if let parent { items[parent] = nil; conflicts.insert(parent) }
            }
        }
        let link = body["link"] as? JSON
        let token = link?["nextToken"] as? String
        feed.exhausted = entries.count < limit && link != nil &&
            optional(link?["next"]) == nil && optional(link?["nextToken"]) == nil
        if tokens {
            // A full, unrelated token window must never advance or mask
            // the native ETH cursor. Keep any located USDT rows for retry.
            if entries.count == limit || token?.isEmpty == false || optional(link?["next"]) != nil {
                feed.complete = false
            }
        } else if entries.count == limit || token?.isEmpty == false {
            feed.boundary = last
            if last == nil { feed.complete = false }
            // Never add part of a split trace set to a wallet's net ETH.
            if operations { items = items.filter { $0.value.height != last } }
        }
        feed.list = Array(items.values)
        return feed
    }

    // The archive is used only when the primary has no response or has
    // pruned a transaction/receipt. Never replace conflicting evidence.
    // Concurrent lookups share a single fresh mainnet check per page.
    private actor Archive {
        private let make: () -> ChainClient
        private var client: ChainClient?
        private var proof: Task<Bool, Error>?

        init(make: @escaping () -> ChainClient) { self.make = make }

        func identify() async throws -> ChainClient {
            try Task.checkCancellation()
            let task: Task<Bool, Error>
            if let running = proof {
                task = running
            } else {
                let backup = make()
                client = backup
                task = Task {
                    try quantity(await backup.rpc("ETH", "eth_chainId", [])) == 1
                }
                proof = task
            }
            let verified = try await withTaskCancellationHandler(operation: {
                try await task.value
            }, onCancel: { task.cancel() })
            try Task.checkCancellation()
            guard verified, let client else { throw Failure.invalid }
            return client
        }
    }

    private static func lookup(_ client: ChainClient, network: String, method: String, args: [Any]) async throws -> Any? {
        do {
            let result = try await client.rpc(network, method, args)
            return result is NSNull ? nil : result
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as Failure {
            throw error
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    private static func resilient(_ primary: ChainClient, fallback: @escaping () -> ChainClient) -> ChainClient {
        let archive = Archive(make: fallback)
        return ChainClient(get: primary.get, rpc: { network, method, args in
            guard network == "ETH", ["eth_getTransactionByHash", "eth_getTransactionReceipt"].contains(method)
            else { throw Failure.invalid }
            if let result = try await lookup(primary, network: network, method: method, args: args) { return result }
            let secondary = try await archive.identify()
            return try await secondary.rpc(network, method, args)
        })
    }

    // When a node prunes one half of a transaction, use the existing
    // explorer proxy only for the missing half. Never let the explorer
    // serve as both transaction and receipt authority.
    private static func evidence(_ client: ChainClient, network: String, id: String) async throws -> (JSON, JSON) {
        async let transaction = lookup(client, network: network, method: "eth_getTransactionByHash", args: [id])
        async let receipt = lookup(client, network: network, method: "eth_getTransactionReceipt", args: [id])
        let (tx, record) = try await (transaction, receipt)
        try Task.checkCancellation()
        if let tx, let record { return try (object(tx), object(record)) }
        guard network == "ETH", tx != nil || record != nil else { throw Failure.invalid }
        let action = tx == nil ? "eth_getTransactionByHash" : "eth_getTransactionReceipt"
        guard let url = URL(string: routescan + "module=proxy&action=" + action + "&txhash=" + id)
        else { throw Failure.invalid }
        let body = try object(await client.get(url))
        try Task.checkCancellation()
        guard body["error"] == nil, body["jsonrpc"] as? String == "2.0" else { throw Failure.invalid }
        let recovered = try object(body["result"])
        return try (object(tx ?? recovered), object(record ?? recovered))
    }

    private struct Net {
        var value = Decimal.zero
        var peers = Set<String>()
        var involvesOwner = false
        mutating func add(_ who: String, _ from: String, _ to: String?, _ amount: Decimal) {
            if from == who || to == who { involvesOwner = true }
            guard amount > 0, from != to else { return }
            if from == who {
                value -= amount
                if let other = to { peers.insert(other) }
            } else if to == who {
                value += amount
                peers.insert(from)
            }
        }
        var peer: String? { peers.count == 1 ? peers.first : nil }
    }

    private static func usdt(_ logs: Any?, item: Candidate, address: String, block: String, height: Int) throws -> Net {
        guard let list = logs as? [JSON], list.count <= 4096 else { throw Failure.invalid }
        var result = Net()
        var seen = Set<Int>()
        for log in list {
            guard try hex(log["address"], count: 40) == tether else { continue }
            guard let topics = log["topics"] as? [String], let name = topics.first else { throw Failure.invalid }
            if name.lowercased() != transfer { continue }
            guard topics.count == 3, log["removed"] as? Bool == false,
                  try hex(log["transactionHash"], count: 64) == item.id,
                  try hex(log["blockHash"], count: 64) == block,
                  try quantity(log["blockNumber"]) == height,
                  seen.insert(try quantity(log["logIndex"])).inserted else { throw Failure.invalid }
            func account(_ word: String) throws -> String {
                let value = try hex(word, count: 64)
                guard value.hasPrefix("0x" + String(repeating: "0", count: 24)) else { throw Failure.invalid }
                return "0x" + value.suffix(40)
            }
            let amount = try units(log["data"], abi: true)
            result.add(address, try account(topics[1]), try account(topics[2]), amount)
        }
        return result
    }

    private struct Verified {
        let rows: [ChainRow]
        let sent: Bool
        let complete: Bool
    }

    private static func verify(_ client: ChainClient, network: String, address: String,
                               item: Candidate, tip: Int, tipTime: Int) async throws -> Verified {
        try Task.checkCancellation()
        let (tx, record) = try await evidence(client, network: network, id: item.id)
        let height = try quantity(tx["blockNumber"])
        let block = try hex(tx["blockHash"], count: 64)
        let sender = try hex(tx["from"], count: 40)
        let target = try recipient(tx["to"])
        let status = try quantity(record["status"])
        let stamp = try optional(tx["blockTimestamp"]).map { try quantity($0) } ?? item.stamp
        guard height > 0, height <= tip + 32768, item.height == nil || item.height == height,
              item.block == nil || item.block == block, stamp == item.stamp,
              (height <= tip ? stamp <= tipTime : stamp >= tipTime), status <= 1,
              try hex(tx["hash"], count: 64) == item.id,
              try hex(record["transactionHash"], count: 64) == item.id,
              try quantity(record["blockNumber"]) == height,
              try hex(record["blockHash"], count: 64) == block,
              try hex(record["from"], count: 40) == sender,
              try recipient(record["to"]) == target else { throw Failure.invalid }
        if let chain = optional(tx["chainId"]), try quantity(chain) != (network == "ETH" ? 1 : 56) { throw Failure.invalid }

        if network == "ETH", let a = optional(tx["transactionIndex"]), let b = optional(record["transactionIndex"]),
           try quantity(a) != quantity(b) { throw Failure.invalid }
        let own = sender == address
        let nonce = own ? try? quantity(tx["nonce"]) : nil
        var native = Net()
        var token = Net()
        var allEvents = true
        if status == 1 {
            let amount = try units(tx["value"])
            native.add(address, sender, target, amount)
            // Internal ETH calls have no log on the base protocol. Use the
            // address indexer's trace amounts only for successful parent
            // transactions, deduplicated by trace path. Never count a root
            // transfer reported a second time in the trace list.
            var paths = [String: Trace]()
            for trace in item.traces {
                if let previous = paths[trace.key] {
                    guard previous.from == trace.from, previous.to == trace.to,
                          previous.amount == trace.amount else { throw Failure.invalid }
                    continue
                }
                paths[trace.key] = trace
                if trace.from == sender && trace.to == target && trace.amount == amount { continue }
                native.add(address, trace.from, trace.to, trace.amount)
            }
            if network == "ETH" {
                // A malformed token event cannot erase a separately verified
                // native transfer or gas payment. Keep token coverage partial.
                do { token = try usdt(record["logs"], item: item, address: address, block: block, height: height) }
                catch { allEvents = false }
            }
        }
        var fee = Decimal.zero
        if own {
            let used = try quantity(record["gasUsed"])
            let price = try units(optional(record["effectiveGasPrice"]) ?? tx["gasPrice"])
            guard used > 0, used <= 10_000_000_000, price <= Decimal(UInt64.max) else { throw Failure.invalid }
            fee = Decimal(used) * price
            if optional(record["blobGasUsed"]) != nil || optional(record["blobGasPrice"]) != nil {
                let blob = try quantity(record["blobGasUsed"])
                let blobPrice = try units(record["blobGasPrice"])
                guard blob <= 10_000_000_000, blobPrice <= Decimal(UInt64.max) else { throw Failure.invalid }
                fee += Decimal(blob) * blobPrice
            }
            native.value -= fee
        }
        var rows = [ChainRow]()
        if native.value != 0 || own {
            rows.append(ChainRow(asset: network, id: item.id, time: stamp, height: height,
                                 delta: text(native.value), fee: text(fee),
                                 peer: own && native.value == -fee ? target : native.peer, failed: status == 0,
                                 nonce: nonce))
        }
        if token.value != 0 {
            rows.append(ChainRow(asset: "USDT", id: item.id, time: stamp, height: height,
                                 delta: text(token.value), fee: "0", peer: token.peer, failed: false,
                                 nonce: nonce))
        }
        // A well-formed but unrelated receipt cannot close a discovery gap.
        // Keep independently established native transfers and fees visible.
        if item.expectsToken && !token.involvesOwner { allEvents = false }
        if item.expectsDirect && !own && target != address { allEvents = false }
        return Verified(rows: rows, sent: own, complete: allEvents)
    }

    // Binplorer indexes direct calls only. Carry the net BNB change and
    // outgoing count between pages and reconcile at the end. An internal
    // credit, skipped direct transaction or stale index can leave a gap.
    private struct Totals {
        var sum = Decimal.zero
        var sent = 0
        var covered = true

        mutating func add(_ rows: [ChainRow], sentCount: Int, complete: Bool) throws {
            sent += sentCount
            covered = covered && complete
            for row in rows {
                guard let amount = Decimal(string: row.delta, locale: Locale(identifier: "en_US_POSIX")) else { throw Failure.invalid }
                sum += amount
            }
            guard text(abs(sum)).count <= 35, sent <= 4_294_967_295 else { throw Failure.invalid }
        }

        func reconcile(_ client: ChainClient, address: String) async -> Bool {
            guard covered else { return false }
            do {
                async let funds = client.rpc("BNB", "eth_getBalance", [address,"latest"])
                async let count = client.rpc("BNB", "eth_getTransactionCount", [address,"latest"])
                let balance = try units(await funds)
                let nonce = try quantity(await count)
                return sum == balance && nonce == sent
            } catch { return false }
        }
    }

    private static func head(_ client: ChainClient, network: String) async throws -> (Int, Int) {
        // Bound each of the two possible ETH head reads separately. A
        // non-responsive primary must leave time to identify the archive.
        let deadline = network == "ETH" ? min(EthereumIndexQuota.deadline,
            DispatchTime.now().uptimeNanoseconds + 5_000_000_000) : EthereumIndexQuota.deadline
        return try await EthereumIndexQuota.$deadline.withValue(deadline) {
            try await readHead(client, network: network)
        }
    }

    private static func readHead(_ client: ChainClient, network: String) async throws -> (Int, Int) {
        async let chain = client.rpc(network, "eth_chainId", [])
        async let finalBlock = client.rpc(network, "eth_getBlockByNumber", ["finalized",false])
        let identity = try await chain
        if identity is NSNull { throw ChainReadError.invalid }
        guard try quantity(identity) == (network == "ETH" ? 1 : 56) else { throw Failure.invalid }
        let body = try await finalBlock
        if body is NSNull { throw ChainReadError.invalid }
        let final = try object(body)
        let tip = try quantity(final["number"])
        let stamp = try quantity(final["timestamp"])
        _ = try hex(final["hash"], count: 64)
        guard tip > 0, tip <= 4_294_967_295, stamp >= 1_438_269_973, stamp <= 4_102_444_800 else { throw Failure.invalid }
        return (tip, stamp)
    }

    static func read(_ client: ChainClient, network: String, address: String, cursor: String?) async throws -> ChainPage {
        let deadline = DispatchTime.now().uptimeNanoseconds + 34_000_000_000
        return try await EthereumIndexQuota.$deadline.withValue(deadline) {
            try await page(client, network: network, address: address, cursor: cursor)
        }
    }

    private static func page(_ client: ChainClient, network: String, address: String, cursor: String?) async throws -> ChainPage {
        let who = try hex(address, count: 40)
        guard network == "ETH" || network == "BNB" else { throw Failure.invalid }
        let eth = network == "ETH"
        let bound: Int?
        var anchor: String?
        var totals = Totals()
        if let token = cursor {
            guard token.utf8.count <= 192 else { throw Failure.invalid }
            let fields = token.components(separatedBy: ".")
            guard (eth ? (2...3).contains(fields.count) : (6...7).contains(fields.count)), fields[0] == network else { throw Failure.invalid }
            bound = try number(fields[1], upper: eth ? 99_999_999 : 4_102_444_800)
            if eth && fields.count == 3 { anchor = try hex(fields[2], count: 64) }
            if !eth {
                if fields.count == 7 { anchor = try hex(fields[6], count: 64) }
                guard fields[2] == who, fields[3].utf8.count <= 36,
                      let sum = Decimal(string: fields[3], locale: Locale(identifier: "en_US_POSIX")),
                      text(sum) == fields[3], text(abs(sum)).count <= 35,
                      let sent = Int(fields[4]), String(sent) == fields[4], (0...4_294_967_295).contains(sent),
                      fields[5] == "1" || fields[5] == "0" else { throw Failure.invalid }
                totals = Totals(sum: sum, sent: sent, covered: fields[5] == "1")
            }
        } else { bound = nil }
        let tip: Int, stamp: Int
        let verifier: ChainClient
        let source: ChainClient
        do {
            (tip, stamp) = try await head(client, network: network)
            source = client
            if eth, let recovery = client.ethRecovery {
                verifier = resilient(client, fallback: recovery)
            } else {
                verifier = client
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let malformed as Failure {
            throw malformed
        } catch {
            try Task.checkCancellation()
            guard eth, let recovery = client.ethRecovery else { throw error }
            verifier = recovery()
            (tip, stamp) = try await head(verifier, network: network)
            source = verifier
        }

        let actions = eth ? ["txlist","txlistinternal","tokentx"] : ["direct"]
        var complete = true
        var cutoff = 0
        var items = [String:Candidate]()
        var conflicts = Set<String>()
        var responding = 0
        // A slow token request used to consume two full HTTP timeouts and
        // hold up both native cross-checks. Start each repair independently.
        // Preserve at least 12s of the page for transaction/receipt evidence.
        let now = DispatchTime.now().uptimeNanoseconds
        let end = eth ? min(EthereumIndexQuota.deadline - 12_000_000_000, now + 11_000_000_000)
                      : EthereumIndexQuota.deadline
        let primaryEnd = eth ? min(end, now + 7_000_000_000) : end
        var primary = [String: Feed]()
        var repairs = [String: Feed]()
        await withTaskGroup(of: (String, Feed?, Feed?).self) { group in
            for action in actions {
                group.addTask {
                    let feed = await EthereumIndexQuota.$deadline.withValue(primaryEnd) {
                        try? await discover(client, network: network, address: who, action: action, before: bound)
                    }
                    guard eth, !Task.isCancelled,
                          feed?.complete != true || (action != "tokentx" && feed?.boundary == nil)
                    else { return (action, feed, nil) }
                    let limit = min(end, DispatchTime.now().uptimeNanoseconds + 4_000_000_000)
                    let extra = await EthereumIndexQuota.$deadline.withValue(limit) {
                        try? await supplement(client, source: source, address: who, before: bound, action: action)
                    }
                    return (action, feed, extra)
                }
            }
            for await (action, feed, extra) in group {
                primary[action] = feed
                repairs[action] = extra
            }
        }
        try Task.checkCancellation()
        // Merge primaries before supplements regardless of response order.
        // Conflicting primary facts quarantine the hash. An optional source
        // cannot overwrite independent, valid primary evidence.
        for action in actions {
            guard let feed = primary[action] else {
                // Only a full replacement for an absent ID list is enough.
                // Missing traces or malformed primary rows remain retryable.
                if action == "txlistinternal" || repairs[action]?.complete != true ||
                    repairs[action]?.exhausted != true { complete = false }
                continue
            }
            responding += 1
            complete = complete && feed.complete
            cutoff = max(cutoff, feed.boundary ?? 0)
            for item in feed.list where !conflicts.contains(item.id) {
                guard var existing = items[item.id] else { items[item.id] = item; continue }
                guard existing.height == item.height, existing.stamp == item.stamp,
                      existing.block == nil || item.block == nil || existing.block == item.block else {
                    complete = false
                    conflicts.insert(item.id)
                    items[item.id] = nil
                    continue
                }
                existing.block = existing.block ?? item.block
                existing.expectsToken = existing.expectsToken || item.expectsToken
                existing.expectsDirect = existing.expectsDirect || item.expectsDirect
                existing.traces += item.traces
                items[item.id] = existing
            }
        }
        for action in actions {
            guard let extra = repairs[action] else { continue }
            if !extra.list.isEmpty { responding += 1 }
            complete = complete && extra.complete
            cutoff = max(cutoff, extra.boundary ?? 0)
            for item in extra.list where !conflicts.contains(item.id) {
                guard var existing = items[item.id] else { items[item.id] = item; continue }
                guard existing.height == item.height, existing.stamp == item.stamp,
                      existing.block == nil || item.block == nil || existing.block == item.block else {
                    complete = false
                    continue
                }
                existing.block = existing.block ?? item.block
                existing.expectsToken = existing.expectsToken || item.expectsToken
                existing.expectsDirect = existing.expectsDirect || item.expectsDirect
                // opIndex and traceId are unrelated identifiers.
                // Never combine both representations of one trace set.
                if existing.traces.isEmpty { existing.traces = item.traces }
                items[item.id] = existing
            }
        }
        try Task.checkCancellation()
        guard responding > 0 else { throw Failure.invalid }
        var ordered = items.values.sorted { $0.key != $1.key ? $0.key > $1.key : $0.id < $1.id }
        if let anchor {
            // An account can have more than six distinct transactions in
            // one block. Rebuild that block and resume after the exact hash.
            guard let index = ordered.firstIndex(where: { $0.key == bound && $0.id == anchor }) else {
                throw Failure.invalid
            }
            ordered.removeFirst(index + 1)
        }
        var selected = [Candidate]()
        var nextKey = cutoff
        var nextAnchor: String?
        for item in ordered {
            if item.key <= cutoff { break }
            if selected.count == pageSize {
                nextKey = item.key
                if selected.last?.key == nextKey {
                    nextAnchor = selected.last?.id
                } else {
                    while selected.last?.key == nextKey { selected.removeLast() }
                }
                break
            }
            selected.append(item)
        }
        if selected.isEmpty && nextKey > 0 && ordered.first?.key == nextKey {
            // The expanded index window is still saturated. Keep the gap
            // explicit, but let Activity visit every known Ethereum hash.
            let dense = ordered.prefix { $0.key == nextKey }
            selected = Array(dense.prefix(pageSize))
            if dense.count > pageSize {
                nextAnchor = selected.last?.id
            } else {
                nextKey -= 1
            }
            complete = false
        }
        if let bound = bound, nextKey >= bound && nextAnchor == nil {
            complete = false
            nextKey = bound - 1
        }
        var rows = [ChainRow]()
        var sentCount = 0
        await withTaskGroup(of: Verified?.self) { group in
            // Each candidate issues two RPCs. Keep up to three ETH pairs
            // in flight, starting the next pair as soon as a slot opens.
            let parallel = eth ? 3 : pageSize
            var queue = selected.makeIterator()
            let check: @Sendable (Candidate) async -> Verified? = { item in
                try? await verify(verifier, network: network, address: who, item: item, tip: tip, tipTime: stamp)
            }
            for _ in 0..<parallel {
                guard let item = queue.next() else { break }
                group.addTask { await check(item) }
            }
            for await batch in group {
                if !Task.isCancelled, let item = queue.next() {
                    group.addTask { await check(item) }
                }
                if let batch {
                    rows += batch.rows
                    if batch.sent { sentCount += 1 }
                    complete = complete && batch.complete
                } else { complete = false }
            }
        }
        try Task.checkCancellation()
        var next = nextKey > 0 ? network + "." + String(nextKey) : nil
        if !eth {
            try totals.add(rows, sentCount: sentCount, complete: complete)
            if let key = next {
                next = [key,who,text(totals.sum),String(totals.sent),totals.covered ? "1" : "0"].joined(separator: ".")
                complete = totals.covered
            } else {
                complete = await totals.reconcile(client, address: who)
                try Task.checkCancellation()
            }
        }
        if let key = next, let nextAnchor { next = key + "." + nextAnchor }
        rows.sort { a,b in
            if a.height != b.height { return a.height > b.height }
            if a.id != b.id { return a.id < b.id }
            return a.asset < b.asset
        }
        return ChainPage(tip: tip, rows: rows, next: next, complete: complete)
    }
}
