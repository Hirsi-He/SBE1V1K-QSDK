# FanchmWRT 用户态集成层（分支 `fanchmwrt`）

把 **FanchmWRT（26.11 / 25.12.6 同源，`package/fcm` 内容一致）** 的 LuCI 主题、
仪表盘、家长控制（应用过滤 / MAC 过滤 / 用户与时间规则）装进
**SBE1V1K 的 QSDK 14.0 固件**，**不改内核、不改板级驱动**。

- 底座：`prebuilt/base-v104-open.bin`（kernel FIT + rootfs squashfs，板级/驱动/
  NSS/ECM 全在里面）；**不包含、也不需要 QSDK 源码**；
- 用户态：FanchmWRT 主题 + 18 个 `luci-app-fwx-*` + `fwxd` + 移植版 `fwx.ko`；
- 产物：`*-sysupgrade.bin`（tar）与 `*-raw.bin`（chainloader http_recovery）；
- **不含授权校验**，不触碰 p27 尾部 64 KiB 授权块。

## 快速出固件（不需要工具链、不需要源码）

```bash
./integration/build/rebuild.sh
# 产物：out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11*.bin
```

只依赖 `tar` + `squashfs-tools`。用的是仓库里的：

| 文件 | 内容 |
|---|---|
| `prebuilt/base-v104-open.bin.part*` | QSDK 底包（kernel + rootfs） |
| `integration/prebuilt/rootfs-overlay.tar.gz` | FanchmWRT 用户态覆盖层（含 `fwxd`/`fwx.ko`/`uci.so`/主题/翻译） |

## 从源码重建用户态

```bash
./integration/build/00-fetch-sources.sh     # 拉 FanchmWRT/OpenWrt 依赖/mbedTLS/curl 源码
./integration/build/build-all.sh            # 编译 fwxd/fwx.ko/uci.so + 打固件
```

- `03-fwxd.sh`：musl 静态编译 `fwxd`（libubox/ubus/uci/json-c/sqlite 静态，
  libcurl+mbedTLS 提供在线特征库）；
- `04-kmod.sh`：移植版 `fwx.ko`。**没有 QSDK 内核构建树时自动使用
  `integration/prebuilt` 里的预编译模块**；
- `06-luci-lua.sh`：`uci.so`（`rule_manager` 时间规则要用）；
- `08-i18n.sh`：18 个中文 `.lmo`；
- `05-stage.sh` + `07-image.sh`：组装覆盖层、重打 squashfs/固件。

需要：WSL/Linux（ext4）、`cmake` 由 `00-toolchain.sh` 自带下载、
`unzip`（拉 sqlite amalgamation 用）。

## 关键移植：fwx.ko 不能直接用上游源码

FanchmWRT/OAF 的应用过滤内核模块依赖**内核补丁**给 `struct nf_conn` 增加
`fwx_data` 字段。QSDK 内核不能改这个结构体（`ecm.ko`、`qca-nss-ppe*.ko`
等预编译模块会 ABI 错位），本仓库的移植（`patches/fwx-kmod/`）：

1. `fwx_ct_store.c/h`：每连接状态放进模块内部哈希表，键 =
   `(nf_conn 指针, 五元组哈希)`，600 s TTL；
2. `fwx_main.c`：用本地 `struct fwx_ct_state` 读写，替换 `ct->fwx_data.*`；
3. `fwx_client_fs.c`：关闭 per-client proc 目录（调试用），避免软中断里
   取 mutex；
4. `k_json.c`：cJSON 分配改 `GFP_ATOMIC`（定时器上下文）；
5. `fwx_mac.c`：MAC 链表分配改 `GFP_ATOMIC`（持锁调用）。

结果：vermagic `6.6.116+ SMP preempt mod_unload aarch64`，可直接加载到 QSDK 内核。

## 刷机

完整步骤见 [docs/HTTP-UBOOT-GUIDE.md](../docs/HTTP-UBOOT-GUIDE.md)（打包 →
短接 CLK → 串口刷 http-uboot → 网页刷固件 → Reset 重进恢复）。

- 设备已有 http-uboot：在恢复网页 **Firmware** 页上传 `*-raw.bin`；
  首次安装 / 切换布局才需要在 **eMMC layout** 页应用 mainline 并先做 Backup；
- 设备已能 SSH 时可保留配置写 p25/p27：

```bash
cd /tmp && tar xf <bin> sysupgrade-sbe1v1k/kernel sysupgrade-sbe1v1k/root
dd if=sysupgrade-sbe1v1k/kernel of=/dev/mmcblk0p25 bs=4096 conv=fsync
dd if=sysupgrade-sbe1v1k/root   of=/dev/mmcblk0p27 bs=4096 conv=fsync
sync && reboot
```

`sysupgrade -T` 会报 `not a valid FIT image`（QSDK platform.sh 只认 FIT 分区），
v104 原包同样如此，不是镜像坏了。

> 刷前请备份配置；如果设备此前刷过带授权校验的固件，另先备份 p27 尾部
> 64 KiB 授权块与 p35。本仓库公开固件不启用授权校验。

## 刷机后

```bash
lsmod | grep fwx
ubus list | grep fwx
ubus call fwx common '{"CopyRight":"www.fanchmwrt.com","api":"class_list","data":{}}'
```

LuCI 出现 FanchmWRT 主题与「家长控制 / 应用过滤 / MAC 过滤」；
「高级 → 特征库 → 在线配置」可拉官方免费库（358 应用，含国内应用）。

## 已知限制

- **在线特征库**：免费包（358 应用）域名/端口识别；付费包（568 应用，
  含协议签名）需要官方 token，本仓库不包含也不分发；
- **按应用识别对国产 App 有限**：微信等私有协议（mmtls）+ IP 直连的流量，
  免费库识别不了；可靠做法是域名拦截或整机/时间管控；
- IPv6：如果终端经其它路径访问 IPv6，路由器无法管控（见文档）；
- `.po` 翻译已编译为 `.lmo`；per-client proc 调试接口关闭。

## 许可

- 本目录自有代码：GPL-2.0-only；
- FanchmWRT `package/fcm`：GPL-2.0（`fwxd`/`fwx`），主题 Apache-2.0；
- QSDK 组件按 Qualcomm 许可，不随本仓库分发源码。