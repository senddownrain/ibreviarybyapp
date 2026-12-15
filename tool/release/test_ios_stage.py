"""Regression checks for the production Xcode packaging phase, without credentials."""
import base64
import os
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

import mobile_production as prod


class ProductionStage(unittest.TestCase):
    def stage(self, transport, root, extra=(), **override):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            source = folder / "fixture.plist"
            source.write_bytes(plistlib.dumps(dict(BUNDLE_ID=prod.PACKAGE, PROJECT_ID=prod.PROJECT,
                GOOGLE_APP_ID=prod.IOS_APP, GCM_SENDER_ID=prod.SENDER, API_KEY="fixture")))
            defines = ["FLUTTER_APP_FLAVOR=production", *extra,
                       *(f.removeprefix("--dart-define=") for f in prod.content_defines("ios", transport, root))]
            env = dict(CONFIGURATION="Release-production", PLATFORM_NAME="iphoneos", CODE_SIGNING_ALLOWED="YES",
                       CODE_SIGN_STYLE="Manual", CODE_SIGN_IDENTITY="Apple Distribution", DEVELOPMENT_TEAM=prod.IOS_TEAM,
                       PRODUCT_BUNDLE_IDENTIFIER=prod.PACKAGE, PROVISIONING_PROFILE_SPECIFIER="fixture",
                       PROD_IOS_PROFILE_NAME="fixture", FLUTTER_TARGET="lib/main.dart", FLUTTER_BUILD_NAME="5.0.0",
                       FLUTTER_BUILD_NUMBER="72", MYBREV_RELEASE_SHA="a"*40, PROD_IOS_FIREBASE_PLIST=str(source),
                       DART_DEFINES=",".join(base64.b64encode(d.encode()).decode() for d in defines))
            env.update(override)
            with patch.dict(os.environ, env, clear=True):
                prod.stage_ios(folder)
            self.assertEqual(source.read_bytes(), (folder / "GoogleService-Info.plist").read_bytes())
            return plistlib.loads((folder / "MobileProduction.plist").read_bytes())

    def test_delivery(self):
        for transport, root in [("legacy", ""), ("release-v1", prod.V1_ROOT)]:
            marker = self.stage(transport, root)
            self.assertEqual(marker["transport"], transport)
            self.assertEqual(marker.get("contentReleaseV1Root", ""), root)

    def test_rejects_mixed_inputs(self):
        for extra in ["CONTENT_RELEASE_V1_ROOT=https://example.org/", "PRIEST_USE_EMULATORS=true",
                      "FLUTTER_APP_FLAVOR=Runner"]:
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                self.stage("release-v1", prod.V1_ROOT, [extra])
        with self.assertRaises(ValueError):
            self.stage("release-v1", prod.V1_ROOT, CODE_SIGNING_ALLOWED="NO")


if __name__ == "__main__":
    unittest.main()
