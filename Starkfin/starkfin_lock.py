#!/usr/bin/env python3
"""Adjusts an MPVUI checkout's Build/Inputs.lock.json for Starkfin's Libmpv build.

--drop-tls      removes the prebuilt TLS stack and what depends on it:
                gnutls, nettle (with hogweed), gmp, libsmbclient (needs GnuTLS),
                and openssl (unused by FFmpeg/mpv; dead-stripped from upstream's binary anyway).
--local-toolchain  rewrites the Xcode, SDK and glslc identity pins to this Mac's,
                so `mpvbuild doctor` accepts the installed Xcode. This changes only
                the reproducibility pins, not what gets compiled.
"""

import argparse
import json
import subprocess
import sys
from pathlib import Path

DROPPED = ["gnutls", "nettle", "gmp", "libsmbclient", "openssl"]


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def drop_tls(apple):
    before = [d["id"] for d in apple["dependencies"]]
    missing = [d for d in DROPPED if d not in before]
    if len(missing) == len(DROPPED):
        print("already dropped:", ", ".join(DROPPED))
        return
    if missing:
        sys.exit(f"lock has no {missing}; MPVUI changed its inputs, check the recipe by hand")
    apple["dependencies"] = [d for d in apple["dependencies"] if d["id"] not in DROPPED]
    print("dropped:", ", ".join(DROPPED))


def local_toolchain(apple):
    t = apple["toolchain"]
    developer = Path(run("xcode-select", "-p").strip())
    app = developer.parent
    import plistlib

    info = plistlib.loads((app / "Info.plist").read_bytes())
    version = plistlib.loads((app / "version.plist").read_bytes())
    t["xcode"] = {
        "build": version["ProductBuildVersion"],
        "version": info["CFBundleShortVersionString"],
        "swift": subprocess.run(
            ["/usr/bin/swiftc", "--version"], check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True
        ).stdout.splitlines()[0],
        "clang": run("/usr/bin/clang", "--version").splitlines()[0],
    }
    for name in list(t["sdks"]):
        path = Path(run("xcrun", "--sdk", name, "--show-sdk-path").strip())
        settings = json.loads((path / "SDKSettings.json").read_text())
        system = plistlib.loads((path / "System/Library/CoreServices/SystemVersion.plist").read_bytes())
        t["sdks"][name] = {"build": system["ProductBuildVersion"], "version": settings["Version"]}
    t["tools"]["glslc"] = run("glslc", "--version").rstrip("\n")
    print("toolchain:", t["xcode"]["version"], t["xcode"]["build"])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--drop-tls", action="store_true")
    parser.add_argument("--local-toolchain", action="store_true")
    args = parser.parse_args()
    lock_path = args.checkout / "Build/Inputs.lock.json"
    lock = json.loads(lock_path.read_text())
    if args.drop_tls:
        drop_tls(lock["apple"])
    if args.local_toolchain:
        local_toolchain(lock["apple"])
    lock_path.write_text(json.dumps(lock, indent=2, sort_keys=False) + "\n")


if __name__ == "__main__":
    main()
