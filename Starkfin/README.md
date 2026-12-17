# Starkfin's Libmpv build

This branch (`starkfin`) is [MPVUI](https://github.com/LePips/MPVUI) 0.11.0 (`07a68c789fc33c33f1a1d8e8d090467594b7e859`) with a different `Libmpv.xcframework` for the Starkfin apps for Apple TV, iPhone and iPad. The Swift package itself is unchanged apart from `Package.swift` pointing at this fork's release.

## What's different from MPVUI's release

The libmpv/FFmpeg binary has **no TLS library and no encryption algorithm**, to keep to Apple's encryption and export standards: TLS is done by Apple's system (URLSession), through the Starkfin app's own loopback relay, instead of by bundled third-party crypto, and protected media is refused or passed on undecrypted. Plain http plays directly.

- **Removed inputs** (`Build/Inputs.lock.json`): GnuTLS, nettle (with hogweed), GMP, Samba's libsmbclient (it needs GnuTLS), and OpenSSL (never called by FFmpeg or mpv here).
- **FFmpeg configure** (`Build/Sources/MPVBuildCore/Recipes/`):
  - without `--enable-gmp`, `--enable-gnutls`, `--enable-libsmbclient` and the `libsmbclient` protocol. With no TLS library FFmpeg leaves out its `https`, `tls`, `dtls`, `rtmps`, `rtmpe` and `rtmpts` protocols;
  - `--disable-protocol=srtp`, and without the `rtsp` and `rtp` demuxers (which pull in SRTP's decryption through `rtpdec`). So there's no SRTP code in the binary;
  - `--disable-protocol=crypto`: no `crypto` protocol, so encrypted (AES-128) HLS segments don't open. Jellyfin's own streaming is not encrypted.
  - no `mov`, `mp4`, `dash` or `hls` muxers (`hls` needs `mov`, `dash` needs `mp4`), so FFmpeg's MP4 common-encryption writer (`movenccenc`) isn't built. Starkfin writes no media files, and MPVUI's AirPlay packager, the only user of these muxers, isn't used by the app.
- **FFmpeg patches** (`Build/Patches/ffmpeg/`, Apple only), one cipher user each:
  - `0017-refuse-encrypted-hls`: the HLS demuxer refuses AES-128 and SAMPLE-AES playlists and loses its SAMPLE-AES decryption (`hls_sample_encryption.c`), which works without the `crypto` protocol and takes its key from the playlist;
  - `0018-refuse-audible-aax`: the MP4 demuxer refuses Audible AAX (`adrm`) and AAXC files. Upstream decrypts an `adrm` file with an all-zero key when no activation bytes are given;
  - `0019-no-common-encryption-decryption`: no cenc, cens, cbc1 or cbcs decryption in the MP4 demuxer, and no key options there or in the DASH demuxer. Protected samples are passed on unchanged, as upstream does without a key;
  - `0020-no-asf-drm-descrambling`: no ASF DRM descrambling (RC4, DES), and `asfcrypt.o` isn't built.

  With these, no libavutil cipher (AES, AES-CTR, DES, RC4 or the others) is linked into the binary. MD5, SHA, RIPEMD and CRC remain as checksums, and HMAC-SHA256 and MD5 for RTMP handshake and HTTP Digest authentication. Also still present, and not ciphers: the fixed-constant unscrambling in FreeType's Type 1 font reader and FFmpeg's Cook and SVQ3 decoders; the TTA decoder's password mode, which nothing in this build can reach; and libbluray's loader hooks for AACS and BD+ libraries, which are not included.
- **Toolchain pins**: the lock's Xcode, SDK and `glslc` identities are this build's (Xcode 27.1), not MPVUI's (27.2). This changes no build option.
- **Slices**: Apple TV and iPhone/iPad, devices and simulators, arm64 only.

## Building it

```sh
brew install just shaderc nasm ninja python@3.12
Starkfin/build.sh              # about 15 minutes; Starkfin/out/Libmpv.xcframework(.zip) and its checksum
Starkfin/collect-sources.sh    # the corresponding source, Starkfin/out/Libmpv-sources.tar.gz
```

`build.sh` runs MPVUI's own build (`just build`) for the four slices, then `check-libmpv.sh`, which fails if any slice has GnuTLS, nettle, GMP, Samba, Kerberos, hcrypto, OpenSSL, mbedTLS or SRTP symbols, any libavutil cipher or FFmpeg cipher user, FFmpeg's `crypto`, `srtp`, `tls`, `https`, `dtls` or encrypted RTMP protocols, the `mov`, `mp4`, `dash` or `hls` muxers, or links anything but Apple's libraries. It also fails if a slice is missing, its symbol table is empty or stripped, or the patches' refusal messages are missing.

`starkfin_lock.py` makes the lock changes: `--drop-tls` removes the inputs above (already done on this branch), `--local-toolchain` pins the Mac's Xcode.

## A new MPVUI release

Rebase this branch's commits onto the new MPVUI tag, redo the recipe changes if they conflict, run `build.sh` and `collect-sources.sh`, then tag `X.Y.Z-starkfin.N` with `Package.swift` pointing at that release's zip and checksum.

## Licences

MPVUI's Swift code is MIT (`LICENSE`); MPVUI's build recipe is under `Build/RECIPE_LICENSE`. The binary contains mpv and FFmpeg built with GPL options, so `Libmpv.xcframework` is distributed under the **GNU General Public License, version 3 or later** (FFmpeg is configured with `--enable-gpl --enable-version3`, as in MPVUI's release), with the libraries it contains under their own licences (listed in each release). Its `SOURCE_NOTICES.txt` carries mpv's and FFmpeg's notices and licence texts.

Each release has the binary's corresponding source as `Libmpv-sources.tar.gz`: this repository, the exact mpv and FFmpeg sources compiled (patches applied), every bundled library's upstream source at the pinned version, and the mpvkit recipes that built the prebuilt libraries.

The scripts in this folder are under the Mozilla Public License 2.0 (Starkfin contributors).
