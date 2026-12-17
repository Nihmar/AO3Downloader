from __future__ import annotations

from pathlib import Path

from ao3downloader.config import default_data_dir


def test_default_data_dir_windows(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr("ao3downloader.config._IS_WINDOWS", True)
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path))
    assert default_data_dir() == tmp_path / "ao3downloader"


def test_default_data_dir_windows_without_localappdata(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr("ao3downloader.config._IS_WINDOWS", True)
    monkeypatch.delenv("LOCALAPPDATA", raising=False)
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: tmp_path))
    assert default_data_dir() == tmp_path / "AppData" / "Local" / "ao3downloader"


def test_default_data_dir_xdg(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr("ao3downloader.config._IS_WINDOWS", False)
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path / "xdg"))
    assert default_data_dir() == tmp_path / "xdg" / "ao3downloader"


def test_default_data_dir_unix_fallback(monkeypatch, tmp_path: Path) -> None:
    monkeypatch.setattr("ao3downloader.config._IS_WINDOWS", False)
    monkeypatch.delenv("XDG_DATA_HOME", raising=False)
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: tmp_path))
    assert default_data_dir() == tmp_path / ".local" / "share" / "ao3downloader"
