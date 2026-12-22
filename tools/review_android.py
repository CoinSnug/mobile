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
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify import ROOT, manifest, verify, check

PIN = '2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa'
WRAPPER = 'ad16bca46cb71bb5887c546860d93992aeee35c1fdaf4a242b0a612375d937e0'
DIST = 'a74b0d619ee5e00f660528209c00d653b176ff2bdd98f449573c5817c74cb8ff'
PREFIX = 'android-wallet/'


def prepare(files, out):
    for name, checksum in files.items():
        if name.startswith(PREFIX):
            target = out / name[len(PREFIX):]
            target.parent.mkdir(parents=True, exist_ok=True)
            raw = (ROOT / name).read_bytes()
            check(sha256(raw).hexdigest() == checksum, 'Source changed during copy')
            target.write_bytes(raw)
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
    check('distributionSha256Sum='+DIST in p and 'gradle-8.14.9-bin.zip' in p, 'Wrong Gradle distribution')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument('--prepare-only', action='store_true', help='Check staging without running Gradle.')
    choice.add_argument('--wrapper', type=Path, help='Official Gradle 8.14.9 wrapper JAR outside the checkout')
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
        check(flutter, 'Flutter 3.41.5 not found')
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
        output = ROOT / 'android-wallet/build/review/CoinSnug-review-unsigned.aab'
        output.parent.mkdir(parents=True, exist_ok=True)
        check(output.resolve() == output, 'Refusing to write through a link')
        with results[0].open('rb') as src, output.open('xb') as dst:
            shutil.copyfileobj(src, dst)
        print('Unsigned bundle for inspection only.', output, sha256(output.read_bytes()).hexdigest())


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError, zipfile.BadZipFile) as exc:
        sys.exit('Review build stopped. ' + str(exc))
