# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Steven Molina
"""Produce a round-trip verified, ad-hoc developer app for the hosted test Mac."""
import hashlib
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

BUNDLE = "com.stevmolina.isletbar.dev"
EXT = "PlugIns/VorssaintFinderNewFile.appex/Contents/"
BINARIES = {
    "MacOS/IsletbarDeveloper",
    "Frameworks/libVorssaintNowPlaying.dylib",
    f"Library/LaunchServices/{BUNDLE}.fan-control",
    EXT + "MacOS/VorssaintFinderNewFile",
}
GENERATED = BINARIES | {
    "Info.plist", "PkgInfo", "_CodeSignature/CodeResources",
    f"Library/LaunchDaemons/{BUNDLE}.fan-control.plist",
    "Resources/AppIcon.icns", "Resources/MenuBarIcon.png",
    "Resources/MenuBarIcon@2x.png", "Resources/BrandMark.png",
    EXT + "Info.plist", EXT + "_CodeSignature/CodeResources",
    EXT + "Resources/Signing.entitlements",
}
SOURCES = {
    "Resources/Signing.entitlements": "Resources/Vorssaint.entitlements",
    "Resources/CHANGELOG.md": "CHANGELOG.md",
    "Resources/cgif-LICENSE.txt": "Sources/RecorderGIFCodec/vendor/cgif/LICENSE",
}
SECRET = re.compile(rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{80}|sk-(?:proj-|ant-)?[A-Za-z0-9_-]{40,}|AKIA[A-Z0-9]{16}")


def output(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True).strip()


def inventory(app):
    root = app / "Contents"
    files = {}
    tracked = set(output("git", "ls-files").splitlines())
    for path in app.rglob("*"):
        if path.is_symlink():
            if os.path.isabs(os.readlink(path)) or app.resolve() not in path.resolve(strict=True).parents:
                raise ValueError("Unsafe link")
            files[str(path.relative_to(app))] = os.readlink(path)
            continue
        if path.is_dir():
            continue
        name = path.relative_to(root).as_posix()
        if not path.is_file() or path.suffix.lower() in {".mobileprovision", ".provisionprofile", ".p12", ".pem", ".p8", ".keychain-db"}:
            raise ValueError("Unexpected signing or special file")
        data = path.read_bytes()
        if SECRET.search(data):
            raise ValueError("Possible credential in bundle")
        if name not in GENERATED:
            source = SOURCES.get(name, name.replace(EXT + "Resources/", "Resources/FinderNewFileExtension/"))
            if source not in tracked or not source.startswith(("Resources/", "Sources/RecorderGIFCodec/", "CHANGELOG.md")) or Path(source).read_bytes() != data:
                raise ValueError("Unexpected bundle resource")
        files[str(path.relative_to(app))] = hashlib.sha256(data).hexdigest()
    return files


def verify(app, head):
    output("codesign", "--verify", "--deep", "--strict", app)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if (info["CFBundleIdentifier"], info["CFBundleExecutable"], info["IsletbarSourceCommit"]) != (BUNDLE, "IsletbarDeveloper", head):
        raise ValueError("Wrong developer bundle or source revision")
    for name in BINARIES:
        binary = app / "Contents" / name
        if output("lipo", "-archs", binary) != "arm64" or "Signature=adhoc" not in output("codesign", "-dv", "--verbose=4", binary):
            raise ValueError("Expected ad-hoc arm64 code")


if __name__ == "__main__":
    app = Path("build/stage.noindex/Isletbar (Developer).app")
    head = os.environ["SOURCE_HEAD"]
    if output("git", "rev-parse", "HEAD") != head or output("git", "status", "--porcelain"):
        raise ValueError("Expected clean PR checkout")
    verify(app, head)
    original = inventory(app)
    dest = Path(os.environ["RUNNER_TEMP"]) / "shiply"
    dest.mkdir()
    archive = dest / "IsletbarDeveloper.zip"
    subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", app, archive], check=True)
    with tempfile.TemporaryDirectory() as temp:
        subprocess.run(["ditto", "-x", "-k", archive, temp], check=True)
        restored = Path(temp) / app.name
        verify(restored, head)
        if inventory(restored) != original:
            raise ValueError("Archive changed bundle contents or links")
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    (dest / "SHA256SUMS").write_text(f"{digest}  {archive.name}\n")
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"Run {os.environ['GITHUB_RUN_ID']} · source {head} · ZIP SHA256 {digest}", file=summary)
    print("ZIP SHA256", digest)
