#!/usr/bin/env bash
# 快速打包：不需要交叉工具链、不需要 FanchmWRT 源码。
# 用仓库里的 prebuilt 底包 + 预置的 FanchmWRT 用户态覆盖层，直接出固件。
#
# 用法：
#   ./integration/build/rebuild.sh
#   BASE_IMG=/path/to/base.bin OUT=out ./integration/build/rebuild.sh
#
# 依赖：bash、tar、squashfs-tools（unsquashfs/mksquashfs）、sha256sum
# 产物：out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11*.bin
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
BASE_IMG="${BASE_IMG:-$ROOT/prebuilt/base-v104-open.bin}"
OVERLAY_TGZ="$HERE/../prebuilt/rootfs-overlay.tar.gz"
OUT="${OUT:-$ROOT/out}"

command -v unsquashfs >/dev/null || { echo "需要 squashfs-tools：apt install squashfs-tools" >&2; exit 1; }
[ -f "$OVERLAY_TGZ" ] || { echo "缺少覆盖层：$OVERLAY_TGZ" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 底包在仓库里是 3 个分卷，自动拼装并校验
if [ ! -f "$BASE_IMG" ]; then
  echo "== 拼装预编译底包 =="
  cat "$ROOT"/prebuilt/base-v104-open.bin.part* > "$WORK/base.bin"
  BASE_IMG="$WORK/base.bin"
  EXPECT=5a07685d52a754e752fb58c8e5f3219c86359487fa339d94022cb7a67a88bd36
  GOT="$(sha256sum "$BASE_IMG" | cut -d' ' -f1)"
  [ "$GOT" = "$EXPECT" ] || { echo "底包校验失败：$GOT" >&2; exit 1; }
fi

echo "== 展开 FanchmWRT 覆盖层 =="
mkdir -p "$WORK/overlay"
tar xzf "$OVERLAY_TGZ" -C "$WORK/overlay"
[ -f "$WORK/overlay/etc/init.d/fwx" ] || { echo "覆盖层不完整" >&2; exit 1; }

WORK="$WORK/img" "$HERE/07-image.sh" "$BASE_IMG" "$WORK/overlay" "$OUT"

echo
echo "完成。刷机见 docs/FANCHMWRT-INTEGRATION.md（不含授权校验）"