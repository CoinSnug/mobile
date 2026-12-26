import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Public chain facts only. The signed delta includes fees and change.
/// These observations must never be used as a spendable balance.
struct WatchTransaction: Equatable {
    let txid: String
    let height: Int
    let hash: String
    let net: Int64
}

struct WatchSnapshot: Equatable {
    let height: Int
    let hash: String
    let transactions: [WatchTransaction]
    // Includes older records beyond the two-page window.
    let total: Int
}

/// Accept only the exact lowercase mainnet P2WPKH format produced by CoinSnug.
/// Check BIP 173 before forming a URL, and match the script itself in responses.
private func watchScript(_ address: String) -> String? {
    guard address.utf8.count == 42, address.hasPrefix("bc1q") else { return nil }
    let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8)
    let generators = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
    let symbols = address.utf8.dropFirst(3).compactMap { alphabet.firstIndex(of: $0) }
    guard symbols.count == 39 else { return nil }
    var check = 1
    for symbol in [3, 3, 0, 2, 3] + symbols {
        let top = check >> 25
        check = ((check & 0x1ffffff) << 5) ^ symbol
        for i in 0..<5 where top & (1 << i) != 0 { check ^= generators[i] }
    }
    guard check == 1 else { return nil }
    var result = "0014"
    var bits = 0
    var rest = 0
    for symbol in symbols.dropFirst().dropLast(6) {
        rest = (rest << 5) | symbol
        bits += 5
        if bits >= 8 {
            bits -= 8
            result += String(format: "%02x", rest >> bits)
            rest &= (1 << bits) - 1
        }
    }
    return result
}

private let watchMoneyLimit: Int64 = 2_100_000_000_000_000
private let watchZero = String(repeating: "0", count: 64)
private let watchGenesis = "000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f"
private enum WatchError: Error { case invalid }

private func watchHex(_ text: String) -> Bool {
    text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}

private func watchID(_ text: String) -> Bool {
    text.utf8.count == 64 && text != watchZero && watchHex(text)
}

private func watchBlock(_ text: String) -> Bool {
    watchID(text) && text.hasPrefix("00000000") && text != watchGenesis
}

private struct WatchSummary: Decodable, Equatable {
    let address: String
    let chain_stats: Stats

    struct Stats: Decodable, Equatable {
        let tx_count, funded_txo_count, spent_txo_count: UInt32
        let funded_txo_sum, spent_txo_sum: Int64

        var valid: Bool {
            funded_txo_sum >= spent_txo_sum && spent_txo_sum >= 0 &&
                funded_txo_sum - spent_txo_sum <= watchMoneyLimit &&
                funded_txo_count >= spent_txo_count &&
                Int(tx_count) <= Int(funded_txo_count) + Int(spent_txo_count) &&
                (tx_count != 0 || (funded_txo_count == 0 && funded_txo_sum == 0))
        }
    }
}

private struct WatchRecord: Decodable, Equatable {
    struct Status: Decodable, Equatable {
        let confirmed: Bool
        let block_height: Int
        let block_hash: String
        let block_time: UInt32
    }
    struct Output: Decodable, Equatable {
        let value: Int64
        let scriptpubkey: String
        let scriptpubkey_address: String?

        // Both providers' optional labels are checked independently. Only
        // the actual locking script and value determine the output.
        static func == (lhs: Output, rhs: Output) -> Bool {
            lhs.value == rhs.value && lhs.scriptpubkey == rhs.scriptpubkey
        }

        func validate(script: String, address: String) throws {
            let own = scriptpubkey == script
            guard (0...watchMoneyLimit).contains(value),
                  scriptpubkey.utf8.count <= 2_000_000, scriptpubkey.utf8.count % 2 == 0,
                  watchHex(scriptpubkey) else { throw WatchError.invalid }
            if let label = scriptpubkey_address {
                guard label.utf8.count <= 128, (label == address) == own else { throw WatchError.invalid }
            }
        }
    }
    struct Input: Decodable, Equatable {
        let txid: String
        let vout: UInt32
        let is_coinbase: Bool
        let prevout: Output?
    }
    let txid: String
    let fee: Int64
    let status: Status
    let vin: [Input]
    let vout: [Output]
}

/// A single observation consumes a pair of responses at each step, including
/// a final tip check. Failure at any step invalidates the entire observation.
/// No request containing an address precedes agreement on mainnet and the tip.
struct WatchScan {
    private enum Phase { case genesis, height, tip, summary, page, recheck, anchor, complete }
    private var phase = Phase.genesis
    private let address: String
    private let script: String
    private var height = 0
    private var hash = ""
    private var stats: WatchSummary.Stats?
    private var rows: [WatchTransaction] = []
    private var cursor = ""
    private var blocks: [Int: WatchRecord.Status] = [:]
    private var seen = Set<String>()
    private var received: [String: Int64] = [:]
    private var consumed: [String: Int64] = [:]
    private var spentAt: [String: Int] = [:]

    init?(address: String) {
        guard let script = watchScript(address) else { return nil }
        self.script = script
        self.address = address
    }

    var path: String {
        switch phase {
        case .genesis: return "block-height/0"
        case .height: return "blocks/tip/height"
        case .tip: return "block-height/\(height)"
        case .summary, .recheck: return "address/" + address
        case .page: return "address/" + address + "/txs/chain" + cursor
        case .anchor: return "blocks/tip/hash"
        case .complete: return ""
        }
    }

    var limit: Int {
        switch phase {
        case .summary, .recheck: return 8192
        case .page: return 4 * 1024 * 1024
        default: return 66
        }
    }

    private func plain(_ data: Data) throws -> String {
        guard var text = String(data: data, encoding: .ascii) else { throw WatchError.invalid }
        if text.hasSuffix("\r\n") || text.hasSuffix("\n") { text.removeLast() }
        return text
    }

    mutating func accept(_ first: Data, _ second: Data) throws -> WatchSnapshot? {
        guard first.count <= limit, second.count <= limit else { throw WatchError.invalid }
        switch phase {
        case .summary, .recheck:
            let left = try JSONDecoder().decode(WatchSummary.self, from: first)
            let right = try JSONDecoder().decode(WatchSummary.self, from: second)
            guard left == right, left.address == address, left.chain_stats.valid else { throw WatchError.invalid }
            if phase == .recheck {
                guard stats == left.chain_stats else { throw WatchError.invalid }
                phase = .anchor
            } else {
                stats = left.chain_stats
                phase = left.chain_stats.tx_count == 0 ? .anchor : .page
            }
        case .page:
            guard let stats = stats else { throw WatchError.invalid }
            let remaining = Int(stats.tx_count) - rows.count
            let left = try page(first, remaining: remaining)
            let right = try page(second, remaining: remaining)
            // Same-block ordering can differ. A shared page cursor must be
            // unambiguous before either provider is asked for another page.
            guard left.sorted(by: { $0.txid < $1.txid }) == right.sorted(by: { $0.txid < $1.txid }) else {
                throw WatchError.invalid
            }
            for item in left { try record(item) }
            if remaining > left.count && rows.count < 50 {
                guard let last = left.last, last.txid == right.last?.txid else { throw WatchError.invalid }
                cursor = "/" + last.txid
            } else {
                try verifyTotals(stats)
                phase = rows.count > 25 ? .recheck : .anchor
            }
        case .complete:
            throw WatchError.invalid
        default:
            let value = try plain(first)
            guard try value == plain(second) else { throw WatchError.invalid }
            switch phase {
            case .genesis:
                guard value == watchGenesis else { throw WatchError.invalid }
                phase = .height
            case .height:
                guard let h = Int(value), String(h) == value, (840000...9999999).contains(h) else {
                    throw WatchError.invalid
                }
                height = h
                phase = .tip
            case .tip:
                guard watchBlock(value) else { throw WatchError.invalid }
                hash = value
                phase = .summary
            case .anchor:
                guard hash == value, let stats = stats else { throw WatchError.invalid }
                phase = .complete
                let ordered = rows.sorted { $0.height == $1.height ? $0.txid < $1.txid : $0.height > $1.height }
                return WatchSnapshot(height: height, hash: hash, transactions: ordered, total: Int(stats.tx_count))
            default:
                throw WatchError.invalid
            }
        }
        return nil
    }

    private func page(_ data: Data, remaining: Int) throws -> [WatchRecord] {
        let page = try JSONDecoder().decode([WatchRecord].self, from: data)
        guard remaining > 0, page.count == min(remaining, 25) || page.count == min(remaining, 50) else {
            throw WatchError.invalid
        }
        var ceiling = rows.last?.height ?? height
        var unique = Set<String>()
        for item in page {
            let state = item.status
            guard watchID(item.txid), !seen.contains(item.txid), unique.insert(item.txid).inserted,
                  state.confirmed, state.block_height > 0, state.block_height <= ceiling,
                  state.block_time >= 1231006505, watchBlock(state.block_hash),
                  (state.block_height == height) == (state.block_hash == hash) else {
                throw WatchError.invalid
            }
            for input in item.vin { try input.prevout?.validate(script: script, address: address) }
            for output in item.vout { try output.validate(script: script, address: address) }
            ceiling = state.block_height
        }
        // Some mempool.space versions return 50. Both readers advance by
        // precisely the same 25 records regardless of a longer response.
        return Array(page.prefix(25))
    }

    private mutating func record(_ item: WatchRecord) throws {
        let state = item.status
        let h = state.block_height
        guard seen.insert(item.txid).inserted, (blocks[h] ?? state) == state,
              !blocks.contains(where: { $0.key != h && $0.value.block_hash == state.block_hash }),
              (0...watchMoneyLimit).contains(item.fee), (1...25_000).contains(item.vin.count),
              (1...112_000).contains(item.vout.count) else { throw WatchError.invalid }
        blocks[h] = state
        var inputValue: Int64 = 0, outputValue: Int64 = 0, delta: Int64 = 0
        var involved = false
        var prevouts = Set<String>()
        for input in item.vin {
            let key = input.txid + ":" + String(input.vout)
            if input.is_coinbase {
                guard item.vin.count == 1, item.fee == 0, input.prevout == nil,
                      input.txid == watchZero, input.vout == UInt32.max else { throw WatchError.invalid }
                continue
            }
            guard watchID(input.txid), input.txid != item.txid, input.vout < 112_000,
                  prevouts.insert(key).inserted, let output = input.prevout else { throw WatchError.invalid }
            if output.scriptpubkey == script {
                guard consumed[key] == nil else { throw WatchError.invalid }
                consumed[key] = output.value
                spentAt[key] = h
                delta -= output.value
                involved = true
            }
            inputValue += output.value
            guard inputValue <= watchMoneyLimit else { throw WatchError.invalid }
        }
        for (index, output) in item.vout.enumerated() {
            if output.scriptpubkey == script {
                received[item.txid + ":" + String(index)] = output.value
                delta += output.value
                involved = true
            }
            outputValue += output.value
            guard outputValue <= watchMoneyLimit else { throw WatchError.invalid }
        }
        guard involved, item.vin.first?.is_coinbase == true || inputValue - outputValue == item.fee else {
            throw WatchError.invalid
        }
        rows.append(WatchTransaction(txid: item.txid, height: h, hash: state.block_hash, net: delta))
    }

    private func verifyTotals(_ stats: WatchSummary.Stats) throws {
        let full = rows.count == Int(stats.tx_count)
        let heights = Dictionary(uniqueKeysWithValues: rows.map { ($0.txid, $0.height) })
        for (key, value) in consumed {
            if let funding = heights[String(key.prefix(64))] {
                guard let spend = spentAt[key], funding <= spend, received[key] == value else {
                    throw WatchError.invalid
                }
            } else if full {
                throw WatchError.invalid
            }
        }
        func check(_ values: [String: Int64], _ count: UInt32, _ sum: Int64) -> Bool {
            guard values.count <= Int(count) else { return false }
            var remaining = sum
            for value in values.values {
                guard value <= remaining else { return false }
                remaining -= value
            }
            return !full || (values.count == Int(count) && remaining == 0)
        }
        guard check(received, stats.funded_txo_count, stats.funded_txo_sum),
              check(consumed, stats.spent_txo_count, stats.spent_txo_sum) else { throw WatchError.invalid }
    }
}

/// One bounded, cancellable operation. Session state and callbacks stay on
/// the main queue. Decode immutable response pairs on a utility queue. A
/// canceled or expired read cannot start a further request or publish data.
final class WatchReader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private final class Transfer {
        let url: URL
        let limit: Int
        var expected: Int64?
        var data = Data()
        var done = false

        init(url: URL, limit: Int) {
            self.url = url
            self.limit = limit
        }
    }

    private var started = false
    private var session: URLSession?
    private var completion: ((WatchSnapshot?) -> Void)?
    private var scan: WatchScan?
    private var transfers: [Int: Transfer] = [:]

    static func validAddress(_ address: String) -> Bool { watchScript(address) != nil }

    func start(address: String, completion: @escaping (WatchSnapshot?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !started, let initial = WatchScan(address: address) else { completion(nil); return }
        started = true
        self.completion = completion
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 9
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(18)) { [weak self] in self?.cancel() }
        request(initial)
    }

    func cancel() { finish(nil) }

    private func finish(_ snapshot: WatchSnapshot?) {
        dispatchPrecondition(condition: .onQueue(.main))
        let done = completion
        completion = nil
        scan = nil
        transfers.removeAll()
        session?.invalidateAndCancel()
        session = nil
        done?(snapshot)
    }

    private func request(_ step: WatchScan) {
        guard let client = session, completion != nil else { return }
        scan = step
        for host in ["blockstream.info", "mempool.space"] {
            guard let url = URL(string: "https://" + host + "/api/" + step.path) else { cancel(); return }
            var request = URLRequest(url: url)
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            let task = client.dataTask(with: request)
            transfers[task.taskIdentifier] = Transfer(url: url, limit: step.limit)
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
        cancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let transfer = transfers[dataTask.taskIdentifier], transfer.expected == nil,
              let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == transfer.url,
              (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity",
              (-1...Int64(transfer.limit)).contains(response.expectedContentLength) else {
            completionHandler(.cancel)
            cancel()
            return
        }
        transfer.expected = response.expectedContentLength
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let transfer = transfers[dataTask.taskIdentifier], !transfer.done, transfer.expected != nil,
              data.count <= transfer.limit - transfer.data.count else { cancel(); return }
        transfer.data.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let transfer = transfers[task.taskIdentifier], !transfer.done, error == nil,
              let expected = transfer.expected, expected < 0 || Int64(transfer.data.count) == expected,
              let step = scan else { cancel(); return }
        transfer.done = true
        guard transfers.count == 2, transfers.values.allSatisfy({ $0.done }) else { return }
        let pair = transfers.values.map { $0.data }
        transfers.removeAll()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                var next = step
                let result = try next.accept(pair[0], pair[1])
                let updated = next
                DispatchQueue.main.async { [weak self] in
                    guard let reader = self, reader.completion != nil else { return }
                    if let snapshot = result { reader.finish(snapshot) }
                    else { reader.request(updated) }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.cancel() }
            }
        }
    }
}
