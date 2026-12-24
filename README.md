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

## 分支 `fanchmwrt`：FanchmWRT 界面 + 家长控制

本分支把 **FanchmWRT**（主题、仪表盘、18 个 `luci-app-fwx-*` 家长控制应用）
叠到上面的 QSDK 板级固件上，**不改内核/驱动/板级**，同样不需要 QSDK 源码：

```bash
./integration/build/rebuild.sh     # 用仓库里的预编译底包 + 覆盖层直接出固件
```

![FanchmWRT 仪表盘](docs/images/fanchmwrt/dashboard.png)

- 产物：`out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11*.bin`；
- 含：FanchmWRT 中文界面、`fwxd`/`fwx.ko`（移植版，无内核补丁）、在线特征库、
  `uci.so`；
- **启动日志清零**：已修复 dnsmasq/odhcp6c/Samba/S10 uci 等剩余 err/warn，
  内核 DTB/模块日志降级；详见 [`integration/README.md`](integration/README.md)。
- **不含授权校验**；刷机完整步骤见
  [`docs/HTTP-UBOOT-GUIDE.md`](docs/HTTP-UBOOT-GUIDE.md)，集成/限制说明见
  [`integration/README.md`](integration/README.md)、
  [`docs/FANCHMWRT-INTEGRATION.md`](docs/FANCHMWRT-INTEGRATION.md)；
- 从源码重建用户态：`integration/build/00-fetch-sources.sh` +
  `integration/build/build-all.sh`。

## 硬件规格

| 项目 | 规格 |
|---|---|
| SoC | Qualcomm IPQ9574，4× Cortex-A73 |
| 无线 | 3× QCN9274（2.4 GHz / 5 GHz / 6 GHz，Wi-Fi 7 / 802.11be） |
| 内存 / 存储 | 2 GB DDR4 / 8 GB eMMC |
| 有线 | 1× 10G LAN（RTL8261BE）、1× 2.5G WAN、2× 1G LAN |
| 其他 | 温控风扇、状态灯、eMMC、ART/校准数据分区 |

## 项目亮点

- **原生 QSDK 14 / OpenWrt 24.10 / Linux 6.6**：IPQ9574 + 3× QCN9274 的完整板级移植。
- **Wi-Fi 7 三频 + 多频合一 + MLO**：2.4G/5G/6G，同一 SSID/密码，MLO 多链路，
  老设备自动 WPA2 兼容 BSS。
- **NSS/PPE/ECM 硬件加速默认启用**：ECM `front_end_selection=5`、有线 PPE TCP、
  WiFi PPE-DS，SFE 兜底；驱动 + 运行时配置都随 `prebuilt/` 底包提供。
- **万兆/2.5G 有线**：10G RTL8261BE（`10gbase-r`）、2.5G WAN、2× 1G LAN。
- **风扇/LED/温度**：自动/静音/性能/全速四种风扇模式 + 可拖曲线；
  LED 三场景（启动/正常/异常）；概览页双温度 + 转速。
- **免 QSDK 源码打包**：`prebuilt/` 编译底包 + `migration/repack.sh`，
  改 rootfs/脚本/配置不需要 QSDK 源码。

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
- **硬件加速**：`prebuilt/` 底包已包含并**默认启用** NSS/PPE/ECM 硬件加速
  （编译后驱动 + 运行时配置）；仓库不提供驱动源码/补丁。

> 硬件加速（NSS/PPE/ECM）：`prebuilt/` 底包已经包含并**默认启用** NSS/PPE/ECM
> 硬件加速——编译后驱动（如 `qca-nss-ppe.ko`、`ecm.ko` 等）+ 运行时配置
> （ECM init、`fse-off`、`ppe_vp=ds`、PPE sysctl）。本仓库不提供这些驱动的
> 修改源码；从 QSDK 源码构建使用 QSDK 原始驱动组件，不保证与底包等价。

## 实测性能（历史版本 / 不同测试条件）

> 以下为不同版本的实测记录，不是当前固件的统一复测，也不是硬件上限。
> 测试源/线路不同，数值会有差异。

| 场景 | 版本 / 条件 | 吞吐 | CPU | 硬件加速 |
|---|---|---:|---:|---|
| PC 有线 LAN 下载 | v101-B，LAN 测速 | **1252 Mbps** | **27%**（峰值 38%） | ECM/SFE |
| WiFi 5G LAN 下载 | v101-B，LAN 测速 | **1191 Mbps** | **15%**（峰值 28%） | ECM/SFE |
| WiFi→WAN 外网（下载 / 上传） | v100-ecm2 | **1397 / 148 Mbps** | **27%** | PPE=34 / SFE=14 |
| WiFi PPE-DS | v18（测试源受限） | **421 Mbps** | **≈5%** | PPE=2 / SFE=0 / EXC=0 |
| 有线 PPE TCP ×8 流 | v18 | **≈300 Mbps** | **3.3%** | PPE |
| 无 ECM 基线 | v101-B | 949 Mbps | 60%（峰值 85%） | 无 |

- v101-B 的高吞吐主要走 **SFE**；v18 修复了 **WiFi PPE-DS** 和 **有线 PPE TCP**，
  当前 `prebuilt/` 底包包含这些修复。
- `421 Mbps` 受当时 WiFi 测试源限制；`10G` 口理论上限更高。
- 表中 PC/WiFi 行为 **LAN 吞吐**；WiFi→WAN 行为**外网测速**。PC 有线的外网
  测速未单独留存。
- 判断硬件加速：有线看 `ecm_ppe_ipv4/tcp_accelerated_count`，WiFi 看
  `ppe_ds_node_stats Tx_pkts`，不是 `ppe_vp` 的 `Tx_packets`。

## 界面截图

### Wi-Fi 多频合一 / MLO

![Wi-Fi 多频合一](docs/images/wifi-multiband.png)

![MLO 多链路](docs/images/wifi-mlo.png)

多频合一让 2.4G/5G/6G 使用同一 SSID/密码；MLO 可让同一终端同时使用多个频段
（需先开启多频合一）。截图中的开/关为界面配置项，保存后生效。

### 风扇温控

![风扇温控曲线](docs/images/fan-control.png)

自动 / 静音 / 性能 / 全速四种模式；曲线可拖动调整，截图时约 **51°C / 1143 RPM**。

### LED 场景

![LED 配置](docs/images/led-control.png)

启动中 / 正常工作 / 异常三场景；颜色、动作（常亮/闪烁/呼吸/彩虹）、亮度、
速度均可配置，WAN 异常 90 秒自动切到异常。

## 目录结构

```
.
├── README.md                 本文件
├── LICENSE                   GPL-2.0
├── docs/
│   ├── HTTP-UBOOT-GUIDE.md   完整刷机教程：打包 → 短接 CLK → 串口刷 http-uboot
│   │                         → 网页刷固件 → 拔电+长按 Reset 重进恢复
│   ├── FANCHMWRT-INTEGRATION.md  FanchmWRT 用户态集成说明
│   ├── BUILD-GUIDE.md        从 QSDK 源码到固件的构建步骤
│   ├── FLASH-GUIDE.md        刷机/救砖/分区安全速查
│   └── images/               README 界面截图
├── feeds/                    OpenWrt feed 追加模板
├── prebuilt/                 预编译基础镜像（repack 用，含驱动/软件包）
├── release/                  发布资产：sbe1v1k-chainloader.itb（http-uboot）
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
> 叠加我们的加速运行时配置和预编译 `qca-nss-ppe.ko`，但不含作者的驱动
> 源码补丁，不能保证与预编译底包的可工作 WiFi/加速等价。需要与底包一致
> 的驱动和加速，请用 `prebuilt/` + `migration/repack.sh`。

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

**完整分步教程见 [docs/HTTP-UBOOT-GUIDE.md](docs/HTTP-UBOOT-GUIDE.md)**：
从装环境、打包固件（`*-raw.bin`），到拆机接 1.8 V 串口、短接 eMMC CLK 进
原厂 U-Boot、TFTP 临时启动 http-uboot、网页备份/应用 mainline 布局/刷入固件，
以及以后通过「拔电 → 按住 Reset → 上电」重新进入 http-uboot。
铁律与速查见 [docs/FLASH-GUIDE.md](docs/FLASH-GUIDE.md)。

- http-uboot / chainloader 文件：`release/sbe1v1k-chainloader.itb`
  （758,532 B，sha256 `2aad05c1…`），`release/SHA256SUMS` 可校验；
- 这块板子的 http-uboot/chainloader 一旦损坏，只能短接 eMMC 恢复。核心规则：
  - 绝不 `saveenv`、绝不修改原厂 U-Boot `bootcmd`（原厂值 `aq_load_fw 0x0 && bootipq`）；
  - 绝不把 chainloader/U-Boot 手工写进 `0:HLOS`、`0:HLOS_1`、`boot0`、`boot1`、`rsvd_2`；
  - mainline 布局走 chainloader 的 `http_recovery`（Firmware 页上传 `*-raw.bin`）；
  - 冷启动临时启动只用 `tftpboot` + `bootm`，不要保存环境；
  - 刷机期间保持电源稳定。

## 范围与限制

- 仓库只包含 SBE1V1K 的板级差异；QSDK/OpenWrt 的其余部分请使用上游源码。
- 不含 NSS/PPE/ECM 的修改补丁源码、刷机工具、设备授权和原厂备份；
- `prebuilt/` 底包含已启用的 NSS/PPE/ECM 驱动和运行时配置。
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