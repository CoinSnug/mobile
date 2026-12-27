import BackgroundTasks
import Flutter
import UIKit
import UserNotifications
#if (DEBUG || CS_SANDBOX_PROFILE) && os(iOS)
import SafariServices
#endif

/// Upgrade path only. A fresh install never contacts either service. The old
/// public data lived in a dedicated directory, separate from the wallet.
enum RetiredAlerts {
    static func clean(in support: URL, cancel: () -> Void) {
        let legacy = support.appendingPathComponent("ConfirmationAlerts-v1", isDirectory: true)
        guard FileManager.default.fileExists(atPath: legacy.path) else { return }
        cancel()
        // If protection prevents deletion, the next launch retries.
        try? FileManager.default.removeItem(at: legacy)
    }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var wallet: WalletBridge?
    private var appearance: FlutterMethodChannel?
    #if (DEBUG || CS_SANDBOX_PROFILE) && os(iOS)
    private var sandbox: SandboxCheckout?
    #endif

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        DispatchQueue.global(qos: .utility).async {
            guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                else { return }
            RetiredAlerts.clean(in: support) {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: "com.coinsnug.wallet.bitcoin.confirmations")
                let center = UNUserNotificationCenter.current()
                center.removeAllPendingNotificationRequests()
                center.removeAllDeliveredNotifications()
            }
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        let messenger = engineBridge.applicationRegistrar.messenger()
        wallet = WalletBridge(messenger: messenger)
        #if (DEBUG || CS_SANDBOX_PROFILE) && os(iOS)
        sandbox = SandboxCheckout(messenger: messenger) { [weak self] in
            self?.wallet?.canOpenSandbox == true
        }
        #endif
        // Only one appearance flag is public at launch. All wallet preferences,
        // amounts and storage remain behind the existing session checks.
        let motion = FlutterMethodChannel(name: "com.coinsnug.bitcoin/motion", binaryMessenger: messenger)
        motion.setMethodCallHandler { call, reply in
            guard call.method == "reduceMotion", call.arguments == nil else {
                reply(FlutterMethodNotImplemented)
                return
            }
            let options = UserDefaults.standard.integer(forKey: "displayOptions")
            reply((options & 4) != 0)
        }
        appearance = motion
    }
}

#if (DEBUG || CS_SANDBOX_PROFILE) && os(iOS)
enum SandboxCheckoutURL {
    private static let origin = "https://buy-sandbox.moonpay.com/"

    // The signing service issues both HMACs. Validate their wire format only.
    private static func validMAC(_ value: String?) -> Bool {
        guard let value, let decoded = value.removingPercentEncoding,
              let data = Data(base64Encoded: decoded), data.count == 32 else { return false }
        return data.base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics) == value
    }

    private static func validDestination(_ address: String, for asset: String) -> Bool {
        switch asset {
        case "btc":
            // Testnet P2WPKH only. The wallet's owner check accepts
            // mainnet only, so apply the same BIP 173 check with the "tb" HRP.
            guard address.utf8.count == 42, address.hasPrefix("tb1q") else { return false }
            let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l".utf8)
            let generators = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3]
            let symbols = address.utf8.dropFirst(3).compactMap { alphabet.firstIndex(of: $0) }
            guard symbols.count == 39 else { return false }
            var check = 1
            for symbol in [3, 3, 0, 20, 2] + symbols {
                let top = check >> 25
                check = ((check & 0x1ffffff) << 5) ^ symbol
                for i in 0..<5 where top & (1 << i) != 0 { check ^= generators[i] }
            }
            return check == 1
        case "eth":
            // Dart validates mixed-case EIP-55 and binds the exact order.
            // Preserve the original case of the signed destination.
            return address.range(of: #"^0x[0-9a-fA-F]{40}$"#, options: .regularExpression) != nil &&
                address.dropFirst(2).dropLast(4).contains(where: { $0 != "0" })
        case "sol", "xrp":
            // Reuse the pure address checks for a canonical nonzero 32-byte
            // Solana key or a checksummed, non-reserved XRP classic address.
            // These fixed metadata fields are never stored or transmitted.
            let row = ["network": asset, "address": address,
                       "currency": asset == "xrp" ? "USD" : "", "symbol": "USD"]
            return (try? TokenFields.checked([row])) != nil
        default:
            return false
        }
    }

    static func parse(_ argument: Any?) -> URL? {
        // Validate the original bytes, preserving the exact signed query for checkout.
        guard let raw = argument as? String, raw.utf8.count <= 1024,
              raw.utf8.allSatisfy({ (33...126).contains($0) }),
              raw.hasPrefix(origin + "?") else { return nil }
        let keys = ["apiKey", "currencyCode", "baseCurrencyCode", "baseCurrencyAmount", "walletAddress",
                    "lockAmount", "showWalletAddressForm", "allowedIpAddress", "signature"]
        let entries = raw.dropFirst(origin.count + 1).split(separator: "&", omittingEmptySubsequences: false)
        guard entries.count == keys.count else { return nil }
        var values = [String: String]()
        for (key, entry) in zip(keys, entries) {
            let pair = entry.split(separator: "=", omittingEmptySubsequences: false)
            guard pair.count == 2, pair[0] == key, !pair[1].isEmpty else { return nil }
            values[key] = String(pair[1])
        }
        guard let key = values["apiKey"],
              key.range(of: #"^pk_test_[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil,
              let asset = values["currencyCode"],
              let fiat = values["baseCurrencyCode"], ["usd", "aud", "eur"].contains(fiat),
              let text = values["baseCurrencyAmount"], let amount = Int(text),
              (30...10_000).contains(amount), String(amount) == text,
              let address = values["walletAddress"], validDestination(address, for: asset),
              values["lockAmount"] == "true", values["showWalletAddressForm"] == "true",
              validMAC(values["allowedIpAddress"]), validMAC(values["signature"]),
              let url = URL(string: raw), url.absoluteString == raw else { return nil }
        return url
    }

    // Only an independently validated Worker URL can enter this constructor.
    // MoonPay's documented entry point uses pk_test_ to select its sandbox.
    // The signature covers the original query, including "?", byte for byte.
    // Never rebuild query items or open an arbitrary URL from the network.
    struct Visit {
        let entry: URL

        init?(_ raw: Any?) {
            guard let original = SandboxCheckoutURL.parse(raw) else { return nil }
            let query = String(original.absoluteString.dropFirst(origin.count))
            let value = "https://buy.moonpay.com/" + query
            guard query.hasPrefix("?apiKey=pk_test_"), let url = URL(string: value),
                  url.absoluteString == value else { return nil }
            self.entry = url
        }
    }
}

// This host owns no wallet data. Safari handles the entire hosted checkout,
// including provider redirects and the return to MoonPay. It exposes neither
// sign-in credentials nor a payment result to CoinSnug.
@MainActor
final class SandboxBrowser: NSObject, SFSafariViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    enum Outcome: String { case closed, load, interrupted, presentation }

    let controller: SFSafariViewController
    private var completion: ((Outcome) -> Void)?
    private var presenting = false
    private var deferred: Outcome?
    private var initialLoadReported = false

    init(visit: SandboxCheckoutURL.Visit, completion: @escaping (Outcome) -> Void) {
        let options = SFSafariViewController.Configuration()
        options.entersReaderIfAvailable = false
        options.barCollapsingEnabled = false
        controller = SFSafariViewController(url: visit.entry, configuration: options)
        self.completion = completion
        super.init()
        // Present Safari directly. Keep the wallet underneath able to draw
        // its lock frame if a system sign-in prompt deactivates the scene.
        controller.modalPresentationStyle = .overFullScreen
        controller.isModalInPresentation = true
        controller.dismissButtonStyle = .close
        controller.preferredControlTintColor = UIColor(red: 37/255, green: 69/255, blue: 235/255, alpha: 1)
        controller.delegate = self
    }

    func present(from host: UIViewController) {
        presenting = true
        host.present(controller, animated: true) { [weak self] in
            guard let self, self.presenting else { return }
            self.presenting = false
            if let outcome = self.deferred { self.finish(outcome) }
        }
        controller.presentationController?.delegate = self
        // Only catch a rejected UIKit presentation. Never time out a user
        // choosing an account or waiting for a verification prompt.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.presenting, self.controller.presentingViewController == nil else { return }
            self.presenting = false
            self.finish(self.deferred ?? .presentation)
        }
    }

    func safariViewController(_ controller: SFSafariViewController, didCompleteInitialLoad succeeded: Bool) {
        guard controller === self.controller, !initialLoadReported else { return }
        initialLoadReported = true
        if !succeeded { finish(.load) }
    }

    func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
        guard controller === self.controller else { return }
        finish(.closed)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard presentationController.presentedViewController === controller else { return }
        finish(.closed)
    }

    func interrupt() { finish(.interrupted) }

    private func finish(_ outcome: Outcome) {
        guard let reply = completion else { return }
        // UIKit cannot dismiss a presentation mid-transition. Remember the
        // first interruption until the animation completes.
        if presenting && outcome != .closed {
            if deferred == nil { deferred = outcome }
            return
        }
        completion = nil
        controller.delegate = nil
        controller.presentationController?.delegate = nil
        // Safari dismisses itself on Close. Otherwise dismiss the whole
        // checkout, even if Safari has presented an additional sheet.
        guard outcome != .closed, let presenter = controller.presentingViewController,
              presenter.presentedViewController === controller, !controller.isBeingDismissed else {
            reply(deferred ?? outcome)
            return
        }
        presenter.dismiss(animated: false) { reply(outcome) }
    }
}

@MainActor
private final class SandboxCheckout: NSObject {
    private let channel: FlutterMethodChannel
    private var browser: SandboxBrowser?

    init(messenger: FlutterBinaryMessenger, canOpen: @escaping () -> Bool) {
        channel = FlutterMethodChannel(name: "com.coinsnug.bitcoin/moonpay-sandbox", binaryMessenger: messenger)
        super.init()
        channel.setMethodCallHandler { [weak self] call, reply in
            guard call.method == "openSandbox" else { reply(FlutterMethodNotImplemented); return }
            guard let self else { reply("presentation"); return }
            guard self.browser == nil else { reply("busy"); return }
            guard canOpen() else { reply("locked"); return }
            guard let visit = SandboxCheckoutURL.Visit(call.arguments) else { reply("link"); return }
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .filter { $0.activationState == .foregroundActive }.flatMap { $0.windows }
            guard let host = windows.filter({ $0.isKeyWindow && !$0.isHidden })
                .compactMap({ $0.rootViewController as? FlutterViewController }).first,
                  host.viewIfLoaded?.window != nil else { reply("presentation"); return }
            guard host.presentedViewController == nil, !host.isBeingDismissed, !host.isBeingPresented,
                  host.transitionCoordinator == nil else { reply("busy"); return }
            let page = SandboxBrowser(visit: visit) { [weak self] outcome in
                self?.browser = nil
                reply(outcome.rawValue)
            }
            guard canOpen() else { reply("locked"); return }
            self.browser = page
            page.present(from: host)
        }
        for name in [UIScene.didEnterBackgroundNotification, UIScene.didDisconnectNotification,
                     UIApplication.didEnterBackgroundNotification, UIApplication.protectedDataWillBecomeUnavailableNotification,
                     UIScreen.capturedDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)), name: name, object: nil)
        }
    }

    @objc private func interrupted(_ note: Notification) {
        guard let page = browser else { return }
        if let other = note.object as? UIWindowScene, let shown = page.controller.viewIfLoaded?.window?.windowScene,
           shown !== other { return }
        if note.name == UIScreen.capturedDidChangeNotification && !UIScreen.main.isCaptured { return }
        page.interrupt()
    }
}
#endif
