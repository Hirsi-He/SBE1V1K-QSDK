# migration：SBE1V1K 板级覆盖层

本目录是 SBE1V1K（Askey RTQ7300T，IPQ9574）在 QSDK 14.0 / OpenWrt 24.10
上的板级差异。`apply.sh` 把它覆盖到 QSDK 源码树，`build.sh` 编译固件。

## 目录

| 路径 | 内容 |
|---|---|
| `apply.sh` | 把 `tree/` 和 `rootfs/` 应用到 QSDK；重建 rc.d 软链 |
| `build.sh` | 在 QSDK 树里执行 `make`，输出 sysupgrade bin |
| `repack.sh` | 以 `prebuilt/` 基础镜像 + rootfs 覆盖层重打包（不需要 QSDK 源码） |
| `verify.sh` | 覆盖后自检关键文件/配置 |
| `links.txt` | 需要创建的 `/etc/rc.d` 软链（每行：相对路径<TAB>目标） |
| `seed/config` | 默认 `.config`（首次构建用） |
| `seed/feeds.conf` | QSDK feed 配置 |
| `seed/*.seed` | 额外 package seed |
| `tree/` | 覆盖到 QSDK 源码树的文件（DTS、target 文件） |
| `rootfs/` | 覆盖到 `$QSDK/files/` 的 rootfs 文件 |

## 应用

```bash
./apply.sh /path/to/qsdk-14.0/qsdk
# 或同时使用默认配置
./apply.sh --config /path/to/qsdk-14.0/qsdk
```

被覆盖的旧文件会备份到 `$QSDK/.migration-backup-<时间戳>/`。

## 编译

```bash
./build.sh /path/to/qsdk-14.0/qsdk -j$(nproc)
```

产物：

```
bin/targets/ipq95xx/generic/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade.bin
```

raw 布局：kernel FIT 在 0，rootfs squashfs 在偏移 **7340032**（7 MiB，
chainloader mainline 校验边界）；sysupgrade tar 的 `CONTROL` 排在 `kernel`
之前。

## 直接打包（不需要 QSDK 源码）

```bash
./repack.sh
# 或指定底包/覆盖层
BASE_IMG=/path/to/base.bin OVERLAY=/path/to/rootfs ./repack.sh
```

默认使用 `../prebuilt/base-v104-open.bin`（已编译 kernel/驱动/软件包），
叠加本目录的 `rootfs/`，输出 `../out/...-repack.bin` 和 `-raw.bin`。
只改 rootfs；kernel/驱动保持底包版本；完整源码构建见上。

## 自检

```bash
./verify.sh /path/to/qsdk-14.0/qsdk
```

## 板级内容

- `tree/target/linux/feeds/files-6.6/.../ipq9574-sbe1v1k.dts`：
  板级 DTS（PCIe、WiFi、10G PHY、LED、风扇、eMMC、分区）。
- `.../ipq9574-sbe1v1k-memfix.dtsi`：修正 bootloader 多报 1 MiB memory
  bank 导致的 ath12k MHI IOVA 窗口截断。
- `tree/target/linux/feeds/ipq95xx/base-files/**`：
  网络/端口映射、WiFi 配置、LED、风扇、温度、健康检查、LuCI 页面。
- `rootfs/**`：随镜像进入 `/` 的运行时脚本（WiFi apply、温度、LuCI 覆盖）。
- `rootfs/etc/init.d/sbe1v1k-ecm`、`etc/modules.d/56-ecm`、
  `etc/ath12k-module-params.d/fse-off`、`etc/sysctl.d/99-sbe1v1k-perf.conf`：
  NSS/PPE/ECM 加速运行时配置（默认启用）。
- `rootfs/lib/modules/6.6.116+/qca-nss-ppe.ko`：预编译的 PPE 驱动模块。

## 不包含

- 完整 QSDK/OpenWrt 源码（请使用你自有的 QSDK 源码）；
- ath12k/QSDK 驱动源码；
- 作者对 NSS/PPE/ECM 硬件加速的修改补丁源码；
- 刷机工具、设备授权/许可证、原厂备份。

> `prebuilt/` 底包含编译后的驱动（含 QCN9274 BDF/hw2.0 适配）和
> NSS/PPE/ECM 加速运行时配置，默认启用加速。从 QSDK 源码构建时使用 QSDK
> 原始驱动组件，不含作者的驱动源码补丁，不能保证与底包等价；需要与底包
> 一致的可工作 WiFi/加速，请用 `repack.sh`。

构建时 QSDK 里的原始组件按 `seed/config` 参与编译；如需裁剪，请自行修改
`.config`。

## 注意

- 构建目录放在 WSL 的 ext4 中，不要放 `/mnt/c`。
- 不要跑 `make defconfig` / `make olddefconfig`，会丢掉
  `ARCH_QCOM`/`QCOM_SCM`/`QCOM_SMEM`。
- 刷机前先读 [../docs/FLASH-GUIDE.md](../docs/FLASH-GUIDE.md)，不要
  `saveenv`、不要手写 `0:HLOS`。