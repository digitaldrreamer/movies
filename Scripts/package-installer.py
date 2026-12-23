#!/usr/bin/env python3
"""Build universal macOS installers; notarized releases require Developer ID."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TOOLS = Path("/Library/Developer/CommandLineTools/usr/bin")


def run(*args, capture=False):
    command = [str(a) for a in args]
    if not capture:
        print("+ " + " ".join(command), flush=True)
    result = subprocess.run(command, cwd=ROOT, check=True, text=True,
                            stdout=subprocess.PIPE if capture else None)
    return result.stdout.strip() if capture else None


def sign(path, identity, *, runtime=False, entitlements=None):
    args = ["codesign", "--force", "--sign", identity]
    if identity != "-":
        args += ["--timestamp"]
    if runtime:
        args += ["--options", "runtime"]
    if entitlements:
        args += ["--entitlements", entitlements]
    run(*args, path)


def notarize(path, profile, output):
    receipt = output / (path.name + ".notary.json")
    with receipt.open("w") as stream:
        subprocess.run(["xcrun", "notarytool", "submit", str(path),
                        "--keychain-profile", profile, "--wait", "--output-format", "json"],
                       cwd=ROOT, stdout=stream, check=True)
    data = json.loads(receipt.read_text())
    if data.get("status") != "Accepted":
        submission = data.get("id")
        if submission:
            run("xcrun", "notarytool", "log", submission, "--keychain-profile", profile,
                output / (path.name + ".notary-log.json"))
        raise SystemExit(f"Notarization did not succeed; inspect {receipt}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--unsigned", action="store_true",
                        help="Explicitly build an ad hoc signed, unnotarized private installer.")
    parser.add_argument("--version", default="0.1.0")
    parser.add_argument("--build-number", default="1")
    parser.add_argument("--developer-id", default=os.getenv("NOCTURNE_DEVELOPER_ID"))
    parser.add_argument("--installer-id", default=os.getenv("NOCTURNE_INSTALLER_ID"))
    parser.add_argument("--notary-profile", default=os.getenv("NOCTURNE_NOTARY_PROFILE"))
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", args.version):
        parser.error("--version must contain two or three numeric components")
    if not re.fullmatch(r"[0-9]+", args.build_number):
        parser.error("--build-number must be numeric")
    if args.unsigned and any((args.developer_id, args.installer_id, args.notary_profile)):
        parser.error("--unsigned cannot be combined with signing credentials")
    if not args.unsigned:
        if not (args.developer_id and args.developer_id.startswith("Developer ID Application:")
                and args.installer_id and args.installer_id.startswith("Developer ID Installer:")
                and args.notary_profile):
            parser.error("Provide --developer-id, --installer-id and --notary-profile, "
                         "or use --unsigned for a private unnotarized build.")
        # Check both identities, including Installer identities outside the codesigning policy.
        identities = run("security", "find-identity", "-v", capture=True)
        for identity in (args.developer_id, args.installer_id):
            if f'"{identity}"' not in identities:
                parser.error(f"Signing identity is unavailable: {identity}")

    # Verify originals before copying/signing them.
    manifest = json.loads((ROOT / "Vendor/media-library-manifest.json").read_text())
    libraries = ROOT / "Vendor/MediaLibraries"
    expected = {entry["file"] for entry in manifest["libraries"]}
    if {p.name for p in libraries.glob("*.dylib")} != expected:
        raise SystemExit("Native libraries do not match Vendor/media-library-manifest.json.")
    engine = ROOT / "Sources/Nocturne/Resources/rqbit"
    if hashlib.sha256(engine.read_bytes()).hexdigest() != (
            "de978a3ddd9732181745a76d054faccd4df3e3caaae98e487292fea6637f1f73"):
        raise SystemExit("rqbit does not match its recorded release checksum.")
    for entry in manifest["libraries"]:
        path = libraries / entry["file"]
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
            raise SystemExit(f"Native library checksum mismatch: {path}")
    for path in [engine, *sorted(libraries.glob("*.dylib"))]:
        architectures = set(run(TOOLS / "lipo", "-archs", path, capture=True).split())
        if architectures != {"arm64", "x86_64"}:
            raise SystemExit(f"Universal binary required: {path}")

    mode = "unnotarized" if args.unsigned else "notarized"
    output = ROOT / "build/installers" / f"{args.version}-{mode}"
    output.mkdir(parents=True, exist_ok=True)
    name = f"Nocturne-{args.version}-universal-{mode}"
    bins = []
    for architecture in ("arm64", "x86_64"):
        triple = f"{architecture}-apple-macosx14.0"
        run("swift", "build", "-c", "release", "--triple", triple,
            "--product", "Nocturne", "--jobs", "4")
        bins.append(Path(run("swift", "build", "-c", "release", "--triple", triple,
                             "--show-bin-path", capture=True)))

    with tempfile.TemporaryDirectory(prefix=".package-", dir=output) as temporary:
        stage = Path(temporary)
        app = stage / "payload/Nocturne.app"
        contents = app / "Contents"
        for subdir in ("MacOS", "Resources", "Frameworks", "Helpers"):
            (contents / subdir).mkdir(parents=True, exist_ok=True)
        run(TOOLS / "lipo", "-create", bins[0] / "Nocturne", bins[1] / "Nocturne",
            "-output", contents / "MacOS/Nocturne")
        bundle = contents / "Resources/Nocturne_Nocturne.bundle"
        shutil.copytree(bins[0] / "Nocturne_Nocturne.bundle", bundle)
        # Keep executable code in a standard nested-code location for signing.
        (bundle / "Resources/rqbit").unlink()
        shutil.copy2(engine, contents / "Helpers/rqbit")
        (contents / "Helpers/rqbit").chmod(0o755)
        for library in sorted(libraries.glob("*.dylib")):
            shutil.copy2(library, contents / "Frameworks" / library.name)
        shutil.copy2(ROOT / "THIRD_PARTY_NOTICES.md", contents / "Resources")
        shutil.copy2(ROOT / "Vendor/media-library-manifest.json", contents / "Resources")
        with (contents / "Info.plist").open("wb") as stream:
            plistlib.dump({
                "CFBundleName": "Nocturne", "CFBundleDisplayName": "Nocturne",
                "CFBundleIdentifier": "dev.nocturne.mac", "CFBundleExecutable": "Nocturne",
                "CFBundlePackageType": "APPL", "CFBundleShortVersionString": args.version,
                "CFBundleVersion": args.build_number, "LSMinimumSystemVersion": "14.0",
                "LSArchitecturePriority": ["arm64", "x86_64"],
                "NSHighResolutionCapable": True, "NSPrincipalClass": "NSApplication",
                "NSAppTransportSecurity": {"NSAllowsArbitraryLoads": True}
            }, stream)
        identity = "-" if args.unsigned else args.developer_id
        for library in sorted((contents / "Frameworks").glob("*.dylib")):
            sign(library, identity)
        sign(contents / "Helpers/rqbit", identity, runtime=not args.unsigned)
        entitlements = None if args.unsigned else ROOT / "Scripts/release.entitlements"
        sign(app, identity, runtime=not args.unsigned, entitlements=entitlements)
        run("codesign", "--verify", "--deep", "--strict", "--verbose=1", app)
        run(TOOLS / "lipo", contents / "MacOS/Nocturne", "-verify_arch", "arm64", "x86_64")
        run(contents / "Helpers/rqbit", "--version")

        if not args.unsigned:
            archive = stage / "Nocturne.zip"
            run("ditto", "-c", "-k", "--keepParent", app, archive)
            notarize(archive, args.notary_profile, output)
            run("xcrun", "stapler", "staple", app)
            run("xcrun", "stapler", "validate", app)
            run("spctl", "--assess", "--type", "execute", "--verbose=2", app)

        instructions = (
            "Nocturne for macOS 14 or later — Apple Silicon and Intel\n\n"
            "Open the .dmg and drag Nocturne into Applications.\n"
            "Alternatively, open the .pkg to install into /Applications.\n"
            "Quit any running Nocturne before replacing it.\n\n"
        )
        if args.unsigned:
            instructions += (
                "This private build is ad hoc signed and has NOT been notarized by Apple.\n"
                "macOS may block its first launch. After attempting to open it, go to\n"
                "System Settings > Privacy & Security > Open Anyway, then confirm Open.\n"
                "Managed Macs may prohibit this exception.\n"
                "Apple guidance: https://support.apple.com/en-us/102445\n\n"
            )
        else:
            instructions += "Signed with Developer ID and notarized; macOS may ask for first-open approval.\n\n"
        instructions += (
            "Built for both CPU architectures; runtime tested only on this Apple Silicon Mac.\n"
            "Third-party licenses and notices are included in the app.\n"
            "See THIRD_PARTY_NOTICES.md for outstanding public redistribution requirements.\n"
        )
        (output / "INSTALL.txt").write_text(instructions)

        pkg = output / (name + ".pkg")
        # Explicitly disable relocation so an existing development copy isn't selected.
        component = stage / "component.plist"
        with component.open("wb") as stream:
            plistlib.dump([{
                "BundleHasStrictIdentifier": True, "BundleIsRelocatable": False,
                "BundleIsVersionChecked": True, "BundleOverwriteAction": "upgrade",
                "RootRelativeBundlePath": "Nocturne.app"
            }], stream)
        pkg_args = ["pkgbuild", "--root", app.parent, "--component-plist", component,
                    "--install-location", "/Applications", "--identifier", "dev.nocturne.mac.pkg",
                    "--version", args.version, "--ownership", "recommended"]
        if not args.unsigned:
            pkg_args += ["--sign", args.installer_id, "--timestamp"]
        run(*pkg_args, pkg)

        image_contents = stage / "image"
        image_contents.mkdir()
        shutil.copytree(app, image_contents / "Nocturne.app")
        (image_contents / "Applications").symlink_to("/Applications")
        shutil.copy2(output / "INSTALL.txt", image_contents)
        dmg = output / (name + ".dmg")
        run("hdiutil", "create", "-volname", "Nocturne", "-srcfolder", image_contents,
            "-format", "UDZO", "-fs", "HFS+", "-ov", dmg)
        run("hdiutil", "verify", dmg)

        if not args.unsigned:
            sign(dmg, identity)
            for artifact in (pkg, dmg):
                notarize(artifact, args.notary_profile, output)
                run("xcrun", "stapler", "staple", artifact)
                run("xcrun", "stapler", "validate", artifact)
            run("pkgutil", "--check-signature", pkg)
            run("spctl", "--assess", "--type", "install", "--verbose=2", pkg)
            run("spctl", "--assess", "--type", "open", "--context",
                "context:primary-signature", "--verbose=2", dmg)

        (output / "SHA256SUMS.txt").write_text("".join(
            f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n"
            for path in (pkg, dmg)))
        print(f"\nCreated {mode} universal installers in {output}", flush=True)


if __name__ == "__main__":
    main()
