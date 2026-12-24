#!/usr/bin/env bash
# 从源码重建 FanchmWRT 用户态并出固件
#
# 用法：
#   ./integration/build/00-fetch-sources.sh        # 拉上游源码（不含 QSDK）
#   ./integration/build/build-all.sh [源码根目录]
#
# 源码根目录需包含：fwx-26.11、fwx-packages、libubox、ubus、uci、json-c、
# mbedtls-*、curl-*、lua-5.1.5（00-fetch-sources.sh 会准备好）。
#
# fwx.ko 需要 QSDK 内核构建树（~/build/linux-6.6）；没有时自动用
# integration/prebuilt 里的预编译模块（见 04-kmod.sh）。
set -euo pipefail

SRC="${1:-$HOME/src}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
BIN="${OUT:-$HOME/build/fwx-out}"
OVERLAY="${OVERLAY:-$HOME/build/rootfs-overlay}"
BASE_IMG="${BASE_IMG:-$ROOT/prebuilt/base-v104-open.bin}"
OUT_DIR="${OUT_DIR:-$ROOT/out}"

[ -d "$SRC/fwx-26.11" ] || { echo "缺少 $SRC/fwx-26.11（先跑 00-fetch-sources.sh）" >&2; exit 1; }

"$HERE/00-toolchain.sh"
"$HERE/02-deps.sh" "$SRC"
"$HERE/09-curl.sh" "$SRC"                 # 在线特征库（libcurl + mbedTLS 静态）
"$HERE/03-fwxd.sh" "$SRC/fwx-26.11" "$BIN"
"$HERE/04-kmod.sh" "$SRC/fwx-26.11" "${KDIR:-$HOME/build/linux-6.6}" "$BIN"
"$HERE/06-luci-lua.sh" "$SRC/uci" "${LUA_SRC:-$SRC/lua-5.1.5}" "$BIN"
"$HERE/08-i18n.sh" "$SRC/fwx-packages" "$BIN"
OUT="$OVERLAY" "$HERE/05-stage.sh" "$SRC/fwx-26.11" "$SRC/fwx-packages" "$BIN"

# 底包分卷自动拼装
if [ ! -f "$BASE_IMG" ]; then
  TMPBASE="$(mktemp)"
  cat "$ROOT"/prebuilt/base-v104-open.bin.part* > "$TMPBASE"
  EXPECT=5a07685d52a754e752fb58c8e5f3219c86359487fa339d94022cb7a67a88bd36
  GOT="$(sha256sum "$TMPBASE" | cut -d' ' -f1)"
  [ "$GOT" = "$EXPECT" ] || { echo "底包校验失败：$GOT" >&2; rm -f "$TMPBASE"; exit 1; }
  BASE_IMG="$TMPBASE"
fi

"$HERE/07-image.sh" "$BASE_IMG" "$OVERLAY" "$OUT_DIR"
echo "完成：$OUT_DIR"