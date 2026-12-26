import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var wallet: WalletBridge?
    private var appearance: FlutterMethodChannel?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Register at launch, independently of scene creation and wallet access.
        WatchNotifications.shared.register()
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        let messenger = engineBridge.applicationRegistrar.messenger()
        wallet = WalletBridge(messenger: messenger)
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
