"""Validate native MyBrev Test SDK files and the exported TestFlight IPA."""
import base64
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import zipfile

CONFIG = Path(__file__).resolve().parents[2] / ".dev-config"
IOS = "by.mybrev.testflight2026"
ANDROID = "by.mybrev.playtest2026"
PROJECT = "malitounik-dev"
NUMBER = "1014733316034"
ROOT = "https://malitounik-dev.web.app/content-release/v1/"


def require(ok):
    if not ok:
        raise SystemExit("Invalid DEV mobile configuration")


def ios(data):
    p = plistlib.loads(data)
    require(p["PROJECT_ID"] == PROJECT and p["GCM_SENDER_ID"] == NUMBER
            and p["BUNDLE_ID"] == IOS and not p["IS_ANALYTICS_ENABLED"]
            and p["GOOGLE_APP_ID"] == "1:1014733316034:ios:b7888019eeb8de6f2ec05b")


def validate():
    ios((CONFIG / "GoogleService-Info.plist").read_bytes())
    p = json.loads((CONFIG / "google-services.json").read_bytes())
    clients = [c["client_info"] for c in p["client"]
               if c["client_info"]["android_client_info"]["package_name"] == ANDROID]
    require(p["project_info"]["project_id"] == PROJECT
            and p["project_info"]["project_number"] == NUMBER
            and len(clients) == 1
            and clients[0]["mobilesdk_app_id"] == "1:1014733316034:android:e3d82eafa4759b2a2ec05b")


def stage(output):
    defines = [base64.b64decode(v).decode() for v in os.environ.get("DART_DEFINES", "").split(",")]
    source = Path(os.environ["SRCROOT"]) / "Runner"
    if any(v.startswith("MYBREV_DEV_MOBILE=") for v in defines):
        require(os.environ["PRODUCT_BUNDLE_IDENTIFIER"] == IOS)
        for expected in ["MYBREV_DEV_MOBILE=true", "MYBREV_MOBILE_TRANSPORT=release-v1",
                         "CONTENT_DELIVERY_MODE=release-v1", "CONTENT_RELEASE_V1_ROOT=" + ROOT]:
            require([v for v in defines if v.partition("=")[0] == expected.partition("=")[0]] == [expected])
        source = CONFIG
        ios((source / "GoogleService-Info.plist").read_bytes())
    elif os.environ["CONFIGURATION"] == "Release":
        raise SystemExit("MyBrev Test Release requires DEV defines")
    shutil.copyfile(source / "GoogleService-Info.plist", Path(output) / "GoogleService-Info.plist")


def runner(path):
    app = Path(path)
    require(plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"] == IOS)
    ios((app / "GoogleService-Info.plist").read_bytes())


def verify_ipa(path, build):
    with zipfile.ZipFile(path) as ipa:
        app = "Payload/Runner.app/"
        info = plistlib.loads(ipa.read(app + "Info.plist"))
        require(info["CFBundleIdentifier"] == IOS and info["CFBundleVersion"] == build)
        ios(ipa.read(app + "GoogleService-Info.plist"))


def android(path, build):
    with zipfile.ZipFile(path) as aab:
        resources = aab.read("base/resources.pb")
        require(b"1:1014733316034:android:e3d82eafa4759b2a2ec05b" in resources
                and b"344097781816" not in resources)
    apk = Path(path).parents[2] / "flutter-apk/app-playtest-release.apk"
    sdk = Path(os.environ["ANDROID_HOME"])
    tools = max(p for p in (sdk / "build-tools").glob("*") if (p / "apksigner").exists())
    cert = subprocess.check_output([tools / "apksigner", "verify", "--print-certs", apk], text=True)
    require("Android Debug" not in cert)
    manifest = subprocess.check_output([tools / "aapt", "dump", "badging", apk], text=True)
    require(f"package: name='{ANDROID}' versionCode='{build}'" in manifest)
    with zipfile.ZipFile(apk) as archive:
        data = archive.read("resources.arsc")
        app = "1:1014733316034:android:e3d82eafa4759b2a2ec05b"
        require(any(app.encode(enc) in data for enc in ("utf8", "utf-16le")))


if __name__ == "__main__":
    {"runner": runner, "android": android, "validate": validate, "stage": stage, "ipa": verify_ipa}[sys.argv[1]](*sys.argv[2:])
