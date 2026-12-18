#!/usr/bin/env bash
# 覆盖后自检：板级关键文件/配置是否到位。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
QSDK="${1:-${QSDK:-$HOME/qsdk-work/qsdk-14.0/qsdk}}"
[ -d "$QSDK" ] || { echo "QSDK tree not found: $QSDK" >&2; exit 1; }

fail=0
chk() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fail=$((fail+1)); fi; }

DTS="$QSDK/target/linux/feeds/files-6.6/arch/arm64/boot/dts/qcom"
BF="$QSDK/target/linux/feeds/ipq95xx/base-files"

chk "板级 DTS"          "[ -f '$DTS/ipq9574-sbe1v1k.dts' ]"
chk "memoryfix dtsi"    "[ -f '$DTS/ipq9574-sbe1v1k-memfix.dtsi' ]"
chk "WiFi 启动脚本"      "[ -f '$BF/etc/init.d/sbe1v1k-wifi' ]"
chk "风扇脚本"          "[ -f '$BF/usr/sbin/sbe1v1k-fancontrol' ]"
chk "LED 脚本"          "[ -f '$BF/usr/sbin/sbe1v1k-led' ]"
chk "温度脚本"          "[ -f '$BF/sbin/tempinfo' ] && [ -f '$BF/sbin/cputemp' ]"
chk "target 内核配置"    "[ -f '$QSDK/target/linux/feeds/ipq95xx/config-6.6' ]"
chk "rootfs WiFi apply" "[ -f '$QSDK/files/usr/sbin/sbe1v1k-wifi-apply' ]"
chk "加速 ECM init"     "[ -f '$QSDK/files/etc/init.d/sbe1v1k-ecm' ]"
chk "加速 56-ecm"       "[ -f '$QSDK/files/etc/modules.d/56-ecm' ]"
chk "加速 fse-off"      "[ -f '$QSDK/files/etc/ath12k-module-params.d/fse-off' ]"
chk "加速 sysctl"       "grep -q 'nf_conntrack_tcp_no_window_check = 1' '$QSDK/files/etc/sysctl.d/99-sbe1v1k-perf.conf'"
chk "加速 ppe 模块"     "[ -f '$QSDK/files/lib/modules/6.6.116+/qca-nss-ppe.ko' ]"
chk "WiFi ppe_vp"       "grep -q ppe_vp '$QSDK/files/etc/init.d/sbe1v1k-wifi'"
chk ".config TARGET"    "grep -q 'CONFIG_TARGET_ipq95xx_generic_QSDK_Premium=y' '$QSDK/.config'"
chk ".config ath12k"    "grep -q 'CONFIG_PACKAGE_kmod-ath12k=y' '$QSDK/.config'"
chk ".config ath/compat" "grep -q '^CONFIG_PACKAGE_kmod-ath=y' '$QSDK/.config' && grep -q '^CONFIG_PACKAGE_kmod-compat=y' '$QSDK/.config'"

echo
[ "$fail" = 0 ] && echo "全部通过" || echo "有 $fail 项失败"
exit "$fail"