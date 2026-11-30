#!/usr/bin/env python3
"""Reject preview or test billing configuration in direct distribution artifacts."""
import argparse
import base64
import binascii
from pathlib import Path
import plistlib


def check(info):
    errors = []
    for key, expected in {
        'QCCloudSyncBillingMode': 'direct',
        'QCCloudSyncEnvironment': 'production',
        'QCCloudSyncContainer': 'iCloud.io.github.future0923.QueryCraft',
        'QCLicenseAPIBaseURL': 'https://querycraft.debug-tools.cc/api/v1/',
        # Charging for sync must not enable the legacy local-feature paywall.
        'QCLicenseEnforcementEnabled': False,
    }.items():
        if info.get(key) != expected:
            errors.append(f'{key} must equal {expected!r}')
    token = info.get('QCCloudKitAPIToken')
    if not isinstance(token, str) or not token.strip() or '$(' in token:
        errors.append('QCCloudKitAPIToken must be configured')
    try:
        key = base64.b64decode(info.get('QCLicensePublicKey', ''), validate=True)
        if len(key) != 32:
            raise ValueError()
    except (ValueError, TypeError, binascii.Error):
        errors.append('QCLicensePublicKey must be a 32-byte Ed25519 public key')
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('path', type=Path, help='Source Info.plist or final .app')
    args = parser.parse_args()
    path = args.path / 'Contents/Info.plist' if args.path.is_dir() else args.path
    errors = check(plistlib.loads(path.read_bytes()))
    if errors:
        raise SystemExit('\n'.join(errors))
    print('Direct billing configuration verified (does not verify payment acceptance).')


if __name__ == '__main__':
    main()
