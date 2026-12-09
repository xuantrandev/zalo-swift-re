#!/usr/bin/env python3
"""Validate a self-contained Intel Monterey bundle without opening account storage."""
import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from xml.parsers.expat import ExpatError


def run(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True, timeout=30)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(app, distribution=False):
    app = app.resolve()
    contents = app / "Contents"
    with (contents / "Info.plist").open("rb") as f:
        info = plistlib.load(f)
    for key, expected in {"CFBundleIdentifier": "app.olaz.mac", "CFBundleExecutable": "Olaz",
                          "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": "12.0"}.items():
        require(info.get(key) == expected, f"{key} must be {expected!r}")
    for key in ["CFBundleShortVersionString", "CFBundleVersion"]:
        value = info.get(key, "")
        require(isinstance(value, str) and re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", value), f"Invalid {key}")
    for key in ["NSCameraUsageDescription", "NSMicrophoneUsageDescription"]:
        require(bool(info.get(key)), f"Missing {key}")
    require((contents / "Resources/AppIcon.icns").stat().st_size > 0, "Missing app icon")

    executable = contents / "MacOS/Olaz"
    native_files = [executable]
    helper = contents / "MacOS/olaz-fingerprint-helper"
    if helper.exists():
        native_files.append(helper)
    native_files += list(contents.rglob("*.dylib"))
    native_files += [p / p.stem for p in contents.rglob("*.framework") if (p / p.stem).is_file()]
    for binary in native_files:
        arches = run("/usr/bin/lipo", "-archs", str(binary)).strip().split()
        require(arches == ["x86_64"], f"{binary.name}: expected Intel x86_64 only, got {arches}")
        commands = run("/usr/bin/otool", "-l", str(binary))
        minimums = []
        for block in commands.split("Load command"):
            field = "minos" if "LC_BUILD_VERSION" in block else "version" if "LC_VERSION_MIN_MACOSX" in block else None
            if field:
                minimums += re.findall(r"^\s*" + field + r"\s+(\d+\.\d+(?:\.\d+)?)", block, re.MULTILINE)
        require(minimums, f"{binary.name}: missing deployment target")
        for minimum in minimums:
            version = tuple((list(map(int, minimum.split("."))) + [0, 0])[:3])
            require(version <= (12, 0, 0), f"{binary.name}: requires macOS {minimum}")
        dependencies = run("/usr/bin/otool", "-L", str(binary)).splitlines()[1:]
        for line in dependencies:
            path = line.strip().split(" (", 1)[0]
            require(path.startswith(("/System/Library/", "/usr/lib/", "@")),
                    f"{binary.name}: nonportable dependency {path}")

    resources = contents / "Resources/Olaz_Olaz.bundle"
    scripts = ["bridge", "call-adapter", "card-actions-adapter", "chat-adapter", "composer-adapter",
               "contacts-adapter", "conversation-actions-adapter", "conversations-adapter", "group-create-adapter",
               "local-modules", "media-store-adapter", "message-actions-adapter", "network-shim",
               "notification-adapter", "poll-adapter", "sqlite-host", "state-adapter", "sticker-adapter",
               "transfer-adapter", "zcloud-adapter"]
    required = ["HostScripts/" + name + ".js" for name in scripts]
    required += ["JSModules/zalo-e2ee.js", "JSModules/vendor/libsignal-protocol.js",
                 "Resources/bridge-table.json", "Resources/Olaz/AppIcon-c.png"]
    for relative in required:
        require((resources / relative).is_file(), f"Missing bundled resource: {relative}")
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", str(app))
    entitlements = plistlib.loads(subprocess.check_output(
        ["/usr/bin/codesign", "-d", "--entitlements", ":-", str(app)], stderr=subprocess.DEVNULL, timeout=30).rstrip(b"\x00"))
    for name in ["cs.allow-jit", "device.audio-input", "device.camera"]:
        require(entitlements.get("com.apple.security." + name) is True, f"Missing entitlement: {name}")
    if distribution:
        signature = run("/usr/bin/codesign", "-dv", "--verbose=4", str(app))
        require("Authority=Developer ID Application:" in signature, "Developer ID signature required")
        require("runtime" in signature and "Timestamp=" in signature, "Hardened runtime and timestamp required")

    # The resource-only probe exits before opening WebKit, installing a runtime, or loading any session.
    # Inspect its resolved paths too: a probe that falls back to .build must fail packaging validation.
    output = run(str(executable), "--engine-probe", "resources")
    for directory in ["HostScripts", "JSModules", "Resources"]:
        match = re.search(r"^\[probe\] resources " + directory + r": (.+)$", output, re.MULTILINE)
        require(match is not None, f"Resource probe did not resolve {directory}")
        require(resources in Path(match.group(1)).resolve().parents,
                f"Resource probe used external {directory}: {match.group(1)}")
    print(f"Verified {app}: Intel, macOS 12.0, signature, entitlements, self-contained resources"
          + (", Developer ID hardened runtime" if distribution else ""))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, nargs="?", default=Path("build/Olaz.app"))
    parser.add_argument("--distribution", action="store_true")
    args = parser.parse_args()
    try:
        verify(args.app, args.distribution)
    except (ValueError, OSError, subprocess.SubprocessError, plistlib.InvalidFileException, ExpatError) as error:
        print(f"Bundle validation failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
