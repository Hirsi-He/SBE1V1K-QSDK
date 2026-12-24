#!/usr/bin/env bash
# 不依赖 QSDK 源码的快速打包：
# 以 prebuilt/ 里的“已编译基础镜像”为底包（kernel + rootfs，含驱动/软件包），
# 叠加 migration/rootfs 覆盖层，重新打 squashfs/tar/raw。
#
# 用法:
#   ./migration/repack.sh
#   BASE_IMG=/path/to/base.bin OVERLAY=/path/to/rootfs ./migration/repack.sh
#
# 这只改 rootfs（脚本/配置/文件/软件包）；kernel、已编译驱动保持底包版本。
# 要改内核/驱动/DTS/ath12k，必须用 QSDK 源码走 build.sh。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BASE_IMG="${BASE_IMG:-$ROOT/prebuilt/base-v104-open.bin}"
OVERLAY="${OVERLAY:-$HERE/rootfs}"
OUT_DIR="${OUT_DIR:-$ROOT/out}"
IMG_NAME="${IMG_NAME:-openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-repack}"
# 7 MiB（0x700000）：chainloader mainline raw 校验要求 SquashFS 恰好从这里开始
KERNEL_OFF=7340032

[ -d "$OVERLAY" ]  || { echo "overlay dir missing: $OVERLAY" >&2; exit 1; }
command -v unsquashfs >/dev/null || { echo "need squashfs-tools: apt install squashfs-tools" >&2; exit 1; }
command -v mksquashfs >/dev/null || { echo "need squashfs-tools: apt install squashfs-tools" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT_DIR"

# 基础镜像在仓库里以 3 个分卷保存（GitHub API 单次上传限制）；
# 没有完整文件时自动拼装并校验。
if [ ! -f "$BASE_IMG" ]; then
  if ls "$ROOT"/prebuilt/base-v104-open.bin.part* >/dev/null 2>&1; then
    echo "== 拼装基础镜像分卷 =="
    cat "$ROOT"/prebuilt/base-v104-open.bin.part* > "$WORK/base-v104-open.bin"
    BASE_IMG="$WORK/base-v104-open.bin"
    EXPECT=5a07685d52a754e752fb58c8e5f3219c86359487fa339d94022cb7a67a88bd36
    GOT=$(sha256sum "$BASE_IMG" | cut -d' ' -f1)
    [ "$GOT" = "$EXPECT" ] || { echo "base image checksum mismatch: $GOT" >&2; exit 1; }
  else
    echo "base image missing: $BASE_IMG" >&2; exit 1
  fi
fi

echo "== 解底包 =="
tar xf "$BASE_IMG" -C "$WORK"
D="$WORK/sysupgrade-sbe1v1k"
[ -f "$D/kernel" ] && [ -f "$D/root" ] || { echo "unexpected base layout" >&2; exit 1; }

echo "== 解 rootfs =="
unsquashfs -q -d "$WORK/rootfs" "$D/root" >/dev/null
[ -f "$WORK/rootfs/www/index.html" ] || { echo "rootfs extraction incomplete" >&2; exit 1; }

# 默认底包已清理授权配置；包含 NSS/PPE/ECM 加速运行时配置。
# 如使用自定义底包，请自行确认其中不含不该分发的文件。

echo "== 叠加覆盖层: $OVERLAY =="
( cd "$OVERLAY" && find . -type f ) | while read -r f; do
  rel="${f#./}"
  mkdir -p "$WORK/rootfs/$(dirname "$rel")"
  cp -a "$OVERLAY/$rel" "$WORK/rootfs/$rel"
  echo "  $rel"
done

echo "== 重新打 squashfs =="
mksquashfs "$WORK/rootfs" "$D/root.new" \
  -comp xz -b 262144 -all-root -noappend -no-xattrs > "$WORK/mksquashfs.log" 2>&1 || {
  echo "mksquashfs failed:" >&2; tail -20 "$WORK/mksquashfs.log" >&2; exit 1;
}
mv "$D/root.new" "$D/root"

# chainloader 解析 sysupgrade tar 时要求 CONTROL 先于 kernel 成员；
# 显式按 CONTROL、kernel、root 的顺序打包，避免沿用底包的旧顺序。
[ -f "$D/CONTROL" ] || { echo "base image missing sysupgrade-sbe1v1k/CONTROL" >&2; exit 1; }
TAR="$OUT_DIR/$IMG_NAME.bin"
echo "== 打 tar =="
tar --format=ustar -C "$WORK" -cf "$TAR" \
  sysupgrade-sbe1v1k/CONTROL sysupgrade-sbe1v1k/kernel sysupgrade-sbe1v1k/root

RAW="$OUT_DIR/$IMG_NAME-raw.bin"
echo "== 生成 raw =="
KSIZE="$(stat -c%s "$D/kernel")"
[ "$KSIZE" -le "$KERNEL_OFF" ] || { echo "kernel ($KSIZE) exceeds 7 MiB boundary" >&2; exit 1; }
cp "$D/kernel" "$RAW"
truncate -s "$KERNEL_OFF" "$RAW"
cat "$D/root" >> "$RAW"

echo
echo "产物:"
ls -l "$TAR" "$RAW"
sha256sum "$TAR" "$RAW"
echo
echo "raw 布局: kernel FIT 在 0，rootfs squashfs 在偏移 $KERNEL_OFF"
grep -abo 'hsqs' "$RAW" | head -1