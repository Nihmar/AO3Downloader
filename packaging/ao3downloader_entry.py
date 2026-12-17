"""PyInstaller entry point for the standalone AO3Downloader server.

Running ``src/ao3downloader/__main__.py`` directly as a script breaks relative
imports, so the frozen executable imports the package main function instead.
"""

from ao3downloader.__main__ import main

if __name__ == "__main__":
    main()
