#!/usr/bin/env bash
# 把 FanchmWRT 25.12.6 的用户态（主题、LuCI 应用、fwxd、fwx.ko、配置）
# 组装成 rootfs 覆盖层目录。产物路径与 rootfs 一致，可直接：
#   - scp 到设备后 cp -a 到 /（热装测试）
#   - 解包 v104 rootfs 后覆盖，再 mksquashfs（做固件）
#
# 用法：05-stage.sh <fanchmwrt 源码树> <fwx-packages 源码树> [bin 目录]
set -euo pipefail

FWX="${1:?用法: 05-stage.sh <fanchmwrt 源码树> <fwx-packages 源码树> [bin 目录]}"
PKGS="${2:?缺少 fanchmwrt-packages 源码树}"
BIN="${3:-$HOME/build/fwx-out}"
OUT="${OUT:-$HOME/build/rootfs-overlay}"
HERE="$(cd "$(dirname "$0")" && pwd)"
KVER="${KVER:-6.6.116+}"

[ -x "$BIN/fwxd" ] || { echo "找不到 $BIN/fwxd（先跑 03-fwxd.sh）" >&2; exit 1; }
[ -f "$BIN/fwx.ko" ] || { echo "找不到 $BIN/fwx.ko（先跑 04-kmod.sh）" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"

echo "== 守护进程 / 内核模块 =="
install -D -m0755 "$BIN/fwxd" "$OUT/usr/bin/fwxd"
install -D -m0644 "$BIN/fwx.ko" "$OUT/lib/modules/$KVER/fwx.ko"
[ -f "$BIN/uci.so" ] && install -D -m0755 "$BIN/uci.so" "$OUT/usr/lib/lua/uci.so"

echo "== fwxd 配置 / 脚本 =="
F="$FWX/package/fcm/fwxd/files"
install -D -m0755 "$F/fwx.init" "$OUT/etc/init.d/fwx"
install -D -m0755 "$F/uci-defaults/100_fwx" "$OUT/etc/uci-defaults/100_fwx"
install -D -m0644 "$F/fwx.version" "$OUT/etc/fwx_version"
for sh in gen_class.sh fwx_cli.sh; do
  [ -f "$F/$sh" ] && install -D -m0755 "$F/$sh" "$OUT/usr/bin/$sh"
done
[ -f "$F/fwx-dump.sh" ] && install -D -m0755 "$F/fwx-dump.sh" "$OUT/usr/bin/fwx-dump"
[ -f "$F/rule_manager.lua" ] && install -D -m0755 "$F/rule_manager.lua" "$OUT/usr/bin/rule_manager"

# UCI 配置：文件名去掉 .config
for c in "$F"/*.config; do
  [ -f "$c" ] || continue
  n="$(basename "$c" .config)"
  install -D -m0644 "$c" "$OUT/etc/config/$n"
done

# 规则库（features）
mkdir -p "$OUT/etc/fwxd"
for c in "$F"/*.cfg "$F"/*.bin "$F"/fwx_init_status; do
  [ -f "$c" ] && cp -a "$c" "$OUT/etc/fwxd/"
done
[ -f "$F/luci-app-fwx.json" ] && cp -a "$F/luci-app-fwx.json" "$OUT/etc/fwxd/"

echo "== LuCI 应用 =="
copy_app() {
  p="$PKGS/$1"
  [ -d "$p" ] || { echo "  跳过（不存在）: $1"; return 0; }
  [ -d "$p/luasrc" ] && { mkdir -p "$OUT/usr/lib/lua/luci"; cp -a "$p/luasrc/." "$OUT/usr/lib/lua/luci/"; }
  [ -d "$p/ucode" ]  && { mkdir -p "$OUT/usr/share/ucode/luci"; cp -a "$p/ucode/." "$OUT/usr/share/ucode/luci/"; }
  [ -d "$p/htdocs" ] && { mkdir -p "$OUT/www"; cp -a "$p/htdocs/." "$OUT/www/"; }
  [ -d "$p/root" ]   && cp -a "$p/root/." "$OUT/"
  echo "  $1"
}
for app in luci-app-fwx-resources luci-app-fwx-appfilter luci-app-fwx-macfilter \
           luci-app-fwx-mac-blacklist luci-app-fwx-user luci-app-fwx-user-record \
           luci-app-fwx-dashboard luci-app-fwx-dashboard-setting \
           luci-app-fwx-record luci-app-fwx-record-whitelist \
           luci-app-fwx-session-stat luci-app-fwx-traffic-stat \
           luci-app-fwx-network luci-app-fwx-wireless luci-app-fwx-firewall \
           luci-app-fwx-system luci-app-fwx-feature luci-app-fwx-app-center; do
  copy_app "$app"
done

echo "== 中文翻译（.lmo）=="
if [ -d "$BIN/i18n" ]; then
  mkdir -p "$OUT/usr/lib/lua/luci/i18n"
  cp -a "$BIN/i18n/." "$OUT/usr/lib/lua/luci/i18n/"
  echo "  $(ls -1 "$BIN/i18n" | wc -l) 个 .lmo"
else
  echo "  未找到 $BIN/i18n（先跑 08-i18n.sh，界面会退回英文）"
fi

echo "== 主题 =="
T="$FWX/package/fcm/luci-theme-fanchmwrt"
[ -d "$T/ucode" ]  && { mkdir -p "$OUT/usr/share/ucode/luci"; cp -a "$T/ucode/." "$OUT/usr/share/ucode/luci/"; }
[ -d "$T/htdocs" ] && { mkdir -p "$OUT/www"; cp -a "$T/htdocs/." "$OUT/www/"; }
[ -d "$T/root" ]   && cp -a "$T/root/." "$OUT/"

echo "== 本仓库覆盖文件（integration/files）=="
[ -d "$HERE/../files" ] && cp -a "$HERE/../files/." "$OUT/"

# rc.d 软链（rootfs 里 softlink；Windows 上不能保存，打包时创建）
mkdir -p "$OUT/etc/rc.d"
ln -sfn ../init.d/fwx "$OUT/etc/rc.d/S96fwx"
[ -f "$OUT/etc/init.d/sbe1v1k-errlog" ] && \
  ln -sfn ../init.d/sbe1v1k-errlog "$OUT/etc/rc.d/S99sbe1v1k-errlog"

# 翻译 .po 不预编译：没有 .lmo 时 LuCI 回退英文；中文界面后续用 po2lmo 生成
find "$OUT" -name '*.po' -delete

echo
echo "== 覆盖层统计 =="
du -sh "$OUT"
find "$OUT" -type f | wc -l
echo "文件清单见: $OUT"