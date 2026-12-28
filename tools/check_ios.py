"""Offline iPhone project checks. No SDK, wallet, network or signing required."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import struct
import sys
import xml.etree.ElementTree as xml

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify import ROOT, check as need, manifest, verify


def validate():
    files = manifest()
    verify(files)
    os.chdir(ROOT / "ios-wallet")
    sources = [name.removeprefix("ios-wallet/") for name in files if name.startswith("ios-wallet/")]
    need("version: 1.0.99+102" in Path("pubspec.yaml").read_text("utf8").splitlines() and
         "const String appVersion = '1.0.99';" in Path("lib/main.dart").read_text("utf8"), "App version mismatch")
    need(hashlib.sha256(Path("pubspec.lock").read_bytes()).hexdigest() ==
         "52313a82bc789cba0237e756408143290b09073f6af7824f4bf1c6428592056d", "Unexpected iOS dependencies")
    pbx = Path('ios/Runner.xcodeproj/project.pbxproj').read_text('utf8')
    for path in Path('ios').glob('Runner*/*.swift'):
        need(pbx.count('/* ' + path.name + ' in Sources */') == 2, 'Check target membership ' + str(path))
    need(pbx.count('PrivacyInfo.xcprivacy in Resources') == 2, 'Privacy manifest missing')
    for ext in ['plist','xcprivacy','storyboard','xcscheme','xcworkspacedata']:
        for name in sources:
            if name.endswith('.'+ext):
                if ext in ['plist','xcprivacy']: plistlib.loads(Path(name).read_bytes())
                else: xml.parse(name)
    meta = plistlib.loads(Path('ios/Runner/Info.plist').read_bytes())
    need(meta['CFBundleDisplayName']=='CoinSnug' and meta['NSCameraUsageDescription'] and meta['NSFaceIDUsageDescription']
         and not meta['FlutterDeepLinkingEnabled'] and 'NSAppTransportSecurity' not in meta, 'Unexpected Info.plist')
    need('UIBackgroundModes' not in meta and 'BGTaskSchedulerPermittedIdentifiers' not in meta,
         'Unexpected background permissions')
    read = Path('ios/Runner/ActivityHistory.swift').read_text('utf8')
    bridge = Path('ios/Runner/WalletBridge.swift').read_text('utf8')
    native = '\n'.join(p.read_text('utf8') for p in Path('ios/Runner').glob('*.swift'))
    dart = '\n'.join(p.read_text('utf8') for p in Path('lib').glob('*.dart'))
    for token in ('WalletBridge', 'WalletArchive', 'DeviceKeys', 'WalletRequest', 'import Flutter',
                  'import LocalAuthentication', 'import Security', 'SecItem', 'LAContext', 'sendBTC',
                  'openBTC', 'saveBTC', 'transferCustom', 'setTrustLimit', 'evaluatePolicy', 'httpBody'):
        need(token not in read, 'Check foreground history isolation: ' + token)
    need('URLSessionConfiguration.ephemeral' in read and 'ActivityAccounts.history(' in bridge and
         'method == "bindAccounts"' in bridge and "'bindAccounts'" in dart,
         'Missing foreground history binding')
    for token in ('WatchNotifications', 'WatchReader.swift', 'registerForRemoteNotifications',
                  'register(forTaskWithIdentifier:', 'requestAuthorization(', 'UNNotificationRequest(',
                  'UNMutableNotificationContent', 'pollAccounts', 'notification_settings.dart',
                  'BGAppRefreshTaskRequest', 'Transaction notifications', 'aps-environment'):
        need(token not in native + dart + pbx, 'Retired notification feature: ' + token)
    need('removeAllPendingNotificationRequests()' in native and
         'removeAllDeliveredNotifications()' in native, 'Missing cleanup for previous installations')
    for row in json.loads(Path('ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json').read_text())['images']:
        data = (Path('ios/Runner/Assets.xcassets/AppIcon.appiconset') / row['filename']).read_bytes()
        dim = int(float(row['size'].split('x')[0]) * int(row['scale'][0]))
        need(struct.unpack('>II', data[16:24]) == (dim,dim) and data[25] == 2, 'Incorrect icon ' + row['filename'])
    need(Path('assets/app.png').read_bytes() == Path('ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png').read_bytes(), 'App icon and master must match')
    marks = {'assets/folio.png': (480,440), 'assets/inlay.png': (900,900), 'assets/logo-primary.png': (1800,395), 'assets/reverse.png': (1800,395)}
    images = Path('ios/Runner/Assets.xcassets/LaunchImage.imageset')
    for row in json.loads((images / 'Contents.json').read_text())['images']:
        height = 42 * int(row['scale'][0])
        marks[images / row['filename']] = (round(1800 * height / 395), height)
    for name, size in marks.items():
        raw = Path(name).read_bytes()
        need(struct.unpack('>II', raw[16:24]) == size and raw[25] == 6, 'Incorrect size or transparency in ' + str(name))
    need('image="LaunchImage"' in Path('ios/Runner/Base.lproj/LaunchScreen.storyboard').read_text(), 'Launch mark missing')
    need('UIImage(named: "LaunchImage")' in Path('ios/Runner/WalletBridge.swift').read_text(), 'Privacy cover mark missing')
    print('CoinSnug 12.8.27 project structure, branded icons and source inputs checked.',flush=True)

if __name__ == "__main__":
    try:
        validate()
    except (OSError, ValueError, KeyError, xml.ParseError) as exc:
        sys.exit("iPhone checks stopped. " + str(exc))
