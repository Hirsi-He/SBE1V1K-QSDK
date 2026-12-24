# ath12k MLO 稳定性补丁（QSDK 14.0 R9 backports-6.1）

面向 SBE1V1K（IPQ9574 + 3× QCN9274，单 wiphy 多射频 AP MLD）的驱动侧修复，
保留 MLO 多频聚合和 5G 160 MHz（ch36 等）不降级。

## 日志里确认的问题（2026-12-22）

| 现象 | 位置 | 处理 |
|---|---|---|
| `ingress mlo: AP sta null for peer …` | `ath12k/accel_cfg.c` `ath12k_get_ingress_mlo_dev_info()` | 增加按链路地址查 MLD 站点的回退；STA 拆除竞态改为 debug 日志 |
| `arsta not found …` | `ath12k/wmi.c` `ath12k_mgmt_rx_event()` | 受保护管理帧 / 4 地址空帧查找增加 MLD 地址回退；拆除竞态改为 debug |
| `disconnected due to excessive missing ACKs`（Xiaomi 14 连上 4 秒左右被踢） | hostapd `disassoc_low_ack=1` + 固件单链路 kickout | `sbe1v1k-wifi-apply` 给 wifi-iface 写 `disassoc_low_ack='0'`（见下） |
| `No TTLM elements present`（hostapd `MSG_ERROR`） | 无 TTLM IE 的终端关联（Xiaomi/Pad 均不带） | 良性日志，未改 hostapd |
| 启动 `rxgainlut.bin` 缺失、WMI MAC1/QRTR -95/-71 | 统一固件 `firmware-2.bin` 不带 `rxgainlut.bin`，单 MAC 芯片没有 MAC1 | 良性，驱动已回退，iOS/Android 正常 |

## 驱动改动

基线：QSDK 14.0 R9 `qca/src/mac80211/wlan-open/backports-6.1-9a0dddfb3`
（含 `migration/tree/.../ath12k/` 的 6 个已有补丁与 `qcn_extns` 合并）。

1. `drivers/net/wireless/ath/ath12k/accel_cfg.c`（完整文件见本目录）：
   - `ath12k_get_ingress_mlo_dev_info()`：AP 侧先 `ieee80211_find_sta()`，
     失败后用 `ieee80211_find_sta_by_link_addrs()` 按链路地址找 MLD 站点
     （并校验 `ahsta->ahvif`）；再失败才回退 VLAN sta；找不到时用
     `ath12k_dbg_level()`，避免拆链竞态刷 `kern.warn`。
   - `ath12k_get_metadata_info()` 桥接成员查找同样支持链路地址。
   - 效果：MLO 客户端（ECM/PPE-DS 元数据里的 MLD/链路地址）都能拿到
     DS node/AST，不再因一次查找失败丢加速元数据。
2. `drivers/net/wireless/ath/ath12k/wmi.c`（`wmi-mlo-mgmt.patch`）：
   - 新增 `ath12k_link_sta_find_for_mgmt()`：先按 `arsta->addr`（链路地址）查，
     失败再按 `ahsta->addr`（MLD 地址）遍历。
   - 4 地址 null 帧与受保护管理帧（PMF/加密 assoc）路径改用该函数；
     仍找不到（STA 正在拆除时的迟到帧）用 debug 级别日志。

## 配置改动（`integration/files/usr/sbin/sbe1v1k-wifi-apply`）

`set_iface()` 写入 `disassoc_low_ack='0'`（OpenWrt `hostapd.sh` 默认 1）。
固件 `WMI_PEER_STA_KICKOUT` 事件 → `ieee80211_report_low_ack(sta, 10)` →
hostapd 默认会以 `WLAN_REASON_DISASSOC_LOW_ACK` 踢掉整个 MLD STA；设为 0 后
hostapd 忽略这类单链路 low-ack 事件（恢复流程的 `0xFFFF` 事件仍会处理），
由 inactivity 超时兜底清理真正离线的终端。

## 构建（WSL2 Debian12，本机）

源：`/home/hirsi/qsdk-mirror/qsdk-14.0/qsdk`（完整 QSDK R9 镜像树），
工作副本：`~/build/ath12k-work/backports`（从 `build_dir/.../backports-6.1-9a0dddfb3` 复制）。
内核头/构建树：`~/build/linux-6.6`（6.6.116+，`.config` 由 QSDK `~/build/kernel.config` 派生）。

```sh
# 1) 覆盖源文件
cp integration/patches/ath12k-mlo/accel_cfg.c ~/build/ath12k-work/backports/drivers/net/wireless/ath/ath12k/accel_cfg.c
patch -p1 -d ~/build/ath12k-work/backports < integration/patches/ath12k-mlo/wmi-mlo-mgmt.patch
# 2) 编译（Debian aarch64-linux-gnu-gcc 12.2；QSDK 工具链需 glibc 2.38，本机无法运行）
#    脚本见 integration/build/10-ath12k-mlo.sh（假设 backports 树已存在）
# 3) strip --strip-unneeded 后放入 integration/files/lib/modules/6.6.116+/
```

产物（sha256）：

```
e63981d4fa3511bab1fece24f0f123a437d454a51754fe9417b1094749549861  ath12k.ko
98f76a6a3b3d1c00f8072354f8d423d3d3ea858e64f0aa5f1e4bfec10b268aa4  ath12k_wifi7.ko
```

## 静默无害启动日志（quiet-boot-messages.patch）

驱动把以下无害启动信息降为 debug 级别（不再出现在 `kern.err/kern.warn`，
不影响功能）：
- `failed to set QRTR endpoint ID: -95` / `only one device per system...`
- `failed to fetch default rxgainlut.bin...` / `qmi failed to load rxgainlut`
- `HTC Service WMI MAC1 connect request failed` / `failed to connect to WMI CONTROL`（仅 MAC1/MAC2 可选服务）
- `ath12k: no mem-profile in cmdline -> DEFAULT`、`Unknown cfg item 'compress_fw_dump'`
- `Unable to create telemetry psoc agent object: -22`
- `ath12k: vif is NULL`：hostapd 在 vif 安装前下发 if_offload_type 的启动竞态，
  `wdev->ppe_vp_type` 已保存、vif 创建时会应用；改为返回 0 并打 debug，
  同时消除 hostapd 的 `nl80211: vendor command failed err=-22`。
- `No TTLM elements present`（hostapd）：通过 `sbe1v1k-wifi-apply` 写入
  `ttlm_enable='0'` 关闭 TTLM 协商（手机不发 TTLM IE，MLO 不受影响）。

## 启动模块加载顺序（modules.d/05-sbe-nss）

QSDK 预编译 NSS/PPE/ECM 模块的 `.modinfo depends` 不完整，原 kmodloader 顺序
会导致 `qca_nss_ppe` 等模块在 `qca_ssdk`/`ecm` 之前加载，刷出约 260 行
`Unknown symbol`。`integration/files/etc/modules.d/05-sbe-nss` 按真实符号
依赖（nm 符号分析验证）给出 86 个模块的顺序，在 05 号优先加载，后续原
modules.d 条目因模块已加载而跳过，启动日志中 `Unknown symbol` 为 0。

vermagic 原设备一致：`6.6.116+ SMP preempt mod_unload aarch64`；
`ath12k.ko` depends `cfg80211,mac80211,qca-nss-ppe-vp,qca-nss-wifi-plugins,ath`（与原厂模块一致）；
`ath12k_wifi7.ko` depends `ath12k,mac80211,cfg80211,compat`。
构建时通过 `KBUILD_EXTRA_SYMBOLS`（脚本自动生成 `extra.symvers`）补上后两个 NSS
模块导出的符号，否则 modpost 不会写入 depends，开机会因
`Unknown symbol qca_nss_wifi_plugins_get_ops` 导致 ath12k 加载失败（已踩坑）。

注：本机无法执行 QSDK 自带 gcc 13.3.0 工具链（要求 glibc 2.38），
模块用 Debian `aarch64-linux-gnu-gcc 12.2` 针对 `~/build/linux-6.6` 构建；
内核未开 `CONFIG_MODVERSIONS`，符号由内核在 insmod 时解析，可正常加载。