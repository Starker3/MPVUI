#!/bin/bash
#
# Starkfin is subject to the terms of the Mozilla Public
# License, v2.0. If a copy of the MPL was not distributed with this
# file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (c) 2026 Starkfin contributors
#
# Collects the corresponding source of Starkfin's Libmpv.xcframework into Starkfin/out/Libmpv-sources.tar.gz,
# for the release next to the binary (GPL/LGPL source availability):
#   recipe/       this repository at HEAD (MPVUI's build system with Starkfin's changes, and these scripts)
#   mpv/, ffmpeg/ the exact sources the build compiled, with MPVUI's patches applied (run build.sh first)
#   libraries/    each prebuilt library's upstream source at the version MPVUI's lock pins
#   recipes/      the mpvkit build recipes that made those prebuilt libraries, at the same release tags
# Needs git and network access. About 1 GB of temporary space.

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=$root/Starkfin/out
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$out" "$stage/sources/libraries" "$stage/sources/recipes"

cd "$root"
git archive --format=tar --prefix=recipe/ HEAD | tar -x -C "$stage/sources"

for component in mpv ffmpeg; do
    source=$(ls -td .build/mpvbuild/prepared/$component/*/source | head -1)
    [ -d "$source" ] || { echo "no prepared $component source; run Starkfin/build.sh first" >&2; exit 1; }
    rsync -a --exclude .git "$source/" "$stage/sources/$component/"
done

# name | upstream git URL | tag (as pinned by the mpvkit recipe for MPVUI 0.11.0's lock)
libraries="
libass|https://github.com/libass/libass|0.17.5
freetype|https://github.com/freetype/freetype|VER-2-14-3
fribidi|https://github.com/fribidi/fribidi|v1.0.16
harfbuzz|https://github.com/harfbuzz/harfbuzz|14.2.0
libunibreak|https://github.com/adah1972/libunibreak|libunibreak_6_1
libbluray|https://code.videolan.org/videolan/libbluray.git|1.4.0
libplacebo|https://code.videolan.org/videolan/libplacebo.git|v7.360.1
dav1d|https://github.com/videolan/dav1d|1.5.3
lcms2|https://github.com/mm2/Little-CMS|lcms2.18
dovi_tool|https://github.com/quietvoid/dovi_tool|libdovi-3.3.2
MoltenVK|https://github.com/KhronosGroup/MoltenVK|v1.4.2
shaderc|https://github.com/google/shaderc|v2026.1
uchardet|https://gitlab.freedesktop.org/uchardet/uchardet.git|v0.0.8
uavs3d|https://github.com/uavs3/uavs3d|master
"
echo "$libraries" | while IFS='|' read -r name url tag; do
    [ -n "$name" ] || continue
    git clone --quiet --depth 1 --branch "$tag" --recurse-submodules --shallow-submodules "$url" "$stage/sources/libraries/$name" 2>/dev/null \
        || git clone --quiet --depth 1 --branch "$tag" "$url" "$stage/sources/libraries/$name"
    commit=$(git -C "$stage/sources/libraries/$name" rev-parse HEAD)
    echo "$name $tag $commit $url" >> "$stage/sources/libraries/VERSIONS.txt"
    find "$stage/sources/libraries/$name" -name .git -prune -exec rm -rf {} +
done

for recipe in libass-build@0.17.5 libbluray-build@1.4.0 libuavs3d-build@1.2.1-fix libdovi-build@3.3.2 \
    moltenvk-build@1.4.2 libshaderc-build@2026.1.0 lcms2-build@2.18.0 libplacebo-build@7.360.1 \
    libdav1d-build@1.5.3 libuchardet-build@0.0.8 BuildShared@main; do
    repo=${recipe%@*}
    tag=${recipe#*@}
    git clone --quiet --depth 1 --branch "$tag" "https://github.com/mpvkit/$repo" "$stage/sources/recipes/$repo"
    echo "$repo $tag $(git -C "$stage/sources/recipes/$repo" rev-parse HEAD)" >> "$stage/sources/recipes/VERSIONS.txt"
    rm -rf "$stage/sources/recipes/$repo/.git"
done

tar -C "$stage" -czf "$out/Libmpv-sources.tar.gz" sources
echo "Libmpv-sources.tar.gz: $(du -h "$out/Libmpv-sources.tar.gz" | cut -f1)"
