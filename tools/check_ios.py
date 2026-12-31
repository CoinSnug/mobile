"""Offline iPhone project checks. No SDK, wallet, network or signing required."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import sys
import xml.etree.ElementTree as xml

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify import ROOT, check as need, manifest, verify

NATIVE_TESTS = 159


def check_summary(summary):
    """Require a complete Debug simulator run, including checkout fixtures."""
    need(isinstance(summary, dict) and summary.get('result') == 'Passed' and
         summary.get('totalTestCount') == summary.get('passedTests') == NATIVE_TESTS and
         summary.get('failedTests') == 0 and summary.get('skippedTests', 0) == 0 and
         summary.get('expectedFailures', 0) == 0, 'Incomplete or unsuccessful RunnerTests results')
    print(f'All {NATIVE_TESTS} native iPhone tests passed.')


def validate():
    files = manifest()
    verify(files)
    os.chdir(ROOT / "ios-wallet")
    sources = [name.removeprefix("ios-wallet/") for name in files if name.startswith("ios-wallet/")]
    pub = Path('pubspec.yaml').read_text('utf8')
    need("version: 1.0.132+135" in pub.splitlines() and
         "const String appVersion = '1.0.132';" in Path("lib/main.dart").read_text("utf8"), "App version mismatch")
    need('family: SnugOpen' in pub and 'assets/SnugOpen_600SemiBold.ttf' in pub and
         Path('assets/SnugOpen_600SemiBold.ttf').stat().st_size > 0, 'Missing Send and Receive typeface')
    suites = {Path(name).stem for name in sources if name.startswith('test/') and name.endswith('_test.dart')}
    need(len(suites) == 132 and {'coin_shield_test', 'inner_arc_test', 'pearl_key_test', 'dashboard_shortcut_test',
         'ribbon12210_test', 'confluence_test', 'delete_retry_test', 'market_progress_test',
         'portfolio_porcelain_test', 'token_catalogue_test', 'token_dashboard_test', 'eth_activity_test',
         'reveal_backup_test', 'skip_verification_test', 'dashboard_order_test', 'buy_keypad_test',
         'silk_review_test', 'silk_review_flow_test', 'restore_lengths_test', 'recovery_interop_test'} <= suites, 'Incomplete iPhone test tree')
    need(hashlib.sha256(Path("pubspec.lock").read_bytes()).hexdigest() ==
         "52313a82bc789cba0237e756408143290b09073f6af7824f4bf1c6428592056d", "Unexpected iOS dependencies")
    pbx = Path('ios/Runner.xcodeproj/project.pbxproj').read_text('utf8')
    for path in Path('ios').glob('Runner*/*.swift'):
        need(pbx.count('/* ' + path.name + ' in Sources */') == 2, 'Check target membership ' + str(path))
    methods = sum(len(re.findall(r'^\s*func\s+test\w+\(\)', Path(name).read_text('utf8'), re.MULTILINE))
                  for name in sources if name.startswith('ios/RunnerTests/') and name.endswith('.swift'))
    need(methods == NATIVE_TESTS, f'Expected {NATIVE_TESTS} native iPhone test methods, got {methods}')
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
    need(meta.get('CFBundleShortVersionString') == '$(FLUTTER_BUILD_NAME)' and
         meta.get('CFBundleVersion') == '$(FLUTTER_BUILD_NUMBER)', 'Check iPhone version settings')
    read = Path('ios/Runner/ActivityHistory.swift').read_text('utf8')
    bridge = Path('ios/Runner/WalletBridge.swift').read_text('utf8')
    native = '\n'.join(p.read_text('utf8') for p in Path('ios/Runner').glob('*.swift'))
    dart = '\n'.join(p.read_text('utf8') for p in Path('lib').glob('*.dart'))
    for token in ('WalletBridge', 'WalletArchive', 'DeviceKeys', 'WalletRequest', 'import Flutter',
                  'import LocalAuthentication', 'import Security', 'SecItem', 'LAContext', 'sendBTC',
                  'openBTC', 'saveBTC', 'transferCustom', 'setTrustLimit', 'evaluatePolicy', 'httpBody'):
        need(token not in read, 'Check foreground history isolation: ' + token)
    need('URLSessionConfiguration.ephemeral' in read and 'ActivityAccounts.history(' in bridge and
         'method == "bindAccounts"' in bridge and "'bindAccounts'" in dart and
         'method == "ethereumIndexSlot"' in bridge and "'ethereumIndexSlot'" in dart,
         'Missing foreground history binding')
    for token in ('WatchNotifications', 'WatchReader.swift', 'registerForRemoteNotifications',
                  'register(forTaskWithIdentifier:', 'requestAuthorization(', 'UNNotificationRequest(',
                  'UNMutableNotificationContent', 'pollAccounts', 'notification_settings.dart',
                  'BGAppRefreshTaskRequest', 'Transaction notifications', 'aps-environment'):
        need(token not in native + dart + pbx, 'Retired notification feature: ' + token)
    need('removeAllPendingNotificationRequests()' in native and
         'removeAllDeliveredNotifications()' in native, 'Missing cleanup for previous installations')
    request = Path('ios/Runner/WalletRequest.swift').read_text('utf8')
    need("unlock('revealBackup', id)" in dart and 'recoveryForOwner(bytes, address)' in dart and
         'case .revealBackup: return walletID != nil && session == walletID && ownerBound' in request and
         'action == .revealBackup && (needsLockFrame || hiddenByCapture)' in bridge,
         'Check the iPhone backup approval, owner binding and privacy cover')
    archive = Path('ios/Runner/WalletArchive.swift').read_text('utf8')
    need('const recoveryWordCounts = [12, 15, 18, 21, 24];' in dart and
         'final bytes = Uint8List(32);' in dart and 'words.length != _restoreCount' in dart and
         'static let byteCounts: Set<Int> = [16, 20, 24, 28, 32]' in request and
         'WalletEntropy.valid(bytes)' in request and 'WalletEntropy.valid(secret)' in archive and
         'WalletEntropy.valid(data)' in archive and 'WalletEntropy.byteCounts.contains(r.secret.count - 28)' in archive,
         'Check supported backup lengths, creation and iPhone archive handling')
    need('family: DMMono' in pub and 'assets/DMMono_400Regular.ttf' in pub and
         'assets/DMMono-OFL.txt' in pub and 'assets/DMMono-OFL.txt' in dart and
         'return SilkReview(' in dart and '_BuyKeypad(' in dart,
         'Check payment review, Buy keypad, font and licence')
    icons = Path('ios/Runner/Assets.xcassets/AppIcon.appiconset')
    rows = json.loads((icons/'Contents.json').read_text())['images']
    need(len(rows) == 19 and len({row['filename'] for row in rows}) == 15, 'Incomplete iPhone icon catalog')
    for row in rows:
        data = (icons / row['filename']).read_bytes()
        dim = int(float(row['size'].split('x')[0]) * int(row['scale'][0]))
        need(struct.unpack('>II', data[16:24]) == (dim,dim) and data[25] == 2, 'Incorrect icon ' + row['filename'])
    # The 120 px Home Screen and Spotlight slots use different emblem scales.
    need((icons / 'Icon-App-60x60@2x.png').read_bytes() != (icons / 'Icon-App-40x40@3x.png').read_bytes(),
         'Home Screen and Spotlight must retain separate artwork')
    need(Path('assets/app.png').read_bytes() == Path('ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png').read_bytes(), 'App icon and master must match')
    need(all('    - ' + item in pub.splitlines() for item in
             ('assets/entry/', 'assets/confluence-sky.png', 'assets/tokens/')), 'Missing bundled artwork')
    logos = {Path(name) for name in sources if name.startswith('assets/tokens/') and name.endswith('.png')}
    entries = re.findall(r', "((?:cg|xrpl)\d+)"(?:, currency: "[^"]+")?\),$',
                         Path('lib/token_entries.dart').read_text('utf8'), re.M)
    need(len(entries) == 1134 and len(logos) == 775 and set(entries) == {p.stem for p in logos},
         'Token catalogue and bundled emblems differ')
    for logo in sorted(logos):
        data = logo.read_bytes()
        need(len(data) >= 33 and data[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' and
             struct.unpack('>II', data[16:24]) == (112, 112) and data[-8:] == b'IEND\xaeB\x60\x82',
             'Invalid token emblem ' + str(logo))
    need(hashlib.sha256(Path('assets/entry/choice-coin.png').read_bytes()).hexdigest() ==
         'd6e124ac5e6972e70b4848e0c03343e388739f921205c0e027e9d6cc3399a639',
         'Expected the original wallet setup coin')
    marks = {'assets/folio.png': (480,440), 'assets/inlay.png': (900,900), 'assets/logo-primary.png': (1800,395), 'assets/reverse.png': (1800,395)}
    marks['assets/confluence-sky.png'] = (1024, 238)
    marks['assets/entry/infinity-vapor.png'] = (2358, 1152)
    for edge, names in [(840, ['choice-mark']), (384, ['choice-drop', 'choice-coin']), (400, ['touch', 'pearl-key']),
                        (224, ['new-wallet', 'restore']), (120, ['choice-lock']), (96, ['shield']), (48, ['period'])]:
        for name in names:
            marks[f'assets/entry/{name}.png'] = (edge, edge)
    for side in ('back', 'front'):
        for card in ('setup', 'locked'):
            marks[f'assets/entry/choice-{card}-{side}.png'] = (896, 688)
    need(Path('assets/entry/choice-locked-back.png').read_bytes() == Path('assets/entry/choice-setup-back.png').read_bytes(),
         'Glacier artwork differs between the two entry screens')
    images = Path('ios/Runner/Assets.xcassets/LaunchImage.imageset')
    launches = json.loads((images / 'Contents.json').read_text())['images']
    need(sorted(row['scale'] for row in launches) == ['1x','2x','3x'], 'Incomplete launch image catalog')
    for row in launches:
        height = 42 * int(row['scale'][0])
        marks[images / row['filename']] = (round(1800 * height / 395), height)
    for name, size in marks.items():
        raw = Path(name).read_bytes()
        need(struct.unpack('>II', raw[16:24]) == size and raw[25] == 6, 'Incorrect size or transparency in ' + str(name))
    need('image="LaunchImage"' in Path('ios/Runner/Base.lproj/LaunchScreen.storyboard').read_text(), 'Launch mark missing')
    need('UIImage(named: "LaunchImage")' in Path('ios/Runner/WalletBridge.swift').read_text(), 'Privacy cover mark missing')
    print(f'CoinSnug 12.8.60 project, icons and {methods} native test declarations checked.', flush=True)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--test-summary', action='store_true', help='Check Xcode test summary JSON from stdin')
    args = parser.parse_args()
    try:
        if args.test_summary:
            check_summary(json.load(sys.stdin))
        else:
            validate()
    except (OSError, ValueError, KeyError, IndexError, struct.error, xml.ParseError) as exc:
        sys.exit("iPhone checks stopped. " + str(exc))
