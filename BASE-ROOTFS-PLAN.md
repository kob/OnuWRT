# 干净 imm base rootfs 规划（OnuWRT-V2 云编译）

> 目标：先规划一个**纯净的 ImmortalWrt 24.10 base rootfs**（能启动、有网、有 LuCI、有 DHCP），
> 自研 package（onu-* / luci-app-onu）与原厂 blob、chroot 融合都放到**下一步**，本阶段不引入。
> 仓库已拉取到 VM：`/mnt/build/OnuWRT-V2`（浅克隆 depth=1，HEAD `c22cca8`）。

## 1. 仓库现状（已核实）

- 完整 ImmortalWrt 24.10 源码树：`target/linux/armsr/armv8`、`armsr_armv8_DEVICE_generic`、`aarch64_generic`
- 云编译 workflow：`.github/workflows/build-firmware.yml`（Ubuntu 22.04，`make defconfig` → `make world` → V2 镜像 → 20/20 校验）
- `.config`：292 个包（280 =y、10 =m），含 passwall/ssrplus（helloworld feed）
- `configs/xg040g.config`：型号 seed，**只列自研包 + 少量 kmod**，基础 target 由 defconfig 决定
- `target/linux/armsr/config-6.6`：348 行，**0 个 netfilter/conntrack/nat/ip_set builtin 项**——但 ssrplus 的 net 模块走 `kmod-*` 包（已选中），不依赖它
- `image/`：一堆打包/冲突解决脚本 + `xg040-fixup/`（融合层，本阶段不用）

## 2. base rootfs 的分层（本阶段只做第 1 层）

| 层 | 内容 | 本阶段 |
|---|---|---|
| **L1 imm base** | procd/netifd/ubus/rpcd/busybox/dnsmasq-full/firewall4/LuCI/内核基础 | ✅ 规划 |
| L2 原厂驱动 ko | `onu-vendor-drivers`（新包，89 ko → `/vendorroot`） | ✅ 已构建 |
| L3 自研 package | `onu-init`/`onu-rpcd`/`luci-app-onu`（onu-mcast 已合并进 luci.onu） | ⏸ 下一步 |

### 组播逻辑收敛（onu-mcast 删除）

用户定案：原厂 web + 原厂 mc_main 已完整管理组播（VLAN 由 OLT 下发、whitelist 由 STBMAC_REPORT 管理），自研组播层不需要。
- **删除** `package/onu-mcast`（onu-mcast-hw 泛洪守护 / igmpproxy / 配置）
- **删除** `onu-init` 里的 `etc/init.d/onu-mcast` + rc.d 的 S25/K90 软链（老版本，含 NoStbEnable=1、错误 WAN_URL=.3，与"向原厂靠拢"相反）
- **收敛** 组播配置到 `luci.onu`（rpcd 后端）的 `getIptvCfg`/`setIptvCfg`/`iptvCfgApply`/`mcastRestart`/`iptvDiag` 五个方法，`apply_lan_mcast` 里的硬件 snooping 改为直接调 `/vendorroot/userfs/bin/ecnt_igmp_cmd`（不再依赖自研 onu-mcast-hw）
- 最终 L3 只剩 3 个自研包：`onu-rpcd`（2 文件）/`onu-init`（53 文件）/`luci-app-onu`（13 JS）
| L4 原厂态 chroot（含厂商二进制） | `factory-pristine` → `/vendorroot` | ⏸ 下一步 |

### L2 构建结果（已落地）

- 新包 `package/onu-vendor-drivers/`：28 顶层 fhdrv ko + 61 PON/NPU/network ko = **89 ko / 26M**
- 安装到 `/vendorroot/lib` 和 `/vendorroot/lib/modules`（**宿主 `/lib` 不落任何 ko**，避免 glibc 污染）
- 边界校验：glibc `.so`=0、非 ko 二进制=0、www=0；关键 ko（mtk_xpon_multicast/hw_nat/xpon_10g/fhdrv_pon_dev/fhdrv_net_dev）齐全
- seed：`configs/xg040g-base-l2.config`（base + `CONFIG_PACKAGE_onu-vendor-drivers=y`）
- 仓库原有 `onu-vendor-blob-*` 是"整原厂 rootfs 铺宿主"的老方案（1557 文件/57M，含 176 glibc .so），**L2 不用它们**；保留供 full 模式兼容
- ⚠️ 不复制 `lib/modules/6.6.23/kernel/` 下 54 个标准 ko（imm base 已自带，避免重复）

## 3. base 必须有的包（已从 .config 核实都在）

**系统底座**：`base-files` `busybox` `procd` `procd-seccomp` `procd-ujail` `netifd` `ubus` `ubusd` `rpcd` `rpcd-mod-file` `rpcd-mod-ucode` `opkg`

**网络**：`firewall4`（nftables 后端）`dnsmasq-full`（dhcp/dhcpv6/dnssec/ipset/nftset/conntrack/tftp 全开）

**LuCI**：`luci-base` `luci-lua-runtime` `rpcd-mod-luci` + `luci-app-ddns/upnp/usb-printer/wol/zerotier`

**内核模块（net，ssrplus/passwall 依赖，已选中）**：
`kmod-nf-conntrack` `kmod-nf-conntrack6` `kmod-nf-nat` `kmod-nf-flow` `kmod-nf-socket` `kmod-nf-tproxy`
`kmod-nft-core` `kmod-nft-nat` `kmod-nft-offload` `kmod-nft-socket` `kmod-nft-tproxy` `kmod-nft-fullcone`
`kmod-ipt-core` `kmod-ipt-ipset` `kmod-nfnetlink` `kmod-nf-log` `kmod-nf-reject`

**代理应用**：`luci-app-passwall`（含 Xray/SingBox/Shadowsocks Rust）+ `luci-app-ssr-plus`（Nftables 透明代理已开）

## 4. 本阶段要排除的（自研，等下一步）

从 `.config` 移除或注释（或在干净 seed 里不引入）：
```
CONFIG_PACKAGE_luci-app-onu=y
CONFIG_PACKAGE_onu-rpcd=y
CONFIG_PACKAGE_onu-init=y
CONFIG_PACKAGE_onu-mcast=y
CONFIG_PACKAGE_onu-vendor-blob-base=y
CONFIG_PACKAGE_onu-vendor-blob-common=y
CONFIG_PACKAGE_onu-vendor-blob-xg040g=y
```
以及 `configs/xg040g.config` 里这些自研段（仅保留 target 三行 + 基础 kmod）。

## 5. 内核 config 决策（ssrplus net 模块）

**不加附件 config**：仓库 `config-6.6` 虽精简，但 ssrplus 依赖的 net 模块都由 `kmod-*` 包独立编译并加载（`CONFIG_PACKAGE_kmod-nf-tproxy=y` 等已选中），不需要把附件那份 136KB 的全量内核 config 塞进来。全量 config 会拉长编译时间、可能与 `patches-6.6` 冲突，且不是模块加载的必要条件。

如后续发现某模块加载失败，再针对性在 `config-6.6` 加 `=m` 项，而不是整体替换。

## 6. base seed（已生成）

`configs/xg040g-base.config`（46 行）：argon + zerotier + 中文 + 基础系统 + net kmod，7 个自研包全部排除。

**正确用法**（不要直接追加到仓库现有的完整 `.config`，那个已含自研包）：
```bash
# 云编译 Configure 步骤改成：从干净 defconfig 起步
make defconfig                              # 生成最小配置
cat configs/xg040g-base.config >> .config   # 追加 base 定案
make defconfig                              # 解析
```
现有 workflow 的 Configure 步骤是 `make defconfig` + 检查 `onu-vendor-blob-xg040g=y`——那是**完整融合版**的配置，base 阶段要换成上面的三步。

**本地 `make defconfig` 验证失败的原因**：仓库故意不带 `toolchain/`/`tools/`（workflow 里从 `immortalwrt/openwrt-24.10` 主线 clone 补齐），所以本地直接跑会报 `toolchain/Makefile: No such file`。这是仓库设计，不是 seed 错误；云编译环境不存在此问题。

## 7. base 验证清单（编译后）

- [ ] `/sbin/procd` `/sbin/netifd` `/usr/sbin/dnsmasq` `/sbin/ubusd` 存在
- [ ] `luci-base` 页面能打开（LuCI 80）
- [ ] `ip link`/`brctl` 可用，br-lan 由 netifd 建（base 阶段无原厂 br0）
- [ ] `dnsmasq` 在 br-lan 发地址（base 阶段 DHCP 归 imm）
- [ ] `lsmod | grep nf_tproxy`、`nft_tproxy`、`ip_set` 能加载（ssrplus 透明代理前置）
- [ ] `make world` 无 `onu-*` 包参与（确认自研未混入）

## 7. 下一步（本阶段完成后）

1. 引入 `onu-vendor-blob-*` + 原厂 `/vendorroot` 融合（chroot 方案，见 `FINAL-BUILD.md`）
2. 引入自研 `onu-*` 包与 `luci-app-onu`
3. LAN/WAN 分模块合并（原厂 wancc 拨号 / netifd 三层 / br0 桥归属）
