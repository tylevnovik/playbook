"""Produce a portable Windows release with its source and license inventory.

Python 3.11+ is a packaging tool only. Playbook runs as a single native EXE.
The inventory follows the GPUI Liquid Glass portable build convention.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import tomllib
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TARGET = "x86_64-pc-windows-msvc"
NAME = "Playbook-Native-Windows-x64"
LICENSE = re.compile(r"^(licen[cs]e|copying|copyright|notice|unlicense)", re.I)


def output(*args: str) -> str:
    return subprocess.check_output(args, cwd=ROOT, encoding="utf-8").strip()


def inventory() -> tuple[Path, list[dict]]:
    meta = json.loads(output("cargo", "metadata", "--locked", "--format-version", "1",
                             "--filter-platform", TARGET))
    tree = output("cargo", "tree", "--locked", "--target", TARGET, "-p", "playbook",
                  "--edges", "normal", "--prefix", "none", "--format", "{p}")
    pairs = {tuple(line.split()[:2]) for line in tree.splitlines() if line}
    items = [p for p in meta["packages"] if (p["name"], "v" + p["version"]) in pairs]
    if len(items) != len(pairs):
        raise RuntimeError("Some package sources are missing or ambiguous")
    desktop = [p for p in items if p["source"]]
    names = {p["name"] for p in desktop}
    if any("webview2" in name or "flutter" in name for name in names):
        raise RuntimeError("Unexpected browser or Flutter runtime dependency")
    commits = {p["source"] for p in desktop if p["name"] in
               ("gpui-liquid-glass", "gpui_renderer_d3d11")}
    if len(commits) != 1 or not {"gpui-liquid-glass", "gpui_renderer_d3d11"} <= names:
        raise RuntimeError("GPUI Liquid Glass and its renderer need the same revision")
    return Path(meta["target_directory"]), sorted(desktop, key=lambda p: (p["name"], p["version"]))


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8-sig").strip()


def notices(packages: list[dict], sysroot: Path) -> dict[str, bytes]:
    def crate(name: str) -> Path:
        return Path(next(p["manifest_path"] for p in packages if p["name"] == name)).parent

    glass = crate("gpui-liquid-glass")
    renderer = crate("gpui_renderer_d3d11")
    terms: dict[str, list[str]] = defaultdict(list)
    rows = ["Playbook for Windows", "", "Resolved Rust dependencies (normal edges, including macros)", ""]
    for p in packages:
        name, version = p["name"], p["version"]
        base = Path(p["manifest_path"]).parent
        label = f"{name} {version}"
        url = (f"https://crates.io/crates/{name}/{version}" if p["source"].startswith("registry+")
               else p["source"].removeprefix("git+"))
        rows.append(f"{label} | {p['license']} | {url}")
        texts = {f.name: read(f) for f in sorted(base.iterdir()) if f.is_file() and LICENSE.match(f.name)}
        if p["license_file"] and not texts:
            texts[p["license_file"]] = read(base / p["license_file"])
        if not texts and name in {"rust-i18n-macro", "rust-i18n-support"}:
            texts["workspace license"] = read(crate("rust-i18n") / "LICENSE")
        if not texts and (name, version) == ("taffy", "0.16.1"):
            texts["upstream license"] = read(glass / "docs/licenses/taffy-MIT.txt")
        if not texts and (name, version) == ("seahash", "4.1.0"):
            mit = read(ROOT / "LICENSE")
            texts["MIT terms and manifest credits"] = (
                "Authors " + ", ".join(p["authors"]) + "\n\n" + mit[mit.index("Permission is hereby granted"):]
            )
        if not texts and "Apache-2.0" in (p["license"] or ""):
            texts["Apache-2.0 per package metadata"] = read(glass / "LICENSE")
        if not texts:
            raise RuntimeError(f"Missing distribution terms for {label}")
        for source, content in texts.items():
            terms[content].append(f"{label} / {source}")

    for body, refs in terms.items():
        rows.extend(["", "-" * 72, *refs, "", body])

    # Preserve the exact source of the MPL dependency, with the digest pinned
    # in Cargo.lock. Nothing is fetched by this step.
    base = crate("option-ext")
    source = base.parents[2] / "cache" / base.parent.name / (base.name + ".crate")
    data = source.read_bytes()
    lock = tomllib.loads(read(ROOT / "Cargo.lock"))
    digest = next(p["checksum"] for p in lock["package"]
                  if f"{p['name']}-{p['version']}" == base.name)
    if hashlib.sha256(data).hexdigest() != digest:
        raise RuntimeError("Source archive differs from the lockfile")
    files = {
        "LICENSE": ROOT / "LICENSE",
        "licenses/NOTICE-GPUI-LIQUID-GLASS": glass / "NOTICE",
        "licenses/LICENSE-GPUI-LIQUID-GLASS": glass / "LICENSE",
        "licenses/LICENSE-LUCIDE": glass / "docs/LICENSE-LUCIDE",
        "licenses/LICENSE-RENDERER": renderer / "LICENSE-APACHE",
        "licenses/RENDERER.md": renderer / "README.md",
        "licenses/COPYRIGHT-library.html": sysroot / "share/doc/rust/COPYRIGHT-library.html",
    }
    result = {name: path.read_bytes() for name, path in files.items()}
    result["licenses/THIRD-PARTY.txt"] = ("\n".join(rows) + "\n").encode()
    result[f"licenses/source/{base.name}.tar.gz"] = data
    return result


def compile_exe(target: Path, sysroot: Path, jobs: int) -> Path:
    # Compile proc-macros for the host and only enable static CRT on the target.
    cargo = Path(os.environ.get("CARGO_HOME", Path.home() / ".cargo"))
    substitutions = [(ROOT, "playbook"), (target, "build"), (cargo, "cargo"),
                     (sysroot, "rust-sysroot"), (Path.home(), "home")]
    flags = ["-C", "target-feature=+crt-static"]
    for original, public in substitutions:
        for form in dict.fromkeys((str(original), original.as_posix())):
            flags.append(f"--remap-path-prefix={form}={public}")
    env = dict(os.environ, CARGO_ENCODED_RUSTFLAGS="\x1f".join(flags), CARGO_INCREMENTAL="0")
    command = ["cargo", "build", "--locked", "--release", "--target", TARGET, "-p", "playbook"]
    if jobs:
        command.extend(["--jobs", str(jobs)])
    subprocess.run(command, cwd=ROOT, env=env, check=True)
    return target / TARGET / "release/playbook.exe"


def verify_exe(path: Path) -> bytes:
    data = path.read_bytes()
    pe = int.from_bytes(data[60:64], "little")
    if data[pe:pe+6] != b"PE\0\0\x64\x86" or data[pe+92:pe+94] != b"\x02\x00":
        raise ValueError("Expected a Windows x64 GUI executable")
    if b"glass_optics\0" not in data:
        raise ValueError("Liquid Glass shader resource is missing")
    lower = data.lower()
    for bad in ["GLASS_SNAPSHOT", "VCRUNTIME140.dll", "flutter_windows.dll", "WebView2Loader.dll",
                str(ROOT), str(Path.home()), os.environ.get("CARGO_HOME", "")]:
        if not bad:
            continue
        for form in {bad.lower(), bad.lower().replace("\\", "/")}:
            if form.encode() in lower or form.encode("utf-16-le") in lower:
                raise ValueError(f"Unexpected dependency, capture feature or local path in {path.name} ({bad})")
    return data


def package(output_dir: Path, assets: dict[str, bytes]) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    unpacked = output_dir / NAME
    with tempfile.TemporaryDirectory(prefix="native-check-", dir=output_dir) as folder:
        stage = Path(folder)
        archive = stage / f"{NAME}.zip"
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=8) as z:
            for key, value in sorted(assets.items()):
                z.writestr(key, value)
        with zipfile.ZipFile(archive) as z:
            if z.testzip() or set(z.namelist()) != set(assets):
                raise ValueError("Invalid ZIP contents")
            z.extractall(stage / "extracted")
        tested = stage / "extracted/playbook.exe"
        if tested.read_bytes() != assets["playbook.exe"]:
            raise ValueError("Unpacked binary differs from release build")
        subprocess.run([str(tested), "--self-test"], check=True, timeout=60,
                       cwd=tested.parent, creationflags=subprocess.CREATE_NO_WINDOW)
        # Only replace files we produced. A user's database or existing legacy
        # archive must never be included in the ZIP or cleared by a rebuild.
        for key in sorted(assets):
            path = unpacked / key
            path.parent.mkdir(exist_ok=True, parents=True)
            (stage / "extracted" / key).replace(path)
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        checksum = stage / f"{NAME}.zip.sha256"
        # GNU sha256sum on the Linux release runner treats CR as part of
        # the filename. Write a single LF even on the Windows build host.
        checksum.write_text(f"{digest}  {archive.name}\n", encoding="ascii", newline="\n")
        archive.replace(output_dir / archive.name)
        checksum.replace(output_dir / checksum.name)
    print(f"{unpacked / 'playbook.exe'}\n{output_dir / archive.name}\nSHA-256  {digest}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="Only use cached Cargo packages")
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    parser.add_argument("--jobs", type=int, default=0)
    args = parser.parse_args()
    if args.offline:
        os.environ["CARGO_NET_OFFLINE"] = "true"
    if os.name != "nt" or "host: x86_64-pc-windows-msvc" not in output("rustc", "-vV"):
        parser.error("The desktop release requires the x64 MSVC toolchain on Windows")
    sysroot = Path(output("rustc", "--print", "sysroot"))
    target, packages = inventory()
    contents = notices(packages, sysroot)
    print(f"Verified {len(packages)} third-party packages", flush=True)
    binary = compile_exe(target, sysroot, args.jobs)
    contents["playbook.exe"] = verify_exe(binary)
    contents["README.md"] = (ROOT / "docs/native-guide.zh-CN.md").read_bytes()
    contents["README.en.md"] = (ROOT / "docs/native-guide.md").read_bytes()
    package(args.output.resolve(), contents)


if __name__ == "__main__":
    main()
