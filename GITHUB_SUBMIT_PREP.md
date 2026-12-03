# XG-040 SDK — GitHub 提交准备说明

生成日期：2026-11-29
状态：**只准备，未执行** `git init` / `git add` / `git commit` / `git push`。

## 1. 仓库范围

整个 SDK 最小排除产物：源码、配置、自研包、vendor blob、文档全部保留，
只排除构建产物、软链、临时目录、签名私钥。

- 纳入约 **6990 文件 / 519 MB**（无 >50MB 单文件，最大 11.9MB `mt7916_ap.ko`）。
- 排除：5 个软链（build_dir/staging_dir/toolchain/tools/dl → 外部主线树）、
  `bin/`、`tmp/`、`image/*.bin|img|sqfs|kernel.bin`、解开的全根树
  （base-rootfs/rootfs-unpacked/rootfs-unpacked2）、备份文件、签名私钥。
- 已写入 `.gitignore`（见本目录）。

## 2. 提交前必须最终确认的敏感项（已核实脱敏，但含设备身份）

已逐项核实，以下为**设备/厂商侧标识，非最终用户个人隐私**，但公开仓库前请最终拍板：

| 项 | 内容 | 现状 |
|---|---|---|
| reserve-seed/fhconf/factory_conf | key 名 UserPasswd/SerialNumber/GponSN/Apei | 已脱敏（值置中性占位） |
| reserve-seed/usrconfig_conf | 加密串 25060000… | 已归零 |
| blob/fhrom/fhconf/factory_conf | SN `NBELB468B192`、MAC `e0:3d:a6:5e:83:e1`、ManufacturerOUI 000AC2 | **真实设备身份**，按厂商模板保留 |
| blob/etc/shadow_old | root/ctuser 密码 hash（明文为设备默认口令 667990） | 设备默认凭据，非个人隐私 |
| onu-ctl / gen_ri_conf.sh / onu-lanctl | SN/MAC 在注释与默认 MAC 中 | 说明性引用/默认值 |

如不希望公开设备身份，把上表 factory_conf 的 SN/MAC 换成占位值再提交，
并同步 `gen_ri_conf.sh`、`onu-lanctl` 的默认值。

## 3. 建议的提交分组（可按此拆多次 commit，或一次提交）

1. **基础构建树**：Makefile / rules.mk / Config.in / include / config / scripts / feeds.conf.default / configs/
2. **主线锚定与工具**：target/linux/armsr/、include/kernel-6.6、image/sdk-mainline.sh、image/mainline-anchors.md5
3. **自研包**：package/luci-app-onu、onu-rpcd、onu-init、onu-mcast、onu-*blob-*（common/base/xg040g/5585f）
4. **打包与版本生成链**：image/build*.sh、gen-version.sh、model-version-table.conf、make_dtb_40m.py、image/xg040-fixup/
5. **文档**：README.md、SDK_README.md、.gitignore

## 4. 建议 commit message

```
XG-040: initial OnuWRT SDK import (R26.11.29-airoha-an7581)

- arm64-only ImmortalWrt 24.10 base, kernel locked to 6.6.23
- self-developed ONU packages (luci-app-onu, rpcd, init, mcast) + vendor blobs
- 7-partition 40MB RootfsA layout, UBI reserve/factory volumes
- v31 squashfs+overlay root (pivot, no bind fallback)
- web sysupgrade适配 (platform.sh), safe firstboot (clear upper only)
- auto version generation: OnuWRT R<date>-<chip>-<vendor>-<model>
- clean-config baseline + emergency restore tool
- mainline update isolation (verify/snapshot/status/pull)

Version: OnuWRT R26.11.29-airoha-an7581-Nokia-xg040md
```

## 5. 待用户执行的命令（VM 上，本步未执行）

```bash
cd /mnt/build2/onuwrt-arm64-sdk
git init
git add -A                      # .gitignore 已排除产物
git status --short | head -50   # 先看清单，确认无产物/私钥
git commit -m "XG-040: initial OnuWRT SDK import (R26.11.29-airoha-an7581)"

# 关联远程并推送（remote 地址由用户提供）
git remote add origin <YOUR_GITHUB_REPO_URL>
git push -u origin main
```

## 6. 推送前复查清单

- [ ] `git status --short` 无 `bin/ tmp/ *.bin *.img *.sqfs`、无解开的全根树
- [ ] 无 `key-build`（私钥）、无 `key-build.ucert*`
- [ ] 上表敏感项已确认（脱敏或接受设备身份公开）
- [ ] 5 个软链未被 git 跟踪（`.gitignore` 已排除）
- [ ] 版本号生成链、baseline、firstboot/mount_root fixup 均在提交内
