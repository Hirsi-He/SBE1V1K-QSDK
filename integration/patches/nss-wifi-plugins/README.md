# qca-nss-wifi-plugins：静默 VP stats_cb 启动日志

`qca_nss_wifi_plugins.c` 的 `qca_nss_wifi_plugin_vp_cfg_update()` 在每次创建
PPE VP 成功时用 `pr_err("VP at port num : %u, updated with stats_cb", ...)`
打印一条普通状态信息（开机 3 次，`kern.err`），内容无害且无格式化换行。

补丁 `quiet-vp-stats-log.patch` 改为仅调用
`ppe_vp_update_vp_stats_cb(vp_num, vpui->stats_cb)`，不再打印。

## 构建（WSL2 Debian12）

源码在 QSDK 镜像树：
`/home/hirsi/qsdk-mirror/qsdk-14.0/qsdk/qca/src/nss/clients/qca-nss-wifi-plugins/`；
把 `qca_nss_wifi_plugins.c` 覆盖进去打补丁后，用 Debian
`aarch64-linux-gnu-gcc` 对 `~/build/linux-6.6` 编译（QSDK 自带工具链需 glibc 2.38
本机跑不了）：

```sh
INC=<qsdk>/staging_dir/target-aarch64_cortex-a73+neon-vfpv4_musl/usr/include
make -C ~/build/linux-6.6 ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=<workdir> \
  EXTRA_CFLAGS="-I$INC/qca-nss-ppe -I$INC/qca-nss-ppe-ds -I$INC/qca-ssdk \
    -I$INC/qca-ssdk/fal -I$INC/qca-ssdk/init -I$INC/qca-nss-ppe-vp" \
  KBUILD_MODPOST_WARN=1 modules
aarch64-linux-gnu-strip --strip-unneeded qca-nss-wifi-plugins.ko
```

产物放入 `integration/files/lib/modules/6.6.116+/qca-nss-wifi-plugins.ko`
（sha256 `64dc95c8eb9a5f60cc7b9095bd94228bca6c1175da7f7a7666baca16382c2751`）。
该模块依赖 `qca-nss-ppe-vp`/`qca-nss-ppe-ds`/`qca-nss-ppe`，由
`integration/files/etc/modules.d/05-sbe-nss` 按真实符号依赖顺序先行加载
（预编译 QSDK 模块的 `.modinfo depends` 不完整，直接按原 modules.d 顺序加载
会触发大量 `Unknown symbol` 启动报错）。