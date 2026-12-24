#!/usr/bin/env bash
# 用 v104 QSDK 底包 + FanchmWRT 覆盖层生成可刷固件（不重编内核，板级不变）
#
#   raw 布局：kernel FIT 在 0，rootfs squashfs 在偏移 7340032（7 MiB）
#             这是 chainloader http_recovery mainline raw 校验要求的边界。
#   tar 布局：sysupgrade-sbe1v1k/CONTROL 必须排在 kernel/root 之前，
#             否则 chainloader 网页会拒绝（CONTROL must precede kernel）。
#   产物：*-sysupgrade.bin（tar）和 *-raw.bin（chainloader http_recovery 用）
#
# 用法：07-image.sh <底包 tar 或 raw> <覆盖层目录> [输出目录]
set -euo pipefail

BASE="${1:?用法：07-image.sh <底包 tar 或 raw> <rootfs-overlay> [输出目录]}"
OVERLAY="${2:?缺少 rootfs 覆盖层（先跑 05-stage.sh）}"
OUT="${3:-$PWD/out}"
WORK="${WORK:-$HOME/build/image-work}"
VER="${VER:-fanchmwrt-26.11}"
KERNEL_OFFSET=7340032   # 7 MiB（0x700000），与 0:HLOS 分区大小一致

[ -f "$BASE" ] || { echo "底包不存在：$BASE" >&2; exit 1; }
[ -d "$OVERLAY" ] || { echo "覆盖层不存在：$OVERLAY" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK" "$WORK/base" "$OUT"

echo "== 拆分底包 =="
TAR_LIST="$(tar -tf "$BASE" 2>/dev/null || true)"
if printf '%s\n' "$TAR_LIST" | grep -q 'sysupgrade-.*/root$'; then
  echo "底包：sysupgrade tar"
  tar -xf "$BASE" -C "$WORK/base"
  ROOTDIR="$(find "$WORK/base" -maxdepth 1 -type d -name 'sysupgrade-*' | head -1)"
  cp "$ROOTDIR/kernel" "$WORK/kernel.fit"
  cp "$ROOTDIR/root"   "$WORK/root.squashfs"
else
  echo "底包：raw 镜像"
  # 旧版 raw 的 squashfs 在 7168000，新版在 7340032；按实际 SquashFS 魔数定位
  SQ_OFFSET="$(grep -abo 'hsqs' "$BASE" | head -1 | cut -d: -f1)"
  [ -n "$SQ_OFFSET" ] || { echo "底包里找不到 SquashFS 魔数" >&2; exit 1; }
  head -c "$SQ_OFFSET" "$BASE" > "$WORK/kernel.fit"
  tail -c +$((SQ_OFFSET + 1)) "$BASE" > "$WORK/root.squashfs"
fi
[ "$(head -c 4 "$WORK/root.squashfs")" = "hsqs" ] || { echo "rootfs 不是 SquashFS" >&2; exit 1; }
# 可选：用另编的 kernel FIT（含 DTB）替换底包内核；大小仍须 <= 7 MiB
if [ -n "${KERNEL_FIT:-}" ]; then
  [ -f "$KERNEL_FIT" ] || { echo "KERNEL_FIT 不存在：$KERNEL_FIT" >&2; exit 1; }
  cp -f "$KERNEL_FIT" "$WORK/kernel.fit"
fi
ls -l "$WORK/kernel.fit" "$WORK/root.squashfs"

echo "== 解包 rootfs =="
unsquashfs -no-progress -d "$WORK/rootfs" "$WORK/root.squashfs" >/dev/null
[ -f "$WORK/rootfs/www/index.html" ] || { echo "rootfs 解包不完整（缺 www/index.html）" >&2; exit 1; }

echo "== 叠加 FanchmWRT =="
cp -a "$OVERLAY/." "$WORK/rootfs/"
# SBE1V1K: 开发固件不启用授权校验：部分底包 rootfs 自带 80/85/S10 授权脚本；
# chainloader mainline raw 会整分区擦除 p27（含尾部授权块），保留脚本会在
# S10 恢复失败时于 S20 网络前死循环，表现为已启动但 192.168.10.1/DHCP/WiFi 全无。
rm -f "$WORK/rootfs/lib/preinit/80_sbe_license_restore" \
      "$WORK/rootfs/lib/preinit/85_sbe_license" \
      "$WORK/rootfs/etc/init.d/sbe1v1k-license-guard" \
      "$WORK/rootfs/etc/rc.d/S10sbe1v1k-license-guard"
# SBE1V1K: 未使用的 stock 服务不随机启动（单 WAN，无 mwan3 / PPPoE relay / PTP / Avahi）
rm -f "$WORK/rootfs/etc/rc.d/S19mwan3" \
      "$WORK/rootfs/etc/rc.d/S50pppoe-relay" \
      "$WORK/rootfs/etc/rc.d/K50pppoe-relay" \
      "$WORK/rootfs/etc/rc.d/S50pppoe-server" \
      "$WORK/rootfs/etc/rc.d/K50pppoe-server" \
      "$WORK/rootfs/etc/rc.d/S99ptp" \
      "$WORK/rootfs/etc/rc.d/K10ptp" \
      "$WORK/rootfs/etc/rc.d/S61avahi-daemon" \
      "$WORK/rootfs/etc/rc.d/S98samba4" \
      "$WORK/rootfs/etc/rc.d/K05samba4" \
      "$WORK/rootfs/etc/rc.d/S98trymodedone"
# odhcpd 的 piofolder 在 /tmp 上每次启动写文件都会报 rfc9096 piofile warn
sed -i '/option piofolder/d' "$WORK/rootfs/etc/config/dhcp" 2>/dev/null || true
# 覆盖层里的文件属主不可靠，统一成 root:root 由 mksquashfs -all-root 处理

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
# 与 v104 底包保持一致（注意 /tmp/sysinfo/board_name 是 askey,sbe1v1k，
# 但 QSDK 的 sysupgrade 镜像 CONTROL 一直用下面这个值）
BOARD="${BOARD:-qcom,ipq9574-ap-al02-c4}"
printf 'BOARD=%s\n' "$BOARD" > "$SU/CONTROL"
# 显式按顺序打包：CONTROL 必须在 kernel 之前（chainloader 要求）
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
echo "== 产物 =="
ls -l "$OUT"
sha256sum "$OUT"/*.bin
grep -abo 'hsqs' "$OUT/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-${VER}-raw.bin" | head -1
