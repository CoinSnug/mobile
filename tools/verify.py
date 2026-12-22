"""Verify this source snapshot. Use a separately trusted manifest digest for authenticity."""
import argparse
from hashlib import sha256
from pathlib import Path, PurePosixPath
import os
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
INDEX = 'SHA256SUMS'
EXEC = 'android-wallet/android/gradlew'


def check(value, failure):
    if not value:
        raise ValueError(failure)


def manifest(expected=None):
    path = ROOT / INDEX
    check(path.is_file() and not path.is_symlink(), 'Missing or linked manifest')
    raw = path.read_bytes()
    digest = sha256(raw).hexdigest()
    if expected:
        check(digest == expected.lower(), 'Wrong manifest hash')
    files = {INDEX: digest}
    seen = {INDEX.lower()}
    for line in raw.decode('ascii').splitlines():
        match = re.fullmatch(r'([0-9a-f]{64})  ([-.a-zA-Z0-9_/@+]+)', line)
        check(match, 'Malformed manifest entry')
        checksum, name = match.groups()
        rel = PurePosixPath(name)
        check(name.lower() not in seen and not rel.is_absolute() and rel.as_posix() == name
              and '..' not in rel.parts and '.git' not in name.lower().split('/'), 'Unsafe manifest entry')
        seen.add(name.lower())
        files[name] = checksum
    return files


def git(*args, data=None):
    return subprocess.run(['git', *args], input=data, stdout=subprocess.PIPE, cwd=ROOT,
                          check=True).stdout


def verify(files, fresh=False, staged=False):
    if fresh:
        names = set()
        for d, dirs, entries in os.walk(ROOT, followlinks=False, onerror=fail_walk):
            if Path(d) == ROOT and '.git' in dirs:
                check(not (ROOT / '.git').is_symlink(), 'Linked Git directory')
                dirs.remove('.git')
            for leaf in dirs + entries:
                f = Path(d) / leaf
                check(not f.is_symlink() and not getattr(f, 'is_junction', lambda: False)(), 'Linked path')
            names.update((Path(d) / name).relative_to(ROOT).as_posix() for name in entries)
        check(names == set(files), 'Unexpected or missing files in fresh folder. Use a new extraction.')
    if staged:
        check(Path(git('rev-parse','--show-toplevel').decode().strip()).resolve() == ROOT, 'Wrong repository root')
        entries = {}
        for record in git('ls-files', '-s', '-z').split(b'\0'):
            if not record:
                continue
            meta, path = record.split(b'\t', 1)
            mode, oid, stage = meta.split()
            name = path.decode('utf8')
            check(stage == b'0' and name not in entries, 'Conflicted index')
            check(mode == (b'100755' if name == EXEC else b'100644'), 'Unexpected mode for ' + name)
            entries[name] = oid
        check(set(entries) == set(files), 'Unexpected or missing paths in the Git index')
    for name, checksum in files.items():
        f = ROOT / name
        check(f.is_file() and f.resolve() == f and not f.is_symlink(), 'Missing or linked file ' + name)
        check(sha256(f.read_bytes()).hexdigest() == checksum, 'Changed file ' + name)
    if staged:
        # Hash the raw bytes with Git's object format, independent of text conversion.
        ids = git('hash-object', '--no-filters', '--stdin-paths',
                  data=('\n'.join(files)+'\n').encode('ascii')).splitlines()
        check(ids == [entries[name] for name in files], 'Staged bytes do not match the snapshot')
    print(f'Verified {len(files)} files including {INDEX}' + (' and the Git index.' if staged else '.'))


def fail_walk(error):
    raise error


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--fresh', action='store_true', help='Disallow extra files before building.')
    p.add_argument('--staged', action='store_true', help='Verify exact Git index paths, bytes and modes.')
    p.add_argument('--expected', help='SHA-256 of SHA256SUMS obtained through a trusted channel.')
    args = p.parse_args()
    try:
        verify(manifest(args.expected), args.fresh, args.staged)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit('Verification stopped. ' + str(exc))
