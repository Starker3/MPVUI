#!/bin/bash
#
# Starkfin is subject to the terms of the Mozilla Public
# License, v2.0. If a copy of the MPL was not distributed with this
# file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (c) 2026 Starkfin contributors
#
# Checks a Libmpv.xcframework for what Starkfin's build leaves out (NER-822): GnuTLS, nettle, GMP, Samba's
# libsmbclient with its Kerberos and hcrypto, OpenSSL, mbedTLS, and FFmpeg's SRTP. Every slice's binary is checked
# for symbols and strings, its linked libraries must all be Apple's, and FFmpeg's AES for HLS must still be there.
#
# Usage: check-libmpv.sh <Libmpv.xcframework>   Exit 0: clean. Exit 1: something found (printed).

set -u
xcf=${1:?usage: check-libmpv.sh <Libmpv.xcframework>}
[ -d "$xcf" ] || { echo "no such xcframework: $xcf" >&2; exit 2; }

# Symbol patterns: library prefixes as they appear in nm output.
symbols='gnutls_|_nettle_|__gmp|_smbc_|smb2cli|_krb5_|_hc_EVP|_SSL_new|_OPENSSL_|_mbedtls_|_libssh|srtp'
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
    # Kept on purpose: AES-128 HLS needs FFmpeg's crypto protocol and AES.
    aes=$(nm -a "$binary" 2>/dev/null | grep -E -c '_av_aes_crypt$|_ff_crypto_protocol$')
    printf '%-36s %6.1f MB  TLS/SRTP symbols %d  TLS strings %d  non-Apple libraries %s  HLS AES %s\n' \
        "$slice" "$(echo "$size / 1048576" | bc -l)" "$found_symbols" "$found_strings" "${foreign:-none}" "$([ "$aes" -eq 2 ] && echo yes || echo MISSING)"
    if [ "$found_symbols" -ne 0 ] || [ "$found_strings" -ne 0 ] || [ -n "$foreign" ] || [ "$aes" -ne 2 ]; then
        nm -a "$binary" 2>/dev/null | grep -E "$symbols" | head -5 | sed 's/^/    symbol: /'
        strings -a "$binary" | grep -v "$ignore" | grep -E "$strings" | sort | uniq -c | sort -rn | head -5 | sed 's/^/    string: /'
        status=1
    fi
done
[ $status -eq 0 ] && echo "clean: no TLS library or SRTP in any slice; HLS AES present" || echo "NOT CLEAN"
exit $status
