#!/usr/bin/env bash
# 把 FanchmWRT 的 zh_Hans .po 编译成 LuCI 运行时可用的 .lmo
# 输出：$OUTDIR/i18n/<domain>.zh-cn.lmo（05-stage.sh 会装进 rootfs）
#
# 用法：08-i18n.sh <fwx-packages 源码树> [输出目录]
# 依赖：po2lmo（LuCI 的 host 工具；$HOME/build/po2lmo 或 PATH 里）
set -euo pipefail

PKGS="${1:?用法: 08-i18n.sh <fwx-packages 源码树> [输出目录]}"
OUTDIR="${2:-$HOME/build/fwx-out}"
PO2LMO="${PO2LMO:-$HOME/build/po2lmo}"

[ -x "$PO2LMO" ] || { echo "找不到 po2lmo：$PO2LMO" >&2; exit 1; }

mkdir -p "$OUTDIR/i18n"
found=0
while IFS= read -r po; do
  domain="$(basename "$po" .po)"
  "$PO2LMO" "$po" "$OUTDIR/i18n/$domain.zh-cn.lmo"
  echo "  $domain.zh-cn.lmo"
  found=$((found + 1))
done < <(find "$PKGS" -path '*/po/zh_Hans/*.po' | sort)

[ "$found" -gt 0 ] || { echo "没有找到 .po 文件" >&2; exit 1; }
echo "共 $found 个翻译"

# 控制器的菜单标题按「模块名」取翻译域（如 luci.controller.appfilter → appfilter），
# 而 .po 的域名是 oaf/dashboard/record…；补一份同内容别名，菜单标题才是中文。
for pair in oaf:appfilter dashboard:fwx_dashboard \
            dashboard_setting:fwx_dashboard_setting feature:fwx_feature \
            firewall_setting:fwx_firewall_setting network:fwx_network \
            record:fwx_record record_whitelist:fwx_record_whitelist \
            session_stat:fwx_session_stat system:fwx_system \
            traffic_stat:fwx_traffic_stat user_record:fwx_user_record \
            wireless_base_setting:fwx_wireless_base_setting \
            app_center:fwx_app_center; do
  src="${pair%%:*}"; dst="${pair##*:}"
  [ -f "$OUTDIR/i18n/$src.zh-cn.lmo" ] && \
    cp -f "$OUTDIR/i18n/$src.zh-cn.lmo" "$OUTDIR/i18n/$dst.zh-cn.lmo"
done
echo "已生成控制器域别名"