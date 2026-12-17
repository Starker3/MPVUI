#!/bin/bash
#
# Starkfin is subject to the terms of the Mozilla Public
# License, v2.0. If a copy of the MPL was not distributed with this
# file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (c) 2026 Starkfin contributors
#
# Checks a Libmpv.xcframework for what Starkfin's build leaves out: any TLS library (GnuTLS, nettle, GMP, OpenSSL,
# mbedTLS), Samba's libsmbclient with its Kerberos and hcrypto, FFmpeg's SRTP (NER-822), and every cipher: FFmpeg's
# crypto protocol, HLS SAMPLE-AES, Audible, MP4 common encryption (both ways), ASF DRM, and libavutil's AES, AES-CTR,
# DES, RC4, Blowfish, Camellia, CAST5, TEA, Twofish and XTEA (NER-1314). Hashes (MD5, SHA, CRC) are not ciphers and
# are allowed.
#
# It fails, rather than passes, when it can't see what it checks: all four slices must be there, each binary must
# have a readable symbol table with FFmpeg's own local symbols in it, and the refusal messages of the Starkfin
# patches must be present. Every slice's linked libraries must be Apple's.
#
# Usage: check-libmpv.sh <Libmpv.xcframework>   Exit 0: clean. Exit 1: something found or missing (printed).

set -u
xcf=${1:?usage: check-libmpv.sh <Libmpv.xcframework>}
[ -d "$xcf" ] || { echo "no such xcframework: $xcf" >&2; exit 2; }

slices='ios-arm64 ios-arm64-simulator tvos-arm64 tvos-arm64-simulator'
# Symbols that must be in the table, so an empty or stripped table can't pass.
sentinels='_ff_http_protocol _ff_hls_demuxer _ff_mov_demuxer _ff_matroska_demuxer _avformat_open_input _mpv_create'
# Banned symbols. TLS and SMB libraries; FFmpeg's SRTP; every libavutil cipher; FFmpeg's cipher users.
symbols='gnutls_|_nettle_|__gmp|_smbc_|smb2cli|_krb5_|_hc_EVP|_SSL_new|_OPENSSL_|_mbedtls_|_libssh|srtp'
symbols+='|_av_aes_|_av_aes_ctr_|_av_des_|_av_rc4_|_av_blowfish_|_av_camellia_|_av_cast5_|_av_tea_|_av_twofish_|_av_xtea_'
symbols+='|_ff_crypto_protocol$|_ff_hls_senc_|_ff_asfcrypt_|_ff_mov_cenc_|_mov_aaxc_crypto|_aax_filter'
symbols+='|_cenc_decrypt|_cenc_scheme_decrypt|_cens_scheme_decrypt|_cbc1_scheme_decrypt|_cbcs_scheme_decrypt|_get_key_from_kid'
# String patterns: the libraries' own messages and function names that survive stripping. ("Samba" alone is an ID3
# genre, and FFmpeg's "recompile FFmpeg with openssl, gnutls ..." message is its own, so neither counts.) The last
# ones are the option names of the removed Audible and common-encryption code.
strings='gnutls_[a-z]|GnuTLS|libsmbclient|smbc_[a-z]|nettle_[a-z]|OPENSSL_|OpenSSL [0-9]|mbedtls_|mbed TLS'
strings+='|^activation_bytes$|^audible_fixed_key$|^audible_key$|^decryption_key$|^cenc_decryption_key$'
ignore='recompile FFmpeg with'
# The Starkfin patches' refusal messages (0017 and 0018).
required_strings=('Encrypted HLS (%s) is not supported' 'Audible AAX files are not supported' 'Audible AAXC files are not supported')
# FFmpeg protocols and muxers that must be missing.
banned_protocols='crypto|srtp|tls|https|dtls|rtmps|rtmpe|rtmpte|rtmpts|ffrtmpcrypt|gophers'
banned_muxers='mov|mp4|dash|hls|ipod|ismv|psp|3gp|3g2|f4v'

status=0
for slice in $slices; do
    binary=$xcf/$slice/Libmpv.framework/Libmpv
    if [ ! -f "$binary" ]; then
        echo "$slice: MISSING (no $binary)"
        status=1
        continue
    fi
    table=$(nm -a "$binary" 2>/dev/null)
    if [ -z "$table" ]; then
        echo "$slice: nm gave no symbols, so nothing can be checked"
        status=1
        continue
    fi
    missing=''
    for s in $sentinels; do
        echo "$table" | grep -q -E " $s\$" || missing+="$s "
    done
    found_symbols=$(echo "$table" | grep -E -c "$symbols")
    text=$(strings -a "$binary")
    found_strings=$(echo "$text" | grep -v "$ignore" | grep -E -c "$strings")
    absent=''
    for r in "${required_strings[@]}"; do
        echo "$text" | grep -q -F "$r" || absent+="'$r' "
    done
    # Every architecture's load commands; the binary's own install name and the per-architecture headers skipped.
    foreign=$(otool -L -arch all "$binary" | grep -v -E ':$' | awk '{print $1}' | sort -u \
        | grep -v -E '^(/System/|/usr/lib/|@rpath/Libmpv\.framework/)' | tr '\n' ' ')
    size=$(stat -L -f %z "$binary")
    protocols=$(echo "$table" | grep -E -o '_ff_[a-z0-9_]+_protocol$' | sed -E 's/^_ff_//; s/_protocol$//' | sort -u)
    muxers=$(echo "$table" | grep -E -o '_ff_[a-z0-9_]+_muxer$' | sed -E 's/^_ff_//; s/_muxer$//' | sort -u)
    bad_protocols=$(echo "$protocols" | grep -E -x "$banned_protocols" | tr '\n' ' ')
    bad_muxers=$(echo "$muxers" | grep -E -x "$banned_muxers" | tr '\n' ' ')
    printf '%-22s %5.1f MB  cipher/TLS symbols %d  strings %d  non-Apple libraries %s  banned protocols %s  banned muxers %s\n' \
        "$slice" "$(echo "$size / 1048576" | bc -l)" "$found_symbols" "$found_strings" "${foreign:-none}" \
        "${bad_protocols:-none}" "${bad_muxers:-none}"
    if [ -n "$missing" ] || [ "$found_symbols" -ne 0 ] || [ "$found_strings" -ne 0 ] || [ -n "$absent" ] \
        || [ -n "$foreign" ] || [ -n "$bad_protocols" ] || [ -n "$bad_muxers" ]; then
        [ -n "$missing" ] && echo "    expected symbols missing (unreadable or wrong table?): $missing"
        [ -n "$absent" ] && echo "    expected refusal messages missing: $absent"
        echo "$table" | grep -E "$symbols" | head -8 | sed 's/^/    symbol: /'
        echo "$text" | grep -v "$ignore" | grep -E "$strings" | sort | uniq -c | sort -rn | head -5 | sed 's/^/    string: /'
        status=1
    fi
done
[ $status -eq 0 ] && echo "clean: no TLS library, SRTP or cipher in any of the four slices" || echo "NOT CLEAN"
exit $status
