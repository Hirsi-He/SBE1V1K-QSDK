#!/usr/bin/env bash
# 为 aarch64 musl 静态编译 fwxd 依赖：json-c / libubox / ubus / uci
# 用法：02-deps.sh <源码根目录，默认 ~/src>
# 依赖：00-toolchain.sh 已执行；源码已在 <src>/json-c、libubox、ubus、uci
set -euo pipefail

SRC="${1:-$HOME/src}"
HERE="$(cd "$(dirname "$0")" && pwd)"
TC="$HOME/tools/aarch64-linux-musl-cross"
CMAKE="$HOME/tools/cmake-3.31.6-linux-x86_64/bin/cmake"
OUT="${OUT:-$HOME/build/musl-deps}"
PREFIX="$OUT/sysroot"

export PATH="$TC/bin:$PATH"

# 本机没有 pkg-config；用 shim 满足 CMake FindPkgConfig
SHIM="$OUT/bin/pkg-config"
mkdir -p "$OUT/bin"
cp "$HERE/pkg-config-shim.sh" "$SHIM"
chmod +x "$SHIM"
export PKG_CONFIG_EXECUTABLE="$SHIM"
export PKG_PREFIX="$PREFIX"

COMMON=(
  -DPKG_CONFIG_EXECUTABLE="$SHIM"
  -DCMAKE_SYSTEM_NAME=Linux
  -DCMAKE_SYSTEM_PROCESSOR=aarch64
  -DCMAKE_C_COMPILER="$TC/bin/aarch64-linux-musl-gcc"
  -DCMAKE_CXX_COMPILER="$TC/bin/aarch64-linux-musl-g++"
  -DCMAKE_AR="$TC/bin/aarch64-linux-musl-ar"
  -DCMAKE_RANLIB="$TC/bin/aarch64-linux-musl-ranlib"
  -DCMAKE_STRIP="$TC/bin/aarch64-linux-musl-strip"
  -DCMAKE_INSTALL_PREFIX="$PREFIX"
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_FIND_ROOT_PATH="$TC/aarch64-linux-musl;$PREFIX"
  -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
  -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH
  -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH
  -DCMAKE_PREFIX_PATH="$PREFIX"
)

mkdir -p "$OUT" "$PREFIX"

build() {
  name="$1"; srcdir="$2"; shift 2
  echo "== $name =="
  rm -rf "$OUT/$name"
  "$CMAKE" -S "$srcdir" -B "$OUT/$name" "${COMMON[@]}" "$@" >/dev/null
  "$CMAKE" --build "$OUT/$name" -j"$(nproc)" >/dev/null
  "$CMAKE" --install "$OUT/$name" >/dev/null
}

echo "== json-c =="
build json-c "$SRC/json-c" \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON -DBUILD_APPS=OFF \
  -DBUILD_TESTING=OFF -DDISABLE_WERROR=ON -DENABLE_THREADING=ON \
  -DDISABLE_EXTRA_LIBS=ON

echo "== libubox =="
build libubox "$SRC/libubox" \
  -DBUILD_LUA=OFF -DBUILD_EXAMPLES=OFF -DBUILD_STATIC=ON -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_PREFIX_PATH="$PREFIX"

echo "== ubus =="
build ubus "$SRC/ubus" \
  -DBUILD_LUA=OFF -DBUILD_EXAMPLES=OFF -DBUILD_STATIC=ON -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_PREFIX_PATH="$PREFIX"

echo "== uci =="
build uci "$SRC/uci" \
  -DBUILD_LUA=OFF -DBUILD_STATIC=ON \
  -DCMAKE_PREFIX_PATH="$PREFIX"

# uci 的 CMake 只安装 .so；静态库和头文件在这里补装（fwxd 要静态链接）
cp -f "$OUT/uci/libuci.a" "$PREFIX/lib/libuci.a"
cp -f "$SRC/uci/uci.h" "$PREFIX/include/uci.h"
cp -f "$SRC/uci/ucimap.h" "$PREFIX/include/ucimap.h"

echo
echo "== 产物 =="
find "$PREFIX" -maxdepth 3 -name '*.a' -o -maxdepth 3 -name '*.so*' | sort