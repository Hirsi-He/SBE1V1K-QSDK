# release：发布资产

## sbe1v1k-chainloader.itb

Askey SBE1V1K 的二阶段 U-Boot（http-uboot / chainloader），带 `http_recovery`
网页恢复界面。

| 项 | 值 |
|---|---|
| 文件 | `sbe1v1k-chainloader.itb` |
| 大小 | 758,532 字节 |
| SHA-256 | `2aad05c1ee2574874a4570367a090ebf9af66cc02d23db91365ed0b83ef5d702` |
| 上游源码 | <https://github.com/YYH2913/http-uboot>（分支 `sbe1v1k`） |
| 许可 | GPL-2.0+（U-Boot 衍生） |

校验：

```bash
sha256sum -c SHA256SUMS
```

用途（详见 [../docs/HTTP-UBOOT-GUIDE.md](../docs/HTTP-UBOOT-GUIDE.md)）：

- **首次安装**：在原厂 U-Boot `IPQ9574#` 下通过串口 + TFTP 临时启动：

  ```text
  setenv ipaddr 192.168.1.1
  setenv serverip 192.168.1.2
  tftpboot 0x80000000 sbe1v1k-chainloader.itb
  bootm 0x80000000
  ```

  然后在 `http_recovery` 网页的 eMMC layout 页应用 mainline 布局，由
  chainloader 自动把它自己写入 `0:rsvd_2` 并更新 `0:APPSBLENV`。
- **更新自身**：在恢复网页 **Chainloader** 页上传原始 `.itb`。

注意事项：

- **不要修改或删除本文件**；任何字节变化都会破坏校验。
- 绝不要把本文件或 `u-boot.bin` 手工写入 `0:HLOS`、`0:HLOS_1`、`boot0`、
  `boot1`、`rsvd_2`；也绝不在原厂 U-Boot 里 `saveenv` 或修改 `bootcmd`。
- 这是 raw FIT（不是 4 MiB 填充的 `*-partition.img`），不能用于离线整分区写入。
