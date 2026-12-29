#!/usr/bin/env python3
"""Strict ciphertext assembly and safe extraction. Never print private file content."""
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import stat
import sys
import zipfile

ROOTS = {"art", "audio", "data", "fonts", "launcher", "scripts", "shaders", "tests", "addons"}
FILES = {"project.godot", "main.tscn", "export_presets.cfg", "icon.png", "icon.png.import",
         "tools/release_validate.py"}


def metadata():
    value = json.loads(Path("build.json").read_text())
    assert value["schema"] == 1
    assert re.fullmatch(r"[0-9a-f]{40}", value["source_commit"])
    assert value["package"] == os.environ["EXPECTED_PACKAGE"]
    assert value["upload_cert_sha256"] == os.environ["EXPECTED_CERT_SHA256"]
    assert isinstance(value["version_code"], int) and value["version_code"] > 0
    assert re.fullmatch(r"\d+\.\d+\.\d+", value["version"])
    assert value["parts"] and len(value["parts"]) < 100
    return value


def assemble(destination):
    value = metadata()
    combined = hashlib.sha256()
    with Path(destination).open("wb") as out:
        for index, item in enumerate(value["parts"]):
            assert item["file"] == f"source.zip.cms.part-{index:03d}"
            data = (Path("payload") / item["file"]).read_bytes()
            assert len(data) == item["bytes"] <= 24 * 1024 * 1024
            assert hashlib.sha256(data).hexdigest() == item["sha256"]
            combined.update(data)
            out.write(data)
    assert combined.hexdigest() == value["encrypted_sha256"]


def extract(source, destination):
    value = metadata()
    root = Path(destination)
    root.mkdir(parents=True, exist_ok=False)
    with zipfile.ZipFile(source) as z:
        seen = set()
        for item in z.infolist():
            p = PurePosixPath(item.filename)
            assert not p.is_absolute() and ".." not in p.parts and "\\" not in item.filename
            assert item.filename not in seen
            seen.add(item.filename)
            assert item.filename in FILES or (len(p.parts) > 1 and p.parts[0] in ROOTS)
            mode = item.external_attr >> 16
            assert stat.S_IFMT(mode) in (0, stat.S_IFREG) and not item.is_dir()
            assert p.suffix.lower() not in {".keystore", ".jks", ".p12", ".pem", ".key"}
            target = root.joinpath(*p.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(z.read(item))
            target.chmod(0o700 if mode & 0o111 else 0o600)
    assert FILES <= seen
    preset = (root / "export_presets.cfg").read_text()
    for key, expected in (("package/unique_name", value["package"]),
                          ("version/code", str(value["version_code"])),
                          ("version/name", value["version"])):
        found = re.findall("^" + re.escape(key) + r'=(.+)$', preset, re.M)
        assert len(found) == 1 and found[0].strip().strip('"') == expected


if __name__ == "__main__":
    {"assemble": assemble, "extract": extract}[sys.argv[1]](*sys.argv[2:])
