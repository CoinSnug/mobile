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
    return len(results)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('app', choices=('ios-wallet','android-wallet','both'))
    p.add_argument('--offline', action='store_true', help='Require the existing pub package cache')
    p.add_argument('--jobs', type=int, choices=range(1,5), default=2)
    args = p.parse_args()
    files = manifest()
    verify(files)
    flutter = shutil.which('flutter')
    check(flutter, 'Install Flutter 3.41.5 first')
    env = dict(os.environ, FLUTTER_SUPPRESS_ANALYTICS='true', DART_SUPPRESS_ANALYTICS='true')
    for k in ('CS_BTC_FILE','CS_BTC_PASS'):
        env.pop(k, None)
    base = [flutter,'--no-version-check']
    version = json.loads(subprocess.check_output(base+['--version','--machine'],env=env))
    check(version['frameworkRevision'] == '2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa', 'Use Flutter 3.41.5')
    for name in (['android-wallet','ios-wallet'] if args.app == 'both' else [args.app]):
        print('Checking', name, flush=True)
        def run(*cmd):
            subprocess.run(base+list(cmd),check=True,cwd=ROOT/name,env=env)
        run('pub','get','--enforce-lockfile', *(['--offline'] if args.offline else []))
        run('analyze','--no-pub')
        app = ROOT / name
        tests = sorted((app / 'test').glob('*_test.dart'))
        check(len(tests) == 64, 'Expected 64 test suites in this snapshot')
        total = 0
        with tempfile.TemporaryDirectory(prefix='cs-check-', dir=app) as folder:
            for start in range(0, len(tests), 16):
                files_in_group = tests[start:start+16]
                report = Path(folder) / f'group-{start}.json'
                run('test', '--no-pub', f'--concurrency={args.jobs}', '-r', 'expanded',
                    '--file-reporter=json:' + report.relative_to(app).as_posix(),
                    *(f.relative_to(app).as_posix() for f in files_in_group))
                total += completed(report, files_in_group)
        check(total == {'android-wallet':552,'ios-wallet':549}[name], 'Unexpected test count')
        print(name, total, 'tests passed in 64 suites.', flush=True)
        run('build','bundle','--no-pub')
        for src in (ROOT/name/'assets').iterdir():
            if src.is_file():
                dst = ROOT/name/'build/flutter_assets/assets'/src.name
                check(dst.is_file() and dst.read_bytes() == src.read_bytes(), 'Asset mismatch ' + src.name)
        verify(files)
        print(name,'Flutter checks passed.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit('Flutter checks stopped. ' + str(exc))
