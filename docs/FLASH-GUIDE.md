# 刷机与救砖指南：SBE1V1K（IPQ9574）

> **先读这一段。** 这块板子的 http-uboot / chainloader 一旦损坏，基本只剩
> **短接 eMMC** 一条物理恢复路。下面的规则不是建议，是硬性约束。
>
> **完整的首次安装 / 日常刷机教程**见 [HTTP-UBOOT-GUIDE.md](HTTP-UBOOT-GUIDE.md)
> （打包固件 → 短接 CLK → 串口 + TFTP 启动 http-uboot → 网页备份与刷机 →
> 以后通过「拔电 → 按住 Reset → 上电」重新进入 http-uboot）。本文只保留
> 铁律、分区表和各类刷机方式的速查。
>
> 如果设备此前刷过带授权校验的固件，刷前请先备份 p27 尾部 64 KiB 授权块与
> p35；本仓库公开固件不启用授权校验，也不会主动写 p27 尾部。

## 0. 铁律

1. **绝不 `saveenv`，绝不修改 U-Boot 的 `bootcmd`**
   - 原厂值必须保持：`aq_load_fw 0x0 && bootipq`
   - 该 U-Boot 的 autoboot 不能按键中断；`bootcmd` 一旦被改成会失败/死循环
     的内容并保存，就再也进不了可操作提示符。
2. **绝不把 chainloader / `u-boot.bin` 写入**
   `0:HLOS`、`0:HLOS_1`、`boot0`、`boot1`、`rsvd_2`
   - `rsvd_2` 只能由 chainloader 的 `http_recovery` 的 mainline 布局迁移自动写入。
3. **不要修改/删除 chainloader `sbe1v1k-chainloader.itb`**
   - 救砖启动靠它；仓库位置 `release/sbe1v1k-chainloader.itb`；
   - SHA-256：`2aad05c1ee2574874a4570367a090ebf9af66cc02d23db91365ed0b83ef5d702`
     （758,532 字节）。
4. **刷机期间保持电源稳定**；断电可能导致不可启动。
5. **先备份 ART / 校准数据**（p20 及 p35 里的校准文件），以及 chainloader
   Backup 页的 `Download all (.tar)`（`boot0`/`boot1` + 分区备份）。

## 1. 分区（mainline 布局）

| 分区 | 用途 |
|---|---|
| p20 | ART / 板卡序列号 / 校准数据（只读备份） |
| p25 | kernel（FIT，`0:HLOS`，7 MiB） |
| p27 | rootfs（squashfs，122 MiB） |
| p29 | overlay（ext4，配置/持久数据） |
| p35 | 数据分区（ext4，板级持久配置/校准） |
| rsvd_2 | chainloader（http-uboot） |

固件布局：

```
raw：offset 0            kernel FIT
     offset 7340032      rootfs squashfs（7 MiB，chainloader mainline 校验边界）

tar：sysupgrade-sbe1v1k/CONTROL   （必须在 kernel 之前）
     sysupgrade-sbe1v1k/kernel
     sysupgrade-sbe1v1k/root
```

> 旧文档里的 raw 偏移 7,168,000 已废弃；chainloader 的 mainline raw 要求
> squashfs 位于 **7 MiB（7,340,032 字节）**，对应 `0:HLOS` 分区大小。

## 2. 首次安装 / 重新进入 http-uboot

- **原厂设备（还没有 http-uboot）**：必须按
  [HTTP-UBOOT-GUIDE.md](HTTP-UBOOT-GUIDE.md) 第 4～8 节操作：
  短接 eMMC CLK 进 `IPQ9574#` → 串口 + TFTP `tftpboot`/`bootm` 临时启动
  `sbe1v1k-chainloader.itb` → `http_recovery` → 先 Backup 备份 → eMMC layout
  选 mainline 并输入 `SBE1V1K_REPARTITION` → Firmware 页上传 `*-raw.bin`。
- **已经安装 http-uboot**：以后重新进入恢复网页不需要拆机/串口：
  拔电 → 按住 Reset 不放 → 插电 → 继续按住直到恢复服务启动 → PC 设
  DHCP 或 `192.168.255.2/24`（不填网关）→ 打开 `http://192.168.255.1/`。
  也可在串口启动倒计时按任意键进 `SBE1V1K>` 后执行 `http_recovery`。

## 3. 方式 A：chainloader 的 http_recovery 网页刷机（推荐）

前置：设备已有 http-uboot，能进入 `http://192.168.255.1/`。

1. 进入 chainloader 恢复网页（见上；首次安装先做 Backup 和布局迁移）。
2. 打开 **Firmware** 页面，选择 `*-raw.bin` 上传；等待写入、校验并自动重启。
3. 上传期间不要关闭/刷新浏览器、不要断电或断网。

说明：

- mainline 布局下 Firmware 页目标为 `0:HLOS + rootfs`；raw 必须是 FIT 开头 +
  7 MiB 边界的 SquashFS；仓库生成的 sysupgrade tar（`CONTROL` 在 `kernel`
  之前）也可接受；
- 上传会先擦除 `0:HLOS`、`rootfs`、`rootfs_data`，再接收镜像体，不是原子操作；
  中途断电/断网会导致当前系统起不来，但 chainloader 位于 `0:rsvd_2` 不受影响，
  重新进入恢复网页重刷即可；
- 首次安装或切换布局才需要 **eMMC layout** 页迁移；日常升级不需要改布局；
- 需要接口脚本时（**必须带 `Connection: close`**）：

```
POST /action/prepare/firmware?format=raw
POST /upload/firmware?format=raw
```

## 4. 方式 B：系统内 sysupgrade

设备已经能进 OpenWrt 时：

```bash
sysupgrade -v /tmp/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade.bin
```

或在 LuCI【系统 → 备份/升级】选择 sysupgrade `.bin`。默认保留配置；
`-n` 会清空 overlay（配置/持久数据丢失，谨慎）。

> QSDK 固件的 `sysupgrade -T` 可能报 `not a valid FIT image`（`platform.sh`
> 只认 FIT 分区），v104 原包同样如此；这时用 chainloader 网页刷 raw，或 SSH
> 方式写入 p25/p27。

## 5. 方式 C：冷启动临时引导 / TFTP 启动 chainloader（不写 flash）

在 `IPQ9574#` 提示符下（**不要 `saveenv`**）：

```
setenv ipaddr 192.168.1.1        # 示例：设备侧地址，改成与 PC 同网段且未占用
setenv serverip 192.168.1.2      # 示例：运行 TFTP 的 PC 地址
tftpboot 0x80000000 sbe1v1k-chainloader.itb
bootm 0x80000000
```

PC 上运行 TFTP 服务，把 `release/sbe1v1k-chainloader.itb` 放在 TFTP 根目录；
PC 有线网卡设为静态 `192.168.1.2/24`（不填网关），网线接路由器 LAN 口。
Windows 下用 Tftpd64 等 Windows 侧 TFTP；WSL2 默认 NAT 收不到路由器的 TFTP。

> **地址说明**：`0x80000000` 是上游推荐值，`0x44000000` 也可以用；`tftpboot`
> 和 `bootm` 必须用同一个地址。chainloader FIT 内部固定把 shim 加载到
> `0x4a188000`、二级 U-Boot 加载到 `0x4a240000`，暂存地址不能与这两个重叠。

> **IP 说明**：上面两个 IP 只是示例；`serverip` 必须是运行 TFTP 服务的 PC 地址，
> `ipaddr` 必须与它同网段且未被占用。

原厂 `verify FW` 只认 ELF；OpenWrt/QSDK 的 kernel 是 FIT，`bootipq` 报
`It is not a elf image` 是正常现象，不要试图改 `bootcmd` 绕过。

## 6. 方式 D：手动 dd（高级，谨慎）

已有 SSH 且确认分区无误时，可把 raw 按 7 MiB（7,340,032 字节）切开写入：

```bash
# PC 侧切分
head -c 7340032 firmware-raw.bin > kernel.fit
tail -c +7340033 firmware-raw.bin > root.squashfs

# 设备侧（先确认 p25/p27 就是 kernel/rootfs、p27 足够大且保留尾部授权块）
dd if=kernel.fit    of=/dev/mmcblk0p25 bs=4096 conv=fsync
dd if=root.squashfs of=/dev/mmcblk0p27 bs=4096 conv=fsync
sync
```

**写错分区会变砖。** 不确定时用方式 A 或 B。写入 p27 时注意不要覆盖尾部
64 KiB 授权块（rootfs 必须小于 `p27 - 128 扇区`）。

## 7. 救砖

1. 优先进入 chainloader 的 `http_recovery` 网页重新刷固件（拔电 → 按住 Reset
   → 上电，或串口倒计时按任意键 → `http_recovery`）。
2. 冷启动临时引导：TFTP + `bootm`（见方式 C）。
3. 如果 chainloader 本身损坏且 `http_recovery` 不可用，可在原厂 U-Boot 提示符
   用 TFTP 重新启动 `sbe1v1k-chainloader.itb`，再在 Chainloader 页面上传原始
   `.itb` 修复 `0:rsvd_2`（见 [HTTP-UBOOT-GUIDE.md](HTTP-UBOOT-GUIDE.md)
   第 10 节）。
4. 最后手段是外接 eMMC 读卡器按备份恢复，或短接 eMMC 进入 USB 下载模式；
   风险很高，先确认板型和备份。

## 8. 刷完后的检查

- 串口/SSH 能进系统；
- `ip -br link` 能看到 `br-lan`、`eth0/eth1`、`phy00.0-0`、`phy00.1-0`；
- LuCI 概览能显示 CPU 温度、最高温度、风扇转速；
- 10G 口接电脑能协商 10G 并通；
- 备份好当前 ART 和配置。
