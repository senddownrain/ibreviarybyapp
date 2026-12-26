import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import prod_v2 as prod


class StoreCandidate(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.out = Path(folder.name)
        env = patch.dict(os.environ, APP_SHA="a" * 40, VERSION="5.0.45", NUMBER="123456789",
                         PROD_IOS_SIGNER_SHA256="E" * 64)
        env.start()
        self.addCleanup(env.stop)

    def fixture(self, platform):
        android = platform == "android"
        binary = self.out / ("app-production-release.aab" if android else "production.ipa")
        binary.write_bytes(b"synthetic release")
        report = dict(approvedSourceSha="a" * 40, flavor="production", package="com.prayerbook.app",
                      transport="release-v1", contentReleaseV1Root="https://malitounik.by/content-release/v1/",
                      version="5.0.45", buildNumber="123456789",
                      destination="play-production" if android else "app-store-connect",
                      artifactSha256=prod.mobile.digest(binary),
                      signerSha256=prod.mobile.UPLOAD_SHA256 if android else "E" * 64)
        path = self.out / "release-evidence.json"
        path.write_text(json.dumps(report))
        return binary, path, report

    def test_android_release_dry_run(self):
        binary, path, report = self.fixture("android")
        self.assertEqual(prod.verify(self.out, "android"), binary)
        for key in report:
            with self.subTest(key=key):
                path.write_text(json.dumps({**report, key: "wrong"}))
                with self.assertRaises(ValueError):
                    prod.verify(self.out, "android")
        path.write_text(json.dumps(report))
        binary.write_bytes(b"replaced")
        with self.assertRaises(ValueError):
            prod.verify(self.out, "android")

    def test_apple_release_requires_native_verification(self):
        binary, _, _ = self.fixture("ios")
        with patch.object(prod.mobile, "verify_ios") as verify:
            self.assertEqual(prod.verify(self.out, "ios"), binary)
            verify.assert_called_once_with(binary, "5.0.45", "123456789", "a" * 40,
                                           "release-v1", prod.mobile.V1_ROOT)
            verify.side_effect = ValueError()
            with self.assertRaises(ValueError):
                prod.verify(self.out, "ios")

    def test_production_workflow_must_be_build_only(self):
        with patch.object(Path, "read_text", return_value="workflows:\n  ios-production-build:\n    build-codemagic-ios\n    publishing:"):
            with self.assertRaisesRegex(ValueError, "build-only"):
                prod.ios(self.out)

    def test_codemagic_rejects_non_main_or_wrong_sha_before_reading_signing_inputs(self):
        sha = "a" * 40
        for branch, commit, pr in (("develop", sha, "false"), ("main", "b" * 40, "false"), ("main", sha, "true")):
            with self.subTest(branch=branch, commit=commit, pr=pr), patch.dict(
                os.environ, APPROVED_SHA=sha, CM_BRANCH=branch, CM_COMMIT=commit, CM_PULL_REQUEST=pr,
            ):
                with self.assertRaisesRegex(ValueError, "approved commit from main"):
                    prod.mobile.build_codemagic_ios()

    def test_codemagic_ipa_metadata(self):
        artifact = {"name": "Runner", "type": "ipa", "version_code": 72}
        self.assertEqual(prod.ipa_artifact([artifact], "72"), artifact)
        for entries in ([], [artifact, artifact], [{**artifact, "version_code": 71}],
                        [{**artifact, "name": "Runner.ipa", "type": "file"}]):
            with self.assertRaises(ValueError):
                prod.ipa_artifact(entries, "72")

    def test_private_artifact_bucket(self):
        bucket = dict(name="release", projectNumber="344097781816", retentionPolicy=dict(retentionPeriod="86400"),
                      iamConfiguration=dict(uniformBucketLevelAccess=dict(enabled=True), publicAccessPrevention="enforced"))
        with patch.dict(os.environ, PROD_BUCKET="release"), patch.object(prod.subprocess, "check_output", return_value="demo"):
            with patch.object(prod.urllib.request, "urlopen", return_value=io.BytesIO(json.dumps(bucket).encode())):
                prod.check_bucket()
            bucket["iamConfiguration"]["publicAccessPrevention"] = "inherited"
            with patch.object(prod.urllib.request, "urlopen", return_value=io.BytesIO(json.dumps(bucket).encode())):
                with self.assertRaises(ValueError):
                    prod.check_bucket()
