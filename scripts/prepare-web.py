"""Build the SQLite worker from the app's locked Dart packages and verify its WASM."""

import hashlib
import json
import shutil
import subprocess
import tempfile
from pathlib import Path
from urllib.parse import urljoin, urlparse
from urllib.request import url2pathname, urlopen

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / ".dart_tool"
WEB = ROOT / "web"
SQLITE_VERSION = "3.3.2"
WASM_SHA256 = "cb6b6b3a6d6cd912ef3b95ab995714a4e91694aa9a9d1cd15542314fb44982d0"
WASM_URL = (
    "https://github.com/simolus3/sqlite3.dart/releases/download/"
    f"sqlite3-{SQLITE_VERSION}/sqlite3.wasm"
)


def packages(file):
    data = json.loads((TOOLS / file).read_text(encoding="utf-8"))
    return {entry["name"]: entry for entry in data["packages"]}


def main():
    graph = packages("package_graph.json")
    if graph["sqlite3"]["version"] != SQLITE_VERSION:
        raise SystemExit("Review sqlite3.wasm and its SHA-256 before changing sqlite3.")
    config = TOOLS / "package_config.json"
    source = packages(config.name)["sqflite_common_ffi_web"]["rootUri"]
    uri = urlparse(urljoin(config.as_uri(), source))
    if uri.scheme != "file":
        raise SystemExit("Expected a local Pub cache for the SQLite worker.")
    worker = Path(url2pathname(uri.path)) / "web" / "sqflite_sw.dart"
    dart = shutil.which("dart")
    if not dart or not worker.is_file():
        raise SystemExit("Install Flutter and run flutter pub get --enforce-lockfile.")

    # Use the application's package graph. The generic setup tool installs its own
    # build tools and defaults to a different SQLite version.
    wasm = WEB / "sqlite3.wasm"
    data = wasm.read_bytes() if wasm.exists() else b""
    if hashlib.sha256(data).hexdigest() != WASM_SHA256:
        with urlopen(WASM_URL, timeout=90) as response:
            data = response.read()
    if hashlib.sha256(data).hexdigest() != WASM_SHA256:
        raise SystemExit("Unexpected sqlite3.wasm SHA-256.")

    # Do not publish compiler intermediates or machine-specific source paths.
    with tempfile.TemporaryDirectory(dir=TOOLS) as build:
        js = Path(build) / "sqflite_sw.js"
        subprocess.run(
            [
                dart, "compile", "js", "-O2", "--no-source-maps",
                f"--packages={config}", str(worker), "-o", str(js),
            ],
            cwd=ROOT,
            check=True,
        )
        shutil.copyfile(js, WEB / js.name)
        wasm.write_bytes(data)
    print(f"Prepared SQLite {SQLITE_VERSION} for the web build.")


if __name__ == "__main__":
    main()
