#!/usr/bin/env bash
# 用 QSDK 底包 + FanchmWRT 覆盖层生成可刷固件（不重编内核，板级不变）
#
#   底包支持两种格式：
#     1) prebuilt/base-v104-open.bin（sysupgrade tar，内含 kernel/root）
#     2) *-raw.bin（kernel FIT 在 0，其后是 rootfs squashfs）
#
#   产物：*-sysupgrade.bin（tar，CONTROL 在 kernel 之前）和 *-raw.bin
#         （chainloader http_recovery 用，rootfs 在 7 MiB 边界）
#
# 用法：07-image.sh <底包> <覆盖层目录> [输出目录]
set -euo pipefail

BASE="${1:?用法: 07-image.sh <底包 tar 或 raw> <rootfs-overlay> [输出目录]}"
OVERLAY="${2:?缺少 rootfs 覆盖层（先跑 05-stage.sh 或 rebuild.sh）}"
OUT="${3:-$PWD/out}"
WORK="${WORK:-$HOME/build/image-work}"
VER="${VER:-fanchmwrt-26.11}"
KERNEL_OFFSET=7340032   # 7 MiB（0x700000），chainloader mainline raw 校验边界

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
  # 旧版 raw 的 squashfs 在 7168000，新版在 7340032；按实际 SquashFS 魔数定位
  SQ_OFFSET="$(grep -abo 'hsqs' "$BASE" | head -1 | cut -d: -f1)"
  [ -n "$SQ_OFFSET" ] || { echo "底包里找不到 SquashFS 魔数" >&2; exit 1; }
  head -c "$SQ_OFFSET" "$BASE" > "$WORK/kernel.fit"
  tail -c +$((SQ_OFFSET + 1)) "$BASE" > "$WORK/root.squashfs"
fi
[ "$(head -c 4 "$WORK/root.squashfs")" = "hsqs" ] || { echo "rootfs 不是 SquashFS" >&2; exit 1; }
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
printf 'BOARD=%s\n' "$BOARD" > "$SU/CONTROL"
# 显式按顺序打包：chainloader 要求 CONTROL 先于 kernel
tar --format=ustar -C "$WORK" -cf "$OUT/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-${VER}.bin" \
  sysupgrade-sbe1v1k/CONTROL sysupgrade-sbe1v1k/kernel sysupgrade-sbe1v1k/root

echo "== 生成 raw =="
KSIZE="$(stat -c%s "$WORK/kernel.fit")"
[ "$KSIZE" -le "$KERNEL_OFFSET" ] || { echo "kernel.fit ($KSIZE) 超过 7 MiB 边界" >&2; exit 1; }
{
  cat "$WORK/kernel.fit"
  head -c $((KERNEL_OFFSET - KSIZE)) /dev/zero
  cat "$WORK/new-root.squashfs"
} > "$OUT/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-${VER}-raw.bin"

echo
echo "== 产物（$OUT）=="
ls -l "$OUT"/*.bin
sha256sum "$OUT"/*.bin
grep -abo 'hsqs' "$OUT/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-${VER}-raw.bin" | head -1