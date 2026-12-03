# OnuWRT — XG040 MF Firmware

XG-040G-MD (AN7581, 内核 5.4.55) 固件定制脚本与打包工具。

## 仓库结构

```
rootfs/                    # MF rootfs 定制脚本（只含 xg040-* 定制文件，非完整 OpenWrt 树）
  etc/init.d/              # init 脚本（mcastfix + xg040-* 共 22 个）
  lib/preinit/             # preinit 钩子（05_ubi_init, 06_ubi_volume）
  lib/upgrade/             # sysupgrade 平台脚本（platform.sh v3 分件版）
  usr/bin/                 # 定制工具（xg040-ctl, cfgbak, link-guard 等）

scripts/                   # 打包脚本
  build-rootfs.sh          # 从基础 rootfs + 定制脚本重打 rootfs.sq
  build-linux-fit-mf.py    # 打 MF kernel FIT 镜像（tf 头 + HDR3 + FIT）
  build-chainloader-fit.py # 打 MF chainloader FIT 镜像
  build-mainimg.py         # 打 mtdnl mainimg（合并 kernel+rootfs）
  test-v3-dispatch.sh      # platform.sh v3 分件单测

.github/workflows/
  build.yml                # GitHub Actions（手动 dispatch，校验 + 构建 rootfs）
  build-firmware.yml       # GitHub Actions（从 SDK 完整构建固件）
```

## v3 10 分区布局

```
mtd0 bootloader    512K
mtd1 romfile       256K
mtd2 chainloader   1M    @0xC0000
mtd3 kernel        4.5M  @0x1C0000
mtd4 rootfs        36M   @0x640000
mtd5 reserve       5M    @0x2A40000
mtd6 bosa          256K
mtd7 ri            256K
mtd8 rootfs_data   ~190M
mtd9 all_flash     整片
```

## 关键脚本说明

### platform.sh (v3 分件版)
- 判据：`/proc/mtd` 同时有 `chainloader` + `reserve` → v3 布局
- 魔数分派：`@0x0=hsqs` → rootfs 件；`@0x2000=HDR3` → kernel 件
- 各写各的分区，绝不碰 all_flash / chainloader

### mcastfix (21.02 兼容版)
- dispatch 用 `MCAST_SUBCMD` 环境变量（不用 EXTRA_COMMANDS）
- 三处 `exec 1000<&-` 防锁 fd 泄漏（procd restart wedged 根因）

### 05_ubi_init
- grep 匹配 `"(data|apps|rootfs_data)"` —— v3 布局 mtd8 标签是 `rootfs_data`

### 06_ubi_volume
- 厂商表判据 `nsb_master`（v3 无 → 走 mtdnl 卷内备份路径）
- 坏卷自愈 + 配置回灌

## 构建

```sh
# 本地构建 rootfs（需要基础 rootfs 解包目录）
./scripts/build-rootfs.sh /path/to/base-rootfs-dir output.sq

# GitHub Actions
# Actions → Build MF Firmware → Run workflow（校验脚本语法/CRLF/关键修复）
# Actions → Build XG040 Firmware (V2) → Run workflow（从 SDK 完整构建）
```
