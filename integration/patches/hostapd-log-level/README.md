# QSDK hostapd 日志级别修复（二进制补丁）

QSDK hostapd 源码（`qca/src/network/services/hostapd`）里有两处把调试信息按
错误/警告级别打印，启动日志里各刷一行/四行。由于本机没有可用的 QSDK musl
交叉编译器，直接对固件自带的 `/usr/sbin/hostapd` 做两处 4 字节指令补丁
（仅改 `wpa_printf` 的 level 参数，不改任何控制流）：

| 文件偏移 | 原指令 | 改为 | 对应源码 |
|---|---|---|---|
| `0x1b284` | `mov w0, #5`（MSG_ERROR） | `mov w0, #2`（MSG_DEBUG） | `src/hostapd_if/hostapd_if.c:394` `wpa_printf(MSG_ERROR, "%s", __func__)`（`hostapd_if_init`） |
| `0x164a58` | `mov w0, #4`（MSG_WARNING） | `mov w0, #2`（MSG_DEBUG） | `src/ap/dfs.c:1511` `set_dfs_state_freq()` 对 160MHz 内非雷达子信道（5180–5240）的 `Can't set DFS state for freq%d MHz` |

原厂二进制 sha256：`91f83fa75d2f439a6dc5391e41fc92e2d48bed346794f51dd5b8008bb9034064`
补丁后（`integration/files/usr/sbin/hostapd`）：
`7287c533a987ee51a623d1f09e378f927f16005b9aa910c879c3e9394937b404`

验证：`objdump` 两个位置均为 `mov w0, #0x2`；冷启动后 `hostapd_if_init` 与
`Can't set DFS state` 不再出现，AP/MLO/160MHz/PPE-DS 均正常。