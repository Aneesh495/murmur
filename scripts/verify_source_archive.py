#!/usr/bin/env python3
"""Verify a deterministic, exact-commit source archive in a detached directory."""
import gzip
import hashlib
import io
import json
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
PREFIX = "murmur/"
MAX_BYTES = 32 * 1024 * 1024


def sha(data):
    return hashlib.sha256(data).hexdigest()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, timeout=30)


def inventory(commit):
    expected = {}
    for line in git("ls-tree", "-r", "-z", commit).split(b"\0"):
        if not line:
            continue
        record, name = line.split(b"\t", 1)
        mode, kind, oid = record.decode("ascii").split()
        path = name.decode("utf-8")
        if kind != "blob" or mode not in ("100644", "100755"):
            raise ValueError("source tree contains a non-regular member")
        expected[path] = (int(mode[-3:], 8), oid)
    return expected


def pack(commit):
    raw = git("-c", "tar.umask=0022", "archive", "--format=tar", "--prefix=" + PREFIX, commit)
    if len(raw) > MAX_BYTES:
        raise ValueError("source archive exceeds byte budget")
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, filename="", mode="wb", mtime=0) as writer:
        writer.write(raw)
    return out.getvalue()


def unpack(raw, expected_digest, commit, expected, destination):
    if sha(raw) != expected_digest:
        raise ValueError("archive SHA-256 mismatch")
    # Bound decompression before parsing any tar member.
    with gzip.GzipFile(fileobj=io.BytesIO(raw), mode="rb") as reader:
        tar = reader.read(MAX_BYTES + 1)
    if len(tar) > MAX_BYTES:
        raise ValueError("source archive exceeds byte budget")
    seen = set()
    directories = {""}
    for path in expected:
        directories.update(str(parent) for parent in PurePosixPath(path).parents if str(parent) != ".")
    with tarfile.open(fileobj=io.BytesIO(tar), mode="r:") as archive:
        if archive.pax_headers.get("comment") != commit:
            raise ValueError("archive commit identity mismatch")
        for member in archive:
            name = member.name.rstrip("/")
            if name == PREFIX.rstrip("/") and member.isdir():
                continue
            if not name.startswith(PREFIX):
                raise ValueError("invalid archive prefix")
            name = name[len(PREFIX):]
            path = PurePosixPath(name)
            if str(path) != name or path.is_absolute() or any(part in (".", "..") for part in path.parts):
                raise ValueError("invalid source member path")
            if member.isdir():
                if name not in directories:
                    raise ValueError("unexpected directory")
                continue
            if not member.isfile() or name not in expected or name in seen:
                raise ValueError("unexpected or duplicate source member")
            mode, oid = expected[name]
            if member.mode != mode or not 0 <= member.size <= MAX_BYTES:
                raise ValueError("unexpected source member metadata")
            with archive.extractfile(member) as stream:
                data = stream.read(MAX_BYTES + 1)
            if len(data) != member.size:
                raise ValueError("source member size mismatch")
            blob = hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()
            if blob != oid:
                raise ValueError("source member differs from exact Git object")
            out = destination / name
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(data)
            out.chmod(mode)
            seen.add(name)
    if seen != set(expected):
        raise ValueError("source inventory mismatch")


def modified_member(raw):
    """Change one regular member while preserving its size and commit header."""
    out = io.BytesIO()
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(raw)), mode="r:") as original:
        with tarfile.open(fileobj=out, mode="w", format=tarfile.PAX_FORMAT,
                          pax_headers=original.pax_headers) as altered:
            changed = False
            for member in original:
                if member.isfile():
                    with original.extractfile(member) as src:
                        data = src.read()
                    if not changed and data:
                        data = bytes([data[0] ^ 1]) + data[1:]
                        changed = True
                    altered.addfile(member, io.BytesIO(data))
                else:
                    altered.addfile(member)
        if not changed:
            raise ValueError("archive has no nonempty regular source to test")
    return gzip.compress(out.getvalue(), mtime=0)


def expect_rejection(data, digest, commit, expected, destination, phrase):
    try:
        unpack(data, digest, commit, expected, destination)
    except ValueError as error:
        if phrase not in str(error):
            raise
    else:
        raise ValueError("modified archive unexpectedly accepted")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: verify_source_archive.py OUTPUT.tar.gz")
    target = Path(sys.argv[1]).resolve()
    commit = git("rev-parse", "HEAD").decode().strip()
    expected = inventory(commit)
    initial = json.loads((ROOT / "build/verification.json").read_text())
    if initial.get("status") != "passed":
        raise ValueError("original source verification receipt is not passing")
    raw = pack(commit)
    if raw != pack(commit):
        raise ValueError("source archive not reproducible")
    digest = sha(raw)
    if target.exists() and target.read_bytes() != raw:
        raise ValueError("refusing to replace a different existing source archive")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(raw)
    with tempfile.TemporaryDirectory(prefix="murmur-relocated-") as tmp:
        tmp = Path(tmp)
        detached = tmp / "checkout with spaces"
        detached.mkdir()
        corrupted = raw[:-1] + bytes([raw[-1] ^ 1])
        expect_rejection(corrupted, digest, commit, expected, tmp / "bad", "SHA-256")
        expect_rejection(raw, digest, "0" * 40, expected, tmp / "bad", "commit identity")
        altered = modified_member(raw)
        expect_rejection(altered, sha(altered), commit, expected, tmp / "bad", "exact Git object")
        unpack(raw, digest, commit, expected, detached)
        subprocess.run(["make", "verify"], cwd=detached, timeout=540, check=True)
        actual = json.loads((detached / "build/verification.json").read_text())
        if actual.get("status") != "passed" or actual["sourceSha256"] != initial["sourceSha256"]:
            raise ValueError("detached source verification receipt mismatch")
        subprocess.run(["make", "demo"], cwd=detached, timeout=120, check=True)
        subprocess.run([str(detached / "bin/murmur"), "verify",
                        str(detached / "build/demo/review")], cwd=tmp, timeout=120, check=True)
    print(f"verified exact source archive: commit={commit} members={len(expected)} "
          f"bytes={len(raw)} sha256={digest}; relocated acceptance and CLI bundle passed")


if __name__ == "__main__":
    main()
