# 刷机与救砖指南：SBE1V1K（IPQ9574）

> **先读这一段。** 这块板子的 http-uboot / chainloader 一旦损坏，基本只剩
> **短接 eMMC** 一条物理恢复路。下面的规则不是建议，是硬性约束。

## 0. 铁律

1. **绝不 `saveenv`，绝不修改 U-Boot 的 `bootcmd`**
   - 原厂值必须保持：`aq_load_fw 0x0 && bootipq`
   - 该 U-Boot 的 autoboot 不能按键中断；`bootcmd` 一旦被改成会失败/死循环
     的内容并保存，就再也进不了可操作提示符。
2. **绝不把 chainloader / `u-boot.bin` 写入**
   `0:HLOS`、`0:HLOS_1`、`boot0`、`boot1`、`rsvd_2`
   - `rsvd_2` 只能由 chainloader 的 `http_recovery` 的 mainline 安装自动写入。
3. **不要修改/删除 chainloader `sbe1v1k-chainloader.itb`**
   - 救砖启动靠它；参考 SHA-256：
     `2aad05c1ee2574874a4570367a090ebf9af66cc02d23db91365ed0b83ef5d702`
     （758,532 字节）。
4. **刷机期间保持电源稳定**；断电可能导致不可启动。
5. **先备份 ART / 校准数据**（p20 及 p35 里的校准文件）。每台机器的射频
   校准是唯一的。

## 1. 分区（mainline 布局）

| 分区 | 用途 |
|---|---|
| p20 | ART / 板卡序列号 / 校准数据（只读备份） |
| p25 | kernel（FIT） |
| p27 | rootfs（squashfs） |
| p29 | overlay（ext4，配置/持久数据） |
| p35 | 数据分区（ext4，板级持久配置/校准） |

固件 raw 布局：

```
offset 0          kernel FIT
offset 7168000    rootfs squashfs
```

## 2. 方式 A：chainloader 的 http_recovery（推荐）

1. PC 网线接设备 LAN，PC 设为 DHCP（chainloader 会下发 `192.168.255.2/24`）。
2. 进入 chainloader 的恢复页：`http://192.168.255.1/`。
3. 选 **Apply mainline layout**（不要手写 `0:HLOS`，不要用 curl 手发）。
4. 上传 raw 固件（`*-raw.bin`，即 kernel + 7168000 偏移 rootfs）。
5. 等待写入完成，设备自动重启。

如果需要用接口脚本（**必须带 `Connection: close`**）：

```
POST /action/prepare/firmware?format=raw
POST /upload/firmware?format=raw
```

## 3. 方式 B：系统内 sysupgrade

设备已经能进 OpenWrt 时：

```bash
sysupgrade -v /tmp/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade.bin
```

或在 LuCI【系统 → 备份/升级】选择 sysupgrade `.bin`。默认保留配置；
`-n` 会清空 overlay（配置/持久数据丢失，谨慎）。

## 4. 方式 C：冷启动临时引导（TFTP，不写 flash）

在 U-Boot 提示符下（**不要 `saveenv`**）：

```
setenv ipaddr 192.168.10.1        # 示例：设备侧地址，改成与 PC 同网段且未占用
setenv serverip 192.168.10.110    # 示例：运行 TFTP 的 PC 地址
tftpboot 0x44000000 sbe1v1k-chainloader.itb
bootm 0x44000000
```

PC 上运行 TFTP 服务，把 `sbe1v1k-chainloader.itb` 放在 TFTP 根目录。

> **地址说明**：`0x44000000` 只是 FIT 在内存里的暂存地址（本项目从 eMMC 引导
> chainloader 时也用这个地址）。chainloader FIT 内部固定把 shim 加载到
> `0x4a188000`、二级 U-Boot 加载到 `0x4a240000`；暂存地址不能与这两个重叠。
> `0x80000000` 也可以作为暂存地址（旧 launcher 记录里用过），但 `tftpboot` 和
> `bootm` 必须用同一个地址。
>
> **IP 说明**：上面两个 IP 只是示例；`serverip` 必须是运行 TFTP 服务的 PC 地址，
> `ipaddr` 必须与它同网段且未被占用（例如 `192.168.1.1` / `192.168.1.2` 也可以）。

原厂 `verify FW` 只认 ELF；OpenWrt/QSDK 的 kernel 是 FIT，`bootipq` 报
`It is not a elf image` 是正常现象，不要试图改 `bootcmd` 绕过。

## 5. 方式 D：手动 dd（高级，谨慎）

已有 SSH 且确认分区无误时，可把 raw 按 7168000 切开写入：

```bash
# PC 侧切分
head -c 7168000 firmware-raw.bin > kernel.fit
tail -c +7168001 firmware-raw.bin > root.squashfs

# 设备侧（确认 p25/p27 就是 kernel/rootfs）
dd if=kernel.fit    of=/dev/mmcblk0p25 bs=4096 conv=fsync
dd if=root.squashfs of=/dev/mmcblk0p27 bs=4096 conv=fsync
sync
```

**写错分区会变砖。** 不确定时用方式 A 或 B。

## 6. 救砖

1. 优先用 chainloader 的 `http_recovery` 重新写 mainline 布局。
2. 冷启动临时引导：TFTP + `bootm`（见方式 C）。
3. 如果 chainloader 本身损坏，且 TFTP 也进不去，最后手段是短接 eMMC
   进入 USB 下载模式；这一步风险很高，建议先查清板型再操作。

## 7. 刷完后的检查

- 串口/SSH 能进系统；
- `ip -br link` 能看到 `br-lan`、`eth0/eth1`、`phy00.0-0`、`phy00.1-0`；
- LuCI 概览能显示 CPU 温度、最高温度、风扇转速；
- 10G 口接电脑能协商 10G 并通；
- 备份好当前 ART 和配置。