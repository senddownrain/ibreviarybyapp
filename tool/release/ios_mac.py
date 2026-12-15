#!/usr/bin/env python3
"""Интерактивная локальная сборка для App Store Connect."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import sys
import uuid

sys.dont_write_bytecode = True  # Keep the release checkout clean.
import mobile_production as prod


def local_file(label):
    path = Path(input(label).strip().strip('"').strip("'")).expanduser().resolve(strict=True)
    prod.require(path.is_file(), f"Ожидался файл: {path}")
    return path


def main():
    prod.require(sys.platform == "darwin" and sys.version_info >= (3, 11),
                 "Запустите на Mac с Python 3.11 или новее.")
    prod.check_checkout("Проверка рабочей копии")
    sha = prod.output("git", "rev-parse", "HEAD")
    approved = input(f"Текущий HEAD {sha}\nВведите согласованный полный SHA: ").strip()
    prod.require(approved == sha, "SHA отличается от согласованного.")
    version = input("Версия [5.0.0]: ").strip() or "5.0.0"
    number = input("Новый номер сборки из согласования с владельцем: ").strip()
    prod.require(prod.valid_version(version, number, "ios"), "Проверьте версию и номер сборки.")
    firebase = local_file("Полный путь к production GoogleService-Info.plist: ").read_bytes()
    prod.validate_ios_firebase(plistlib.loads(firebase))
    profile_path = local_file("Полный путь к App Store .mobileprovision: ")
    profile = plistlib.loads(prod.run("security", "cms", "-D", "-i", profile_path).stdout)
    certs = profile["DeveloperCertificates"]
    prod.require(len(certs) == 1, "Нужен App Store Connect профиль с одним Distribution сертификатом.")
    signer = hashlib.sha256(certs[0]).hexdigest().upper()
    os.environ.update(PROD_IOS_PROFILE_PATH=str(profile_path), PROD_IOS_PROFILE_NAME=profile["Name"],
                      PROD_IOS_SIGNER_SHA256=signer)
    prod.check_ios_signing()
    print(f"Профиль {profile['Name']}\nSHA-256 сертификата {signer}")
    out = prod.ROOT / "build" / f"production-ios-{version}-{number}-{sha[:8]}"
    prod.require(not out.exists(), f"Каталог результата уже существует: {out}")
    prod.require(input("Сверьте сертификат с Keychain Access. Для сборки введите IPA: ").strip() == "IPA",
                 "Сборка отменена.")
    profiles = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    profiles.mkdir(parents=True, exist_ok=True)
    installed = profiles / f"{uuid.UUID(profile['UUID'])}.mobileprovision"
    if installed.exists():
        prod.require(installed.read_bytes() == profile_path.read_bytes(),
                     "В Xcode уже есть другой профиль с тем же UUID.")
    else:
        with installed.open("xb") as stream:
            stream.write(profile_path.read_bytes())
    args = argparse.Namespace(command="build", platform="ios", sha=sha, flavor="production",
                              version=version, build_number=number, destination=prod.DESTINATIONS["ios"],
                              transport="release-v1", content_release_v1_root=prod.V1_ROOT, out=out)
    prod.build_configured_ios(args, firebase)
    print(f"Проверенный IPA и release-evidence.json: {out}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, EOFError, plistlib.InvalidFileException) as error:
        sys.exit(f"Сборка остановлена: {error}")
