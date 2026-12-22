"""Start an exact DEV build and retrieve its signed IPA from Codemagic."""
import base64
import json
import os
from pathlib import Path
import re
import shutil
import sys
import time
import urllib.error
import urllib.request

from dev_mobile import CONFIG, ios, verify_ipa


API = "https://codemagic.io/api/v3"
APP = "6b2289071e25e6360c84e984"
WORKFLOW = "ios-dev"


class TransientError(Exception):
    """The answer says nothing about the build itself."""


def api(path, body=None):
    request = urllib.request.Request(
        API + path,
        headers={"x-auth-token": os.environ["DEV_CODEMAGIC_API_TOKEN"],
                 "Content-Type": "application/json"},
        data=json.dumps(body).encode() if body is not None else None,
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)["data"]
    except urllib.error.HTTPError as error:
        if body is None and (error.code == 429 or error.code >= 500):
            raise TransientError(f"HTTP {error.code}") from None
        raise SystemExit(f"Codemagic API returned HTTP {error.code}") from None
    except (OSError, ValueError) as error:
        # Starting a build is never repeated: it may have been created.
        if body is None:
            raise TransientError(type(error).__name__) from None
        raise SystemExit("Codemagic did not confirm the new build. Check its build list before starting another") from None


def read_status(build_id, attempts=6, pause=20):
    """Read a build that already exists; one bad answer must not abandon it."""
    for attempt in range(1, attempts + 1):
        try:
            return api(f"/builds/{build_id}")
        except TransientError as error:
            print(f"Codemagic status unavailable ({error}), attempt {attempt} of {attempts}", flush=True)
            if attempt < attempts:
                time.sleep(pause)
    raise SystemExit(f"Codemagic build {build_id} exists, but its status is unavailable. Resume it, do not start another")


def build():
    sha = os.environ["GITHUB_SHA"]
    # A time-based number avoids reusing build numbers on retries.
    number = str(int(time.time()) - 1_700_000_000)
    firebase = (CONFIG / "GoogleService-Info.plist").read_bytes()
    ios(firebase)
    resume = os.environ.get("DEV_CODEMAGIC_RESUME_BUILD", "")
    if resume:
        parts = re.fullmatch(r"([a-f0-9]{24}):([a-f0-9]{40}):([1-9][0-9]{0,9})", resume)
        if parts is None:
            raise SystemExit("Expected Codemagic build ID, source SHA and build number")
        build_id, sha, number = parts.groups()
    else:
        result = api(f"/apps/{APP}/builds", {
            "workflow_id": WORKFLOW,
            "branch": "develop",
            "environment": {"variables": {
                "DEV_SOURCE_SHA": sha,
                "DEV_IOS_BUILD": number,
                "DEV_FIREBASE_PLIST_BASE64": base64.b64encode(firebase).decode(),
            }},
        })
        build_id = result["id"]
    if re.fullmatch(r"[a-f0-9]{24}", build_id) is None:
        raise SystemExit("Codemagic returned an invalid build ID")
    print(f"Codemagic build {build_id}, iOS build {number}", flush=True)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
        summary.write(f"Codemagic build ID: `{build_id}` · iOS build `{number}`\n")
    previous = None
    deadline = time.monotonic() + 75 * 60
    while time.monotonic() < deadline:
        status = read_status(build_id)
        state = status["status"]
        if state != previous:
            print(f"Codemagic status: {state}", flush=True)
            previous = state
        if state == "finished":
            break
        if state in {"failed", "canceled", "timeout", "skipped"}:
            raise SystemExit(f"Codemagic build {build_id} ended with {state}")
        time.sleep(25)
    else:
        raise SystemExit(f"Timed out waiting for Codemagic build {build_id}")
    if (status["app_id"] != APP or status["workflow"]["id"] != WORKFLOW
            or status["branch"] != "develop" or status["commit"]["hash"] != sha):
        raise SystemExit("Unexpected source or workflow for the Codemagic build")
    (artifact,) = [a for a in status["artifacts"] if a["type"] == "ipa"]
    if str(artifact["version_code"]) != number:
        raise SystemExit("Unexpected build number for the Codemagic IPA")
    out = Path("dev-ios")
    out.mkdir(exist_ok=True)
    ipa = out / "MyBrevTest.ipa"
    try:
        with urllib.request.urlopen(artifact["short_lived_download_url"], timeout=180) as response, ipa.open("wb") as file:
            shutil.copyfileobj(response, file)
    except (OSError, ValueError):
        raise SystemExit("Cannot download Codemagic IPA") from None
    verify_ipa(ipa, number)
    (out / "build-number.txt").write_text(number, encoding="utf-8")


if __name__ == "__main__":
    try:
        build()
    except (OSError, KeyError, TypeError, ValueError) as error:
        sys.exit(f"Codemagic build request or response failed: {type(error).__name__}")
