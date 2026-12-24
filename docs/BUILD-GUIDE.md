# 构建指南：SBE1V1K QSDK 14.0 / OpenWrt 24.10

本指南说明如何用你自行持有的 QSDK 14.0 源码 + 本仓库的板级覆盖层，
构建 SBE1V1K（Askey RTQ7300T，IPQ9574）的 sysupgrade 固件。

> **从装环境、打包到刷机的完整流程**（含免源码快速打包、短接 CLK、串口刷
> http-uboot、网页刷固件）见 [HTTP-UBOOT-GUIDE.md](HTTP-UBOOT-GUIDE.md)。
> 本文只讲源码构建细节和常见问题。
>
> 只改 rootfs（脚本/配置/文件/软件包）不需要 QSDK 源码：直接用
> `prebuilt/` 的预编译底包 + `migration/repack.sh`，见仓库 README。
>
> 本仓库不包含 ath12k/QSDK 驱动源码。`prebuilt/` 底包已包含并默认启用
> NSS/PPE/ECM 硬件加速；源码构建使用 QSDK 原始驱动 + 我们的运行时配置/
> 预编译 `qca-nss-ppe.ko`，不含作者的驱动源码补丁，不能保证与底包等价。

## 1. 环境

- Windows 10/11 + **WSL2 Debian/Ubuntu**（或原生 Linux）
- 磁盘 ≥ 100 GB；内存 ≥ 16 GB（建议 32 GB）
- 构建目录必须在 **WSL 的 ext4** 里，**不要**放在 `/mnt/c`
- 依赖安装、PATH、磁盘检查等完整步骤见
  [HTTP-UBOOT-GUIDE.md §2](HTTP-UBOOT-GUIDE.md#2-在-pc-上准备构建--打包环境)
  （需要 `build-essential clang flex bison g++ gawk gcc-multilib
  g++-multilib gettext git libncurses-dev libssl-dev python3-setuptools rsync
  swig unzip zlib1g-dev file wget bc bzip2 libelf-dev liblzma-dev python3-dev
  time xxd zstd cpio squashfs-tools`）。

## 2. 准备 QSDK 源码（自备）

本仓库不包含完整 QSDK，也不提供 QSDK 源码仓库地址。请使用你自行持有的
QSDK 14.0 源码树，路径记为 `$QSDK`（例如 `~/qsdk-work/qsdk-14.0/qsdk`）。
如果只改 rootfs（脚本/配置/文件/软件包），用 `prebuilt/` 的底包 +
`migration/repack.sh` 即可，不需要 QSDK 源码；当前仓库没有单独的预编译固件
Release。

## 3. 应用板级覆盖层

```bash
cd /path/to/SBE1V1K-QSDK
./migration/apply.sh "$QSDK"
```

`apply.sh` 会：

1. 把 `migration/tree/` 覆盖到 QSDK 源码树（DTS、ath12k 板级改动、
   `target/linux/feeds/ipq95xx/**`）；
2. 把 `migration/rootfs/` 覆盖到 `$QSDK/files/`（rootfs 覆盖层）；
3. 按 `migration/links.txt` 重建 `/etc/rc.d` 软链；
4. 备份被覆盖的旧文件到 `$QSDK/.migration-backup-<时间戳>/`。

可选：`./migration/apply.sh --config "$QSDK"` 会同时把
`migration/seed/config` 复制成 `$QSDK/.config`。

## 4. 配置

如果没有 `.config`，`migration/build.sh` 会自动使用
`migration/seed/config`。如果已有 `.config`，请确认关键项：

```
CONFIG_TARGET_ipq95xx=y
CONFIG_TARGET_ipq95xx_generic=y
CONFIG_TARGET_ipq95xx_generic_QSDK_Premium=y
CONFIG_PACKAGE_kmod-ath12k=y
CONFIG_PACKAGE_kmod-ath=y
CONFIG_PACKAGE_kmod-compat=y
```

**不要**跑 `make defconfig` 或 `make olddefconfig`：会丢掉
`ARCH_QCOM` / `QCOM_SCM` / `QCOM_SMEM`，链接阶段会失败。

## 5. 编译

```bash
cd "$QSDK"
make -j"$(nproc)"
```

或：

```bash
./migration/build.sh "$QSDK" -j"$(nproc)"
```

首次构建需要下载工具链和 dl 包，时间取决于网络。

## 6. 产物

```
bin/targets/ipq95xx/generic/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade.bin
```

这是 OpenWrt sysupgrade tar（内含 `sysupgrade-sbe1v1k/CONTROL`、`kernel` 和
`root`）。如果把它转成 chainloader 用的 raw（`migration/repack.sh` /
`integration/build/07-image.sh` 会生成 `-raw.bin`）：

```
offset 0          kernel FIT
offset 7340032    rootfs squashfs（7 MiB，chainloader mainline 校验边界）
```

即 `raw = kernel + 0 填充到 7 MiB + rootfs`。chainloader 也接受 sysupgrade tar，
但要求 `CONTROL` 成员排在 `kernel` 之前；仓库的打包脚本已按此顺序生成。
刷机方法与完整教程见 [HTTP-UBOOT-GUIDE.md](HTTP-UBOOT-GUIDE.md) 和
[FLASH-GUIDE.md](FLASH-GUIDE.md)。

## 7. 覆盖后自检

```bash
./migration/verify.sh "$QSDK"
```

检查 DTS、memoryfix、base-files 脚本、内核配置和 rootfs 覆盖层是否存在。

## 8. 常见问题

| 现象 | 处理 |
|---|---|
| `make` 报 `/mnt/c/...` 路径错误 | 在 WSL ext4 里构建，清掉 Windows PATH |
| 链接缺 `ARCH_QCOM`/`QCOM_SCM`/`QCOM_SMEM` | 不要 `olddefconfig`，恢复 `seed/config` 后重编 |
| `unsquashfs`/`mksquashfs` 找不到 | `sudo apt install squashfs-tools` |
| 镜像 rootfs 解包不完整 | 打包前确认 `<root>/www/index.html` 存在 |
| chainloader 拒绝 raw 固件 | raw 的 squashfs 必须在 7 MiB（7340032）边界，用仓库脚本重新打包 |
| chainloader 拒绝 sysupgrade tar | tar 里 `CONTROL` 必须在 `kernel` 之前，用仓库脚本重新打包或直接刷 `-raw.bin` |
| WiFi 不出现 | 确认 `/etc/modules.d/ath12k` 同时加载 `ath12k` 和 `ath12k_wifi7` |

## 9. 范围

本仓库只提供 SBE1V1K 的板级差异和打包脚本：

- **不包含**完整 QSDK 源码；
- **不包含**ath12k/QSDK 驱动源码；
- **不包含**高通 NSS/PPE/ECM 的修改补丁源码；
- **不包含**刷机工具、设备授权/许可证、原厂备份；
- `prebuilt/` 底包含已启用的 NSS/PPE/ECM 驱动和运行时配置；
- `migration/rootfs` 提供加速运行时配置（ECM init、`fse-off`、`ppe_vp=ds`、
  PPE sysctl）；
- `migration/seed/config` 仍按 QSDK 原始配置启用 NSS/PPE 包；从 QSDK 源码
  构建使用 QSDK 原始驱动组件，不含作者的驱动源码补丁，不能保证与底包等价。

构建时 QSDK 中的原始组件按 `seed/config` 的配置参与编译。若不需要某些
厂商组件，可在 `.config` 中自行关闭。