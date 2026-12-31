"""Build an unsigned, review-only Android bundle in a temporary project."""
from hashlib import sha256
from pathlib import Path
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as xml
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify import ROOT, manifest, verify, check

PIN = 'fd84ba6db81a704a5cc59ea539c3ecc244c930b3'
WRAPPER = '497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7'
DIST = '553c78f50dafcd54d65b9a444649057857469edf836431389695608536d6b746'
PREFIX = 'android-wallet/'


def check_artwork(files, out):
    # Both apps ship the same artwork, fonts and font licences. Only Android
    # needs the additional ZXing notice.
    shared = {k.removeprefix('ios-wallet/'): v for k, v in files.items() if k.startswith('ios-wallet/assets/')}
    android = {k.removeprefix(PREFIX): v for k, v in files.items() if k.startswith(PREFIX+'assets/')}
    check(android.pop('assets/ZXing-LICENSE.txt', None) and len(shared) == 806 and android == shared,
          'Unexpected shared assets or missing Android scanner notice')
    res = out / 'android/app/src/main/res'
    for density, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
        data = (res / f'mipmap-{density}/ic_launcher.png').read_bytes()
        check(data[16:26] == size.to_bytes(4,'big') * 2 + b'\x08\x02', 'Check launcher icon for ' + density)
    foreground = (res/'drawable-xxxhdpi/coinsnug_inlay.png').read_bytes()
    check(foreground[16:26] == (432).to_bytes(4,'big') * 2 + b'\x08\x06', 'Check adaptive icon size and alpha')
    attr = '{http://schemas.android.com/apk/res/android}drawable'
    for api in (26, 33):
        icon = xml.parse(res / f'mipmap-anydpi-v{api}/ic_launcher.xml').getroot()
        check(icon.tag == 'adaptive-icon' and any(item.get(attr) == '@drawable/coinsnug_inlay'
              for item in icon.findall('foreground')), 'Missing adaptive icon')
        if api == 33:
            check(any(item.get(attr) == '@drawable/coinsnug_mark' for item in icon.findall('monochrome')),
                  'Missing themed launcher icon')
    launch = 'ios-wallet/ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@3x.png'
    check(sha256((res/'drawable-xxhdpi/coinsnug_wordmark.png').read_bytes()).hexdigest() == files.get(launch),
          'Android and iPhone launch wordmarks differ')


def check_bundled_assets(bundle, files):
    prefix = 'base/assets/flutter_assets/'
    expected = {prefix + k.removeprefix(PREFIX): digest for k, digest in files.items()
                if k.startswith(PREFIX + 'assets/')}
    assets = [item for item in bundle.infolist()
              if item.filename.startswith(prefix + 'assets/') and not item.is_dir()]
    check(len(assets) == len(expected) and {item.filename for item in assets} == expected.keys(),
          'Missing, duplicate or unexpected Flutter assets in the bundle')
    for item in assets:
        check(sha256(bundle.read(item)).hexdigest() == expected[item.filename],
              'Stale Flutter asset in the bundle: ' + item.filename)


def prepare(files, out):
    for name, checksum in files.items():
        if name.startswith(PREFIX):
            target = out / name[len(PREFIX):]
            target.parent.mkdir(parents=True, exist_ok=True)
            raw = (ROOT / name).read_bytes()
            check(sha256(raw).hexdigest() == checksum, 'Source changed during copy')
            target.write_bytes(raw)
    check('version: 1.0.132+135' in (out/'pubspec.yaml').read_text('utf8').splitlines(),
          'Unexpected Android app version')
    check_artwork(files, out)
    (out / 'android/gradlew').chmod(0o755)
    config = out / 'android/app/build.gradle.kts'
    text = config.read_text('utf8')
    begin = '    signingConfigs {'
    end = '    buildTypes {'
    key = '            signingConfig = signingConfigs.getByName("localBitcoin")\n'
    check(all(text.count(marker) == 1 for marker in (begin, end, key)), 'Unexpected signing configuration')
    start, stop = text.index(begin), text.index(end)
    check(start < stop and 'CS_BTC_FILE' in text[start:stop], 'Unexpected signing block')
    text = (text[:start] + text[stop:]).replace(key, '')
    check('signingConfig' not in text and 'CS_BTC_' not in text, 'Signing was not removed')
    config.write_bytes(text.encode('utf8'))
    p = (out / 'android/gradle/wrapper/gradle-wrapper.properties').read_text('ascii')
    check('distributionSha256Sum='+DIST in p and 'gradle-9.5.0-bin.zip' in p, 'Wrong Gradle distribution')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument('--prepare-only', action='store_true', help='Check staging without running Gradle.')
    choice.add_argument('--wrapper', type=Path, help='Official Gradle 9.5.0 wrapper JAR outside the checkout')
    args = parser.parse_args()
    files = manifest()
    verify(files)
    check(not any(os.environ.get(k) for k in ('CS_BTC_PASS','CS_BTC_FILE')), 'Remove private signing variables first.')
    with tempfile.TemporaryDirectory(prefix='csreview-') as d:
        work = Path(d) / 'app'
        prepare(files, work)
        if args.prepare_only:
            print('Prepared and checked an unsigned project copy. No Android build ran.')
            return
        data = args.wrapper.read_bytes()
        check(sha256(data).hexdigest() == WRAPPER, 'Wrong wrapper hash. Stop and verify the download.')
        (work / 'android/gradle/wrapper/gradle-wrapper.jar').write_bytes(data)
        flutter = shutil.which('flutter')
        check(flutter, 'Flutter 3.50.4 not found')
        env = dict(os.environ, GRADLE_USER_HOME=str(Path(d) / 'gradle'),
                   FLUTTER_SUPPRESS_ANALYTICS='true', DART_SUPPRESS_ANALYTICS='true')
        def run(*args, capture=False):
            return subprocess.run([flutter, '--no-version-check', *args], cwd=work, env=env,
                                  check=True, stdout=subprocess.PIPE if capture else None).stdout
        info = json.loads(run('--version', '--machine', capture=True))
        check(info['frameworkRevision'] == PIN, 'Wrong Flutter revision')
        run('pub','get','--enforce-lockfile')
        run('build','appbundle','--no-pub','--release','--target-platform=android-arm64,android-x64')
        results = list((work / 'build/app/outputs/bundle/release').glob('*.aab'))
        check(len(results) == 1, 'Expected one bundle')
        with zipfile.ZipFile(results[0]) as z:
            names = set(z.namelist())
            check(z.testzip() is None, 'Damaged bundle')
            check(not any(n.upper().startswith('META-INF/') and n.upper().endswith(('.SF','.RSA','.DSA','.EC'))
                          for n in names), 'Unexpected signature')
            check(all('base/lib/'+arch+'/'+lib in names for arch in ('arm64-v8a','x86_64')
                      for lib in ('libapp.so','libflutter.so')), 'Missing native library')
            check_bundled_assets(z, files)
        output = ROOT / 'android-wallet/build/review/CoinSnug-review-unsigned.aab'
        output.parent.mkdir(parents=True, exist_ok=True)
        check(output.resolve() == output, 'Refusing to write through a link')
        with results[0].open('rb') as src, output.open('xb') as dst:
            shutil.copyfileobj(src, dst)
        print('Unsigned bundle for inspection only.', output, sha256(output.read_bytes()).hexdigest())


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, xml.ParseError, subprocess.CalledProcessError, zipfile.BadZipFile) as exc:
        sys.exit('Review build stopped. ' + str(exc))
