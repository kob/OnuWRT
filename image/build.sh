#!/bin/bash
# OnuWRT SDK v2 完整构建 —— 三步大过程（顺序执行）
#   STEP 1 编译：arm64 内核 kmod(6.6.23) + 基础 ipk（由 .config 驱动，不手列包）
#   STEP 2 整合：make package/install 装 ipk → fixup → mksquashfs → rootfs.sqfs
#   STEP 3 打包：base FIT/DTB + rootfs → onu-mainimg-40m.bin
#
# 与旧 SDK 的关键差异：
#   - SDK 路径自动取脚本所在目录（不再硬编码 onuwrt-arm64-sdk）
#   - STEP1 不手列包：标准包由 .config + make package/install 统一处理；
#     只显式编译自研包（保证 blob/seed 就位），避免"手列不全"病根
#   - integrate.list 是独立配置文件：记录编译/集成范围，可人工裁剪
#   - 并行度可用环境变量 JOBS 覆盖（默认 2）；代理不可用时自动降级直连
set -e
IMG=$(cd "$(dirname "$0")" && pwd)
SDK=$(cd "$IMG/.." && pwd)
MODEL=${MODEL:-xg040g}
export MODEL
R=$SDK/build_dir/target-aarch64_generic_musl/root-armsr

only=${1:-all}   # all | 1 | 2 | 3

echo "##############################################"
echo "# OnuWRT SDK v2 三步构建: $only"
echo "# SDK=$SDK  IMG=$IMG  MODEL=$MODEL"
echo "##############################################"

step1_compile() {
  echo "=== STEP 1/3 编译 arm64 内核 kmod + 基础 ipk ==="
  cd "$SDK"

  # [架构] 代理健壮性：VM 的 http_proxy 常指向宿主机转发器(11888)，转发器挂掉时
  #   所有下载会卡 5x3 次 mirror 重试。直连实测可达(openwrt/github 均 200)，
  #   故先探测代理，不可用即降级直连，避免构建被环境阻塞。
  if [ -n "$http_proxy$https_proxy$HTTP_PROXY$HTTPS_PROXY" ]; then
    if curl -sS --max-time 8 -o /dev/null https://downloads.openwrt.org/ 2>/dev/null; then
      echo "  [proxy] http_proxy 可用，保留"
    else
      echo "  [proxy] http_proxy 不可用 -> 降级直连 (unset 代理变量)"
      unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY all_proxy
    fi
  fi

  # 型号 seed 引入（幂等）
  if ! grep -q '^CONFIG_PACKAGE_onu-vendor-blob-xg040g=y' .config 2>/dev/null; then
    cat "configs/${MODEL}.config" >> .config
  fi
  make defconfig

  # [架构] toolchain 与主线共享(staging_dir/toolchain-* 为软链)，主线已完整编译。
  #   就绪则跳过 toolchain/compile，避免重复下载与重复编译。
  TC_GCC=""
  for g in "$SDK"/staging_dir/toolchain-*/bin/*-gcc; do [ -x "$g" ] && { TC_GCC="$g"; break; }; done
  if [ -n "$TC_GCC" ]; then
    echo "  [toolchain] 共享 toolchain 已就绪 ($TC_GCC)，跳过 toolchain/compile"
  else
    make -j"${JOBS:-2}" toolchain/compile
  fi
  make -j"${JOBS:-2}" target/linux/compile   # 内核 6.6.23 kmod（不产 vmlinux）

  # 从 integrate.list @onu 段读自研包，显式编译（保证 blob/seed/luci 就位）
  # 标准包不需要手列：make package/install 会按 .config 自动编译+安装全部选中包
  local onu_pkgs
  onu_pkgs=$(awk '/^@onu/{f=1;next} /^@/{f=0} f && !/^#/ && NF{print}' "$IMG/integrate.list" | tr '\n' ' ')
  echo "  自研包编译: $onu_pkgs"
  local targets=""
  for p in $onu_pkgs; do targets="$targets package/$p/compile"; done
  [ -n "$targets" ] && make -j"${JOBS:-2}" $targets
  echo "STEP1 OK: kmod + 自研/blob ipk 已产出（基座就绪）"
}

step2_repack_rootfs() {
  echo "=== STEP 2/3 整合 rootfs 并重新打包 ==="
  cd "$SDK"
  # make package/install 按 .config 自动编译并安装所有选中包（含标准包+自研包）。
  # 注意: opkg 内部安装顺序不可控，自研包与标准包的同名文件谁覆盖谁依赖 opkg 行为。
  # 因此不依赖该顺序 —— 冲突裁决交给 resolve-conflicts.sh（在 build-rootfs.sh 内调用），
  # 按 conflict-policy.conf 集中落地权威版本 + md5 校验，保证结果确定、可复现。
  make package/install
  bash "$IMG/build-rootfs.sh"       # 冲突裁决 + fixup + mksquashfs → rootfs.sqfs（40MB 槽内校验）
  echo "STEP2 OK: $IMG/rootfs.sqfs"
}

step3_pack_image() {
  echo "=== STEP 3/3 内核 + rootfs 打包成最终镜像 ==="
  bash "$IMG/build-kernel.sh"       # base FIT 骨架 + 40MB DTB → kernel.bin
  bash "$IMG/build-image.sh"        # kernel.bin + rootfs.sqfs → onu-mainimg-40m.bin
  echo "STEP3 OK: $IMG/onu-mainimg-40m.bin"

  # [架构] 构建后自校验门禁：20/20 容器/FIT/DTB/7分区核验，失败即中止(set -e)
  python3 "$IMG/verify_local_mainimg.py" "$IMG/onu-mainimg-40m.bin"
}

case "$only" in
  1)   step1_compile ;;
  2)   step2_repack_rootfs ;;
  3)   step3_pack_image ;;
  all) step1_compile; step2_repack_rootfs; step3_pack_image ;;
  *)   echo "usage: $0 [all|1|2|3]"; exit 1 ;;
esac
echo "########## 完成 ##########"
