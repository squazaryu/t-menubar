#!/usr/bin/env python3
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile


def run(*command):
    return subprocess.run(command, check=True, text=True, stdout=subprocess.PIPE).stdout.strip()


def checksum(file):
    digest = hashlib.sha256()
    with file.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_bundle(arguments, parser):
    app = arguments.app.resolve(strict=True)
    with (app / "Contents/Info.plist").open("rb") as stream:
        plist = plistlib.load(stream)
    if (app.name, plist.get("CFBundleIdentifier"), plist.get("CFBundleExecutable")) != (
        "T-MenuBar.app", "local.tumowuh.TMenuBar", "TMenuBar"
    ):
        parser.error("Expected T-MenuBar.app with its established bundle identifier and executable")
    version = plist.get("CFBundleShortVersionString", "")
    build = plist.get("CFBundleVersion", "")
    number = r"(0|[1-9][0-9]*)"
    if not re.fullmatch(rf"{number}\.{number}\.{number}", version) or not re.fullmatch(r"[1-9][0-9]*", build):
        parser.error("Expected a numeric version and a positive build number")
    if plist.get("LSMinimumSystemVersion") != "14.0":
        parser.error("Update the cask's macOS minimum to match this bundle before packaging")
    resource = app / "Contents/Resources/UpdateWithHomebrew.command"
    if not resource.is_file():
        parser.error("Build the app with the Homebrew installer resource before packaging")
    architectures = set(run("/usr/bin/lipo", "-archs", app / "Contents/MacOS/TMenuBar").split())
    if not architectures or not architectures <= {"arm64", "x86_64"}:
        parser.error(f"Unsupported app architectures: {', '.join(sorted(architectures))}")
    return app, version, int(build), architectures


def prepare(app, version, build, architectures, repository, output):
    template_file = Path(__file__).with_name("t-menubar.rb.in")
    with tempfile.TemporaryDirectory(prefix="t-menubar-release-") as directory:
        stage = Path(directory)
        contents = stage / "dmg"
        contents.mkdir()
        staged_app = contents / app.name
        # The workspace can acquire Finder and File Provider metadata. Verify a
        # distribution copy that keeps quarantine metadata without the Finder data.
        run("/usr/bin/ditto", "--norsrc", "--noextattr", "--qtn", app, staged_app)
        run("/usr/bin/codesign", "--verify", "--deep", "--strict", staged_app)
        (contents / "Applications").symlink_to("/Applications", target_is_directory=True)

        tag = f"v{version}-build.{build}"
        dmg_name = f"T-MenuBar-{version}-build.{build}.dmg"
        with tempfile.TemporaryDirectory(prefix=".homebrew-release-", dir=output.parent) as temporary:
            result = Path(temporary) / "release"
            result.mkdir()
            dmg = result / dmg_name
            run("/usr/bin/hdiutil", "create", "-quiet", "-volname", f"T-MenuBar {version}",
                "-srcfolder", contents, "-format", "UDZO", dmg)
            run("/usr/bin/hdiutil", "verify", dmg)
            sha256 = checksum(dmg)
            (result / "SHA256SUMS").write_text(f"{sha256}  {dmg_name}\n", encoding="utf-8")

            arch = f"  depends_on arch: :{next(iter(architectures))}\n" if len(architectures) == 1 else ""
            staple = subprocess.run(["/usr/bin/xcrun", "stapler", "validate", staged_app], capture_output=True, check=False)
            notice = "This package uses an Apple-notarized application." if staple.returncode == 0 else (
                "This build has no verified Apple notarization ticket. macOS may require approval in Privacy & Security."
            )
            cask = template_file.read_text(encoding="utf-8").replace("@VERSION@", version).replace("@BUILD@", str(build))
            cask = cask.replace("@SHA256@", sha256).replace("@REPOSITORY@", repository)
            cask = cask.replace("@ARCH@", arch).replace("@SIGNING_NOTICE@", notice)
            (result / "Casks").mkdir()
            (result / "updates").mkdir()
            (result / "Casks/t-menubar.rb").write_text(cask, encoding="utf-8")
            manifest = {"schema": 1, "version": version, "build": build, "sha256": sha256}
            (result / "updates/t-menubar.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
            result.rename(output)
    print(f"Prepared {tag} in {output}")


def main():
    parser = argparse.ArgumentParser(description="Prepare a local Homebrew release from a verified T-MenuBar build")
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--repository", required=True, help="GitHub OWNER/REPO for the release URL")
    parser.add_argument("--output", required=True, type=Path, help="New output directory")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*", args.repository):
        parser.error("Expected a GitHub OWNER/REPO in --repository")
    output = args.output.resolve()
    if output.exists():
        parser.error("The output directory already exists")
    output.parent.mkdir(parents=True, exist_ok=True)
    prepare(*read_bundle(args, parser), args.repository, output)


if __name__ == "__main__":
    main()
