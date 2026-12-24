#!/usr/bin/env python3
"""Prepare the staging client config and Android App Links association."""
import argparse
import json
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[1]
APPLICATION_ID = "com.example.absensi_flutter.staging"
ANDROID_CONFIG = ROOT / "android/app/src/staging/google-services.json"
ASSET_LINKS = ROOT / "hosting/.well-known/assetlinks.json"
PRODUCTION_CONFIG = ROOT / "android/app/google-services.json"


def stage_project(value):
    production = json.loads(PRODUCTION_CONFIG.read_text())["project_info"]["project_id"]
    if not re.fullmatch(r"[a-z][a-z0-9-]{4,29}", value) or value in {
        production,
        "demo-absensi",
    }:
        raise argparse.ArgumentTypeError("Gunakan ID proyek Firebase staging yang terpisah.")
    return value


def stage_config(args, parser):
    try:
        config = json.loads(args.config.read_text())
        packages = {
            client["client_info"]["android_client_info"]["package_name"]
            for client in config["client"]
        }
        valid = config["project_info"]["project_id"] == args.project and APPLICATION_ID in packages
    except (OSError, ValueError, KeyError, TypeError):
        valid = False
    if not valid:
        parser.error(f"JSON harus berasal dari proyek staging untuk aplikasi {APPLICATION_ID}.")
    ANDROID_CONFIG.parent.mkdir(parents=True, exist_ok=True)
    if ANDROID_CONFIG.resolve() != args.config.resolve():
        shutil.copyfile(args.config, ANDROID_CONFIG)
    print(f"Konfigurasi Android staging dipasang untuk {args.project}.")


def stage_links(args, parser):
    fingerprints = [value.upper() for value in args.sha256]
    if any(not re.fullmatch(r"(?:[0-9A-F]{2}:){31}[0-9A-F]{2}", value) for value in fingerprints):
        parser.error("SHA-256 harus memakai 32 oktet heksadesimal yang dipisahkan titik dua.")
    if not ANDROID_CONFIG.exists():
        parser.error("Siapkan konfigurasi Android staging dahulu.")
    config = json.loads(ANDROID_CONFIG.read_text())
    if config["project_info"]["project_id"] != args.project:
        parser.error("Proyek berbeda dari konfigurasi Android staging.")
    payload = [{
        "relation": ["delegate_permission/common.handle_all_urls"],
        "target": {
            "namespace": "android_app",
            "package_name": APPLICATION_ID,
            "sha256_cert_fingerprints": sorted(set(fingerprints)),
        },
    }]
    ASSET_LINKS.parent.mkdir(parents=True, exist_ok=True)
    ASSET_LINKS.write_text(json.dumps(payload, indent=2) + "\n")
    print(f"Siap dipublikasikan pada https://{args.project}.web.app/.well-known/assetlinks.json")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    config = commands.add_parser("config")
    config.add_argument("project", type=stage_project)
    config.add_argument("config", type=Path)
    links = commands.add_parser("links")
    links.add_argument("project", type=stage_project)
    links.add_argument("sha256", nargs="+")
    args = parser.parse_args()
    if args.command == "config":
        stage_config(args, parser)
    else:
        stage_links(args, parser)


if __name__ == "__main__":
    main()
