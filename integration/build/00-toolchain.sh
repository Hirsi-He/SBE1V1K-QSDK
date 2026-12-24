#!/usr/bin/env bash
# 准备交叉编译工具链（无需 root）：
#   - aarch64-linux-musl-cross（musl.cc，目标 rootfs 是 musl）
#   - 独立 cmake（json-c/libubox/ubus/uci 用 CMake 构建，且不能依赖系统包）
# 产物：$HOME/tools/aarch64-linux-musl-cross、$HOME/tools/cmake-<ver>-linux-x86_64
set -euo pipefail

HOME_DIR="${HOME:?}"
TOOLS="$HOME_DIR/tools"
MUSL_VER_URL="https://musl.cc/aarch64-linux-musl-cross.tgz"
CMAKE_URL="https://github.com/Kitware/CMake/releases/download/v3.31.6/cmake-3.31.6-linux-x86_64.tar.gz"

mkdir -p "$TOOLS"
cd "$TOOLS"

if [ ! -x "$TOOLS/aarch64-linux-musl-cross/bin/aarch64-linux-musl-gcc" ]; then
  echo "== 下载 musl 交叉工具链 =="
  curl -fSL -o musl-cross.tgz "$MUSL_VER_URL"
  tar xzf musl-cross.tgz
fi

if [ ! -x "$TOOLS/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  echo "== 下载独立 cmake =="
  curl -fSL -o cmake.tgz "$CMAKE_URL"
  tar xzf cmake.tgz
fi

"$TOOLS/aarch64-linux-musl-cross/bin/aarch64-linux-musl-gcc" --version | head -1
"$TOOLS/cmake-3.31.6-linux-x86_64/bin/cmake" --version | head -1
echo "OK"