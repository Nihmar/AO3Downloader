"""Build a standalone AO3Downloader server executable and release archive.

Runs on Linux and Windows, producing:
  dist/server/ao3downloader-server-<version>-<platform>.tar.gz  (Linux)
  dist/server/ao3downloader-server-<version>-<platform>.zip     (Windows)
plus a matching .sha256 file and an unpacked binary in dist/server/staging
used by the CI smoke test.
"""

from __future__ import annotations

import hashlib
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENTRY = ROOT / "packaging" / "ao3downloader_entry.py"
STATIC_DIR = ROOT / "src" / "ao3downloader" / "static"
LANGUAGES_FILE = ROOT / "src" / "ao3downloader" / "ao3" / "languages.json"


def read_version() -> str:
    with (ROOT / "pyproject.toml").open("rb") as handle:
        return tomllib.load(handle)["project"]["version"]


def platform_id() -> tuple[str, str]:
    machine = platform.machine().lower()
    if machine in {"x86_64", "amd64"}:
        arch = "x64"
    elif machine in {"aarch64", "arm64"}:
        arch = "arm64"
    else:
        arch = machine or "unknown"

    if sys.platform.startswith("linux"):
        return f"linux-{arch}", ""
    if sys.platform == "win32":
        return f"windows-{arch}", ".exe"
    raise SystemExit(f"Unsupported build platform: {sys.platform}")


def run_pyinstaller(tmp_dir: Path, exe_suffix: str) -> Path:
    dist_dir = tmp_dir / "dist"
    work_dir = tmp_dir / "work"
    spec_dir = tmp_dir / "spec"

    command = [
        sys.executable,
        "-m",
        "PyInstaller",
        "--noconfirm",
        "--clean",
        "--onefile",
        "--name",
        "ao3downloader",
        "--distpath",
        str(dist_dir),
        "--workpath",
        str(work_dir),
        "--specpath",
        str(spec_dir),
        "--collect-all",
        "curl_cffi",
        "--collect-all",
        "uvicorn",
        "--add-data",
        f"{STATIC_DIR}{os.pathsep}ao3downloader/static",
        "--add-data",
        f"{LANGUAGES_FILE}{os.pathsep}ao3downloader/ao3",
        str(ENTRY),
    ]
    try:
        import importlib.util

        if importlib.util.find_spec("certifi") is not None:
            command[6:6] = ["--collect-all", "certifi"]
    except ModuleNotFoundError:
        pass

    print("Running:", " ".join(command), flush=True)
    subprocess.run(command, check=True, cwd=ROOT)
    return dist_dir / f"ao3downloader{exe_suffix}"


def make_archive(stage_dir: Path, archive_path: Path) -> None:
    if archive_path.name.endswith(".tar.gz"):
        with tarfile.open(archive_path, "w:gz") as archive:
            archive.add(stage_dir, arcname=stage_dir.name, recursive=True)
    else:
        with zipfile.ZipFile(archive_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(stage_dir.rglob("*")):
                if path.is_file():
                    relative = path.relative_to(stage_dir).as_posix()
                    archive.write(path, arcname=f"{stage_dir.name}/{relative}")
    digest = hashlib.sha256(archive_path.read_bytes()).hexdigest()
    archive_path.with_name(archive_path.name + ".sha256").write_text(
        f"{digest}  {archive_path.name}\n", encoding="utf-8"
    )


def main() -> None:
    version = read_version()
    plat, exe_suffix = platform_id()
    out_dir = ROOT / "dist" / "server"
    stage_root = out_dir / "staging"
    if stage_root.exists():
        shutil.rmtree(stage_root)
    stage_dir = stage_root / f"ao3downloader-server-{version}"
    stage_dir.mkdir(parents=True)

    with tempfile.TemporaryDirectory(prefix="ao3downloader-pyinstaller-") as tmp:
        binary = run_pyinstaller(Path(tmp), exe_suffix)
        shutil.copy2(binary, stage_dir / f"ao3downloader{exe_suffix}")

    for extra in ("README.md", "ACCEPTABLE_USE.md", "LICENSE"):
        source = ROOT / extra
        if source.exists():
            shutil.copy2(source, stage_dir / extra)

    archive_suffix = ".zip" if sys.platform == "win32" else ".tar.gz"
    archive_name = f"ao3downloader-server-{version}-{plat}{archive_suffix}"
    archive_path = out_dir / archive_name
    make_archive(stage_dir, archive_path)

    print(f"Version: {version}")
    print(f"Platform: {plat}")
    print(f"Executable: {stage_dir / f'ao3downloader{exe_suffix}'}")
    print(f"Archive: {archive_path}")
    print(f"Checksum: {archive_path}.sha256")


if __name__ == "__main__":
    main()
