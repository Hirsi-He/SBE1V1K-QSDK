# SBE1V1K（Askey RTQ7300T）· QSDK 14 / OpenWrt 24.10 板级支持与构建

Spectrum SBE1V1K（Askey RTQ7300T）是高通 **IPQ9574 + 3× QCN9274** 的
Wi-Fi 7 三频路由器。本仓库提供把这套硬件带到 **QSDK 14.0 / OpenWrt 24.10 /
Linux 6.6 / 开源 ath12k** 的板级适配源码、打包脚本和构建说明。

> 本仓库提供 SBE1V1K 板级源码和**预编译基础镜像**，不是完整 QSDK 源码树。
> 只改 rootfs 时，用 `prebuilt/` + `migration/repack.sh` 即可，不需要 QSDK 源码；
> 改内核/驱动或从源码完整构建，需要你自行持有的 QSDK 14.0 源码。本仓库不提供
> QSDK 源码仓库地址。
>
> **不包含**：完整 QSDK 源码、ath12k/QSDK 驱动源码、高通 NSS/PPE/ECM 的修改
> 补丁源码、刷机工具、设备授权/许可证、原厂 eMMC 备份。
>
> 说明：`migration/seed/config` 仍会启用 QSDK 原始 NSS/PPE 包；`prebuilt/`
> 底包含编译后的 QSDK 组件（如 `ecm.ko`、`qca-nss-ppe.ko`）。本仓库不包含
> 作者对这些组件的修改源码。

## 硬件规格

| 项目 | 规格 |
|---|---|
| SoC | Qualcomm IPQ9574，4× Cortex-A73 |
| 无线 | 3× QCN9274（2.4 GHz / 5 GHz / 6 GHz，Wi-Fi 7 / 802.11be） |
| 内存 / 存储 | 2 GB DDR4 / 8 GB eMMC |
| 有线 | 1× 10G LAN（RTL8261BE）、1× 2.5G WAN、2× 1G LAN |
| 其他 | 温控风扇、状态灯、eMMC、ART/校准数据分区 |

## 已适配的板级功能

- **Wi-Fi 7**：ath12k 多射频 wiphy / AP MLD（2.4G + 5G，6G 默认关闭，可在
  LuCI 或 `/etc/sbe1v1k/wifi.conf` 打开）；EHT20/160/80。
- **10G 口**：RTL8261BE，`phy-mode = "10gbase-r"`；10G 口 LED 按
  RTL8261N MMD30 寄存器配置。
- **2.5G WAN / 1G LAN**：QCA8081 / SSDK 端口映射、原厂 MAC。
- **风扇与温度**：`sbe1v1k-fancontrol` 按 CPU/WiFi 最高温度调速；
  `/sbin/cputemp`、`/sbin/tempinfo`、`/sbin/faninfo` 提供给 LuCI 概览。
- **LED**：状态灯三场景（boot/normal/fault）+ 网口灯 + LuCI LED 配置。
- **eMMC / 分区**：mainline 布局、sysupgrade、overlay、ART 校准数据保留。
- **Wi-Fi 7 内存修正**：`ipq9574-sbe1v1k-memfix.dtsi` 修正 bootloader
  多报 1 MiB memory bank 导致的 MHI IOVA 窗口截断。
- **硬件加速**：`prebuilt/` 底包含支持 NSS/PPE/ECM 硬件加速的编译后驱动
  （`qca-nss-ppe.ko`、`ecm.ko` 等）；仓库不提供其修改源码/启用配置。

> 硬件加速（NSS/PPE/ECM）：`prebuilt/` 底包里已经包含**支持硬件加速的编译后
> 驱动**（如 `qca-nss-ppe.ko`、`ecm.ko` 等），底包固件具备这些驱动能力；本仓库
> **不提供这些驱动的修改源码**。默认底包不包含启用/调优加速的运行时脚本；
> `migration/seed/config` 仍按 QSDK 原始配置启用 NSS/PPE 包。从 QSDK 源码构建
> 使用 QSDK 原始组件，不含作者的加速补丁，不能保证与预编译底包等价。

## 目录结构

```
.
├── README.md                 本文件
├── LICENSE                   GPL-2.0
├── docs/
│   ├── BUILD-GUIDE.md        从 QSDK 源码到固件的完整构建步骤
│   └── FLASH-GUIDE.md        刷机/救砖/分区安全说明
├── feeds/                    OpenWrt feed 追加模板
├── prebuilt/                 预编译基础镜像（repack 用，含驱动/软件包）
└── migration/
    ├── README.md             板级覆盖层说明
    ├── apply.sh              把 tree/rootfs 应用到 QSDK 源码树
    ├── build.sh              编译固件
    ├── verify.sh             覆盖后自检
    ├── links.txt             需要重建的 /etc/rc.d 软链
    ├── seed/                 构建配置（.config / feeds.conf / package seed）
    ├── tree/                 覆盖到 QSDK 源码树的板级源码
    └── rootfs/               覆盖到 $QSDK/files 的 rootfs 文件
```

## 快速开始

### 直接打包（不需要 QSDK 源码）

`prebuilt/base-v104-open.bin` 是已经编译好的基础镜像（kernel FIT + rootfs，
含驱动/软件包）。叠加 `migration/rootfs` 后重打：

```bash
./migration/repack.sh
# 输出 out/openwrt-...-repack.bin 和 -raw.bin
```

这只改 rootfs（脚本/配置/文件/软件包）；kernel 和已编译驱动保持底包版本。
底包说明见 [prebuilt/README.md](prebuilt/README.md)。

### 从源码完整构建（需要 QSDK 源码）

前置：Windows + WSL2 Debian（或原生 Linux）、**你自行持有的 QSDK 14.0 源码**、
约 100 GB 磁盘、16 GB 以上内存。本仓库不提供 QSDK 源码仓库地址。

> 本仓库不包含 ath12k/QSDK 驱动源码；从源码构建会使用 QSDK 原始 ath12k，
> 不含 QCN9274 的 BDF/hw2.0 板级适配，不能保证与预编译底包的可工作 WiFi
> 等价。需要完整驱动请用 `prebuilt/` + `migration/repack.sh`。

```bash
# 1. 准备 QSDK 14.0 源码，路径记为 $QSDK
#    （例如 ~/qsdk-work/qsdk-14.0/qsdk）

# 2. 应用本仓库的板级覆盖层
./migration/apply.sh "$QSDK"

# 3. 编译
cd "$QSDK"
make -j$(nproc)

# 4. 产物
ls -l bin/targets/ipq95xx/generic/*sbe1v1k*sysupgrade.bin
```

首次构建会使用 `migration/seed/config` 作为 `.config`。**不要**在构建前跑
`make olddefconfig`/`make defconfig`，否则会丢掉 `ARCH_QCOM`、`QCOM_SCM`、
`QCOM_SMEM` 等关键配置（详见 `docs/BUILD-GUIDE.md`）。

## 刷机

**先读 [docs/FLASH-GUIDE.md](docs/FLASH-GUIDE.md)。** 这块板子的
http-uboot/chainloader 一旦损坏，只能短接 eMMC 恢复。核心规则：

- 绝不 `saveenv`、绝不修改 U-Boot `bootcmd`（原厂值 `aq_load_fw 0x0 && bootipq`）；
- 绝不把 chainloader/U-Boot 写进 `0:HLOS`、`0:HLOS_1`、`boot0`、`boot1`、`rsvd_2`；
- mainline 布局走 chainloader 的 `http_recovery`（`format=raw`）；
- 冷启动临时启动只用 `tftpboot` + `bootm`，不要保存环境；
- 刷机期间保持电源稳定。

## 范围与限制

- 仓库只包含 SBE1V1K 的板级差异；QSDK/OpenWrt 的其余部分请使用上游源码。
- 不含 NSS/PPE/ECM 的修改补丁源码、刷机工具、设备授权和原厂备份；
- `prebuilt/` 底包含支持 NSS/PPE/ECM 的编译后驱动，默认不含启用/调优加速的
  运行时脚本。
- 不同批次的 SBE1V1K 可能使用不同的 PHY/校准数据；刷机前请自行备份 ART。
- 本项目按现状提供，不提供任何明示或暗示的担保；刷机风险自负。

## 许可证与致谢

本项目以 **GPL-2.0-only** 发布，见 [LICENSE](LICENSE)。

基于/包含以下开源项目的工作：

- [OpenWrt](https://openwrt.org/)（GPL-2.0）
- Qualcomm QSDK（各组件按其许可证）
- Linux `ath12k` / `mac80211`（GPL-2.0）
- [ImmortalWrt](https://github.com/immortalwrt)（用户态生态，GPL-2.0）

感谢上述项目的作者与维护者。