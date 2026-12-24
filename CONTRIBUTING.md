# Contributing

Use a fresh branch and a pull request. Identify the affected platform and provide the smallest change that solves the problem. Explain whether the other wallet needs the same change. For a sensitive problem use [private reporting](SECURITY.md).

1. Verify an unchanged checkout first with `python3 -IB tools/verify.py`.
2. Use invented data. Keep device backups, transaction screenshots, configuration, build outputs, signing material and personal logs outside Git.
3. Add a regression test. Select the platform SDK in [BUILDING.md](BUILDING.md). From the changed app folder run `flutter pub get --enforce-lockfile`, `flutter analyze --no-pub` and `flutter test --no-pub --concurrency=2`. Run the other app’s tests if it shares the behaviour.
4. Describe the results and any native tests still needed. Include device model and OS version only if relevant. Never attach an installer.
5. Keep dependency upgrades and build-system changes separate from wallet logic. Explain changes to permissions, network destinations, signing or data migration.

`SHA256SUMS` records the reviewed import. Intentional edits invalidate the baseline. Do not refresh it to hide a mismatch. Maintainers can issue a new manifest for a separately reviewed snapshot. Verify dependencies independently before running code from a fork. Never expose credentials or a signing machine to untrusted changes.

By contributing original code, you agree to provide it under this project's MIT licence. Preserve third-party copyright and licence notices.
