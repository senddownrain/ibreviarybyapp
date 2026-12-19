"""Build the signed store candidate. No store upload credentials in this job."""
import base64
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

import mobile_production as mobile


def check_bucket():
    name = os.environ["PROD_BUCKET"]
    mobile.require(re.fullmatch("[a-z0-9-]{3,63}", name), "Invalid release bucket")
    token = subprocess.check_output(["gcloud", "auth", "print-access-token"], text=True).strip()
    request = urllib.request.Request("https://storage.googleapis.com/storage/v1/b/" + name,
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request, timeout=30) as response:
        bucket = json.load(response)
    access = bucket["iamConfiguration"]
    mobile.require(bucket["name"] == name and str(bucket["projectNumber"]) == "344097781816"
                   and access["uniformBucketLevelAccess"]["enabled"] is True
                   and access["publicAccessPrevention"] == "enforced"
                   and int(bucket["retentionPolicy"]["retentionPeriod"]) >= 86400,
                   "Release storage must be private and retained")


def ipa_artifact(artifacts, number):
    item, = [a for a in artifacts if a["type"] == "ipa"]
    mobile.require(str(item["version_code"]) == number, "Unexpected Codemagic IPA build")
    return item


def secret(name):
    value = subprocess.check_output([
        "gcloud", "secrets", "versions", "access", "latest",
        "--project=ibreviaryby", "--secret=PROD_" + name,
    ]).decode().strip()
    mobile.require(value and "\n" not in value, "Invalid signing input")
    print("::add-mask::" + value, flush=True)
    return value


def android(out):
    with tempfile.TemporaryDirectory() as tmp:
        store = Path(tmp) / "upload.p12"
        firebase = Path(tmp) / "google-services.json"
        store.write_bytes(base64.b64decode(secret("ANDROID_KEYSTORE_BASE64"), validate=True))
        firebase.write_bytes(base64.b64decode(secret("ANDROID_FIREBASE_JSON_BASE64"), validate=True))
        password = secret("ANDROID_KEYSTORE_PASSWORD")
        subprocess.run([
            sys.executable, "tool/release/mobile_production.py", "build", "android",
            "--sha", os.environ["APP_SHA"], "--flavor", "production",
            "--version", os.environ["VERSION"], "--build-number", os.environ["NUMBER"],
            "--transport", "release-v1", "--content-release-v1-root", mobile.V1_ROOT,
            "--destination", "play-production", "--out", str(out),
        ], check=True, env=dict(os.environ, PROD_ANDROID_KEYSTORE_PATH=str(store),
            PROD_ANDROID_FIREBASE_JSON=str(firebase), PROD_ANDROID_KEY_ALIAS="upload",
            PROD_ANDROID_KEYSTORE_PASSWORD=password, PROD_ANDROID_KEY_PASSWORD=password))


def ios(out):
    # Reject a publishing variant (including a future change to the same workflow ID).
    config = Path("codemagic.yaml").read_text().split("\n  ios-production-build:\n")
    mobile.require(len(config) == 2 and "publishing:" not in config[1]
                   and "build-codemagic-ios" in config[1], "Require build-only Codemagic")
    token = secret("CODEMAGIC_API_TOKEN")
    app = os.environ["PROD_CODEMAGIC_APP_ID"]
    mobile.require(re.fullmatch("[0-9a-f]{24}", app), "Missing Codemagic app")
    workflow = "ios-production-build"
    sha = os.environ["APP_SHA"]

    def api(path, payload=None):
        request = urllib.request.Request("https://codemagic.io/api/v3" + path,
            headers={"x-auth-token": token, "Content-Type": "application/json"},
            data=json.dumps(payload).encode() if payload else None)
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)["data"]

    build = api(f"/apps/{app}/builds", {
        "workflow_id": workflow, "branch": "main",
        "environment": {"variables": {"APPROVED_SHA": sha,
            "PROD_IOS_VERSION": os.environ["VERSION"], "PROD_IOS_BUILD": os.environ["NUMBER"]}},
    })["id"]
    mobile.require(re.fullmatch("[0-9a-f]{24}", build), "Invalid build ID")
    print("Codemagic build", build, flush=True)
    for _ in range(165):
        state = api("/builds/" + build)
        if state["status"] == "finished":
            break
        mobile.require(state["status"] not in {"failed", "canceled", "timeout", "skipped"},
                       "Codemagic build failed")
        time.sleep(25)
    else:
        raise TimeoutError()
    mobile.require(state["app_id"] == app and state["workflow"]["id"] == workflow
                   and state["branch"] == "main" and state["commit"]["hash"] == sha,
                   "Unexpected Codemagic build")
    out.mkdir()
    artifacts = state["artifacts"]
    ipa = ipa_artifact(artifacts, os.environ["NUMBER"])
    evidence, = [a for a in artifacts if a["name"].endswith("release-evidence.json")]
    for item, name in ((ipa, "production.ipa"), (evidence, "release-evidence.json")):
        url = item["short_lived_download_url"]
        mobile.require(url.startswith("https://"), "Invalid download URL")
        with urllib.request.urlopen(url, timeout=180) as src, (out / name).open("xb") as dst:
            shutil.copyfileobj(src, dst)


def verify(out, platform):
    evidence = json.loads((out / "release-evidence.json").read_text())
    artifact, = out.glob("*.ipa" if platform == "ios" else "*.aab")
    expected = dict(approvedSourceSha=os.environ["APP_SHA"], flavor="production",
                    package=mobile.PACKAGE, transport="release-v1", contentReleaseV1Root=mobile.V1_ROOT,
                    version=os.environ["VERSION"], buildNumber=os.environ["NUMBER"],
                    destination="play-production" if platform == "android" else mobile.DESTINATIONS["ios"], artifactSha256=mobile.digest(artifact),
                    signerSha256=mobile.UPLOAD_SHA256 if platform == "android" else
                    mobile.fingerprint(os.environ["PROD_IOS_SIGNER_SHA256"]))
    mobile.require(all(evidence[k] == v for k, v in expected.items()), "Store evidence mismatch")
    if platform == "ios":
        mobile.verify_ios(artifact, expected["version"], expected["buildNumber"],
                          expected["approvedSourceSha"], "release-v1", mobile.V1_ROOT)
    return artifact


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["bucket"]:
            check_bucket()
            sys.exit(0)
        mode, target, folder = sys.argv[1:]
        path = Path(folder).resolve()
        mobile.require(target in mobile.DESTINATIONS and mode in ("build", "verify")
                       and mobile.valid_version(os.environ["VERSION"], os.environ["NUMBER"], target)
                       and subprocess.check_output(["git", "rev-parse", "HEAD"]).decode().strip()
                       == os.environ["APP_SHA"], "Bad candidate parameters")
        if mode == "build":
            (ios if target == "ios" else android)(path)
        binary = verify(path, target)
        print(f"{target} verified SHA-256 {mobile.digest(binary)}")
    except Exception as error:
        sys.exit(f"Store candidate failed ({type(error).__name__})")
