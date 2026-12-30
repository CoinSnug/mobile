"""Run one platform at a time. Never invoke a store build or request signing."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify import ROOT, manifest, verify, check


def completed(report, files):
    # A terminated test runner may exit with status zero. Require the final event.
    records = [json.loads(line) for line in report.read_text(encoding='utf8').splitlines() if line.strip()]
    check(records and records[-1].get('type') == 'done' and records[-1].get('success') is True,
          'Incomplete Flutter test report')
    suites = [Path(row['suite']['path']).name for row in records if row['type'] == 'suite']
    check(sorted(suites) == sorted(f.name for f in files), 'Missing or duplicate test suites')
    results = [row for row in records if row['type'] == 'testDone' and not row.get('hidden')]
    check(results and all(r.get('result') == 'success' and not r.get('skipped') for r in results),
          'Failed or skipped test')
    suite_ids = {row['suite']['id'] for row in records if row['type'] == 'suite'}
    passed = {row['testID'] for row in results}
    covered = {row['test']['suiteID'] for row in records
               if row['type'] == 'testStart' and row['test']['id'] in passed}
    check(covered == suite_ids, 'At least one suite has no successful tests')
    return len(results)


SDK = {
    'android-wallet': ('COINSNUG_ANDROID_FLUTTER', '3.50.4', 'fd84ba6db81a704a5cc59ea539c3ecc244c930b3'),
    'ios-wallet': ('COINSNUG_IOS_FLUTTER', '3.41.5', '2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa'),
}


def toolchain(name):
    key, version, expected = SDK[name]
    flutter = shutil.which(os.environ.get(key) or 'flutter')
    check(flutter, f'Install Flutter {version} for {name} or check {key}')
    flutter = str(Path(flutter).absolute())
    env = dict(os.environ, FLUTTER_SUPPRESS_ANALYTICS='true', DART_SUPPRESS_ANALYTICS='true')
    for k in ('CS_BTC_FILE','CS_BTC_PASS','CS_DIRECT_CERT_SHA256',
              'CS_SANDBOX_HOST','CS_SANDBOX_TOKEN','CS_TEST_PUBLISHABLE'):
        env.pop(k, None)
    env['PATH'] = str(Path(flutter).parent) + os.pathsep + env.get('PATH', '')
    env['FLUTTER_ROOT'] = str(Path(flutter).resolve().parent.parent)
    base = [flutter, '--no-version-check']
    metadata = json.loads(subprocess.check_output(base+['--version','--machine'],env=env))
    check(metadata.get('frameworkRevision') == expected, f'Use Flutter {version} for {name}. Check {key}.')
    return base, env


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('app', choices=('ios-wallet','android-wallet','both'))
    p.add_argument('--offline', action='store_true', help='Require the existing pub package cache')
    p.add_argument('--jobs', type=int, choices=range(1,5), default=2)
    args = p.parse_args()
    files = manifest()
    verify(files)
    names = list(SDK) if args.app == 'both' else [args.app]
    selected = {name: toolchain(name) for name in names}
    for name in names:
        base, env = selected[name]
        print('Checking', name, flush=True)
        if name == 'android-wallet':
            subprocess.run([sys.executable, '-IB', 'tools/check_android.py', '--sdk'],
                           cwd=ROOT/name, env=env, check=True)
            subprocess.run([sys.executable, '-IB', 'tools/verify_android_payments.py'],
                           cwd=ROOT/name, env=env, check=True)
        else:
            subprocess.run([sys.executable, '-IB', 'tools/check_ios.py'], cwd=ROOT, env=env, check=True)
            subprocess.run([sys.executable, '-IB', 'tools/verify_ios_payments.py'],
                           cwd=ROOT/name, env=env, check=True)
        def run(*cmd):
            subprocess.run(base+list(cmd),check=True,cwd=ROOT/name,env=env)
        run('pub','get','--enforce-lockfile', *(['--offline'] if args.offline else []))
        run('analyze','--no-pub')
        app = ROOT / name
        tests = sorted((app / 'test').glob('*_test.dart'))
        check(len(tests) == {'android-wallet': 128, 'ios-wallet': 127}[name], 'Unexpected suite count')
        total = 0
        with tempfile.TemporaryDirectory(prefix='cs-check-', dir=app) as folder:
            for start in range(0, len(tests), 16):
                files_in_group = tests[start:start+16]
                report = Path(folder) / f'group-{start}.json'
                run('test', '--no-pub', f'--concurrency={args.jobs}', '-r', 'expanded',
                    '--file-reporter=json:' + report.relative_to(app).as_posix(),
                    *(f.relative_to(app).as_posix() for f in files_in_group))
                total += completed(report, files_in_group)
        expected = {'android-wallet': 1450, 'ios-wallet': 1434}[name]
        check(total == expected, f'Expected {expected} tests for {name}, got {total}')
        print(name, total, 'tests passed in', len(tests), 'suites.', flush=True)
        if name == 'android-wallet':
            suite = Path('test/connection_test.dart')
            for channel in ('COINSNUG_LOCAL_REVIEW', 'COINSNUG_DIRECT_APK'):
                with tempfile.TemporaryDirectory(prefix='cs-channel-', dir=app) as folder:
                    report = Path(folder) / 'connection.json'
                    run('test', '--no-pub', '--concurrency=1', '-r', 'expanded',
                        f'--dart-define={channel}=true',
                        '--file-reporter=json:' + report.relative_to(app).as_posix(),
                        suite.as_posix())
                    check(completed(report, [suite]) == 20, f'Incomplete {channel} checks')
                    print(channel, '20 connection tests passed.', flush=True)
        # The optional checkout uses only the test fixtures in this process.
        checkout = ['moonpay', 'moonpay_return', 'buy_keypad']
        flags = ['--dart-define=COINSNUG_BUY_SANDBOX=true']
        if name == 'android-wallet':
            checkout += ['connection', 'portfolio_activity', 'portfolio_graph']
            flags += ['--dart-define=COINSNUG_LOCAL_REVIEW=true',
                      '--dart-define=COINSNUG_PRIVATE_TEST=true']
        cases = [Path('test') / (s + '_test.dart') for s in checkout]
        with tempfile.TemporaryDirectory(prefix='cs-checkout-', dir=app) as folder:
            report = Path(folder) / 'checkout.json'
            run('test', '--no-pub', f'--concurrency={args.jobs}', '-r', 'expanded',
                '--file-reporter=json:' + report.relative_to(app).as_posix(),
                *flags, *(f.as_posix() for f in cases))
            count = completed(report, cases)
            expected_checkout = {'android-wallet': 147, 'ios-wallet': 53}[name]
            check(count == expected_checkout, f'Incomplete {name} checkout checks')
            print(name, count, 'checkout tests passed.', flush=True)
        run('build','bundle','--no-pub')
        for src in (ROOT/name/'assets').rglob('*'):
            if src.is_file():
                dst = ROOT/name/'build/flutter_assets'/src.relative_to(app)
                check(dst.is_file() and dst.read_bytes() == src.read_bytes(), 'Asset mismatch ' + src.relative_to(app).as_posix())
        verify(files)
        print(name,'Flutter checks passed.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit('Flutter checks stopped. ' + str(exc))
