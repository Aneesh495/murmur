#!/usr/bin/env python3
"""Reproducible standalone symbolic mathematical source snapshot."""
import argparse
import gzip
import hashlib
import io
import json
import pathlib
import subprocess
import sys
import tarfile
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
PREFIX = "murmur-symbolic-study/"
STANDALONE = ROOT / "standalone/symbolic-study/Makefile"
FILES = {
    "Makefile": STANDALONE if STANDALONE.is_file() else ROOT / "Makefile",
    "LICENSE": ROOT / "LICENSE",
    "src/murmur/error.scm": ROOT / "src/murmur/error.scm",
    "src/murmur/symbolic-timeline.scm": ROOT / "src/murmur/symbolic-timeline.scm",
    "tests/test.scm": ROOT / "tests/test.scm",
    "tests/unit/symbolic-timeline.scm": ROOT / "tests/unit/symbolic-timeline.scm",
    "scripts/symbolic-study.scm": ROOT / "scripts/symbolic-study.scm",
    "scripts/test_symbolic_study.py": ROOT / "scripts/test_symbolic_study.py",
    "scripts/package_symbolic_study.py": ROOT / "scripts/package_symbolic_study.py",
    "docs/symbolic-timeline.md": ROOT / "docs/symbolic-timeline.md",
}
MANIFEST = "SOURCE-MANIFEST.json"
LIMIT = 2_000_000

def sha(data):
    return hashlib.sha256(data).hexdigest()

def manifest(payload):
    return (json.dumps({
        "format": "murmur-symbolic-source-v1",
        "guile": "3.x",
        "files": {name: {"bytes": len(data), "sha256": sha(data)}
                  for name, data in sorted(payload.items())},
    }, sort_keys=True, indent=2) + "\n").encode()

def pack(target):
    payload = {name: path.read_bytes() for name, path in FILES.items()}
    payload[MANIFEST] = manifest(payload)
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("wb") as out:
        with gzip.GzipFile(filename="", mode="wb", fileobj=out, mtime=0) as gz:
            with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as archive:
                for name, data in sorted(payload.items()):
                    info = tarfile.TarInfo(PREFIX + name)
                    info.size = len(data)
                    info.mtime = 0
                    info.uid = info.gid = 0
                    info.uname = info.gname = ""
                    info.mode = 0o644
                    archive.addfile(info, io.BytesIO(data))
    print(f"symbolic source archive bytes={target.stat().st_size} sha256={sha(target.read_bytes())}")

def verify(target):
    expected = set(FILES) | {MANIFEST}
    with tempfile.TemporaryDirectory(prefix="murmur-symbolic-study-") as tmp:
        root = pathlib.Path(tmp) / PREFIX.rstrip("/")
        seen = {}
        with tarfile.open(target, mode="r:gz") as archive:
            for member in archive:
                name = member.name.removeprefix(PREFIX)
                if (not member.name.startswith(PREFIX) or name not in expected
                        or name in seen or not member.isfile()
                        or not 0 <= member.size <= LIMIT
                        or sum(map(len, seen.values())) + member.size > LIMIT):
                    raise ValueError("unexpected source member")
                with archive.extractfile(member) as src:
                    data = src.read(LIMIT + 1)
                if len(data) != member.size:
                    raise ValueError("member length mismatch")
                seen[name] = data
        if set(seen) != expected:
            raise ValueError("source inventory mismatch")
        receipt = seen.pop(MANIFEST)
        if receipt != manifest(seen):
            raise ValueError("source manifest mismatch")
        for name, data in seen.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        (root / MANIFEST).write_bytes(receipt)
        subprocess.run(["make","test"],cwd=root,check=True,timeout=120)
        subprocess.run([sys.executable,str(root/"scripts/test_symbolic_study.py"),str(root)],
                       cwd=tmp,check=True,timeout=120)
        repack = pathlib.Path(tmp) / "repacked.tar.gz"
        subprocess.run([sys.executable,str(root/"scripts/package_symbolic_study.py"),
                        "pack",str(repack)],cwd=tmp,check=True,timeout=30)
        if target.read_bytes() != repack.read_bytes():
            raise ValueError("relocated repack differs")
        print(f"verified symbolic source package: {len(seen)} inputs, identical relocated repack")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("command",choices=["pack","verify"])
    parser.add_argument("archive",type=pathlib.Path)
    args = parser.parse_args()
    (pack if args.command == "pack" else verify)(args.archive.resolve())
