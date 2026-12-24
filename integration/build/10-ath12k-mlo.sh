#!/usr/bin/env bash
# 重编 QSDK ath12k.ko / ath12k_wifi7.ko（带 MLO 稳定性补丁，见 patches/ath12k-mlo/README.md）
#
# 前提：
#   - backports 工作树（含 qcn_extns 合并）：$BP，默认 ~/build/ath12k-work/backports
#     （从 QSDK build_dir/.../backports-6.1-9a0dddfb3 复制）
#   - 内核构建树：$KDIR，默认 ~/build/linux-6.6（6.6.116+）
#   - QSDK 头文件：$STAGING/usr/include（qca-nss-drv/ppe/clients）、$TEL（telemetry_agent/inc）
# 用法：10-ath12k-mlo.sh [输出目录]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PATCHES="$HERE/../patches/ath12k-mlo"
BP="${BP:-$HOME/build/ath12k-work/backports}"
KDIR="${KDIR:-$HOME/build/linux-6.6}"
QSDK_MIRROR="${QSDK_MIRROR:-$HOME/qsdk-mirror/qsdk-14.0/qsdk}"
ST="$QSDK_MIRROR/staging_dir/target-aarch64_cortex-a73+neon-vfpv4_musl/usr/include"
TEL="$QSDK_MIRROR/qca/src/qca-wifi/telemetry_agent/inc"
OUT="${1:-$HOME/build/ath12k-work/out}"
CROSS="${CROSS_COMPILE:-aarch64-linux-gnu-}"

[ -d "$BP/drivers/net/wireless/ath/ath12k" ] || { echo "missing backports tree: $BP" >&2; exit 1; }
[ -f "$KDIR/include/generated/autoconf.h" ] || { echo "missing kernel tree: $KDIR" >&2; exit 1; }

echo "== 应用补丁 =="
cp "$PATCHES/accel_cfg.c" "$BP/drivers/net/wireless/ath/ath12k/accel_cfg.c"
if ! grep -q ath12k_link_sta_find_for_mgmt "$BP/drivers/net/wireless/ath/ath12k/wmi.c"; then
  patch -p1 -d "$BP" < "$PATCHES/wmi-mlo-mgmt.patch"
fi
if ! grep -q "ath12k_dbg(ab, ATH12K_DBG_BOOT, \"failed to fetch default" "$BP/drivers/net/wireless/ath/ath12k/core.c"; then
  patch -p1 -d "$BP" < "$PATCHES/quiet-boot-messages.patch"
fi
# vendor get 失败时返回 -EINVAL 给用户态；内核无需再打一条 kern.err
if ! grep -B1 '"get failed with err=%d' "$BP/drivers/net/wireless/ath/ath12k/vendor.c" | grep -q "ath12k_dbg"; then
  patch -p1 -d "$BP" < "$PATCHES/vendor-get-err-debug.patch"
fi
chmod u+x "$BP"/scripts/* "$BP"/kconf/lxdialog/*.sh 2>/dev/null || true
find "$BP" -name '*.sh' -exec chmod u+x {} + 2>/dev/null || true

echo "== 编译 =="
export ARCH=arm64 CROSS_COMPILE="$CROSS" KBUILD_MODPOST_WARN=1
# ath12k 引用 qca-nss-wifi-plugins / qca-nss-ppe-vp 导出的符号；没有 QSDK
# 外部 Module.symvers 时 modpost 不会把这两个模块写进 .modinfo depends，
# 开机会导致 kmodloader 没先加载 qca-nss-wifi-plugins 而报 Unknown symbol。
SYMV="$BP/../extra.symvers"
D=/home/hirsi/qsdk-work/qsdk-14.0/qsdk/build_dir/target-aarch64_cortex-a73+neon-vfpv4_musl/linux-ipq95xx_generic
{
  printf '0x00000000\tqca_nss_wifi_plugins_get_ops\t%s/qca-nss-wifi-plugins-g0de0e5a/qca-nss-wifi-plugins\tEXPORT_SYMBOL\t\n' "$D"
  printf '0x00000000\tppe_vp_free\t%s/qca-nss-ppe-vp-g01fa40d/drv/ppe_vp/qca-nss-ppe-vp\tEXPORT_SYMBOL\t\n' "$D"
  printf '0x00000000\tppe_vp_mtu_set\t%s/qca-nss-ppe-vp-g01fa40d/drv/ppe_vp/qca-nss-ppe-vp\tEXPORT_SYMBOL\t\n' "$D"
} > "$SYMV"
EXTRA="-I$BP/include -I$ST/qca-nss-drv -I$ST/qca-nss-ppe -I$ST/qca-nss-clients -I$TEL -Wall -Wno-error -Wno-unused-variable -Wno-unused-function"
make -C "$BP" -j"$(nproc)" \
  EXTRA_CFLAGS="$EXTRA" \
  KBUILD_EXTRA_SYMBOLS="$SYMV" \
  KLIB_BUILD="$KDIR" KLIB="$HOME/build/ath12k-work/klib" \
  MODPROBE=true KERNEL_SUBLEVEL=6 KBUILD_LDFLAGS_MODULE_PREREQ= \
  modules

echo "== strip & 安装到覆盖层 =="
mkdir -p "$OUT"
cp "$BP/drivers/net/wireless/ath/ath12k/ath12k.ko" "$OUT/ath12k.ko"
cp "$BP/drivers/net/wireless/ath/ath12k/wifi7/ath12k_wifi7.ko" "$OUT/ath12k_wifi7.ko"
"${CROSS}strip" --strip-unneeded "$OUT/ath12k.ko" "$OUT/ath12k_wifi7.ko"
KVER="${KVER:-6.6.116+}"
install -D -m0644 "$OUT/ath12k.ko" "$HERE/../files/lib/modules/$KVER/ath12k.ko"
install -D -m0644 "$OUT/ath12k_wifi7.ko" "$HERE/../files/lib/modules/$KVER/ath12k_wifi7.ko"
sha256sum "$OUT/ath12k.ko" "$OUT/ath12k_wifi7.ko"