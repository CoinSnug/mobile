# Security policy

These snapshots are for code review. They have no release or production support designation.

## Report privately

Open **Security → Advisories → Report a vulnerability** in the official repository. If that option is unavailable, verify the publisher’s contact independently and request a confidential channel first. Keep sensitive details out of public issues, discussions, pull requests and commit messages.

Include the project snapshot, OS version, observed and expected behaviour, and impact. Describe the result using an empty test environment. Never send recovery words, private keys, passcodes, signing files, account tokens, addresses associated with a user, transaction IDs, wallet logs or unredacted screen recordings.

## For wallet users

Do not install binaries offered in issues, direct messages, pull requests or forks. A copy of the source can be modified by anyone. Verify the publisher independently before installing any wallet. Never remove an existing wallet to work around a signing mismatch.

If you suspect recovery words were exposed, treat the wallet as compromised. Seek trusted help without sharing the words. A source-code update cannot revoke a copied recovery phrase.

## For maintainers

Triage reports privately, assess both apps, agree on a fix and test it with disposable data. Coordinate disclosure after affected users have a safe update path. Retire compromised developer credentials immediately. Removing the latest copy from Git does not erase past copies. Keep store signing material and security reports outside this repository.
