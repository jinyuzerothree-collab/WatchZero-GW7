#!/usr/bin/env python3
"""WatchZero（零界）跨平台模块打包脚本 — by 雪糕 OVo."""

import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import zipfile

EXPECTED_UP_SHA = "cafa6da9087834fcb9830ca5976be8f7a4a0455a1b5c6144158df63dca59dd81"
TEXT_EXTS = (".sh", ".prop")
TEXT_NAMES = ("update-binary", "updater-script")
FIXED_ZIP_TIME = (2026, 12, 19, 12, 0, 0)


def normalize_and_check_scripts(src_dir: str) -> None:
    sh_bin = shutil.which("sh")
    for root, _, files in os.walk(src_dir):
        for fn in sorted(files):
            path = os.path.join(root, fn)
            is_text = fn.endswith(TEXT_EXTS) or fn in TEXT_NAMES
            if is_text:
                with open(path, "rb") as f:
                    data = f.read()
                fixed = data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
                if fixed != data:
                    with open(path, "wb") as f:
                        f.write(fixed)
                if b"\r" in fixed:
                    raise RuntimeError(f"CR line ending remained in {path}")
            if fn.endswith(".sh") and sh_bin:
                res = subprocess.run([sh_bin, "-n", path], capture_output=True, text=True)
                if res.returncode != 0:
                    raise RuntimeError(f"sh -n failed for {path}:\n{res.stderr}")


def build_zip(src_dir: str, out_zip: str, payload_path: str | None) -> None:
    if not os.path.isdir(src_dir):
        raise FileNotFoundError(f"Source directory not found: {src_dir}")

    normalize_and_check_scripts(src_dir)

    payload_bytes = None
    if payload_path:
        if not os.path.isfile(payload_path):
            raise FileNotFoundError(f"Payload file not found: {payload_path}")
        with open(payload_path, "rb") as f:
            payload_bytes = f.read()
        payload_sha = hashlib.sha256(payload_bytes).hexdigest()
        if payload_sha != EXPECTED_UP_SHA:
            raise RuntimeError(
                f"Payload SHA-256 mismatch!\n"
                f"  expected: {EXPECTED_UP_SHA}\n"
                f"  actual:   {payload_sha}"
            )
        print(f"PAYLOAD SHA256 OK: {payload_sha}")

    out_dir = os.path.dirname(os.path.abspath(out_zip))
    os.makedirs(out_dir, exist_ok=True)

    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for root, dirs, files in os.walk(src_dir):
            dirs.sort()
            for fn in sorted(files):
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, src_dir).replace(os.sep, "/")
                zi = zipfile.ZipInfo(rel)
                zi.date_time = FIXED_ZIP_TIME
                zi.compress_type = zipfile.ZIP_DEFLATED
                mode = 0o755 if (fn.endswith(".sh") or fn == "update-binary") else 0o644
                zi.external_attr = (0o100000 | mode) << 16
                with open(full, "rb") as f:
                    zf.writestr(zi, f.read())

        if payload_bytes is not None:
            zi_payload = zipfile.ZipInfo("payload/up_param_nowarn_logo.bin")
            zi_payload.date_time = FIXED_ZIP_TIME
            zi_payload.compress_type = zipfile.ZIP_DEFLATED
            zi_payload.external_attr = (0o100000 | 0o644) << 16
            zf.writestr(zi_payload, payload_bytes)

    with open(out_zip, "rb") as f:
        blob = f.read()
    zip_sha = hashlib.sha256(blob).hexdigest()

    print(f"BUILT: {out_zip} ({len(blob)} bytes)")
    print(f"ZIP_SHA256: {zip_sha}")
    print("ENTRIES:")
    with zipfile.ZipFile(out_zip, "r") as zf:
        infos = zf.infolist()
        for info in infos:
            print(f"  {info.filename:48s} {info.file_size:8d} B")
        print(f"TOTAL_ENTRIES: {len(infos)}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Build WatchZero（零界）KSU/Magisk module zip")
    parser.add_argument("--src", default="module_src", help="Module source directory")
    parser.add_argument("--payload", default=None, help="Optional up_param_nowarn_logo.bin payload path")
    parser.add_argument("--output", default="dist/WatchZero-GW7-v1.1.zip", help="Output zip path")
    args = parser.parse_args()
    build_zip(args.src, args.output, args.payload)
    return 0


if __name__ == "__main__":
    sys.exit(main())
