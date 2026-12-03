# onuwrt-arm64-sdk — arm64-only 模块化编译树

路径（VM）：`/mnt/build2/onuwrt-arm64-sdk`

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
| `luci-app-onu` | 11 个 onu/*.js + menu.d + acl.d | root_onu |
| `onu-rpcd` | luci.onu + onu-ctl | root_onu |
| `onu-init` | init.d/onu-* (16) + rc.d 启动链 | root_onu |
| `onu-mcast` | onu-mcast-hw + igmpproxy + config | root_onu |
| `onu-vendor-blob-common` | **全型号共用层（364 文件）**：fhrom/bin + etc/lddla + lib/modules 厂商 ko + opt/vendor/6.6/{lib,rcS,bosa} + boot/*.dtb + board.json + device_info + configs/bosa + hwcfg 映射表 | root_onu + 项目 DTB |
| `onu-vendor-blob-base` | **输入源剩余全量层**：`onu_v30full_tree` 中上述包未覆盖的全部路径（约 1047 文件），由生成脚本从 full 树机械抽取；SDK `package/install` 装配后即得完整 rootfs | onu_v30full_tree |
| `onu-vendor-blob-xg040g` | **型号 GPIO hook（1 文件）**：opt/vendor/6.6/gpio_model.sh — GPIO38 拉低开 BOSA TX | — |
| `onu-vendor-blob-5585f` | **型号 GPIO hook（1 文件）**：同名脚本，空操作（exit 0） | — |

### 分类原则（用户 2026-11-27 定论）

**5855F 和 XG-040G 是同一套 vendor 数据**（驱动 / 板型 / BOSA / DTB 全共用），
**唯一型号差异 = GPIO 脚本**：

- `onu-vendor-blob-common`：全部共用数据——PON/EPON kmod（lib/modules 303）、fhdrv ko + glibc 兼容库、fhrom 工具、lddla 固件、`/boot/*.dtb`、`/etc/board.json` + `device_info`、`/opt/vendor/6.6/bosa`（512B BOSA 表）、`configs/bosa`、hwcfg 映射表。common 的 rcS 里 GPIO38 硬编码已换成型号 hook 调用：
  ```sh
  [ -x /opt/vendor/6.6/gpio_model.sh ] && /opt/vendor/6.6/gpio_model.sh
  ```
- `onu-vendor-blob-<型号>`：只放 `/opt/vendor/6.6/gpio_model.sh`：
  - xg040g：`echo 38 > export` + `direction=out` + `value=0`（拉低开 TX）
  - 5585f：`exit 0`（无型号专属 GPIO 动作）
  - `PROVIDES:=onu-vendor-blob` 供 `onu-init` / `onu-mcast` 依赖。
  - `CONFLICTS` 单向声明（只在 5585f 包声明互斥 xg040g），双向声明会导致 Kconfig 递归依赖。
  - 两个 blob 包都设 `CheckDependencies :=`（预编译 .so 的 NEEDED 扫描假阳性）。
- 切换型号：seed 里把 `onu-vendor-blob-xg040g=y` / `onu-vendor-blob-5585f=y` 二选一。
- 新增型号：建 `package/onu-vendor-blob-<型号>/`，files/ 只放 gpio_model.sh，Makefile 里 `PROVIDES:=onu-vendor-blob` + `CONFLICTS:=<其他型号包>`。
- DTB 内容暂不动（等后续分区优化时再处理）。

## 按型号构建

```bash
cd /mnt/build2/onuwrt-arm64-sdk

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

## 分区布局（2026-11-27 定，七分区 + 40MB RootfsA + 5MB reserve）

DTB 内**两个** `partitions` 节点（顶层 `/partitions` 与 `/spi@1fa10000/nand@0/partitions`）都必须是同一套七分区，连续无空隙（总 flash 到 `0xe440000`）。`make_dtb_40m.py` 用 `collect_parts()` 递归找到全部 `partitions` 节点统一替换——早期只改顶层、漏掉 nand@0 那份（残留旧表 RootfsA `0x2280000` + `mtd6@0x9140000`），已修。内核实际用顶层 `/partitions` 注册 mtd，但两份不一致会造成 FIT 解析/反编译歧义，必须都改：

| mtd | label | 起始 | 大小 | 说明 |
|---|---|---|---|---|
| 0 | bootloader | `0x0` | `0x80000` | 不变 |
| 1 | romfile | `0x80000` | `0x40000` | 不变 |
| 2 | KernelA | `0xc0000` | `0x600000` | 编译 kernel 6MB |
| 3 | RootfsA | `0x6c0000` | `0x2800000` (40MB) | 打包 SDK 包装配出的 rootfs（不再直接读 root_onu）|
| 4 | rootfs_data | `0x2ec0000` | `0xab80000` | apps UBI 卷（overlay 32MiB）|
| 5 | reserve | `0xda40000` | `0x500000` (5MB) | UBI：`userdata`→`/fhconf`、`fhbak`→`/fhbak`（各 2MB 卷）|
| 6 | factory | `0xdf40000` | `0x500000` | 不变，fhdata 只读 |

- 生成脚本：`image/make_dtb_40m.py`（基于 base-mainimg 内 v31 六分区 FDT，RootfsA `0x2000000`→`0x2800000`，从 rootfs_data 尾部切 5MB 给 reserve，factory 起始不动，等长 `0x3d09`）。
- **改 DTB 铁律**：FDT 槽 `@0x21a8` 必须严格等长 `0x3d09`，否则推走 squashfs@0x600000 → panic。用 FDT_NOP 补齐。
- 早期 v31（32MB RootfsA）产物 `5585f-040-mainimg-v31-6part.bin`（md5 `cd85fd95…`）已被 40MB 版取代。

- 挂载脚本映射（2026-11-27 校正）：`etc/rc.d/onu_mount_rw.sh` 从 `/proc/mtd` 按 label 动态找分区，不写死编号。`rootfs_data`→`apps`→`/opt/upt/apps`；`reserve`→`userdata`→`/fhconf`、`fhbak`→`/fhbak`；`factory`→`fhdata`(ro)。原 `mtd7` framework squashfs 挂载已移除。
- `lib/preinit/79_xg040_ubi`：多卷通用 prep，`rootfs_data` overlay 限 32MiB；reserve(5MB) 上建 `userdata`/`fhbak` 各 2048KiB 卷，裸卷显式 mkfs.ubifs。
- **首次 seed 回灌**：`onu_mount_rw.sh` 的 `seed_volume()` 只在卷为空时从 `/usr/share/onu/reserve-seed/{fhconf,fhbak}` 灌入脱敏预置数据，写 `.reserve-seeded` 标记，绝不覆盖正常配置。seed 由 `make_reserve_seed.py` 从真机 `overlay-1121/rootfs_upper/{fhconf,fhbak}` 提取并清洗：factory_conf 33 个隐私 key（UserPasswd/SerialNumber/GponSN/GPONPassWord/Apei/MAC/SSID/PSK）置中性占位、112 个 25060000 加密串清零、LOID 清零；排除 cfgbak.tgz/bootloader 备份/host key 等。
- **cfgbak 改造**：`usr/bin/onu-cfgbak.sh` 落点由 factory 尾部裸块改为 `/fhbak/cfgbak.tgz`+`cfgbak.prev` 轮换，去掉 `od`/`onu-mtdrw`/MEMERASE 依赖（设备无 od），tar 排除 `etc/shadow`/`gshadow`/`dropbear`，`/fhbak` chmod 700。
- **早期回灌**：`etc/init.d/onu-cfgrestore`（START=20，S19 vendor-boot 挂载 fhbak 之后、S20 vendor-apps 之前）判断 `/etc/config/network` 缺失/为空 或 `/fhbak/.restore-request` 标记才解包 `cfgbak.tgz`，正常启动不覆盖配置。
- 残留项：`safinit.sh` / `process_check.sh` 仍有 `saf service 7 8 6` 等原厂参数；七分区已无独立 frameworka/frameworkb/apps 分区，这部分 SAF 参数未重新定义，未改动。

## 完整构建（一个大过程，三步，2026-11-27 用户定论）

**编译是一个连续的大过程，不是几个独立目标。** 三阶段顺序执行，入口 `image/build.sh`：

| 阶段 | 命令 | 作用 |
|---|---|---|
| STEP 1 编译 | `make defconfig` + `toolchain/compile` + `target/linux/compile` + 各包 `compile` | 编译 arm64 内核(6.6.23 kmod) + rootfs 基座；产出 kmod + 自研/blob ipk |
| STEP 2 整合+重新打包 | `make package/install` + `build-rootfs.sh` | 把 ipk 装进基座 rootfs 完成整合 → mksquashfs（xz/128k/all-root）→ `rootfs.sqfs`（40MB 槽内校验）|
| STEP 3 打包 | `build-kernel.sh` + `build-image.sh` | 内核(FIT/DTB) + rootfs 一起打包 → `onu-mainimg-40m.bin`，11 项校验全 PASS |

一键 `make all` = 三步全跑；`make step1/step2/step3` 单步执行。内核镜像沿用已验证的 V33（base-mainimg，能起 6.6.23），本过程不重编 vmlinux；STEP 1 的“编译内核”指编译配套 kmod（vermagic `6.6.23 SMP mod_unload aarch64`）+ 基础 rootfs。

方向铁律（2026-11-27 用户最终纠正）：**输入源是 `onu_v30full_tree`（full 树），不是 `root_onu`；只作为素材来源，全部拆进自研包 + blob 包；输入源树本身不再参与最终打包。** STEP 2 的 rootfs 只来自 SDK 的 `package/install` 装配结果（`build_dir/target-aarch64_generic_musl/root-armsr`）。所有包已从 full 树重抽；`onu-vendor-blob-base` 负责把 full 树中未被其他包覆盖的剩余路径全部收进包里。实测：full 树 2453 路径 **MISSING 0**，EXTRA 470（其中 409 为 6.6 适配层 `opt/vendor/*`：vendor ko / BOSA 表 / GPIO hook，属工程增量）。曾经直接 `mksquashfs root_onu` 是错的，已废弃。

STEP 2 细节：`make_dtb_40m.py`（base-mainimg 内 v31 六分区 FDT → 40MB）在 STEP 3 调用；base FIT 骨架 0x0..0x600000 + 40MB DTB（两份 partitions 都改），联动改 **5** 处长度字段：`0x2054`槽长(LE)=`0x2800000`、`0x2008`HDR2(LE)=tot-0x100、`0x2104`FITtot(BE)=tot-0x2100、`0x210c`off_dt_strings(BE)=`0x2dfdfd8`、`0x2124`size_dt_struct(BE)=`0x2dfdfa0` → `kernel.bin`。

- 产物：`/mnt/build2/onuwrt-arm64-sdk/image/onu-mainimg-40m.bin`（size `0x2e00144`，md5 `8b44b785693678f6bbd3b460abdfc090`，FIT 头修复 + 两份七分区统一后的 040 镜像），本地副本 `5855-040/onu-mainimg-40m.bin`。rootfs `bytes_used=0x1c65bea`。重跑 md5 会变是因为 squashfs 记录文件 mtime，内容一致。
- **FIT 头坑（2026-11-27 用户实测）**：只改 `0x2104` FITtot 不够，strings 表被推到文件末尾 `0x2e000d8` 后，`0x210c` off_dt_strings 与 `0x2124` size_dt_struct 仍留旧值 `0x20d0fd8`/`0x20d0fa0`（旧 0x20d3144 镜像），标准 FIT 解析在 `0x20d0f00` 撞 0xFF 失败。修法：`off_dt_strings = STRINGS_ABS(0x2e000d8) - FIT_BASE(0x2100) = 0x2dfdfd8`，`size_dt_struct = off_dt_strings - off_dt_struct(0x38) = 0x2dfdfa0`。两字段均在 build-kernel.sh 中用 BE 写入，build-image.sh 加断言读回。
- 字节序坑：`0x2054`/`0x2008` 是 **LE**，`0x2104`/`0x21a0`/`0x210c`/`0x2124` 是 **BE**，断言读回必须匹配，否则 kernel 层 AssertionError。
- 40MB DTB 已同步进 SDK common 包 `boot/xg040g.dtb`（md5 `4ce35b6a…`），common 包重编通过。
- 脚本本地副本：`5855-040/image/`（Makefile + 3 个 build-*.sh + make_dtb_40m.py）。

## 关键约束

- 内核版本由 `include/kernel-6.6` 锁 `.23`（hash 200fd119…）；
  armsr 框架来自 `b04f245c39` + `00f7b252c5` 的 config-6.6/patches-6.6。
- 真机 vermagic `6.6.23 SMP mod_unload aarch64`，MODVERSIONS 关闭 →
  只要 vermagic 一致，ko 可直接 insmod（tproxy 已实测验证）。
- 别在无条件 prerouting 挂 tproxy 规则，会劫持 SSH 导致失联。


## 随主线更新但不破坏自研（2026-11-29 定案，挂起问题收口）

### 版本号
- 当前交付版本：**OnuWRT R26.11.29-airoha-an7581-Nokia-xg040md**（2026-11-29）。
  命名规范（用户定）：`OnuWRT R日期-系列-厂家-设备型号`。
- 镜像版本戳 `/etc/xg040-build` = `OnuWRT R26.11.29-airoha-an7581-Nokia-xg040md`；
  配置版本戳 `/etc/xg040-cfgver` = `R26.11.29-airoha-an7581-Nokia-xg040md`。
- **版本号自动生成（编译选型时）**：不手写死版本戳。`image/gen-version.sh`
  在每次 build-rootfs（package/install 之后、mksquashfs 之前）按选型自动拼装：
  `OnuWRT R<date +%y.%m.%d>-<型号段>`，写入 build_dir 的两个戳文件（覆盖包内静态值）。
  - 型号来源：环境变量 `MODEL`（build.sh 的 `MODEL=${MODEL:-xg040g}`，可覆盖）
    或 `.config` 里激活的 `CONFIG_PACKAGE_onu-vendor-blob-<型号>=y`。
  - 型号段查表 `image/model-version-table.conf`（`<型号>|<芯片-厂家-型号>`）：
    `xg040g|airoha-an7581-Nokia-xg040md`、`5585f|airoha-an7581-fiberhome-5585f`（芯片系列统一 an7581 口径）。
    新增型号加一行即可。
  - 输出：`xg040-build`=`OnuWRT R<日期>-<型号段>`；`xg040-cfgver`=`R<日期>-<型号段>`。
- 版本戳铁律：改 `/etc/config/*` 或 init 脚本后必须让戳变化（日期递增或改型号段），
  否则 mount_root v31 判定 stamp 相同 → 保留 upper → 旧的 upper 配置盖住
  squashfs 新配置，改动等于白改。戳变了开机自动 wipe upper 重播种生效。

### 三层隔离结构
SDK = 主线构建树 + 自研层。关键事实：**SDK 的 `package/`、`target/` 是独立真实
目录，不是软链**；主线 `git pull` 只更新软链指向的 `/mnt/build2/immortalwrt24.10`，
冲不到自研层。

| 层 | 内容 | 主线更新影响 |
|---|---|---|
| 自研层（SDK 独立目录） | `package/onu-*`、`package/luci-app-onu`、`image/`、`configs/xg040g.config`、`target/linux/armsr/base-files/lib/upgrade/platform.sh`、`package/network/config/netifd/patches/998/999-xg040*.patch`、`include/kernel-6.6` | **不受影响，永久保留** |
| 主线层（5 软链 → immortalwrt24.10） | `build_dir/ staging_dir/ toolchain/ tools/ dl/` | 随主线 pull 更新 |
| 锚点层（主线树内工程改动） | `include/kernel-6.6`(锁6.6.23)、`target/linux/armsr/{Makefile,config-6.6,patches-6.6}`、`feeds.conf.default` | pull 可能被冲，需 verify/restore |

### 操作工具：`image/sdk-mainline.sh`
```
image/sdk-mainline.sh verify     # 校验自研目录齐全 + 锚点 md5 一致（CI/打包前必跑）
image/sdk-mainline.sh snapshot   # 确认当前状态正确后，记录锚点 md5 基线
image/sdk-mainline.sh status     # 打印主线 HEAD / git status 摘要 / 软链指向
image/sdk-mainline.sh pull       # 安全更新流程提示（不自动 pull，需人工确认）
```
锚点基线存 `image/mainline-anchors.md5`。

### 主线更新标准流程
1. 更新前：`image/sdk-mainline.sh verify` 确认自研层完好、锚点一致。
2. 主线树 `/mnt/build2/immortalwrt24.10` 执行：
   `git fetch origin && git checkout openwrt-24.10 && git merge --ff-only origin/openwrt-24.10`
   （当前 HEAD `af0775ab50`；主线 remote = github.com/immortalwrt/immortalwrt）
3. 更新后：`image/sdk-mainline.sh verify`。
   - 自研层路径全 OK → 无需任何 cp，自研内容原地不动。
   - 锚点 DIFF → 工程改动被主线冲掉，从 `b04f245c39` 恢复
     `kernel-6.6` / `target/linux/generic` / `target/linux/armsr` 框架（见前文换源章节），
     恢复后重跑 `snapshot` 更新基线。
4. 重编：`make defconfig`（重建 `.config` 后须把 `CONFIG_VERSION_REPO` 改回
   USTC 镜像）+ `image/build.sh all`。
5. 打包前再 verify 一次；然后才按用户指令走完整链路。

### 设计取舍
- 不用 git submodule/worktree 管理自研：SDK 已是精简独立树，主线只作软链产物源，
  强行纳入 git 反而增加 merge 冲突面。
- 锚点用 md5 而非 git diff：主线树自身有 599 处工程改动（内核锁 6.6.23 替换
  generic 补丁集），git 工作区长期 dirty，无法直接用 git diff 区分"我们的改动"。
  md5 快照简单可靠，能精确发现"主线 pull 把锚定文件冲掉"。
