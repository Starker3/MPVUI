#!/bin/bash
#
# Starkfin is subject to the terms of the Mozilla Public
# License, v2.0. If a copy of the MPL was not distributed with this
# file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (c) 2026 Starkfin contributors
#
# Builds Starkfin's Libmpv.xcframework from this checkout: MPVUI 0.11.0 with Starkfin's recipe changes (no TLS
# library, no SMB, no SRTP; see README.md). Run from anywhere; the output goes to Starkfin/out.
#
# Needs: Xcode, Homebrew's just, shaderc, nasm and ninja, and Python 3.10 or newer (python@3.12).
# Takes about 15 minutes on an M-series Mac and about 10 GB of disk.

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
here=$root/Starkfin
out=$here/out

python=$(command -v python3.12 || command -v python3.13 || command -v python3.14 || true)
[ -n "$python" ] || { echo "needs Python 3.10 or newer (brew install python@3.12)" >&2; exit 1; }
for tool in just glslc nasm ninja; do
    command -v $tool > /dev/null || { echo "needs $tool (brew install just shaderc nasm ninja)" >&2; exit 1; }
done

cd "$root"
mkdir -p "$out"

# MPVUI pins an exact Xcode, SDKs and glslc. Pin them to this Mac's instead; this changes no build option.
"$python" -I "$here/starkfin_lock.py" "$root" --local-toolchain

# MPVUI's bootstrap looks for python3 on a fixed PATH; give its own tool folder Python 3.10+.
"$python" Build/mpvbuild doctor --bootstrap > "$out/doctor.log" 2>&1 || true
for bin in .build/mpvbuild/toolchains/v2-*/bin; do
    ln -sf "$python" "$bin/python3"
done
"$python" Build/mpvbuild doctor --bootstrap >> "$out/doctor.log" 2>&1 || { tail -20 "$out/doctor.log"; exit 1; }

# The slices Starkfin's apps use: Apple TV and iPhone/iPad, devices and simulators, arm64.
status=0
just --set python "$python" build -- --slices tvos,tvsimulator,ios,isimulator --arch arm64 > "$out/build.log" 2>&1 || status=$?
if [ $status -ne 0 ] || grep -q -E '^error:|Build failed' "$out/build.log"; then
    tail -30 "$out/build.log"
    exit 1
fi

zip=$(ls -t .build/mpvbuild/candidates/dev/*/Libmpv.xcframework.zip | head -1)
rm -rf "$out/Libmpv.xcframework" "$out/Libmpv.xcframework.zip"
cp "$zip" "$out/Libmpv.xcframework.zip"
(cd "$out" && ditto -x -k Libmpv.xcframework.zip .)
"$here/check-libmpv.sh" "$out/Libmpv.xcframework" | tee "$out/check.txt"

checksum=$(swift package compute-checksum "$out/Libmpv.xcframework.zip")
echo "$checksum" > "$out/checksum.txt"
echo
echo "Libmpv.xcframework.zip: $(du -h "$out/Libmpv.xcframework.zip" | cut -f1), SHA-256 $checksum"
