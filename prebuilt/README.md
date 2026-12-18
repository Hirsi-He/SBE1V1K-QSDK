# 预编译基础镜像（base-v104-open）

这是不依赖 QSDK 源码进行**快速打包**的底包：

- `base-v104-open.bin`：OpenWrt sysupgrade tar，内含
  - `sysupgrade-sbe1v1k/kernel`：已编译的 kernel FIT
  - `sysupgrade-sbe1v1k/root`：已编译的 rootfs squashfs（含驱动/软件包）

| 项 | 值 |
|---|---|
| 大小 | 43,939,840 B |
| SHA-256 | `be5cdea69ec10abddb9439f351abe62d2d74b48e807c0a756882b8dad64c87b0` |
| kernel FIT SHA-256 | `da9b81a6408413fadde5c77721b60c4d21fb389e3411eb220bf187ba68aa3c52` |
| rootfs SHA-256 | `14de27a98701496dea3274b42c1dcd810d288dc672657118936aa1fa719c2f1a` |

## 它包含什么

- 已编译的 QSDK kernel / 驱动 / 软件包（例如 `ecm.ko`、`qca-nss-ppe.ko` 等）；
- 上述 `ecm.ko`/`qca-nss-ppe.ko` 等驱动支持 NSS/PPE/ECM 硬件加速；
- OpenWrt rootfs、LuCI、板级脚本；
- 不含授权校验脚本、ECM/PPE/FSE 的运行时配置脚本（默认底包已清理）；
  默认底包不含启用/调优加速的运行时脚本。

## 它不包含什么

- QSDK 源码、内核源码、驱动源码；
- 作者对 NSS/PPE/ECM 的修改补丁源码；
- 设备授权/许可证、安装器、原厂备份。

## 分卷说明

由于 GitHub API 的单次上传限制，`base-v104-open.bin` 在仓库里拆成 3 个分卷：

```
base-v104-open.bin.part0
base-v104-open.bin.part1
base-v104-open.bin.part2
```

`repack.sh` 会自动按顺序拼装并校验 SHA-256，不需要手动处理。也可以手动拼：

```bash
cat prebuilt/base-v104-open.bin.part* > prebuilt/base-v104-open.bin
sha256sum -c prebuilt/SHA256SUMS
```

完整的 `base-v104-open.bin` 是生成文件，不单独入库。

## 怎么用

```bash
./migration/repack.sh
```

默认以本目录的 `base-v104-open.bin` 为底包，叠加 `migration/rootfs`，
输出 `out/openwrt-...-repack.bin` 和 `-raw.bin`。

这只改 rootfs（脚本/配置/文件/软件包）；**kernel 和已编译驱动保持底包版本**。
要改内核/驱动/DTS/ath12k，必须用 QSDK 源码走 `migration/build.sh`。

> QSDK 编译产物（kernel/驱动/软件包）的再分发受 Qualcomm 许可约束；
> 公开分发前请确认你有相应权利。