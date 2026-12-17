"""Smoke-test a built AO3Downloader server binary against its local HTTP API."""

from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import tempfile
import time
import tomllib
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def expected_version() -> str:
    with (ROOT / "pyproject.toml").open("rb") as handle:
        return tomllib.load(handle)["project"]["version"]


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def main() -> None:
    suffix = ".exe" if sys.platform == "win32" else ""
    if len(sys.argv) > 1:
        binary = Path(sys.argv[1]).resolve()
    else:
        binary = (
            ROOT
            / "dist"
            / "server"
            / "staging"
            / f"ao3downloader-server-{expected_version()}"
            / f"ao3downloader{suffix}"
        )
    if not binary.exists():
        raise SystemExit(f"Server binary not found: {binary}")

    port = free_port()
    with (
        tempfile.TemporaryDirectory(prefix="ao3downloader-smoke-") as data_dir,
        tempfile.TemporaryDirectory(prefix="ao3downloader-log-") as log_dir,
    ):
        log_path = Path(log_dir) / "server.log"
        env = os.environ.copy()
        env.update(
            {
                "AO3_DATA_DIR": data_dir,
                "AO3_HOST": "127.0.0.1",
                "AO3_PORT": str(port),
                "AO3_MIN_INTERVAL": "60",
                "AO3_JOB_WORKERS": "1",
                "AO3_CONCURRENCY": "1",
            }
        )
        with log_path.open("wb") as log_file:
            process = subprocess.Popen(
                [str(binary)],
                env=env,
                stdout=log_file,
                stderr=subprocess.STDOUT,
            )
            try:
                deadline = time.monotonic() + 60
                meta = None
                last_error: Exception | None = None
                while time.monotonic() < deadline:
                    if process.poll() is not None:
                        raise RuntimeError(f"Server exited early with code {process.returncode}")
                    try:
                        with urllib.request.urlopen(
                            f"http://127.0.0.1:{port}/api/meta", timeout=2
                        ) as response:
                            meta = json.load(response)
                        break
                    except Exception as exc:  # noqa: BLE001 - retry startup errors
                        last_error = exc
                        time.sleep(0.5)

                if meta is None:
                    raise RuntimeError(f"Server did not respond: {last_error}")
                version = expected_version()
                if meta.get("version") != version:
                    raise RuntimeError(
                        f"Unexpected version: {meta.get('version')!r} != {version!r}"
                    )
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=5) as response:
                    html = response.read().decode("utf-8", errors="replace")
                if "<title>" not in html.lower():
                    raise RuntimeError("Root page did not serve the web UI")
                print(f"Smoke test OK: version={version}, port={port}")
            except Exception:
                output = log_path.read_text(encoding="utf-8", errors="replace")
                print(output[-4000:], file=sys.stderr)
                raise
            finally:
                if sys.platform == "win32":
                    subprocess.run(
                        ["taskkill", "/PID", str(process.pid), "/T", "/F"],
                        capture_output=True,
                        check=False,
                    )
                else:
                    process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)


if __name__ == "__main__":
    main()
