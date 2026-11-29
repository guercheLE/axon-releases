from __future__ import annotations

import hashlib
import os
import platform
import shutil
import stat
import subprocess
import sys
import tarfile
import urllib.request
import zipfile
from pathlib import Path

VERSION = os.environ.get("AXON_VERSION", "5.4.1")
DEFAULT_BASE = "https://github.com/guercheLE/axon-releases/releases/download"


def target_triple(system: str | None = None, machine: str | None = None) -> tuple[str, str, str]:
    sys_name = (system or platform.system()).lower()
    arch = (machine or platform.machine()).lower()
    if sys_name == "darwin" and arch in ("arm64", "aarch64"):
        return ("aarch64-apple-darwin", "tar.gz", "axon")
    if sys_name == "darwin" and arch in ("x86_64", "amd64"):
        return ("x86_64-apple-darwin", "tar.gz", "axon")
    if sys_name == "linux" and arch in ("x86_64", "amd64"):
        return ("x86_64-unknown-linux-gnu", "tar.gz", "axon")
    if sys_name == "linux" and arch in ("arm64", "aarch64"):
        return ("aarch64-unknown-linux-gnu", "tar.gz", "axon")
    if sys_name == "windows" and arch in ("x86_64", "amd64"):
        return ("x86_64-pc-windows-msvc", "zip", "axon.exe")
    raise RuntimeError(f"Unsupported platform/arch: {sys_name}/{arch}")


def cache_dir() -> Path:
    override = os.environ.get("AXON_SHIM_CACHE")
    if override:
        return Path(override)
    return Path.home() / ".cache" / "axon-shim" / f"v{VERSION}"


def _fetch_bytes(url: str) -> bytes:
    with urllib.request.urlopen(url, timeout=30) as resp:  # noqa: S310
        if resp.status != 200:
            raise RuntimeError(f"HTTP {resp.status} fetching {url}")
        return resp.read()


def parse_checksum(manifest_text: str, filename: str) -> str:
    for raw_line in manifest_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) == 2:
            digest = parts[0].strip().lower()
            entry_name = Path(parts[1].lstrip("*").strip()).name
            if len(digest) == 64 and entry_name == filename:
                return digest
    raise RuntimeError(f"Checksum entry not found for {filename}")


def ensure_binary() -> Path:
    triple, ext, bin_name = target_triple()
    base_url = os.environ.get("AXON_RELEASE_BASE_URL", DEFAULT_BASE).rstrip("/")
    archive_name = f"axon-{triple}.{ext}"
    dest_dir = cache_dir() / triple
    bin_path = dest_dir / bin_name

    if bin_path.is_file():
        return bin_path

    dest_dir.mkdir(parents=True, exist_ok=True)
    sums_bytes = _fetch_bytes(f"{base_url}/v{VERSION}/SHA256SUMS")
    archive_bytes = _fetch_bytes(f"{base_url}/v{VERSION}/{archive_name}")

    expected = parse_checksum(sums_bytes.decode("utf-8"), archive_name)
    actual = hashlib.sha256(archive_bytes).hexdigest().lower()
    if actual != expected:
        shutil.rmtree(dest_dir, ignore_errors=True)
        raise RuntimeError(f"SHA-256 mismatch for {archive_name}: expected {expected}, got {actual}")

    tmp_archive = dest_dir / archive_name
    tmp_archive.write_bytes(archive_bytes)
    try:
        if ext == "tar.gz":
            with tarfile.open(tmp_archive, "r:gz") as tf:
                for member in tf.getmembers():
                    parts = Path(member.name).parts
                    if len(parts) <= 1:
                        continue
                    rel = Path(*parts[1:])
                    if rel.is_absolute() or ".." in rel.parts:
                        raise RuntimeError(f"Unsafe archive path: {member.name}")
                    if member.isfile():
                        target_file = dest_dir / rel
                        target_file.parent.mkdir(parents=True, exist_ok=True)
                        src = tf.extractfile(member)
                        if src is not None:
                            target_file.write_bytes(src.read())
        else:
            with zipfile.ZipFile(tmp_archive, "r") as zf:
                for info in zf.infolist():
                    if info.is_dir():
                        continue
                    parts = Path(info.filename).parts
                    rel = Path(*parts[1:]) if len(parts) > 1 else Path(info.filename)
                    target_file = dest_dir / rel
                    target_file.parent.mkdir(parents=True, exist_ok=True)
                    target_file.write_bytes(zf.read(info))
        if os.name != "nt" and bin_path.is_file():
            bin_path.chmod(bin_path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    except Exception:
        shutil.rmtree(dest_dir, ignore_errors=True)
        raise
    finally:
        if tmp_archive.exists():
            tmp_archive.unlink()

    if not bin_path.is_file():
        shutil.rmtree(dest_dir, ignore_errors=True)
        raise RuntimeError(f"Extracted archive missing expected binary {bin_name}")
    return bin_path


def main(argv: list[str] | None = None) -> int:
    try:
        binary = ensure_binary()
    except Exception as exc:  # noqa: BLE001
        sys.stderr.write(f"axon uvx shim error: {exc}\n")
        return 1
    args = argv if argv is not None else sys.argv[1:]
    proc = subprocess.run([str(binary), *args], check=False)
    return proc.returncode


if __name__ == "__main__":
    raise SystemExit(main())
