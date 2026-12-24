#!/usr/bin/env bash
# 编译 Lua 版 uci 绑定（/usr/lib/lua/uci.so）
# 设备没有 libuci-lua，而 rule_manager（家长控制时间规则）需要 require "uci"。
# 用法：06-luci-lua.sh <uci 源码目录> <lua 5.1 源码目录> [输出目录]
set -euo pipefail

UCI="${1:?用法: 06-luci-lua.sh <uci 源码> <lua-5.1 源码> [输出目录]}"
LUA="${2:?缺少 lua-5.1 源码目录（含 src/lua.h）}"
OUTDIR="${3:-$HOME/build/fwx-out}"
TC="$HOME/tools/aarch64-linux-musl-cross"
PREFIX="${PREFIX:-$HOME/build/musl-deps/sysroot}"
CC="$TC/bin/aarch64-linux-musl-gcc"

[ -f "$UCI/lua/uci.c" ] || { echo "找不到 $UCI/lua/uci.c" >&2; exit 1; }
[ -f "$LUA/src/lua.h" ] || { echo "找不到 $LUA/src/lua.h" >&2; exit 1; }

mkdir -p "$OUTDIR"
# 故意不链 -llua：符号由运行时已加载的 liblua5.1 提供（与 OpenWrt 的做法一致）
"$CC" -shared -fPIC -O2 -std=gnu99 -Wall \
  -I"$UCI" -I"$UCI/lua" -I"$PREFIX/include" -I"$LUA/src" \
  "$UCI/lua/uci.c" \
  "$PREFIX/lib/libuci.a" "$PREFIX/lib/libubox.a" "$PREFIX/lib/libblobmsg_json.a" \
  -o "$OUTDIR/uci.so"

ls -l "$OUTDIR/uci.so"
"$TC/bin/aarch64-linux-musl-readelf" -d "$OUTDIR/uci.so" | grep -E "NEEDED|SONAME" || true