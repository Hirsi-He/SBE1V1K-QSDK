#!/usr/bin/env bash
# 编译移植版 fwx.ko（FanchmWRT 应用过滤/MAC 过滤内核模块）
#
# 与上游的区别：不再使用内核补丁给 struct nf_conn 增加的 fwx_data 字段，
# 每连接状态改由模块内部哈希表保存（fwx_ct_store.c），因此可以跑在
# QSDK 的预编译内核上，不会破坏 ecm/nss 模块的 ABI。
#
# 用法：04-kmod.sh <fanchmwrt 源码树> [内核构建树] [输出目录]
#   内核构建树默认 ~/build/linux-6.6（QSDK 6.6.116+，modules_prepare 过）
set -euo pipefail

FWX="${1:?用法: 04-kmod.sh <fanchmwrt 源码树> [内核构建树] [输出目录]}"
KDIR="${2:-$HOME/build/linux-6.6}"
OUTDIR="${3:-$HOME/build/fwx-out}"
HERE="$(cd "$(dirname "$0")" && pwd)"
PATCHDIR="$HERE/../patches/fwx-kmod"
WORK="${WORK:-$HOME/build/fwx-port}"

[ -d "$FWX/package/fcm/fwx/src" ] || { echo "找不到 fwx 模块源码" >&2; exit 1; }

# 没有 QSDK 内核构建树时，退回仓库里的预编译模块（与 prebuilt 底包匹配）
if [ ! -f "$KDIR/Makefile" ]; then
  PRE="$HERE/../prebuilt/rootfs-overlay.tar.gz"
  if [ -f "$PRE" ]; then
    echo "== 未找到内核树 $KDIR，使用预编译 fwx.ko =="
    mkdir -p "$OUTDIR"
    TMPX="$(mktemp -d)"
    tar xzf "$PRE" -C "$TMPX" ./lib/modules/6.6.116+/fwx.ko 2>/dev/null || \
      tar xzf "$PRE" -C "$TMPX" lib/modules/6.6.116+/fwx.ko
    cp "$TMPX/lib/modules/6.6.116+/fwx.ko" "$OUTDIR/fwx.ko"
    rm -rf "$TMPX"
    ls -l "$OUTDIR/fwx.ko"
    exit 0
  fi
  echo "找不到内核构建树：$KDIR（也没有 prebuilt/fwx.ko）" >&2
  exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK"
cp -a "$FWX/package/fcm/fwx/src/." "$WORK/"
cp -f "$PATCHDIR/fwx_ct_store.c" "$PATCHDIR/fwx_ct_store.h" "$WORK/"

echo "== 应用移植补丁 =="
( cd "$WORK" && patch -p1 --no-backup-if-mismatch < "$PATCHDIR/fwx-port.patch" )
# 上游 Makefile 是 CRLF，直接追加一行（不必打补丁）
printf 'fwx-objs += fwx_ct_store.o\n' >> "$WORK/Makefile"
# 启动横幅从默认 KERN_WARNING 降到 KERN_INFO，避免开机日志误报
sed -i 's/printk("fwx:/printk(KERN_INFO "fwx:/g' "$WORK/fwx_main.c"

echo "== 编译 fwx.ko =="
make -C "$KDIR" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M="$WORK" \
  EXTRA_CFLAGS="-Wno-declaration-after-statement -Wno-strict-prototypes \
  -Wno-unused-variable -Wno-implicit-fallthrough -Wno-missing-braces \
  -Wno-parentheses -Wno-format -Wno-missing-prototypes \
  -Wno-missing-declarations -Wno-misleading-indentation" \
  KCFLAGS="-Wframe-larger-than=4096" \
  KBUILD_MODPOST_WARN=1 modules

mkdir -p "$OUTDIR"
cp -f "$WORK/fwx.ko" "$OUTDIR/fwx.ko"
echo
ls -l "$OUTDIR/fwx.ko"
"$HOME/tools/aarch64-linux-musl-cross/bin/aarch64-linux-musl-readelf" -p .modinfo "$OUTDIR/fwx.ko" 2>/dev/null | grep -E "vermagic|name=" || true