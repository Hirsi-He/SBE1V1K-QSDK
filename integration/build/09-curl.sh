#!/usr/bin/env bash
# 为 aarch64 musl 静态编译 mbedTLS + libcurl（fwxd 在线特征库更新用）
# 用法：09-curl.sh <源码根目录>（需要有 mbedtls-*、curl-* 源码目录）
set -euo pipefail

SRC="${1:?用法: 09-curl.sh <源码根目录>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
TC="$HOME/tools/aarch64-linux-musl-cross"
CMAKE="$HOME/tools/cmake-3.31.6-linux-x86_64/bin/cmake"
OUT="${OUT:-$HOME/build/musl-deps}"
PREFIX="$OUT/sysroot"

MBED="$(find "$SRC" -maxdepth 1 -type d -name 'mbedtls-*' | sort | tail -1)"
CURL="$(find "$SRC" -maxdepth 1 -type d -name 'curl-*' | sort | tail -1)"
[ -n "$MBED" ] || { echo "找不到 mbedtls 源码" >&2; exit 1; }
[ -n "$CURL" ] || { echo "找不到 curl 源码" >&2; exit 1; }

export PATH="$TC/bin:$PATH"

echo "== mbedTLS =="
rm -rf "$OUT/mbedtls-build"
"$CMAKE" -S "$MBED" -B "$OUT/mbedtls-build" \
  -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER="$TC/bin/aarch64-linux-musl-gcc" \
  -DCMAKE_AR="$TC/bin/aarch64-linux-musl-ar" \
  -DCMAKE_RANLIB="$TC/bin/aarch64-linux-musl-ranlib" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release \
  -DENABLE_PROGRAMS=OFF -DENABLE_TESTING=OFF \
  -DUSE_SHARED_MBEDTLS_LIBRARY=OFF -DUSE_STATIC_MBEDTLS_LIBRARY=ON >/dev/null
"$CMAKE" --build "$OUT/mbedtls-build" -j"$(nproc)" >/dev/null
"$CMAKE" --install "$OUT/mbedtls-build" >/dev/null

echo "== curl =="
cd "$CURL"
[ -x configure ] || { echo "curl 源码缺少 configure（请用 release tarball）" >&2; exit 1; }
make distclean >/dev/null 2>&1 || true
CC="$TC/bin/aarch64-linux-musl-gcc" \
AR="$TC/bin/aarch64-linux-musl-ar" \
RANLIB="$TC/bin/aarch64-linux-musl-ranlib" \
STRIP="$TC/bin/aarch64-linux-musl-strip" \
./configure --host=aarch64-linux-musl --prefix="$PREFIX" \
  --disable-shared --enable-static \
  --with-mbedtls="$PREFIX" \
  --without-zlib --without-brotli --without-zstd --without-libpsl \
  --without-libidn2 --disable-ldap --disable-ldaps --disable-manual \
  --disable-rtsp --disable-dict --disable-telnet --disable-tftp \
  --disable-pop3 --disable-imap --disable-smtp --disable-gopher \
  --enable-ipv6 --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
  >/tmp/curl-configure.log 2>&1 || { tail -30 /tmp/curl-configure.log; exit 1; }
make -j"$(nproc)" >/tmp/curl-make.log 2>&1 || { tail -30 /tmp/curl-make.log; exit 1; }
make install >/dev/null

echo
ls -l "$PREFIX/lib/libcurl.a" "$PREFIX/lib/libmbedtls.a" "$PREFIX/lib/libmbedx509.a" "$PREFIX/lib/libmbedcrypto.a"