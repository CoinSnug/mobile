"""CoinSnug 12.8.60 Android source checks. Optional --sdk checks the active Flutter installation."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PIN = dict(frameworkVersion="3.50.4", frameworkRevision="fd84ba6db81a704a5cc59ea539c3ecc244c930b3",
           engineRevision="9cd60c2018612c4602571f959abc20236181c996", dartSdkVersion="3.14.4")
WRAPPER = "497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7"
DIST = "553c78f50dafcd54d65b9a444649057857469edf836431389695608536d6b746"

def need(value, message):
    if not value:
        raise ValueError(message)

def sdk(binary):
    need(binary, "Flutter 3.50.4 is required.")
    output = subprocess.check_output([str(binary), "--no-version-check", "--version", "--machine"],
                                     cwd=ROOT, encoding="utf-8", errors="replace")
    for offset in re.finditer(r"{", output):
        try:
            data, _ = json.JSONDecoder().raw_decode(output[offset.start():])
        except ValueError:
            continue
        if isinstance(data, dict) and "frameworkRevision" in data:
            need(all(data.get(k) == v for k, v in PIN.items()), "Wrong Flutter framework, engine or Dart version.")
            return
    raise ValueError("Cannot verify the Flutter installation.")

def check():
    def contents(relative):
        return (ROOT / relative).read_text("utf-8")
    pub = contents("pubspec.yaml")
    for value in ("version: 1.0.132+135", "  sdk: '>=3.14.4 <4.0.0'", "  flutter: '>=3.50.4'"):
        need(value in pub.splitlines(), "Incorrect SDK constraint or app build")
    need(hashlib.sha256(contents("pubspec.lock").encode()).hexdigest() ==
         "39c39273142ab6123f3a59f9adb88906c811c41bd2c18501d41285094ab82ef7", "Unexpected Dart dependency lock")
    main = contents("lib/main.dart")
    need("const String appVersion = '1.0.132';" in main, "App label mismatch")
    for name in ("lib/live.dart", "lib/bitcoin_reader.dart", "lib/fiat.dart"):
        need(".followRedirects = false;" in contents(name), "Check redirect policy in " + name)
    for source in (ROOT / "lib").rglob("*.dart"):
        need(not re.search(r'badCertificateCallback|HttpOverrides|setTrustedCertificates|SecurityContext\(',
                           source.read_text("utf-8")), "Review trust override in " + source.name)
    base = "android/app/src/main/"
    app = ET.fromstring(contents(base+"AndroidManifest.xml")).find("application")
    android = "{http://schemas.android.com/apk/res/android}"
    for k, v in dict(usesCleartextTraffic="false", allowBackup="false",
                     networkSecurityConfig="@xml/network_security_config").items():
        need(app is not None and app.get(android+k) == v, "Incorrect manifest " + k)
    need(app.get(android+"icon") == "@mipmap/ic_launcher", "Missing launcher icon")
    for api in (26, 33):
        icon = ET.fromstring(contents(base+f"res/mipmap-anydpi-v{api}/ic_launcher.xml"))
        need(icon.find("foreground").get(android+"drawable") == "@drawable/coinsnug_inlay",
             "Missing adaptive launcher foreground")
        if api == 33:
            need(icon.find("monochrome").get(android+"drawable") == "@drawable/coinsnug_mark",
                 "Missing Android themed icon")
    for density, size in (("mdpi",48),("hdpi",72),("xhdpi",96),("xxhdpi",144),("xxxhdpi",192)):
        data = (ROOT/base/f"res/mipmap-{density}/ic_launcher.png").read_bytes()
        need(data[:8] == bytes.fromhex("89504e470d0a1a0a") and data[16:24] == size.to_bytes(4, "big")*2,
             "Incorrect launcher icon for "+density)
    def png(name, width, height):
        data = (ROOT/name).read_bytes()
        need(len(data) >= 33 and data[:16] == bytes.fromhex("89504e470d0a1a0a0000000d49484452")
             and data[16:24] == width.to_bytes(4, "big") + height.to_bytes(4, "big")
             and data[-8:] == bytes.fromhex("49454e44ae426082"), "Incorrect artwork " + name)
    png(base+"res/drawable-xxxhdpi/coinsnug_inlay.png", 432, 432)
    png(base+"res/drawable-xxhdpi/coinsnug_wordmark.png", 574, 126)
    png("assets/app.png", 1024, 1024)
    png("assets/inlay.png", 900, 900)
    for name in ("logo-primary", "reverse"):
        png(f"assets/{name}.png", 1800, 395)
    png("assets/entry/choice-locked-front.png", 896, 688)
    png("assets/entry/choice-mark.png", 840, 840)
    png("assets/confluence-sky.png", 1024, 238)
    png("assets/entry/infinity-vapor.png", 2358, 1152)
    need(all("    - "+path in pub.splitlines() for path in
             ("assets/entry/", "assets/confluence-sky.png", "assets/tokens/")),
         "Check dashboard, setup and token assets in pubspec.yaml")
    emblems = sorted((ROOT/"assets/tokens").glob("*.png"))
    entries = re.findall(r', "((?:cg|xrpl)\d+)"(?:, currency: "[^"]+")?\),$',
                         contents("lib/token_entries.dart"), re.M)
    need(len(entries) == 1134 and len(emblems) == 775 and set(entries) == {p.stem for p in emblems},
         "Token catalogue and bundled emblems differ")
    for p in emblems:
        png(p.relative_to(ROOT).as_posix(), 112, 112)
    manifest = ET.fromstring(contents(base+"AndroidManifest.xml"))
    permissions = {node.get(android+"name") for node in manifest.findall("uses-permission")}
    for name in ("INTERNET", "POST_NOTIFICATIONS", "ACCESS_NETWORK_STATE", "RECEIVE_BOOT_COMPLETED"):
        need("android.permission." + name in permissions, "Missing permission " + name)
    jobs = [x for x in app.findall("service") if x.get(android+"name") == "com.coinsnug.wallet.WatchJobService"]
    need(len(jobs) == 1 and jobs[0].get(android+"exported") == "false" and
         jobs[0].get(android+"permission") == "android.permission.BIND_JOB_SERVICE", "Invalid alert job")
    need("api.coinbase.com" in contents("lib/fiat.dart") and "FiatCurrency" in main,
         "Missing price integration")
    config = ET.fromstring(contents(base+"res/xml/network_security_config.xml"))
    need([x.tag for x in config] == ["base-config"] and config[0].get("cleartextTrafficPermitted") == "false"
         and [x.attrib for x in config.iter("certificates")] == [{"src":"system"}], "Incorrect TLS policy")
    gradle = contents("android/app/build.gradle.kts")
    for value in ('applicationId = "com.coinsnug.wallet.bitcoin"', 'minSdk = 30', 'isDebuggable = false',
                  'com.google.android.play:app-update:2.1.0', 'coinSnugFlag("COINSNUG_LOCAL_REVIEW")',
                  'coinSnugFlag("COINSNUG_DIRECT_APK")', 'require(!(localReview && directApk))',
                  '"COINSNUG_DIRECT_APK", directApk.toString()', 'CS_DIRECT_CERT_SHA256',
                  'manifestPlaceholders["coinSnugChannel"]', 'if (localReview || directApk)',
                  'manifest.srcFile("src/localReview/AndroidManifest.xml")',
                  '"COINSNUG_LOCAL_REVIEW", localReview.toString()', 'assembleRelease'):
        need(value in gradle, "Check Android build configuration for " + value)
    channel = [node.get(android+'value') for node in app.findall('meta-data')
               if node.get(android+'name')=='com.coinsnug.wallet.CHANNEL']
    need(channel == ['${coinSnugChannel}'], 'Unexpected Android channel configuration')
    usb = ET.fromstring(contents("android/app/src/localReview/AndroidManifest.xml"))
    need([p.get(android+'name') for p in usb.findall('queries/package')] == ['com.android.shell'],
         'Missing private USB visibility query')
    for flag in ('COINSNUG_LOCAL_REVIEW', 'COINSNUG_DIRECT_APK'):
        need("bool.fromEnvironment('"+flag+"')" in main, "Missing Dart channel flag "+flag)
    native = base+"kotlin/com/coinsnug/wallet/"
    updates = contents(native+"DirectUpdates.kt")
    for value in ('https://coinsnug.com/api/android/version', 'conn.instanceFollowRedirects = false',
                  'BuildConfig.CS_DIRECT_CERT_SHA256', 'PackageManager.GET_SIGNING_CERTIFICATES',
                  'UpdatePolicy.directMinimum(', 'conn.responseCode == 200'):
        need(value in updates, "Direct version check differs at "+value)
    need(not any(k in updates for k in ('setSSLSocketFactory','setHostnameVerifier',
                                       'setDefaultSSLSocketFactory','setDefaultHostnameVerifier')),
         'Review TLS policy in direct update check')
    policy = contents(native+"PlayUpdates.kt")
    need('PackageInstaller.PACKAGE_SOURCE_OTHER -> UpdatePolicy.Source.OTHER' in policy
         and 'DirectUpdates.check(app, installed)' in policy and 'if (updateRequired) return StoreStatus.REQUIRED' in policy,
         'Review channel and version checks')
    need("  cryptography: 2.9.0" in pub and "CS_SANDBOX_TOKEN" in gradle and
         'require(sandbox == privateTest' in gradle and 'localReview xor directApk' in gradle,
         'Check private sandbox build isolation')
    need('australia' not in main.lower() and 'COINSNUG_DIRECT_APK' in main,
         'Check Android privacy policy')
    bridge = contents(native+"MainActivity.kt")
    for method in ('readTokens','writeTokens','readActivity','writeActivity','readNativeHolds',
                   'replaceNativeHold','readBitcoinReturns','markBitcoinReturn','pending','replacePending'):
        need('"'+method+'"' in bridge and '"'+method+'"' in contents(native+'WalletStorage.kt'),
             'Missing native record support '+method)
    for method in ('history','watchAccounts','pollAccounts','observe','tip','ethereumIndexSlot'):
        need('"'+method+'"' in contents(native+'WatchBridge.kt'), 'Missing observation '+method)
    for method in ('sendBTC','sendETH','sendBNB','sendSOL','sendXRP','sendUSDT',
                   'transferCustom','setTrustLimit','cancelETH','cancelBNB','returnBTC'):
        need('"'+method+'"' in contents(native+'PaperWallet.kt'), 'Missing approval '+method)
    need('PaperWallet.payment(call.method)' in contents(native+'DeviceKey.kt') and
         'PaperWallet.payment(request.action)' in contents(native+'DeviceKey.kt') and
         'session.permitsPayment' in contents(native+'DeviceKey.kt'), 'Missing Android payment checks')
    device_key = contents(native+'DeviceKey.kt')
    paper = contents(native+'PaperWallet.kt')
    wallet = contents('lib/wallet.dart')
    records = contents(native+'WalletRecords.kt')
    need('const recoveryWordCounts = [12, 15, 18, 21, 24];' in wallet and
         'final bytes = Uint8List(32);' in wallet and
         'words.length != _restoreCount' in main and
         'for (final n in recoveryWordCounts)' in main and
         'object WalletEntropy' in records and 'setOf(16, 20, 24, 28, 32)' in records and
         'WalletEntropy.valid(bytes)' in device_key and
         'WalletEntropy.valid(entropy)' in contents(native+'DeviceDecrypt.kt') and
         'WalletEntropy.valid(clear, 48)' in paper and 'clear.copyOfRange(48, clear.size)' in paper,
         'Check Android recovery lengths and vault format')
    need("unlock('revealBackup', id)" in main and 'recoveryForOwner(bytes, address)' in main and
         'const val REVEAL = "revealBackup"' in paper and
         'action == REVEAL' in paper and 'PaperWallet.REVEAL -> "Show recovery words"' in device_key and
         'session.permitsBackupReview(approvalVisit)' in device_key and
         'session.permitsBackupReview(request.approvalVisit)' in device_key and
         'visit === expected && expected.bound' in contents(native+'AndroidSession.kt'),
         'Check recovery review approval and Android session binding')
    need('CustomTabsIntent' in contents(native+'MoonPayBrowser.kt') and
         'pk_test_' in contents(native+'MoonPayLink.kt') and
         'BuildConfig.COINSNUG_BUY_SANDBOX' in bridge, 'Check private checkout')
    wrapper = ROOT / "android/gradle/wrapper/gradle-wrapper.jar"
    if wrapper.exists():
        need(hashlib.sha256(wrapper.read_bytes()).hexdigest() == WRAPPER, "Unexpected Gradle bootstrap")
    props = contents("android/gradle/wrapper/gradle-wrapper.properties")
    need('distributionSha256Sum='+DIST in props.splitlines()
         and r'distributionUrl=https\://services.gradle.org/distributions/gradle-9.5.0-bin.zip' in props.splitlines(),
         "Unexpected Gradle distribution")
    need(len(list((ROOT / "test").glob("*_test.dart"))) == 133, "Incomplete test tree")
    # Device integration and the shared dashboard must ship together.
    need('android.view.WindowManager.LayoutParams.FLAG_SECURE' in bridge and
         'override fun onStop()' in bridge and 'closeSession()' in bridge,
         'Check Android screen protection and session closure.')
    need("'watchAccounts'" in contents('lib/native_session.dart') and
         "'pollAccounts'" in contents('lib/native_session.dart') and
         'FolioPage.notifications' in contents('lib/folio_settings.dart') and
         'onNotificationPrompt: _beginNotificationPrompt' in main,
         'Check the Android confirmation alert bindings.')
    need('PublicWeek.new' in main and 'dashboardHoldings(' in main and
         'dashboardAssetOrder(' in contents('lib/asset_rows.dart') and
         '_dashboardToken' in main and '_openCustom(token, next == View.send' in main and
         'ActivitySession()' in contents('lib/native_session.dart') and
         'onCheckoutReturn:' in main and '_currentTab(' in main and
         'TargetPlatform.android' in main and 'TargetPlatform.iOS' not in main,
         'Check the Android dashboard and checkout integration.')
    need('family: Manrope' in pub and 'assets/Manrope_700Bold.ttf' in pub and
         'assets/Manrope-OFL.txt' in pub and 'assets/Manrope-OFL.txt' in main,
         'Missing dashboard font or licence.')
    need('family: DMMono' in pub and 'assets/DMMono_400Regular.ttf' in pub and
         'assets/DMMono-OFL.txt' in pub and 'assets/DMMono-OFL.txt' in main and
         'return SilkReview(' in main and '_BuyKeypad(' in contents('lib/buy_sandbox.dart'),
         'Check payment review, Buy keypad, font and licence.')
    for asset in ('assets/DMMono_400Regular.ttf', 'assets/DMMono-OFL.txt',
                  'assets/entry/choice-locked-back.png', 'assets/entry/choice-setup-back.png',
                  'assets/entry/touch.png', 'assets/entry/pearl-key.png', 'assets/Manrope_700Bold.ttf',
                  'assets/SnugOpen_600SemiBold.ttf', 'assets/app.png', 'assets/inlay.png',
                  base+'res/drawable-xxxhdpi/coinsnug_inlay.png', base+'res/drawable-xxhdpi/coinsnug_wordmark.png'):
        need((ROOT / asset).is_file() and (ROOT / asset).stat().st_size > 0,
             "Missing artwork or typeface " + asset)
    for name in ('coin_shield', 'inner_arc', 'pearl_key', 'dashboard_shortcut',
                 'ribbon12210', 'confluence', 'delete_retry', 'market_progress',
                 'portfolio_porcelain', 'token_catalogue', 'token_dashboard',
                 'skip_verification', 'reveal_backup', 'dashboard_order', 'eth_activity', 'moonpay_return', 'price_line', 'price_week',
                 'notification_settings', 'android_session', 'wallet_options_tidal', 'tidal_settings',
                 'silk_review', 'silk_review_flow', 'buy_keypad', 'restore_lengths', 'recovery_interop'):
        need((ROOT/'test'/(name + '_test.dart')).is_file(), 'Missing regression suite ' + name)
    print("Android source checks passed for CoinSnug 1.0.132 (135).")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk", action="store_true")
    args = parser.parse_args()
    check()
    if args.sdk:
        sdk(shutil.which("flutter"))
        print("Verified Flutter 3.50.4, its engine revision and Dart 3.14.4.")
