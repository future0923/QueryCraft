#!/usr/bin/env python3
"""Release gates must reject free preview, sandbox routing and local paywalls."""
import importlib.util
from pathlib import Path
import plistlib
import unittest

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('billing', ROOT / 'scripts/check-direct-billing.py')
billing = importlib.util.module_from_spec(spec)
spec.loader.exec_module(billing)


class DirectBillingTests(unittest.TestCase):
    def setUp(self):
        self.info = plistlib.loads((ROOT / 'QueryCraft/Info.plist').read_bytes())

    def test_release_source_is_paid_sync_with_free_local_features(self):
        self.assertEqual(billing.check(self.info), [])

    def test_preview_missing_and_wrong_channel_are_rejected(self):
        for mode in ['preview', 'appStore', 'unavailable', None, 'Direct']:
            with self.subTest(mode=mode):
                self.assertTrue(billing.check(dict(self.info, QCCloudSyncBillingMode=mode)))

    def test_sandbox_environment_and_endpoint_are_rejected(self):
        for key, value in [('QCCloudSyncEnvironment', 'development'),
                           ('QCLicenseAPIBaseURL', 'https://querycraft.debug-tools.cc/sandbox-sync/api/v1/'),
                           ('QCLicenseAPIBaseURL', 'http://querycraft.debug-tools.cc/api/v1/')]:
            with self.subTest(key=key, value=value):
                self.assertTrue(billing.check(dict(self.info, **{key: value})))

    def test_incomplete_credentials_are_rejected(self):
        for key, values in [('QCCloudKitAPIToken', ['', None, '$(UNSET_TOKEN)']),
                            ('QCLicensePublicKey', ['', None, 'invalid!', 'YWJj'])]:
            for value in values:
                with self.subTest(key=key, value=value):
                    self.assertTrue(billing.check(dict(self.info, **{key: value})))

    def test_local_features_cannot_accidentally_become_paid(self):
        self.assertTrue(billing.check(dict(self.info, QCLicenseEnforcementEnabled=True)))


if __name__ == '__main__':
    unittest.main()
