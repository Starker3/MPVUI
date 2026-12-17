# Starkfin's Libmpv build

This branch (`starkfin`) is [MPVUI](https://github.com/LePips/MPVUI) 0.11.0 (`07a68c789fc33c33f1a1d8e8d090467594b7e859`) with a different `Libmpv.xcframework` for the Starkfin apps for Apple TV, iPhone and iPad. The Swift package itself is unchanged apart from `Package.swift` pointing at this fork's release.

## What's different from MPVUI's release

The libmpv/FFmpeg binary has **no TLS library** and no AES-128 HLS decryption, to keep to Apple's encryption and export standards: TLS is done by Apple's system (URLSession), through the Starkfin app's own loopback relay, instead of by bundled third-party crypto. Plain http plays directly.

- **Removed inputs** (`Build/Inputs.lock.json`): GnuTLS, nettle (with hogweed), GMP, Samba's libsmbclient (it needs GnuTLS), and OpenSSL (never called by FFmpeg or mpv here).
- **FFmpeg configure** (`Build/Sources/MPVBuildCore/Recipes/`):
  - without `--enable-gmp`, `--enable-gnutls`, `--enable-libsmbclient` and the `libsmbclient` protocol. With no TLS library FFmpeg leaves out its `https`, `tls`, `dtls`, `rtmps`, `rtmpe` and `rtmpts` protocols;
  - `--disable-protocol=srtp`, and without the `rtsp` and `rtp` demuxers (which pull in SRTP's decryption through `rtpdec`). So there's no SRTP code in the binary;
  - `--disable-protocol=crypto`: no `crypto` protocol, so encrypted (AES-128) HLS segments don't open. Jellyfin never encrypts its streams.
- **FFmpeg patch** `Build/Patches/ffmpeg/0017-refuse-encrypted-hls.patch` (Apple only): the HLS demuxer refuses AES-128 and SAMPLE-AES playlists and loses its SAMPLE-AES decryption (`hls_sample_encryption.c`), which works without the `crypto` protocol and takes its key from the playlist.
- **Toolchain pins**: the lock's Xcode, SDK and `glslc` identities are this build's (Xcode 27.1), not MPVUI's (27.2). This changes no build option.
- **Slices**: Apple TV and iPhone/iPad, devices and simulators, arm64 only.

## Building it

```sh
brew install just shaderc nasm ninja python@3.12
Starkfin/build.sh              # about 15 minutes; Starkfin/out/Libmpv.xcframework(.zip) and its checksum
Starkfin/collect-sources.sh    # the corresponding source, Starkfin/out/Libmpv-sources.tar.gz
```

`build.sh` runs MPVUI's own build (`just build`) for the four slices, then `check-libmpv.sh`, which fails if any slice has GnuTLS, nettle, GMP, Samba, Kerberos, hcrypto, OpenSSL, mbedTLS or SRTP symbols, has FFmpeg's `crypto`, `srtp`, `tls`, `https`, `dtls` or encrypted RTMP protocols, or links anything but Apple's libraries.

`starkfin_lock.py` makes the lock changes: `--drop-tls` removes the inputs above (already done on this branch), `--local-toolchain` pins the Mac's Xcode.

## A new MPVUI release

Rebase this branch's commits onto the new MPVUI tag, redo the recipe changes if they conflict, run `build.sh` and `collect-sources.sh`, then tag `X.Y.Z-starkfin.N` with `Package.swift` pointing at that release's zip and checksum.

## Licences

MPVUI's Swift code is MIT (`LICENSE`); MPVUI's build recipe is under `Build/RECIPE_LICENSE`. The binary contains mpv and FFmpeg built with GPL options, so `Libmpv.xcframework` is distributed under the **GNU General Public License, version 3 or later** (FFmpeg is configured with `--enable-gpl --enable-version3`, as in MPVUI's release), with the libraries it contains under their own licences (listed in each release). Its `SOURCE_NOTICES.txt` carries mpv's and FFmpeg's notices and licence texts.

Each release has the binary's corresponding source as `Libmpv-sources.tar.gz`: this repository, the exact mpv and FFmpeg sources compiled (patches applied), every bundled library's upstream source at the pinned version, and the mpvkit recipes that built the prebuilt libraries.

The scripts in this folder are under the Mozilla Public License 2.0 (Starkfin contributors).
