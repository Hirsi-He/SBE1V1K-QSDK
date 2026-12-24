# FanchmWRT 集成实现（当前方案）

> 2026-12-18。实现代码在 [`integration/`](../integration/README.md)；
> 这里只记录结论、关键取舍和验收结果。

## 0. 界面截图（实机，SBE1V1K）

| 仪表盘 | 应用过滤规则 |
|---|---|
| ![仪表盘](images/fanchmwrt/dashboard.png) | ![应用过滤](images/fanchmwrt/appfilter.png) |

![在线特征库](images/fanchmwrt/feature.png)

## 1. 方案

**QSDK v104 底包 + FanchmWRT 26.11 用户态覆盖**：

- 内核、驱动、DTS、NSS/PPE/ECM、10G、风扇/LED 全部沿用 v104，不重编；
- 只替换/新增用户态：FanchmWRT 主题、18 个 `luci-app-fwx-*`、`fwxd`、
  `fwx.ko`、`uci.so`、配置与 init 脚本；
- 产物 40.9 MB rootfs（原 39.3 MB），写 p27 不碰尾部 64 KiB 授权块。

为什么不是「FanchmWRT 整树编译」：会丢 ath12k Wi-Fi 7、NSS/ECM、10G；
本机也没有 QSDK 14.0 源码（CodeLinaro 需要账号）。

## 2. fwx.ko 移植（核心）

上游依赖内核补丁给 `struct nf_conn` 加 `fwx_data`。QSDK 不能改该结构体
（`ecm.ko`、`qca-nss-ppe*.ko` 会 ABI 错位）。移植做法：

| 问题 | 处理 |
|---|---|
| 每连接状态 | 模块内部哈希表（`fwx_ct_store.c`），键 = nf_conn 指针 + 五元组哈希，600 s TTL |
| 软中断里 `proc_mkdir_data()` 取 mutex | 关闭 per-client proc 目录（调试接口，fwxd 不读） |
| 定时器里 `kmalloc(GFP_KERNEL)`（cJSON） | 改 `in_atomic() ? GFP_ATOMIC : GFP_KERNEL` |

结果：`vermagic=6.6.116+ SMP preempt mod_unload aarch64`，与 QSDK 内核一致；
实机应用识别正常（访问 GitHub 识别为 appid 8181）。

## 3. 用户态

- `fwxd`：musl 静态，静态链接 libubox/libubus/libuci/libjson-c/sqlite3；
  在线规则库更新（curl/openssl）关闭，本地 `feature.bin` 生效。
- `uci.so`：单独编译的 Lua uci 绑定，`rule_manager`（时间/家长控制规则）
  依赖它；目标 rootfs 原来没有 `libuci-lua`。
- 主题/应用按 `luci.mk` 规则安装：`luasrc → /usr/lib/lua/luci`、
  `htdocs → /www`、`ucode → /usr/share/ucode/luci`、`root → /`。

## 4. 实机验证（v103 热装，未刷机）

- `modprobe fwx` 成功，无 `sleeping function` 告警；
- `ubus list` 出现 `fwx`；`fwxd`、`rule_manager` 常驻；
- `class_list`、`get_all_users`、`get_active_app_records` 返回正常；
- LuCI 页面 200：`/admin/fwx_parental_control/appfilter/rules`，
  主题资源（cascade.css、menu-fanchmwrt.js）全部 200。

## 4.1 在线特征库（2026-12-19）

- fwxd 已启用 `fwx_feature_online.c`（静态 libcurl + mbedTLS，`09-curl.sh`）；
- 官方接口 `api.openappfilter.com` **免费包可匿名下载**：
  - `26.09.10`：358 个应用、2.2 MB（feature.bin + 507 个图标），`free=1`；
  - `26.12.12`：568 个应用、`free=0`，需官方 token（订阅内容，本工程不分发）。
- 实机实测：`start_feature_online_update` 成功，`get_feature_info` →
  `version 26.09.10 / app_count 358`；`class_list` 出现微信(1002)、
  王者荣耀(2001)、哔哩哔哩(3014)、淘宝(4001)、QQ音乐(5002) 等。
- 入口：LuCI「高级 → 特征库 → 在线配置」。

## 4.2 已知问题：IPv6 流量不参与过滤

国内站点大量走 IPv6（`2409:…`）。实测 fwx 模块的客户端表里 IPv6 一直是
`::`（`/proc/net/af_client`），`find_af_client_by_ipv6()` 找不到终端，
IPv6 流量直接 `NF_ACCEPT`，规则不生效；强制 IPv4 时同一规则能正常识别。
下一步需要给 `fwx.ko` 补 IPv6 客户端学习（或按二层 MAC 直接关联），
再做一次实机验证。

## 4.3 已知问题：规则名中文在列表里显示乱码

应用过滤规则用中文名保存后，`uci get` 读出来是正确的 UTF-8，但列表页
（`luci-app-fwx-appfilter` 的 `rules.htm` 经 `luci.jsonc` 转 JSON）会显示
乱码；英文/数字规则名正常。属于 lua-jsonc 的编码问题，后续可改成
ASCII 规则名或用 ucode 重写该接口。

## 5. 固件

**2026-12-19 最终构建（不含授权校验）**：

```
out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11.bin
  sha256 2c61711ffdb1ea786d271272d829f820bfe991d3bb716a66f7369b69b0c5c963
  48,609,280 B（sysupgrade tar）
out/openwrt-ipq95xx-generic-qcom_sbe1v1k-sysupgrade-fanchmwrt-26.11-raw.bin
  sha256 21dd966b7a5ddcc885887078f332f5c135743c1e19c0c75ec846d601935a9d55
  48,603,136 B（chainloader http_recovery 用）
```

包含：FanchmWRT 26.11 主题/18 个应用、中文 .lmo、`fwxd`（含在线特征库，
静态 libcurl+mbedTLS）、移植版 `fwx.ko`（无内核补丁 + GFP_ATOMIC 修复）、
`uci.so`、CA 证书。**不含授权检查**（无 85/S10 守护）。

kernel = v104 kernel.fit（sha256 `776f2da8…`，未改）；
fwx.ko sha256 `ff73a0a7…`。

`sysupgrade -T` 报 `not a valid FIT image` 是 QSDK `platform.sh` 只认 FIT
分区的正常现象，v104 原包同样如此；用 chainloader `http_recovery` 刷 raw，
或 SSH 内直接写 p25/p27（`integration/README.md`）。完整刷机步骤（含首次
安装 http-uboot、重置键重进恢复页）见
[docs/HTTP-UBOOT-GUIDE.md](HTTP-UBOOT-GUIDE.md)。