"""Offline verification for axon-releases templates, render.sh, npm/uvx shims, and MCP registries."""
from __future__ import annotations

import functools
import hashlib
import http.server
import json
import os
import platform
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import tomllib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def _host_triple() -> tuple[str, str, str]:
    sys_name = platform.system().lower()
    arch = platform.machine().lower()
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
    raise RuntimeError(f"Unsupported host: {sys_name}/{arch}")


def _build_mock_archive(release_dir: Path, triple: str, ext: str, bin_name: str, tamper: bool) -> None:
    folder = f"axon-{triple}"
    payload = Path(tempfile.mkdtemp()) / folder
    payload.mkdir(parents=True, exist_ok=True)
    script = payload / bin_name
    script.write_text("#!/bin/sh\necho MOCK_AXON_OK \"$@\"\n", encoding="utf-8")
    script.chmod(script.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    archive_path = release_dir / f"{folder}.{ext}"
    if ext == "tar.gz":
        with tarfile.open(archive_path, "w:gz") as tf:
            tf.add(payload, arcname=folder)
    else:
        with zipfile.ZipFile(archive_path, "w") as zf:
            zf.write(script, arcname=f"{folder}/{bin_name}")

    digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()
    if tamper:
        digest = "0" * 64
    (release_dir / "SHA256SUMS").write_text(
        f"{digest}  {archive_path.name}\n", encoding="utf-8"
    )
    shutil.rmtree(payload.parent, ignore_errors=True)


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        return


def test_render_sh() -> None:
    targets = [
        ("x86_64-unknown-linux-gnu", "tar.gz"),
        ("aarch64-unknown-linux-gnu", "tar.gz"),
        ("x86_64-apple-darwin", "tar.gz"),
        ("aarch64-apple-darwin", "tar.gz"),
        ("x86_64-pc-windows-msvc", "zip"),
    ]
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        sums = tmp_path / "SHA256SUMS"
        sums.write_text(
            "".join(f"{'a' * 64}  axon-{t}.{ext}\n" for t, ext in targets),
            encoding="utf-8",
        )
        out = tmp_path / "rendered"
        env = dict(
            os.environ,
            VERSION="5.3.0",
            REPO="guercheLE/axon-releases",
            HOMEPAGE="https://guerchele.github.io/axon-releases",
            TAG="v5.3.0",
            DATE="2026-11-28",
        )
        proc = subprocess.run(
            ["bash", str(ROOT / "dist/scripts/render.sh"), str(sums), str(out)],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )
        assert proc.returncode == 0, proc.stderr

        npm_pkg = json.loads((out / "npm/package.json").read_text(encoding="utf-8"))
        assert npm_pkg["version"] == "5.3.0"
        assert "guercheLE/axon-releases" in npm_pkg["repository"]["url"]

        pyproject = tomllib.loads((out / "pypi/pyproject.toml").read_text(encoding="utf-8"))
        assert pyproject["project"]["version"] == "5.3.0"
        assert "guercheLE/axon-releases" in pyproject["project"]["urls"]["Repository"]

        skill_text = (out / "skill/SKILL.md").read_text(encoding="utf-8")
        assert skill_text.startswith("---\nname: axon\ndescription:")

        server = json.loads((out / "registries/server.json").read_text(encoding="utf-8"))
        assert server["name"] == "io.github.guercheLE/axon"
        assert server["version"] == "5.3.0"

        copilot = json.loads((out / "registries/copilot-mcp-registry.json").read_text(encoding="utf-8"))
        assert copilot["version"] == "5.3.0"

        plugin = json.loads((out / "registries/claude-plugin.json").read_text(encoding="utf-8"))
        assert plugin["mcpServers"]["axon"]["args"] == ["serve"]
        for rel in plugin["skills"]:
            assert (out / "registries" / rel).is_file()


def test_shims_offline() -> None:
    triple, ext, bin_name = _host_triple()
    version = "5.3.0"
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        serve_root = tmp_path / "srv"
        good_dir = serve_root / f"v{version}"
        good_dir.mkdir(parents=True)
        _build_mock_archive(good_dir, triple, ext, bin_name, tamper=False)

        handler = functools.partial(_QuietHandler, directory=str(serve_root))
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base_url = f"http://127.0.0.1:{server.server_address[1]}"
        try:
            py_cache = tmp_path / "py_cache"
            env = dict(os.environ, AXON_RELEASE_BASE_URL=base_url, AXON_SHIM_CACHE=str(py_cache), AXON_VERSION=version)
            py_proc = subprocess.run(
                [sys.executable, str(ROOT / "dist/packaging/pypi/src/axon_cli_shim/cli.py"), "--version"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            assert py_proc.returncode == 0, py_proc.stderr
            assert "MOCK_AXON_OK --version" in py_proc.stdout

            if shutil.which("node"):
                js_cache = tmp_path / "js_cache"
                js_env = dict(env, AXON_SHIM_CACHE=str(js_cache))
                js_proc = subprocess.run(
                    ["node", str(ROOT / "dist/packaging/npm/bin/axon.js"), "--version"],
                    env=js_env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                assert js_proc.returncode == 0, js_proc.stderr
                assert "MOCK_AXON_OK --version" in js_proc.stdout

            _build_mock_archive(good_dir, triple, ext, bin_name, tamper=True)
            bad_py_cache = tmp_path / "bad_py_cache"
            bad_env = dict(env, AXON_SHIM_CACHE=str(bad_py_cache))
            bad_py = subprocess.run(
                [sys.executable, str(ROOT / "dist/packaging/pypi/src/axon_cli_shim/cli.py"), "--version"],
                env=bad_env,
                capture_output=True,
                text=True,
                check=False,
            )
            assert bad_py.returncode != 0
            assert not (bad_py_cache / triple / bin_name).exists()

            if shutil.which("node"):
                bad_js_cache = tmp_path / "bad_js_cache"
                bad_js_env = dict(env, AXON_SHIM_CACHE=str(bad_js_cache))
                bad_js = subprocess.run(
                    ["node", str(ROOT / "dist/packaging/npm/bin/axon.js"), "--version"],
                    env=bad_js_env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                assert bad_js.returncode != 0
                assert not (bad_js_cache / triple / bin_name).exists()
        finally:
            server.shutdown()


if __name__ == "__main__":
    test_render_sh()
    test_shims_offline()
    print("axon-releases packaging tests ok")
