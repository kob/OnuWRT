# xg040-arm64-sdk — arm64-only 模块化编译树

路径（VM）：`/mnt/build2/xg040-arm64-sdk`

## 定位

- 只保留 **armsr/armv8 + aarch64_generic**（Linux 6.6.23），删掉其他 41 个 target。
- 目标：**不编 vmlinux**，只产两类东西：
  1. 原厂缺的内核模块（netfilter 等 kmod，vermagic = `6.6.23 SMP mod_unload aarch64`）
  2. 混合固件自研内容拆成的 OpenWrt package（ipk），可按设备型号引入

## 目录构造

真实目录（可编辑）：
```
Makefile / rules.mk / Config.in / include / scripts / config
package/           基础包 + 自研包 onu-*
target/linux/      只留 armsr + generic
target/{Config.in,Makefile,imagebuilder,sdk,toolchain,llvm-bpf}
configs/           型号 seed
```

软链共享（省磁盘，指向 /mnt/build2/immortalwrt6623）：
```
build_dir/  staging_dir/  dl/  tools/  toolchain/
```

## 自研 package

| 包 | 内容 | 来源 |
|---|---|---|
| `luci-app-onu` | 10 个 onu/*.js + menu.d + acl.d | root_onu |
| `onu-rpcd` | luci.onu + onu-ctl | root_onu |
| `onu-init` | init.d/onu-* (16) + rc.d 启动链 | root_onu |
| `onu-mcast` | onu-mcast-hw + igmpproxy + config | root_onu |
| `onu-vendor-blob-common` | **内核/驱动共用层（333 文件）**：fhrom/bin + etc/lddla + lib/modules 厂商 ko + opt/vendor/6.6/lib + rcS + hwcfg 型号映射表 | root_onu |
| `onu-vendor-blob-xg040g` | **040 型号专属（31 文件）**：boot/xg040g.dtb (an7581-evb/7XG040G) + etc/board.json + etc/device_info + opt/vendor/6.6/bosa + configs/bosa | root_onu + 项目 DTB |
| `onu-vendor-blob-5585f` | 占位骨架（DTB/板型/BOSA 待从 5855F 原版 rootfsA 填充） | 待填 |

### 分类原则（用户定）

**内核和驱动共用，型号专属只放 DTB + 设备板型文件 + 原厂数据。**

- `onu-vendor-blob-common`：所有型号共用的内核模块、驱动、工具——PON/EPON kmod（lib/modules 303）、fhdrv 板级 ko + glibc 兼容库（opt/vendor/6.6/lib）、fhrom 工具、lddla 固件、hwcfg 型号映射表（靠 key 区分型号，各型号共用一张表）。
- `onu-vendor-blob-<型号>`：只有该型号不同的数据：
  - `/boot/<型号>.dtb`（040 = `airoha,an7581-evb` + `7XG040G`）
  - `/etc/board.json` + `/etc/device_info`（板型识别）
  - `/opt/vendor/6.6/bosa`（040 原厂 mtd6 种子 512B BOSA 表）
  - `/configs/bosa`
  - `PROVIDES:=onu-vendor-blob` 供 `onu-init` / `onu-mcast` 依赖。
  - `CONFLICTS` 单向声明（只在 5585f 包声明互斥 xg040g），双向声明会导致 Kconfig 递归依赖。
- 切换型号：seed 里把 `onu-vendor-blob-xg040g=y` / `onu-vendor-blob-5585f=y` 二选一。
- 新增型号：建 `package/onu-vendor-blob-<型号>/`，files/ 只放该型号的 DTB/板型/BOSA 数据，Makefile 里 `PROVIDES:=onu-vendor-blob` + `CONFLICTS:=<其他型号包>`。

## 按型号构建

```bash
cd /mnt/build2/xg040-arm64-sdk

# 首次：编译 toolchain（staging_dir 原为残缺骨架）
make -j2 toolchain/compile

# 引入型号（XG-040G）
cat configs/xg040g.config >> .config
make defconfig

# 编 kmod（不碰 vmlinux）
make -j2 target/linux/compile

# 编自研包（含 blob 型号层）
make -j2 package/luci-app-onu/compile \
          package/onu-rpcd/compile \
          package/onu-init/compile \
          package/onu-mcast/compile \
          package/onu-vendor-blob-common/compile \
          package/onu-vendor-blob-xg040g/compile

# 产物
ls bin/targets/armsr/armv8/packages/
```

新增型号：复制 `configs/xg040g.config` 为 `<型号>.config`，改其中
`CONFIG_PACKAGE_*` 行即可选择性引入模块。

## 关键约束

- 内核版本由 `include/kernel-6.6` 锁 `.23`（hash 200fd119…）；
  armsr 框架来自 `b04f245c39` + `00f7b252c5` 的 config-6.6/patches-6.6。
- 真机 vermagic `6.6.23 SMP mod_unload aarch64`，MODVERSIONS 关闭 →
  只要 vermagic 一致，ko 可直接 insmod（tproxy 已实测验证）。
- 别在无条件 prerouting 挂 tproxy 规则，会劫持 SSH 导致失联。
