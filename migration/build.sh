#!/usr/bin/env bash
# 构建 SBE1V1K 固件。必须在 WSL 的 Linux 文件系统里跑（不要放在 /mnt/c 下构建）。
# 用法: ./build.sh [QSDK路径] [-j N]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
JOBS=""
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -j) JOBS="$2"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
QSDK="${ARGS[0]:-${QSDK:-$HOME/qsdk-work/qsdk-14.0/qsdk}}"
[ -d "$QSDK" ] || { echo "QSDK tree not found: $QSDK" >&2; exit 1; }
[ -n "$JOBS" ] || JOBS="$(nproc)"

# 关键：清掉 Windows 侧 PATH，否则 make 里会出现 /mnt/c/Program:Files:(x86)/... 导致语法错误
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

cd "$QSDK"

if [ ! -f .config ]; then
  cp "$HERE/seed/config" .config
  echo "已使用 migration/seed/config 作为 .config"
fi

# 不要跑 make defconfig / olddefconfig：会丢 ARCH_QCOM/QCOM_SCM/QCOM_SMEM
echo "== make -j$JOBS =="
make -j"$JOBS"

echo
echo "== 产物 =="
ls -lt bin/targets/ipq95xx/generic/*sbe1v1k*sysupgrade.bin 2>/dev/null | head -3
echo
echo "原始布局: FIT kernel 在 0，rootfs squashfs 在偏移 7168000（刷机脚本按此切分）"
