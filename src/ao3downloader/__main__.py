from __future__ import annotations

import logging
import shutil
import socket
import subprocess

import uvicorn

from .app import create_app
from .config import Settings


def _detect_tailscale_ip() -> str | None:
    exe = shutil.which("tailscale")
    if not exe:
        return None
    try:
        output = subprocess.run(
            [exe, "ip", "-4"], capture_output=True, text=True, timeout=2, check=False
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return None
    return output.splitlines()[0].strip() if output else None


def _detect_lan_ip() -> str | None:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("192.0.2.1", 80))
            ip = sock.getsockname()[0]
    except OSError:
        return None
    return ip if ip and not ip.startswith("127.") else None


def _print_urls(settings: Settings) -> None:
    port = settings.port
    if settings.host in {"0.0.0.0", "::", ""}:
        print(f"AO3Downloader listening on all interfaces (port {port})", flush=True)
        print(f"  Local:     http://127.0.0.1:{port}", flush=True)
        tailscale_ip = _detect_tailscale_ip()
        if tailscale_ip:
            print(f"  Tailscale: http://{tailscale_ip}:{port}", flush=True)
        lan_ip = _detect_lan_ip()
        if lan_ip and lan_ip != tailscale_ip:
            print(f"  LAN:       http://{lan_ip}:{port}", flush=True)
        print(
            "Open the Tailscale/LAN URL from your phone (Tailscale must be connected).", flush=True
        )
    else:
        print(f"AO3Downloader listening on http://{settings.host}:{port}", flush=True)


def main() -> None:
    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s"
    )
    settings = Settings.from_env()
    app = create_app(settings)
    _print_urls(settings)
    print(f"Data directory: {settings.data_dir}", flush=True)
    print(
        f"Workers: {settings.job_workers} parallel jobs × {settings.concurrency} works/job · "
        f"{settings.min_interval}s between AO3 requests",
        flush=True,
    )
    uvicorn.run(app, host=settings.host, port=settings.port, log_level="info")


if __name__ == "__main__":
    main()
