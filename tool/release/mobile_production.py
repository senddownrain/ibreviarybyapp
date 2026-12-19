#!/usr/bin/env python3
"""Build and verify a local store artifact. No store API credentials are used."""

import argparse
import base64
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile


ROOT = Path(__file__).resolve().parents[2]
PACKAGE = "com.prayerbook.app"
DISPLAY_NAME = "Малітоўнік"
PROJECT = "ibreviaryby"
SENDER = "344097781816"
ANDROID_APP = "1:344097781816:android:0abc7ca8ffe10c33fd8ecd"
UPLOAD_SHA256 = "29DA49911FAEC031ADFC22F057512694E79CECFDC5F64B6A99AC138916261D6E"
IOS_APP = "1:344097781816:ios:f87b56afc388c0e2fd8ecd"
IOS_TEAM = "QYGFV6QH5U"
ANDROID_XML = "{http://schemas.android.com/apk/res/android}"
V1_ROOT = "https://malitounik.by/content-release/v1/"


def content_defines(platform, transport, root):
    if transport == "legacy":
        require(not root, "Legacy transport requires an empty V1 root.")
        return ["--dart-define=MYBREV_MOBILE_TRANSPORT=legacy"]
    require(platform in ("android", "ios") and transport == "release-v1" and root == V1_ROOT,
            "Mobile V1 requires explicit selection of the permanent CDN root confirmed by G7.")
    return ["--dart-define=MYBREV_MOBILE_TRANSPORT=release-v1",
            "--dart-define=CONTENT_DELIVERY_MODE=release-v1",
            f"--dart-define=CONTENT_RELEASE_V1_ROOT={root}"]
ATTEST = "com.apple.developer.devicecheck.appattest-environment"
DESTINATIONS = {"android": "play-internal", "ios": "app-store-connect"}
PLUGIN_REGISTRANTS = (
    "ios/Runner/GeneratedPluginRegistrant.h",
    "ios/Runner/GeneratedPluginRegistrant.m",
    "linux/flutter/generated_plugin_registrant.cc",
    "linux/flutter/generated_plugin_registrant.h",
    "linux/flutter/generated_plugins.cmake",
    "macos/Flutter/GeneratedPluginRegistrant.swift",
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def setting(name):
    value = os.environ.get(name, "").strip()
    require(value, f"Set {name} before building or verifying production.")
    return value


def run(*args, capture=True, accepted=(0,), cwd=ROOT, env=None):
    executable = shutil.which(str(args[0]))
    require(executable, f"Required tool is missing: {args[0]}")
    result = subprocess.run(
        [executable, *map(str, args[1:])],
        cwd=cwd,
        env=env,
        capture_output=capture,
    )
    require(result.returncode in accepted, f"{args[0]} failed with exit code {result.returncode}.")
    return result


def output(*args, **kwargs):
    return run(*args, **kwargs).stdout.decode("utf-8").strip()


def fingerprint(value):
    digest = value.replace(":", "").upper()
    require(re.fullmatch(r"[0-9A-F]{64}", digest), "Expected a SHA-256 certificate fingerprint.")
    return digest


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def validate_ios_firebase(config):
    expected = {"BUNDLE_ID": PACKAGE, "GOOGLE_APP_ID": IOS_APP,
                "PROJECT_ID": PROJECT, "GCM_SENDER_ID": SENDER}
    require(all(config.get(key) == value for key, value in expected.items())
            and config.get("API_KEY"), "iOS Firebase plist does not match the production registration.")


def generate_android_upload(directory):
    """Create an independent upload identity in an owner-controlled local folder."""
    directory = directory.resolve()
    require(not directory.is_relative_to(ROOT), "Use a signing directory outside the checkout.")
    require(sys.stdin.isatty(), "Upload-key generation requires an interactive terminal.")
    require(directory.parent.is_dir() and not directory.exists(),
            "Choose a new directory under an existing private local directory.")
    require(shutil.which("keytool"), "JDK keytool is required.")
    require(input(f"Type {PACKAGE} to create a new Upload Key in {directory}: ").strip() == PACKAGE,
            "Upload-key generation cancelled.")

    directory.mkdir(mode=0o700)
    keystore = directory / "upload-keystore.p12"
    certificate = directory / "upload-certificate.pem"
    key = ["-storetype", "PKCS12", "-keystore", keystore, "-alias", "upload"]
    # keytool reads passwords interactively. PKCS12 uses the store password for the key.
    run("keytool", "-genkeypair", *key, "-keyalg", "RSA", "-keysize", "3072",
        "-sigalg", "SHA256withRSA", "-validity", "10000", "-dname", f"CN={PACKAGE} Upload",
        capture=False)
    print(f"Private keystore saved in {directory}. Keep it local and back it up securely.", flush=True)
    run("keytool", "-exportcert", "-rfc", *key, "-file", certificate, capture=False)
    run("keytool", "-printcert", "-file", certificate, capture=False)
    print("Share only upload-certificate.pem with the Play Console administrator.")


def build_codemagic_ios():
    sha = setting("APPROVED_SHA")
    require(os.environ.get("CM_PULL_REQUEST") != "true" and setting("CM_BRANCH") == "main"
            and setting("CM_COMMIT") == sha, "Build the exact approved commit from main.")
    args = argparse.Namespace(command="build", platform="ios", sha=sha,
                              flavor="production", transport="release-v1", content_release_v1_root=V1_ROOT, destination=DESTINATIONS["ios"],
                              version=setting("PROD_IOS_VERSION"), build_number=setting("PROD_IOS_BUILD"),
                              out=ROOT / "build/production-ios")
    config = base64.b64decode(setting("PROD_IOS_FIREBASE_PLIST_BASE64"), validate=True)
    os.environ.pop("PROD_IOS_FIREBASE_PLIST_BASE64")
    build_configured_ios(args, config)


def build_configured_ios(args, config):
    profile = setting("PROD_IOS_PROFILE_NAME")
    require(re.fullmatch(r"[a-zA-Z0-9._ -]+", profile), "Use a plain production profile name.")
    validate_ios_firebase(plistlib.loads(config))
    with tempfile.TemporaryDirectory() as temporary:
        directory = Path(temporary)
        firebase = directory / "GoogleService-Info.plist"
        signing = directory / "Signing.xcconfig"
        export = directory / "ExportOptions.plist"
        firebase.write_bytes(config)
        signing.write_text(
            f"MYBREV_PROD_PROFILE = {profile}\nPROD_IOS_PROFILE_NAME = {profile}\n"
            f"MYBREV_RELEASE_SHA = {args.sha}\nPROD_IOS_FIREBASE_PLIST = {firebase}\n",
            encoding="utf-8",
        )
        export.write_bytes(plistlib.dumps({
            "method": "app-store-connect", "destination": "export", "signingStyle": "manual",
            "teamID": IOS_TEAM, "signingCertificate": "Apple Distribution",
            "manageAppVersionAndBuildNumber": False,
            "provisioningProfiles": {PACKAGE: profile},
        }))
        os.environ.update(PROD_IOS_FIREBASE_PLIST=str(firebase),
                          PROD_IOS_SIGNING_XCCONFIG=str(signing),
                          PROD_IOS_EXPORT_OPTIONS=str(export))
        release(args)


def valid_version(version, number, platform):
    return (re.fullmatch(r"[1-9][0-9]*\.[0-9]+\.[0-9]+", version)
            and re.fullmatch(r"[1-9][0-9]{0,9}", number)
            and (platform != "android" or 72 <= int(number) <= 2_100_000_000))


def stage_ios(destination):
    """Run inside the production Xcode target before the app is signed."""
    sha = setting("MYBREV_RELEASE_SHA")
    require(re.fullmatch(r"[0-9a-f]{40}", sha), "iOS production requires an approved source SHA.")
    require(setting("CONFIGURATION") == "Release-production"
            and setting("PRODUCT_BUNDLE_IDENTIFIER") == PACKAGE
            and setting("PLATFORM_NAME") == "iphoneos"
            and setting("CODE_SIGNING_ALLOWED") == "YES"
            and setting("CODE_SIGN_STYLE") == "Manual"
            and setting("CODE_SIGN_IDENTITY") == "Apple Distribution"
            and setting("DEVELOPMENT_TEAM") == IOS_TEAM
            and setting("PROVISIONING_PROFILE_SPECIFIER") == setting("PROD_IOS_PROFILE_NAME"),
            "iOS production requires the approved Apple Distribution profile and team.")
    require(valid_version(setting("FLUTTER_BUILD_NAME"), setting("FLUTTER_BUILD_NUMBER"), "ios"),
            "Set an explicit production iOS version and build number.")
    target = Path(setting("FLUTTER_TARGET"))
    require((ROOT / target).resolve() == ROOT / "lib/main.dart", "Production requires lib/main.dart.")
    defines = {base64.b64decode(item, validate=True).decode("utf-8")
               for item in setting("DART_DEFINES").split(",")}
    transport = "release-v1" if "MYBREV_MOBILE_TRANSPORT=release-v1" in defines else "legacy"
    root = V1_ROOT if transport == "release-v1" else ""
    expected = {flag.removeprefix("--dart-define=") for flag in content_defines("ios", transport, root)}
    expected.add("FLUTTER_APP_FLAVOR=production")
    require(expected <= defines and all(item.startswith("FLUTTER_") and
            not item.startswith("FLUTTER_APP_FLAVOR=") for item in defines - expected),
            "Invalid production iOS flavor, content mode, CDN root or QA defines.")
    source = Path(os.environ.get("PROD_IOS_FIREBASE_PLIST")
                  or ROOT / "ios" / setting("MYBREV_FIREBASE_PLIST"))
    require(source.is_file(),
            "Place the production Firebase plist in ios/Runner/GoogleService-Info-Production.plist.")
    validate_ios_firebase(plistlib.loads(source.read_bytes()))
    shutil.copyfile(source, destination / "GoogleService-Info.plist")
    (destination / "MobileProduction.plist").write_bytes(plistlib.dumps({
        "configuration": "Release-production", "transport": transport,
        **({"contentReleaseV1Root": root} if root else {}),
        "appCheck": "appAttestWithDeviceCheckFallback", "sourceSha": sha,
    }))


def bundletool(*args, artifact):
    return output("java", "-jar", setting("BUNDLETOOL_JAR"), *args, f"--bundle={artifact}")


def check_elf_alignment(bundle):
    names = [name for name in bundle.namelist()
             if re.search(r"/lib/(arm64-v8a|x86_64)/[^/]+\.so$", name)]
    require({"base/lib/arm64-v8a/libapp.so", "base/lib/arm64-v8a/libflutter.so"} <= set(names),
            "AAB is missing the 64-bit Flutter release libraries.")
    for name in names:
        data = bundle.read(name)
        require(data[:6] == b"\x7fELF\x02\x01", f"Expected a little-endian 64-bit ELF: {name}")
        table, = struct.unpack_from("<Q", data, 32)
        stride, entries = struct.unpack_from("<HH", data, 54)
        require(stride >= 56 and entries > 0 and table + stride * entries <= len(data),
                f"Invalid ELF program header table: {name}")
        loads = [struct.unpack_from("<IIQQQQQQ", data, table + index * stride)
                 for index in range(entries)]
        loads = [segment for segment in loads if segment[0] == 1]  # PT_LOAD
        require(loads and all(segment[-1] >= 16384 and (segment[2] - segment[3]) % 16384 == 0
                              for segment in loads), f"ELF segment lacks 16 KB alignment: {name}")
    return names


def verify_android(artifact, version, number, sha, transport, content_root):
    bundletool("validate", artifact=artifact)
    manifest = ET.fromstring(bundletool("dump", "manifest", artifact=artifact))
    require(manifest.get("package") == PACKAGE and manifest.get(ANDROID_XML + "versionName") == version
            and manifest.get(ANDROID_XML + "versionCode") == number, "AAB package or version differs.")
    sdk = manifest.find("uses-sdk")
    require(sdk is not None and int(sdk.get(ANDROID_XML + "targetSdkVersion", "0")) >= 36
            and sdk.get(ANDROID_XML + "minSdkVersion") == "24", "Unexpected Android SDK levels.")
    app = manifest.find("application")
    require(app is not None and app.get(ANDROID_XML + "debuggable") in (None, "false")
            and app.get(ANDROID_XML + "testOnly") in (None, "false")
            and app.get(ANDROID_XML + "usesCleartextTraffic") in (None, "false"),
            "AAB application contains a test or debug configuration.")
    fields = {item.get(ANDROID_XML + "name"): item.get(ANDROID_XML + "value")
              for item in app.findall("meta-data")}
    recorded_root = fields.get("by.mybrev.release.content_root")
    require(fields.get("by.mybrev.release.transport") == transport
            and (recorded_root == content_root if content_root else recorded_root in (None, "none"))
            and fields.get("by.mybrev.release.app_check") == "playIntegrity"
            and fields.get("by.mybrev.release.source_sha") == f"sha:{sha}",
            "AAB transport, CDN root, Play Integrity, or source SHA differs from the approved configuration.")
    resources = bundletool("dump", "resources", "--resource=string/google_app_id", "--values", artifact=artifact)
    require(re.findall(r"1:\d+:android:[0-9a-f]+", resources) == [ANDROID_APP], "Unexpected packaged Firebase App ID.")
    label = app.get(ANDROID_XML + "label", "")
    for component in [*app.findall("activity"), *app.findall("activity-alias")]:
        for intent in component.findall("intent-filter"):
            if any(c.get(ANDROID_XML + "name") == "android.intent.category.LAUNCHER"
                   for c in intent.findall("category")):
                require(all(node.get(ANDROID_XML + "label", label) == label for node in (component, intent)),
                        "Android launcher overrides the production application label.")
    if label.startswith("@"):
        resource = label[1:].rsplit(":", 1)[-1]
        dump = bundletool("dump", "resources", f"--resource={resource}", "--values", artifact=artifact)
        values = re.findall(r" - \[([^\]]+)\] (.*)$", dump, re.MULTILINE)
        require("(default) - " in dump and values and
                all(kind == "STR" and json.loads(value) == DISPLAY_NAME for kind, value in values),
                "AAB default or localized label differs from the approved short name.")
    else:
        require(label == DISPLAY_NAME, "AAB label differs from the approved short name.")
    require("PAGE_ALIGNMENT_16K" in bundletool("dump", "config", artifact=artifact),
            "AAB does not request 16 KB ZIP alignment from bundletool.")
    with zipfile.ZipFile(artifact) as bundle:
        libraries = check_elf_alignment(bundle)

    signature = output("jarsigner", "-J-Duser.language=en", "-J-Duser.country=US",
                       "-verify", "-strict", str(artifact), accepted=(0, 4))
    require("jar verified" in signature.lower(), "AAB JAR signature verification failed.")
    certs = output("keytool", "-J-Duser.language=en", "-J-Duser.country=US",
                   "-printcert", "-jarfile", artifact)
    hashes = re.findall(r"^\s*SHA256:\s*([0-9A-F:]+)\s*$", certs, re.MULTILINE)
    require(len(hashes) == 1 and fingerprint(hashes[0]) == UPLOAD_SHA256,
            "AAB signer differs from the approved Play upload signer.")
    return {"firebaseAppId": ANDROID_APP, "signerSha256": UPLOAD_SHA256,
            "appCheck": "playIntegrity", "aligned64BitLibraries": libraries}


def check_ios_entitlements(entitlements, *, profile=False):
    attest = entitlements.get(ATTEST)
    production = attest == "production" or (profile and isinstance(attest, list) and "production" in attest)
    require(entitlements.get("application-identifier") == f"{IOS_TEAM}.{PACKAGE}"
            and entitlements.get("com.apple.developer.team-identifier") == IOS_TEAM
            and production and not entitlements.get("get-task-allow"),
            "iOS signing requires production App Attest and the approved team and app identity.")


def check_ios_profile(path, signer):
    profile = plistlib.loads(run("security", "cms", "-D", "-i", path).stdout)
    check_ios_entitlements(profile["Entitlements"], profile=True)
    require(IOS_TEAM in profile["TeamIdentifier"] and profile.get("ProvisionedDevices") is None
            and not profile.get("ProvisionsAllDevices"), "An App Store distribution profile is required.")
    expiry = profile["ExpirationDate"]
    require((expiry if expiry.tzinfo else expiry.replace(tzinfo=timezone.utc)) > datetime.now(timezone.utc),
            "The production App Store profile has expired.")
    require(profile["Name"] == setting("PROD_IOS_PROFILE_NAME"), "Provisioning profile name differs.")
    matches = [cert for cert in profile["DeveloperCertificates"]
               if hashlib.sha256(cert).hexdigest().upper() == signer]
    require(len(matches) == 1, "The profile does not include the approved Apple Distribution certificate.")
    return matches[0]


def check_ios_signing():
    require(sys.platform == "darwin", "iOS signing preflight requires the signing Mac.")
    signer = fingerprint(setting("PROD_IOS_SIGNER_SHA256"))
    profile = Path(setting("PROD_IOS_PROFILE_PATH")).resolve(strict=True)
    cert = check_ios_profile(profile, signer)
    # security find-identity identifies certificate/private-key pairs by the certificate SHA-1.
    identity = hashlib.sha1(cert).hexdigest().upper()
    installed = output("security", "find-identity", "-v", "-p", "codesigning")
    require(re.search(rf'^\s*\d+\) {identity} "Apple Distribution:', installed, re.MULTILINE),
            "The approved Apple Distribution certificate and private key are not available in the keychain.")
    print(f"Apple Distribution identity and production profile verified for {IOS_TEAM}.{PACKAGE}.")


def verify_ios(artifact, version, number, sha, transport, root):
    expected_signer = fingerprint(setting("PROD_IOS_SIGNER_SHA256"))
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        run("ditto", "-x", "-k", artifact, folder)
        apps = list((folder / "Payload").glob("*.app"))
        require(len(apps) == 1, "IPA must have one main app.")
        app = apps[0]
        info = plistlib.loads((app / "Info.plist").read_bytes())
        require(info.get("CFBundleIdentifier") == PACKAGE and info.get("CFBundleDisplayName") == DISPLAY_NAME
                and info.get("CFBundleShortVersionString") == version and info.get("CFBundleVersion") == number,
                "IPA bundle, display name or version differs.")
        for strings in app.glob("*.lproj/InfoPlist.strings"):
            localized = plistlib.loads(run("plutil", "-convert", "xml1", "-o", "-", strings).stdout)
            require(localized.get("CFBundleDisplayName", DISPLAY_NAME) == DISPLAY_NAME,
                    f"IPA overrides the approved short name in {strings.parent.name}.")
        sdk = re.fullmatch(r"iphoneos(\d+)(?:\.\d+)*", info.get("DTSDKName", ""))
        require(sdk and int(sdk[1]) >= 26 and info.get("MinimumOSVersion") == "16.0",
                "IPA uses an unexpected iOS SDK or deployment target.")
        validate_ios_firebase(plistlib.loads((app / "GoogleService-Info.plist").read_bytes()))
        require(plistlib.loads((app / "MobileProduction.plist").read_bytes()) == {
            "configuration": "Release-production", "transport": transport,
            **({"contentReleaseV1Root": root} if root else {}),
            "appCheck": "appAttestWithDeviceCheckFallback", "sourceSha": sha,
        }, "IPA is missing the expected release configuration.")
        run("codesign", "--verify", "--deep", "--strict", app)
        details = run("codesign", "-dv", "--verbose=4", app).stderr.decode()
        require(f"TeamIdentifier={IOS_TEAM}" in details.splitlines()
                and any(line.startswith("Authority=Apple Distribution:") for line in details.splitlines()),
                "IPA is not signed with the approved Apple Distribution team.")
        run("codesign", "-d", "--extract-certificates", app, cwd=folder)
        require(digest(folder / "codesign0").upper() == expected_signer, "IPA signer fingerprint differs.")
        entitlements = plistlib.loads(run("codesign", "-d", "--entitlements", "-", "--xml", app).stdout)
        check_ios_entitlements(entitlements)
        check_ios_profile(app / "embedded.mobileprovision", expected_signer)
    return {"firebaseAppId": IOS_APP, "signerSha256": expected_signer,
            "appCheck": "appAttestWithDeviceCheckFallback"}


def check_checkout(stage, *, allow_registrants=False):
    exclude = [f":(exclude){path}" for path in PLUGIN_REGISTRANTS] if allow_registrants else []
    status = output("git", "-c", "core.quotePath=true", "status",
                    "--porcelain=v1", "--untracked-files=all", "--", ".", *exclude)
    if status:
        raise ValueError(f"{stage} changed the release checkout (Git status and paths only):\n{status}")


def build(args):
    require(output("git", "rev-parse", "HEAD") == args.sha, "HEAD differs from the approved SHA.")
    check_checkout("Build preflight")
    require(not args.out.exists(), "Use a new output directory for this build.")
    expected_flutter = re.search(r'^  flutter: ">=([0-9.]+) ', (ROOT / "pubspec.yaml").read_text(), re.M)[1]
    require(json.loads(output("flutter", "--version", "--machine"))["frameworkVersion"] == expected_flutter,
            f"Production uses Flutter {expected_flutter}.")
    flags = ["--release", "--flavor", args.flavor, "--target", "lib/main.dart",
             "--build-name", args.version, "--build-number", args.build_number,
             *content_defines(args.platform, args.transport, args.content_release_v1_root), "--no-pub"]
    env = dict(os.environ, MYBREV_RELEASE_SHA=args.sha)
    if args.platform == "android":
        for name in ("PROD_ANDROID_KEYSTORE_PATH", "PROD_ANDROID_KEYSTORE_PASSWORD",
                     "PROD_ANDROID_KEY_ALIAS", "PROD_ANDROID_KEY_PASSWORD"):
            setting(name)
        require(Path(setting("BUNDLETOOL_JAR")).is_file(), "BUNDLETOOL_JAR must point to a local jar.")
        env["MYBREV_ANDROID_STORE_FLAVORS"] = "1"
        command = ["appbundle", *flags]
        artifact = ROOT / "build/app/outputs/bundle/productionRelease/app-production-release.aab"
    else:
        require(sys.platform == "darwin", "iOS production requires macOS and Xcode.")
        xcode = re.match(r"Xcode (\d+)", output("xcodebuild", "-version"))
        sdk = output("xcrun", "--sdk", "iphoneos", "--show-sdk-version")
        require(xcode and int(xcode[1]) >= 26 and int(sdk.split(".")[0]) >= 26,
                "App Store production requires Xcode 26+ and the iOS 26+ SDK.")
        check_ios_signing()
        export = Path(setting("PROD_IOS_EXPORT_OPTIONS")).resolve(strict=True)
        options = plistlib.loads(export.read_bytes())
        require(options.get("method") == "app-store-connect" and options.get("destination", "export") == "export"
                and options.get("signingStyle") == "manual" and options.get("teamID") == IOS_TEAM
                and options.get("provisioningProfiles", {}).get(PACKAGE) == setting("PROD_IOS_PROFILE_NAME")
                and options.get("signingCertificate") == "Apple Distribution",
                "ExportOptions must select local App Store export with the approved manual signing profile.")
        if env.get("PROD_IOS_SIGNING_XCCONFIG"):
            env["XCODE_XCCONFIG_FILE"] = str(Path(env["PROD_IOS_SIGNING_XCCONFIG"]).resolve(strict=True))
        command = ["ipa", *flags, "--export-options-plist", export]
        ipa_folder = ROOT / "build/ios/ipa"
        previous = {path: path.stat().st_mtime_ns for path in ipa_folder.glob("*.ipa")}

    run("flutter", "pub", "get", "--enforce-lockfile", capture=False)
    check_checkout("Locked pub get", allow_registrants=True)
    if args.platform == "android":
        # Flutter regenerates release-mode plugin registration only with pub enabled.
        # Configure without producing an APK before the locked --no-pub AAB build.
        run("flutter", "build", "apk", "--config-only",
            *[flag for flag in flags if flag != "--no-pub"], capture=False, env=env)
        check_checkout("Flutter release configuration", allow_registrants=True)
    run("flutter", "build", *command, capture=False, env=env)
    if args.platform == "ios":
        candidates = [path for path in ipa_folder.glob("*.ipa") if path.stat().st_mtime_ns != previous.get(path)]
        require(len(candidates) == 1, "Expected exactly one newly exported IPA.")
        artifact = candidates[0]
    require(artifact.is_file(), "Flutter did not generate the expected store artifact.")
    check_checkout("Flutter build", allow_registrants=True)
    return artifact


def release(args):
    require(re.fullmatch(r"[0-9a-f]{40}", args.sha), "Approved SHA must be a full lowercase Git SHA.")
    require(DESTINATIONS[args.platform] == args.destination
            or (args.platform == "android" and args.destination == "play-production" and args.transport == "release-v1"),
            "Destination does not match the platform.")
    require(valid_version(args.version, args.build_number, args.platform), "Invalid version or build number.")
    content_defines(args.platform, args.transport, args.content_release_v1_root)
    artifact = build(args) if args.command == "build" else args.artifact.resolve(strict=True)
    inputs = (artifact, args.version, args.build_number, args.sha)
    if args.platform == "android":
        evidence = verify_android(*inputs, args.transport, args.content_release_v1_root)
    else:
        evidence = verify_ios(*inputs, args.transport, args.content_release_v1_root)
    report = {
        "approvedSourceSha": args.sha,
        "flavor": args.flavor,
        "releaseConfiguration": "productionRelease" if args.platform == "android" else "Release-production",
        "destination": args.destination,
        "version": args.version,
        "buildNumber": args.build_number,
        "transport": args.transport,
        **({"contentReleaseV1Root": args.content_release_v1_root} if args.content_release_v1_root else {}),
        "package": PACKAGE,
        "artifactSha256": digest(artifact),
        "displayName": DISPLAY_NAME,
        **evidence,
    }
    if args.command == "build":
        args.out.mkdir(parents=True, exist_ok=False)
        shutil.copyfile(artifact, args.out / artifact.name)
        (args.out / "release-evidence.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("stage-ios").add_argument("directory", type=Path)
    commands.add_parser("check-ios-signing")
    commands.add_parser("build-codemagic-ios")
    commands.add_parser("generate-android-upload").add_argument("directory", type=Path)
    for command in ("build", "verify"):
        sub = commands.add_parser(command)
        sub.add_argument("platform", choices=DESTINATIONS)
        sub.add_argument("--sha", required=True)
        sub.add_argument("--flavor", required=True, choices=["production"])
        sub.add_argument("--version", required=True)
        sub.add_argument("--build-number", required=True)
        sub.add_argument("--transport", default="legacy", choices=["legacy", "release-v1"])
        sub.add_argument("--content-release-v1-root", default="")
        sub.add_argument("--destination", required=True, choices=[*DESTINATIONS.values(), "play-production"])
        sub.add_argument("--artifact" if command == "verify" else "--out", required=True, type=Path)
    args = parser.parse_args()
    if args.command == "stage-ios":
        stage_ios(args.directory)
    elif args.command == "check-ios-signing":
        check_ios_signing()
    elif args.command == "build-codemagic-ios":
        build_codemagic_ios()
    elif args.command == "generate-android-upload":
        generate_android_upload(args.directory)
    else:
        release(args)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, EOFError, KeyError, struct.error, ET.ParseError, zipfile.BadZipFile) as error:
        sys.exit(f"Production release: {error}")
