#!/usr/bin/env bash
# 交叉编译 FanchmWRT 用户态守护进程 fwxd + libfwx_common（aarch64 musl，静态链接）
# 用法：03-fwxd.sh <fanchmwrt 源码树> [输出目录]
#   例如：03-fwxd.sh ~/src/fwx-25.12.6
set -euo pipefail

FWX="${1:?用法: 03-fwxd.sh <fanchmwrt 源码树> [输出目录]}"
OUTDIR="${2:-$HOME/build/fwx-out}"
TC="$HOME/tools/aarch64-linux-musl-cross"
PREFIX="${PREFIX:-$HOME/build/musl-deps/sysroot}"
CC="$TC/bin/aarch64-linux-musl-gcc"
AR="$TC/bin/aarch64-linux-musl-ar"

FCM="$FWX/package/fcm"
SRC="$FCM/fwxd/src"
COM="$FCM/libfwx_common/src"
SQLITE="${SQLITE_DIR:-$HOME/build/sqlite}"
HERE="$(cd "$(dirname "$0")" && pwd)"
STUB="$HERE/../patches/fwxd/fwx_feature_online_stub.c"
[ -d "$SRC" ] || { echo "找不到 fwxd 源码：$SRC" >&2; exit 1; }
[ -f "$SQLITE/sqlite3.c" ] || { echo "找不到 sqlite3 源码：$SQLITE/sqlite3.c" >&2; exit 1; }
[ -f "$STUB" ] || { echo "找不到 feature_online stub：$STUB" >&2; exit 1; }

mkdir -p "$OUTDIR/obj" "$OUTDIR/lib"
CFLAGS="-O2 -g0 -std=gnu99 -fno-strict-aliasing -D_GNU_SOURCE \
 -I$PREFIX/include -I$PREFIX/include/json-c \
 -I$SRC -I$COM -I$FCM/fwxd/files -I$SQLITE -Wno-implicit-function-declaration"

echo "== sqlite3 =="
"$CC" $CFLAGS -DNDEBUG -DSQLITE_THREADSAFE=1 -DSQLITE_OMIT_LOAD_EXTENSION \
  -DSQLITE_ENABLE_COLUMN_METADATA -c "$SQLITE/sqlite3.c" -o "$OUTDIR/obj/sqlite3.o"

echo "== libfwx_common =="
for f in "$COM"/*.c; do
  "$CC" $CFLAGS -fPIC -c "$f" -o "$OUTDIR/obj/com_$(basename "${f%.c}").o"
done
"$AR" rcs "$OUTDIR/lib/libfwx_common.a" "$OUTDIR"/obj/com_*.o

echo "== fwxd =="
OBJS="fwx_user fwx_netlink fwx_ubus fwx_stat fwx_config fwx_feature \
 fwx_custom_feature fwx_utils main fwx_app_filter fwx_mac_filter fwx_record fwx_common \
 fwx_system fwx_network fwx_firewall fwx_wireless fwx_ddns check_main fwx_user_summary fwx_fastnat"
for o in $OBJS; do
  "$CC" $CFLAGS -c "$SRC/$o.c" -o "$OUTDIR/obj/$o.o"
done
# 在线规则库更新：有静态 libcurl（09-curl.sh）就编真实现，否则用 stub
CURL_LIBS=""
if [ -f "$PREFIX/lib/libcurl.a" ] && [ "${USE_CURL:-1}" != 0 ]; then
  echo "  -> 启用在线规则库更新（libcurl + mbedTLS）"
  "$CC" $CFLAGS -c "$SRC/fwx_feature_online.c" -o "$OUTDIR/obj/fwx_feature_online.o"
  CURL_LIBS="-lcurl -lmbedtls -lmbedx509 -lmbedcrypto"
else
  echo "  -> 在线规则库更新关闭（未找到 libcurl.a）"
  "$CC" $CFLAGS -I"$SRC" -c "$STUB" -o "$OUTDIR/obj/fwx_feature_online.o"
fi

"$CC" -static -o "$OUTDIR/fwxd" "$OUTDIR"/obj/*.o \
  -L"$OUTDIR/lib" -lfwx_common \
  -L"$PREFIX/lib" -lubus -lubox -lblobmsg_json -luci -ljson-c $CURL_LIBS \
  -lm -lpthread

echo
"$TC/bin/aarch64-linux-musl-readelf" -h "$OUTDIR/fwxd" | grep -E "Class|Machine|Type"
ls -l "$OUTDIR/fwxd"