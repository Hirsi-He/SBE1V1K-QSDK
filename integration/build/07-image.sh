#!/usr/bin/env bash
# 用 QSDK 底包 + FanchmWRT 覆盖层生成可刷固件（不重编内核，板级不变）
#
#   底包支持两种格式：
#     1) prebuilt/base-v104-open.bin（sysupgrade tar，内含 kernel/root）
#     2) *-raw.bin（kernel FIT 在 0，rootfs squashfs 在偏移 7168000）
#
#   产物：*-sysupgrade.bin（tar）和 *-raw.bin（chainloader http_recovery 用）
#
# 用法：07-image.sh <底包> <覆盖层目录> [输出目录]
set -euo pipefail

BASE="${1:?用法: 07-image.sh <底包 tar 或 raw> <rootfs-overlay> [输出目录]}"
OVERLAY="${2:?缺少 rootfs 覆盖层（先跑 05-stage.sh 或 rebuild.sh）}"
OUT="${3:-$PWD/out}"
WORK="${WORK:-$HOME/build/image-work}"
VER="${VER:-fanchmwrt-26.11}"
KERNEL_OFFSET=7168000

[ -f "$BASE" ]  || { echo "底包不存在：$BASE" >&2; exit 1; }
[ -d "$OVERLAY" ] || { echo "覆盖层不存在：$OVERLAY" >&2; exit 1; }
command -v unsquashfs >/dev/null || { echo "需要 squashfs-tools" >&2; exit 1; }
command -v mksquashfs >/dev/null || { echo "需要 squashfs-tools" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK/base" "$OUT"

BOARD=""
if tar -tf "$BASE" >/dev/null 2>&1 && tar -tf "$BASE" | grep -q 'sysupgrade-.*/root$'; then
  echo "== 底包：sysupgrade tar =="
  tar -xf "$BASE" -C "$WORK/base"
  ROOTDIR="$(find "$WORK/base" -maxdepth 1 -type d -name 'sysupgrade-*' | head -1)"
  cp "$ROOTDIR/kernel" "$WORK/kernel.fit"
  cp "$ROOTDIR/root"   "$WORK/root.squashfs"
  [ -f "$ROOTDIR/CONTROL" ] && BOARD="$(sed -n 's/^BOARD=//p' "$ROOTDIR/CONTROL" | head -1)"
else
  echo "== 底包：raw 镜像 =="
  head -c "$KERNEL_OFFSET" "$BASE" > "$WORK/kernel.fit"
  tail -c +$((KERNEL_OFFSET + 1)) "$BASE" > "$WORK/root.squashfs"
fi
ls -l "$WORK/kernel.fit" "$WORK/root.squashfs"

echo "== 解包 rootfs =="
unsquashfs -no-progress -d "$WORK/rootfs" "$WORK/root.squashfs" >/dev/null
[ -f "$WORK/rootfs/www/index.html" ] || { echo "rootfs 解包不完整（缺 www/index.html）" >&2; exit 1; }

echo "== 叠加 FanchmWRT =="
cp -a "$OVERLAY/." "$WORK/rootfs/"
[ -f "$WORK/rootfs/www/index.html" ] || { echo "覆盖后 www/index.html 丢失" >&2; exit 1; }

echo "== 重新打包 squashfs =="
mksquashfs "$WORK/rootfs" "$WORK/new-root.squashfs" \
  -comp xz -b 262144 -noappend -all-root -no-xattrs -no-progress >/dev/null
ls -l "$WORK/new-root.squashfs"

echo "== 生成 sysupgrade tar =="
SU="$WORK/sysupgrade-sbe1v1k"
mkdir -p "$SU"
cp "$WORK/kernel.fit" "$SU/kernel"
cp "$WORK/new-root.squashfs" "$SU/root"
BOARD="${BOARD:-qcom,ipq9574-ap-al02-c4}"
echo "BOARD=$BOARD" > "$SU/CONTROL"
tar -C "$WORK" -cf "$OUT/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-${VER}.bin" sysupgrade-sbe1v1k

echo "== 生成 raw =="
{
  cat "$WORK/kernel.fit"
  head -c $((KERNEL_OFFSET - $(stat -c%s "$WORK/kernel.fit"))) /dev/zero
  cat "$WORK/new-root.squashfs"
} > "$OUT/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-${VER}-raw.bin"

echo
echo "== 产物（$OUT）=="
ls -l "$OUT"/*.bin
sha256sum "$OUT"/*.bin