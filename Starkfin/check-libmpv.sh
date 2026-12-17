#!/bin/bash
#
# Starkfin is subject to the terms of the Mozilla Public
# License, v2.0. If a copy of the MPL was not distributed with this
# file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (c) 2026 Starkfin contributors
#
# Checks a Libmpv.xcframework for what Starkfin's build leaves out: GnuTLS, nettle, GMP, Samba's libsmbclient with
# its Kerberos and hcrypto, OpenSSL, mbedTLS, FFmpeg's SRTP (NER-822) and FFmpeg's crypto protocol for AES-128 HLS
# (NER-1314). Every slice's binary is checked for symbols and strings, and its linked libraries must all be Apple's.
#
# Usage: check-libmpv.sh <Libmpv.xcframework>   Exit 0: clean. Exit 1: something found (printed).

set -u
xcf=${1:?usage: check-libmpv.sh <Libmpv.xcframework>}
[ -d "$xcf" ] || { echo "no such xcframework: $xcf" >&2; exit 2; }

# Symbol patterns: library prefixes as they appear in nm output.
symbols='gnutls_|_nettle_|__gmp|_smbc_|smb2cli|_krb5_|_hc_EVP|_SSL_new|_OPENSSL_|_mbedtls_|_libssh|srtp|_ff_crypto_protocol$|_ff_hls_senc_'
# String patterns: the libraries' own messages and function names that survive stripping. ("Samba" alone is an ID3
# genre, and FFmpeg's "recompile FFmpeg with openssl, gnutls ..." message is its own, so neither counts.)
strings='gnutls_[a-z]|GnuTLS|libsmbclient|smbc_[a-z]|nettle_[a-z]|OPENSSL_|OpenSSL [0-9]|mbedtls_|mbed TLS'
ignore='recompile FFmpeg with'

status=0
for binary in "$xcf"/*/Libmpv.framework/Libmpv; do
    [ -f "$binary" ] || continue
    slice=$(basename "$(dirname "$(dirname "$binary")")")
    found_symbols=$(nm -a "$binary" 2>/dev/null | grep -E -c "$symbols")
    found_strings=$(strings -a "$binary" | grep -v "$ignore" | grep -E -c "$strings")
    # Every architecture's load commands; the binary's own install name and the per-architecture headers skipped.
    foreign=$(otool -L -arch all "$binary" | grep -v -E ':$' | awk '{print $1}' | sort -u \
        | grep -v -E '^(/System/|/usr/lib/|@rpath/Libmpv\.framework/)' | tr '\n' ' ')
    size=$(stat -L -f %z "$binary")
    # FFmpeg's protocol table, read from the binary: crypto, srtp, tls, https, dtls and the rtmp TLS/crypt variants
    # must all be missing.
    protocols=$(nm -a "$binary" 2>/dev/null | grep -E -o '_ff_[a-z0-9_]+_protocol$' | sed -E 's/^_ff_//; s/_protocol$//' | sort -u)
    banned=$(echo "$protocols" | grep -E -x 'crypto|srtp|tls|https|dtls|rtmps|rtmpe|rtmpte|rtmpts|ffrtmpcrypt|gophers' | tr '\n' ' ')
    printf '%-36s %6.1f MB  TLS/SRTP/crypto symbols %d  TLS strings %d  non-Apple libraries %s  banned protocols %s\n' \
        "$slice" "$(echo "$size / 1048576" | bc -l)" "$found_symbols" "$found_strings" "${foreign:-none}" "${banned:-none}"
    if [ "$found_symbols" -ne 0 ] || [ "$found_strings" -ne 0 ] || [ -n "$foreign" ] || [ -n "$banned" ]; then
        nm -a "$binary" 2>/dev/null | grep -E "$symbols" | head -5 | sed 's/^/    symbol: /'
        strings -a "$binary" | grep -v "$ignore" | grep -E "$strings" | sort | uniq -c | sort -rn | head -5 | sed 's/^/    string: /'
        status=1
    fi
done
[ $status -eq 0 ] && echo "clean: no TLS library, SRTP or crypto protocol in any slice" || echo "NOT CLEAN"
exit $status
