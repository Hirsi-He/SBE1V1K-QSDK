#!/usr/bin/env bash
# 把本仓库 migration/tree（QSDK 源码改动）和 migration/rootfs（rootfs 覆盖层）
# 应用到 QSDK 源码树。rootfs 覆盖层会放到 $QSDK/files/，构建镜像时最后覆盖进 rootfs。
#
# 用法:
#   ./apply.sh /path/to/qsdk-14.0/qsdk
#   ./apply.sh --config /path/to/qsdk-14.0/qsdk
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WITH_CONFIG=0
if [ "${1:-}" = "--config" ]; then WITH_CONFIG=1; shift; fi
QSDK="${1:-${QSDK:-$HOME/qsdk-work/qsdk-14.0/qsdk}}"

[ -d "$QSDK" ] || { echo "QSDK tree not found: $QSDK" >&2; exit 1; }
[ -d "$HERE/tree" ] || { echo "migration/tree missing" >&2; exit 1; }

TS="$(date +%Y%m%d-%H%M%S)"
BK="$QSDK/.migration-backup-$TS"
mkdir -p "$BK"

copy_tree() {
  local src="$1" dst="$2" tag="$3"
  [ -d "$src" ] || return 0
  ( cd "$src" && find . -type f ) | while read -r f; do
    rel="${f#./}"; tgt="$dst/$rel"
    if [ -e "$tgt" ]; then mkdir -p "$BK/$tag/$(dirname "$rel")"; cp -a "$tgt" "$BK/$tag/$rel"; fi
    mkdir -p "$(dirname "$tgt")"; cp -a "$src/$rel" "$tgt"
    echo "  [$tag] $rel"
  done
}

echo "QSDK   = $QSDK"
echo "backup = $BK"

echo "-- QSDK 源码改动 --"
copy_tree "$HERE/tree" "$QSDK" "tree"

echo "-- rootfs 覆盖层 -> \$QSDK/files/ --"
copy_tree "$HERE/rootfs" "$QSDK/files" "files"

echo "-- 重建 rc.d 软链（git 在 Windows 下不能保存软链）--"
if [ -f "$HERE/links.txt" ]; then
  while IFS=$'\t' read -r rel tgt; do
    [ -n "${rel:-}" ] || continue
    [ -n "${tgt:-}" ] || continue
    mkdir -p "$QSDK/$(dirname "$rel")"
    if [ -e "$QSDK/$rel" ] || [ -L "$QSDK/$rel" ]; then
      mkdir -p "$BK/links/$(dirname "$rel")"
      readlink "$QSDK/$rel" > "$BK/links/$rel" 2>/dev/null || true
    fi
    ln -sfn "$tgt" "$QSDK/$rel"
    echo "  [link] $rel -> $tgt"
  done < "$HERE/links.txt"
fi

# base-files 自带的 mac80211.uc 会和 wifi-scripts 包冲突（ipk 安装时报 clash）
UCDST="$QSDK/target/linux/feeds/ipq95xx/base-files/lib/wifi/mac80211.uc"
if [ -f "$UCDST" ]; then
  mkdir -p "$BK/base-files"
  cp -a "$UCDST" "$BK/base-files/mac80211.uc"
  rm -f "$UCDST"
  echo "-- 移除 base-files/lib/wifi/mac80211.uc（改用 wifi-scripts 提供）"
fi

if [ "$WITH_CONFIG" = 1 ]; then
  if [ -f "$QSDK/.config" ]; then cp -a "$QSDK/.config" "$BK/.config"; fi
  cp -a "$HERE/seed/config" "$QSDK/.config"
  echo "-- .config <- migration/seed/config"
fi

echo
echo "完成。旧文件备份: $BK"
echo "下一步: $HERE/build.sh $QSDK   （或 $HERE/repack.sh 走免 QSDK 的快速打包）"
