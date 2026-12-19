#!/usr/bin/env bash
# 拉取“从源码重建”需要的全部上游源码（不包含 QSDK）
# 用法：00-fetch-sources.sh [源码根目录，默认 ~/src]
set -euo pipefail

SRC="${1:-$HOME/src}"
mkdir -p "$SRC"
cd "$SRC"

clone() {
  url="$1"; dir="$2"; branch="$3"; mode="$4"
  [ -d "$dir/.git" ] && { echo "已存在 $dir"; return 0; }
  echo "== clone $dir =="
  if [ "$mode" = sparse ]; then
    git clone --depth 1 --filter=blob:none --sparse -b "$branch" "$url" "$dir"
    ( cd "$dir" && git sparse-checkout set package feeds include )
  else
    git clone --depth 1 -b "$branch" "$url" "$dir"
  fi
}

# FanchmWRT：主树（只取 package/feeds/include，约 35MB）+ 应用包
clone https://github.com/fanchmwrt/fanchmwrt-snapshot.git fwx-26.11 fanchmwrt-26.11 sparse
clone https://github.com/fanchmwrt/fanchmwrt-packages.git fwx-packages main full

# fwxd 依赖（OpenWrt 基础库）
clone https://github.com/openwrt/libubox.git libubox master full
clone https://github.com/openwrt/ubus.git ubus master full
clone https://github.com/openwrt/uci.git uci master full
clone https://github.com/json-c/json-c.git json-c json-c-0.18-20240915 full

# LuCI（只需要 luci-base/src 里的 po2lmo）
if [ ! -d luci/.git ]; then
  git clone --depth 1 --filter=blob:none --sparse https://github.com/openwrt/luci.git luci
  ( cd luci && git sparse-checkout set modules/luci-base/src )
fi

# 在线特征库：mbedTLS + curl（release tarball，含 configure）
cd "$SRC"
if [ ! -d mbedtls-3.6.2 ]; then
  curl -fSL -o mbedtls.tar.bz2 \
    https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.2/mbedtls-3.6.2.tar.bz2
  tar xjf mbedtls.tar.bz2
fi
if [ ! -d curl-8.11.1 ]; then
  curl -fSL -o curl.tar.gz https://curl.se/download/curl-8.11.1.tar.gz
  tar xzf curl.tar.gz
fi

# Lua 5.1 头文件（uci.so 用）
if [ ! -d lua-5.1.5 ]; then
  curl -fSL -o lua.tar.gz https://www.lua.org/ftp/lua-5.1.5.tar.gz
  tar xzf lua.tar.gz
fi

# SQLite amalgamation（fwxd 统计库）
if [ ! -f "$HOME/build/sqlite/sqlite3.c" ]; then
  echo "== sqlite amalgamation =="
  mkdir -p "$HOME/build"
  if command -v unzip >/dev/null 2>&1; then
    curl -fSL -o /tmp/sqlite.zip https://www.sqlite.org/2024/sqlite-amalgamation-3450100.zip
    rm -rf "$HOME/build/sqlite"; mkdir -p "$HOME/build/sqlite"
    unzip -q -o /tmp/sqlite.zip -d /tmp/sqlite-src
    cp /tmp/sqlite-src/sqlite-amalgamation-3450100/sqlite3.c \
       /tmp/sqlite-src/sqlite-amalgamation-3450100/sqlite3.h "$HOME/build/sqlite/"
  else
    echo "缺少 unzip：请 apt install unzip 后重跑，或手动把 sqlite3.c/sqlite3.h 放到 $HOME/build/sqlite/" >&2
    exit 1
  fi
fi

echo
echo "源码就绪：$SRC"
echo "下一步：./integration/build/build-all.sh $SRC"