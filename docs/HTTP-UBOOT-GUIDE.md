# SBE1V1K 完整刷机教程：打包固件 → 短接 CLK → 串口刷 http-uboot → 网页刷固件

> 适用设备：Spectrum SBE1V1K / Askey RTQ7300T（Qualcomm IPQ9574 + 3× QCN9274，
> Wi-Fi 7，10G + 2.5G + 2×1G，eMMC）。
>
> 本文从**原厂固件（尚未安装 http-uboot）**开始，一步一步完成：
>
> 1. 在 PC 上准备环境并打包固件；
> 2. 拆机、接 1.8 V 串口、短接 eMMC CLK 进入原厂 U-Boot；
> 3. 通过串口 + TFTP 把 http-uboot（chainloader）临时加载到内存运行；
> 4. 在 http-uboot 的恢复网页里先备份、再应用 mainline 布局（这一步会把
>    http-uboot 正式写入 eMMC 并更新启动环境）；
> 5. 从 http-uboot 网页刷入固件；
> 6. 以后通过「**拔电 → 按住 Reset → 上电**」重新进入 http-uboot。
>
> 如果你手上的设备**已经装好 http-uboot**（比如已刷过本工程固件的 v103），
> 直接跳到第 8、9 节。

---

## 0. 先分清几个名词

| 名词 | 是什么 | 位置 / 命令提示符 |
|---|---|---|
| **原厂 U-Boot** | 出厂自带的一阶段引导器 | eMMC `boot0`/`boot1`；提示符 `IPQ9574#` |
| **http-uboot / chainloader** | 二阶段 U-Boot（`sbe1v1k-chainloader.itb`，758,532 B），带 `http_recovery` 网页恢复 | 安装在 eMMC `0:rsvd_2`；提示符 `SBE1V1K>`；网页 `http://192.168.255.1/` |
| **固件** | 要运行的系统（kernel FIT + rootfs squashfs） | 刷入 `0:HLOS` / `rootfs` 等分区 |

流程总览：

```text
[PC: 打包固件 *-raw.bin]
        │
        ▼
[拆机接 1.8V 串口] ──► [短接 eMMC CLK] ──► 原厂 U-Boot 提示符 IPQ9574#
        │
        ▼ 串口输入（只临时设置，绝不 saveenv）
tftpboot 0x80000000 sbe1v1k-chainloader.itb
bootm    0x80000000
        │  （只加载到 RAM，还没有写 flash）
        ▼
二阶段 U-Boot SBE1V1K>  ──►  http_recovery
        │
        ▼
浏览器打开 http://192.168.255.1/（PC 192.168.255.2/24 或 DHCP）
  ① Backup → Download all (.tar)   ← 必须先备份
  ② eMMC layout → mainline → 输入 SBE1V1K_REPARTITION → 应用
       （自动重建 mainline GPT、把 chainloader 写入 0:rsvd_2、更新 APPSBLENV）
  ③ Firmware → 选择 *-raw.bin → Upload firmware → 自动重启
        │
        ▼
系统启动（默认 LAN 192.168.10.1）
以后重新进入 http-uboot：
  拔电 → 按住 Reset 不放 → 插电 → 继续按住直到恢复服务启动（192.168.255.1）
```

## 0.1 铁律（任何一步都不能违反）

1. **绝不 `saveenv`，绝不修改原厂 U-Boot 的 `bootcmd`**
   - 原厂值必须保持 `aq_load_fw 0x0 && bootipq`。
   - 原厂 U-Boot 的 autoboot **不能按键中断**；一旦 `bootcmd` 被改成会失败或
     死循环的内容并保存，就再也进不了可操作的提示符。
   - 本教程在 `IPQ9574#` 下输入的所有 `setenv` 都只是本次会话的临时变量，
     断电即失效，**不要 `saveenv`**。
2. **绝不手工把 chainloader / `u-boot.bin` 写入**
   `0:HLOS`、`0:HLOS_1`、`boot0`、`boot1`、`rsvd_2`。
   - `0:rsvd_2` 只能由 http-uboot 网页里的 **mainline 布局迁移**自动写入
     （它会同时校验 FIT、更新并回读校验 `0:APPSBLENV`）。
3. **不修改 / 不删除 `sbe1v1k-chainloader.itb`**
   - 仓库位置：`release/sbe1v1k-chainloader.itb`
   - 大小：758,532 字节
   - SHA-256：`2aad05c1ee2574874a4570367a090ebf9af66cc02d23db91365ed0b83ef5d702`
4. **刷机 / 写盘期间保持电源稳定**：不要断电、拔线或触碰短接探针。
5. **改布局前先备份**：http-uboot 的 Backup 页 `Download all (.tar)` 至少覆盖
   `boot0`、`boot1` 与 `p1`～`p26`；备份要复制到另一块物理磁盘并记录 SHA-256。
   - 如果设备此前刷过带授权校验的固件（例如私有工程的 v103），还要先备份
     p27 尾部 64 KiB 授权块与 p35（见所用工程的授权说明）。本仓库公开固件
     不启用授权校验，也不会主动写 p27 尾部。
6. **不要走错安装路径**：另一个常见教程（OpenWrt PR #21586）是在串口
   U-Boot 里 `tftpboot initramfs.itb` → 进 Linux 后用 `fw_setenv` 改
   `bootcmd`/`do_boot` 再 `sysupgrade -n`。那套流程与本文的 chainloader
   `http_recovery` 流程混用会破坏启动环境（尤其会改 `bootcmd`），**不要混用**。

## 0.2 短接 CLK 的风险

- 首次进入原厂 U-Boot 必须做 eMMC CLK glitch，这是整个流程最危险的一步。
- glitch 可能损坏 eMMC 数据或引导器；当 U-Boot 因 glitch 无法正确访问 eMMC
  时，在其中持久化环境（`saveenv`）甚至可能写到 flash 开头覆盖引导器。
- 没有 1.8 V 串口工具、稳定串口输出或电子操作经验时，**应停止操作**。
- 不要向风扇测速线或任何未知测试点注入电压（曾有人误接 12 V 损坏设备）。

---

## 1. 工具与材料

| 项目 | 要求 |
|---|---|
| 电脑 | Windows 10/11 + WSL2 Debian/Ubuntu（或原生 Linux）；用于打包、串口终端、TFTP |
| USB-TTL | **明确支持 1.8 V IO** 的适配器或电平转换器（CH340/CP2102/FT232 等需 1.8 V 版本）；3.3 V/5 V TTL 不能直连 |
| 串口线/焊盘 | 路由器串口 4 个焊盘为 `RX TX GND VCC`（见 §3.2）；建议焊接细线或用可靠探针 |
| 短接工具 | 绝缘镊子 / 瞬时探针（短接 eMMC CLK 用） |
| 螺丝刀 + 撬片 | 拆底壳：底部 2 颗螺丝，塑料撬片沿外壳接缝开卡扣 |
| 网线 | 连接 PC 与路由器 LAN 口（TFTP / 网页恢复都用它） |
| 电源 | 稳定供电，刷写期间不要断电（有 UPS 更好） |
| 备份存储 | ≥ 8 GB，NTFS/ext4/exFAT（**不要 FAT32**），最好另备一块物理磁盘 |
| TFTP 服务 | Windows 上 Tftpd64 等；或原生 Linux 的 `tftpd-hpa`/`dnsmasq`（见 §5.1） |
| 浏览器 | Chrome / Edge 等现代浏览器 |

---

## 2. 在 PC 上准备构建 / 打包环境

### 2.1 安装 WSL2（Windows）

以管理员身份打开 PowerShell：

```powershell
wsl --install -d Debian
```

按提示重启并创建**普通 Linux 用户**。不要以 root 构建。也可以使用 Ubuntu 24.04。

- 构建目录必须放在 **WSL 的 ext4** 里（例如 `~/src/SBE1V1K-QSDK`），**不要**
  放在 `/mnt/c`：大小写、权限、性能和符号链接都会出问题。
- 磁盘：快速打包（不改内核/驱动）≥ 5 GB 可用；完整源码构建建议 ≥ 100 GB。
- 内存：≥ 8 GB；完整源码构建建议 16 GB 以上。

### 2.2 安装依赖

**只做免源码快速打包**（打补丁/换 rootfs、刷机）最少需要：

```bash
sudo apt update
sudo apt install -y git tar squashfs-tools
```

**从 QSDK 源码完整构建**还需要：

```bash
sudo apt update
sudo apt install -y \
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
  gettext git libncurses-dev libssl-dev python3-setuptools rsync swig \
  unzip zlib1g-dev file wget bc bzip2 libelf-dev liblzma-dev \
  python3-dev time xxd zstd cpio squashfs-tools
```

### 2.3 环境注意事项

```bash
# 避免 WSL 注入的 Windows PATH 让 make/find -execdir 在打包阶段失败
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
```

可以把这一行加进 `~/.bashrc`。确认仓库在 ext4：

```bash
df -hT ~
# 文件系统应为 ext4；如果是 9p/drvfs（/mnt/c），请换到 $HOME 下
```

### 2.4 克隆仓库

```bash
mkdir -p ~/src && cd ~/src
git clone https://github.com/Hirsi-He/SBE1V1K-QSDK.git
cd SBE1V1K-QSDK
git switch main        # 基础 QSDK 板级固件
# 或：git switch fanchmwrt   # 叠加 FanchmWRT 界面 + 家长控制
```

---

## 3. 打包固件

### 3.1 方式 A：免 QSDK 源码快速打包（推荐）

所有固件成品都在 `out/` 目录。**同时会生成一个 `-raw.bin`，本教程用它刷机。**

**`main` 分支**（`prebuilt/` 底包 + `migration/rootfs` 覆盖层）：

```bash
./migration/repack.sh
# 产物：
#   out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-repack.bin       (tar)
#   out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-repack-raw.bin   (raw，刷机用)
```

**`fanchmwrt` 分支**（`prebuilt/` 底包 + FanchmWRT 用户态覆盖层）：

```bash
./integration/build/rebuild.sh
# 产物：
#   out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11.bin
#   out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11-raw.bin
```

- 底包在仓库里拆成 3 个分卷，脚本会自动拼装并校验 SHA-256；
- 这只改 rootfs（脚本/配置/文件/软件包），kernel/驱动保持底包版本；
- 需要从源码重建 FanchmWRT 用户态时（`fanchmwrt` 分支），见
  `integration/README.md`：`./integration/build/00-fetch-sources.sh` +
  `./integration/build/build-all.sh`。

### 3.2 方式 B：从 QSDK 源码完整构建

只有修改内核 / 驱动 / DTS / ath12k 时才需要，需要你**自行持有的 QSDK 14.0
源码**（本仓库不包含也不提供 QSDK 源码下载）：

```bash
export QSDK=/path/to/qsdk-14.0/qsdk

cd ~/src/SBE1V1K-QSDK
./migration/apply.sh "$QSDK"          # 可选加 --config 同时复制 seed/config
./migration/build.sh "$QSDK" -j"$(nproc)"
./migration/verify.sh "$QSDK"
```

注意事项：

- 不要跑 `make defconfig` / `make olddefconfig`：会丢
  `ARCH_QCOM` / `QCOM_SCM` / `QCOM_SMEM`，链接阶段会失败；
- 没有 `.config` 时 `build.sh` 会自动复制 `migration/seed/config`；
- 产物：`$QSDK/bin/targets/ipq95xx/generic/*sbe1v1k*sysupgrade.bin`；
- 更多细节和常见问题见 [BUILD-GUIDE.md](BUILD-GUIDE.md)。

### 3.3 确认产物格式（非常重要）

`.bin` 只是文件名，**要看内容判断格式**：

| 文件 | 内容 | 用途 |
|---|---|---|
| `*-raw.bin` | offset 0：kernel FIT；补 0 到 **7 MiB（7,340,032 字节）**；其后：rootfs squashfs | **chainloader `http_recovery` 的 mainline 布局刷机用这个（最稳妥）** |
| `*-sysupgrade*.bin`（tar） | POSIX tar：`sysupgrade-sbe1v1k/{CONTROL,kernel,root}`，`CONTROL` 在 `kernel` 之前 | 系统内升级/解包；chainloader 网页也可接受（要求 `CONTROL` 先于 `kernel`） |

> 提示：chainloader 的 mainline raw 校验要求 squashfs 恰好位于 **7 MiB**
> （0x700000）边界；旧文档里的 7,168,000 字节偏移已废弃。仓库脚本已统一
> 按 7 MiB 打包。

快速检查：

```bash
cd ~/src/SBE1V1K-QSDK
ls -l out/

# raw：开头应是 FIT 魔数 d0 0d fe ed
head -c 4 out/*-raw.bin | od -An -tx1
# 输出应为  d0 0d fe ed

# raw：squashfs 魔数 hsqs 的偏移必须是 7340032（= 7 MiB）
grep -abo 'hsqs' out/*-raw.bin | head -1
# 期望类似：  7340032:hsqs

# tar（可选）：查看成员顺序（CONTROL 必须在 kernel 前）与 CONTROL 内容
tar -tvf out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-*.bin | head
tar -xOf out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-*.bin sysupgrade-sbe1v1k/CONTROL
# 期望：BOARD=qcom,ipq9574-ap-al02-c4
```

把 `-raw.bin` 复制到 Windows 可访问的目录（例如 `C:\fw\`），稍后要用 Windows
浏览器上传；WSL 路径可通过 `\\wsl.localhost\Debian12\home\...` 访问，或直接
`cp out/...-raw.bin /mnt/c/fw/`。

### 3.4 校验 http-uboot 文件

```bash
cd release
sha256sum -c SHA256SUMS
# sbe1v1k-chainloader.itb: OK
```

必须是 **758,532 字节**，SHA-256 为
`2aad05c1ee2574874a4570367a090ebf9af66cc02d23db91365ed0b83ef5d702`。

---

## 4. 硬件准备、串口与短接 eMMC CLK

> 如果设备已经安装 http-uboot（能进 `192.168.255.1`，或已刷过本工程固件），
> 跳过本章和第 5 章，直接看第 8、9 节。

### 4.1 拆机

1. 拔掉电源和所有网线，等待电容放电。
2. 拆下底部两颗螺丝（论坛作者说明卡扣缝隙可从靠近这两颗螺丝的位置开始撬）。
3. 用塑料撬片沿外壳接缝逐段释放卡扣；不要用金属刀片伸到 PCB 附近，不要猛拉
   天线线缆。卡扣具体分布可参考 FCC 内部照片：
   - <https://device.report/m/74a5883994bfafb18b315eab9f79aa8d31be53b724b47b9b7501cb9168a83eed>
   - <https://device.report/m/79ebc4a76a3f9db4a64dd8d985ab373a6e08484aecc50bc6f6382a0f427c5e2e>
   - 论坛拆机入口：<https://forum.openwrt.org/t/spectrum-sbe1v1k-ipq9574-openwrt-support/245244/77>

### 4.2 串口焊盘与接线

- 串口参数：**115200 8N1**，逻辑电平 **1.8 V**。
- 焊盘为绿色 PCB 边缘白色丝印框内的 4 个孔（论坛照片从左到右标注为
  `RX TX GND VCC`）：
  - 照片：<https://forum.openwrt.org/uploads/default/original/3X/1/4/14ec6bc7f27c90affed6211b4129a60139b0d8f1.jpeg>
  - 帖子：<https://forum.openwrt.org/t/spectrum-sbe1v1k-ipq9574-openwrt-support/245244/33>
- 接线原则：
  - 路由器 TX → USB-TTL 的 RX
  - 路由器 RX → USB-TTL 的 TX
  - 路由器 GND ↔ USB-TTL 的 GND
  - **不要用 USB-TTL 的 VCC 给路由器供电**；VCC 只作为 1.8 V 电平参考点
    （下文 CLK 短接也接到这个参考点）。
- 接线/焊接必须**断电**进行。
- ⚠️ 论坛有人误把 12 V 加到风扇测速线并损坏设备；不要向风扇 TACH/PWM 或任何
  未知测试点注入电压。

### 4.3 电脑串口终端

- 插上 USB-TTL，确认出现 COM 口；用 PuTTY / Xshell / 串口助手等以
  `115200 8N1`、无流控打开串口。
- 注意有些适配器打开时会拉高 DTR/RTS；如果接线包含复位/启动脚，可能导致设备
  一直处于复位状态。建议使用 3 线（TX/RX/GND），并在串口软件里关闭流控；
  用 Python pyserial 时可在打开后设置 `ser.dtr = False`、`ser.rts = False`。
- 同一串口只能被一个程序占用：如果打不开，先关掉其它终端程序。

### 4.4 eMMC CLK 位置

参考论坛照片（彩色手绘标注了 `clk`、`VCCQ 1.8V`、`gnd`、`VCC 3.8V`、
`dat0`～`dat3`、`rst`，位于屏蔽罩下方、`RP105` 附近）：

- 照片：<https://forum.openwrt.org/uploads/default/original/3X/a/c/ac53fc8ebaa771d1931796b01ad1d0ecc611a4a1.jpeg>
- 帖子：<https://forum.openwrt.org/t/spectrum-sbe1v1k-ipq9574-openwrt-support/245244/5>

本教程采用 2026-07-21 更新后的设备 PR 方法：**把 eMMC `CLK` 短接到板上 UART
`VCC`（1.8 V）参考点**，不要采用旧的 CLK 对 GND 方法。

### 4.5 进入原厂 U-Boot（glitch 步骤）

1. 串口终端保持打开并开始记录日志。
2. 给路由器上电（接好电源，不要接其它会干扰的东西）。
3. 在 U-Boot 加载 FIT image 的阶段，用绝缘瞬时探针把 eMMC `CLK` 短暂点触到
   板上 UART `VCC`（1.8 V）参考点；**看到串口出现 `IPQ9574#` 提示符后立即
   移除短接**。
4. 如果设备直接正常启动了，断电重来即可（这一步本身不会写任何东西）。
5. 进入 `IPQ9574#` 后：**绝对不要输入 `saveenv`**，也不要改 `bootcmd`。

> 没有串口输出、无法稳定停在提示符时，先检查：TX/RX 是否交叉、是否共地、
> 波特率 115200、电平是否 1.8 V、适配器是否被其它程序占用。反复失败或没有
> 把握时请停止，不要盲目加大短接时间或乱碰其它焊盘。

---

## 5. 串口 + TFTP 临时启动 http-uboot（chainloader）

这一步只把 `sbe1v1k-chainloader.itb` 加载到 **RAM** 运行，**不写 flash**；
真正把它安装到 `0:rsvd_2` 是第 7 节 mainline 布局迁移自动完成的。

### 5.1 PC 网络与 TFTP 服务

1. 用网线把 PC 连接到路由器的 **LAN 口**（优先接 1G LAN2/LAN3；拔掉 WAN 和
   其它网线/干扰设备）。
2. 关闭 PC 上会干扰的 DHCP/VPN/虚拟网卡，把连接路由器的有线网卡设为静态：
   - IP：`192.168.1.2`
   - 掩码：`255.255.255.0`
   - 网关 / DNS：留空
3. 把 `sbe1v1k-chainloader.itb` 放到 TFTP 根目录，启动 TFTP 服务。
   - Windows：推荐 Tftpd64（绑定 `192.168.1.2`，TFTP 根目录指向放 itb 的文件夹）；
   - Linux：`tftpd-hpa` 或 `dnsmasq --enable-tftp`；
   - **WSL2 默认 NAT 网络收不到路由器的 TFTP 请求**：请用 Windows 侧 TFTP
     程序，或启用 WSL2 mirrored networking，或换原生 Linux。
4. Windows 防火墙允许入站 UDP 69（必要时允许 ICMP）；或临时放行专用网络。

### 5.2 在串口 U-Boot 里临时加载并启动

在 `IPQ9574#` 提示符下依次执行（**只 setenv，不 saveenv**）：

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.2
tftpboot 0x80000000 sbe1v1k-chainloader.itb
bootm 0x80000000
```

- 等待 TFTP 传输完成（文件 758,532 字节）；`bootm` 后应该看到 chainloader 的
  U-Boot 启动信息。
- 加载地址 `0x80000000` 是 chainloader 上游 README 的推荐值；`0x44000000`
  同样可用。**`tftpboot` 与 `bootm` 必须用同一个地址**；暂存地址不能与
  chainloader 内部加载地址（shim `0x4a188000`、二级 U-Boot `0x4a240000`）
  重叠。
- 原厂 `verify FW` 只认 ELF；OpenWrt/QSDK 的 kernel 是 FIT，`bootipq` 报
  `It is not a elf image` 是正常现象，**不要**试图改 `bootcmd` 绕过。
- 这些 `setenv` 只在本次会话有效；断电后原厂 U-Boot 仍按原厂环境启动。

---

## 6. 进入 http_recovery 恢复网页并先备份

### 6.1 进入恢复网页

chainloader 启动后：
- 串口会显示 `Hit any key to stop autoboot: 8` 倒计时（`bootdelay=8`）；
  在倒计时结束前按任意键（回车）进入 `SBE1V1K>` 命令行，然后执行：

```text
http_recovery
```

- 如果启动时按住 Reset 键，chainloader 会自动执行 `http_recovery`
  （串口会打印 `BTN 'reset'> http_recovery`）。

网络与浏览器：

1. PC 网卡改为 **DHCP**（chainloader 内置 DHCP 会下发 `192.168.255.2/24`），
   或手动设为静态 `192.168.255.2/24`（**不填网关**）。
2. 浏览器打开：<http://192.168.255.1/>
3. 页面出现恢复控制台（`SBE1V1K HTTP Recovery`）。

补充说明：

- 串口打印 `HTTP recovery server listening on http://192.168.255.1/` 即服务就绪；
- 退出网页模式：在串口按 **Ctrl-C**（不要在有上传/擦除操作进行时退出）；
- 需要延长本次会话时间时，在执行 `http_recovery` **之前**临时设置
  `setenv recovery_timeout 600`（单位秒；同样**不要 `saveenv`**）；
- 串口没接好或错过倒计时 → 断电重来，无副作用。

### 6.2 先备份（改布局前必须完成）

1. 打开 **Backup** 页面。
2. 点击 **Download all (.tar)**（生成 `sbe1v1k-emmc-backup.tar`），等待下载完成。
   - 包含 eMMC 硬件分区 `boot0`、`boot1` 以及 GPT 分区 `p1`～`p26` 等；
   - 完整备份超过 7 GB，约需 15 分钟；目标文件系统必须是 NTFS/ext4/exFAT，
     **不能是 FAT32**；浏览器、恢复服务不要中断；
   - 下载完成后把文件复制到另一块物理磁盘，并记录 `sha256sum`。
3. Backup 页面也可以单独下载某个分区（例如 ART / 校准数据）。
4. 说明：这份备份是**分区级**的，不包含用户区 GPT 头、未分配扇区和 RPMB；
   真正扇区级灾难恢复需要用外接 eMMC 读卡器整盘备份。

> 不要跳过备份，也不要在没有备份的情况下修改 GPT 布局。

---

## 7. 应用 mainline 布局（首次安装 http-uboot 到 eMMC）

打开 **eMMC layout** 页面：

1. **Partition profile** 选择 **`OpenWrt mainline / factory-compatible`**
   （mainline）。
2. 在确认框里原样输入（区分大小写）：

   ```text
   SBE1V1K_REPARTITION
   ```

3. 点击页面上的应用按钮（`Apply mainline layout` / `Repartition eMMC`）。
4. 等待页面显示完成（GPT、chainloader、APPSBLENV 均校验通过）。
   **在刷入固件之前不要断电、不要重启。**

这一步内部做了什么（理解后就知道为什么不能手工写）：

- 校验原厂前缀分区 `P1`～`P25`（可选 `P26`）的标签、起始 LBA、大小；
- 重建 mainline 尾部 GPT：`0:HLOS`、`rootfs`、`rootfs_data`、`rsvd_2`；
- 保留当前正在运行的 chainloader FIT，擦除并写入 `0:rsvd_2`（只取前 4 MiB），
  然后回读比对完整 FIT 并校验内部哈希；
- 只更新必要的 `0:APPSBLENV` 变量（`bootargs`、`boot_chainloader`、`do_boot`、
  `do_nothing`、`bootcmd`、布局标记），重算 CRC 并完整回读校验；
- 恢复服务器保持运行，等待你上传固件。

如果设备当前已经是 mainline 布局，迁移不会改 GPT 和系统分区，但仍会安装并
校验 chainloader、更新启动环境。完成后**不要重启**，接着做第 8 节。

---

## 8. 从 http-uboot 刷入固件

1. 打开 **Firmware** 页面；顶部会显示当前目标（mainline 为
   `0:HLOS + rootfs`）和大小限制。
2. 点击 **Choose file**，选择第 3 节生成的 **`*-raw.bin`**（推荐），例如：

   ```text
   out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-repack-raw.bin
   // 或 fanchmwrt 分支：
   out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11-raw.bin
   ```

   - 浏览器按内容识别文件头（FIT + 7 MiB 边界的 SquashFS），不只看扩展名；
   - 仓库生成的 sysupgrade tar（`CONTROL` 在 `kernel` 之前）也可被接受，
     但 raw 更直接；
   - 如果页面提示 `Raw firmware has no SquashFS at a supported layout
     boundary`，多半是镜像不是 7 MiB 边界（见 §3.3 重新打包）。
3. 点击 **Upload firmware**，等待自动完成：
   - 浏览器先提交镜像长度 → U-Boot 擦除 `0:HLOS`、`rootfs`、`rootfs_data`
     → 状态变为 prepared → 浏览器开始传输镜像体 → 写入 eMMC；
   - 写入完成后 U-Boot 回读 FIT 校验内部哈希、回读 SquashFS 超块校验大小，
     然后自动重启。
4. 过程中：
   - **不要关闭/刷新浏览器**，不要断网，不要断电；
   - 页面会显示 Upload / Erase / Write 进度；
   - 需要数分钟，耐心等待。
5. 上传中途失败/中断怎么办：chainloader 位于独立分区 `0:rsvd_2`，不会被这次
   写入破坏；重新进入 http-uboot（见第 9 节）再上传即可。没有回滚机制，也
   没有 A/B 自动切换。

### 8.1 首次启动与验收

- 设备自动重启后，chainloader 从 `0:HLOS` 加载内核、以 `rootfs`（p27）启动；
  如果固件无法启动，chainloader 会自动进入 `http_recovery`。
- 默认 LAN 地址 **`192.168.10.1`**（PC 设为自动获取或用 `192.168.10.2/24`），
  也兼容回落到 `192.168.1.1`；等待 1～3 分钟，浏览器打开
  `http://192.168.10.1/`，或 SSH `root@192.168.10.1`。
- 串口（115200）也能看到启动日志。

逐项检查：

```sh
ubus call system board
cat /tmp/sysinfo/model
ip -br link
iw dev
lsmod | grep -E 'fwx|qca_nss|ecm'
dmesg | grep -Ei 'ath12k|rtl826|qca8081|pwm|mmc|error|fail'
```

1. `br-lan`、`eth0/eth1`、10G/2.5G/1G 端口能协商并通；
2. 三个 radio（2.4/5/6 GHz）出现并能启用，MAC 唯一稳定；
3. LED / 复位键 / 风扇 / 温度显示正常；
4. FanchmWRT 分支：LuCI 出现 FanchmWRT 主题与家长控制菜单，
   `ubus list | grep fwx` 正常；
5. 再备份一次当前配置与 ART。

---

## 9. 以后重新进入 http-uboot（拔电 → 长按 Reset → 上电）

http-uboot 安装好之后，以后**不需要再拆机、短接 CLK 或接串口**：

### 方法一：Reset 键（推荐）

1. 拔掉路由器电源；
2. **按住 Reset 键不放**；
3. 插上电源，继续按住不要松手；
4. chainloader 启动时检测到 Reset 被按住，会自动进入 `http_recovery`
   （串口可见 `BTN 'reset'> http_recovery` 和
   `HTTP recovery server listening on http://192.168.255.1/`）；
5. PC 网线接 LAN 口，网卡设为 DHCP（获得 `192.168.255.2/24`）或静态
   `192.168.255.2/24`（不填网关），浏览器打开
   <http://192.168.255.1/>；
6. 看到恢复页面后即可松开 Reset。

注意：

- 必须**从上电前一直按住**，直到恢复服务启动；松手过早设备会正常启动固件。
- 没成功就断电重来，这一步不会写 flash、没有副作用。

### 方法二：串口打断

接串口（115200 8N1）上电，在 `Hit any key to stop autoboot: 8` 倒计时结束前
按任意键进入 `SBE1V1K>`，执行 `http_recovery`。退出网页模式在串口按 Ctrl-C。

### 方法三：自动进入

如果固件损坏/缺失导致启动失败，chainloader 的 `bootcmd` 会自动转入
`http_recovery`。

进入网页后，升级固件仍然在 **Firmware** 页面上传 `*-raw.bin`（或系统已启动
时在系统内 sysupgrade）。升级会擦除 `rootfs_data`，需要保留配置请先备份。

---

## 10. 更新 http-uboot 自身

一般不需要更新；本仓库固定使用校验过的 `release/sbe1v1k-chainloader.itb`。

如确需更新，在恢复网页打开 **Chainloader** 页面，上传原始
`sbe1v1k-chainloader.itb`：

- mainline 布局自动写入 `0:rsvd_2`，large 布局写入 `chainloader`；
- 只接受 raw `.itb`（上限 4 MiB），不接受 `u-boot.bin`、OpenWrt 固件或
  `*-partition.img`；
- 目标分区会先被完整擦除；写盘期间不能断电，否则可能丢掉恢复引导；
- **不要**在 Firmware 页面传 chainloader，也不要把 chainloader/`u-boot.bin`
  手工写进 `0:HLOS`、`0:HLOS_1`、`boot0`、`boot1`。

---

## 11. 故障排查

| 现象 | 可能原因 | 处理 |
|---|---|---|
| 串口打不开 / 被占用 | 其它终端程序占用 | 关闭 Xshell/PuTTY/串口助手后重试；安装 CH340 等驱动 |
| 串口乱码 | 波特率/电平/接线不对 | 115200 8N1，1.8 V 电平，TX/RX 交叉，GND 共地 |
| 进不了 `IPQ9574#` | 短接时机/位置不对，或串口没看到 | 断电重试；确认 eMMC CLK 位置与 1.8 V 参考点；不要 `saveenv` |
| `tftpboot` 超时 | IP/网口/防火墙/TFTP 配置 | PC 固定 `192.168.1.2/24`，接 LAN 口，放行 UDP 69，确认 TFTP 根目录；WSL2 用 Windows 侧 TFTP |
| `bootm` 报错 / 无输出 | 加载地址不一致、文件损坏 | `tftpboot`/`bootm` 用同一地址；可换 `0x44000000`；核对 itb SHA-256 |
| `192.168.255.1` 打不开 | PC IP 不对 / 恢复服务未启动 | PC 设 `192.168.255.2/24` 不填网关；确认串口打印 listening；重新执行 `http_recovery` |
| 备份下载中断 | 磁盘空间/格式/网络 | 确保 > 8 GB 空间且非 FAT32，保持浏览器与服务器运行，重新下载 |
| `Apply mainline layout` 被拒 | 分区前缀不是原厂标准布局 | 不要强刷；保留备份和串口日志，先确认 GPT/分区表 |
| 固件被拒 / `no SquashFS at a supported layout boundary` | raw 不是 7 MiB 边界，或布局不匹配 | 重新用仓库脚本打包，确认 `grep -abo hsqs` 为 `7340032:hsqs` |
| 固件被拒 / tar 格式不对 | tar 缺 `CONTROL` 或在 `kernel` 之后 | 用 `*-raw.bin`；或确认 tar 中 `CONTROL` 是第一个文件成员 |
| 上传中断后无法启动 | 目标分区已擦除 | chainloader 仍在 `0:rsvd_2`：断电 → 按住 Reset → 上电，重新进网页上传 |
| 刷完无 IP / 无后台 | 还在启动、IP 不同、配置残留 | 等 2～3 分钟；尝试 `192.168.10.1` 和 `192.168.1.1`；串口看日志，必要时重刷 raw |
| 原厂 `bootipq` 报 `It is not a elf image` | FIT 内核不是 ELF | 正常现象；走 chainloader，不要改 `bootcmd` |

---

## 附录：关键数值与分区

### mainline 布局（1 扇区 = 512 字节）

| 用途 | 分区名 | 起始 LBA | 扇区数 | 起始字节 | 大小 |
|---|---|---:|---:|---:|---:|
| 内核 | `0:HLOS` | 81954 | 14336 | 41,960,448 | 7 MiB |
| 根文件系统 | `rootfs` | 110626 | 249856 | 56,640,512 | 122 MiB |
| 数据/overlay | `rootfs_data` | 610338 | 1048576 | 312,493,056 | 512 MiB |
| http-uboot | `rsvd_2` | 5201954 | 65536 | 2,663,400,448 | 32 MiB（使用前 4 MiB） |

### 固件布局

```text
raw（mainline）：offset 0 → kernel FIT
                 offset 7,340,032（7 MiB）→ rootfs squashfs
tar：            sysupgrade-sbe1v1k/CONTROL   (BOARD=...)
                 sysupgrade-sbe1v1k/kernel
                 sysupgrade-sbe1v1k/root
```

### 文件与来源

| 文件 | 说明 |
|---|---|
| `release/sbe1v1k-chainloader.itb` | http-uboot / chainloader，758,532 B，SHA-256 `2aad05c1ee2574874a4570367a090ebf9af66cc02d23db91365ed0b83ef5d702` |
| <https://github.com/YYH2913/http-uboot>（分支 `sbe1v1k`） | chainloader 源码与上游 README |
| <https://github.com/openwrt/openwrt/pull/21586> | SBE1V1K 设备支持与 eMMC glitch 安装说明 |
| <https://forum.openwrt.org/t/spectrum-sbe1v1k-ipq9574-openwrt-support/245244> | 拆机、串口、eMMC 引脚照片讨论 |

配套文档：

- [FLASH-GUIDE.md](FLASH-GUIDE.md)：铁律、分区、sysupgrade / TFTP 冷启动 / 救砖速查；
- [BUILD-GUIDE.md](BUILD-GUIDE.md)：QSDK 源码构建细节与常见问题。