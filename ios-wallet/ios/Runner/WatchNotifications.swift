import Foundation
import CoreFoundation
#if os(iOS)
import BackgroundTasks
import UIKit
import UserNotifications
#endif

// No wallet record, secret, session handle or payment authority is accepted by
// this module. Numbers on the Flutter wire are distinct from booleans.
private func watchInteger(_ raw: Any?) -> Int? {
    guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
          ["c","s","i","l","q","C","S","I","L","Q"].contains(String(cString: n.objCType))
    else { return nil }
    return Int(n.stringValue)
}

private func watchFlag(_ raw: Any?) -> Bool? {
    guard let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
    return n.boolValue
}

private func watchIdentifier(_ id: String) -> Bool {
    id.utf8.count == 64 && id != String(repeating: "0", count: 64) &&
        id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}

struct WatchOptions: Codable, Equatable {
    var enabled = false
    var sent = true
    var received = true
    var amounts = false
    var confirmations = 1

    var valid: Bool { (sent || received) && [1, 3, 6].contains(confirmations) }

    static func parse(_ raw: Any?) -> Self? {
        guard let map = raw as? [String: Any], map.count == 5,
              let enabled = watchFlag(map["enabled"]), let sent = watchFlag(map["sent"]),
              let received = watchFlag(map["received"]), let amounts = watchFlag(map["amounts"]),
              let depth = watchInteger(map["confirmations"]) else { return nil }
        let result = Self(enabled: enabled, sent: sent, received: received,
                          amounts: amounts, confirmations: depth)
        return result.valid ? result : nil
    }
}

extension WatchSnapshot {
    // The normal online refresh already reconciles both providers in Dart.
    // Accept only its confirmed entries, never pending or cached receipts.
    static func foreground(_ raw: Any?) -> WatchSnapshot? {
        guard let parts = raw as? [Any], parts.count == 4,
              let height = watchInteger(parts[0]), (840000...9999999).contains(height),
              let hash = parts[1] as? String, hash.hasPrefix("00000000"), watchIdentifier(hash),
              let total = watchInteger(parts[2]), (0...Int(UInt32.max)).contains(total),
              let items = parts[3] as? [Any], items.count == min(2048, total) else { return nil }
        var rows = [WatchTransaction]()
        var seen = Set<String>()
        var blocks = [height: hash]
        for value in items {
            guard let row = value as? [Any], row.count == 4, let id = row[0] as? String,
                  watchIdentifier(id), seen.insert(id).inserted,
                  let h = watchInteger(row[1]), (1...height).contains(h),
                  let block = row[2] as? String, block.hasPrefix("00000000"), watchIdentifier(block),
                  (blocks[h] ?? block) == block, (block == hash) == (h == height),
                  let net = watchInteger(row[3]),
                  (-2_100_000_000_000_000...2_100_000_000_000_000).contains(net) else { return nil }
            blocks[h] = block
            rows.append(WatchTransaction(txid: id, height: h, hash: block, net: Int64(net)))
        }
        return WatchSnapshot(height: height, hash: hash,
                             transactions: rows.sorted { $0.height > $1.height }, total: total)
    }
}

struct WatchNotice: Equatable {
    let title: String
    let body: String

    static func make(_ matches: [WatchTransaction], amounts: Bool) -> [WatchNotice] {
        guard matches.count <= 3 else {
            return [Self(title: "Bitcoin activity confirmed",
                         body: "\(matches.count) transactions confirmed. Unlock CoinSnug to view them.")]
        }
        return matches.map { row in
            let positive = row.net > 0
            var message = positive ? "Your incoming transaction has been confirmed."
                                   : "Your Bitcoin payment has been confirmed."
            if amounts {
                // Integer satoshis only. A debit is the net wallet change.
                let n = row.net.magnitude
                var fraction = String(format: "%08d", Int(n % 100_000_000))
                while fraction.last == "0" { fraction.removeLast() }
                let value = String(n / 100_000_000) + (fraction.isEmpty ? "" : "." + fraction)
                message = positive ? value + " BTC received." : value + " BTC sent, including fees."
            }
            return Self(title: positive ? "Bitcoin received" : "Payment confirmed", body: message)
        }
    }
}

/// Advance a separate watermark per direction only after an agreed snapshot.
/// A new watch begins at the current tip, even for a depth of three or six.
/// No balances, amounts, inputs, recipients or transaction bodies are persisted.
struct WatchProgress: Codable, Equatable {
    private(set) var sentThrough = 0
    private(set) var receivedThrough = 0
    private(set) var recent = [String]()
    private var sentStart = 0
    private var receivedStart = 0

    var valid: Bool {
        [sentThrough, receivedThrough, sentStart, receivedStart].allSatisfy { $0 == 0 || (840000...9999999).contains($0) } &&
            sentStart <= sentThrough && receivedStart <= receivedThrough &&
            recent.count <= 128 && recent.allSatisfy(watchIdentifier)
    }

    func ready(_ options: WatchOptions) -> Bool {
        (!options.sent || sentThrough > 0) && (!options.received || receivedThrough > 0)
    }

    mutating func configure(from old: WatchOptions, to new: WatchOptions, at tip: Int?) {
        if !old.enabled || !old.sent || !new.sent {
            sentStart = new.sent ? (tip ?? 0) : 0
            sentThrough = sentStart
        }
        if !old.enabled || !old.received || !new.received {
            receivedStart = new.received ? (tip ?? 0) : 0
            receivedThrough = receivedStart
        }
    }

    // nil means an incomplete window. Never silently move the checkpoint
    // over a gap. A later full foreground observation can cover it.
    mutating func observe(_ snapshot: WatchSnapshot, options: WatchOptions) -> [WatchNotice]? {
        guard options.enabled, options.valid, valid,
              (840000...9999999).contains(snapshot.height) else { return nil }
        let threshold = snapshot.height - options.confirmations + 1
        let received = receivedThrough == 0 ? snapshot.height : receivedThrough
        let sent = sentThrough == 0 ? snapshot.height : sentThrough
        let start = min(options.received ? received : snapshot.height, options.sent ? sent : snapshot.height)
        if threshold > start && snapshot.total > snapshot.transactions.count &&
            (snapshot.transactions.last?.height ?? Int.max) > start { return nil }

        // Revisit a short overlap for replacement blocks. Never look behind
        // opt-in, and prefer a missed replacement to duplicating an evicted
        // ID when the bounded deduplication window is full.
        if options.sent && sentStart == 0 { sentStart = sent }
        if options.received && receivedStart == 0 { receivedStart = received }
        let overlap = recent.count < 128 ? 6 : 0
        let sentFloor = max(sentStart, sent - overlap)
        let receivedFloor = max(receivedStart, received - overlap)
        let seen = Set(recent)
        let matches = snapshot.transactions.reversed().filter { tx in
            guard tx.height <= threshold, !seen.contains(tx.txid) else { return false }
            if tx.net > 0 { return options.received && tx.height > receivedFloor }
            if tx.net < 0 { return options.sent && tx.height > sentFloor }
            return false
        }
        if options.sent { sentThrough = max(sent, threshold) }
        if options.received { receivedThrough = max(received, threshold) }
        recent = Array((recent + matches.map { $0.txid }).suffix(128))
        return WatchNotice.make(matches, amounts: options.amounts)
    }
}

struct WatchSubscription: Codable, Equatable {
    let owner: UUID
    let address: String
    var options: WatchOptions
    var progress = WatchProgress()
    var authorizedBuild: String?
    var localReview = false

    var valid: Bool {
        options.enabled && options.valid && progress.valid && WatchReader.validAddress(address)
    }
}

#if os(iOS)
/// Independent app-private storage. iOS data protection allows *only this
/// separate file* to be read after the first device unlock. The protected
/// wallet directory and both of its Keychain policies stay untouched.
struct WatchFile {
    enum Failure: Error { case invalid }
    let root: URL

    static func installed() throws -> Self {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return Self(root: base.appendingPathComponent("ConfirmationAlerts-v1", isDirectory: true))
    }

    private var file: URL { root.appendingPathComponent("watch.json") }

    private func missing(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOENT) { return true }
        return ns.domain == NSCocoaErrorDomain &&
            [CocoaError.Code.fileNoSuchFile.rawValue, CocoaError.Code.fileReadNoSuchFile.rawValue].contains(ns.code)
    }

    func load() throws -> WatchSubscription? {
        do {
            let bytes = try Data(contentsOf: file)
            guard bytes.count <= 16384 else { throw Failure.invalid }
            let value = try JSONDecoder().decode(WatchSubscription.self, from: bytes)
            guard value.valid else { throw Failure.invalid }
            return value
        } catch where missing(error) {
            return nil
        }
    }

    func write(_ value: WatchSubscription) throws {
        guard value.valid else { throw Failure.invalid }
        var directory = root
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        let bytes = try JSONEncoder().encode(value)
        guard bytes.count <= 16384 else { throw Failure.invalid }
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        guard try load() == value else { throw Failure.invalid }
    }

    func clear() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch where missing(error) { return }
    }
}
#endif

#if os(iOS)
/// Main-queue coordinator. A BGAppRefreshTask has no reference to the Flutter
/// engine or the host's session. Delivery only presents text, with no actions,
/// deep link, metadata, raw transaction identifier or authentication shortcut.
final class WatchNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WatchNotifications()
    private static let identifier = "com.coinsnug.wallet.bitcoin.confirmations"
    private static let prefix = "coinsnug-confirmed-"
    private let center = UNUserNotificationCenter.current()
    private var scheduled = false
    private var registered = false
    private var blocked = false
    private var privacyEpoch: UInt64 = 0
    private var job: BGAppRefreshTask?
    private var lookup: StoreLookup?
    private var reader: WatchReader?

    private var build: String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              !version.isEmpty, !number.isEmpty else { return nil }
        return version + "+" + number
    }

    private func current(_ state: WatchSubscription) -> Bool {
        !blocked && state.authorizedBuild != nil && state.authorizedBuild == build
    }

    func register() {
        dispatchPrecondition(condition: .onQueue(.main))
        center.delegate = self
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier,
                                                       using: DispatchQueue.main) { [weak self] task in
            guard let self = self, let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.run(refresh)
        }
        let events = NotificationCenter.default
        events.addObserver(self, selector: #selector(activated(_:)), name: UIApplication.willEnterForegroundNotification, object: nil)
        events.addObserver(self, selector: #selector(activated(_:)), name: UIScene.willEnterForegroundNotification, object: nil)
        events.addObserver(self, selector: #selector(retrySchedule(_:)), name: UIApplication.backgroundRefreshStatusDidChangeNotification, object: nil)
        events.addObserver(self, selector: #selector(retrySchedule(_:)), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    @objc private func activated(_ note: Notification) {
        finish(false)
    }

    @objc private func retrySchedule(_ note: Notification) {
        if UIApplication.shared.backgroundRefreshStatus != .available {
            scheduled = false
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
            return
        }
        guard !scheduled, job == nil, let state = try? WatchFile.installed().load(), current(state) else { return }
        schedule()
    }

    private func schedule() {
        guard registered, !scheduled, UIApplication.shared.backgroundRefreshStatus == .available else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
            scheduled = true
        } catch {
            // The foreground refresh remains available. Retry on backgrounding.
            scheduled = false
        }
    }

    private func stop() {
        blocked = true
        finish(false)
        scheduled = false
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
    }

    // CoinSnug uses local notifications exclusively for this one wallet.
    private func removeAlerts() {
        privacyEpoch &+= 1
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    func erase() throws {
        stop()
        removeAlerts()
        try WatchFile.installed().clear()
    }

    // A new authenticated visit starts paused, including Unlock offline.
    // Only a successful version check may resume opted-in monitoring.
    func pause() {
        stop()
        do {
            let store = try WatchFile.installed()
            if var state = try store.load(), state.authorizedBuild != nil {
                state.authorizedBuild = nil
                state.localReview = false
                try store.write(state)
            }
        } catch {
            // An unusable optional record must not prevent local recovery.
            try? erase()
        }
    }

    func online(owner: UUID, address: String, review: Bool) {
        do {
            let store = try WatchFile.installed()
            guard var state = try store.load() else { return }
            guard state.owner == owner, state.address == address else { try erase(); return }
            guard let stamp = build else { return }
            state.authorizedBuild = stamp
            state.localReview = review
            try store.write(state)
            blocked = false
            schedule()
        } catch { stop() }
    }

    private func permission(_ callback: @escaping (String) -> Void) {
        center.getNotificationSettings { settings in
            let value: String
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: value = "allowed"
            case .notDetermined: value = "unknown"
            default: value = "denied"
            }
            DispatchQueue.main.async { callback(value) }
        }
    }

    private func values(owner: UUID, permission: String) throws -> [String: Any] {
        let saved = try WatchFile.installed().load()
        guard saved == nil || saved?.owner == owner else { throw WatchFile.Failure.invalid }
        let options = saved?.options ?? WatchOptions()
        return ["enabled": options.enabled, "sent": options.sent, "received": options.received,
                "amounts": options.amounts, "confirmations": options.confirmations,
                "permission": permission, "paused": saved.map { !current($0) } ?? false,
                "ready": saved?.progress.ready(options) ?? false,
                "refresh": registered && UIApplication.shared.backgroundRefreshStatus == .available]
    }

    // Invoked only from the active, authenticated settings screen. The caller
    // provides the address already bound by the native store, never a form field.
    func settings(owner: UUID, address: String, change: WatchOptions?, tip: Int?, review: Bool,
                  valid: @escaping () -> Bool, reply: @escaping ([String: Any]?) -> Void) {
        guard valid() else { reply(nil); return }
        if change?.enabled == false {
            do { try erase() } catch { reply(nil); return }
        }
        func save(_ authorization: String) {
            guard valid() else { reply(nil); return }
            do {
                if let next = change, next.enabled, authorization == "allowed" {
                    guard next.valid, let stamp = self.build else { throw WatchFile.Failure.invalid }
                    let store = try WatchFile.installed()
                    let old = try store.load()
                    var state = old ?? WatchSubscription(owner: owner, address: address, options: next)
                    guard state.owner == owner, state.address == address else { throw WatchFile.Failure.invalid }
                    state.progress.configure(from: old?.options ?? WatchOptions(), to: next, at: tip)
                    state.authorizedBuild = stamp
                    state.localReview = review
                    state.options = next
                    try store.write(state)
                    self.blocked = false
                    if let prior = old?.options, prior != next { self.removeAlerts() }
                    self.schedule()
                }
                reply(try self.values(owner: owner, permission: authorization))
            } catch { reply(nil) }
        }
        self.permission { status in
            guard valid() else { reply(nil); return }
            guard status == "unknown", change?.enabled == true else { save(status); return }
            // Remember the presenting scene. The app-wide active flag can
            // change before this window is interactive again.
            guard let scene = UIApplication.shared.connectedScenes.first(where: {
                $0 is UIWindowScene && $0.activationState == .foregroundActive
            }) else { reply(nil); return }
            self.center.requestAuthorization(options: [.alert, .sound]) { _, error in
                DispatchQueue.main.async {
                    self.afterPrompt(in: scene, until: .now() + .seconds(5)) { active in
                        guard active, error == nil, valid() else { reply(nil); return }
                        self.permission { result in
                            guard scene.activationState == .foregroundActive else { reply(nil); return }
                            save(result)
                        }
                    }
                }
            }
        }
    }

    private func afterPrompt(in scene: UIScene, until deadline: DispatchTime, done: @escaping (Bool) -> Void) {
        let app = UIApplication.shared.applicationState
        let state = scene.activationState
        guard app != .background, state == .foregroundInactive || state == .foregroundActive,
              DispatchTime.now() < deadline else { done(false); return }
        if app == .active && state == .foregroundActive { done(true); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) {
            self.afterPrompt(in: scene, until: deadline, done: done)
        }
    }

    // Foreground catch-up uses the exact same checkpoint as background reads.
    func enrolled(owner: UUID, address: String) -> Bool {
        guard let state = try? WatchFile.installed().load() else { return false }
        return current(state) && state.owner == owner && state.address == address
    }

    func observe(_ snapshot: WatchSnapshot, owner: UUID, address: String) {
        guard let state = try? WatchFile.installed().load(), current(state),
              state.owner == owner, state.address == address else { return }
        permission { status in
            guard UIApplication.shared.applicationState == .active, self.current(state),
                  status == "allowed" else { return }
            self.publish(snapshot, expected: state) { _ in }
        }
    }

    private func run(_ task: BGAppRefreshTask) {
        guard job == nil else { task.setTaskCompleted(success: false); return }
        scheduled = false
        job = task
        task.expirationHandler = { [weak self, weak task] in
            DispatchQueue.main.async {
                guard let self = self, let task = task, self.job === task else { return }
                self.finish(false)
            }
        }
        guard UIApplication.shared.applicationState == .background,
              let state = try? WatchFile.installed().load(), current(state),
              StorePolicy().updateURL == nil else { finish(false); return }
        schedule()
        permission { [weak task] status in
            guard let task = task, self.job === task else { return }
            guard status == "allowed" else { self.stop(); return }
            // A public listing check cannot issue any wallet or payment grant.
            let check = StoreLookup()
            self.lookup = check
            check.start { [weak task] data in
                guard let task = task, self.job === task else { return }
                self.lookup = nil
                let decision = StorePolicy().evaluate(data)
                guard (decision == .ok || (decision == .unlisted && state.localReview)),
                      UIApplication.shared.applicationState == .background, self.current(state) else {
                    self.finish(false)
                    return
                }
                let request = WatchReader()
                self.reader = request
                request.start(address: state.address) { [weak task] snapshot in
                    guard let task = task, self.job === task else { return }
                    self.reader = nil
                    guard let snapshot = snapshot, UIApplication.shared.applicationState == .background else {
                        self.finish(false)
                        return
                    }
                    self.publish(snapshot, expected: state) { [weak task] ok in
                        if let task = task, self.job === task { self.finish(ok) }
                    }
                }
            }
        }
    }

    private func finish(_ success: Bool) {
        guard let active = job else { return }
        job = nil
        active.expirationHandler = nil
        let check = lookup
        lookup = nil
        let request = reader
        reader = nil
        check?.cancel()
        request?.cancel()
        active.setTaskCompleted(success: success)
    }

    private func publish(_ snapshot: WatchSnapshot, expected: WatchSubscription, done: @escaping (Bool) -> Void) {
        var state = expected
        do {
            let store = try WatchFile.installed()
            guard current(state), try store.load() == expected,
                  let notices = state.progress.observe(snapshot, options: state.options) else { done(false); return }
            // Reserve before delivery so overlapping callbacks cannot double alert.
            if state != expected { try store.write(state) }
            guard !notices.isEmpty else { done(true); return }
            let epoch = privacyEpoch
            let submitted = state
            let group = DispatchGroup()
            var failures = 0
            for notice in notices {
                let content = UNMutableNotificationContent()
                content.title = notice.title
                content.body = notice.body
                content.sound = .default
                let id = Self.prefix + UUID().uuidString
                let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
                group.enter()
                center.add(request) { error in
                    DispatchQueue.main.async {
                        if error != nil { failures += 1 }
                        if epoch != self.privacyEpoch {
                            self.center.removePendingNotificationRequests(withIdentifiers: [id])
                            self.center.removeDeliveredNotifications(withIdentifiers: [id])
                        }
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) {
                if failures == notices.count && epoch == self.privacyEpoch,
                   let latest = try? store.load(), latest == submitted {
                    // Retry only if all requests were rejected and nothing changed.
                    try? store.write(expected)
                }
                done(failures == 0)
            }
        } catch { done(false) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let ours = notification.request.identifier.hasPrefix(Self.prefix)
        completionHandler(ours ? [.banner, .list, .sound] : [])
    }

    // No notification actions. An ordinary tap follows the normal launch and
    // resume path, including the privacy cover and mandatory wallet unlock.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
#endif
